/* wx31.c: probe of the WASIX calls behind the process half of M8 (register 93), name resolution (88),
 * getsockopt and SO_ERROR (89) and the error shown without --net (91), on Wasmer 7.5.0.
 *
 * Question: which of dup, fork, exec, spawn, join, resolve and the socket status calls exist, what do
 * they do, and where do they hang or differ from POSIX?  One mode per process (argv[1]); the optional
 * argv[2] is the path of the child module (default wx31c.wasm).  The report goes to stderr; wx31.sh
 * runs every mode under a hard kill and, for the network modes, with and without --net.
 *
 * The WASIX imports are declared at the wasm level (module wasix_32v1): every string is a pointer and
 * a length.  The layouts are those of wasix-libc's api_wasix.h; the static asserts below are the
 * numbers printed by a program compiled against that header (oracle.c, run under Wasmer 7.5.0).
 *
 *   ids         proc_id, proc_parent, the libc emulation of getpid
 *   dup         fd_dup on a pipe end, on stdout, on a closed fd; sharing of the pipe and of O_NONBLOCK
 *   dup2        fd_dup2 (a "minimum result fd" call, not POSIX dup2)
 *   renum       fd_renumber, the call wasi-libc uses for dup2: is the source still open afterwards?
 *   spawn       spawn3 and join: arguments, exit codes, an explicit environment, proc_spawn2
 *   spawn2      which names spawn accepts and what each failure looks like; inherited environment, arguments
 *               with an empty string and a newline, the child's cwd and ids
 *   exitsweep   spawn 300 children with exit codes 0..299 and report the status join gives back
 *   spawnio     a child's stdout and stderr into a pipe, its stdin from a pipe, pipe capacity, 1 MB out, 512 KiB echoed
 *   spawnfd     which of the parent's descriptors the child inherits; the dup2, close and open fd ops
 *   join        join of one pid, of any pid, non-blocking, with no children, twice on one pid
 *   sig         proc_signal with ten signals on a running child; the status of a child that traps
 *   sigblocked  proc_signal on a child blocked in read(0)
 *   orphan      the parent exits while a child still runs
 *   spawnthr    main spawns, another thread joins; main keeps running and growing memory meanwhile
 *   thrmatrix   the same child spawned and joined from main and from other threads, in five arrangements
 *   thrdie      a child whose spawning thread exits: does it run, does it survive
 *   many        thirty sequential spawns, ten and sixty at once
 *   fdscan      the cost of scanning the descriptor table, the limit on fd numbers and on open descriptors
 *   argstat     200 arguments, a 100,000-byte argument, an environment of 300 variables
 *   fork1 fork0 proc_fork in a plain (non-asyncify) module
 *   forkenv     proc_fork_env, a fd change in the child environment, proc_exec4 (the vfork shape)
 *   forkenvthr  the same with a second thread running: is the environment swap per thread?
 *   exec        proc_exec4 with no fork first
 *   resolve     the resolve import for names, numerals, bad names, small buffers (run with --net)
 *   sockopt     sock_status, sock_get_opt_flag/size/time, LAST_ERROR after connect and refusal (run with --net)
 *   nonet       the network calls without --net, as errno values, and where Wasmer's prompt goes
 *
 * Never uses a zero timeout with poll or sleep: on Wasmer that hangs (see wx6).
 */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

/* ---- imports ---------------------------------------------------------------------------- */
#define WX(n) __attribute__((__import_module__("wasix_32v1"), __import_name__(n)))
#define WS(n) __attribute__((__import_module__("wasi_snapshot_preview1"), __import_name__(n)))
int32_t wx_fd_dup(int32_t fd, int32_t* nfd)                                              WX("fd_dup");
int32_t wx_fd_dup2(int32_t fd, int32_t min, int32_t cloexec, int32_t* nfd)               WX("fd_dup2");
int32_t wx_fd_pipe(int32_t* r, int32_t* w)                                               WX("fd_pipe");
int32_t wx_fd_renumber(int32_t from, int32_t to)                                         WS("fd_renumber");
int32_t wx_proc_fork(int32_t copy, int32_t* pid)                                         WX("proc_fork");
int32_t wx_proc_fork_env(int32_t* pid)                                                   WX("proc_fork_env");
int32_t wx_proc_id(int32_t* pid)                                                         WX("proc_id");
int32_t wx_proc_parent(int32_t pid, int32_t* ppid)                                       WX("proc_parent");
int32_t wx_proc_join(void* optpid, uint32_t flags, void* status)                         WX("proc_join");
int32_t wx_proc_signal(int32_t pid, int32_t sig)                                         WX("proc_signal");
int32_t wx_proc_spawn3(const char* name, uint32_t nlen, const void* args, uint32_t na,
                       const void* envs, uint32_t ne, const void* ops, uint32_t nops,
                       const void* sigs, uint32_t nsigs, int32_t search, const char* path,
                       uint32_t plen, int32_t* pid)                                      WX("proc_spawn3");
int32_t wx_proc_spawn2(const char* name, uint32_t nlen, const void* args, uint32_t alen,
                       const void* envs, uint32_t elen, const void* ops, uint32_t nops,
                       const void* sigs, uint32_t nsigs, int32_t search, const char* path,
                       uint32_t plen, int32_t* pid)                                      WX("proc_spawn2");
int32_t wx_resolve(const char* host, uint32_t hlen, uint32_t port, void* addrs, uint32_t n, uint32_t* got) WX("resolve");
int32_t wx_sock_open(int32_t af, int32_t ty, int32_t pr, int32_t* fd)                    WX("sock_open");
int32_t wx_sock_bind(int32_t fd, const void* addr)                                       WX("sock_bind");
int32_t wx_sock_listen(int32_t fd, int32_t backlog)                                      WX("sock_listen");
int32_t wx_sock_connect(int32_t fd, const void* addr)                                    WX("sock_connect");
int32_t wx_sock_status(int32_t fd, uint8_t* st)                                          WX("sock_status");
int32_t wx_sock_get_opt_flag(int32_t fd, int32_t opt, uint8_t* v)                        WX("sock_get_opt_flag");
int32_t wx_sock_get_opt_size(int32_t fd, int32_t opt, uint64_t* v)                       WX("sock_get_opt_size");
int32_t wx_sock_get_opt_time(int32_t fd, int32_t opt, void* v)                           WX("sock_get_opt_time");
int32_t wx_getcwd(char* buf, uint32_t* len)                                              WX("getcwd");

/* ---- layouts (wasix-libc api_wasix.h; sizes printed by oracle.c) ------------------------- */
typedef struct {                         /* __wasi_proc_spawn_fd_op_t: 56 bytes */
    uint8_t  cmd; uint8_t pad0[3];       /* 0 */
    int32_t  fd;                         /* 4 */
    int32_t  src_fd;                     /* 8 */
    uint32_t path;                       /* 12: a guest pointer */
    uint32_t path_len;                   /* 16 */
    uint32_t dirflags;                   /* 20 */
    uint16_t oflags; uint8_t pad1[6];    /* 24 */
    uint64_t rights_base;                /* 32 */
    uint64_t rights_inh;                 /* 40 */
    uint16_t fdflags;                    /* 48 */
    uint16_t fdflagsext; uint8_t pad2[4];/* 50 */
} fdop_t;
typedef struct { uint32_t tag; int32_t pid; } optpid_t;          /* 8 bytes; tag 0 = none, 1 = some */
typedef struct { uint8_t tag; uint8_t pad; uint16_t code; uint8_t sig; uint8_t pad2; } jstat_t; /* 6 bytes */
typedef struct { uint8_t sig; uint8_t disp; } sigdisp_t;                       /* 2 bytes */
typedef struct { uint8_t tag; uint8_t pad; uint8_t a[16]; } addrip_t;          /* 18 bytes; tag 1 = inet4, 2 = inet6 */
_Static_assert(sizeof(fdop_t) == 56 && __builtin_offsetof(fdop_t, fdflags) == 48 && __builtin_offsetof(fdop_t, oflags) == 24, "fdop layout");
_Static_assert(sizeof(optpid_t) == 8 && sizeof(jstat_t) == 6 && sizeof(sigdisp_t) == 2 && sizeof(addrip_t) == 18, "layouts");
enum { OP_CLOSE = 0, OP_DUP2 = 1, OP_OPEN = 2, OP_CHDIR = 3, OP_FCHDIR = 4 };
enum { J_NOTHING = 0, J_EXIT = 1, J_SIGNAL = 2, J_STOPPED = 3 };
enum { JF_NONBLOCK = 1, JF_STOPPED = 2 };

/* WASI errno numbers (they differ from Linux); generated from wasix-libc api_wasi.h */
static const char* en(int e)
{
    switch (e) {
    case 0: return "0 ok";
    case 1: return "1 2BIG";
    case 2: return "2 ACCES";
    case 3: return "3 ADDRINUSE";
    case 4: return "4 ADDRNOTAVAIL";
    case 5: return "5 AFNOSUPPORT";
    case 6: return "6 AGAIN";
    case 7: return "7 ALREADY";
    case 8: return "8 BADF";
    case 9: return "9 BADMSG";
    case 10: return "10 BUSY";
    case 11: return "11 CANCELED";
    case 12: return "12 CHILD";
    case 13: return "13 CONNABORTED";
    case 14: return "14 CONNREFUSED";
    case 15: return "15 CONNRESET";
    case 16: return "16 DEADLK";
    case 17: return "17 DESTADDRREQ";
    case 18: return "18 DOM";
    case 19: return "19 DQUOT";
    case 20: return "20 EXIST";
    case 21: return "21 FAULT";
    case 22: return "22 FBIG";
    case 23: return "23 HOSTUNREACH";
    case 24: return "24 IDRM";
    case 25: return "25 ILSEQ";
    case 26: return "26 INPROGRESS";
    case 27: return "27 INTR";
    case 28: return "28 INVAL";
    case 29: return "29 IO";
    case 30: return "30 ISCONN";
    case 31: return "31 ISDIR";
    case 32: return "32 LOOP";
    case 33: return "33 MFILE";
    case 34: return "34 MLINK";
    case 35: return "35 MSGSIZE";
    case 36: return "36 MULTIHOP";
    case 37: return "37 NAMETOOLONG";
    case 38: return "38 NETDOWN";
    case 39: return "39 NETRESET";
    case 40: return "40 NETUNREACH";
    case 41: return "41 NFILE";
    case 42: return "42 NOBUFS";
    case 43: return "43 NODEV";
    case 44: return "44 NOENT";
    case 45: return "45 NOEXEC";
    case 46: return "46 NOLCK";
    case 47: return "47 NOLINK";
    case 48: return "48 NOMEM";
    case 49: return "49 NOMSG";
    case 50: return "50 NOPROTOOPT";
    case 51: return "51 NOSPC";
    case 52: return "52 NOSYS";
    case 53: return "53 NOTCONN";
    case 54: return "54 NOTDIR";
    case 55: return "55 NOTEMPTY";
    case 56: return "56 NOTRECOVERABLE";
    case 57: return "57 NOTSOCK";
    case 58: return "58 NOTSUP";
    case 59: return "59 NOTTY";
    case 60: return "60 NXIO";
    case 61: return "61 OVERFLOW";
    case 62: return "62 OWNERDEAD";
    case 63: return "63 PERM";
    case 64: return "64 PIPE";
    case 65: return "65 PROTO";
    case 66: return "66 PROTONOSUPPORT";
    case 67: return "67 PROTOTYPE";
    case 68: return "68 RANGE";
    case 69: return "69 ROFS";
    case 70: return "70 SPIPE";
    case 71: return "71 SRCH";
    case 72: return "72 STALE";
    case 73: return "73 TIMEDOUT";
    case 74: return "74 TXTBSY";
    case 75: return "75 XDEV";
    case 76: return "76 NOTCAPABLE";
    default: { static _Thread_local char b[24]; snprintf(b, sizeof b, "%d ?", e); return b; }
    }
}

