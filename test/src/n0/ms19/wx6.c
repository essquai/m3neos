/* wx6.c: does Wasmer (WASIX sockets) behave the way TCP.m3 / UDPPosix.m3 assume?
 *
 * Single thread, loopback, no blocking calls (every wait is a poll() with a timeout).
 * Each observation is printed; where POSIX defines the behaviour TCP.m3 relies on, a line
 * "expect: ... yes / NO" says whether it holds. Run with --net.
 *
 *   A fcntl(F_SETFL, O_NONBLOCK) on a WASIX socket          (TCP.m3 MakeNonBlocking)
 *   B accept with nothing pending, non-blocking              -> EAGAIN
 *   C non-blocking connect to a live listener                -> EINPROGRESS|0, poll, connect again -> EISCONN
 *   D accept returns the peer address                        (TCP.m3 AcceptFrom)
 *   E FIONREAD and non-blocking read with no data / data     (TCP.m3 EOF, GetBytesFD)
 *   F peer close: POLLIN, read -> 0, write -> error
 *   G connect to a port nobody listens on                    -> ECONNREFUSED (CheckConnect)
 *   H socket options REUSEADDR, NODELAY, KEEPALIVE, LINGER   (TCP.m3 InitFD)
 *   I shutdown(SHUT_WR) on a connected socket, half-close    (TCP.m3 ShutdownOut)
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/socket.h>

/* The wasip1 sysroot hides these; the values are the musl/Linux ones that wasi-libc's getsockopt uses. */
#ifndef SOL_SOCKET
#define SOL_SOCKET 1
#endif
#ifndef SO_ERROR
#define SO_ERROR 4
#endif

#define WX(n) __attribute__((__import_module__("wasix_32v1"), __import_name__(n)))
extern int32_t wx_sock_open(int32_t af, int32_t ty, int32_t pr, int32_t out)               WX("sock_open");
extern int32_t wx_sock_bind(int32_t fd, int32_t addr)                                       WX("sock_bind");
extern int32_t wx_sock_listen(int32_t fd, int32_t backlog)                                  WX("sock_listen");
extern int32_t wx_sock_accept(int32_t fd, int32_t flags, int32_t retfd, int32_t retaddr)    WX("sock_accept_v2");
extern int32_t wx_sock_connect(int32_t fd, int32_t addr)                                    WX("sock_connect");
extern int32_t wx_sock_addr_local(int32_t fd, int32_t out)                                  WX("sock_addr_local");
extern int32_t wx_sock_addr_peer(int32_t fd, int32_t out)                                   WX("sock_addr_peer");
extern int32_t wx_sock_status(int32_t fd, int32_t out)                                      WX("sock_status");
extern int32_t wx_sock_set_opt_flag(int32_t fd, int32_t opt, int32_t val)                   WX("sock_set_opt_flag");
extern int32_t wx_sock_get_opt_flag(int32_t fd, int32_t opt, int32_t out)                   WX("sock_get_opt_flag");
extern int32_t wx_sock_get_opt_size(int32_t fd, int32_t opt, int32_t out)                   WX("sock_get_opt_size");
extern int32_t wx_sock_set_opt_time(int32_t fd, int32_t opt, int32_t ptr)                   WX("sock_set_opt_time");

typedef struct { uint8_t tag; uint8_t pad; uint16_t port; uint8_t ip[4]; uint8_t rest[102]; } addr_t;
_Static_assert(sizeof(addr_t) == 110, "addr_port size");
typedef struct { uint8_t tag; uint8_t pad[7]; uint64_t some; } opt_time_t;
_Static_assert(sizeof(opt_time_t) == 16, "option_timestamp size");

enum { OPT_LAST_ERROR = 11, OPT_REUSE_ADDR = 2, OPT_NO_DELAY = 3, OPT_KEEP_ALIVE = 12, OPT_LINGER = 13 };

