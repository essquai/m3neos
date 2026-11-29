/* ni1.c -- sandbox harness for the neos I/O reactor (nior.c) on wasm32 / Wasmer.
   Real nior.c, nsyn.c, WasixNet.c; stubbed nthr_safe_begin/end (no collector here).
   Modes: pipe | react */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <fcntl.h>
#include <pthread.h>
#include <poll.h>
#include <time.h>
#include <stdint.h>
#include "nsyn.h"
#include "nior.h"

extern int m3_wasix_pipe(int fds[2]);
#ifdef __wasi__
#define MKPIPE(f) m3_wasix_pipe(f)
#else
#define MKPIPE(f) pipe(f)
#endif

static int fails;
#define CHECK(c, ...) do { if (c) printf("ok   "); else { printf("FAIL "); fails++; } printf(__VA_ARGS__); printf("\n"); } while (0)

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }
static void msleep(int ms) { struct timespec t = { ms / 1000, (ms % 1000) * 1000000L }; nanosleep(&t, NULL); }

/* the waiter protocol of WThread.m3, in C: register, lock own syn, loop on result/timeout */
static int wait_fd(int fd, int write, double timeout, double *took) {
    nsyn_lock_t syn; nior_node *n; int r; double t0 = now(), end = timeout < 0 ? 1e18 : t0 + timeout;
    nsyn_init(&syn);
    n = nior_add(fd, write, &syn);
    if (n == NULL) return -1;
    nsyn_lock(&syn);
    for (;;) {
        double left;
        r = nior_result(n);
        if (r != NIOR_NONE) break;
        left = end - now();
        if (left <= 0) break;
        {   uint32_t seq = atomic_load(&syn.cond_seq);
            int64_t ns = timeout < 0 ? -1 : (int64_t)(left * 1e9);
            nsyn_unlock(&syn);
            nsyn_arch_wait32(&syn.cond_seq, seq, ns);
            nsyn_lock(&syn);
        }
    }
    nsyn_unlock(&syn);
    nior_remove(n);
    if (took) *took = now() - t0;
    return r;
}

static void *reactor_main(void *a) { (void) a; nior_loop(); return NULL; }
static void start_reactor(void) {
    pthread_t t;
    if (nior_claim()) { pthread_create(&t, NULL, reactor_main, NULL); pthread_detach(t); }
}

/* ---- pipe questions ---- */
static int mode_pipe(void) {
    int f[2], r; char b[16]; ssize_t k; int fl;
    CHECK(MKPIPE(f) == 0, "pipe() made fds %d %d", f[0], f[1]);
    fl = fcntl(f[0], F_GETFL, 0);
    printf("info F_GETFL read end = 0x%x\n", fl);
    k = write(f[1], "abc", 3);
    CHECK(k == 3, "write 3 bytes returned %zd", k);
    k = read(f[0], b, sizeof b);
    CHECK(k == 3, "read(16) after 3 bytes returned %zd (short read)", k);
    r = fcntl(f[0], F_SETFL, fl | O_NONBLOCK);
    fl = fcntl(f[0], F_GETFL, 0);
    printf("info F_SETFL O_NONBLOCK returned %d, reads back 0x%x (%s)\n", r, fl, (fl & O_NONBLOCK) ? "sticks" : "ignored");
    { struct pollfd p = { f[0], POLLIN, 0 }; r = poll(&p, 1, 1); printf("info poll empty pipe: r=%d revents=0x%x\n", r, p.revents); }
    if (fl & O_NONBLOCK) { k = read(f[0], b, 1); printf("info nonblocking read of empty pipe: %zd errno %d\n", k, errno); }
    else printf("info nonblocking flag ignored: not reading an empty pipe (would block)\n");
    write(f[1], "x", 1); close(f[1]);
    { struct pollfd p = { f[0], POLLIN, 0 }; r = poll(&p, 1, 1); printf("info poll data+closed writer: r=%d revents=0x%x\n", r, p.revents); }
    k = read(f[0], b, sizeof b); printf("info read data: %zd\n", k);
    { struct pollfd p = { f[0], POLLIN, 0 }; r = poll(&p, 1, 1); printf("info poll drained+closed writer: r=%d revents=0x%x\n", r, p.revents); }
    k = read(f[0], b, sizeof b); printf("info read at EOF: %zd\n", k);
    return fails;
}

/* ---- reactor tests ---- */
struct wr { int fd; int delay; };
static void *writer(void *a) { struct wr *w = a; msleep(w->delay); write(w->fd, "z", 1); return NULL; }
struct wt { int fd, write; double timeout; int res; double took; };
static void *waiter(void *a) { struct wt *w = a; w->res = wait_fd(w->fd, w->write, w->timeout, &w->took); return NULL; }

