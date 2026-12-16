#define _GNU_SOURCE
#include "channel.h"
#include <poll.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>

// Only sudo calls this executable. No password in argv, environment, temporary
// files, logs, the application command stream, or the command's standard input.
int main(void) {
    int fd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    pid_t sudo_pid = getppid();
    struct sockaddr_un a;
    socklen_t n = address_for(&a, sudo_pid);
    if (sudo_pid <= 1 || fd < 0 || connect(fd, (void *)&a, n)) return 1;
    pid_t pid = local_peer(fd);
    if (pid <= 1 || parent_of(sudo_pid) != pid) return 1;
    struct pollfd wait = {.fd = fd, .events = POLLIN};
    if (poll(&wait, 1, 120000) <= 0) return 1;
    char token;
    if (recv(fd, &token, 1, 0) != 1 || token != '?' || prctl(PR_SET_DUMPABLE, 0)) return 1;
    if (poll(&wait, 1, 120000) <= 0) return 1;
    char pass[256];
    if (mlock(pass, sizeof(pass))) return 1;
    ssize_t len = recv(fd, pass, sizeof(pass), MSG_TRUNC);
    close(fd);
    int ok = len > 0 && len < (ssize_t)sizeof(pass);
    if (ok) {
        pass[len++] = '\n';
        ok = write(STDOUT_FILENO, pass, len) == len;
    }
    explicit_bzero(pass, sizeof(pass));
    return !ok;
}
