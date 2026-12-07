/* WasixProc.c -- processes on wasm32 through the WASIX host calls (register 93).

   What the stock wasi-libc lacks and this file supplies: dup, dup2, waitpid, kill, and a
   vfork-style "spawn" (m3wx_spawn) that stands in for fork+exec.  All of it was measured on
   Wasmer 7.5.0 first (test/src/n0/ms31, report wx31.rep); the facts the design rests on:

   1. Spawning.  proc_spawn3 takes the program, its arguments, an environment and a list of
      descriptor operations (dup2, close, open, chdir).  It reports every failure to start
      as one uniform error (NOEXEC), so the path is checked with stat first, which gives
      ENOENT, ENOTDIR and EACCES as POSIX would.  A program name must be an absolute path (or
      "./"-prefixed) in the guest's file system.

   2. A child belongs to the thread that spawned it.  When that thread ends, the child is
      gone.  So every spawn is done by ONE thread that never ends: the spawner, forked from
      Modula-3 on first use (the same arrangement as the I/O reactor, nior.c).  It goes
      deferred for life (nthr_safe_begin), so a collection never waits for it, and it touches
      only untraced memory.  Requesters hand it a request and sleep until it answers.

   3. A child inherits EVERY descriptor of its parent, including the other end of its own
      stdin pipe, so it would never see end-of-file.  The spawner therefore adds a close
      operation for every open descriptor that is not a pre-opened directory (those the child
      needs to reach files at all) and not one of the three that the caller redirected.
      Descriptors above SCAN_LIMIT are not seen and leak into the child.

   4. Waiting.  proc_join of a given pid works, blocking or not; join of "any" ignores the
      non-blocking flag, join of a pid that is not a child answers success with "nothing",
      and a second join of a finished pid answers again without reaping.  So this file keeps
      its own table of children: waitpid(pid) joins that pid, then removes the entry (the loser
      of two racing waiters gets ECHILD); waitpid(-1) polls the table's pids, which gives a
      real WNOHANG; a pid that is not in the table is ECHILD.  Blocking joins and the polling
      loop run inside a safe region (principle 7).

   5. Exit status.  The host keeps only 0..79 exactly (80..255 come back as 79, 256+ wraps)
      and reports a killed child as a normal exit with code 27 (EINTR).  A child that this
      process killed with SIGKILL or SIGINT and that then reports 27 is therefore reported
      as signalled.  SIGTERM, SIGHUP and the rest are ignored by a child; a child blocked in
      read() survives every signal, including KILL, until its descriptor reaches end-of-file.

   6. The working directory.  The chdir operation validates the path (ENOENT, ENOTDIR) and
      sets the child's host-side directory, but a wasi-libc child resolves relative names
      itself against "/" and does not see it: the operation is sent, and a child that
      wants the directory must be told by other means (an argument or an environment
      variable) and must chdir() itself.

   7. Environment.  An empty explicit environment cannot be told from "inherit": both are a
      count of zero.  m3wx_spawn passes one marker variable for an empty list so that a child
      does not silently inherit; see ENV_MARK.

   Not here: fork and exec stay the ENOSYS stubs of m3core.h (proc_fork is unsupported in a
   plain module, exit status 79, measured by ms31 fork1 and fork0).

   Descriptor numbers and errno values are WASI's; wasi-libc's errno is the same domain, so a
   WASI error code is stored in errno as it is.
*/

#ifndef INCLUDED_M3CORE_H
#include "m3core.h"
#endif

#include <errno.h>
#include <fcntl.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <wasi/api.h>

#include "nsyn.h"

