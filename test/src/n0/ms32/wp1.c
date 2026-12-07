/* wp1.c -- tests of the wasm32 process shim (ms32): dup, dup2, spawn, waitpid, kill (WasixProc.c) and
 * getsockopt, name resolution (WasixNet.c), run against the REAL shim sources on Wasmer.
 *
 * One mode per process (argv[1]); wp1.sh runs each under a hard kill with the directory mounted at /w.
 * Results go to stdout: "ok" / "FAIL" lines, "INFO" for a measurement that is not a pass/fail.  The exit
 * status is the number of failed checks (0 = all good).
 *
 *   dup        dup, dup2 on pipes: sharing, replacing, the source left open, errors, O_NONBLOCK copied
 *   spawn      exit status, arguments, an explicit, an inherited and an empty environment
 *   errors     ENOENT, ENOTDIR, EACCES, ENOEXEC from the pre-check; a bad redirection
 *   stdio      a child's stdin from a pipe and stdout to a pipe: end-of-file arrives (no leaked write end)
 *   fds        the child sees the pre-opened directories and nothing else of the parent's descriptors
 *   wait       ECHILD, WNOHANG, waitpid(-1), a second wait, two threads waiting for one child
 *   kill       kill(pid, 0), KILL ends a child as "signalled", ESRCH, a TERM that is ignored
 *   thread     a child spawned from a thread that then ends keeps running (the spawner thread)
 *   many       sequential and concurrent spawns
 *   status     exit codes 0..255 as waitpid reports them, an aborted child
 *   wd         the working-directory operation: ENOENT, ENOTDIR, and what the child sees
 *   resolve    getaddrinfo and gethostbyname for numerals and localhost, failures, real names (WP1_NAMES)  [--net]
 *   nonet      without --net: bind says ENETDOWN (not the raw 58) and one hint line goes to stderr (register 91)
 *   sockerr    getsockopt SO_ERROR after a refused and after a good non-blocking connect, SO_TYPE on a dup  [--net]
 *
 * Never uses a zero timeout with poll or sleep (it hangs on Wasmer).
 */
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <poll.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <time.h>
#include <unistd.h>

/* what m3core.h declares for the shim (it is not included here: this is a plain C program) */
int       pipe(int fds[2]);
int       dup(int fd);
int       dup2(int fd, int fd2);
pid_t     waitpid(pid_t pid, int* status, int options);
int       kill(pid_t pid, int sig);
int       m3wx_spawn(const char* path, char* const argv[], char* const envp[], const char* wd, int in, int out, int err);
int       m3wx_spawner_claim(void);
void      m3wx_spawner_loop(void);
#ifndef WNOHANG
#define WNOHANG 1
#define WEXITSTATUS(s) (((s) & 0xff00) >> 8)
#define WTERMSIG(s)    ((s) & 0x7f)
#define WIFEXITED(s)   (!WTERMSIG(s))
#define WIFSIGNALED(s) (((s) & 0xffff) - 1U < 0xffu)
#endif
#ifndef MSG_DONTWAIT
#define MSG_DONTWAIT 0x0040   /* hidden by the wasip1 headers; WasixNet.c does the same */
#endif
#ifndef SO_ERROR
#define SO_TYPE  3
#define SO_ERROR 4
#endif

static int fails;
static void chk(int cond, const char* fmt, ...) __attribute__((format(printf, 2, 3)));
static void chk(int cond, const char* fmt, ...)
{
    va_list ap;
    printf(cond ? "ok   " : "FAIL ");
    if (!cond) fails++;
    va_start(ap, fmt); vprintf(fmt, ap); va_end(ap);
    printf("\n"); fflush(stdout);
}
static void info(const char* fmt, ...) __attribute__((format(printf, 1, 2)));
static void info(const char* fmt, ...)
{
    va_list ap;
    printf("INFO ");
    va_start(ap, fmt); vprintf(fmt, ap); va_end(ap);
    printf("\n"); fflush(stdout);
}

static int64_t now_ms(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (int64_t) t.tv_sec * 1000 + t.tv_nsec / 1000000; }
static void nap(int ms) { struct timespec t = { ms / 1000, (long) (ms % 1000) * 1000000L }; if (ms < 1) t.tv_nsec = 1000000L; nanosleep(&t, NULL); }
static int is_open(int fd) { struct stat st; return fstat(fd, &st) == 0; }

