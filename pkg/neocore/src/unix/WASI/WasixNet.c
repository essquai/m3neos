/* WasixNet.c -- wasm32 / Wasmer (WASIX) implementation of the POSIX socket calls that
   wasi-libc lacks.  Stage 2 of the plan in unix/WASI/m3core.h, with Wasmer as the host:
   the WAMR socket extension is not used.

   Provides, with their standard POSIX names and signatures (declared in m3core.h):
     socket bind listen connect accept accept4 getsockname getpeername
     sendto recvfrom setsockopt
   and two helpers for the I/O reactor (thread/WTHREAD/nior.c):
     m3_wasix_poll         poll() that never passes a zero timeout (see 3 below)
     pipe                  POSIX pipe(), which wasi-libc lacks, from the WASIX fd_pipe import
                           (it is what UnixC__pipe, and so Unix.pipe, call)

   Measured on Wasmer 7.0.1 (stock and exnref builds) with wx3..wx6, and re-checked on 7.5.0
   with wx7.  7.5.0 is the target; where 7.0.1 differs it is said so.

   1. Port byte order.  Socket addresses cross the WASIX boundary as addr_port_t
      (tag, then port, then ip).  Input (bind, connect, send_to) takes the port in
      host order.  Output (addr_local, addr_peer, accept_v2, recv_from) hands the port
      back with its bytes swapped.  wasix-libc probes for this at run time; here it is
      fixed, because that is what Wasmer 7.0.1 does.  If a later Wasmer changes it,
      the wx7 test (sockets and ports) fails first.

   2. connect.  sock_connect returns 0 at once (7.0.1) or EINPROGRESS (7.5.0), also for a
      port nobody listens on, and a second sock_connect returns ENOTSUP in both.  TCP.m3 CheckConnect expects the
      POSIX protocol: EINPROGRESS, then EALREADY or EISCONN, or ECONNREFUSED.  This
      file keeps a small state per fd (CONNECTING, CONNECTED, FAILED) and answers
      repeated connect calls from poll(): POLLOUT without POLLHUP is connected,
      POLLHUP or POLLERR is refused (the only signal 7.0.1 gives; 7.5.0 adds the reason
      in the LAST_ERROR option, which is used when present), otherwise EALREADY.

   3. Zero timeouts hang.  poll(...,0) on an idle fd, nanosleep(0) and usleep(0)
      never return under Wasmer 7.0.1 (poll with data ready and 0 ms is fine).
      m3_wasix_poll turns 0 into 1 ms.  Runtime code must do the same for timed waits.

   4. SO_LINGER cannot be set (Wasmer returns an error), so setsockopt SO_LINGER is an
      honest no-op that reports success.  SO_ERROR could not be read on Wasmer 7.0.1; on
      7.5.0 the WASIX LAST_ERROR option (read with sock_get_opt_size) holds the reason of
      a failed connect, and reading it clears it, exactly like SO_ERROR.  getsockopt
      below answers SO_ERROR that way (register 89), measured in test/src/n0/ms31.

   5. Blocking.  A blocking call blocks only the calling thread, and the other
      threads and memory.grow keep working (wx4).  But a stop-the-world collection
      waits for every vigilant thread to reach a safe point, so a thread inside a
      blocking host call must be a deferred one.  The sockets of TCP.m3, UDPPosix.m3
      and SocketPosix.m3 are non-blocking: they wait through IOWait, which is the
      reactor's job (nior.c).  This file only blocks for a socket that was left in
      blocking mode (accept, recvfrom, the wait loop of connect), and brackets exactly
      those calls with nthr_safe_begin / nthr_safe_end (thread/WTHREAD/nthr.c).
      m3_wasix_poll does not bracket: the reactor calls it from a thread that is
      deferred for life, and its probe calls wait at most a millisecond.

   Names are resolved by the WASIX "resolve" import (register 88), see the end of the file.
   Not here: IPv6, ioctl, gethostname.  Socket file descriptors are ordinary WASI fds,
   so read, write, close, shutdown, send, recv, fcntl and poll are wasi-libc's own.
*/

#ifndef INCLUDED_M3CORE_H
#include "m3core.h"
#endif