/* ---- reporting ---------------------------------------------------------------------------- */
static int fails = 0;
static void say(const char* fmt, ...) __attribute__((format(printf, 1, 2)));
static void say(const char* fmt, ...)
{
    char b[900];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(b, sizeof b, fmt, ap);
    va_end(ap);
    if (n < 0) return;
    if (n > (int) sizeof b - 1) n = (int) sizeof b - 1;
    (void) !write(2, b, (size_t) n);
}
static void expect(int ok, const char* what)
{
    say("    expect: %-78s %s\n", what, ok ? "yes" : "NO");
    if (!ok) fails++;
}
static int64_t now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t) ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}
static void nap(long ms)
{
    struct timespec ts = { ms / 1000, (ms % 1000) * 1000000L };
    if (ms <= 0) ts.tv_nsec = 1000000L;
    nanosleep(&ts, NULL);
}
static const char* ftype(int fd, char* b)
{
    struct stat st;
    if (fstat(fd, &st) != 0) { strcpy(b, "closed"); return b; }
    strcpy(b, S_ISREG(st.st_mode) ? "regular" : S_ISCHR(st.st_mode) ? "char" : S_ISDIR(st.st_mode) ? "dir" :
               S_ISFIFO(st.st_mode) ? "fifo" : S_ISSOCK(st.st_mode) ? "socket" : "other");
    return b;
}
static int is_open(int fd) { struct stat st; return fstat(fd, &st) == 0; }
/* wasi-sdk 33's libc has no pipe, dup, dup2 or F_DUPFD: the probe goes to the imports directly */
static int xpipe(int p[2]) { int32_t r = -1, w = -1; int e = wx_fd_pipe(&r, &w); if (e) { errno = e; return -1; } p[0] = r; p[1] = w; return 0; }

/* read until EOF or the byte limit; never a zero timeout; a hard stop after ms milliseconds */
static long slurp(int fd, char* buf, long cap, int ms, int* hit_eof)
{
    long n = 0;
    int64_t end = now_ms() + ms;
    *hit_eof = 0;
    while (n < cap - 1) {
        struct pollfd p = { fd, POLLIN, 0 };
        int64_t left = end - now_ms();
        if (left <= 0) break;
        int r = poll(&p, 1, (int) (left > 100 ? 100 : (left < 1 ? 1 : left)));
        if (r <= 0) continue;
        ssize_t k = read(fd, buf + n, (size_t) (cap - 1 - n));
        if (k < 0) { if (errno == EAGAIN) continue; break; }
        if (k == 0) { *hit_eof = 1; break; }
        n += k;
    }
    buf[n] = 0;
    return n;
}

/* ---- spawn and join helpers ----------------------------------------------------------------- */
static const char* child_path = "/w/wx31c.wasm";

/* argv-style NULL-terminated array; envp NULL inherits; ops may be NULL */
static int do_spawn(const char* name, char* const argv[], char* const envp[], const fdop_t* ops, int nops, int32_t* pid)
{
    uint32_t na = 0, ne = 0;
    while (argv && argv[na]) na++;
    while (envp && envp[ne]) ne++;
    *pid = -1;
    return wx_proc_spawn3(name, (uint32_t) strlen(name), argv, na, envp, ne, ops, (uint32_t) nops, NULL, 0, 0, "", 0, pid);
}
static int spawn_c(int32_t* pid, const fdop_t* ops, int nops, const char* a1, const char* a2, const char* a3)
{
    char* av[6]; int n = 0;
    av[n++] = (char*) child_path;
    if (a1) av[n++] = (char*) a1;
    if (a2) av[n++] = (char*) a2;
    if (a3) av[n++] = (char*) a3;
    av[n] = NULL;
    return do_spawn(child_path, av, NULL, ops, nops, pid);
}
/* join pid (or any: pid < 0); returns errno; fills the status and the pid that was reported */
static int do_join(int32_t pid, uint32_t flags, jstat_t* st, int32_t* got)
{
    optpid_t o = { pid < 0 ? 0u : 1u, pid < 0 ? 0 : pid };
    memset(st, 0xEE, sizeof *st);
    int e = wx_proc_join(&o, flags, st);
    if (got) *got = o.tag ? o.pid : -1;
    return e;
}

/* a join that cannot hang the probe: poll nonblocking for up to ms; returns errno, or -2 on timeout (the child is then killed once) */
static int join_to(int32_t pid, int ms, jstat_t* st, int32_t* got)
{
    int64_t t0 = now_ms();
    int j;
    for (;;) {
        j = do_join(pid, JF_NONBLOCK, st, got);
        if (j != 0) return j;
        if (st->tag != J_NOTHING) return 0;
        if (now_ms() - t0 >= ms) { wx_proc_signal(pid, 9); return -2; }
        nap(10);
    }
}
static const char* jdesc(const jstat_t* s, char* b)
{
    snprintf(b, 64, "tag=%u code=%u sig=%u", s->tag, s->code, s->sig);
    return b;
}
static fdop_t op_dup2(int fd, int src)
{
    fdop_t o; memset(&o, 0, sizeof o); o.cmd = OP_DUP2; o.fd = fd; o.src_fd = src; return o;
}
static fdop_t op_close(int fd)
{
    fdop_t o; memset(&o, 0, sizeof o); o.cmd = OP_CLOSE; o.fd = fd; o.src_fd = -1; return o;
}

/* =========================================== modes =========================================== */

static void m_ids(void)
{
    int32_t pid = -1, ppid = -1, ppp = -1;
    int e1 = wx_proc_id(&pid), e2 = wx_proc_parent(pid, &ppid), e3 = wx_proc_parent(ppid, &ppp);
    say("  proc_id errno %s pid=%d; proc_parent(self) errno %s ppid=%d; proc_parent(ppid) errno %s -> %d\n", en(e1), pid, en(e2), ppid, en(e3), ppp);
    say("  libc getpid() (emulated) = %d\n", (int) getpid());
    expect(e1 == 0 && pid > 0, "proc_id works and returns a positive pid");
    int32_t bogus = -1;
    int e4 = wx_proc_parent(999999, &bogus);
    say("  proc_parent(999999) errno %s\n", en(e4));
}

static void m_dup(void)
{
    char t[16];
    int p[2];
    expect(xpipe(p) == 0, "pipe()");
    say("  pipe fds %d %d\n", p[0], p[1]);
    int32_t d = -1;
    int e = wx_fd_dup(p[1], &d);
    say("  fd_dup(write end %d) errno %s -> fd %d (%s)\n", p[1], en(e), d, ftype(d, t));
    expect(e == 0 && d > p[1], "fd_dup returns the lowest free fd above");
    expect(write(d, "ab", 2) == 2, "write through the duplicate");
    char b[8] = {0};
    expect(read(p[0], b, 2) == 2 && !memcmp(b, "ab", 2), "read it from the pipe's read end");
    close(p[1]);
    expect(write(d, "cd", 2) == 2, "duplicate still writes after the original write end was closed");
    expect(read(p[0], b, 2) == 2, "...and the data arrives");
    /* EOF only after the last write end is gone */
    int fl = fcntl(p[0], F_GETFL);
    fcntl(p[0], F_SETFL, fl | O_NONBLOCK);
    ssize_t r = read(p[0], b, 2);
    say("  read on an empty pipe with one write end still open: %zd errno %d\n", r, r < 0 ? errno : 0);
    expect(r < 0 && errno == EAGAIN, "empty pipe, writer still open: EAGAIN, not EOF");
    close(d);
    r = read(p[0], b, 2);
    say("  read after the last write end closed: %zd\n", r);
    expect(r == 0, "after the last duplicate closes, the reader sees EOF");
    close(p[0]);

    /* O_NONBLOCK: shared between duplicates (POSIX file status flags), or not? */
    int q[2];
    xpipe(q);
    int32_t qd = -1;
    wx_fd_dup(q[0], &qd);
    fcntl(q[0], F_SETFL, fcntl(q[0], F_GETFL) | O_NONBLOCK);
    int f1 = fcntl(q[0], F_GETFL), f2 = fcntl(qd, F_GETFL);
    say("  after O_NONBLOCK on the original: original flags 0x%x, duplicate flags 0x%x\n", f1, f2);
    say("  INFO: O_NONBLOCK is %s between a descriptor and its duplicate\n", ((f1 & O_NONBLOCK) && (f2 & O_NONBLOCK)) ? "SHARED" : "NOT shared");
    close(q[0]); close(q[1]); close(qd);

    /* stdout */
    int32_t so = -1;
    e = wx_fd_dup(1, &so);
    say("  fd_dup(1) errno %s -> fd %d (%s)\n", en(e), so, ftype(so, t));
    if (e == 0) {
        (void) !write(so, "  [through the duplicate of stdout]\n", 36);
        close(so);
    }
    /* bad fd */
    int32_t bad = -5;
    e = wx_fd_dup(77, &bad);
    say("  fd_dup(77, closed) errno %s\n", en(e));
    expect(e == 8, "fd_dup of a closed fd is EBADF (8)");
    e = wx_fd_dup(-1, &bad);
    say("  fd_dup(-1) errno %s\n", en(e));
}

static void m_dup2(void)
{
    char t[16];
    int32_t r = -1;
    int e = wx_fd_dup2(1, 20, 0, &r);
    say("  fd_dup2(1, min=20, cloexec=0) errno %s -> fd %d (%s)\n", en(e), r, ftype(r, t));
    expect(e == 0 && r >= 20, "the result is at least the minimum");
    if (e == 0) close(r);
    r = -1;
    e = wx_fd_dup2(1, 3, 1, &r);
    say("  fd_dup2(1, min=3, cloexec=1) errno %s -> fd %d\n", en(e), r);
    int fd = r;
    if (e == 0) {
        int fdfl = fcntl(fd, F_GETFD);
        say("  F_GETFD of that fd = %d (FD_CLOEXEC is %d)\n", fdfl, FD_CLOEXEC);
        close(fd);
    }
    r = -1;
    e = wx_fd_dup2(1, 5000, 0, &r);
    say("  fd_dup2(1, min=5000) errno %s -> fd %d\n", en(e), r);
    if (e == 0) close(r);
    r = -1;
    e = wx_fd_dup2(99, 10, 0, &r);
    say("  fd_dup2(99 closed, min=10) errno %s\n", en(e));
    expect(e == 8, "fd_dup2 of a closed fd is EBADF (8)");
}