static const char* CHILD = "/w/wp1c.wasm";

/* spawn the child module with arguments (NULL-terminated list after the mode) */
static int spawnv(const char* wd, char* const* env, int in, int out, int err, const char* a1, const char* a2, const char* a3)
{
    char* av[6]; int n = 0;
    av[n++] = (char*) CHILD;
    if (a1) av[n++] = (char*) a1;
    if (a2) av[n++] = (char*) a2;
    if (a3) av[n++] = (char*) a3;
    av[n] = NULL;
    return m3wx_spawn(CHILD, av, env, wd, in, out, err);
}
#define SPAWN(a1, a2, a3) spawnv(NULL, NULL, 0, 1, 2, a1, a2, a3)

/* read from fd until EOF or the limit; a hard stop after ms; sets *eof */
static long slurp(int fd, char* buf, long cap, int ms, int* eof)
{
    long n = 0; int64_t end = now_ms() + ms;
    *eof = 0;
    while (n < cap - 1) {
        struct pollfd p = { fd, POLLIN, 0 };
        int64_t left = end - now_ms();
        if (left <= 0) break;
        if (poll(&p, 1, (int) (left > 50 ? 50 : (left < 1 ? 1 : left))) <= 0) continue;
        ssize_t k = read(fd, buf + n, (size_t) (cap - 1 - n));
        if (k < 0) { if (errno == EAGAIN) continue; break; }
        if (k == 0) { *eof = 1; break; }
        n += k;
    }
    buf[n] = 0;
    return n;
}

/* run the child with stdout into a pipe; the text it printed; its waitpid status in *st; -1 if the spawn failed */
static int run_capture(char* const* env, const char* a1, const char* a2, const char* a3, char* buf, long cap, int* st)
{
    int p[2], eof, pid;
    if (pipe(p) != 0) return -1;
    pid = spawnv(NULL, env, 0, p[1], 2, a1, a2, a3);
    close(p[1]);
    if (pid < 0) { close(p[0]); buf[0] = 0; return -1; }
    slurp(p[0], buf, cap, 8000, &eof);
    close(p[0]);
    if (waitpid(pid, st, 0) != pid) return -1;
    return pid;
}

/* ====================================================================================== modes */
static void m_dup(void)
{
    int p[2], q[2], s[2], d, r; char b[16]; ssize_t n;
    pipe(p);
    d = dup(p[1]);
    chk(d >= 0 && d != p[1], "dup of a pipe's write end gives a new descriptor (%d from %d)", d, p[1]);
    write(d, "A", 1); close(p[1]); write(d, "B", 1);
    close(d);
    {   int eofd; long got = slurp(p[0], b, sizeof b, 3000, &eofd);   /* the host may deliver the two writes separately */
        chk(got == 2 && b[0] == 'A' && b[1] == 'B', "a write through the duplicate arrives, also after the original was closed (%ld bytes)", got);
        chk(eofd, "end-of-file once the last duplicate is closed");
    }

    pipe(q);
    r = dup2(q[1], 30);
    chk(r == 30, "dup2(pipe, 30) returns 30 (%d)", r);
    chk(is_open(q[1]), "dup2 leaves its source open");
    write(30, "Z", 1);
    n = read(q[0], b, sizeof b);
    chk(n == 1 && b[0] == 'Z', "a write through descriptor 30 arrives in the pipe");
    pipe(s);
    r = dup2(q[1], s[1]);
    chk(r == s[1], "dup2 over an open descriptor returns the target (%d)", r);
    n = read(s[0], b, sizeof b);
    chk(n == 0, "the replaced pipe's write end was really closed: its reader sees end-of-file (%zd)", n);
    chk(dup2(q[1], q[1]) == q[1], "dup2(fd, fd) is fd");
    errno = 0; r = dup2(999, 5);
    chk(r == -1 && errno == EBADF, "dup2 of a closed descriptor: EBADF (errno %d)", errno);
    errno = 0; r = dup(999);
    chk(r == -1 && errno == EBADF, "dup of a closed descriptor: EBADF (errno %d)", errno);
    errno = 0; r = dup2(q[1], -1);
    chk(r == -1 && errno == EBADF, "dup2 to a negative descriptor: EBADF (errno %d)", errno);

    {   int u[2], v;
        pipe(u);
        fcntl(u[0], F_SETFL, fcntl(u[0], F_GETFL, 0) | O_NONBLOCK);
        v = dup(u[0]);
        chk((fcntl(v, F_GETFL, 0) & O_NONBLOCK) != 0, "O_NONBLOCK is copied to a duplicate (the host does not share it)");
        errno = 0; n = read(v, b, sizeof b);
        chk(n == -1 && errno == EAGAIN, "an empty pipe read through the duplicate: EAGAIN (%zd, errno %d)", n, errno);
    }
}

