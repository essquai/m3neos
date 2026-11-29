/* wx8.c: stdio and pipeline probe for the IOWait/IOAlertWait design.
 *
 * Question: can the Intermittent read/write pattern of FilePosix.m3 (set O_NONBLOCK,
 * try, on EAGAIN wait for readiness) work on fds 0, 1, 2 under Wasmer, when they are
 * pipes or files? And what happens when the reader of our stdout/stderr is slow or gone?
 *
 * One mode per process (argv[1]); wx8.sh sets up the pipelines around each mode.
 * The report goes to the fd that is NOT under test (stderr, or stdout for the stderr
 * modes) so that it never mixes with the test traffic.
 *
 *   flags            fstat, F_GETFL, F_SETFL O_NONBLOCK on fds 0, 1, 2
 *   stdin  KIND      KIND = pipe (data after 1 s, EOF after 2 s), null, or file ("hello"),
 *                    or pipepoll: like pipe, but poll first and read only when poll says ready
 *   wr1 | wr2        write 512 KiB to stdout / stderr while the reader is slow
 *   wr1p | wr2p      the same in 4096-byte pieces, each after poll(POLLOUT) says writable
 *   wc1 | wc2        write to stdout / stderr after the reader has gone away
 *   atomic0          memory.atomic.wait32 with 0, 1 ms and 50 ms timeouts
 *
 * Never uses a zero timeout with poll or sleep: on Wasmer that hangs (see wx6).
 */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static int rep = 2;       /* report fd */
static int fails = 0;

static void say(const char *fmt, ...) {
    char b[600];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(b, sizeof b, fmt, ap);
    va_end(ap);
    if (n < 0) return;
    if (n > (int) sizeof b - 1) n = (int) sizeof b - 1;
    (void) !write(rep, b, (size_t) n);
}

static int64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t) ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static void expect(int ok, const char *what) {
    say("    expect: %-74s %s\n", what, ok ? "yes" : "NO");
    if (!ok) fails++;
}

static const char *ftype(const struct stat *st) {
    if (S_ISREG(st->st_mode)) return "regular";
    if (S_ISCHR(st->st_mode)) return "char";
    if (S_ISDIR(st->st_mode)) return "dir";
    if (S_ISSOCK(st->st_mode)) return "socket";
    if (S_ISFIFO(st->st_mode)) return "fifo";
    return "other";
}

static const char *evs(short r, char *out) {
    out[0] = 0;
    if (r & POLLIN)   strcat(out, "IN ");
    if (r & POLLOUT)  strcat(out, "OUT ");
    if (r & POLLERR)  strcat(out, "ERR ");
    if (r & POLLHUP)  strcat(out, "HUP ");
    if (r & POLLNVAL) strcat(out, "NVAL ");
    if (!out[0]) strcpy(out, "-");
    return out;
}

/* poll on one fd, never with a zero timeout */
static int pollms(int fd, short ev, int ms, short *re, int64_t *took) {
    struct pollfd p;
    p.fd = fd; p.events = ev; p.revents = 0;
    int64_t t = now_ms();
    int r = poll(&p, 1, ms < 1 ? 1 : ms);
    *took = now_ms() - t;
    *re = p.revents;
    return r;
}

static void m_flags(void) {
    for (int fd = 0; fd < 3; fd++) {
        struct stat st;
        int s = fstat(fd, &st);
        int es = errno;
        int f0 = fcntl(fd, F_GETFL);
        int rs = fcntl(fd, F_SETFL, f0 | O_NONBLOCK);
        int er = errno;
        int f1 = fcntl(fd, F_GETFL);
        fcntl(fd, F_SETFL, f0);
        say("  fd %d: fstat=%d(%d) type=%s  F_GETFL=0x%x  set NONBLOCK rc=%d(errno %d)  GETFL after=0x%x\n",
            fd, s, s ? es : 0, s ? "?" : ftype(&st), f0, rs, rs ? er : 0, f1);
        expect(rs == 0 && (f1 & O_NONBLOCK), fd == 0 ? "O_NONBLOCK can be set on stdin and reads back"
                                          : fd == 1 ? "O_NONBLOCK can be set on stdout and reads back"
                                                    : "O_NONBLOCK can be set on stderr and reads back");
    }
}

