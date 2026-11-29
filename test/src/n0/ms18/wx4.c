/* wx4.c: do blocking WASIX socket calls in a spawned thread leave the other threads alone?
 * Uses our own thread start (thr.s, as in nthr_wasi.s) and raw WASIX imports. Needs --net.
 *
 * MODE 1: thread blocks in UDP recv_from;   main wakes it by sending a datagram
 * MODE 2: thread blocks in TCP accept_v2;   main wakes it by connecting
 * MODE 4: thread blocks in TCP accept_v2;   main returns from main() while it is blocked
 *         (does the process exit promptly?)
 * Teardown probes, reported as INFO (never a failure): can a blocked call be woken
 * without data, by another thread closing the fd or shutting the socket down?
 * MODE 3: UDP recv_from, main calls close(fd)
 * MODE 5: TCP accept,    main calls close(fd)
 * MODE 6: TCP accept,    main calls sock_shutdown(RD)
 * MODE 7: UDP recv_from, main calls sock_shutdown(RD)
 * Pipes (fd_pipe), no network involved:
 * MODE 8:  thread blocks in read(pipe);  main wakes it by writing        (PASS/FAIL)
 * MODE 9:  thread blocks in read(pipe);  main closes the write end (EOF) (PASS/FAIL)
 * MODE 10: thread blocks in read(pipe);  main closes the read end        (INFO)
 * MODE 11: thread blocks in poll() on {UDP socket, pipe}; main writes to the pipe (PASS/FAIL)
 *          (the classic select-loop wake-up: one blocking call, woken through a pipe)
 *
 * While the thread is blocked, main checks that it keeps running (a counter advances),
 * that memory.grow succeeds, and that the thread is still blocked (state 1) until woken.
 * The thread never touches libc stdio; it reports through atomics and main prints.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <poll.h>
#ifndef MODE
#define MODE 1
#endif
#define UDP (MODE == 1 || MODE == 3 || MODE == 7 || MODE == 11)
#define PIPE (MODE >= 8)
#define PROBE (MODE == 3 || MODE == 5 || MODE == 6 || MODE == 7 || MODE == 10)
#define WX(n) __attribute__((__import_module__("wasix_32v1"), __import_name__(n)))
extern int32_t wx_sock_open(int32_t af, int32_t ty, int32_t pr, int32_t out)           WX("sock_open");
extern int32_t wx_sock_bind(int32_t fd, int32_t addr)                                   WX("sock_bind");
extern int32_t wx_sock_listen(int32_t fd, int32_t backlog)                              WX("sock_listen");
extern int32_t wx_sock_accept(int32_t fd, int32_t flags, int32_t retfd, int32_t retaddr) WX("sock_accept_v2");
extern int32_t wx_sock_connect(int32_t fd, int32_t addr)                                WX("sock_connect");
extern int32_t wx_sock_addr_local(int32_t fd, int32_t out)                              WX("sock_addr_local");
extern int32_t wx_sock_recv_from(int32_t fd, int32_t iov, int32_t n, int32_t fl, int32_t rsz, int32_t rfl, int32_t raddr) WX("sock_recv_from");
extern int32_t wx_sock_send_to(int32_t fd, int32_t iov, int32_t n, int32_t fl, int32_t addr, int32_t rsz) WX("sock_send_to");
extern int32_t wx_sock_shutdown(int32_t fd, int32_t how)  __attribute__((__import_module__("wasi_snapshot_preview1"), __import_name__("sock_shutdown")));
extern int32_t wx_fd_pipe(int32_t rd, int32_t wr) WX("fd_pipe");
extern int32_t wasi_thread_spawn(void *arg) __attribute__((__import_module__("wasi"), __import_name__("thread-spawn")));
extern void __wasm_init_tls(void *);

typedef struct { uint8_t tag; uint8_t pad; uint16_t port; uint8_t ip[4]; uint8_t rest[102]; } addr_t;
_Static_assert(sizeof(addr_t) == 110, "wasix addr_port size");
typedef struct { uint32_t buf, len; } iov_t;

typedef struct ctx {
    uint32_t stack_top;   /* offset 0: read by wasi_thread_start */
    uint32_t ended;       /* offset 4 */
    void *tls_base;
    void (*fn)(void *);
    void *arg;
} ctx_t;

__attribute__((visibility("hidden")))
void thr_main(int tid, ctx_t *c) { (void) tid; __wasm_init_tls(c->tls_base); c->fn(c->arg); }