static void m_spawn(void)
{
    char buf[4096]; int st = -1, pid;
    pid = SPAWN("exit", "7", NULL);
    chk(pid > 0, "spawn returns a pid (%d)", pid);
    chk(waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 7, "waitpid reports exit status 7 (raw %d)", st);

    pid = run_capture(NULL, "args", "alpha", "two words", buf, sizeof buf, &st);
    chk(pid > 0 && strstr(buf, "argc=4") && strstr(buf, "arg 2=alpha") && strstr(buf, "arg 3=two words"),
        "arguments reach the child, an embedded space too");
    { char* env[] = { "WPA=1", "WPB=two", NULL };
      pid = run_capture(env, "env", "WPA", "WPB", buf, sizeof buf, &st);
      chk(pid > 0 && strstr(buf, "env WPA=1") && strstr(buf, "env WPB=two"), "an explicit environment reaches the child");
    }
    setenv("WP1_INHERIT", "yes", 1);
    pid = run_capture(NULL, "env", "WP1_INHERIT", NULL, buf, sizeof buf, &st);
    chk(pid > 0 && strstr(buf, "env WP1_INHERIT=yes"), "a NULL environment inherits the caller's");
    { char* env[] = { NULL };
      pid = run_capture(env, "envall", NULL, NULL, buf, sizeof buf, &st);
      chk(pid > 0 && !strstr(buf, "WP1_INHERIT") && strstr(buf, "M3WX_EMPTY_ENV=1"),
          "an empty environment is not 'inherit': the child gets only the marker variable");
    }
}

static void m_errors(void)
{
    char* av[] = { "x", NULL };
    int r;
    errno = 0; r = m3wx_spawn("/w/no-such-program.wasm", av, NULL, NULL, 0, 1, 2);
    chk(r == -1 && errno == ENOENT, "a missing program: ENOENT (errno %d)", errno);
    errno = 0; r = m3wx_spawn("/w/wp1c.c/below", av, NULL, NULL, 0, 1, 2);
    chk(r == -1 && errno == ENOTDIR, "a path through a regular file: ENOTDIR (errno %d)", errno);
    errno = 0; r = m3wx_spawn("/w", av, NULL, NULL, 0, 1, 2);
    chk(r == -1 && errno == EACCES, "a directory: EACCES (errno %d)", errno);
    errno = 0; r = m3wx_spawn("/w/wp1c.c", av, NULL, NULL, 0, 1, 2);
    chk(r == -1 && errno == ENOEXEC, "a file that is not a module: ENOEXEC (errno %d)", errno);
    errno = 0; r = m3wx_spawn("", av, NULL, NULL, 0, 1, 2);
    chk(r == -1 && errno == EINVAL, "an empty name: EINVAL (errno %d)", errno);
    errno = 0; r = spawnv(NULL, NULL, 0, 1, 2, "exit", "0", NULL) ;
    if (r > 0) { int st; waitpid(r, &st, 0); }
    errno = 0; r = spawnv(NULL, NULL, 0, 77, 2, "exit", "0", NULL);
    chk(r == -1 && errno == EBADF, "a redirection from a closed descriptor: EBADF (%d, errno %d)", r, errno);
    { int st; errno = 0;
      chk(waitpid(424242, &st, 0) == -1 && errno == ECHILD, "waitpid of a pid that was never spawned: ECHILD"); }
}