#include <stdint.h>
#include <stdatomic.h>
#include <stdio.h>
#include <poll.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ---- WASIX imports (module wasix_32v1); all return a WASI errno, 0 = success ---- */
#define WX(n) __attribute__((__import_module__("wasix_32v1"), __import_name__(n)))
int32_t m3wx_sock_open(int32_t af, int32_t ty, int32_t pr, int32_t* fd)                   WX("sock_open");
int32_t m3wx_sock_bind(int32_t fd, const void* addr)                                       WX("sock_bind");
int32_t m3wx_sock_listen(int32_t fd, int32_t backlog)                                      WX("sock_listen");
int32_t m3wx_sock_accept(int32_t fd, int32_t flags, int32_t* newfd, void* addr)            WX("sock_accept_v2");
int32_t m3wx_sock_connect(int32_t fd, const void* addr)                                    WX("sock_connect");
int32_t m3wx_sock_addr_local(int32_t fd, void* addr)                                       WX("sock_addr_local");
int32_t m3wx_sock_addr_peer(int32_t fd, void* addr)                                        WX("sock_addr_peer");
int32_t m3wx_sock_recv_from(int32_t fd, const void* iov, int32_t n, int32_t ri,
                            int32_t* nread, uint16_t* ro, void* addr)                      WX("sock_recv_from");
int32_t m3wx_sock_send_to(int32_t fd, const void* iov, int32_t n, int32_t si,
                          const void* addr, int32_t* nsent)                                WX("sock_send_to");
int32_t m3wx_sock_get_opt_size(int32_t fd, int32_t opt, uint64_t* val)                      WX("sock_get_opt_size");
int32_t m3wx_sock_set_opt_flag(int32_t fd, int32_t opt, int32_t val)                       WX("sock_set_opt_flag");
int32_t m3wx_sock_get_opt_flag(int32_t fd, int32_t opt, uint8_t* val)                      WX("sock_get_opt_flag");
int32_t m3wx_resolve(const char* host, uint32_t hlen, uint32_t port, void* addrs, uint32_t n, uint32_t* got) WX("resolve");

enum { WX_AF_INET4 = 1, WX_STREAM = 1, WX_DGRAM = 2, WX_TCP = 6, WX_UDP = 17 };
enum { WX_OPT_REUSE_PORT = 1, WX_OPT_REUSE_ADDR = 2, WX_OPT_NO_DELAY = 3, WX_OPT_BROADCAST = 6, WX_OPT_KEEP_ALIVE = 12 };
enum { WX_OPT_LAST_ERROR = 11 };
enum { WX_RI_PEEK = 1, WX_RI_DONT_WAIT = 8 };
enum { WX_FDFLAGS_NONBLOCK = 4 };

typedef struct { uint8_t tag; uint8_t pad; uint16_t port; uint8_t ip[4]; uint8_t rest[102]; } wx_addr_t;
typedef char wx_addr_size_check[(sizeof(wx_addr_t) == 110) ? 1 : -1];
typedef struct { uint32_t buf; uint32_t len; } wx_iovec_t;

/* ---- safe region (thread/WTHREAD/nthr.c).  The token is an nthr recce_t, declared int
        here so that m3core need not include nthr.h; same size and calling convention. ---- */
extern int  nthr_safe_begin(void);
extern void nthr_safe_end(int incoming);

/* ---- per-fd state: kind in the high nibble, connect state in the low one -------- */
enum { K_STREAM = 0x10, K_DGRAM = 0x20 };
enum { S_IDLE = 0, S_CONNECTING = 1, S_CONNECTED = 2, S_FAILED = 3 };
#define MAX_TRACKED_FD 4096
static uint8_t fd_state[MAX_TRACKED_FD];
static uint8_t fd_why[MAX_TRACKED_FD];     /* errno of a failed connect; WASI errno values are small */   /* accessed with relaxed atomics; one writer per fd in practice */

static uint8_t st_get(int fd) { return (fd >= 0 && fd < MAX_TRACKED_FD) ? __atomic_load_n(&fd_state[fd], __ATOMIC_RELAXED) : 0; }
static void    st_set(int fd, uint8_t v) { if (fd >= 0 && fd < MAX_TRACKED_FD) __atomic_store_n(&fd_state[fd], v, __ATOMIC_RELAXED); }