static void m_renum(void)
{
    char t[16];
    int p[2], q[2];
    xpipe(p);
    xpipe(q);
    say("  pipes p=%d,%d q=%d,%d\n", p[0], p[1], q[0], q[1]);
    int e = wx_fd_renumber(p[1], q[1]);
    say("  fd_renumber(from=%d, to=%d) errno %s\n", p[1], q[1], en(e));
    say("  after: from fd %d is %s, to fd %d is %s\n", p[1], ftype(p[1], t), q[1], ftype(q[1], t));
    int src_alive = is_open(p[1]);
    say("  INFO: fd_renumber %s the source open (POSIX dup2 does)\n", src_alive ? "LEAVES" : "CLOSES");
    expect(is_open(q[1]), "the target fd is open");
    /* does the target now write into pipe p? */
    int to = q[1];
    (void) !write(to, "z", 1);
    char b[4] = {0};
    int fl = fcntl(p[0], F_GETFL);
    fcntl(p[0], F_SETFL, fl | O_NONBLOCK);
    ssize_t r = read(p[0], b, 1);
    say("  a write to the target %s into pipe p (read gave %zd)\n", r == 1 ? "arrives" : "does NOT arrive", r);
    expect(r == 1 && b[0] == 'z', "the target now refers to the source's pipe");
    /* the old target's pipe: is its other end now at EOF? */
    int fl2 = fcntl(q[0], F_GETFL);
    fcntl(q[0], F_SETFL, fl2 | O_NONBLOCK);
    r = read(q[0], b, 1);
    say("  the replaced pipe q's read end now reads %zd errno %d (0 = EOF: the old target was really closed)\n", r, r < 0 ? errno : 0);
    /* the POSIX dup2 shape: duplicate first, then renumber the duplicate over the target */
    int32_t d = -1;
    int p2[2]; xpipe(p2);
    int32_t keep = -1;
    wx_fd_dup(p2[1], &keep);
    int e2 = wx_fd_renumber(keep, 1000);
    say("  dup then renumber to 1000: errno %s; fd 1000 is %s; the duplicate %d is %s\n", en(e2), ftype(1000, t), keep, ftype(keep, t));
    (void) d;
    /* renumber onto itself, and from a closed fd */
    int e3 = wx_fd_renumber(p2[0], p2[0]);
    say("  fd_renumber(x, x) errno %s; x is %s\n", en(e3), ftype(p2[0], t));
    int e4 = wx_fd_renumber(98, 99);
    say("  fd_renumber(98 closed, 99) errno %s\n", en(e4));
}

/* ---------------------------------------- spawn ------------------------------------------- */

static void m_spawn(void)
{
    char t[64];
    int32_t pid;
    jstat_t st;
    int32_t got;

    /* 1. arguments */
    int e = spawn_c(&pid, NULL, 0, "args", "one", "two words");
    say("  spawn args: errno %s pid=%d\n", en(e), pid);
    expect(e == 0 && pid > 0, "spawn3 of the child module succeeds");
    if (e == 0) {
        int j = do_join(pid, 0, &st, &got);
        say("  join: errno %s got=%d %s\n", en(j), got, jdesc(&st, t));
        expect(j == 0 && st.tag == J_EXIT && st.code == 0, "join reports a normal exit with code 0");
    }
    /* 2. exit codes */
    int codes[] = { 0, 1, 3, 79, 80, 100, 255, 256, 300 };
    for (unsigned i = 0; i < sizeof codes / sizeof *codes; i++) {
        char num[16]; snprintf(num, sizeof num, "%d", codes[i]);
        e = spawn_c(&pid, NULL, 0, "exit", num, NULL);
        int j = e ? e : do_join(pid, 0, &st, &got);
        say("  exit(%d): spawn %s, join %s, %s\n", codes[i], en(e), en(j), jdesc(&st, t));
    }
    /* 3. environment: NULL inherits; an explicit list replaces */
    {
        char* av[] = { (char*) child_path, "env", "WX31_A", "WX31_B", "PATH", NULL };
        char* ev[] = { "WX31_A=alpha", "WX31_B=beta two", NULL };
        e = do_spawn(child_path, av, ev, NULL, 0, &pid);
        say("  spawn with explicit env: errno %s\n", en(e));
        if (e == 0) { do_join(pid, 0, &st, &got); }
        e = do_spawn(child_path, av, NULL, NULL, 0, &pid);
        say("  spawn with NULL env (inherit): errno %s\n", en(e));
        if (e == 0) { do_join(pid, 0, &st, &got); }
    }
    /* 5. proc_spawn2 (the older call) next to spawn3 */
    {
        char* av[] = { (char*) child_path, "exit", "4", NULL };
        const char* args = "wx31c.wasm\nexit\n4";
        pid = -1;
        e = wx_proc_spawn2(child_path, (uint32_t) strlen(child_path), args, (uint32_t) strlen(args), "", 0, NULL, 0, NULL, 0, 0, "", 0, &pid);
        say("  proc_spawn2 (newline-separated args): errno %s pid=%d\n", en(e), pid);
        if (e == 0) { int j = do_join(pid, 0, &st, &got); say("  join: errno %s %s\n", en(j), jdesc(&st, t)); }
        (void) av;
    }
}

/* ---- more imports used by the later modes ---- */
int32_t wx_proc_exec4(const char* name, uint32_t nlen, const void* args, uint32_t na, const void* envs, uint32_t ne,
                      int32_t search, const char* path, uint32_t plen)                  WX("proc_exec4");
int32_t wx_sock_addr_local(int32_t fd, void* addr)                                       WX("sock_addr_local");
typedef struct { uint8_t tag; uint8_t pad; uint16_t port; uint8_t ip[4]; uint8_t rest[102]; } wx_addr_t;
_Static_assert(sizeof(wx_addr_t) == 110, "wx_addr_t");
enum { AF4 = 1, SOCK_STREAM_ = 1, SOCK_DGRAM_ = 2, PROTO_TCP = 6, PROTO_UDP = 17 };

static const char* sibling(const char* leaf)
{
    static char b[256];
    const char* s = strrchr(child_path, '/');
    size_t d = s ? (size_t) (s - child_path + 1) : 0;
    snprintf(b, sizeof b, "%.*s%s", (int) d, child_path, leaf);
    return b;
}
static void set_nb(int fd) { fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK); }

/* run the child with stdout and stderr in a pipe; extra ops follow the two dup2 ops */
static int capture(const char* a1, const char* a2, const char* a3, const fdop_t* more, int nmore,
                   char* out, long cap, jstat_t* st, int* spawn_err, int ms)
{
    int p[2];
    fdop_t ops[16];
    int n = 0, eof = 0;
    xpipe(p);
    ops[n++] = op_dup2(1, p[1]);
    ops[n++] = op_dup2(2, p[1]);
    for (int i = 0; i < nmore && n < 16; i++) ops[n++] = more[i];
    int32_t pid;
    int e = spawn_c(&pid, ops, n, a1, a2, a3);
    *spawn_err = e;
    close(p[1]);
    memset(st, 0, sizeof *st);
    if (e) { out[0] = 0; close(p[0]); return -1; }
    slurp(p[0], out, cap, ms, &eof);
    close(p[0]);
    int32_t got;
    int j = join_to(pid, 5000, st, &got);
    return eof ? j : -2;      /* -2: the pipe never reached EOF */
}

static void m_exitsweep(void)
{
    static int seen[300];
    int bad = 0;
    for (int c = 0; c < 300; c++) {
        char num[16]; snprintf(num, sizeof num, "%d", c);
        int32_t pid; jstat_t st; int32_t got;
        int e = spawn_c(&pid, NULL, 0, "exit", num, NULL);
        int j = e ? e : do_join(pid, 0, &st, &got);
        seen[c] = (e || j) ? -1000 - (e ? e : j) : (st.tag == J_EXIT ? st.code : -(int) st.tag);
    }
    say("  exit status as join reports it, for exit codes 0..299 (value after '>' when it differs):\n  ");
    int run0 = -1;
    for (int c = 0; c <= 300; c++) {
        int ok = c < 300 && seen[c] == c;
        if (ok && run0 < 0) run0 = c;
        if (!ok && run0 >= 0) { say("[%d..%d exact] ", run0, c - 1); run0 = -1; }
        if (c < 300 && !ok) { say("%d>%d ", c, seen[c]); bad++; }
    }
    say("\n");
    int exact_to = 0; while (exact_to < 300 && seen[exact_to] == exact_to) exact_to++;
    say("  INFO: the status is exact for codes 0..%d, %d of 300 codes are altered\n", exact_to - 1, bad);
    expect(seen[0] == 0 && seen[1] == 1 && seen[2] == 2, "codes 0, 1 and 2 pass through");
}

