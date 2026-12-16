// Unprivileged adapter loaded only by Collie's trusted desktop host. One
// foreground proposal, one approval, and at most one sudo challenge at a time.
#define _GNU_SOURCE
#include "channel.h"
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pwd.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/random.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>

enum { IDLE, REVIEW, RUNNING, PASSWORD, FINISHED };
enum { POLL_ONLY, APPROVE, DENY, AUTHENTICATE };
enum { LOCAL = 1, PHONE = 2 };
static int channel = -1, listener = -1, client = -1, output = -1;
static int phase, owner, answered, truncated;
static uint64_t challenge;
static long deadline;
static pid_t child = -1;
static char helper[PATH_MAX], machine[256], reason[181], command[1700], storage[769];
static char *args[40], report[8400], failure[256], capture[8193];
static size_t used;
static struct stat trusted_helper;

static int same_helper(const struct stat *actual) {
    return actual->st_dev == trusted_helper.st_dev && actual->st_ino == trusted_helper.st_ino &&
           actual->st_ctim.tv_sec == trusted_helper.st_ctim.tv_sec &&
           actual->st_ctim.tv_nsec == trusted_helper.st_ctim.tv_nsec;
}

static void close_fd(int *fd) {
    if (*fd >= 0) close(*fd);
    *fd = -1;
}
static long now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec;
}
static uint64_t new_id(void) {
    uint64_t n;
    if (getrandom(&n, sizeof(n), 0) != sizeof(n)) return 0;
    return n & INT64_MAX;
}
static void finish(const char *error) {
    close_fd(&client);
    close_fd(&listener);
    close_fd(&output);
    challenge = 0;
    if (child > 0) {
        // Never address an unrelated process group. sudo also forwards TERM
        // to an already running job. Cancellation cannot undo earlier effects.
        kill(-child, SIGTERM);
        kill(child, SIGTERM);
        for (int i = 0; i < 20; i++) {
            if (waitpid(child, NULL, WNOHANG) == child) {
                child = -1;
                break;
            }
            usleep(10000);
        }
        if (child > 0) {
            kill(-child, SIGKILL);
            kill(child, SIGKILL);
            while (waitpid(child, NULL, 0) < 0 && errno == EINTR) {
            }
        }
        child = -1;
    }
    if (error) snprintf(failure, sizeof(failure), "%s", error);
    phase = FINISHED;
}

static int launch(void) {
    struct stat current;
    if (stat(helper, &current) || !same_helper(&current)) return 0;
    int start[2], pipefd[2];
    listener = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (listener < 0 || pipe2(start, O_CLOEXEC)) return 0;
    if (pipe2(pipefd, O_CLOEXEC)) {
        close(start[0]);
        close(start[1]);
        return 0;
    }
    char setting[PATH_MAX + 32];
    snprintf(setting, sizeof(setting), "SUDO_ASKPASS=%s", helper);
    char *env[] = {setting, "PATH=/usr/sbin:/usr/bin:/sbin:/bin", "LANG=C", "LC_ALL=C", NULL};
    child = fork();
    if (child == 0) {
        close(start[1]);
        char byte;
        if (setsid() < 0 || chdir("/") || read(start[0], &byte, 1) != 1) _exit(126);
        int null = open("/dev/null", O_RDONLY);
        if (null < 0 || dup2(null, 0) < 0 || dup2(pipefd[1], 1) < 0 || dup2(pipefd[1], 2) < 0 ||
            close_range(3, UINT_MAX, 0))
            _exit(126);
        signal(SIGPIPE, SIG_DFL);
#ifdef COLLIE_TEST_SUDO
        execve(COLLIE_TEST_SUDO, args, env);
#else
        execve("/usr/bin/sudo", args, env);
#endif
        _exit(127);
    }
    close(start[0]);
    close(pipefd[1]);
    output = pipefd[0];
    struct sockaddr_un a;
    socklen_t n = address_for(&a, child);
    int ok = child > 0 && !bind(listener, (void *)&a, n) && !listen(listener, 1) &&
             !fcntl(output, F_SETFL, O_NONBLOCK) && write(start[1], "!", 1) == 1;
    close(start[1]);
    return ok;
}

