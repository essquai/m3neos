/* wx7.c: WasixNet.c through the standard POSIX names, used the way TCP.m3 and UDPPosix.m3 use them.
 * Single thread, loopback, every wait is bounded.  Prints "expect: ... yes/NO" per check.
 *   1 listener: socket, setsockopt, bind, listen, getsockname, non-blocking accept -> EAGAIN
 *   2 client:   non-blocking connect loop exactly like TCP.m3 CheckConnect (EINPROGRESS/EALREADY ... EISCONN)
 *   3 accept returns the peer address; getpeername / getsockname agree
 *   4 data both ways with read/write
 *   5 connect to a dead port ends in ECONNREFUSED
 *   6 UDP: bind two sockets, sendto, poll, recvfrom reports the sender's port
 *   7 setsockopt on the options TCP.m3 sets (REUSEADDR, LINGER, NODELAY, KEEPALIVE)
 *   8 m3_wasix_poll with a zero timeout returns (it would hang with plain poll)
 */
#ifndef INCLUDED_M3CORE_H
#include "m3core.h"
#endif
#include <poll.h>
#ifndef MSG_DONTWAIT
#define MSG_DONTWAIT 0x0040   /* hidden by the wasip1 headers */
#endif
#ifndef SO_RCVBUF
#define SO_RCVBUF 8          /* Linux value; just something WasixNet.c does not support */
#endif

int m3_wasix_poll(struct pollfd*, nfds_t, int);
extern int32_t wx_fd_pipe(int32_t, int32_t) __attribute__((__import_module__("wasix_32v1"), __import_name__("fd_pipe")));

static int bad = 0;
#define LOG(...) do { printf(__VA_ARGS__); printf("\n"); fflush(stdout); } while (0)
#define EXPECT(what, cond) do { int c_ = !!(cond); if (!c_) bad++; LOG("    expect: %-66s %s", what, c_ ? "yes" : "NO"); } while (0)

static void nb(int fd) { fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK); }
static struct sockaddr_in lo(int port) { struct sockaddr_in a; memset(&a, 0, sizeof a); a.sin_family = AF_INET; a.sin_port = htons(port); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK); return a; }
static int port_of(int fd) { struct sockaddr_in a; socklen_t l = sizeof a; if (getsockname(fd, (struct sockaddr*)&a, &l) != 0) return -1; return ntohs(a.sin_port); }
static int wait_fd(int fd, short ev, int ms) { struct pollfd p = { fd, ev, 0 }; return m3_wasix_poll(&p, 1, ms); }

/* TCP.m3 CheckConnect: loop until connect says done, refused, or gives up; returns 1 ok, 0 refused, -1 other */
static int connect_like_tcp_m3(int fd, const struct sockaddr_in* to, int* rounds) {
    for (int i = 0; i < 100; i++) {
        *rounds = i + 1;
        if (connect(fd, (const struct sockaddr*) to, sizeof *to) == 0) return 1;
        if (errno == EISCONN) return 1;
        if (errno == ECONNREFUSED || errno == EINVAL || errno == EBADF) return 0;
        if (errno == EINPROGRESS || errno == EALREADY || errno == EAGAIN || errno == EWOULDBLOCK) { wait_fd(fd, POLLOUT, 100); continue; }
        LOG("    connect: unexpected errno %d", errno); return -1;
    }
    return -1;
}