static int bad = 0;
static const char *en(int e) {
    switch (e) {
    case 0: return "0";             case EAGAIN: return "EAGAIN";       case EINPROGRESS: return "EINPROGRESS";
    case EISCONN: return "EISCONN"; case ECONNREFUSED: return "ECONNREFUSED"; case EALREADY: return "EALREADY";
    case ENOTCONN: return "ENOTCONN"; case EPIPE: return "EPIPE";       case ECONNRESET: return "ECONNRESET";
    case ENOTSUP: return "ENOTSUP"; case ENOSYS: return "ENOSYS";       case EINVAL: return "EINVAL";
    case EBADF: return "EBADF";     case ETIMEDOUT: return "ETIMEDOUT"; case ENOTTY: return "ENOTTY";
    case EADDRINUSE: return "EADDRINUSE"; case ECONNABORTED: return "ECONNABORTED";
    default: { static char b[8][16]; static int i; i = (i + 1) & 7; snprintf(b[i], 16, "errno %d", e); return b[i]; }
    }
}
#define LOG(...) do { printf(__VA_ARGS__); printf("\n"); fflush(stdout); } while (0)
#define EXPECT(what, cond) do { int c_ = !!(cond); if (!c_) bad++; LOG("    expect: %-62s %s", what, c_ ? "yes" : "NO"); } while (0)

static void local_ep(int fd, addr_t *a) {            /* addr_local, port byte-swapped back */
    memset(a, 0, sizeof *a); wx_sock_addr_local(fd, (int32_t)(intptr_t) a); a->port = __builtin_bswap16(a->port);
}
static int mk(int type, int proto) { int fd = -1; int e = wx_sock_open(1, type, proto, (int32_t)(intptr_t)&fd); if (e) LOG("sock_open errno=%s", en(e)); return fd; }
static void nonblock(int fd) { int f = fcntl(fd, F_GETFL, 0); fcntl(fd, F_SETFL, f | O_NONBLOCK); }
static int pw(int fd, short ev, int ms, short *rev) { struct pollfd p = { fd, ev, 0 }; int r = poll(&p, 1, ms); *rev = p.revents; return r; }
static const char *rv(short r) { static char b[8][40]; static int i; i = (i + 1) & 7; b[i][0] = 0;
    if (r & POLLIN) strcat(b[i], "IN "); if (r & POLLOUT) strcat(b[i], "OUT "); if (r & POLLHUP) strcat(b[i], "HUP ");
    if (r & POLLERR) strcat(b[i], "ERR "); if (r & POLLNVAL) strcat(b[i], "NVAL "); if (!r) strcpy(b[i], "none"); return b[i]; }
static int so_error(int fd, int *val) {            /* what SO_ERROR would be: WASIX option LAST_ERROR */
    uint64_t v = 0xffff; int e = wx_sock_get_opt_size(fd, OPT_LAST_ERROR, (int32_t)(intptr_t)&v); *val = (int) v; return e; }
static int so_error_libc(int fd, int *val) { int v = -1; socklen_t l = sizeof v; int r = getsockopt(fd, SOL_SOCKET, SO_ERROR, &v, &l); *val = v; return r; }