// Only the inherited local socket and the explicitly paired TLS client reach
// this function. Request and password challenges have different random IDs.
static int decide(int source, int action, uint64_t id, const unsigned char *pass, size_t len) {
    if (!id || id != challenge || phase == IDLE || phase == FINISHED) return 0;
    if (action == DENY && !len) {
        finish(phase == REVIEW ? "Administrator command denied."
                               : "Administrator command cancelled. Check for partial effects.");
        return 1;
    }
    if (action == APPROVE && phase == REVIEW && !len) {
        owner = source;
        phase = RUNNING;
        challenge = new_id();
        deadline = now() + 120;
        if (!challenge || !launch()) finish("Could not start sudo.");
        return 1;
    }
    if (action != AUTHENTICATE || phase != PASSWORD || source != owner || !len || len > 255 ||
        memchr(pass, 0, len) || memchr(pass, '\n', len) || memchr(pass, '\r', len))
        return 0;
    answered = 1;
    phase = RUNNING;
    challenge = new_id();
    deadline = now() + 120;
    if (!challenge || send(client, pass, len, MSG_NOSIGNAL) != (ssize_t)len)
        finish("The sudo password request expired.");
    close_fd(&client);
    return 1;
}

static void drain_output(void) {
    char buf[4096];
    for (int i = 0; output >= 0 && i < 16; i++) {
        ssize_t n = read(output, buf, sizeof(buf));
        if (n <= 0) {
            if (!n) close_fd(&output);
            break;
        }
        for (ssize_t j = 0; j < n; j++) {
            unsigned char c = buf[j];
            if (used == sizeof(capture) - 1) {
                truncated = 1;
                break;
            }
            capture[used++] = (c == '\n' || c == '\t' || (c >= 32 && c <= 126)) ? c : '?';
        }
    }
}

static void progress(void) {
    if (phase == IDLE || phase == FINISHED) return;
    if (now() >= deadline) {
        finish(phase == RUNNING ? "Sudo timed out. Check for partial effects."
                                : "Administrator approval expired.");
        return;
    }
    if (child <= 0) return;
    drain_output();
    int status;
    pid_t ended = waitpid(child, &status, WNOHANG);
    if (ended == child) {
        child = -1;
        drain_output();
        capture[used] = 0;
        if (!WIFEXITED(status)) {
            finish("Sudo was interrupted. Check for partial effects.");
            return;
        }
        snprintf(report, sizeof(report), "Exit %d\n%s%s", WEXITSTATUS(status), capture,
                 truncated ? "\n[output truncated]" : "");
        finish(NULL);
        return;
    }
    if (ended < 0 && errno != EINTR) {
        child = -1;
        finish("Lost sudo process. Check for partial effects.");
        return;
    }
    if (client >= 0) {
        char c;
        ssize_t r = recv(client, &c, 1, MSG_DONTWAIT | MSG_PEEK);
        if (r >= 0 || (errno != EAGAIN && errno != EINTR)) finish("The sudo password request closed.");
        return;
    }
    int fd = accept4(listener, NULL, NULL, SOCK_NONBLOCK | SOCK_CLOEXEC);
    if (fd < 0) return;
    pid_t pid = local_peer(fd);
    struct stat actual;
    char path[64];
    snprintf(path, sizeof(path), "/proc/%ld/exe", (long)pid);
    if (pid <= 1 || parent_of(pid) != child || stat(path, &actual) || !same_helper(&actual)) {
        close(fd);
        return;
    }
    if (answered) {
        close(fd);
        finish("Sudo authentication failed or needs another factor.");
        return;
    }
    if (send(fd, "?", 1, MSG_NOSIGNAL) != 1) {
        close(fd);
        finish("Cannot reach sudo.");
        return;
    }
    client = fd;
    phase = PASSWORD;
    challenge = new_id();
    deadline = now() + 110;
    if (!challenge) finish("Unable to create a password challenge.");
}

static unsigned char *secure;
#include "remote.h"