int main(void) {
    LOG("wx7: WasixNet.c through the POSIX names");

    LOG("1  listener");
    int L = socket(AF_INET, SOCK_STREAM, 0);
    int one = 1; int sr = setsockopt(L, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    struct sockaddr_in any = lo(0);
    int br = bind(L, (struct sockaddr*) &any, sizeof any), lr = listen(L, 8);
    int LP = port_of(L); nb(L);
    LOG("    socket fd=%d setsockopt=%d bind=%d listen=%d port=%d", L, sr, br, lr, LP);
    EXPECT("socket, setsockopt(REUSEADDR), bind, listen all succeed", L >= 0 && sr == 0 && br == 0 && lr == 0);
    EXPECT("getsockname returns the bound port in host order after ntohs", LP > 1023);
    { struct sockaddr_in pa; socklen_t pl = sizeof pa; int fd = accept(L, (struct sockaddr*) &pa, &pl);
      EXPECT("non-blocking accept with nothing pending: -1 and EAGAIN", fd < 0 && errno == EAGAIN); }

    LOG("2  non-blocking connect, TCP.m3 style");
    int C = socket(AF_INET, SOCK_STREAM, 0); nb(C);
    struct sockaddr_in to = lo(LP); int rounds = 0;
    int cr = connect_like_tcp_m3(C, &to, &rounds);
    LOG("    result=%d after %d connect call(s)", cr, rounds);
    EXPECT("the connect loop ends in success", cr == 1);
    EXPECT("it took at least two calls (EINPROGRESS first, EISCONN later)", rounds >= 2);

    LOG("3  accept and addresses");
    wait_fd(L, POLLIN, 2000);
    struct sockaddr_in pa; socklen_t pl = sizeof pa; memset(&pa, 0, sizeof pa);
    int A = accept(L, (struct sockaddr*) &pa, &pl);
    int cport = port_of(C);
    LOG("    accept fd=%d peer=%s:%d (client getsockname port=%d), addrlen=%d", A, inet_ntoa(pa.sin_addr), ntohs(pa.sin_port), cport, (int) pl);
    EXPECT("accept returns a descriptor", A >= 0);
    EXPECT("the peer address from accept is the client's address and port", A >= 0 && ntohs(pa.sin_port) == cport && pa.sin_addr.s_addr == htonl(INADDR_LOOPBACK) && pa.sin_family == AF_INET);
    { struct sockaddr_in gp; socklen_t gl = sizeof gp; int r = getpeername(C, (struct sockaddr*) &gp, &gl);
      EXPECT("getpeername on the client returns the listener's port", r == 0 && ntohs(gp.sin_port) == LP); }
    { struct sockaddr_in gp; socklen_t gl = sizeof gp; int r = getpeername(A, (struct sockaddr*) &gp, &gl);
      EXPECT("getpeername on the accepted socket returns the client's port", r == 0 && ntohs(gp.sin_port) == cport); }
    { int r = connect(A, (struct sockaddr*) &to, sizeof to);
      EXPECT("connect on an accepted socket is EISCONN", r < 0 && errno == EISCONN); }
    nb(A);

    LOG("4  data");
    { char buf[16]; ssize_t w = write(C, "ping", 4); wait_fd(A, POLLIN, 2000); ssize_t g = read(A, buf, sizeof buf);
      EXPECT("write on the client, read on the accepted socket", w == 4 && g == 4 && !memcmp(buf, "ping", 4));
      w = write(A, "pong!", 5); wait_fd(C, POLLIN, 2000); g = read(C, buf, sizeof buf);
      EXPECT("and back", w == 5 && g == 5 && !memcmp(buf, "pong!", 5)); }
    close(C); close(A);

    LOG("5  connect to a port nobody listens on");
    { int K = socket(AF_INET, SOCK_STREAM, 0); struct sockaddr_in k = lo(0); bind(K, (struct sockaddr*) &k, sizeof k); listen(K, 1);
      int dead = port_of(K); close(K);
      int C2 = socket(AF_INET, SOCK_STREAM, 0); nb(C2); struct sockaddr_in d = lo(dead); int rd = 0;
      int r = connect_like_tcp_m3(C2, &d, &rd);
      LOG("    dead port %d: result=%d after %d call(s)", dead, r, rd);
      EXPECT("the loop ends in ECONNREFUSED (result 0), not success and not a hang", r == 0);
      int again = connect(C2, (struct sockaddr*) &d, sizeof d);
      EXPECT("a further connect keeps saying ECONNREFUSED", again < 0 && errno == ECONNREFUSED);
      close(C2); }

    LOG("6  UDP");
    { int U1 = socket(AF_INET, SOCK_DGRAM, 0), U2 = socket(AF_INET, SOCK_DGRAM, 0);
      struct sockaddr_in u = lo(0); int b1 = bind(U1, (struct sockaddr*) &u, sizeof u), b2 = bind(U2, (struct sockaddr*) &u, sizeof u);
      int p1 = port_of(U1), p2 = port_of(U2);
      LOG("    U1 fd=%d port=%d  U2 fd=%d port=%d  bind=%d,%d", U1, p1, U2, p2, b1, b2);
      EXPECT("two UDP sockets bound to distinct nonzero ports", b1 == 0 && b2 == 0 && p1 > 1023 && p2 > 1023 && p1 != p2);
      struct sockaddr_in dst = lo(p1);
      ssize_t s = sendto(U2, "datagram", 8, 0, (struct sockaddr*) &dst, sizeof dst);
      int pr = wait_fd(U1, POLLIN, 2000);
      char buf[32]; struct sockaddr_in from; socklen_t fl = sizeof from; memset(&from, 0, sizeof from);
      ssize_t g = recvfrom(U1, buf, sizeof buf, 0, (struct sockaddr*) &from, &fl);
      LOG("    sendto=%d poll=%d recvfrom=%d (errno %d) from=%s:%d (U2 port %d)", (int) s, pr, (int) g, g < 0 ? errno : 0, inet_ntoa(from.sin_addr), ntohs(from.sin_port), p2);
      EXPECT("sendto sends 8 bytes, poll sees them, recvfrom returns them", s == 8 && pr == 1 && g == 8 && !memcmp(buf, "datagram", 8));
      EXPECT("recvfrom reports the sender's address and port", ntohs(from.sin_port) == p2 && from.sin_addr.s_addr == htonl(INADDR_LOOPBACK));
      ssize_t g2 = recvfrom(U1, buf, sizeof buf, MSG_DONTWAIT, NULL, NULL);
      EXPECT("recvfrom with MSG_DONTWAIT and nothing pending: -1 and EAGAIN", g2 < 0 && errno == EAGAIN);
      close(U1); close(U2); }

    LOG("7  options as TCP.m3 InitFD sets them");
    { int S = socket(AF_INET, SOCK_STREAM, 0); struct linger lg = { 1, 1 }; int on = 1;
      int r1 = setsockopt(S, SOL_SOCKET, SO_LINGER, &lg, sizeof lg), r2 = setsockopt(S, IPPROTO_TCP, TCP_NODELAY, &on, sizeof on),
          r3 = setsockopt(S, SOL_SOCKET, SO_KEEPALIVE, &on, sizeof on), r4 = setsockopt(S, SOL_SOCKET, SO_REUSEADDR, &on, sizeof on);
      LOG("    LINGER=%d NODELAY=%d KEEPALIVE=%d REUSEADDR=%d", r1, r2, r3, r4);
      EXPECT("all four succeed (LINGER is an honest no-op)", r1 == 0 && r2 == 0 && r3 == 0 && r4 == 0);
      int r5 = setsockopt(S, SOL_SOCKET, SO_RCVBUF, &on, sizeof on);
      EXPECT("an unsupported option fails with ENOPROTOOPT", r5 < 0 && errno == ENOPROTOOPT);
      close(S); }

    LOG("8  zero timeout");
    { int rd = -1, wr = -1; wx_fd_pipe((int32_t)(intptr_t)&rd, (int32_t)(intptr_t)&wr);
      struct pollfd p = { rd, POLLIN, 0 }; int r = m3_wasix_poll(&p, 1, 0);
      EXPECT("m3_wasix_poll(idle pipe, 0 ms) returns 0 instead of hanging", r == 0); }

    LOG("wx7: %d expectation(s) did not hold", bad);
    LOG("RESULT: %s", bad ? "FAIL" : "PASS");
    return bad ? 1 : 0;
}