static int fail(int e) { errno = e; return -1; }

/* Without --net Wasmer lets sock_open succeed but answers bind with ENOTSUP (58) and the other
   calls with IO or INVAL (ms31 nonet), which shows up in a program as "TCP.Unexpected 58".
   For the calls that set a socket up, 58 is turned into ENETDOWN, which TCP.m3 already maps to
   IP.Unreachable, and a one-line hint goes to stderr once (register 91). */
static int net_fail(int e)
{
    static _Atomic int told;
    if (e == ENOTSUP) {
        if (atomic_exchange_explicit(&told, 1, memory_order_relaxed) == 0)
            fputs("m3neos: the host refused a network call (is the program running without --net?)\n", stderr);
        e = ENETDOWN;
    }
    return fail(e);
}

/* dup and dup2 (WasixProc.c) call this so that a duplicate of a socket keeps its state. */
void m3wx_net_copy_state(int from, int to)
{
    if (from < 0 || from >= MAX_TRACKED_FD || to < 0 || to >= MAX_TRACKED_FD) return;
    st_set(to, st_get(from));
    fd_why[to] = fd_why[from];
}

/* ---- address conversion --------------------------------------------------------- */
static uint16_t swap16(uint16_t v) { return (uint16_t)((v << 8) | (v >> 8)); }

static int to_wx(const struct sockaddr* sa, socklen_t len, wx_addr_t* out)
{
    const struct sockaddr_in* in = (const struct sockaddr_in*) sa;
    if (sa == NULL || len < sizeof(struct sockaddr_in)) return EINVAL;
    if (in->sin_family != AF_INET) return EAFNOSUPPORT;
    memset(out, 0, sizeof *out);
    out->tag = WX_AF_INET4;
    out->port = ntohs(in->sin_port);              /* input: host order */
    memcpy(out->ip, &in->sin_addr, 4);
    return 0;
}

static void from_wx(const wx_addr_t* a, struct sockaddr* sa, socklen_t* len)
{
    struct sockaddr_in in;
    memset(&in, 0, sizeof in);
    in.sin_family = AF_INET;
    in.sin_port = htons(swap16(a->port));         /* output: bytes swapped */
    memcpy(&in.sin_addr, a->ip, 4);
    if (sa != NULL && len != NULL) {
        socklen_t n = *len < sizeof in ? *len : (socklen_t) sizeof in;
        memcpy(sa, &in, n);
        *len = sizeof in;
    }
}

static int is_blocking(int fd) { int f = fcntl(fd, F_GETFL, 0); return f >= 0 && !(f & O_NONBLOCK); }

/* ---- poll without zero timeouts ------------------------------------------------- */
int m3_wasix_poll(struct pollfd* fds, nfds_t n, int timeout_ms)
{
    if (timeout_ms == 0) timeout_ms = 1;
    return poll(fds, n, timeout_ms);
}

/* ---- pipe: wasi-libc has none; WASIX fd_pipe gives the two ends ------------------- */
int32_t m3wx_fd_pipe(int32_t* rd, int32_t* wr) WX("fd_pipe");
int pipe(int fds[2]);                         /* wasi-libc declares it only for upstream builds */

int pipe(int fds[2])
{
    int32_t rd = -1, wr = -1;
    int e = m3wx_fd_pipe(&rd, &wr);
    if (e != 0) return fail(e);
    fds[0] = rd; fds[1] = wr;
    return 0;
}
/* ---- sockets -------------------------------------------------------------------- */
int socket(int domain, int type, int protocol)
{
    int base = type & ~(SOCK_NONBLOCK | SOCK_CLOEXEC);
    int32_t wxty, wxpr, fd = -1, e;
    uint8_t kind;
    if (domain != AF_INET) return fail(EAFNOSUPPORT);
    if (base == SOCK_STREAM)      { wxty = WX_STREAM; wxpr = WX_TCP; kind = K_STREAM; }
    else if (base == SOCK_DGRAM)  { wxty = WX_DGRAM;  wxpr = WX_UDP; kind = K_DGRAM; }
    else return fail(EPROTOTYPE);
    if (protocol != 0 && protocol != wxpr) return fail(EPROTONOSUPPORT);
    e = m3wx_sock_open(WX_AF_INET4, wxty, wxpr, &fd);
    if (e != 0) return fail(e);
    st_set(fd, kind | S_IDLE);
    if (type & SOCK_NONBLOCK) fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
    return fd;
}