static void m_stdin_poll(void) {
    short re; char ev[40]; int64_t took;
    char b[64];
    int r = pollms(0, POLLIN, 5000, &re, &took);
    say("  poll(POLLIN, 5 s) first: rc=%d revents=%s took %lld ms\n", r, evs(re, ev), (long long) took);
    expect(r == 1 && took >= 500 && took <= 1800, "poll on stdin wakes when the producer writes (about 1 s)");
    int64_t t = now_ms();
    ssize_t n = read(0, b, sizeof b);
    int64_t d = now_ms() - t;
    say("  read after poll: rc=%zd took %lld ms\n", n, (long long) d);
    expect(n == 5 && !memcmp(b, "hello", 5) && d < 100, "the read after a ready poll returns the data without waiting");
    r = pollms(0, POLLIN, 5000, &re, &took);
    say("  poll(POLLIN, 5 s) for EOF: rc=%d revents=%s took %lld ms\n", r, evs(re, ev), (long long) took);
    expect(r == 1 && took >= 300 && took <= 2500, "poll wakes when the producer closes (about 1 s later)");
    t = now_ms();
    n = read(0, b, sizeof b);
    d = now_ms() - t;
    say("  read at EOF: rc=%zd took %lld ms\n", n, (long long) d);
    expect(n == 0 && d < 100, "read returns 0 after the producer closed, without waiting");
}

static void m_stdin(const char *kind) {
    short re; char ev[40]; int64_t took;
    if (!strcmp(kind, "pipepoll")) { m_stdin_poll(); return; }
    int fl = fcntl(0, F_GETFL);
    int rs = fcntl(0, F_SETFL, fl | O_NONBLOCK);
    say("  stdin kind=%s: set O_NONBLOCK rc=%d\n", kind, rs);
    char b[64];
    int64_t t0 = now_ms();
    ssize_t n = read(0, b, sizeof b);
    int e = errno;
    int64_t d = now_ms() - t0;
    say("  first read: rc=%zd errno=%d took %lld ms\n", n, n < 0 ? e : 0, (long long) d);

    if (!strcmp(kind, "pipe")) {
        expect(n < 0 && e == EAGAIN && d < 300, "non-blocking read on an empty pipe: -1, EAGAIN, no waiting");
        if (n < 0 && e == EAGAIN) {
            int r = pollms(0, POLLIN, 5000, &re, &took);
            say("  poll(POLLIN, 5 s): rc=%d revents=%s took %lld ms\n", r, evs(re, ev), (long long) took);
            expect(r == 1 && took >= 500 && took <= 1800, "poll wakes when the producer writes (about 1 s)");
            n = read(0, b, sizeof b);
            e = errno;
            say("  read after poll: rc=%zd\n", n);
            expect(n == 5 && !memcmp(b, "hello", 5), "the data is read");
            r = pollms(0, POLLIN, 5000, &re, &took);
            say("  poll(POLLIN, 5 s) for EOF: rc=%d revents=%s took %lld ms\n", r, evs(re, ev), (long long) took);
            expect(r == 1 && took >= 300 && took <= 2500, "poll wakes when the producer closes (about 1 s later)");
            n = read(0, b, sizeof b);
            say("  read at EOF: rc=%zd\n", n);
            expect(n == 0, "read returns 0 after the producer closed");
        } else {
            say("  (read did not return EAGAIN; rest of the pipe sequence skipped)\n");
        }
    } else if (!strcmp(kind, "null")) {
        expect(n == 0, "read on /dev/null returns 0 at once");
        int r = pollms(0, POLLIN, 100, &re, &took);
        say("  poll(POLLIN, 100 ms): rc=%d revents=%s took %lld ms\n", r, evs(re, ev), (long long) took);
        expect(r == 1 && took < 50, "poll on /dev/null reports ready at once");
    } else { /* file */
        expect(n == 5 && !memcmp(b, "hello", 5), "read on a regular file returns the data at once");
        int r = pollms(0, POLLIN, 100, &re, &took);
        say("  poll(POLLIN, 100 ms): rc=%d revents=%s took %lld ms\n", r, evs(re, ev), (long long) took);
        expect(r == 1 && took < 50, "poll on a regular file reports ready at once");
        n = read(0, b, sizeof b);
        expect(n == 0, "the next read returns 0 (EOF)");
    }
}