static volatile int32_t state;       /* 0 new, 1 about to block / blocked, 2 returned */
static volatile int32_t t_err = -1, t_n = -1, t_fd = -1;
static int32_t lfd = -1, prd = -1, pwr = -1;             /* listening or bound socket */
static addr_t  laddr;
static char    rbuf[64];

static void worker(void *arg) {
    (void) arg;
    __atomic_store_n(&state, 1, __ATOMIC_SEQ_CST);
#if MODE == 8 || MODE == 9 || MODE == 10
    char pb[8]; ssize_t pn = read(prd, pb, sizeof pb);
    int32_t e = (pn < 0) ? 1 : 0; t_n = (int32_t) pn;
#elif MODE == 11
    struct pollfd pf[2] = { { lfd, POLLIN, 0 }, { prd, POLLIN, 0 } };
    int pr = poll(pf, 2, -1);
    int32_t e = (pr < 0) ? 1 : 0; t_n = pr; t_fd = (pf[1].revents & POLLIN) ? 1 : 0;
#elif UDP
    iov_t v = { (uint32_t)(uintptr_t) rbuf, sizeof rbuf - 1 };
    int32_t n = 0; uint16_t rf = 0; addr_t from;
    int32_t e = wx_sock_recv_from(lfd, (int32_t)(intptr_t)&v, 1, 0, (int32_t)(intptr_t)&n, (int32_t)(intptr_t)&rf, (int32_t)(intptr_t)&from);
    t_n = n;
#else
    int32_t nfd = -1; addr_t from;
    int32_t e = wx_sock_accept(lfd, 0, (int32_t)(intptr_t)&nfd, (int32_t)(intptr_t)&from);
    t_fd = nfd;
#endif
    t_err = e;
    __atomic_store_n(&state, 2, __ATOMIC_SEQ_CST);
}

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }
static void nap(int ms) { struct timespec t = { ms / 1000, (ms % 1000) * 1000000L }; nanosleep(&t, 0); }
#define LOG(...) do { printf(__VA_ARGS__); printf("\n"); fflush(stdout); } while (0)