#ifdef __cplusplus
extern "C" {
#endif

/* ---- WASIX / WASI imports ------------------------------------------------------- */
#define WX(n) __attribute__((__import_module__("wasix_32v1"), __import_name__(n)))
#define WS(n) __attribute__((__import_module__("wasi_snapshot_preview1"), __import_name__(n)))
int32_t m3wp_fd_dup(int32_t fd, int32_t* nfd)                                  WX("fd_dup");
int32_t m3wp_fd_renumber(int32_t from, int32_t to)                             WS("fd_renumber");
int32_t m3wp_proc_id(int32_t* pid)                                             WX("proc_id");
int32_t m3wp_proc_join(void* optpid, uint32_t flags, void* status)             WX("proc_join");
int32_t m3wp_proc_signal(int32_t pid, int32_t sig)                             WX("proc_signal");
int32_t m3wp_proc_spawn3(const char* name, uint32_t nlen, const void* args, uint32_t na,
                         const void* envs, uint32_t ne, const void* ops, uint32_t nops,
                         const void* sigs, uint32_t nsigs, int32_t search, const char* path,
                         uint32_t plen, int32_t* pid)                          WX("proc_spawn3");

/* Layouts of wasix-libc api_wasix.h, checked on Wasmer 7.5.0 (ms31 wx31.c). */
typedef struct {                          /* __wasi_proc_spawn_fd_op_t: 56 bytes */
    uint8_t  cmd; uint8_t pad0[3];
    int32_t  fd;
    int32_t  src_fd;
    uint32_t path;                        /* a guest pointer */
    uint32_t path_len;
    uint32_t dirflags;
    uint16_t oflags; uint8_t pad1[6];
    uint64_t rights_base;
    uint64_t rights_inh;
    uint16_t fdflags;
    uint16_t fdflagsext; uint8_t pad2[4];
} wp_fdop_t;
typedef struct { uint32_t tag; int32_t pid; } wp_optpid_t;                                  /* 8 bytes */
typedef struct { uint8_t tag; uint8_t pad; uint16_t code; uint8_t sig; uint8_t pad2; } wp_jstat_t; /* 6 bytes */
typedef char wp_layout_check[(sizeof(wp_fdop_t) == 56 && sizeof(wp_optpid_t) == 8 && sizeof(wp_jstat_t) == 6) ? 1 : -1];
enum { OP_CLOSE = 0, OP_DUP2 = 1, OP_CHDIR = 3 };
enum { J_NOTHING = 0, J_EXIT = 1, J_SIGNAL = 2, J_STOPPED = 3 };
enum { JF_NONBLOCK = 1 };

/* Safe region (thread/WTHREAD/nthr.c); the token is an nthr recce_t, an int here. */
extern int  nthr_safe_begin(void);
extern void nthr_safe_end(int incoming);

/* WasixNet.c: a duplicate of a socket keeps its connect state. */
extern void m3wx_net_copy_state(int from, int to);

enum { SCAN_LIMIT = 4096 };               /* descriptors 3..SCAN_LIMIT-1 are looked at in a spawn */
enum { EXIT_KILLED = 27 };                /* what the host reports for a child it killed (EINTR) */
#define ENV_MARK "M3WX_EMPTY_ENV=1"

static int wp_fail(int e) { errno = e; return -1; }

static void wp_nap(int ms)                /* a timed sleep that is never a zero timeout */
{
    struct timespec t;
    if (ms < 1) ms = 1;
    t.tv_sec = ms / 1000; t.tv_nsec = (long)(ms % 1000) * 1000000L;
    nanosleep(&t, NULL);
}

static int wp_is_open(int fd) { struct stat st; return fstat(fd, &st) == 0; }

/* ======================================================================================
   dup and dup2
   ====================================================================================== */

static void wp_copy_flags(int from, int to)
{
    int f = fcntl(from, F_GETFL, 0);
    m3wx_net_copy_state(from, to);
    /* The host does not share O_NONBLOCK between a descriptor and its duplicate (ms31 dup);
       POSIX does, so the flag is copied at the moment of the duplication. */
    if (f >= 0 && (f & O_NONBLOCK)) {
        int g = fcntl(to, F_GETFL, 0);
        if (g >= 0) fcntl(to, F_SETFL, g | O_NONBLOCK);
    }
}

__attribute__((weak)) int dup(int fd)
{
    int32_t n = -1;
    int e = m3wp_fd_dup(fd, &n);
    if (e != 0) return wp_fail(e);
    wp_copy_flags(fd, n);
    return n;
}

/* POSIX dup2 by dup-then-renumber.  fd_renumber leaves its source open on Wasmer 7.5.0 (the
   WASI text says it closes it); making a private duplicate first and closing it if it is
   still there works under both readings and never disturbs "fd". */
__attribute__((weak)) int dup2(int fd, int fd2)
{
    int32_t tmp = -1;
    int e;
    if (fd2 < 0) return wp_fail(EBADF);
    if (fd == fd2) return wp_is_open(fd) ? fd : wp_fail(EBADF);
    e = m3wp_fd_dup(fd, &tmp);
    if (e != 0) return wp_fail(e);
    e = m3wp_fd_renumber(tmp, fd2);
    if (wp_is_open(tmp) && tmp != fd2) close(tmp);
    if (e != 0) return wp_fail(e);
    wp_copy_flags(fd, fd2);
    return fd2;
}

/* ======================================================================================
   The table of children
   ====================================================================================== */

typedef struct wp_kid { struct wp_kid* next; int32_t pid; int killedBy; } wp_kid;
static nsyn_lock_t kidSyn = NSYN_LOCK_INIT;
static wp_kid*     kidHead = NULL;

static int kid_add(int32_t pid)
{
    wp_kid* k = (wp_kid*) calloc(1, sizeof *k);
    if (k == NULL) return 0;
    k->pid = pid;
    nsyn_lock(&kidSyn);
    k->next = kidHead; kidHead = k;
    nsyn_unlock(&kidSyn);
    return 1;
}

static int kid_known(int32_t pid)
{
    wp_kid* k; int found = 0;
    nsyn_lock(&kidSyn);
    for (k = kidHead; k != NULL; k = k->next) if (k->pid == pid) { found = 1; break; }
    nsyn_unlock(&kidSyn);
    return found;
}

static void kid_note_signal(int32_t pid, int sig)
{
    wp_kid* k;
    nsyn_lock(&kidSyn);
    for (k = kidHead; k != NULL; k = k->next) if (k->pid == pid) { k->killedBy = sig; break; }
    nsyn_unlock(&kidSyn);
}

/* Remove the entry; 1 and the signal that was sent to it (or 0) if this caller got it, 0 if
   somebody else had. */
static int kid_claim(int32_t pid, int* killedBy)
{
    wp_kid **pp, *k; int won = 0;
    nsyn_lock(&kidSyn);
    for (pp = &kidHead; (k = *pp) != NULL; pp = &k->next) {
        if (k->pid == pid) { *pp = k->next; *killedBy = k->killedBy; won = 1; break; }
    }
    nsyn_unlock(&kidSyn);
    if (won) free(k);
    return won;
}

static int kid_snapshot(int32_t** out)    /* a malloc'd copy of the pids; the count, or -1 */
{
    wp_kid* k; int n = 0, i = 0; int32_t* a;
    nsyn_lock(&kidSyn);
    for (k = kidHead; k != NULL; k = k->next) n++;
    a = (int32_t*) malloc((size_t)(n ? n : 1) * sizeof *a);
    if (a != NULL) for (k = kidHead; k != NULL; k = k->next) a[i++] = k->pid;
    nsyn_unlock(&kidSyn);
    if (a == NULL) return -1;
    *out = a;
    return n;
}

/* ======================================================================================
   waitpid and kill
   ====================================================================================== */

static int wp_join(int32_t pid, uint32_t flags, wp_jstat_t* st)
{
    wp_optpid_t o; o.tag = 1; o.pid = pid;
    memset(st, 0, sizeof *st);
    return m3wp_proc_join(&o, flags, st);
}

static int wp_status(const wp_jstat_t* st, int killedBy)
{
    if (st->tag == J_SIGNAL) return st->sig & 0x7f;
    if (killedBy != 0 && st->code == EXIT_KILLED) return killedBy & 0x7f;
    return (st->code & 0xff) << 8;
}

/* One child.  Returns the pid, 0 (nohang, still running) or -1 with errno. */
static pid_t wait_one(pid_t pid, int* status, int nohang)
{
    wp_jstat_t st; int e, killedBy = 0, tok;
    if (!kid_known(pid)) return wp_fail(ECHILD);
    if (nohang) {
        e = wp_join(pid, JF_NONBLOCK, &st);
    } else {
        tok = nthr_safe_begin();
        e = wp_join(pid, 0, &st);
        nthr_safe_end(tok);
    }
    if (e != 0) return wp_fail(e);
    if (st.tag == J_NOTHING) return nohang ? 0 : wp_fail(ECHILD);
    if (!kid_claim(pid, &killedBy)) return wp_fail(ECHILD);       /* another thread reaped it */
    if (status != NULL) *status = wp_status(&st, killedBy);
    return pid;
}

/* Any child: poll the table.  The host's join(any) cannot be non-blocking. */
static pid_t wait_any(int* status, int nohang)
{
    int tok = 0, delay = 1, inRegion = 0;
    pid_t result = -1;
    for (;;) {
        int32_t* pids = NULL; int n = kid_snapshot(&pids), i;
        if (n < 0) { result = wp_fail(ENOMEM); break; }
        if (n == 0) { free(pids); result = wp_fail(ECHILD); break; }
        for (i = 0; i < n; i++) {
            wp_jstat_t st; int killedBy = 0;
            if (wp_join(pids[i], JF_NONBLOCK, &st) != 0 || st.tag == J_NOTHING) continue;
            if (!kid_claim(pids[i], &killedBy)) continue;
            if (status != NULL) *status = wp_status(&st, killedBy);
            result = pids[i];
            break;
        }
        free(pids);
        if (result > 0) break;
        if (nohang) { result = 0; break; }
        if (!inRegion) { tok = nthr_safe_begin(); inRegion = 1; }
        wp_nap(delay);
        if (delay < 20) delay += delay;
    }
    if (inRegion) nthr_safe_end(tok);
    return result;
}

__attribute__((weak)) pid_t waitpid(pid_t pid, int* status, int options)
{
    if (options & ~(WNOHANG | WUNTRACED)) return wp_fail(EINVAL);
    if (pid > 0) return wait_one(pid, status, options & WNOHANG);
    return wait_any(status, options & WNOHANG);        /* -1, 0 and process groups: any child */
}

__attribute__((weak)) int kill(pid_t pid, int sig)
{
    int32_t self = -1; int e;
    if (sig < 0 || sig > 64) return wp_fail(EINVAL);
    if (pid <= 0) return wp_fail(ESRCH);                /* no process groups */
    m3wp_proc_id(&self);
    if (pid == (pid_t) getpid()) pid = self;            /* the emulated getpid of wasi-libc is a constant, not proc_id */
    if (pid != self && !kid_known(pid)) return wp_fail(ESRCH);
    if (sig == 0) return 0;                             /* the host answers success for any pid */
    e = m3wp_proc_signal(pid, sig);
    if (e != 0) return wp_fail(e);
    if (sig == 9 || sig == 2) kid_note_signal(pid, sig); /* the only two that end a child (ms31 sig) */
    return 0;
}

/* ======================================================================================
   The spawner
   ====================================================================================== */

typedef struct wp_req {
    struct wp_req* next;
    const char* path; char* const* argv; char* const* envp; const char* wd;
    int in, out, err;
    int32_t pid; int en;                    /* answer: pid >= 0, or en != 0 */
    _Atomic uint32_t done;
} wp_req;

static nsyn_lock_t     reqSyn = NSYN_LOCK_INIT;
static wp_req*         reqHead = NULL;
static wp_req*         reqTail = NULL;
static _Atomic uint32_t reqSeq = 0;
static _Atomic int      spawnerClaimed = 0;

int m3wx_spawner_claim(void)               /* 1 exactly once: the caller must fork the spawner thread */
{
    return atomic_exchange_explicit(&spawnerClaimed, 1, memory_order_acq_rel) == 0;
}

static size_t count_vec(char* const* v) { size_t n = 0; while (v != NULL && v[n] != NULL) n++; return n; }

static void wp_op(wp_fdop_t* o, int cmd, int fd, int src)
{
    memset(o, 0, sizeof *o);
    o->cmd = (uint8_t) cmd; o->fd = fd; o->src_fd = src;
}

/* The descriptors the child must not see: every open one from 3 up that is not a pre-opened
   directory and not one of the three redirections' targets.  Redirection sources are closed
   too, after their dup2. */
static int needs_close(int fd)
{
    __wasi_fdstat_t fs; __wasi_prestat_t ps;
    if (__wasi_fd_fdstat_get((__wasi_fd_t) fd, &fs) != 0) return 0;      /* not open */
    if (__wasi_fd_prestat_get((__wasi_fd_t) fd, &ps) == 0) return 0;     /* a preopen */
    return 1;
}

static void run_request(wp_req* r)
{
    struct stat sb;
    wp_fdop_t* ops = NULL;
    uint32_t nops = 0, cap;
    char** envv = NULL;
    size_t na = count_vec(r->argv), ne = count_vec(r->envp);
    int e, fd;
    int32_t pid = -1;
    const int std[3] = { r->in, r->out, r->err };

    r->pid = -1; r->en = 0;

    if (stat(r->path, &sb) != 0) { r->en = errno ? errno : ENOENT; return; }
    if (S_ISDIR(sb.st_mode))     { r->en = EACCES; return; }

    cap = 1 + 3 + SCAN_LIMIT;
    ops = (wp_fdop_t*) malloc(cap * sizeof *ops);
    if (ops == NULL) { r->en = ENOMEM; return; }

    if (r->wd != NULL && r->wd[0] != 0) {
        wp_op(&ops[nops], OP_CHDIR, -1, -1);
        ops[nops].path = (uint32_t)(uintptr_t) r->wd;
        ops[nops].path_len = (uint32_t) strlen(r->wd);
        nops++;
    }
    for (fd = 0; fd < 3; fd++) {                        /* redirections, or close like close-on-exec */
        if (std[fd] >= 0) { if (std[fd] != fd) wp_op(&ops[nops++], OP_DUP2, fd, std[fd]); }
        else wp_op(&ops[nops++], OP_CLOSE, fd, -1);
    }
    for (fd = 3; fd < SCAN_LIMIT; fd++)
        if (needs_close(fd)) wp_op(&ops[nops++], OP_CLOSE, fd, -1);

    if (r->envp != NULL && ne == 0) {                   /* empty means "inherit" to the host */
        envv = (char**) calloc(2, sizeof *envv);
        if (envv == NULL) { free(ops); r->en = ENOMEM; return; }
        envv[0] = (char*) ENV_MARK; ne = 1;
    }
    e = m3wp_proc_spawn3(r->path, (uint32_t) strlen(r->path), r->argv, (uint32_t) na,
                         envv != NULL ? (const void*) envv : (const void*) r->envp, (uint32_t) ne,
                         ops, nops, NULL, 0, 0, "", 0, &pid);
    free(ops); free(envv);
    if (e != 0) { r->en = (e == __WASI_ERRNO_NOEXEC) ? ENOEXEC : e; return; }
    if (!kid_add(pid)) { m3wp_proc_signal(pid, 9); r->en = ENOMEM; return; }
    r->pid = pid;
}

static void wake_requester(wp_req* r)
{
    atomic_store_explicit(&r->done, 1, memory_order_release);
    nsyn_arch_wake32(&r->done, 1);
}

/* The spawner thread's body.  Goes deferred for good and never returns. */
void m3wx_spawner_loop(void)
{
    (void) nthr_safe_begin();
    for (;;) {
        uint32_t seq = atomic_load_explicit(&reqSeq, memory_order_acquire);
        wp_req* r;
        nsyn_lock(&reqSyn);
        r = reqHead;
        if (r != NULL) { reqHead = r->next; if (reqHead == NULL) reqTail = NULL; }
        nsyn_unlock(&reqSyn);
        if (r == NULL) { nsyn_arch_wait32(&reqSeq, seq, -1); continue; }
        run_request(r);
        wake_requester(r);                               /* "r" belongs to the requester after this */
    }
}

#ifdef M3WX_STANDALONE
/* Sandbox harnesses have no Modula-3 runtime to fork the spawner: a plain thread will do. */
#include <pthread.h>
static void* standalone_main(void* a) { (void) a; m3wx_spawner_loop(); return NULL; }
static void standalone_start(void)
{
    pthread_t t;
    if (m3wx_spawner_claim() && pthread_create(&t, NULL, standalone_main, NULL) == 0) pthread_detach(t);
}
#else
#define standalone_start() ((void) 0)
#endif

/* The vfork-style call that neolib's Process.Create uses on wasm32.  Returns the child's pid, or
   -1 with errno.  stdin/stdout/stderr are descriptors to become the child's 0, 1 and 2, or -1 to
   close that one in the child.  envp NULL inherits the caller's environment; wd NULL or empty
   keeps the directory.  May be called from any thread; the spawner thread must be running
   (m3wx_spawner_claim / m3wx_spawner_loop), or the call waits for ever. */
int m3wx_spawn(const char* path, char* const argv[], char* const envp[], const char* wd,
               int in, int out, int err)
{
    wp_req r;
    int tok;
    extern char** environ;
    if (path == NULL || path[0] == 0 || argv == NULL) return wp_fail(EINVAL);
    standalone_start();
    memset(&r, 0, sizeof r);
    r.path = path; r.argv = argv; r.envp = (envp != NULL) ? envp : (char* const*) environ;
    r.wd = wd; r.in = in; r.out = out; r.err = err;
    nsyn_lock(&reqSyn);
    if (reqTail != NULL) reqTail->next = &r; else reqHead = &r;
    reqTail = &r;
    nsyn_unlock(&reqSyn);
    atomic_fetch_add_explicit(&reqSeq, 1, memory_order_acq_rel);
    nsyn_arch_wake32(&reqSeq, 1);
    tok = nthr_safe_begin();
    while (atomic_load_explicit(&r.done, memory_order_acquire) == 0) nsyn_arch_wait32(&r.done, 0, -1);
    nthr_safe_end(tok);
    return r.pid >= 0 ? r.pid : wp_fail(r.en != 0 ? r.en : EIO);
}

#ifdef __cplusplus
} /* extern "C" */
#endif