static char wbuf[65536];

static void m_wr(int fd, int usepoll) {
    rep = fd == 1 ? 2 : 1;
    memset(wbuf, 'x', sizeof wbuf);
    int fl = fcntl(fd, F_GETFL);
    int rs = fcntl(fd, F_SETFL, fl | O_NONBLOCK);
    say("  fd %d: set O_NONBLOCK rc=%d\n", fd, rs);
    size_t total = 524288, done = 0, piece = usepoll ? 4096 : sizeof wbuf;
    int eagain = 0, polls = 0, failed = 0, slowpolls = 0;
    int64_t maxw = 0, pollwait = 0, t0 = now_ms();
    while (done < total) {
        size_t want = total - done;
        if (want > piece) want = piece;
        if (usepoll) {
            short pre; int64_t ptook;
            int pr = pollms(fd, POLLOUT, 10000, &pre, &ptook);
            pollwait += ptook;
            if (ptook > 50) slowpolls++;
            if (pr <= 0 || !(pre & POLLOUT)) { say("  poll(POLLOUT) gave rc=%d revents=0x%x, stopping\n", pr, pre); failed = 1; break; }
        }
        int64_t t = now_ms();
        ssize_t n = write(fd, wbuf, want);
        int e = errno;
        int64_t d = now_ms() - t;
        if (d > maxw) maxw = d;
        if (n > 0) {
            done += (size_t) n;
        } else if (n < 0 && (e == EAGAIN || e == EWOULDBLOCK)) {
            short re; int64_t took;
            eagain++;
            int r = pollms(fd, POLLOUT, 10000, &re, &took);
            pollwait += took;
            polls++;
            if (r <= 0) { say("  poll(POLLOUT) gave %d, stopping\n", r); failed = 1; break; }
        } else {
            say("  write failed: rc=%zd errno=%d after %zu bytes\n", n, n < 0 ? e : 0, done);
            failed = 1;
            break;
        }
    }
    int64_t total_ms = now_ms() - t0;
    say("  wrote %zu of %zu bytes in %lld ms; EAGAIN %d times; poll waits %d (%lld ms in all); longest single write() %lld ms\n",
        done, total, (long long) total_ms, eagain, polls, (long long) pollwait, (long long) maxw);
    expect(!failed && done == total, "all bytes are accepted in the end");
    if (usepoll) {
        say("  poll(POLLOUT) held the writer back %d time(s) for over 50 ms\n", slowpolls);
        expect(maxw < 300, "no single write() blocked for long after a ready poll");
        expect(total_ms >= 1500, "the slow reader held the writer up in poll, not in write");
        return;
    }
    if (eagain > 0)
        say("  verdict: back-pressure is reported as EAGAIN; the wait-for-readiness loop works on this fd\n");
    else if (total_ms >= 1500)
        say("  verdict: NO EAGAIN, and the writer was held up %lld ms: a write blocks inside the host\n", (long long) total_ms);
    else
        say("  verdict: no back-pressure seen at all (the host buffered 512 KiB); try a bigger total\n");
}