long admin_init(long fd, const char *dir, const char *profile, long replay) {
#ifndef COLLIE_TEST_SUDO
    if (replay || !getuid()) return 0;
#else
    if (!replay) return 0;
#endif
    if (fd < 3 || fcntl(fd, F_SETFD, FD_CLOEXEC) || local_peer(fd) != getppid()) return 0;
    if (snprintf(helper, sizeof(helper), "%s/collie-askpass", dir) >= (int)sizeof(helper) ||
        access(helper, X_OK))
        return 0;
    // A project edit or package replacement must not redirect credentials
    // to another helper between startup, human review and the actual prompt.
    if (lstat(helper, &trusted_helper) || !S_ISREG(trusted_helper.st_mode) ||
        (trusted_helper.st_uid != getuid() && trusted_helper.st_uid != 0) ||
        (trusted_helper.st_mode & (S_ISUID | S_ISGID | S_IWGRP | S_IWOTH)))
        return 0;
    struct passwd *pw = getpwuid(getuid());
    char host[128];
    if (!pw || gethostname(host, sizeof(host))) return 0;
    snprintf(machine, sizeof(machine), "%.100s@%.120s", pw->pw_name, host);
    secure = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (secure == MAP_FAILED || mlock(secure, 4096) || madvise(secure, 4096, MADV_DONTDUMP) ||
        madvise(secure, 4096, MADV_WIPEONFORK) || prctl(PR_SET_DUMPABLE, 0))
        return 0;
    if (profile && *profile && !remote_init(profile)) return 0;
    channel = fd;
    return 1;
}

// Construct both the approval display and execve vector from this private copy.
// No shell parsing. Printable arguments are JSON quoted and never truncated.
long admin_begin(const char *packed, long size, const char *why) {
    if (phase != IDLE || channel < 0 || size < 3 || size > 768 || packed[size - 1] || !*why ||
        strlen(why) > 180)
        return 0;
    for (const char *p = why; *p; p++)
        if (*p < 32 || *p > 126) return 0;
    memcpy(storage, packed, size);
    if (*storage != '/' || !storage[1]) return 0;
    int n = 0;
    args[n++] = "sudo";
    args[n++] = "-k";
    args[n++] = "-A";
    args[n++] = "-u";
    args[n++] = "root";
    args[n++] = "--";
    char *dst = command;
    *dst++ = '[';
    for (long i = 0; i < size;) {
        if (n >= 38) return 0;
        if (i) {
            *dst++ = ',';
            *dst++ = ' ';
        }
        args[n++] = storage + i;
        *dst++ = '"';
        while (storage[i]) {
            char c = storage[i++];
            if (c < 32 || c > 126) return 0;
            if (c == '"' || c == '\\') *dst++ = '\\';
            *dst++ = c;
        }
        i++;
        *dst++ = '"';
    }
    *dst++ = ']';
    *dst = 0;
    args[n] = NULL;
    strcpy(reason, why);
    challenge = new_id();
    if (!challenge) return 0;
    phase = REVIEW;
    owner = answered = truncated = 0;
    used = 0;
    deadline = now() + 300;
    return 1;
}
long admin_pump(void) {
    progress();
    for (int i = 0; i < 4; i++) {
        ssize_t n = recv(channel, secure, 264, MSG_DONTWAIT | MSG_TRUNC);
        if (n < 0) break;
        if (!n) {
            if (phase && phase != FINISHED) finish("Collie closed.");
            break;
        }
        if (n >= 9 && n <= 264) {
            uint64_t id;
            memcpy(&id, secure, 8);
            decide(LOCAL, secure[8], id, secure + 9, n - 9);
        }
        explicit_bzero(secure, 264);
    }
    remote_pump();
    return phase;
}
long admin_id(void) {
    return challenge;
}
const char *admin_field(long field) {
    switch (field) {
    case 0:
        return machine;
    case 1:
        return command;
    case 2:
        return reason;
    case 3:
        return report;
    case 4:
        return failure;
    case 5:
        return owner == PHONE ? "phone" : "desktop";
    default:
        return "";
    }
}
long admin_end(void) {
    finish(NULL);
    phase = IDLE;
    explicit_bzero(storage, sizeof(storage));
    explicit_bzero(command, sizeof(command));
    explicit_bzero(reason, sizeof(reason));
    explicit_bzero(capture, sizeof(capture));
    explicit_bzero(report, sizeof(report));
    explicit_bzero(failure, sizeof(failure));
    return 0;
}
