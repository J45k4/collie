// Test peer only. It never runs the proposed executable or calls real sudo.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
int main(int argc, char **argv) {
    if (argc != 9 || strcmp(argv[1], "-k") || strcmp(argv[2], "-A") || strcmp(argv[3], "-u") ||
        strcmp(argv[4], "root") || strcmp(argv[5], "--") || strcmp(argv[6], "/usr/bin/example") ||
        strcmp(argv[8], "one argument; $HOME"))
        return 21;
    char byte;
    if (read(0, &byte, 1) != 0 || getenv("HOME")) return 22;
    if (!strcmp(argv[7], "nopass")) {
        puts("PASSWORDLESS");
        return 0;
    }
    if (!strcmp(argv[7], "verbose")) {
        for (int i = 0; i < 10000; i++)
            putchar('A' + i % 26);
        return 0;
    }
    const char *path = getenv("SUDO_ASKPASS");
    if (!path) return 23;
    int ends[2];
    if (pipe(ends)) return 24;
    pid_t pid = fork();
    if (pid < 0) return 25;
    if (!pid) {
        close(ends[0]);
        dup2(ends[1], 1);
        close(ends[1]);
        execl(path, path, "Test password", (char *)NULL);
        _exit(127);
    }
    close(ends[1]);
    char buf[256] = {0};
    ssize_t n = read(ends[0], buf, sizeof(buf) - 1);
    int status;
    waitpid(pid, &status, 0);
    if (n < 1 || status || strcmp(buf, "Test-only-P4ss!\n")) return 26;
    puts("APPROVED ONCE");
    return 0;
}