static void m_stdio(void)
{
    int in[2], out[2], pid, eof, st = -1; char buf[8192], data[4097];
    int i;
    for (i = 0; i < 4096; i++) data[i] = (i % 64 == 63) ? '\n' : 'a' + (i % 26);
    pipe(in); pipe(out);
    pid = spawnv(NULL, NULL, in[0], out[1], 2, "cat", NULL, NULL);
    chk(pid > 0, "spawn cat with stdin and stdout on pipes");
    close(in[0]); close(out[1]);
    write(in[1], data, 4096);
    close(in[1]);                      /* the child must now see end-of-file */
    slurp(out[0], buf, sizeof buf, 8000, &eof);
    chk(strstr(buf, "cat 4096 bytes, 64 lines") != NULL, "the child read all 4096 bytes and reached end-of-file: '%.40s'", buf);
    chk(eof, "and its stdout pipe reached end-of-file (nothing else holds the write end)");
    if (!eof) kill(pid, 9);
    chk(waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "the child ended with 0 (raw %d)", st);

    {   int e[2], pid2;                /* stderr to a pipe, stdin closed */
        pipe(e);
        pid2 = spawnv(NULL, NULL, -1, 1, e[1], "err", "oops", NULL);
        close(e[1]);
        slurp(e[0], buf, sizeof buf, 5000, &eof);
        chk(strcmp(buf, "oops") == 0 && eof, "stderr to a pipe: '%s'", buf);
        waitpid(pid2, &st, 0);
    }
}

static void m_fds(void)
{
    int a[2], b[2], f, extra, out[2], pid, eof, st, leaked = 0, dirs = 0, inparent = 0, fd;
    char buf[4096], *p;
    pipe(a); pipe(b); f = open("/w/wp1c.c", O_RDONLY); extra = dup(f);
    for (fd = 3; fd < 60; fd++) { struct stat s; if (fstat(fd, &s) == 0 && !S_ISDIR(s.st_mode)) inparent++; }
    chk(inparent >= 6, "the parent holds %d non-directory descriptors above 2", inparent);
    pipe(out);
    pid = spawnv(NULL, NULL, 0, out[1], 2, "fds", "3", "200");
    close(out[1]);
    slurp(out[0], buf, sizeof buf, 8000, &eof);
    waitpid(pid, &st, 0);
    for (p = buf; (p = strstr(p, "fd ")) != NULL; p++) {
        int n = 0; char t[16] = "";
        if (sscanf(p, "fd %d open type=%15s", &n, t) == 2) { if (!strcmp(t, "dir")) dirs++; else leaked++; }
    }
    chk(leaked == 0, "none of the parent's other descriptors reached the child (%d leaked)", leaked);
    chk(dirs >= 1, "the pre-opened directories did (%d)", dirs);
    close(extra);
}

typedef struct { int pid; int result; int err; } waiter_t;
static void* waiter_main(void* a) { waiter_t* w = (waiter_t*) a; int st; w->result = waitpid(w->pid, &st, 0); w->err = errno; return NULL; }

static void m_wait(void)
{
    int st = -1, p1, p2, r; int64_t t0;
    p1 = SPAWN("sleep", "400", "3");
    r = waitpid(p1, &st, WNOHANG);
    chk(r == 0, "WNOHANG on a running child: 0 (%d)", r);
    t0 = now_ms();
    r = waitpid(p1, &st, 0);
    chk(r == p1 && WIFEXITED(st) && WEXITSTATUS(st) == 3, "a blocking wait returns the pid and status 3 (raw %d), after %d ms", st, (int)(now_ms() - t0));
    errno = 0; r = waitpid(p1, &st, 0);
    chk(r == -1 && errno == ECHILD, "a second wait for the same pid: ECHILD (%d, errno %d)", r, errno);

    p1 = SPAWN("sleep", "600", "22");
    p2 = SPAWN("sleep", "150", "11");
    t0 = now_ms();
    r = waitpid(-1, &st, 0);
    chk(r == p2 && WEXITSTATUS(st) == 11, "waitpid(-1) returns the child that ended first (pid %d, status %d), after %d ms", r, WEXITSTATUS(st), (int)(now_ms() - t0));
    r = waitpid(-1, &st, WNOHANG);
    chk(r == 0, "waitpid(-1, WNOHANG) with a child still running: 0 (%d)", r);
    r = waitpid(-1, &st, 0);
    chk(r == p1 && WEXITSTATUS(st) == 22, "waitpid(-1) returns the other (pid %d, status %d)", r, WEXITSTATUS(st));
    errno = 0; r = waitpid(-1, &st, 0);
    chk(r == -1 && errno == ECHILD, "waitpid(-1) with no children: ECHILD (%d, errno %d)", r, errno);
    errno = 0; r = waitpid(-1, &st, WNOHANG);
    chk(r == -1 && errno == ECHILD, "waitpid(-1, WNOHANG) with no children: ECHILD");

    {   pthread_t t1, t2; waiter_t w1, w2; int won;
        p1 = SPAWN("sleep", "300", "4");
        w1.pid = w2.pid = p1; w1.result = w2.result = 0;
        pthread_create(&t1, NULL, waiter_main, &w1); pthread_create(&t2, NULL, waiter_main, &w2);
        pthread_join(t1, NULL); pthread_join(t2, NULL);
        won = (w1.result == p1) + (w2.result == p1);
        chk(won == 1, "two threads waiting for one child: exactly one gets it (%d won)", won);
        chk((w1.result == p1 || w1.err == ECHILD) && (w2.result == p1 || w2.err == ECHILD), "and the other gets ECHILD");
    }
}

