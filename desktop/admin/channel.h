// A private endpoint for exactly one sudo process. The listener binds before
// that process can exec. Both ends check the kernel's peer credentials.
#include <stddef.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

static socklen_t address_for(struct sockaddr_un *a, pid_t sudo_pid) {
    *a = (struct sockaddr_un){.sun_family = AF_UNIX};
    int n = snprintf(a->sun_path + 1, sizeof(a->sun_path) - 1, "collie.ask.%lu.%ld", (unsigned long)getuid(),
                     (long)sudo_pid);
    return offsetof(struct sockaddr_un, sun_path) + 1 + n;
}

static pid_t parent_of(pid_t pid) {
    char path[64], line[256];
    snprintf(path, sizeof(path), "/proc/%ld/status", (long)pid);
    FILE *f = fopen(path, "re");
    int p = -1;
    if (f) {
        while (fgets(line, sizeof(line), f))
            if (sscanf(line, "PPid: %d", &p) == 1) break;
        fclose(f);
    }
    return p;
}

static pid_t local_peer(int fd) {
    struct ucred peer;
    socklen_t n = sizeof(peer);
    if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &peer, &n) || n != sizeof(peer) || peer.uid != getuid())
        return -1;
    return peer.pid;
}