static void m_spawn2(void)
{
    char t[64], buf[2048];
    int32_t pid; jstat_t st; int32_t got;
    /* a missing program, a directory, a non-wasm file: with absolute paths this time */
    FILE* f = fopen(sibling("notwasm.txt"), "w");
    if (f) { fputs("this is text, not a module\n", f); fclose(f); }
    struct { const char* what; const char* name; } cases[] = {
        { "missing program (absolute)", sibling("no-such-program.wasm") },
        { "a directory", "/w" }, { "a text file", sibling("notwasm.txt") },
        { "empty name", "" }, { "relative name", "wx31c.wasm" }, { "name with ./", "./wx31c.wasm" },
        { "absolute name, correct", child_path },
        { "a name that is a prefix of a path", "/w/wx31c" },
    };
    for (unsigned i = 0; i < sizeof cases / sizeof *cases; i++) {
        char* av[] = { (char*) cases[i].name, "exit", "6", NULL };
        int e = do_spawn(cases[i].name, av, NULL, NULL, 0, &pid);
        say("  spawn %-36s errno %-14s pid=%d", cases[i].what, en(e), pid);
        if (e == 0) { int j = do_join(pid, 0, &st, &got); say("  join %s %s", en(j), jdesc(&st, t)); }
        say("\n");
    }
    /* a spawn error consumes a pid: do pids keep growing? */
    int32_t a, b;
    char* av[] = { "/w/no", NULL };
    do_spawn("/w/no", av, NULL, NULL, 0, &a);
    do_spawn("/w/no", av, NULL, NULL, 0, &b);
    say("  two failed spawns reported pids %d and %d (a failed spawn %s a pid)\n", a, b, b > a ? "consumes" : "does not consume");
    /* environment: a variable of the parent (set with --env WX31_P=parent) */
    int cs;
    int r = capture("env", "WX31_P", "PATH", NULL, 0, buf, sizeof buf, &st, &cs, 5000);
    say("  child with NULL env sees: %s", buf);
    say("  (join %d, %s)\n", r, jdesc(&st, t));
    /* arguments: empty string, newline, long, many */
    {
        char* av2[] = { (char*) child_path, "args", "", "a\nb", "tail", NULL };
        int p[2]; xpipe(p);
        fdop_t o[2] = { op_dup2(1, p[1]), op_dup2(2, p[1]) };
        int e = do_spawn(child_path, av2, NULL, o, 2, &pid);
        close(p[1]);
        int eof; slurp(p[0], buf, sizeof buf, 5000, &eof); close(p[0]);
        say("  args with an empty string and an embedded newline (spawn errno %s):\n", en(e));
        for (char* l = strtok(buf, "\n"); l; l = strtok(NULL, "\n")) say("      %s\n", l);
        if (e == 0) do_join(pid, 0, &st, &got);
    }
    /* cwd: what is the child's working directory? */
    r = capture("cwd", NULL, NULL, NULL, 0, buf, sizeof buf, &st, &cs, 5000);
    say("  child's cwd: %s", buf);
    char mycwd[256]; uint32_t l = sizeof mycwd;
    say("  parent's getcwd: %s\n", getcwd(mycwd, sizeof mycwd) ? mycwd : "(failed)");
    (void) l;
    /* ids in the child */
    r = capture("ids", NULL, NULL, NULL, 0, buf, sizeof buf, &st, &cs, 5000);
    say("  child: %s", buf);
}

static void m_spawnio(void)
{
    static char buf[70000];
    char t[64];
    jstat_t st; int cs;
    /* 1. stdout and stderr captured; the child's stderr written too */
    {
        int r = capture("err", "to-stderr", NULL, NULL, 0, buf, sizeof buf, &st, &cs, 5000);
        say("  stderr captured: '%s' (join %d, %s)\n", buf, r, jdesc(&st, t));
        expect(r == 0 && !strcmp(buf, "to-stderr"), "the child's stderr went into the pipe and the pipe reached EOF");
    }
    /* 2. stdin from a pipe: 10000 bytes, 100 lines */
    {
        int s[2], o[2]; xpipe(s); xpipe(o);
        fdop_t ops[7] = { op_dup2(0, s[0]), op_dup2(1, o[1]), op_dup2(2, o[1]), op_close(s[0]), op_close(s[1]), op_close(o[0]), op_close(o[1]) };
        int32_t pid;
        int e = spawn_c(&pid, ops, 7, "cat", NULL, NULL);
        close(s[0]); close(o[1]);
        char line[101]; memset(line, 'a', 99); line[99] = '\n'; line[100] = 0;
        for (int i = 0; i < 100; i++) (void) !write(s[1], line, 100);
        close(s[1]);
        int eof; slurp(o[0], buf, sizeof buf, 5000, &eof); close(o[0]);
        jstat_t js; int32_t got;
        if (e == 0) join_to(pid, 5000, &js, &got);
        say("  stdin from a pipe: spawn %s, child said '%s'%s\n", en(e), strtok(buf, "\n") ? buf : "", eof ? "" : " (NO EOF: the child never saw end of input or never ended)");
        expect(e == 0 && eof && strstr(buf, "cat 10000 bytes, 100 lines"), "the child read all 10000 bytes and saw EOF when the parent closed its write end");
    }
    /* 3. pipe capacity: nonblocking writes until EAGAIN, nobody reading */
    {
        int c[2]; xpipe(c); set_nb(c[1]);
        char blk[512]; memset(blk, 'c', sizeof blk);
        long total = 0;
        for (;;) { ssize_t w = write(c[1], blk, sizeof blk); if (w <= 0) break; total += w; if (total > (8 << 20)) break; }
        say("  INFO: pipe capacity: %s (%ld bytes written without EAGAIN; the probe stops at 8 MiB)\n", total > (8 << 20) ? "at least 8 MiB, no back-pressure seen" : "bounded", total);
        close(c[0]); close(c[1]);
    }
    /* 4. bulk child output: 1,000,000 bytes through a pipe the parent drains */
    {
        int o[2]; xpipe(o);
        fdop_t ops[3] = { op_dup2(1, o[1]), op_close(o[0]), op_close(o[1]) };
        int32_t pid;
        int64_t t0 = now_ms();
        int e = spawn_c(&pid, ops, 3, "out", "1000000", NULL);
        close(o[1]);
        long total = 0; int eof = 0;
        char* big = malloc(1 << 16);
        int64_t end = now_ms() + 20000;
        while (now_ms() < end) {
            struct pollfd p = { o[0], POLLIN, 0 };
            if (poll(&p, 1, 100) <= 0) continue;
            ssize_t k = read(o[0], big, 1 << 16);
            if (k < 0) { if (errno == EAGAIN) continue; break; }
            if (k == 0) { eof = 1; break; }
            total += k;
        }
        close(o[0]); free(big);
        jstat_t js; int32_t got;
        if (e == 0) join_to(pid, 5000, &js, &got);
        say("  bulk: spawn %s, read %ld bytes, eof=%d, %ld ms\n", en(e), total, eof, (long) (now_ms() - t0));
        expect(e == 0 && eof && total == 1000000 + (long) strlen("\nout done\n"), "1,000,000 bytes plus the trailer arrived and the pipe reached EOF");
    }
    /* 5. echo: 512 KiB each way, interleaved with poll, both pipes nonblocking */
    {
        int s[2], o[2]; xpipe(s); xpipe(o);
        fdop_t ops[6] = { op_dup2(0, s[0]), op_dup2(1, o[1]), op_close(s[0]), op_close(s[1]), op_close(o[0]), op_close(o[1]) };
        int32_t pid;
        int e = spawn_c(&pid, ops, 6, "echo", NULL, NULL);
        close(s[0]); close(o[1]);
        set_nb(s[1]); set_nb(o[0]);
        const long N = 512 * 1024;
        char* src = malloc(N); char* dst = malloc(N);
        for (long i = 0; i < N; i++) src[i] = (char) ('A' + (i * 7 + i / 251) % 26);
        long sent = 0, recvd = 0; int eof = 0, wclosed = 0;
        int64_t t0 = now_ms(), end = t0 + 30000;
        while (now_ms() < end && !eof) {
            struct pollfd p[2]; int n = 0;
            if (!wclosed) { p[n].fd = s[1]; p[n].events = POLLOUT; p[n].revents = 0; n++; }
            p[n].fd = o[0]; p[n].events = POLLIN; p[n].revents = 0; n++;
            poll(p, n, 50);
            if (!wclosed && sent < N) {
                ssize_t w = write(s[1], src + sent, (size_t) (N - sent > 8192 ? 8192 : N - sent));
                if (w > 0) sent += w;
            }
            if (!wclosed && sent >= N) { close(s[1]); wclosed = 1; }
            ssize_t k = read(o[0], dst + recvd, (size_t) (N - recvd));
            if (k == 0) eof = 1; else if (k > 0) recvd += k;
        }
        close(o[0]);
        jstat_t js; int32_t got;
        if (e == 0) join_to(pid, 5000, &js, &got);
        say("  echo: sent %ld, received %ld, eof=%d, identical=%d, %ld ms\n", sent, recvd, eof, recvd == N && !memcmp(src, dst, N), (long) (now_ms() - t0));
        expect(e == 0 && eof && recvd == N && !memcmp(src, dst, N), "512 KiB through a child (stdin and stdout both pipes) came back identical");
        free(src); free(dst);
    }
}

static void m_spawnfd(void)
{
    char buf[4096], t[64];
    jstat_t st; int cs;
    int a[2]; xpipe(a);
    int rf = open(sibling("wx31.tmp"), O_RDWR | O_CREAT | O_TRUNC, 0644);
    int df = open("/w", O_RDONLY | O_DIRECTORY);
    int32_t dupd = -1, cl = -1;
    wx_fd_dup(a[1], &dupd);
    wx_fd_dup2(1, 40, 1, &cl);            /* cloexec duplicate of stdout */
    say("  parent fds: pipe %d,%d  regular file %d  directory %d  dup %d  cloexec-dup %d\n", a[0], a[1], rf, df, dupd, cl);
    for (int fd = 0; fd <= 41; fd++) if (is_open(fd)) { char b[16]; say("    parent fd %d %s\n", fd, ftype(fd, b)); }
    /* 1. no extra ops: what does the child get? */
    int r = capture("fds", "0", "45", NULL, 0, buf, sizeof buf, &st, &cs, 5000);
    say("  child with no extra ops (join %d %s):\n", r, jdesc(&st, t));
    for (char* l = strtok(buf, "\n"); l; l = strtok(NULL, "\n")) say("      %s\n", l);
    /* 2. dup2 op to a high number, and a close op */
    fdop_t more[2] = { op_dup2(25, a[0]), op_close(rf) };
    r = capture("fds", "0", "45", more, 2, buf, sizeof buf, &st, &cs, 5000);
    say("  child with dup2(25<-pipe read end) and close(file %d) (spawn errno %s, join %d):\n", rf, en(cs), r);
    for (char* l = strtok(buf, "\n"); l; l = strtok(NULL, "\n")) say("      %s\n", l);
    /* 3. a close op for an fd the parent does not have */
    fdop_t bad[1] = { op_close(33) };
    r = capture("fds", "0", "3", bad, 1, buf, sizeof buf, &st, &cs, 5000);
    say("  close op for an fd that is not open: spawn errno %s, join %d\n", en(cs), r);
    /* 4. a dup2 op from a closed source */
    fdop_t bad2[1] = { op_dup2(26, 34) };
    r = capture("fds", "0", "3", bad2, 1, buf, sizeof buf, &st, &cs, 5000);
    say("  dup2 op from a closed source fd: spawn errno %s, join %d\n", en(cs), r);
    /* 5. an open op */
    {
        fdop_t o; memset(&o, 0, sizeof o);
        const char* pth = sibling("wx31.tmp");
        o.cmd = OP_OPEN; o.fd = 27; o.src_fd = -1; o.path = (uint32_t) (uintptr_t) pth; o.path_len = (uint32_t) strlen(pth);
        o.dirflags = 1; o.oflags = 0; o.rights_base = ~0ull; o.rights_inh = ~0ull;
        r = capture("fds", "26", "28", &o, 1, buf, sizeof buf, &st, &cs, 5000);
        say("  open op (fd 27 <- wx31.tmp): spawn errno %s, join %d, child saw: %s\n", en(cs), r, buf[0] ? buf : "(nothing)");
    }
    /* 6. does the parent's own table survive all this? */
    expect(is_open(a[0]) && is_open(a[1]) && is_open(rf) && is_open(1) && is_open(2), "the parent's descriptors are all still open");
    /* 7. the deadlock shape: a child that inherits the write end of its own stdin pipe never sees EOF */
    {
        int s[2], o[2]; xpipe(s); xpipe(o);
        fdop_t ops[2] = { op_dup2(0, s[0]), op_dup2(1, o[1]) };     /* no close ops: the child inherits s[1] if inheritance is total */
        int32_t pid;
        int e = spawn_c(&pid, ops, 2, "cat", NULL, NULL);
        close(s[0]); close(o[1]);
        (void) !write(s[1], "hello\n", 6);
        close(s[1]);
        int eof; slurp(o[0], buf, sizeof buf, 3000, &eof);
        say("  child with no close ops and the parent closing its write end: eof=%d, output '%s'\n", eof, eof ? strtok(buf, "\n") : "(none)");
        if (!eof) { wx_proc_signal(pid, 9); }
        jstat_t js; int32_t got; if (e == 0) join_to(pid, 5000, &js, &got);
        close(o[0]);
    }
}

