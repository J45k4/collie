// Single-threaded HTTP adapter. Flexscript owns routing, access and the
// Collie service connection. No request callback runs on a worker thread.
#include <arpa/inet.h>
#include <errno.h>
#include <microhttpd.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { MAX_BODY = 65536, MAX_CLIENTS = 48 };
typedef struct Request {
    struct MHD_Connection *connection;
    struct Request *next;
    char *method, *path, *body;
    size_t size;
    struct MHD_Response *reply;
    unsigned status;
} Request;

static struct MHD_Daemon *daemon_handle;
static int http_fd;
static Request *first, *last;
static volatile sig_atomic_t stopping;
static void stop_requested(int sig) { (void)sig; stopping = 1; }

static void completed(void *arg, struct MHD_Connection *c, void **context,
                      enum MHD_RequestTerminationCode why) {
    (void)arg; (void)c; (void)why;
    Request *r = *context;
    if (!r) return;
    free(r->path);
    free(r->method);
    free(r->body);
    if (r->reply) MHD_destroy_response(r->reply);
    free(r);
    *context = NULL;
}

static enum MHD_Result receive(void *arg, struct MHD_Connection *c,
    const char *path, const char *method, const char *version,
    const char *data, size_t *len, void **context) {
    (void)arg; (void)version;
    Request *r = *context;
    if (!r) {
        r = calloc(1, sizeof(*r));
        if (!r) return MHD_NO;
        *context = r;
        r->connection = c;
        r->method = strdup(method);
        r->path = strdup(path);
        if (!r->method || !r->path) return MHD_NO;
        return MHD_YES;
    }
    if (r->reply) return MHD_queue_response(c, r->status, r->reply);
    if (*len) {
        if (*len > MAX_BODY - r->size || memchr(data, 0, *len)) return MHD_NO;
        if (!r->body) r->body = malloc(MAX_BODY + 1);
        if (!r->body) return MHD_NO;
        memcpy(r->body + r->size, data, *len);
        r->size += *len;
        r->body[r->size] = 0;
        *len = 0;
        return MHD_YES;
    }
    MHD_suspend_connection(c);
    if (last) last->next = r;
    else first = r;
    last = r;
    return MHD_YES;
}

int web_listen(unsigned port) {
    if (!port || port > 65535 || daemon_handle) return 0;
    struct sockaddr_in local = { .sin_family = AF_INET, .sin_port = htons(port),
        .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
    struct sigaction action = { .sa_handler = stop_requested };
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGINT, &action, NULL) || sigaction(SIGTERM, &action, NULL)) return 0;
    daemon_handle = MHD_start_daemon(MHD_ALLOW_SUSPEND_RESUME | MHD_USE_EPOLL,
        port, NULL, NULL, receive, NULL,
        MHD_OPTION_SOCK_ADDR, &local,
        MHD_OPTION_NOTIFY_COMPLETED, completed, NULL,
        MHD_OPTION_CONNECTION_LIMIT, (unsigned)MAX_CLIENTS,
        MHD_OPTION_CONNECTION_TIMEOUT, 12u,
        MHD_OPTION_CONNECTION_MEMORY_LIMIT, (size_t)32768,
        MHD_OPTION_STRICT_FOR_CLIENT, 1,
        MHD_OPTION_END);
    if (!daemon_handle) return 0;
    const union MHD_DaemonInfo *info =
        MHD_get_daemon_info(daemon_handle, MHD_DAEMON_INFO_EPOLL_FD);
    if (!info || info->epoll_fd < 0) {
        MHD_stop_daemon(daemon_handle);
        daemon_handle = NULL;
        return 0;
    }
    http_fd = info->epoll_fd;
    return 1;
}

// Wait on the native service and the HTTP event loop together. A single
// history packet can span many pipe buffers, even when no browser is active.
Request *web_next(int wait_ms, int incoming, int outgoing, int errors) {
    if (!first && !stopping) {
        MHD_UNSIGNED_LONG_LONG due;
        if (wait_ms > 0 && MHD_get_timeout(daemon_handle, &due) == MHD_YES &&
            due < (MHD_UNSIGNED_LONG_LONG)wait_ms) wait_ms = (int)due;
        struct pollfd fds[] = {
            { http_fd, POLLIN, 0 }, { incoming, POLLIN, 0 },
            { outgoing, POLLOUT, 0 }, { errors, POLLIN, 0 }
        };
        if (wait_ms > 0 && poll(fds, 4, wait_ms) < 0 && errno != EINTR) stopping = 1;
        if (!stopping && MHD_run(daemon_handle) != MHD_YES) stopping = 1;
    }
    Request *r = first;
    if (!r) return stopping ? (Request *)(intptr_t)-1 : NULL;
    first = r->next;
    if (!first) last = NULL;
    r->next = NULL;
    return r;
}

const char *web_field(Request *r, const char *field) {
    if (!strcmp(field, ":method")) return r->method;
    if (!strcmp(field, ":path")) return r->path;
    if (!strcmp(field, ":body")) return r->body ? r->body : "";
    const char *value = MHD_lookup_connection_value(r->connection, MHD_HEADER_KIND, field);
    return value ? value : "";
}

static void web_reply(Request *r, unsigned status, const char *mime, const void *body, size_t len, long frame) {
    r->reply = MHD_create_response_from_buffer(len, (void *)body, MHD_RESPMEM_MUST_COPY);
    if (!r->reply) abort();
    r->status = status;
    if (mime && *mime) MHD_add_response_header(r->reply, "Content-Type", mime);
    if (frame > 0) {
        char tag[32];
        snprintf(tag, sizeof tag, "%ld", frame);
        MHD_add_response_header(r->reply, "X-Collie-Frame", tag);
    }
    MHD_add_response_header(r->reply, "Cache-Control", "no-store");
    MHD_add_response_header(r->reply, "X-Content-Type-Options", "nosniff");
    MHD_add_response_header(r->reply, "Referrer-Policy", "no-referrer");
    MHD_add_response_header(r->reply, "Cross-Origin-Resource-Policy", "same-origin");
    MHD_add_response_header(r->reply, "Permissions-Policy", "camera=(), microphone=(), geolocation=()");
    MHD_add_response_header(r->reply, "Content-Security-Policy",
        "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; "
        "img-src 'self'; font-src 'self'; base-uri 'none'; form-action 'none'; "
        "frame-ancestors 'none'; object-src 'none'; require-trusted-types-for 'script'");
    MHD_resume_connection(r->connection);
}

void web_answer(Request *r, unsigned status, const char *mime, const void *body, size_t len) {
    web_reply(r, status, mime, body, len, 0);
}

void web_answer_frame(Request *r, unsigned status, const char *mime, const void *body, size_t len, long frame) {
    web_reply(r, status, mime, body, len, frame);
}

void web_close(void) {
    // The host releases outstanding long polls before calling us.
    while (first) web_answer(web_next(0, -1, -1, -1), 503, "text/plain", "", 0);
    MHD_stop_daemon(daemon_handle);
    daemon_handle = NULL;
}