int main(void) {
    LOG("wx6: WASIX socket semantics that TCP.m3 and UDPPosix.m3 rely on");
    addr_t b; memset(&b, 0, sizeof b); b.tag = 1; b.ip[0] = 127; b.ip[3] = 1;

    int L = mk(1, 6);
    LOG("setup: listener fd=%d  REUSEADDR errno=%s", L, en(wx_sock_set_opt_flag(L, OPT_REUSE_ADDR, 1)));
    LOG("setup: bind errno=%s  listen errno=%s", en(wx_sock_bind(L, (int32_t)(intptr_t)&b)), en(wx_sock_listen(L, 8)));
    addr_t la; local_ep(L, &la);
    LOG("setup: listening on 127.0.0.1:%u", la.port);

    LOG("A  fcntl O_NONBLOCK");
    { int f0 = fcntl(L, F_GETFL, 0); int r = fcntl(L, F_SETFL, f0 | O_NONBLOCK); int f1 = fcntl(L, F_GETFL, 0);
      LOG("    F_GETFL before=0x%x, F_SETFL rc=%d errno=%s, F_GETFL after=0x%x", f0, r, r ? en(errno) : "0", f1);
      EXPECT("F_SETFL succeeds and O_NONBLOCK is visible afterwards", r == 0 && (f1 & O_NONBLOCK)); }

    LOG("B  accept with nothing pending");
    { int nfd = -1; addr_t pa; int e = wx_sock_accept(L, 0, (int32_t)(intptr_t)&nfd, (int32_t)(intptr_t)&pa);
      LOG("    accept_v2 errno=%s fd=%d", en(e), nfd);
      EXPECT("accept on a non-blocking listener returns EAGAIN", e == EAGAIN); if (e == 0 && nfd >= 0) close(nfd); }

    LOG("C  non-blocking connect to the live listener");
    int C1 = mk(1, 6); nonblock(C1);
    int eC = wx_sock_connect(C1, (int32_t)(intptr_t)&la);
    LOG("    connect #1 errno=%s", en(eC));
    EXPECT("first connect returns EINPROGRESS (or 0 on loopback)", eC == EINPROGRESS || eC == 0);
    short rev; int pr = pw(C1, POLLOUT, 2000, &rev);
    LOG("    poll(POLLOUT) rc=%d revents=%s", pr, rv(rev));
    EXPECT("poll reports the socket writable once connected", pr == 1 && (rev & POLLOUT));
    int eC2 = wx_sock_connect(C1, (int32_t)(intptr_t)&la);
    LOG("    connect #2 errno=%s", en(eC2));
    EXPECT("second connect returns EISCONN (TCP.m3 CheckConnect: RETURN TRUE)", eC2 == EISCONN);
    { int v; int r = so_error_libc(C1, &v); LOG("    libc getsockopt(SO_ERROR) rc=%d errno=%s", r, r ? en(errno) : "0");
      r = so_error(C1, &v); LOG("    WASIX get_opt_size(LAST_ERROR) errno=%s value=%d (en: %s)", en(r), v, en(v));
      uint8_t st = 99; int e = wx_sock_status(C1, (int32_t)(intptr_t)&st); LOG("    sock_status errno=%s status=%d (0 opening, 1 opened, 2 closed, 3 failed)", en(e), st); }
    { addr_t pa; memset(&pa, 0, sizeof pa); int e = wx_sock_addr_peer(C1, (int32_t)(intptr_t)&pa);
      LOG("    addr_peer errno=%s port as read=%u (swapped=%u) ip=%d.%d.%d.%d; listener port=%u", en(e), pa.port, __builtin_bswap16(pa.port), pa.ip[0], pa.ip[1], pa.ip[2], pa.ip[3], la.port);
      EXPECT("addr_peer reports the listener's port (after the same swap as addr_local)", __builtin_bswap16(pa.port) == la.port); }

    LOG("D  accept returns the peer address");
    int A1 = -1; { addr_t pa; memset(&pa, 0, sizeof pa); pr = pw(L, POLLIN, 2000, &rev);
      int e = wx_sock_accept(L, 0, (int32_t)(intptr_t)&A1, (int32_t)(intptr_t)&pa);
      addr_t cl; local_ep(C1, &cl);
      LOG("    poll(listener,POLLIN) rc=%d revents=%s; accept_v2 errno=%s fd=%d", pr, rv(rev), en(e), A1);
      LOG("    peer from accept: port as read=%u (swapped=%u) ip=%d.%d.%d.%d; client local port=%u", pa.port, __builtin_bswap16(pa.port), pa.ip[0], pa.ip[1], pa.ip[2], pa.ip[3], cl.port);
      EXPECT("poll(POLLIN) on the listener flags the pending connection", pr == 1 && (rev & POLLIN));
      EXPECT("accept_v2 succeeds", e == 0 && A1 >= 0);
      EXPECT("peer address from accept_v2 matches the client (same swap rule)", __builtin_bswap16(pa.port) == cl.port || pa.port == cl.port);
      LOG("    (which byte order accept_v2 uses for the port: %s)", __builtin_bswap16(pa.port) == cl.port ? "swapped, like addr_local" : (pa.port == cl.port ? "host order" : "neither?")); }
    nonblock(A1);

    LOG("E  FIONREAD, read with no data / data");
    { int n = -1, r;
      /* FIONREAD is only called when poll says the socket is readable, as TCP.m3 EOF() does:
         wasi-libc implements it with poll_oneoff and, with no data pending, it never returns. */
      short r0; int p0 = pw(A1, POLLIN, 1, &r0);   /* 1 ms, not 0: a zero timeout hangs under Wasmer (see wx6z.c) */
      LOG("    poll(A1,POLLIN,1 ms) rc=%d revents=%s  (no data yet; FIONREAD deliberately not called)", p0, rv(r0));
      EXPECT("a 1 ms poll reports not-ready when there is no data", p0 == 0);
      char buf[32]; ssize_t g = read(A1, buf, sizeof buf); LOG("    read rc=%d errno=%s", (int) g, g < 0 ? en(errno) : "0");
      EXPECT("non-blocking read with no data returns EAGAIN", g < 0 && errno == EAGAIN);
      ssize_t w = write(C1, "hello", 5); LOG("    client write rc=%d", (int) w);
      pr = pw(A1, POLLIN, 2000, &rev); LOG("    poll(A1,POLLIN) rc=%d revents=%s", pr, rv(rev));
      n = -1; r = ioctl(A1, FIONREAD, &n); LOG("    ioctl(FIONREAD) rc=%d errno=%s n=%d  (5 bytes sent)", r, r ? en(errno) : "0", n);
      EXPECT("FIONREAD reports the 5 pending bytes", r == 0 && n == 5);
      g = read(A1, buf, sizeof buf); LOG("    read rc=%d", (int) g); EXPECT("read returns the 5 bytes", g == 5); }

    LOG("F  peer close");
    close(C1);
    { short r2; pr = pw(A1, POLLIN, 2000, &r2); int n = -1; int r = ioctl(A1, FIONREAD, &n); char buf[8];
      LOG("    poll(A1,POLLIN) rc=%d revents=%s; FIONREAD rc=%d n=%d", pr, rv(r2), r, n);
      ssize_t g = read(A1, buf, sizeof buf); LOG("    read rc=%d errno=%s", (int) g, g < 0 ? en(errno) : "0");
      EXPECT("poll flags the socket readable after the peer closes", pr == 1 && (r2 & (POLLIN | POLLHUP)));
      EXPECT("read returns 0 (EOF) after the peer closes", g == 0);
      for (int i = 1; i <= 3; i++) { ssize_t w = write(A1, "x", 1); LOG("    write #%d to a closed peer: rc=%d errno=%s", i, (int) w, w < 0 ? en(errno) : "0"); if (i < 3) usleep(100000); } }
    close(A1);

    LOG("G  connect to a port nobody listens on");
    { int K = mk(1, 6); wx_sock_bind(K, (int32_t)(intptr_t)&b); wx_sock_listen(K, 1); addr_t dead; local_ep(K, &dead); close(K);
      int C2 = mk(1, 6); nonblock(C2);
      int e1 = wx_sock_connect(C2, (int32_t)(intptr_t)&dead); LOG("    connect #1 to closed port %u errno=%s", dead.port, en(e1));
      pr = pw(C2, POLLOUT, 2000, &rev); LOG("    poll(POLLOUT) rc=%d revents=%s", pr, rv(rev));
      int v; int r = so_error(C2, &v); LOG("    WASIX get_opt_size(LAST_ERROR) errno=%s value=%d (%s)", en(r), v, en(v));
      EXPECT("LAST_ERROR (our SO_ERROR) reports ECONNREFUSED after the failure", v == ECONNREFUSED);
      uint8_t st = 99; int es = wx_sock_status(C2, (int32_t)(intptr_t)&st); LOG("    sock_status errno=%s status=%d", en(es), st);
      int e2 = wx_sock_connect(C2, (int32_t)(intptr_t)&dead); LOG("    connect #2 errno=%s", en(e2));
      EXPECT("the failure is visible: connect #1 or #2 returns ECONNREFUSED", e1 == ECONNREFUSED || e2 == ECONNREFUSED);
      EXPECT("it is not reported as success (EISCONN or 0 on connect #2)", e2 != EISCONN && e2 != 0);
      close(C2); }

    LOG("H  socket options");
    { int S = mk(1, 6);
      int e1 = wx_sock_set_opt_flag(S, OPT_REUSE_ADDR, 1), e2 = wx_sock_set_opt_flag(S, OPT_NO_DELAY, 1), e3 = wx_sock_set_opt_flag(S, OPT_KEEP_ALIVE, 1);
      uint8_t nd = 9; int e5 = wx_sock_get_opt_flag(S, OPT_NO_DELAY, (int32_t)(intptr_t)&nd);
      LOG("    fresh socket: set REUSE_ADDR=%s NO_DELAY=%s KEEP_ALIVE=%s; get NO_DELAY errno=%s value=%d", en(e1), en(e2), en(e3), en(e5), nd);
      EXPECT("REUSE_ADDR, NO_DELAY and KEEP_ALIVE can be set on a fresh socket", !e1 && !e2 && !e3);
      EXPECT("NO_DELAY reads back as 1", e5 == 0 && nd == 1);
      opt_time_t lg; memset(&lg, 0, sizeof lg);
      lg.tag = 1; lg.some = 1000000000ULL; int a = wx_sock_set_opt_time(S, OPT_LINGER, (int32_t)(intptr_t)&lg);
      lg.tag = 0; lg.some = 0;             int a0 = wx_sock_set_opt_time(S, OPT_LINGER, (int32_t)(intptr_t)&lg);
      LOG("    fresh socket: LINGER some(1 s) errno=%s, LINGER none errno=%s", en(a), en(a0));
      close(S);
      int C4 = mk(1, 6); nonblock(C4); wx_sock_connect(C4, (int32_t)(intptr_t)&la); pw(C4, POLLOUT, 2000, &rev);
      int A4 = -1; addr_t pa4; pw(L, POLLIN, 2000, &rev); wx_sock_accept(L, 0, (int32_t)(intptr_t)&A4, (int32_t)(intptr_t)&pa4);
      lg.tag = 1; lg.some = 1000000000ULL; int b1 = wx_sock_set_opt_time(C4, OPT_LINGER, (int32_t)(intptr_t)&lg), b2 = wx_sock_set_opt_time(A4, OPT_LINGER, (int32_t)(intptr_t)&lg);
      int b3 = wx_sock_set_opt_flag(C4, OPT_NO_DELAY, 1), b4 = wx_sock_set_opt_flag(A4, OPT_NO_DELAY, 1);
      LOG("    connected sockets: LINGER connect-side errno=%s, accept-side errno=%s; NO_DELAY connect-side=%s accept-side=%s", en(b1), en(b2), en(b3), en(b4));
      EXPECT("LINGER can be set on a fresh or a connected socket", (a == 0 || b1 == 0) && (a == 0 || b2 == 0));
      EXPECT("NO_DELAY can be set on connected and accepted sockets", !b3 && !b4);
      close(C4); close(A4); }

    LOG("I  shutdown(SHUT_WR) on a connected socket");
    { int C3 = mk(1, 6); nonblock(C3); int e = wx_sock_connect(C3, (int32_t)(intptr_t)&la); pw(C3, POLLOUT, 2000, &rev);
      int A3 = -1; addr_t pa; pw(L, POLLIN, 2000, &rev); wx_sock_accept(L, 0, (int32_t)(intptr_t)&A3, (int32_t)(intptr_t)&pa); nonblock(A3);
      int r = shutdown(C3, SHUT_WR); LOG("    connect errno=%s; shutdown(C3, SHUT_WR) rc=%d errno=%s", en(e), r, r ? en(errno) : "0");
      EXPECT("shutdown(SHUT_WR) succeeds on a connected socket", r == 0);
      short r3; pr = pw(A3, POLLIN, 2000, &r3); char buf[8]; ssize_t g = read(A3, buf, sizeof buf);
      LOG("    peer: poll rc=%d revents=%s, read rc=%d", pr, rv(r3), (int) g); EXPECT("peer sees EOF (read returns 0)", g == 0);
      ssize_t w = write(A3, "back", 4); pr = pw(C3, POLLIN, 2000, &r3); g = read(C3, buf, sizeof buf);
      LOG("    half-close: A3 write rc=%d; C3 poll rc=%d, read rc=%d", (int) w, pr, (int) g);
      EXPECT("the other direction still works after SHUT_WR", w == 4 && g == 4);
      close(C3); close(A3); }

    close(L);
    LOG("wx6: %d expectation(s) did not hold", bad);
    LOG("RESULT: %s", bad ? "DIFFERENCES (read the NO lines)" : "ALL AS POSIX");
    return 0;
}