static void m_kill(void)
{
    int st = -1, pid, r; int64_t t0;
    pid = SPAWN("spin", NULL, NULL);
    chk(kill(pid, 0) == 0, "kill(pid, 0) on a child");
    errno = 0; r = kill(424242, 0);
    chk(r == -1 && errno == ESRCH, "kill(0) on a pid that is not a child: ESRCH (errno %d)", errno);
    errno = 0; r = kill(-5, 9);
    chk(r == -1 && errno == ESRCH, "kill of a process group: ESRCH");
    chk(kill(pid, 15) == 0, "kill(pid, SIGTERM) is accepted");
    nap(300);
    chk(waitpid(pid, &st, WNOHANG) == 0, "...and the child ignores it (still running)");
    t0 = now_ms();
    chk(kill(pid, 9) == 0, "kill(pid, SIGKILL)");
    r = waitpid(pid, &st, 0);
    chk(r == pid && WIFSIGNALED(st) && WTERMSIG(st) == 9, "waitpid says it was killed by signal 9 (raw %d), after %d ms", st, (int)(now_ms() - t0));
    errno = 0; r = kill(pid, 0);
    chk(r == -1 && errno == ESRCH, "after the wait the pid is gone: ESRCH");
    chk(kill(getpid(), 0) == 0, "kill(own pid, 0)");
}

static void* spawn_and_die(void* a)
{
    int* pid = (int*) a;
    *pid = SPAWN("sleep", "700", "5");
    return NULL;                       /* this thread ends at once */
}

static void m_thread(void)
{
    pthread_t t; int pid = -1, st = -1; int64_t t0 = now_ms(), took; int r;
    pthread_create(&t, NULL, spawn_and_die, &pid);
    pthread_join(t, NULL);
    chk(pid > 0, "spawned from another thread (pid %d)", pid);
    nap(200);
    r = waitpid(pid, &st, WNOHANG);
    chk(r == 0, "the child is still running 200 ms after its spawning thread ended");
    r = waitpid(pid, &st, 0);
    took = now_ms() - t0;
    chk(r == pid && WEXITSTATUS(st) == 5, "and it ends normally with status 5 (raw %d)", st);
    chk(took >= 600, "it ran its full 700 ms (%d ms)", (int) took);
}

static void* many_main(void* a)
{
    int id = (int)(intptr_t) a, i, bad = 0;
    for (i = 0; i < 5; i++) {
        char code[8]; int st = -1, pid;
        snprintf(code, sizeof code, "%d", id * 10 + i);
        pid = SPAWN("sleep", "30", code);
        if (pid < 0 || waitpid(pid, &st, 0) != pid || WEXITSTATUS(st) != id * 10 + i) bad++;
    }
    return (void*)(intptr_t) bad;
}