int bind(int fd, const struct sockaddr* sa, socklen_t len)
{
    wx_addr_t a; int e = to_wx(sa, len, &a);
    if (e == 0) e = m3wx_sock_bind(fd, &a);
    return e ? net_fail(e) : 0;
}

int listen(int fd, int backlog)
{
    int e = m3wx_sock_listen(fd, backlog);
    return e ? net_fail(e) : 0;
}

/* 1 connected, 0 still pending, -1 failed with *why set to an errno.  Never a zero timeout.
   Wasmer 7.0.1 reports a failed connect only as POLLHUP; 7.5.0 also keeps the reason in the
   LAST_ERROR option, which is used when it is there (ECONNREFUSED otherwise). */
static int connect_progress(int fd, int* why)
{
    struct pollfd p; p.fd = fd; p.events = POLLOUT; p.revents = 0;
    if (poll(&p, 1, 1) <= 0) return 0;
    if ((p.revents & POLLOUT) && !(p.revents & (POLLHUP | POLLERR))) return 1;
    if (p.revents & (POLLHUP | POLLERR)) {
        uint64_t last = 0;
        *why = ECONNREFUSED;
        if (m3wx_sock_get_opt_size(fd, WX_OPT_LAST_ERROR, &last) == 0 && last != 0 && last < 256)
            *why = (int) last;
        return -1;
    }
    return 0;
}

int connect(int fd, const struct sockaddr* sa, socklen_t len)
{
    uint8_t st = st_get(fd), kind = st & 0xf0, s = st & 0x0f;
    wx_addr_t a; int e;
    if (kind == K_DGRAM) {                         /* datagram: default peer, no state machine */
        e = to_wx(sa, len, &a);
        if (e == 0) e = m3wx_sock_connect(fd, &a);
        return e ? fail(e) : 0;
    }
    switch (s) {
    case S_CONNECTED: return fail(EISCONN);
    case S_FAILED:    return fail(fd_why[fd & (MAX_TRACKED_FD - 1)]);
    case S_CONNECTING: {
        int why = ECONNREFUSED, r = connect_progress(fd, &why);
        if (r > 0)  { st_set(fd, kind | S_CONNECTED); return fail(EISCONN); }
        if (r < 0)  { fd_why[fd & (MAX_TRACKED_FD - 1)] = (uint8_t) why; st_set(fd, kind | S_FAILED); return fail(why); }
        return fail(EALREADY);
    }
    default: break;
    }
    e = to_wx(sa, len, &a);
    if (e == 0) e = m3wx_sock_connect(fd, &a);
    /* 7.0.1 answers 0 even when the connect has only started; 7.5.0 answers EINPROGRESS then.
       Both mean "started": a second sock_connect would fail with ENOTSUP, so never repeat it. */
    if (e != 0 && e != EINPROGRESS) return net_fail(e);
    st_set(fd, kind | S_CONNECTING);
    if (is_blocking(fd)) {                         /* POSIX: a blocking connect waits */
        int why = ECONNREFUSED, r = 0;
        int tok = nthr_safe_begin();
        while ((r = connect_progress(fd, &why)) == 0) { }
        nthr_safe_end(tok);
        if (r > 0) { st_set(fd, kind | S_CONNECTED); return 0; }
        fd_why[fd & (MAX_TRACKED_FD - 1)] = (uint8_t) why; st_set(fd, kind | S_FAILED);
        return fail(why);
    }
    return fail(EINPROGRESS);
}

int accept4(int fd, struct sockaddr* sa, socklen_t* len, int flags)
{
    wx_addr_t a; int32_t nfd = -1, e;
    int blocking = is_blocking(fd), tok = 0;
    if (flags & ~(SOCK_NONBLOCK | SOCK_CLOEXEC)) return fail(EINVAL);
    memset(&a, 0, sizeof a);
    if (blocking) tok = nthr_safe_begin();
    e = m3wx_sock_accept(fd, (flags & SOCK_NONBLOCK) ? WX_FDFLAGS_NONBLOCK : 0, &nfd, &a);
    if (blocking) nthr_safe_end(tok);
    if (e != 0) return fail(e);
    st_set(nfd, K_STREAM | S_CONNECTED);
    if (sa != NULL && len != NULL) from_wx(&a, sa, len);
    return nfd;
}