static void m_wc(int fd) {
    rep = fd == 1 ? 2 : 1;
    memset(wbuf, 'y', sizeof wbuf);
    int fl = fcntl(fd, F_GETFL);
    int rs = fcntl(fd, F_SETFL, fl | O_NONBLOCK);
    say("  fd %d: set O_NONBLOCK rc=%d; the reader has already gone away\n", fd, rs);
    int err = 0, iter = 0;
    int64_t t0 = now_ms();
    for (iter = 0; iter < 50; iter++) {
        ssize_t n = write(fd, wbuf, 1024);
        if (n < 0) { err = errno; break; }
        usleep(20000);
    }
    say("  first failure: errno=%d after %d writes, %lld ms\n", err, iter, (long long) (now_ms() - t0));
    expect(err == EPIPE, "write to a pipe whose reader is gone fails with EPIPE");
    short re; char ev[40]; int64_t took;
    int r = pollms(fd, POLLOUT, 100, &re, &took);
    say("  poll(POLLOUT, 100 ms) afterwards: rc=%d revents=%s took %lld ms\n", r, evs(re, ev), (long long) took);
    say("  info: poll %s the lost reader\n", (re & (POLLERR | POLLHUP)) ? "reports" : "does NOT report");
}

static int32_t cell = 7;

static void m_atomic0(void) {
    int64_t t = now_ms();
    int r = __builtin_wasm_memory_atomic_wait32(&cell, 7, 0);
    int64_t d = now_ms() - t;
    say("  wait32(match, 0 ns): rc=%d took %lld ms\n", r, (long long) d);
    expect(r == 2 && d < 100, "a 0 ns timeout returns 'timed out' (2) at once");
    r = __builtin_wasm_memory_atomic_wait32(&cell, 8, 0);
    say("  wait32(mismatch, 0 ns): rc=%d\n", r);
    expect(r == 1, "a mismatch returns 'not equal' (1)");
    t = now_ms();
    r = __builtin_wasm_memory_atomic_wait32(&cell, 7, 1000000LL);
    d = now_ms() - t;
    say("  wait32(match, 1 ms): rc=%d took %lld ms\n", r, (long long) d);
    expect(r == 2 && d < 200, "a 1 ms timeout returns 'timed out' promptly");
    t = now_ms();
    r = __builtin_wasm_memory_atomic_wait32(&cell, 7, 50000000LL);
    d = now_ms() - t;
    say("  wait32(match, 50 ms): rc=%d took %lld ms\n", r, (long long) d);
    expect(r == 2 && d >= 30 && d < 300, "a 50 ms timeout takes about 50 ms");
}

int main(int argc, char **argv) {
    const char *mode = argc > 1 ? argv[1] : "";
    if (!strcmp(mode, "wr1") || !strcmp(mode, "wc1") || !strcmp(mode, "wr1p")) rep = 2;
    else if (!strcmp(mode, "wr2") || !strcmp(mode, "wc2") || !strcmp(mode, "wr2p")) rep = 1;
    say("wx8 mode %s%s%s\n", mode, argc > 2 ? " " : "", argc > 2 ? argv[2] : "");
    if (!strcmp(mode, "flags")) m_flags();
    else if (!strcmp(mode, "stdin")) m_stdin(argc > 2 ? argv[2] : "pipe");
    else if (!strcmp(mode, "wr1")) m_wr(1, 0);
    else if (!strcmp(mode, "wr2")) m_wr(2, 0);
    else if (!strcmp(mode, "wr1p")) m_wr(1, 1);
    else if (!strcmp(mode, "wr2p")) m_wr(2, 1);
    else if (!strcmp(mode, "wc1")) m_wc(1);
    else if (!strcmp(mode, "wc2")) m_wc(2);
    else if (!strcmp(mode, "atomic0")) m_atomic0();
    else { say("usage: wx8 flags | stdin pipe|null|file|pipepoll | wr1 | wr2 | wr1p | wr2p | wc1 | wc2 | atomic0\n"); return 2; }
    rep = (!strcmp(mode, "wr2") || !strcmp(mode, "wc2") || !strcmp(mode, "wr2p")) ? 1 : 2;
    say("wx8: done (%d expectation(s) did not hold)\n", fails);
    return 0;
}