static void m_join(void)
{
    char t[64];
    jstat_t st; int32_t got, p1, p2;
    int j = do_join(-1, 0, &st, &got);
    say("  join(any) with no children: errno %s got=%d %s\n", en(j), got, jdesc(&st, t));
    j = do_join(4242, 0, &st, &got);
    say("  join(4242, no such process): errno %s %s\n", en(j), jdesc(&st, t));
    j = do_join(1, JF_NONBLOCK, &st, &got);
    say("  join(1 = ourselves, nonblocking): errno %s %s\n", en(j), jdesc(&st, t));
    /* a running child: nonblocking join, then blocking join with timing */
    int e = spawn_c(&p1, NULL, 0, "sleep", "400", "7");
    int64_t t0 = now_ms();
    j = do_join(p1, JF_NONBLOCK, &st, &got);
    say("  join(child, nonblocking) while it runs: errno %s got=%d %s (%ld ms)\n", en(j), got, jdesc(&st, t), (long) (now_ms() - t0));
    j = do_join(p1, 0, &st, &got);
    say("  join(child, blocking): errno %s got=%d %s after %ld ms\n", en(j), got, jdesc(&st, t), (long) (now_ms() - t0));
    expect(e == 0 && j == 0 && st.tag == J_EXIT && st.code == 7 && now_ms() - t0 >= 300, "the blocking join waited for the child and reported exit code 7");
    j = do_join(p1, 0, &st, &got);
    say("  join of the same pid again: errno %s %s\n", en(j), jdesc(&st, t));
    j = do_join(p1, JF_NONBLOCK, &st, &got);
    say("  ...and nonblocking: errno %s %s\n", en(j), jdesc(&st, t));
    /* join any with two children of different lifetimes */
    spawn_c(&p1, NULL, 0, "sleep", "500", "22");
    spawn_c(&p2, NULL, 0, "sleep", "100", "11");
    say("  two children: pid %d (500 ms, exit 22) and pid %d (100 ms, exit 11)\n", p1, p2);
    t0 = now_ms();
    j = do_join(-1, 0, &st, &got);
    say("  join(any) #1: errno %s got=%d %s after %ld ms\n", en(j), got, jdesc(&st, t), (long) (now_ms() - t0));
    expect(j == 0 && got == p2 && st.code == 11, "join(any) returned the child that ended first, and says which");
    j = do_join(-1, 0, &st, &got);
    say("  join(any) #2: errno %s got=%d %s after %ld ms\n", en(j), got, jdesc(&st, t), (long) (now_ms() - t0));
    j = do_join(-1, 0, &st, &got);
    say("  join(any) #3, none left: errno %s got=%d\n", en(j), got);
    /* a nonblocking join(any) polled to completion */
    spawn_c(&p1, NULL, 0, "sleep", "200", "5");
    t0 = now_ms();
    int polls = 0;
    do { nap(20); j = do_join(-1, JF_NONBLOCK, &st, &got); polls++; } while ((j == 0 && st.tag == J_NOTHING) && now_ms() - t0 < 5000);
    say("  polled join(any, nonblocking): %d polls, final errno %s got=%d %s, %ld ms\n", polls, en(j), got, jdesc(&st, t), (long) (now_ms() - t0));
    /* nonblocking join(any) with no children and with children still running */
    spawn_c(&p1, NULL, 0, "sleep", "300", "0");
    t0 = now_ms();
    j = do_join(-1, JF_NONBLOCK, &st, &got);
    say("  join(any, nonblocking) with one running child (300 ms): errno %s got=%d %s after %ld ms\n", en(j), got, jdesc(&st, t), (long) (now_ms() - t0));
    expect(now_ms() - t0 >= 200, "join(any) with the nonblocking flag still BLOCKED until the child ended (expected quirk: the flag is ignored for any)");
    do_join(p1, 0, &st, &got);
    j = do_join(-1, JF_NONBLOCK, &st, &got);
    say("  join(any, nonblocking) with no child at all: errno %s got=%d %s\n", en(j), got, jdesc(&st, t));
}

static void m_sig(void)
{
    char t[64];
    jstat_t st; int32_t got, pid;
    struct { int sig; const char* name; } sigs[] = { { 15, "TERM" }, { 9, "KILL" }, { 2, "INT" }, { 1, "HUP" }, { 3, "QUIT" }, { 10, "USR1" }, { 14, "ALRM" }, { 17, "CHLD" }, { 18, "CONT" }, { 0, "0 (existence)" } };
    for (unsigned i = 0; i < sizeof sigs / sizeof *sigs; i++) {
        int e = spawn_c(&pid, NULL, 0, "spin", NULL, NULL);
        if (e) { say("  spawn failed %s\n", en(e)); continue; }
        nap(100);
        int se = wx_proc_signal(pid, sigs[i].sig);
        int64_t t0 = now_ms();
        int j = 0, ended = 0;
        while (now_ms() - t0 < 1000) { j = do_join(pid, JF_NONBLOCK, &st, &got); if (j == 0 && st.tag != J_NOTHING) { ended = 1; break; } nap(20); }
        say("  signal %-14s: proc_signal %s; child %s", sigs[i].name, en(se), ended ? "ENDED" : "still running after 1 s");
        if (ended) say(" in %ld ms: %s", (long) (now_ms() - t0), jdesc(&st, t));
        if (!ended) { wx_proc_signal(pid, 9); join_to(pid, 2000, &st, &got); }
        say("\n");
    }
    int se = wx_proc_signal(4242, 15);
    say("  proc_signal to a pid that does not exist: %s\n", en(se));
    int e = spawn_c(&pid, NULL, 0, "abort", NULL, NULL);
    int j = e ? e : join_to(pid, 3000, &st, &got);
    say("  child that calls abort() (a trap): spawn %s, join %s %s\n", en(e), en(j), jdesc(&st, t));
    e = spawn_c(&pid, NULL, 0, "spin", NULL, NULL);
    nap(100);
    wx_proc_signal(pid, 9);
    j = join_to(pid, 3000, &st, &got);
    say("  INFO: a child killed with signal 9 is reported as %s\n", jdesc(&st, t));
    expect(j == 0 && st.tag == J_EXIT && st.code == 27, "a killed child is reported as a normal exit with code 27 (EINTR), never as tag SIGNAL");
}


/* a child blocked in read(0): is it killable?  The parent never blocks: it polls with a 4 s limit. */
static void m_sigblocked(void)
{
    char t[64];
    int s[2]; xpipe(s);
    fdop_t ops[3] = { op_dup2(0, s[0]), op_close(s[0]), op_close(s[1]) };     /* the child must not keep a copy of its own stdin's write end */
    int32_t pid; jstat_t st; int32_t got;
    int e = spawn_c(&pid, ops, 3, "hold", NULL, NULL);
    say("  child 'hold' reads stdin from a pipe whose write end the parent keeps open: spawn %s pid=%d\n", en(e), pid);
    nap(300);
    int j = do_join(pid, JF_NONBLOCK, &st, &got);
    say("  after 300 ms, nonblocking join: %s %s (still running expected)\n", en(j), jdesc(&st, t));
    int sigs[] = { 15, 9 };
    for (int k = 0; k < 2; k++) {
        int se = wx_proc_signal(pid, sigs[k]);
        say("  proc_signal(%d): %s\n", sigs[k], en(se));
        int64_t t0 = now_ms();
        int ended = 0;
        while (now_ms() - t0 < 4000) {
            j = do_join(pid, JF_NONBLOCK, &st, &got);
            if (j == 0 && st.tag != J_NOTHING) { ended = 1; break; }
            nap(50);
        }
        say("  after signal %d: %s in %ld ms; join %s %s\n", sigs[k], ended ? "child ended" : "child STILL RUNNING after 4 s", (long) (now_ms() - t0), en(j), jdesc(&st, t));
        if (ended) break;
    }
    /* the way out that does work: close the write end, the child sees EOF */
    close(s[1]);
    close(s[0]);
    int64_t t0 = now_ms(), ended = 0;
    while (now_ms() - t0 < 4000) { j = do_join(pid, JF_NONBLOCK, &st, &got); if (j == 0 && st.tag != J_NOTHING) { ended = 1; break; } nap(50); }
    say("  after closing the write end: %s (join %s %s)\n", ended ? "child ended" : "child still running", en(j), jdesc(&st, t));
    expect(ended && st.tag == J_EXIT && st.code == 0, "control: with its own write end closed, the blocked child does end when the parent closes the pipe (EOF), exit code 0");
    if (!ended) { wx_proc_signal(pid, 9); }
}


static void m_orphan(void)
{
    int32_t pid;
    int e = spawn_c(&pid, NULL, 0, "spin", NULL, NULL);
    say("  spawned a child that spins forever: %s pid=%d; the parent now exits without joining it\n", en(e), pid);
}


static void m_exec(void)
{
    char* av[] = { (char*) child_path, "args", "execd", NULL };
    say("  calling proc_exec4 on the child with no fork first ...\n");
    int e = wx_proc_exec4(child_path, (uint32_t) strlen(child_path), av, 3, NULL, 0, 0, "", 0);
    say("  proc_exec4 RETURNED errno %s: the calling process was not replaced\n", en(e));
}