static void m_many(void)
{
    int i, bad = 0; int64_t t0 = now_ms(); pthread_t t[4]; void* r;
    for (i = 0; i < 40; i++) {
        int st = -1, pid = SPAWN("exit", "0", NULL);
        if (pid < 0 || waitpid(pid, &st, 0) != pid || st != 0) bad++;
    }
    chk(bad == 0, "40 sequential spawns and waits (%d bad), %d ms", bad, (int)(now_ms() - t0));
    t0 = now_ms(); bad = 0;
    for (i = 0; i < 4; i++) pthread_create(&t[i], NULL, many_main, (void*)(intptr_t)(i + 1));
    for (i = 0; i < 4; i++) { pthread_join(t[i], &r); bad += (int)(intptr_t) r; }
    chk(bad == 0, "4 threads of 5 spawns each, all with their own status (%d bad), %d ms", bad, (int)(now_ms() - t0));
}

static void m_status(void)
{
    static const int codes[] = { 0, 1, 2, 7, 79, 80, 200, 255 };
    int i, st, pid; char c[8];
    for (i = 0; i < (int)(sizeof codes / sizeof *codes); i++) {
        snprintf(c, sizeof c, "%d", codes[i]);
        pid = SPAWN("exit", c, NULL); st = -1; waitpid(pid, &st, 0);
        if (codes[i] <= 79) chk(WIFEXITED(st) && WEXITSTATUS(st) == codes[i], "exit %d is reported as %d", codes[i], WEXITSTATUS(st));
        else info("exit %d is reported as %d (the host keeps only 0..79 exactly)", codes[i], WEXITSTATUS(st));
    }
    pid = SPAWN("abort", NULL, NULL); st = -1; waitpid(pid, &st, 0);
    info("a child that calls abort(): raw status %d (exited %d, code %d)", st, WIFEXITED(st), WEXITSTATUS(st));
}

static void m_wd(void)
{
    char buf[1024]; int st = -1, pid, r, out[2], eof;
    mkdir("/w/sub", 0755);
    pipe(out);
    pid = spawnv("/w/sub", NULL, 0, out[1], 2, "wxcwd", NULL, NULL);
    close(out[1]);
    chk(pid > 0, "spawn with a working directory");
    slurp(out[0], buf, sizeof buf, 5000, &eof); close(out[0]); waitpid(pid, &st, 0);
    chk(strstr(buf, "wxcwd /w/sub") != NULL, "the host-side working directory of the child is /w/sub ('%.30s')", buf);
    pipe(out);
    pid = spawnv("/w/sub", NULL, 0, out[1], 2, "cwd", NULL, NULL);
    close(out[1]);
    slurp(out[0], buf, sizeof buf, 5000, &eof); close(out[0]); waitpid(pid, &st, 0);
    info("what a wasi-libc child's getcwd() says: '%.30s' (it keeps its own '/' and must chdir() itself)", buf);
    errno = 0; r = spawnv("/nonexistent", NULL, 0, 1, 2, "exit", "0", NULL);
    chk(r == -1 && errno == ENOENT, "a working directory that does not exist: ENOENT (%d, errno %d)", r, errno);
    errno = 0; r = spawnv("/w/wp1c.c", NULL, 0, 1, 2, "exit", "0", NULL);
    chk(r == -1 && errno == ENOTDIR, "a working directory that is a file: ENOTDIR (%d, errno %d)", r, errno);
}

static void show_ai(const char* name, int flags)
{
    struct addrinfo hints, *res = NULL, *a; int rc, n = 0; char text[64] = "";
    memset(&hints, 0, sizeof hints); hints.ai_family = AF_INET; hints.ai_socktype = SOCK_STREAM; hints.ai_flags = flags;
    rc = getaddrinfo(name, "80", &hints, &res);
    if (rc != 0) { info("getaddrinfo(%s) failed: %d %s", name, rc, gai_strerror(rc)); return; }
    for (a = res; a; a = a->ai_next, n++) {
        struct sockaddr_in* in = (struct sockaddr_in*) a->ai_addr;
        char one[24]; unsigned char* b = (unsigned char*) &in->sin_addr;
        snprintf(one, sizeof one, "%s%u.%u.%u.%u:%u", n ? " " : "", b[0], b[1], b[2], b[3], ntohs(in->sin_port));
        strncat(text, one, sizeof text - strlen(text) - 1);
    }
    info("getaddrinfo(%s): %d address(es): %s", name, n, text);
    freeaddrinfo(res);
}