int accept(int fd, struct sockaddr* sa, socklen_t* len) { return accept4(fd, sa, len, 0); }

int getsockname(int fd, struct sockaddr* sa, socklen_t* len)
{
    wx_addr_t a; int e;
    memset(&a, 0, sizeof a);
    e = m3wx_sock_addr_local(fd, &a);
    if (e != 0) return fail(e);
    from_wx(&a, sa, len);
    return 0;
}

int getpeername(int fd, struct sockaddr* sa, socklen_t* len)
{
    wx_addr_t a; int e;
    memset(&a, 0, sizeof a);
    e = m3wx_sock_addr_peer(fd, &a);
    if (e != 0) return fail(e);
    from_wx(&a, sa, len);
    return 0;
}

ssize_t sendto(int fd, const void* buf, size_t n, int flags, const struct sockaddr* dest, socklen_t dlen)
{
    wx_iovec_t v; wx_addr_t a; int32_t sent = 0; int e;
    (void) flags;
    if (dest == NULL) return write(fd, buf, n);    /* connected socket */
    e = to_wx(dest, dlen, &a);
    if (e != 0) return fail(e);
    v.buf = (uint32_t)(uintptr_t) buf; v.len = (uint32_t) n;
    e = m3wx_sock_send_to(fd, &v, 1, 0, &a, &sent);
    return e ? fail(e) : (ssize_t) sent;
}

#ifndef MSG_DONTWAIT      /* hidden by the wasip1 headers; same value as their alternate header */
#define MSG_DONTWAIT 0x0040
#endif

ssize_t recvfrom(int fd, void* buf, size_t n, int flags, struct sockaddr* src, socklen_t* slen)
{
    wx_iovec_t v; wx_addr_t a; int32_t got = 0; uint16_t ro = 0; int e, ri = 0;
    int blocking = is_blocking(fd) && !(flags & MSG_DONTWAIT), tok = 0;
    if (flags & MSG_PEEK)     ri |= WX_RI_PEEK;
    if (flags & MSG_DONTWAIT) ri |= WX_RI_DONT_WAIT;
    memset(&a, 0, sizeof a);
    v.buf = (uint32_t)(uintptr_t) buf; v.len = (uint32_t) n;
    if (blocking) tok = nthr_safe_begin();
    e = m3wx_sock_recv_from(fd, &v, 1, ri, &got, &ro, &a);
    if (blocking) nthr_safe_end(tok);
    if (e != 0) return fail(e);
    if (src != NULL && slen != NULL) from_wx(&a, src, slen);
    return (ssize_t) got;
}

/* Option values are the Linux/musl ones m3core.h falls back to (Usocket exports them). */
#ifndef SO_TYPE
#define SO_TYPE 3
#endif
#ifndef SO_ERROR
#define SO_ERROR 4
#endif
#ifndef SO_BROADCAST
#define SO_BROADCAST 6
#endif
#ifndef SO_REUSEPORT
#define SO_REUSEPORT 15
#endif

int setsockopt(int fd, int level, int name, const void* val, socklen_t len)
{
    int on = (val != NULL && len >= sizeof(int)) ? (*(const int*) val != 0) : 0;
    int e = 0;
    if (level == SOL_SOCKET) {
        switch (name) {
        case SO_REUSEADDR: e = m3wx_sock_set_opt_flag(fd, WX_OPT_REUSE_ADDR, on); break;
        case SO_REUSEPORT: e = m3wx_sock_set_opt_flag(fd, WX_OPT_REUSE_PORT, on); break;
        case SO_KEEPALIVE: e = m3wx_sock_set_opt_flag(fd, WX_OPT_KEEP_ALIVE, on); break;
        case SO_BROADCAST: e = m3wx_sock_set_opt_flag(fd, WX_OPT_BROADCAST, on);  break;
        case SO_LINGER:    return 0;           /* not settable on Wasmer 7.0.1: honest no-op, see 4 */
        default:           return fail(ENOPROTOOPT);
        }
    } else if (level == IPPROTO_TCP && name == TCP_NODELAY) {
        e = m3wx_sock_set_opt_flag(fd, WX_OPT_NO_DELAY, on);
    } else {
        return fail(ENOPROTOOPT);
    }
    return e ? fail(e) : 0;
}