/* ---- threads: spawn from one, join in another, and the others keep running ---- */
static volatile int g_joined;
static int32_t g_pid;
static jstat_t g_st;
static int g_je;
static int64_t g_jt0, g_jt1;
static void* th_join(void* a)
{
    (void) a;
    int32_t got;
    g_jt0 = now_ms();
    g_je = do_join(g_pid, 0, &g_st, &got);
    g_jt1 = now_ms();
    __atomic_store_n(&g_joined, 1, __ATOMIC_SEQ_CST);
    return NULL;
}
static void m_spawnthr(void)
{
    char t[64];
    pthread_t b;
    int e = spawn_c(&g_pid, NULL, 0, "sleep", "800", "5");
    say("  main spawned the child: %s pid=%d\n", en(e), g_pid);
    pthread_create(&b, NULL, th_join, NULL);
    /* meanwhile this thread allocates and frees megabytes (memory.grow on shared memory) and ticks */
    int64_t last = now_ms(), maxgap = 0, t0 = last;
    long ticks = 0; long grown = 0;
    while (!__atomic_load_n(&g_joined, __ATOMIC_SEQ_CST) && now_ms() - t0 < 10000) {
        char* m = malloc(1 << 20);
        if (m) { memset(m, 1, 1 << 20); grown++; free(m); }
        nap(5);
        int64_t n = now_ms();
        if (n - last > maxgap) maxgap = n - last;
        last = n; ticks++;
    }
    pthread_join(b, NULL);
    say("  [joiner thread] join errno %s %s after %ld ms\n", en(g_je), jdesc(&g_st, t), (long) (g_jt1 - g_jt0));
    say("  main thread during that join: %ld ticks, %ld MiB allocated and freed, longest gap between ticks %ld ms\n", ticks, grown, (long) maxgap);
    expect(e == 0 && g_je == 0 && g_st.tag == J_EXIT && g_st.code == 5 && g_jt1 - g_jt0 >= 600, "join in another thread waited for the child and reported exit code 5");
    expect(ticks > 40 && maxgap < 400, "other threads keep running (and growing memory) while a thread is blocked in proc_join");
}


/* ---- who may spawn and who may join: the same 600 ms child, four arrangements ---- */
struct tm_arg { int32_t pid; volatile int go, done; int e; jstat_t st; int64_t ms; };
static void* tm_spawn_hold(void* a)         /* spawns, then stays alive until told */
{
    struct tm_arg* t = a;
    t->e = spawn_c(&t->pid, NULL, 0, "sleep", "600", "5");
    __atomic_store_n(&t->done, 1, __ATOMIC_SEQ_CST);
    while (!__atomic_load_n(&t->go, __ATOMIC_SEQ_CST)) nap(10);
    return NULL;
}
static void* tm_spawn_exit(void* a)         /* spawns and exits at once */
{
    struct tm_arg* t = a;
    t->e = spawn_c(&t->pid, NULL, 0, "sleep", "600", "5");
    return NULL;
}
static void* tm_join(void* a)
{
    struct tm_arg* t = a;
    int32_t got; int64_t t0 = now_ms();
    t->e = do_join(t->pid, 0, &t->st, &got);
    t->ms = now_ms() - t0;
    __atomic_store_n(&t->done, 1, __ATOMIC_SEQ_CST);
    return NULL;
}
static void tm_report(const char* what, struct tm_arg* t)
{
    char b[64];
    say("  %-58s join %s %s after %ld ms\n", what, en(t->e), jdesc(&t->st, b), (long) t->ms);
}
static void m_thrmatrix(void)
{
    struct tm_arg t; pthread_t a, b; int32_t got; int64_t t0;
    /* A: main spawns, main joins */
    memset(&t, 0, sizeof t);
    spawn_c(&t.pid, NULL, 0, "sleep", "600", "5");
    t0 = now_ms(); t.e = do_join(t.pid, 0, &t.st, &got); t.ms = now_ms() - t0;
    tm_report("A  main spawns, main joins", &t);
    /* B: main spawns, another thread joins */
    memset(&t, 0, sizeof t);
    spawn_c(&t.pid, NULL, 0, "sleep", "600", "5");
    pthread_create(&b, NULL, tm_join, &t); pthread_join(b, NULL);
    tm_report("B  main spawns, a thread joins", &t);
    /* C: a thread spawns and stays alive, main joins */
    memset(&t, 0, sizeof t);
    pthread_create(&a, NULL, tm_spawn_hold, &t);
    while (!__atomic_load_n(&t.done, __ATOMIC_SEQ_CST)) nap(5);
    t0 = now_ms(); t.e = do_join(t.pid, 0, &t.st, &got); t.ms = now_ms() - t0;
    tm_report("C  a thread spawns and stays alive, main joins", &t);
    __atomic_store_n(&t.go, 1, __ATOMIC_SEQ_CST); pthread_join(a, NULL);
    /* D: a thread spawns and exits, main joins */
    memset(&t, 0, sizeof t);
    pthread_create(&a, NULL, tm_spawn_exit, &t); pthread_join(a, NULL);
    t0 = now_ms(); t.e = do_join(t.pid, 0, &t.st, &got); t.ms = now_ms() - t0;
    tm_report("D  a thread spawns and has exited, main joins", &t);
    /* E: a thread spawns and exits, a second thread joins */
    struct tm_arg u; memset(&u, 0, sizeof u);
    pthread_create(&a, NULL, tm_spawn_exit, &u); pthread_join(a, NULL);
    pthread_create(&b, NULL, tm_join, &u); pthread_join(b, NULL);
    tm_report("E  a thread spawns and has exited, another thread joins", &u);
}

/* ---- the vfork shape with other threads running: whose environment does a second thread see? ---- */
static volatile int g_phase;      /* 0 start, 1 main is in the child environment, 2 helper done */
static int32_t g_helper_pid_seen, g_helper_dup;
static int g_helper_stdout_ok;
static void* th_helper(void* a)
{
    (void) a;
    while (__atomic_load_n(&g_phase, __ATOMIC_SEQ_CST) < 1) nap(2);
    nap(100);
    int32_t pid = -1;
    wx_proc_id(&pid);
    g_helper_pid_seen = pid;
    int32_t d = -1;
    wx_fd_dup(2, &d);                 /* the helper makes a new fd while main is in the child environment */
    g_helper_dup = d;
    g_helper_stdout_ok = write(1, "  [helper wrote to stdout during the child environment]\n", 56) == 56;
    __atomic_store_n(&g_phase, 2, __ATOMIC_SEQ_CST);
    return NULL;
}
static void m_forkenvthr(void)
{
    pthread_t h;
    pthread_create(&h, NULL, th_helper, NULL);
    int p[2]; xpipe(p);
    int32_t cpid = -1, before = -1, mid = -1, after = -1;
    wx_proc_id(&before);
    int e = wx_proc_fork_env(&cpid);
    wx_proc_id(&mid);
    if (e != 0) { say("  proc_fork_env errno %s\n", en(e)); return; }
    __atomic_store_n(&g_phase, 1, __ATOMIC_SEQ_CST);
    wx_fd_renumber(p[1], 1);                                    /* child environment: stdout := pipe */
    while (__atomic_load_n(&g_phase, __ATOMIC_SEQ_CST) < 2) nap(5);   /* wait while the helper runs, still in the child environment */
    char* av[] = { (char*) child_path, "args", "x", NULL };
    int e2 = wx_proc_exec4(child_path, (uint32_t) strlen(child_path), av, 3, NULL, 0, 0, "", 0);
    wx_proc_id(&after);
    char t[16];
    say("  main: before=%d in-child-env=%d after exec=%d (exec errno %s); main's stdout is %s\n", before, mid, after, en(e2), ftype(1, t));
    say("  helper thread saw proc_id=%d while main was in the child environment (%s)\n", g_helper_pid_seen,
        g_helper_pid_seen == mid ? "it saw the CHILD's identity: the environment swap is process-wide" : g_helper_pid_seen == before ? "it kept the PARENT's identity: the swap is per thread" : "something else");
    say("  helper's fd_dup(2) gave fd %d; helper's write to stdout %s\n", g_helper_dup, g_helper_stdout_ok ? "worked" : "failed");
    say("  after the exec returned: fd %d is %s in main\n", g_helper_dup, is_open(g_helper_dup) ? "OPEN (the helper's fd survived in the parent)" : "CLOSED (it was made in the child's table)");
    close(p[1]);
    char buf[512]; int eof; slurp(p[0], buf, sizeof buf, 2000, &eof);
    say("  the child's stdout went to the pipe: %s\n", strstr(buf, "arg 1=args") ? "yes" : "NO");
    jstat_t st; int32_t got; join_to(cpid, 3000, &st, &got);
    pthread_join(h, NULL);
    expect(e2 == 0 && after == before, "the vfork shape also works with a second thread alive");
}


/* ---- what exactly happens to a child whose spawning thread exits? ---- */
struct td_arg { int32_t pid; int e; int mode; int pw; };
static void* td_thread(void* a)
{
    struct td_arg* t = a;
    fdop_t ops[2] = { op_dup2(1, t->pw), op_close(t->pw) };
    if (t->mode == 1) t->e = spawn_c(&t->pid, ops, 2, "out", "100", NULL);              /* output, then the thread exits at once */
    else if (t->mode == 2) { t->e = spawn_c(&t->pid, NULL, 0, "sleep", "300", "5"); nap(900); }   /* the child ends first, then the thread exits */
    else if (t->mode == 3) { t->e = spawn_c(&t->pid, NULL, 0, "sleep", "900", "5"); nap(300); }   /* the thread exits while the child still runs */
    return NULL;
}
static void m_thrdie(void)
{
    static char buf[512];
    jstat_t st; int32_t got; char t[64];
    for (int mode = 1; mode <= 3; mode++) {
        struct td_arg a = { -1, 0, mode, -1 };
        int p[2] = { -1, -1 };
        if (mode == 1) { xpipe(p); a.pw = p[1]; }
        pthread_t th;
        int64_t t0 = now_ms();
        pthread_create(&th, NULL, td_thread, &a);
        pthread_join(th, NULL);
        say("  mode %d: the spawner thread has exited (after %ld ms), spawn %s pid=%d\n", mode, (long) (now_ms() - t0), en(a.e), a.pid);
        if (mode == 1) {
            close(p[1]);
            int eof; long n = slurp(p[0], buf, sizeof buf, 3000, &eof); close(p[0]);
            say("      the child's output: %ld bytes, eof=%d%s\n", n, eof, n == 0 ? " (nothing: the child did not get to run)" : "");
        }
        int j = join_to(a.pid, 3000, &st, &got);
        say("      join: %s %s after another %ld ms\n", en(j), jdesc(&st, t), (long) (now_ms() - t0));
    }
}