static int ai_first(const char* name, int flags, unsigned char out[4], int* rc_out)
{
    struct addrinfo hints, *res = NULL; int rc;
    memset(&hints, 0, sizeof hints); hints.ai_family = AF_INET; hints.ai_socktype = SOCK_STREAM; hints.ai_flags = flags;
    rc = getaddrinfo(name, "80", &hints, &res);
    if (rc_out) *rc_out = rc;
    if (rc != 0) return 0;
    memcpy(out, &((struct sockaddr_in*) res->ai_addr)->sin_addr, 4);
    freeaddrinfo(res);
    return 1;
}

static void m_resolve(void)
{
    unsigned char a[4]; int rc = 0; struct hostent* h; const char* names = getenv("WP1_NAMES");
    chk(ai_first("localhost", 0, a, &rc) && a[0] == 127 && a[3] == 1, "getaddrinfo(localhost) is 127.0.0.1");
    chk(ai_first("10.1.2.3", 0, a, &rc) && a[0] == 10 && a[1] == 1 && a[2] == 2 && a[3] == 3, "getaddrinfo(10.1.2.3) is itself");
    chk(ai_first("1.2.3", 0, a, &rc) && a[0] == 1 && a[1] == 2 && a[2] == 0 && a[3] == 3, "the shorthand 1.2.3 means 1.2.0.3 (the host's inet_aton rules)");
    chk(!ai_first("no-such-host.invalid", 0, a, &rc) && rc == EAI_NONAME, "an unknown name: EAI_NONAME (%d)", rc);
    chk(!ai_first("localhost", AI_NUMERICHOST, a, &rc) && rc == EAI_NONAME, "AI_NUMERICHOST refuses a name");
    h = gethostbyname("localhost");
    chk(h != NULL && h->h_length == 4 && h->h_addr_list[0] != NULL && ((unsigned char*) h->h_addr_list[0])[0] == 127, "gethostbyname(localhost)");
    h = gethostbyname("no-such-host.invalid");
    chk(h == NULL && h_errno == HOST_NOT_FOUND, "gethostbyname of an unknown name: NULL, HOST_NOT_FOUND");
    if (names != NULL) {
        char list[512], *tok, *save; strncpy(list, names, sizeof list - 1); list[sizeof list - 1] = 0;
        for (tok = strtok_r(list, ",", &save); tok; tok = strtok_r(NULL, ",", &save)) show_ai(tok, 0);
    } else {
        info("no real names tried: set WP1_NAMES=example.com,dns.google to see them (needs a network)");
    }
}

static int port_of(int fd) { struct sockaddr_in a; socklen_t l = sizeof a; if (getsockname(fd, (struct sockaddr*) &a, &l) != 0) return -1; return ntohs(a.sin_port); }