/* getsockopt (register 89).  SO_ERROR first: the reason of a failed connect, read once and
   cleared.  The connect state machine above keeps the reason in fd_why after it has consumed
   LAST_ERROR, so that is reported first; otherwise the host's LAST_ERROR is read (value 0:
   no error).  SO_TYPE comes from the tracked kind; the boolean options are asked of the host. */
int getsockopt(int fd, int level, int name, void* val, socklen_t* len)
{
    int out = 0;
    if (val == NULL || len == NULL || *len < sizeof(int)) return fail(EINVAL);
    if (level == SOL_SOCKET) {
        switch (name) {
        case SO_ERROR: {
            uint8_t st = st_get(fd);
            uint64_t last = 0;
            if ((st & 0x0f) == S_FAILED && fd_why[fd & (MAX_TRACKED_FD - 1)] != 0) {
                out = fd_why[fd & (MAX_TRACKED_FD - 1)];
                fd_why[fd & (MAX_TRACKED_FD - 1)] = 0;
            } else {
                int e = m3wx_sock_get_opt_size(fd, WX_OPT_LAST_ERROR, &last);
                if (e != 0) return fail(e);
                out = (last < 256) ? (int) last : EIO;
            }
            break; }
        case SO_TYPE: {
            uint8_t k = st_get(fd) & 0xf0;
            if (k == 0) return fail(ENOTSOCK);
            out = (k == K_STREAM) ? SOCK_STREAM : SOCK_DGRAM;
            break; }
        case SO_REUSEADDR: case SO_REUSEPORT: case SO_KEEPALIVE: case SO_BROADCAST: {
            uint8_t f = 0;
            int opt = name == SO_REUSEADDR ? WX_OPT_REUSE_ADDR : name == SO_REUSEPORT ? WX_OPT_REUSE_PORT
                    : name == SO_KEEPALIVE ? WX_OPT_KEEP_ALIVE : WX_OPT_BROADCAST;
            int e = m3wx_sock_get_opt_flag(fd, opt, &f);
            if (e != 0) return fail(e);
            out = f;
            break; }
        default: return fail(ENOPROTOOPT);
        }
    } else if (level == IPPROTO_TCP && name == TCP_NODELAY) {
        uint8_t f = 0;
        int e = m3wx_sock_get_opt_flag(fd, WX_OPT_NO_DELAY, &f);
        if (e != 0) return fail(e);
        out = f;
    } else {
        return fail(ENOPROTOOPT);
    }
    *(int*) val = out;
    *len = sizeof(int);
    return 0;
}

#ifdef __cplusplus
} /* extern "C" */
#endif


/* ======================================================================================
   Names.  A dotted quad and "localhost" are answered here; anything else goes to the
   WASIX "resolve" import (register 88), inside a safe region because a lookup can take
   seconds.  Measured on Wasmer 7.5.0 (ms31 resolve): it needs --net (without it the call
   fails with IO), answers IPv4 and IPv6 entries of 18 bytes, takes the inet_aton shorthand
   forms ("1.2.3" is 1.2.0.3), and any failure, a name that does not exist and a missing
   network alike, is the one error IO, so every failure here is HOST_NOT_FOUND / EAI_NONAME.
   ====================================================================================== */

_Thread_local int h_errno;

static int parse_quad(const char* s, uint32_t* out)      /* *out in network byte order */
{
    unsigned part[4];
    int i;
    if (s == NULL) return 0;
    for (i = 0; i < 4; i++) {
        unsigned v = 0;
        int digits = 0;
        while (*s >= '0' && *s <= '9') { v = v * 10 + (unsigned)(*s - '0'); s++; digits++; if (v > 255) return 0; }
        if (digits == 0) return 0;
        part[i] = v;
        if (i < 3) { if (*s != '.') return 0; s++; }
    }
    if (*s != 0) return 0;
    {
        unsigned char b[4] = { (unsigned char)part[0], (unsigned char)part[1], (unsigned char)part[2], (unsigned char)part[3] };
        memcpy(out, b, 4);
    }
    return 1;
}

