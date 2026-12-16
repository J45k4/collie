// Included by broker.c. A single optional, nonblocking TLS connection can
// inspect the current proposal and answer a challenge. There is deliberately
// no incoming command, settings, result, chat, or filesystem operation.
#include <arpa/inet.h>
#include <endian.h>
#include <openssl/err.h>
#include <openssl/ssl.h>

enum { TOKEN_SIZE = 32, REQUEST_SIZE = 32 + 1 + 8 + 1 + 255 };
static SSL_CTX *context;
static SSL *connection;
static int server = -1, peer = -1, loopback;
static long expires;
static unsigned char *token, *incoming;
static unsigned char reply[2304];
static size_t received, sent, reply_size;
_Static_assert(11 + 6 + sizeof(machine) + sizeof(command) + sizeof(reason) <= sizeof(reply),
               "approval response fields exceed the wire buffer");

static FILE *private_file(int dir, const char *name) {
    struct stat s;
    int fd = openat(dir, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return NULL;
    if (!fstat(fd, &s) && S_ISREG(s.st_mode) && !(s.st_mode & 077) && s.st_uid == getuid()) {
        FILE *f = fdopen(fd, "r");
        if (f) return f;
    }
    close(fd);
    return NULL;
}

static int tail_address(struct in_addr ip) {
    return (ntohl(ip.s_addr) & 0xffc00000) == 0x64400000;
}

static int valid_at(X509 *leaf, time_t current) {
    // notBefore is inclusive. A just-created pairing can be opened in
    // the same second. ASN1_TIME_cmp_time_t returns -2 for malformed times.
    int start = ASN1_TIME_cmp_time_t(X509_get0_notBefore(leaf), current);
    return (start == -1 || start == 0) && ASN1_TIME_cmp_time_t(X509_get0_notAfter(leaf), current) == 1;
}

static int remote_init(const char *profile) {
    if (*profile != '/') return 0;
    int dir = open(profile, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (dir < 0) return 0;
    struct stat s;
    if (fstat(dir, &s) || s.st_uid != getuid() || (s.st_mode & 077)) {
        close(dir);
        return 0;
    }
    FILE *config = private_file(dir, "listen"), *key = private_file(dir, "client.key");
    FILE *cert = private_file(dir, "cert.pem"), *pem = private_file(dir, "key.pem");
    close(dir);
    token = secure + 512;
    incoming = secure + 1024;
    struct sockaddr_in addr = {.sin_family = AF_INET};
    char host[16], extra;
    unsigned port;
    int ok = config && key && cert && pem && fscanf(config, "%15s %5u %c", host, &port, &extra) == 2 &&
             port >= 1024 && port <= 65535 && inet_pton(AF_INET, host, &addr.sin_addr) == 1 &&
             fread(token, 1, TOKEN_SIZE, key) == TOKEN_SIZE && fgetc(key) == EOF;
    // Refuse to prompt for an encrypted private key on the server's stdin.
    X509 *leaf = ok ? PEM_read_X509(cert, NULL, NULL, NULL) : NULL;
    EVP_PKEY *private_key = ok ? PEM_read_PrivateKey(pem, NULL, NULL, (void *)"") : NULL;
    if (config) fclose(config);
    if (key) fclose(key);
    if (cert) fclose(cert);
    if (pem) fclose(pem);
    loopback = addr.sin_addr.s_addr == htonl(INADDR_LOOPBACK);
    context = SSL_CTX_new(TLS_server_method());
    ok = ok && (loopback || tail_address(addr.sin_addr)) && context && leaf && private_key &&
         SSL_CTX_set_min_proto_version(context, TLS1_2_VERSION) &&
         SSL_CTX_use_certificate(context, leaf) == 1 && SSL_CTX_use_PrivateKey(context, private_key) == 1 &&
         SSL_CTX_check_private_key(context) == 1 && valid_at(leaf, time(NULL));
    X509_free(leaf);
    EVP_PKEY_free(private_key);
    if (!ok) return 0;
    SSL_CTX_set_options(context, SSL_OP_NO_COMPRESSION | SSL_OP_NO_TICKET | SSL_OP_NO_RENEGOTIATION);
    SSL_CTX_set_session_cache_mode(context, SSL_SESS_CACHE_OFF);
    SSL_CTX_set_num_tickets(context, 0);
    addr.sin_port = htons(port);
    server = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
    int yes = 1;
    if (server < 0 || setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes)) ||
        (!loopback && setsockopt(server, SOL_SOCKET, SO_BINDTODEVICE, "tailscale0", sizeof("tailscale0"))) ||
        bind(server, (void *)&addr, sizeof(addr)) || listen(server, 4)) {
        close_fd(&server);
        return 0;
    }
    return 1;
}