/* ---- how large can the descriptor table be, and what does it cost to find the open descriptors? ---- */
static void m_fdscan(void)
{
    int open_fds = 0, highest = -1;
    int64_t t0 = now_ms();
    for (int fd = 0; fd < 4096; fd++) if (is_open(fd)) { open_fds++; highest = fd; }
    say("  fstat scan of fds 0..4095: %d open, highest %d, %ld ms\n", open_fds, highest, (long) (now_ms() - t0));
    int32_t r = -1; int e;
    long mins[] = { 4096, 65536, 1L << 20, 1L << 24, 1L << 30, 0x7fffffffL };
    for (unsigned i = 0; i < sizeof mins / sizeof *mins; i++) {
        r = -1;
        e = wx_fd_dup2(1, (int32_t) mins[i], 0, &r);
        say("  fd_dup2(1, min=%ld): errno %s -> fd %d\n", mins[i], en(e), r);
        if (e == 0) close(r);
    }
    /* open many descriptors: is there a limit? */
    int n = 0, last = -1, ee = 0;
    for (; n < 20000; n++) { int32_t d; ee = wx_fd_dup(1, &d); if (ee) break; last = d; }
    say("  fd_dup(1) repeated: %d descriptors made before %s (last fd %d)\n", n, ee ? en(ee) : "the probe stopped at 20000", last);
    for (int fd = 6; fd <= last; fd++) close(fd);
    expect(1, "fdscan probe finished (the lines above are the result)");
}

static void m_argstat(void)
{
    static char big[200000];
    char t[64]; jstat_t st; int32_t got, pid;
    /* 200 arguments */
    {
        static char* av[260]; static char num[260][8];
        int n = 0; av[n++] = (char*) child_path; av[n++] = "argstat";
        for (int i = 0; i < 200; i++) { snprintf(num[i], 8, "a%d", i); av[n++] = num[i]; }
        av[n] = NULL;
        int p[2]; xpipe(p);
        fdop_t ops[3] = { op_dup2(1, p[1]), op_close(p[0]), op_close(p[1]) };
        int e = do_spawn(child_path, av, NULL, ops, 3, &pid);
        close(p[1]);
        static char buf[256]; int eof; slurp(p[0], buf, sizeof buf, 3000, &eof); close(p[0]);
        say("  200 arguments: spawn %s, child said: %s", en(e), buf[0] ? buf : "(nothing)\n");
        if (e == 0) join_to(pid, 3000, &st, &got);
    }
    /* one argument of 100,000 bytes */
    {
        memset(big, 'z', 100000); big[100000] = 0;
        char* av[] = { (char*) child_path, "argstat", big, NULL };
        int p[2]; xpipe(p);
        fdop_t ops[3] = { op_dup2(1, p[1]), op_close(p[0]), op_close(p[1]) };
        int e = do_spawn(child_path, av, NULL, ops, 3, &pid);
        close(p[1]);
        static char buf[256]; int eof; slurp(p[0], buf, sizeof buf, 3000, &eof); close(p[0]);
        say("  one 100,000-byte argument: spawn %s, child said: %s", en(e), buf[0] ? buf : "(nothing)\n");
        if (e == 0) join_to(pid, 3000, &st, &got);
    }
    /* an environment of 300 variables */
    {
        static char* ev[310]; static char kv[310][24];
        int n = 0;
        for (int i = 0; i < 300; i++) { snprintf(kv[i], 24, "WXV%d=val%d", i, i); ev[n++] = kv[i]; }
        ev[n] = NULL;
        char* av[] = { (char*) child_path, "env", "WXV0", "WXV299", "WXV300", NULL };
        int p[2]; xpipe(p);
        fdop_t ops[3] = { op_dup2(1, p[1]), op_close(p[0]), op_close(p[1]) };
        int e = do_spawn(child_path, av, ev, ops, 3, &pid);
        close(p[1]);
        static char buf[256]; int eof; slurp(p[0], buf, sizeof buf, 3000, &eof); close(p[0]);
        say("  an environment of 300 variables: spawn %s, child said:\n%s", en(e), buf);
        if (e == 0) join_to(pid, 3000, &st, &got);
    }
    (void) t;
    expect(1, "argstat probe finished (the lines above are the result)");
}

static void m_many(void)
{
    int32_t pid; jstat_t st; int32_t got;
    int64_t t0 = now_ms();
    int okc = 0; int32_t first = -1, last = -1;
    for (int i = 0; i < 30; i++) {
        int e = spawn_c(&pid, NULL, 0, "exit", "0", NULL);
        if (i == 0) first = pid;
        last = pid;
        int j = e ? e : do_join(pid, 0, &st, &got);
        if (!e && !j && st.tag == J_EXIT && st.code == 0) okc++;
    }
    say("  30 sequential spawn+join: %d ok, pids %d..%d, %ld ms (%ld ms each)\n", okc, first, last, (long) (now_ms() - t0), (long) ((now_ms() - t0) / 30));
    expect(okc == 30, "all 30 sequential children ran and were joined");
    /* ten at once, joined with join(any) */
    t0 = now_ms();
    int started = 0, seen = 0, sum = 0;
    for (int i = 0; i < 10; i++) { char num[8]; snprintf(num, sizeof num, "%d", 100 + i * 20); if (spawn_c(&pid, NULL, 0, "sleep", num, "1") == 0) started++; }
    for (int i = 0; i < started; i++) { int j = do_join(-1, 0, &st, &got); if (j == 0 && st.tag == J_EXIT) { seen++; sum += st.code; } }
    say("  10 concurrent children: started %d, joined %d via join(any), exit codes sum %d, %ld ms\n", started, seen, sum, (long) (now_ms() - t0));
    expect(started == 10 && seen == 10 && sum == 10, "ten concurrent children were all collected by join(any)");
    /* sixty at once: a limit? */
    t0 = now_ms();
    int s2 = 0, e2 = 0;
    for (int i = 0; i < 60; i++) { int e = spawn_c(&pid, NULL, 0, "sleep", "300", "0"); if (e == 0) s2++; else if (!e2) e2 = e; }
    int seen2 = 0;
    for (int i = 0; i < s2; i++) { int j = do_join(-1, 0, &st, &got); if (j == 0) seen2++; }
    say("  60 concurrent children: started %d (first error %s), joined %d, %ld ms\n", s2, en(e2), seen2, (long) (now_ms() - t0));
}

static void m_fork(const char* which)
{
    int32_t pid = -7;
    if (!strcmp(which, "fork1") || !strcmp(which, "fork0")) {
        int copy = !strcmp(which, "fork1");
        say("  calling proc_fork(copy_memory=%d) in a plain module ...\n", copy);
        int e = wx_proc_fork(copy, &pid);
        say("  proc_fork returned errno %s pid=%d (%s)\n", en(e), pid, e ? "failed" : pid == 0 ? "we are the child" : "we are the parent");
        if (e == 0 && pid == 0) { say("  [child] running; exiting 3\n"); _exit(3); }
        if (e == 0 && pid > 0) { jstat_t st; int32_t got; char t[64]; int j = do_join(pid, 0, &st, &got); say("  [parent] join errno %s %s\n", en(j), jdesc(&st, t)); }
        return;
    }
    /* forkenv: the vfork-style call.  The child environment shares our memory; fd changes made now belong to
       the child; the next successful exec (or exit2) returns here as the parent. */
    int p[2]; xpipe(p);
    int32_t before = -1, mid = -1, after = -1;
    wx_proc_id(&before);
    int e = wx_proc_fork_env(&pid);
    wx_proc_id(&mid);
    say("  proc_fork_env: errno %s pid=%d; proc_id before=%d now=%d\n", en(e), pid, before, mid);
    if (e != 0) return;
    int r1 = wx_fd_renumber(p[1], 1);             /* in the child environment: stdout := pipe */
    char* av[] = { (char*) child_path, "args", "via-fork-env", NULL };
    int e2 = wx_proc_exec4(child_path, (uint32_t) strlen(child_path), av, 3, NULL, 0, 0, "", 0);
    wx_proc_id(&after);
    char t[16];
    say("  after proc_exec4: errno %s; proc_id now=%d; renumber errno was %s; our stdout is %s\n", en(e2), after, en(r1), ftype(1, t));
    (void) !write(1, "  [parent stdout still works]\n", 30);
    close(p[1]);
    char buf[1024]; int eof;
    slurp(p[0], buf, sizeof buf, 3000, &eof);
    say("  the child's stdout through the pipe (eof=%d): %s\n", eof, buf);
    jstat_t st; int32_t got; char tt[64];
    int j = do_join(pid, 0, &st, &got);
    say("  join(%d): errno %s %s\n", pid, en(j), jdesc(&st, tt));
    expect(e2 == 0 && after == before && eof && strstr(buf, "via-fork-env"), "vfork shape: exec returned in the parent, which kept its stdout, and the child's output went to the pipe");
}

/* ---- name resolution ---------------------------------------------------------------------- */
static void show_addrs(const addrip_t* a, uint32_t n)
{
    for (uint32_t i = 0; i < n && i < 8; i++) {
        if (a[i].tag == 1) say("      [%u] inet4 %u.%u.%u.%u\n", i, a[i].a[0], a[i].a[1], a[i].a[2], a[i].a[3]);
        else if (a[i].tag == 2) { say("      [%u] inet6 ", i); for (int k = 0; k < 16; k += 2) say("%02x%02x%s", a[i].a[k], a[i].a[k + 1], k < 14 ? ":" : ""); say("\n"); }
        else say("      [%u] tag %u\n", i, a[i].tag);
    }
}
static void m_resolve(void)
{
    static addrip_t addrs[16];
    const char* names[] = { "localhost", "127.0.0.1", "10.1.2.3", "::1", "0x7f.1", "example.com", "no-such-host.invalid", "",
                            "localhost.", "LOCALHOST", "a b", "256.1.1.1", "1.2.3", "host.docker.internal", "dns.google" };
    for (unsigned i = 0; i < sizeof names / sizeof *names; i++) {
        uint32_t got = 99;
        memset(addrs, 0, sizeof addrs);
        int64_t t0 = now_ms();
        int e = wx_resolve(names[i], (uint32_t) strlen(names[i]), 0, addrs, 16, &got);
        say("  resolve(\"%s\"): errno %s, %u address(es), %ld ms\n", names[i], en(e), got, (long) (now_ms() - t0));
        if (e == 0) show_addrs(addrs, got);
    }
    /* extra names from the environment: WX31_NAMES="example.com,dns.google" (wx31.sh sets it from NAME_HOSTS) */
    const char* extra = getenv("WX31_NAMES");
    if (extra) {
        char* dup = strdup(extra);
        for (char* nm = strtok(dup, ","); nm; nm = strtok(NULL, ",")) {
            uint32_t g = 99;
            memset(addrs, 0, sizeof addrs);
            int64_t t0 = now_ms();
            int e = wx_resolve(nm, (uint32_t) strlen(nm), 0, addrs, 16, &g);
            say("  resolve(\"%s\") [extra]: errno %s, %u address(es), %ld ms\n", nm, en(e), g, (long) (now_ms() - t0));
            if (e == 0) show_addrs(addrs, g);
        }
        free(dup);
    }
    /* buffer sizes and the port hint */
    uint32_t got = 99;
    int e = wx_resolve("localhost", 9, 0, addrs, 0, &got);
    say("  resolve(localhost, buffer of 0): errno %s, count %u\n", en(e), got);
    got = 99; e = wx_resolve("localhost", 9, 0, addrs, 1, &got);
    say("  resolve(localhost, buffer of 1): errno %s, count %u\n", en(e), got);
    got = 99; e = wx_resolve("localhost", 9, 8080, addrs, 16, &got);
    say("  resolve(localhost, port hint 8080): errno %s, count %u\n", en(e), got);
    char longname[400]; memset(longname, 'a', 300); longname[300] = 0;
    got = 99; e = wx_resolve(longname, 300, 0, addrs, 16, &got);
    say("  resolve(300-character name): errno %s, count %u\n", en(e), got);
    expect(1, "resolve probe finished (the table above is the result)");
}