static void m_sockerr(void)
{
    int ls, c, d, port, err = -1, r, i, rev = 0; socklen_t l; struct sockaddr_in a;
    ls = socket(AF_INET, SOCK_STREAM, 0);
    memset(&a, 0, sizeof a); a.sin_family = AF_INET; a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    chk(bind(ls, (struct sockaddr*) &a, sizeof a) == 0 && listen(ls, 4) == 0, "listener on 127.0.0.1");
    port = port_of(ls);
    l = sizeof err; r = getsockopt(ls, SOL_SOCKET, SO_TYPE, &err, &l);
    chk(r == 0 && err == SOCK_STREAM, "SO_TYPE of a TCP socket is SOCK_STREAM (%d)", err);
    l = sizeof err; r = getsockopt(ls, SOL_SOCKET, SO_ERROR, &err, &l);
    chk(r == 0 && err == 0, "SO_ERROR of a fresh socket is 0 (rc %d, value %d)", r, err);

    c = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
    a.sin_port = htons((uint16_t) port);
    r = connect(c, (struct sockaddr*) &a, sizeof a);
    chk(r == 0 || errno == EINPROGRESS, "non-blocking connect to the listener (rc %d, errno %d)", r, errno);
    for (i = 0; i < 300; i++) { struct pollfd p = { c, POLLOUT, 0 }; if (poll(&p, 1, 10) > 0) { rev = p.revents; break; } }
    l = sizeof err; err = -1; r = getsockopt(c, SOL_SOCKET, SO_ERROR, &err, &l);
    chk(r == 0 && err == 0 && (rev & POLLOUT), "after POLLOUT, SO_ERROR is 0 (the POSIX completion test), revents 0x%x", rev);
    d = dup(c);
    l = sizeof err; err = -1; r = getsockopt(d, SOL_SOCKET, SO_TYPE, &err, &l);
    chk(r == 0 && err == SOCK_STREAM, "a duplicate of a socket still knows its type (rc %d, %d)", r, err);
    {   char b[4]; ssize_t n = recv(c, b, sizeof b, MSG_DONTWAIT); (void) n; shutdown(c, SHUT_RDWR); }
    close(d); close(c);

    close(ls);                                          /* now nobody listens on that port */
    nap(50);
    c = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
    r = connect(c, (struct sockaddr*) &a, sizeof a);
    chk(r == 0 || errno == EINPROGRESS, "non-blocking connect to a closed port starts (rc %d, errno %d)", r, errno);
    rev = 0;
    for (i = 0; i < 300; i++) { struct pollfd p = { c, POLLOUT, 0 }; if (poll(&p, 1, 10) > 0) { rev = p.revents; break; } }
    chk(rev & (POLLERR | POLLHUP), "poll reports the failure (revents 0x%x)", rev);
    l = sizeof err; err = -1; r = getsockopt(c, SOL_SOCKET, SO_ERROR, &err, &l);
    chk(r == 0 && err == ECONNREFUSED, "SO_ERROR says ECONNREFUSED, without a second connect (rc %d, value %d, ECONNREFUSED is %d)", r, err, ECONNREFUSED);
    l = sizeof err; err = -1; r = getsockopt(c, SOL_SOCKET, SO_ERROR, &err, &l);
    chk(r == 0 && err == 0, "reading SO_ERROR cleared it (%d)", err);
    errno = 0; r = connect(c, (struct sockaddr*) &a, sizeof a);
    chk(r == -1 && errno == ECONNREFUSED, "and a repeated connect still says ECONNREFUSED (rc %d, errno %d)", r, errno);
    errno = 0; l = sizeof err; r = getsockopt(c, SOL_SOCKET, 0x7777, &err, &l);
    chk(r == -1 && errno == ENOPROTOOPT, "an option that is not handled: ENOPROTOOPT (errno %d)", errno);
}

static void m_nonet(void)
{
    struct sockaddr_in a; int s, r;
    s = socket(AF_INET, SOCK_STREAM, 0);
    chk(s >= 0, "a socket can be opened without --net (%d)", s);
    memset(&a, 0, sizeof a); a.sin_family = AF_INET; a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    errno = 0; r = bind(s, (struct sockaddr*) &a, sizeof a);
    chk(r == -1 && errno == ENETDOWN, "bind without --net: ENETDOWN, not the raw 58 (rc %d, errno %d, ENETDOWN is %d)", r, errno, ENETDOWN);
    info("the hint line above goes to stderr, once; ENOTSUP is %d", ENOTSUP);
}

/* ===================================================================================== main */
int main(int argc, char** argv)
{
    const char* m = argc > 1 ? argv[1] : "";
    if (argc > 2) CHILD = argv[2];
    printf("wp1 %s\n", m); fflush(stdout);
    if      (!strcmp(m, "dup"))      m_dup();
    else if (!strcmp(m, "spawn"))    m_spawn();
    else if (!strcmp(m, "errors"))   m_errors();
    else if (!strcmp(m, "stdio"))    m_stdio();
    else if (!strcmp(m, "fds"))      m_fds();
    else if (!strcmp(m, "wait"))     m_wait();
    else if (!strcmp(m, "kill"))     m_kill();
    else if (!strcmp(m, "thread"))   m_thread();
    else if (!strcmp(m, "many"))     m_many();
    else if (!strcmp(m, "status"))   m_status();
    else if (!strcmp(m, "wd"))       m_wd();
    else if (!strcmp(m, "resolve"))  m_resolve();
    else if (!strcmp(m, "sockerr"))  m_sockerr();
    else if (!strcmp(m, "nonet"))    m_nonet();
    else { printf("unknown mode '%s'\n", m); return 99; }
    printf("wp1: done, %d check(s) failed\n", fails);
    return fails > 100 ? 100 : fails;
}