int main(void) {
    int ok = 1;
    LOG("main: MODE %d", MODE);
    int32_t e = 0;
    addr_t la; memset(&la, 0, sizeof la);
#if MODE == 11 || MODE < 8
    int32_t sty = UDP ? 2 : 1, spr = UDP ? 17 : 6;
    e = wx_sock_open(1, sty, spr, (int32_t)(intptr_t)&lfd);
    LOG("main: sock_open errno=%d fd=%d", e, lfd);
    memset(&laddr, 0, sizeof laddr);
    laddr.tag = 1; laddr.port = 0; laddr.ip[0] = 127; laddr.ip[3] = 1;
    e = wx_sock_bind(lfd, (int32_t)(intptr_t)&laddr);
    LOG("main: bind errno=%d", e);
#if !UDP
    e = wx_sock_listen(lfd, 4);
    LOG("main: listen errno=%d", e);
#endif
    e = wx_sock_addr_local(lfd, (int32_t)(intptr_t)&la);
    LOG("main: addr_local errno=%d tag=%d port=%u (as read) ip=%d.%d.%d.%d", e, la.tag, la.port, la.ip[0], la.ip[1], la.ip[2], la.ip[3]);
    /* Port byte order: addr_local hands the port back with its bytes swapped (what libc's
     * is_wasi_port_ok() probes for); bind/connect/send_to take it in host order.
     * Without this swap, connect and send_to go to the wrong port and nothing ever arrives. */
    la.port = __builtin_bswap16(la.port);
    LOG("main: using port %u for connect/send_to", la.port);
    if (la.ip[0] == 0) { la.ip[0] = 127; la.ip[3] = 1; }   /* wildcard: use loopback to reach it */

#endif
#if PIPE
    e = wx_fd_pipe((int32_t)(intptr_t)&prd, (int32_t)(intptr_t)&pwr);
    LOG("main: fd_pipe errno=%d rfd=%d wfd=%d", e, prd, pwr);
#endif

    ctx_t *c = calloc(1, sizeof *c);
    size_t stack = 64 * 1024;
    c->stack_top = (uint32_t)(uintptr_t) ((char *) malloc(stack) + stack);
    c->tls_base = malloc(__builtin_wasm_tls_size() + 16);
    c->fn = worker;
    int32_t r = wasi_thread_spawn(c);
    LOG("main: thread-spawn returned %d", r);
    if (r <= 0) return 2;

    while (__atomic_load_n(&state, __ATOMIC_SEQ_CST) == 0) nap(1);
    nap(300);                                    /* give it time to actually block */
    int st = __atomic_load_n(&state, __ATOMIC_SEQ_CST);
    LOG("main: after 300 ms thread state=%d (1 = still blocked)  %s", st, st == 1 ? "ok" : "BAD");
    if (st != 1) ok = 0;

    /* main keeps running while the thread is blocked */
    double t0 = now(); int ticks = 0;
    while (now() - t0 < 0.5) { nap(10); ticks++; }
    LOG("main: ran %d ticks in 0.5 s while thread blocked  %s", ticks, ticks > 10 ? "ok" : "BAD");
    if (ticks <= 10) ok = 0;
    int32_t g = __builtin_wasm_memory_grow(0, 16);
    char *big = malloc(1 << 20); if (big) memset(big, 1, 1 << 20);
    LOG("main: memory.grow(16 pages) returned %d, malloc+touch 1 MiB %s  %s", g, big ? "ok" : "FAILED", (g != -1 && big) ? "ok" : "BAD");
    if (g == -1 || !big) ok = 0;
    st = __atomic_load_n(&state, __ATOMIC_SEQ_CST);
    LOG("main: thread state after grow=%d (1 = still blocked)  %s", st, st == 1 ? "ok" : "BAD");
    if (st != 1) ok = 0;

#if MODE == 4
    LOG("main: returning from main() with the thread still blocked");
    LOG("RESULT: %s", ok ? "PASS (if the process now exits promptly)" : "FAIL");
    return ok ? 0 : 1;
#else
    double tw = now();
#if MODE == 1
    const char msg[] = "wake-up";
    iov_t sv = { (uint32_t)(uintptr_t) msg, sizeof msg }; int32_t sent = 0;
    e = wx_sock_send_to(lfd, (int32_t)(intptr_t)&sv, 1, 0, (int32_t)(intptr_t)&la, (int32_t)(intptr_t)&sent);
    LOG("main: send_to (from the same socket) errno=%d sent=%d", e, sent);
#elif MODE == 2
    int32_t cfd = -1;
    e = wx_sock_open(1, 1, 6, (int32_t)(intptr_t)&cfd);
    LOG("main: client sock_open errno=%d fd=%d", e, cfd);
    e = wx_sock_connect(cfd, (int32_t)(intptr_t)&la);
    LOG("main: connect errno=%d", e);
#elif MODE == 8 || MODE == 11
    ssize_t w = write(pwr, "x", 1);
    LOG("main: write(pipe) n=%d", (int) w);
#elif MODE == 9
    e = close(pwr);
    LOG("main: close(write end) rc=%d", e);
#elif MODE == 10
    e = close(prd);
    LOG("main: close(read end) rc=%d", e);
#elif MODE == 3 || MODE == 5
    e = close(lfd);
    LOG("main: close(fd) rc=%d", e);
#else
    e = wx_sock_shutdown(lfd, 1 /* RD */);
    LOG("main: sock_shutdown(RD) errno=%d", e);
#endif
    for (int i = 0; i < (PROBE ? 1000 : 5000) && __atomic_load_n(&state, __ATOMIC_SEQ_CST) != 2; i++) nap(1);
    st = __atomic_load_n(&state, __ATOMIC_SEQ_CST);
#if PROBE
    LOG("main: thread state=%d %.0f ms after the attempt  %s", st, (now() - tw) * 1000, st == 2 ? "woke" : "still blocked");
    if (st == 2) LOG("main: thread call returned errno=%d n=%d fd=%d", t_err, t_n, t_fd);
    LOG("RESULT: INFO %s", st == 2 ? "blocked call WAS woken" : "blocked call was NOT woken");
    return ok ? 0 : 1;
#endif
    LOG("main: thread state=%d %.0f ms after the wake-up  %s", st, (now() - tw) * 1000, st == 2 ? "ok" : "BAD (never woke)");
    if (st != 2) { LOG("RESULT: FAIL"); return 1; }
    LOG("main: thread call returned errno=%d n=%d fd=%d data=\"%.8s\"", t_err, t_n, t_fd, rbuf);
#if MODE == 8
    if (t_err != 0 || t_n != 1) ok = 0;
#elif MODE == 9
    if (t_err != 0 || t_n != 0) ok = 0;      /* EOF */
#elif MODE == 11
    if (t_err != 0 || t_n != 1 || t_fd != 1) ok = 0;   /* one ready fd, the pipe */
#elif MODE == 1
    if (t_err != 0 || t_n != (int32_t) sizeof msg) ok = 0;
#elif MODE == 2
    if (t_err != 0 || t_fd < 0) ok = 0;
#endif
    LOG("RESULT: %s", ok ? "PASS" : "FAIL");
    return ok ? 0 : 1;
#endif
}