/* ---- socket options and status -------------------------------------------------------------- */
static void mk_addr(wx_addr_t* a, uint16_t port) { memset(a, 0, sizeof *a); a->tag = 1; a->port = port; a->ip[0] = 127; a->ip[3] = 1; }
static void opt_census(const char* label, int fd)
{
    say("  option census, %s (fd %d): only options that answer are listed (F = flag, S = size, T = time)\n", label, fd);
    for (int o = 0; o <= 16; o++) {
        uint8_t fv = 0xEE; uint64_t sv = 0xEEEEEEEEEEEEEEEEull; uint64_t tv[3] = { 0xEEEE, 0xEEEE, 0xEEEE };
        int ef = wx_sock_get_opt_flag(fd, o, &fv), es = wx_sock_get_opt_size(fd, o, &sv), et = wx_sock_get_opt_time(fd, o, tv);
        if (ef == 0 || es == 0 || et == 0) {
            say("      opt %2d:", o);
            if (ef == 0) say("  F=%u", fv); else say("  F:%d", ef);
            if (es == 0) say("  S=%llu", (unsigned long long) sv); else say("  S:%d", es);
            if (et == 0) say("  T=ok"); else say("  T:%d", et);
            say("\n");
        }
    }
}
static void m_sockopt(void)
{
    int32_t ls = -1, cs = -1, as = -1;
    wx_addr_t a, loc;
    uint8_t st = 0xEE;
    int e = wx_sock_open(AF4, SOCK_STREAM_, PROTO_TCP, &ls);
    say("  sock_open (listener): errno %s fd %d\n", en(e), ls);
    if (e) { say("  (no sockets: run with --net)\n"); return; }
    e = wx_sock_status(ls, &st);
    say("  sock_status of a fresh socket: errno %s status %u (0 opening, 1 opened, 2 closed, 3 failed)\n", en(e), st);
    mk_addr(&a, 0);
    e = wx_sock_bind(ls, &a);
    say("  bind 127.0.0.1:0: errno %s\n", en(e));
    e = wx_sock_listen(ls, 8);
    say("  listen: errno %s\n", en(e));
    memset(&loc, 0, sizeof loc);
    e = wx_sock_addr_local(ls, &loc);
    uint16_t port = loc.port;
    say("  local address: errno %s, port field %u (host order) / %u (swapped)\n", en(e), port, (uint16_t) ((port << 8) | (port >> 8)));
    uint16_t hport = (uint16_t) ((port << 8) | (port >> 8));     /* the shim swaps the output */
    e = wx_sock_status(ls, &st);
    say("  sock_status of the listener: errno %s status %u\n", en(e), st);
    opt_census("listener", ls);
    /* nonblocking connect to the listener */
    wx_sock_open(AF4, SOCK_STREAM_, PROTO_TCP, &cs);
    set_nb(cs);
    mk_addr(&a, hport);
    e = wx_sock_connect(cs, &a);
    say("  nonblocking connect to the listener: errno %s (%s)\n", en(e), e == 0 ? "completed at once" : "pending or failed");
    struct pollfd pf = { cs, POLLOUT, 0 };
    int pr = poll(&pf, 1, 2000);
    say("  poll for POLLOUT: %d, revents 0x%x\n", pr, pf.revents);
    e = wx_sock_status(cs, &st);
    say("  sock_status of the client: errno %s status %u\n", en(e), st);
    uint64_t le = 99; int e2 = wx_sock_get_opt_size(cs, 11, &le);
    say("  LAST_ERROR (opt 11) via get_opt_size on the client: errno %s value %llu\n", en(e2), (unsigned long long) le);
    uint8_t lf = 99; int e3 = wx_sock_get_opt_flag(cs, 11, &lf);
    say("  LAST_ERROR (opt 11) via get_opt_flag on the client: errno %s value %u\n", en(e3), lf);
    opt_census("connected client", cs);
    int e4 = wx_sock_status(cs, &st);
    (void) e4;
    /* accept side status */
    /* refused: a port nobody listens on */
    int32_t tmp = -1; wx_sock_open(AF4, SOCK_STREAM_, PROTO_TCP, &tmp);
    mk_addr(&a, 0); wx_sock_bind(tmp, &a);
    memset(&loc, 0, sizeof loc); wx_sock_addr_local(tmp, &loc);
    uint16_t dead = (uint16_t) ((loc.port << 8) | (loc.port >> 8));
    close(tmp);
    int32_t rs = -1; wx_sock_open(AF4, SOCK_STREAM_, PROTO_TCP, &rs);
    set_nb(rs);
    mk_addr(&a, dead);
    e = wx_sock_connect(rs, &a);
    say("  nonblocking connect to a closed port %u: errno %s\n", dead, en(e));
    struct pollfd pf2 = { rs, POLLOUT, 0 };
    pr = poll(&pf2, 1, 2000);
    say("  poll: %d, revents 0x%x (POLLOUT 0x%x, POLLERR 0x%x, POLLHUP 0x%x)\n", pr, pf2.revents, POLLOUT, POLLERR, POLLHUP);
    e = wx_sock_status(rs, &st);
    say("  sock_status after the refusal: errno %s status %u\n", en(e), st);
    le = 99; e2 = wx_sock_get_opt_size(rs, 11, &le);
    say("  LAST_ERROR via get_opt_size after the refusal: errno %s value %llu (14 = CONNREFUSED)\n", en(e2), (unsigned long long) le);
    lf = 99; e3 = wx_sock_get_opt_flag(rs, 11, &lf);
    say("  LAST_ERROR via get_opt_flag after the refusal: errno %s value %u\n", en(e3), lf);
    le = 99; e2 = wx_sock_get_opt_size(rs, 11, &le);
    say("  LAST_ERROR read a second time: errno %s value %llu (is it cleared by reading?)\n", en(e2), (unsigned long long) le);
    char b1[1]; ssize_t r = read(rs, b1, 1);
    say("  read on the refused socket: %zd errno %d\n", r, r < 0 ? errno : 0);
    expect(1, "sockopt probe finished (the lines above are the result)");
    (void) as;
}

static void m_nonet(void)
{
    int32_t tcp = -1, udp = -1, ts = -1; static addrip_t addrs[4]; uint32_t got = 0;
    wx_addr_t ad;
    int e = wx_sock_open(AF4, SOCK_STREAM_, PROTO_TCP, &tcp);
    say("  sock_open TCP: errno %s fd %d\n", en(e), tcp);
    e = wx_sock_open(AF4, SOCK_DGRAM_, PROTO_UDP, &udp);
    say("  sock_open UDP: errno %s fd %d\n", en(e), udp);
    mk_addr(&ad, 0);
    e = wx_sock_bind(tcp, &ad);
    say("  bind TCP 127.0.0.1:0: errno %s\n", en(e));
    e = wx_sock_listen(tcp, 4);
    say("  listen: errno %s\n", en(e));
    mk_addr(&ad, 9);
    e = wx_sock_connect(udp, &ad);
    say("  connect UDP to 127.0.0.1:9: errno %s\n", en(e));
    wx_sock_open(AF4, SOCK_STREAM_, PROTO_TCP, &ts);
    e = wx_sock_connect(ts, &ad);
    say("  connect TCP to 127.0.0.1:9: errno %s\n", en(e));
    e = wx_resolve("localhost", 9, 0, addrs, 4, &got);
    say("  resolve(localhost): errno %s count %u\n", en(e), got);
    e = wx_resolve("127.0.0.1", 9, 0, addrs, 4, &got);
    say("  resolve(127.0.0.1): errno %s count %u\n", en(e), got);
    uint8_t st = 0;
    e = wx_sock_status(5, &st);
    say("  sock_status(5, not a socket): errno %s\n", en(e));
    int p[2];
    e = xpipe(p) == 0 ? 0 : errno;
    say("  fd_pipe without --net: %s\n", e == 0 ? "works" : en(e));
    int32_t pid; char* av[] = { (char*) child_path, "exit", "0", NULL };
    e = do_spawn(child_path, av, NULL, NULL, 0, &pid);
    say("  proc_spawn3 without --net: errno %s\n", en(e));
    if (e == 0) { jstat_t s2; int32_t g; join_to(pid, 3000, &s2, &g); }
    expect(1, "nonet probe finished (the lines above are the result)");
}

int main(int argc, char** argv)
{
    const char* mode = argc > 1 ? argv[1] : "";
    if (argc > 2) child_path = argv[2];
    say("wx31 %s\n", mode);
    if (!strcmp(mode, "ids")) m_ids();
    else if (!strcmp(mode, "dup")) m_dup();
    else if (!strcmp(mode, "dup2")) m_dup2();
    else if (!strcmp(mode, "renum")) m_renum();
    else if (!strcmp(mode, "spawn")) m_spawn();
    else if (!strcmp(mode, "spawn2")) m_spawn2();
    else if (!strcmp(mode, "exitsweep")) m_exitsweep();
    else if (!strcmp(mode, "spawnio")) m_spawnio();
    else if (!strcmp(mode, "spawnfd")) m_spawnfd();
    else if (!strcmp(mode, "join")) m_join();
    else if (!strcmp(mode, "sig")) m_sig();
    else if (!strcmp(mode, "exec")) m_exec();
    else if (!strcmp(mode, "orphan")) m_orphan();
    else if (!strcmp(mode, "sigblocked")) m_sigblocked();
    else if (!strcmp(mode, "spawnthr")) m_spawnthr();
    else if (!strcmp(mode, "many")) m_many();
    else if (!strcmp(mode, "fdscan")) m_fdscan();
    else if (!strcmp(mode, "argstat")) m_argstat();
    else if (!strcmp(mode, "thrdie")) m_thrdie();
    else if (!strcmp(mode, "thrmatrix")) m_thrmatrix();
    else if (!strcmp(mode, "forkenvthr")) m_forkenvthr();
    else if (!strcmp(mode, "fork1") || !strcmp(mode, "fork0") || !strcmp(mode, "forkenv")) m_fork(mode);
    else if (!strcmp(mode, "resolve")) m_resolve();
    else if (!strcmp(mode, "sockopt")) m_sockopt();
    else if (!strcmp(mode, "nonet")) m_nonet();
    else { say("wx31: unknown mode '%s'\n", mode); return 2; }
    say("wx31: done, %d expectation(s) failed\n", fails);
    return fails ? 1 : 0;
}