enum { MAX_ADDRS = 8 };
typedef struct { uint8_t tag; uint8_t pad; uint8_t a[16]; } wx_ip_t;       /* 18 bytes; tag 1 = inet4, 2 = inet6 */
typedef char wx_ip_size_check[(sizeof(wx_ip_t) == 18) ? 1 : -1];

/* All IPv4 addresses of a name, up to max; their count (0: unknown).  Addresses in network order. */
static int resolve_all(const char* name, uint32_t* out, int max)
{
    wx_ip_t ips[16];
    uint32_t got = 0;
    int i, n = 0, e, tok;
    if (name == NULL || max < 1) return 0;
    if (parse_quad(name, &out[0])) return 1;
    if (strcmp(name, "localhost") == 0) { parse_quad("127.0.0.1", &out[0]); return 1; }
    if (name[0] == 0 || strlen(name) > 255) return 0;
    tok = nthr_safe_begin();
    e = m3wx_resolve(name, (uint32_t) strlen(name), 0, ips, 16, &got);
    nthr_safe_end(tok);
    if (e != 0 || got > 16) return 0;                 /* "got" is only meaningful on success */
    for (i = 0; i < (int) got && n < max; i++)
        if (ips[i].tag == WX_AF_INET4) memcpy(&out[n++], ips[i].a, 4);
    return n;
}


static _Thread_local struct hostent he;
static _Thread_local char*          he_aliases[1];
static _Thread_local char*          he_addrs[MAX_ADDRS + 1];
static _Thread_local uint32_t       he_addr[MAX_ADDRS];
static _Thread_local char           he_name[256];

static struct hostent* hostent_for(const char* name, const uint32_t* a, int count)
{
    size_t n = strlen(name);
    int i;
    if (n >= sizeof he_name) n = sizeof he_name - 1;
    memcpy(he_name, name, n); he_name[n] = 0;
    he_aliases[0] = NULL;
    for (i = 0; i < count; i++) { he_addr[i] = a[i]; he_addrs[i] = (char*) &he_addr[i]; }
    he_addrs[count] = NULL;
    he.h_name = he_name; he.h_aliases = he_aliases; he.h_addrtype = AF_INET;
    he.h_length = 4; he.h_addr_list = he_addrs;
    return &he;
}

struct hostent* gethostbyname(const char* n)
{
    uint32_t a[MAX_ADDRS];
    int count = resolve_all(n, a, MAX_ADDRS);
    if (count <= 0) { h_errno = HOST_NOT_FOUND; return NULL; }
    return hostent_for(n, a, count);
}

struct hostent* gethostbyaddr(const void* addr, socklen_t len, int type)
{
    uint32_t a, lo;
    if (type != AF_INET || len != 4) { h_errno = NO_RECOVERY; return NULL; }
    memcpy(&a, addr, 4);
    parse_quad("127.0.0.1", &lo);
    if (a != lo) { h_errno = HOST_NOT_FOUND; return NULL; }
    return hostent_for("localhost", &a, 1);
}

static int parse_port(const char* s, int numericOnly, uint16_t* out)
{
    unsigned v = 0;
    const char* p = s;
    (void)numericOnly;
    if (s == NULL || *s == 0) return 0;
    while (*p >= '0' && *p <= '9') { v = v * 10 + (unsigned)(*p - '0'); p++; if (v > 65535) return 0; }
    if (*p != 0) return 0;                       /* no service names: no /etc/services here */
    *out = (uint16_t)v;
    return 1;
}

int getaddrinfo(const char* node, const char* service, const struct addrinfo* hints,
                struct addrinfo** res)
{
    int flags = hints ? hints->ai_flags : 0;
    int family = hints ? hints->ai_family : AF_UNSPEC;
    uint32_t a[MAX_ADDRS];
    int count = 0, i;
    uint16_t port = 0;
    struct addrinfo *head = NULL, *tail = NULL;

