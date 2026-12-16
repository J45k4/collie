// Local state-machine checks. No executable can be launched by this harness.
#define COLLIE_TEST_SUDO "/dev/null"
#include "../../desktop/admin/broker.c"
#include <assert.h>

int main(void) {
    time_t start = time(NULL);
    X509 *leaf = X509_new();
    assert(leaf && ASN1_TIME_set(X509_getm_notBefore(leaf), start));
    assert(ASN1_TIME_set(X509_getm_notAfter(leaf), start + 10));
    assert(!valid_at(leaf, start - 1) && valid_at(leaf, start));
    assert(valid_at(leaf, start + 9) && !valid_at(leaf, start + 10));
    X509_free(leaf);

    assert(!stat("/proc/self/exe", &trusted_helper));
    struct stat replaced = trusted_helper;
    assert(same_helper(&replaced));
    replaced.st_ino++;
    assert(!same_helper(&replaced));
    replaced = trusted_helper;
    replaced.st_ctim.tv_sec++;
    assert(!same_helper(&replaced));

    int pair[2];
    assert(!socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0, pair));
    channel = pair[0];
    const char valid[] = "/usr/bin/example\0argument\0\0quotes\"\\";
    assert(!admin_begin("ls", 3, "Relative executable"));
    assert(!admin_begin("/tool\0\n", 8, "Hidden argument"));
    assert(!admin_begin("/tool", 6, "Unsafe\rreason"));
    assert(!admin_begin(valid, sizeof(valid) - 1, "No terminator"));
    assert(admin_begin(valid, sizeof(valid), "Test"));
    assert(!strcmp(command, "[\"/usr/bin/example\", \"argument\", \"\", \"quotes\\\"\\\\\"]"));
    assert(!admin_begin(valid, sizeof(valid), "Busy"));
    assert(!decide(PHONE, APPROVE, challenge + 1, NULL, 0));
    deadline = now() - 1;
    progress();
    assert(phase == FINISHED && !challenge && strstr(failure, "expired"));
    admin_end();
    assert(!*command && !*report && !*failure);
    const unsigned char pass[] = "synthetic";
    phase = PASSWORD;
    owner = LOCAL;
    challenge = 10;
    assert(!decide(PHONE, AUTHENTICATE, 10, pass, 9));
    assert(!decide(LOCAL, AUTHENTICATE, 9, pass, 9));
    assert(!decide(LOCAL, AUTHENTICATE, 10, pass, 0));
    assert(!decide(LOCAL, AUTHENTICATE, 10, pass, sizeof(pass)));
    assert(decide(PHONE, DENY, 10, NULL, 0));
    assert(!decide(LOCAL, AUTHENTICATE, 10, pass, 9));
    admin_end();
    close(pair[0]);
    close(pair[1]);
    puts("PASS certificate boundaries, argument validation, expiry, cancellation and credential ownership");
    return 0;
}