static void remote_close(void) {
    if (connection) SSL_free(connection);
    connection = NULL;
    close_fd(&peer);
    explicit_bzero(incoming, REQUEST_SIZE);
    explicit_bzero(reply, sizeof(reply));
    received = sent = reply_size = 0;
}

static void reply_field(const char *value) {
    uint16_t n = (uint16_t)strlen(value), wire = htons(n);
    memcpy(reply + reply_size, &wire, 2);
    reply_size += 2;
    memcpy(reply + reply_size, value, n);
    reply_size += n;
}

// Request = 32-byte pairing key, action, big-endian challenge, length,
// 255-byte padded password field. No secret-dependent response length.
static int remote_answer(void) {
    if (CRYPTO_memcmp(incoming, token, TOKEN_SIZE)) return 0;
    unsigned action = incoming[32], len = incoming[41];
    uint64_t id;
    memcpy(&id, incoming + 33, 8);
    id = be64toh(id);
    int accepted = action == POLL_ONLY ? (!id && !len) : decide(PHONE, action, id, incoming + 42, len);
    explicit_bzero(incoming, REQUEST_SIZE);
    int active = phase != IDLE && phase != FINISHED;
    reply[0] = accepted;
    reply[1] = active ? phase : IDLE;
    reply[2] = active ? owner : 0;
    uint64_t wire = htobe64(active ? challenge : 0);
    memcpy(reply + 3, &wire, 8);
    reply_size = 11;
    reply_field(machine);
    reply_field(active ? command : "");
    reply_field(active ? reason : "");
    return 1;
}

static void remote_check(int result) {
    int error = SSL_get_error(connection, result);
    if (error != SSL_ERROR_WANT_READ && error != SSL_ERROR_WANT_WRITE) remote_close();
}

static void remote_pump(void) {
    if (server < 0) return;
    if (peer < 0) {
        struct sockaddr_in sender;
        socklen_t len = sizeof(sender);
        peer = accept4(server, (void *)&sender, &len, SOCK_CLOEXEC | SOCK_NONBLOCK);
        if (peer < 0) return;
        if (loopback ? sender.sin_addr.s_addr != htonl(INADDR_LOOPBACK) : !tail_address(sender.sin_addr)) {
            close_fd(&peer);
            return;
        }
        expires = now() + 6;
        connection = SSL_new(context);
        if (!connection || !SSL_set_fd(connection, peer)) {
            remote_close();
            return;
        }
        SSL_set_accept_state(connection);
    }
    if (now() >= expires) {
        remote_close();
        return;
    }
    // SSL_read drives the handshake too. Retry the same operation on the
    // next host tick, even if a phone stalls midway through a TLS record.
    ERR_clear_error();
    if (received < REQUEST_SIZE) {
        int n = SSL_read(connection, incoming + received, REQUEST_SIZE - received);
        if (n <= 0) {
            remote_check(n);
            return;
        }
        received += n;
        if (received < REQUEST_SIZE) return;
        if (!remote_answer()) {
            remote_close();
            return;
        }
    }
    ERR_clear_error();
    int n = SSL_write(connection, reply + sent, reply_size - sent);
    if (n <= 0) {
        remote_check(n);
        return;
    }
    sent += n;
    if (sent == reply_size) {
        SSL_shutdown(connection);
        remote_close();
    }
}