static int mode_react(void) {
    int f[2], g[2], r; double took; pthread_t th; struct wr w; char b[8];
    start_reactor();
    MKPIPE(f); MKPIPE(g);

    r = nior_probe(f[0], 0);
    CHECK(r == NIOR_NONE, "probe on empty pipe is NONE (%d)", r);
    r = nior_probe(f[1], 1);
    CHECK(r == NIOR_READY, "probe on write end is READY (%d)", r);
    r = nior_probe(9999, 0);
    CHECK(r == NIOR_ERROR, "probe on a bad fd is ERROR (%d)", r);

    r = wait_fd(f[0], 0, 0.15, &took);
    CHECK(r == NIOR_NONE && took >= 0.14 && took < 0.5, "timeout: none after %.3f s", took);

    w.fd = f[1]; w.delay = 100; pthread_create(&th, NULL, writer, &w);
    r = wait_fd(f[0], 0, 5.0, &took);
    pthread_join(th, NULL);
    CHECK(r == NIOR_READY && took >= 0.09 && took < 1.0, "woken by data after %.3f s", took);
    read(f[0], b, sizeof b);

    r = wait_fd(f[1], 1, 5.0, &took);
    CHECK(r == NIOR_READY && took < 0.5, "writable at once (%.3f s)", took);

    r = wait_fd(9999, 0, 2.0, &took);
    CHECK(r == NIOR_ERROR && took < 1.0, "bad fd gives ERROR (%d) after %.3f s", r, took);

    /* HUP: close the writer while a waiter blocks */
    w.fd = g[1]; w.delay = 100;
    { struct wt t = { g[0], 0, 5.0, 0, 0 }; pthread_t tw; pthread_create(&tw, NULL, waiter, &t);
      msleep(100); close(g[1]); pthread_join(tw, NULL);
      CHECK(t.res == NIOR_READY && t.took < 1.0, "HUP counts as READY (%d) after %.3f s", t.res, t.took); }

    /* many waiters, each on its own pipe, woken together */
    {   enum { N = 24 }; int p[N][2]; struct wt t[N]; pthread_t tw[N]; int i, ok = 0; double t0;
        for (i = 0; i < N; i++) { MKPIPE(p[i]); t[i].fd = p[i][0]; t[i].write = 0; t[i].timeout = 10; pthread_create(&tw[i], NULL, waiter, &t[i]); }
        msleep(200);
        t0 = now();
        for (i = 0; i < N; i++) write(p[i][1], "q", 1);
        for (i = 0; i < N; i++) { pthread_join(tw[i], NULL); if (t[i].res == NIOR_READY) ok++; }
        CHECK(ok == N && now() - t0 < 2.0, "%d of %d waiters woken in %.3f s", ok, N, now() - t0);
        for (i = 0; i < N; i++) { close(p[i][0]); close(p[i][1]); }
    }

    /* a waiter that sits inside its critical section (as a parked thread would) while data
       arrives: the reactor must neither block on it nor stop serving others */
    {   nsyn_lock_t held; nior_node *hn; int k[2], m[2], r1; double t0, tt;
        MKPIPE(k); MKPIPE(m);
        nsyn_init(&held);
        hn = nior_add(k[0], 0, &held);
        nsyn_lock(&held);                       /* parked in the critical section */
        write(k[1], "h", 1);
        msleep(100);
        { struct wr ww = { m[1], 50 }; pthread_t tt2; pthread_create(&tt2, NULL, writer, &ww);
          t0 = now(); r1 = wait_fd(m[0], 0, 5.0, &tt); pthread_join(tt2, NULL);
          CHECK(r1 == NIOR_READY && tt < 1.0, "other waiters served while one holds its lock (%.3f s)", tt); (void) t0; }
        CHECK(nior_result(hn) == NIOR_NONE, "held waiter has no result yet");
        nsyn_unlock(&held);
        msleep(100);
        nsyn_lock(&held);
        r1 = nior_result(hn);
        nsyn_unlock(&held);
        CHECK(r1 == NIOR_READY, "held waiter gets its result once it lets go (%d)", r1);
        nior_remove(hn);
    }

    /* churn: one waiter registers while others come and go; the wake pipe must not lose adds */
    {   enum { ROUNDS = 200 }; int i, ok = 0; int h[2]; MKPIPE(h);
        for (i = 0; i < ROUNDS; i++) {
            struct wt t = { h[0], 0, 0.02, 0, 0 };
            r = wait_fd(h[0], 0, 0.01, NULL); (void) t;
            if (r == NIOR_NONE) ok++;
        }
        CHECK(ok == ROUNDS, "%d of %d short timeouts clean", ok, ROUNDS);
        { struct wr ww = { h[1], 50 }; pthread_t tt; pthread_create(&tt, NULL, writer, &ww);
          r = wait_fd(h[0], 0, 5.0, &took); pthread_join(tt, NULL);
          CHECK(r == NIOR_READY && took < 1.0, "reactor still answers after churn (%.3f s)", took); }
    }
    return fails;
}

int main(int argc, char **argv) {
    int r;
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc < 2) { fprintf(stderr, "usage: ni1 pipe|react\n"); return 2; }
    r = strcmp(argv[1], "pipe") == 0 ? mode_pipe() : mode_react();
    printf("%s: %d failure(s)\n", argv[1], r);
    fflush(stdout);
    if (getenv("NI1_LINGER")) msleep(500);
    _exit(r ? 1 : 0);          /* the reactor thread never ends */
}