    *res = NULL;
    if (family != AF_UNSPEC && family != AF_INET) return EAI_FAMILY;
    if (node == NULL && service == NULL) return EAI_NONAME;
    if (node == NULL) {
        parse_quad((flags & AI_PASSIVE) ? "0.0.0.0" : "127.0.0.1", &a[0]);
        count = 1;
    } else if (parse_quad(node, &a[0])) {
        count = 1;                                  /* numeric */
    } else if (flags & AI_NUMERICHOST) {
        return EAI_NONAME;
    } else if ((count = resolve_all(node, a, MAX_ADDRS)) <= 0) {
        return EAI_NONAME;
    }
    if (service != NULL && !parse_port(service, flags & AI_NUMERICSERV, &port)) return EAI_SERVICE;

    for (i = 0; i < count; i++) {
        struct sockaddr_in* sa;
        struct addrinfo* ai = (struct addrinfo*)calloc(1, sizeof *ai + sizeof *sa);
        if (ai == NULL) { freeaddrinfo(head); return EAI_MEMORY; }
        sa = (struct sockaddr_in*)(ai + 1);
        sa->sin_family = AF_INET;
        sa->sin_port = htons(port);
        memcpy(&sa->sin_addr, &a[i], 4);
        ai->ai_flags = flags;
        ai->ai_family = AF_INET;
        ai->ai_socktype = hints ? hints->ai_socktype : 0;
        ai->ai_protocol = hints ? hints->ai_protocol : 0;
        ai->ai_addrlen = sizeof *sa;
        ai->ai_addr = (struct sockaddr*)sa;
        if (tail != NULL) tail->ai_next = ai; else head = ai;
        tail = ai;
    }
    *res = head;
    return 0;
}

void freeaddrinfo(struct addrinfo* res)
{
    while (res != NULL) { struct addrinfo* next = res->ai_next; free(res); res = next; }
}

static int put_text(char* dst, socklen_t cap, const char* src)
{
    size_t n = strlen(src);
    if (dst == NULL || cap == 0) return 0;       /* caller did not want it */
    if (n + 1 > cap) return EAI_OVERFLOW;
    memcpy(dst, src, n + 1);
    return 0;
}

int getnameinfo(const struct sockaddr* sa, socklen_t salen, char* host, socklen_t hostlen,
                char* serv, socklen_t servlen, int flags)
{
    const struct sockaddr_in* in = (const struct sockaddr_in*)sa;
    uint32_t a, lo;
    int e;
    if (salen < sizeof *in || sa->sa_family != AF_INET) return EAI_FAMILY;
    memcpy(&a, &in->sin_addr, 4);
    parse_quad("127.0.0.1", &lo);
    if (host != NULL && hostlen != 0) {
        char buf[16];
        const char* text;
        if (!(flags & NI_NUMERICHOST) && a == lo) text = "localhost";
        else if (flags & NI_NAMEREQD) return EAI_NONAME;
        else {
            unsigned char b[4]; memcpy(b, &a, 4);
            snprintf(buf, sizeof buf, "%u.%u.%u.%u", b[0], b[1], b[2], b[3]);
            text = buf;
        }
        if ((e = put_text(host, hostlen, text)) != 0) return e;
    }
    if (serv != NULL && servlen != 0) {
        char buf[8];
        snprintf(buf, sizeof buf, "%u", (unsigned)ntohs(in->sin_port));
        if ((e = put_text(serv, servlen, buf)) != 0) return e;
    }
    return 0;
}

const char* gai_strerror(int err)
{
    switch (err) {
    case 0:            return "success";
    case EAI_BADFLAGS: return "bad flags";
    case EAI_NONAME:   return "name or service not known";
    case EAI_AGAIN:    return "temporary failure in name resolution";
    case EAI_FAIL:     return "non-recoverable failure in name resolution";
    case EAI_NODATA:   return "no address associated with name";
    case EAI_ADDRFAMILY: return "address family not supported for name";
    case EAI_FAMILY:   return "address family not supported";
    case EAI_SOCKTYPE: return "socket type not supported";
    case EAI_SERVICE:  return "service not supported";
    case EAI_MEMORY:   return "out of memory";
    case EAI_SYSTEM:   return "system error";
    case EAI_OVERFLOW: return "buffer overflow";
    }
    return "unknown error";
}
