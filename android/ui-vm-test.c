/* Freestanding ARM64 test driver for the cached custom UI bytecode VM. */
typedef unsigned char B;
extern long collie_ui_vm_call(const B *, long, long, const char *, long, char *, long);
static B image[16777216];
static char input[8388609], output[8388609];
static long raw(long n, long a, long b, long c, long d) {
    register long x8 __asm__("x8") = n, x0 __asm__("x0") = a, x1 __asm__("x1") = b,
                     x2 __asm__("x2") = c, x3 __asm__("x3") = d;
    __asm__ volatile("svc #0" : "+r"(x0) : "r"(x8), "r"(x1), "r"(x2), "r"(x3) : "memory");
    return x0;
}
void start_c(long *sp) {
    long argc = *sp;
    char **argv = (char **)(sp + 1);
    if (argc < 2)
        raw(93, 2, 0, 0, 0);
    long fd = raw(56, -100, (long)argv[1], 0, 0);
    if (fd < 0)
        raw(93, 3, 0, 0, 0);
    long image_size = 0;
    while (image_size < 16777216) {
        long n = raw(63, fd, (long)image + image_size, 16777216 - image_size, 0);
        if (n <= 0)
            break;
        image_size += n;
    }
    raw(57, fd, 0, 0, 0);
    long op = 11;
    if (argc > 2) {
        op = 0;
        for (const char *d = argv[2]; *d >= '0' && *d <= '9'; d++)
            op = op * 10 + *d - '0';
    }
    long size = 0;
    while (size < 8388608) {
        long n = raw(63, 0, (long)input + size, 8388608 - size, 0);
        if (n <= 0)
            break;
        size += n;
    }
    long n = collie_ui_vm_call(image, image_size, op, input, size, output, 8388608);
    if (n > 0)
        raw(64, 1, (long)output, n, 0);
    raw(93, n < 0 ? 1 : 0, 0, 0, 0);
    for (;;) {
    }
}
__asm__(".text\n.global _start\n_start:\nmov x0,sp\nbl start_c\n");
