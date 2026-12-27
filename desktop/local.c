// Linux transport for the shared host. A single atomic Unix-domain message
// hands off the private stream and optional native capabilities. No listening
// TCP port, credential bytes, or peer-chosen fd numbers in the protocol.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

static pid_t peer(int fd) {
    struct ucred c;
    socklen_t len = sizeof c;
    if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &c, &len) ||
        len != sizeof c || c.uid != geteuid() || c.pid <= 0) return -1;
    return c.pid;
}

// Address the private directory by descriptor to support long XDG paths.
// Only the holder of desktop.lock calls this with create=true.
static int endpoint(const char *path, int create) {
    int dir = open(path, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW);
    if (dir < 0) return -2;
    int fd = -1, result = -2;
    struct stat s;
    struct sockaddr_un addr = {.sun_family = AF_UNIX};
    if (fstat(dir, &s) || s.st_uid != geteuid() || (s.st_mode & 077)) goto out;
    snprintf(addr.sun_path, sizeof addr.sun_path, "/proc/self/fd/%d/.host.sock", dir);
    fd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
    if (fd < 0) goto out;
    if (create) {
        if (!fstatat(dir, ".host.sock", &s, AT_SYMLINK_NOFOLLOW)) {
            if (!S_ISSOCK(s.st_mode) || s.st_uid != geteuid() ||
                unlinkat(dir, ".host.sock", 0)) goto out;
        } else if (errno != ENOENT) goto out;
        if (bind(fd, (struct sockaddr *)&addr, sizeof addr) || listen(fd, 8)) goto out;
    } else {
        if (connect(fd, (struct sockaddr *)&addr, sizeof addr)) {
            if (errno == ENOENT || errno == ECONNREFUSED) result = -1;
            goto out;
        }
        if (peer(fd) < 0) goto out;
    }
    result = fd;
out:
    if (fd >= 0 && result != fd) close(fd);
    close(dir);
    return result;
}

int local_listen(const char *path) { return endpoint(path, 1); }

union control { struct cmsghdr align; char data[CMSG_SPACE(3 * sizeof(int))]; };

int local_join(const char *path, const char *hello, size_t len, int admin, int video) {
    if (!len || len > 32768) return -2;
    int fd = endpoint(path, 0);
    if (fd < 0) return fd;
    int pair[2];
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0, pair)) {
        close(fd);
        return -2;
    }
    int rights[3] = {pair[1]};
    size_t count = 1;
    unsigned char flags = 0;
    if (admin >= 0) { flags |= 1; rights[count++] = admin; }
    if (video >= 0) { flags |= 2; rights[count++] = video; }
    struct iovec vec[] = {{&flags, 1}, {(void *)hello, len}};
    union control control = {0};
    struct msghdr m = {.msg_iov = vec, .msg_iovlen = 2,
        .msg_control = control.data, .msg_controllen = CMSG_SPACE(count * sizeof(int))};
    struct cmsghdr *c = CMSG_FIRSTHDR(&m);
    c->cmsg_len = CMSG_LEN(count * sizeof(int));
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    memcpy(CMSG_DATA(c), rights, count * sizeof(int));
    ssize_t n = sendmsg(fd, &m, MSG_NOSIGNAL);
    close(fd);
    close(pair[1]);
    if (n != (ssize_t)(len + 1)) { close(pair[0]); return -2; }
    return pair[0];
}

// accept and the initial send can race. Keep an incomplete greeting only
// briefly, without blocking either frontend or the engine event loop.
int local_accept(int server, char *hello, long *out, long now) {
    static int pending = -1;
    static long until;
    if (pending < 0) {
        pending = accept4(server, NULL, NULL, SOCK_NONBLOCK | SOCK_CLOEXEC);
        if (pending < 0) return -1;
        until = now + 1000;
    }
    unsigned char flags = 0;
    union control control = {0};
    struct iovec vec[] = {{&flags, 1}, {hello, 32768}};
    struct msghdr m = {.msg_iov = vec, .msg_iovlen = 2,
        .msg_control = control.data, .msg_controllen = sizeof control.data};
    ssize_t n = recvmsg(pending, &m, MSG_CMSG_CLOEXEC);
    if (n < 0 && (errno == EAGAIN || errno == EINTR) && now < until) return -1;
    pid_t pid = peer(pending);
    close(pending);
    pending = -1;
    if (n < 0) return -1;
    int rights[4];
    size_t count = 0;
    for (struct cmsghdr *c = CMSG_FIRSTHDR(&m); c; c = CMSG_NXTHDR(&m, c)) {
        if (c->cmsg_level != SOL_SOCKET || c->cmsg_type != SCM_RIGHTS) continue;
        size_t bytes = c->cmsg_len - CMSG_LEN(0);
        if (bytes > sizeof rights - count * sizeof(int)) goto refused;
        memcpy(rights + count, CMSG_DATA(c), bytes);
        count += bytes / sizeof(int);
    }
    if (pid < 0 || n < 2 || flags > 3 || (m.msg_flags & (MSG_TRUNC | MSG_CTRUNC)) ||
        count != 1u + !!(flags & 1) + !!(flags & 2) || memchr(hello, 0, n - 1) ||
        peer(rights[0]) != pid || (flags & 1 && peer(rights[1]) != pid)) goto refused;
    int type = 0;
    socklen_t len = sizeof type;
    if (getsockopt(rights[0], SOL_SOCKET, SO_TYPE, &type, &len) || type != SOCK_STREAM ||
        fcntl(rights[0], F_SETFL, O_NONBLOCK)) goto refused;
    hello[n - 1] = 0;
    out[0] = flags & 1 ? rights[1] : -1;
    out[1] = flags & 2 ? rights[count - 1] : -1;
    out[2] = pid;
    return rights[0];
refused:
    for (size_t i = 0; i < count; ++i) close(rights[i]);
    return -1;
}
