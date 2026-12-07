/* wp1c.c: the child program of the wp1 tests of the process shim (ms32) (a plain wasm32-wasip1 module, no threads).
 *
 * It does one thing, chosen by argv[1], and reports on stdout (or stderr where noted) in a fixed
 * format that wp1.c parses.  It never uses a zero timeout with poll or sleep (see wx6).
 *
 *   args            print argc and every argv[i] as "arg i=<text>"
 *   env NAME...     print "env NAME=<value>" or "env NAME unset" for each name
 *   envall          print every environment entry as "envall <entry>"
 *   cwd             print "cwd <getcwd>"
 *   cat             read stdin to EOF, print "cat <bytes> bytes, <lines> lines"
 *   echo            copy stdin to stdout until EOF, then print nothing more
 *   fds [LO HI]     print "fd N open type=<t>" for each open descriptor in LO..HI (default 0..15)
 *   out N           write N bytes of 'x' to stdout in 4096-byte pieces, then "\nout done"
 *   err TEXT        write TEXT to stderr
 *   exit N          exit with status N
 *   sleep MS [N]    sleep MS milliseconds, then exit with status N (default 0)
 *   spin            loop forever (a victim for proc_signal)
 *   hold            read stdin until EOF without printing, then exit 0
 *   ids             print "ids pid=<proc_id> ppid=<proc_parent>"
 *   argstat         print "argstat argc=<n> total=<bytes> last=<length of the last argument>"
 *   abort           call abort()
 *   wxcwd           print "wxcwd <the host's working directory, from the WASIX getcwd import>"
 *   spawn CHILD     spawn CHILD (one more level) with spawn3, join it, print "spawn child status=<n>"
 */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define WX(n) __attribute__((__import_module__("wasix_32v1"), __import_name__(n)))
int32_t c_getcwd(char* buf, uint32_t* len)         WX("getcwd");
int32_t c_proc_id(int32_t* pid)                    WX("proc_id");
int32_t c_proc_parent(int32_t pid, int32_t* ppid)  WX("proc_parent");
int32_t c_proc_join(void* optpid, uint32_t flags, void* status) WX("proc_join");
int32_t c_proc_spawn3(const char* name, uint32_t nlen, const void* args, uint32_t na, const void* envs, uint32_t ne,
                      const void* ops, uint32_t nops, const void* sigs, uint32_t nsigs,
                      int32_t search, const char* path, uint32_t plen, int32_t* pid) WX("proc_spawn3");

static void out(const char* fmt, ...) __attribute__((format(printf, 1, 2)));
#include <stdarg.h>
static void out(const char* fmt, ...)
{
    char b[1024];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(b, sizeof b, fmt, ap);
    va_end(ap);
    if (n < 0) return;
    if (n > (int) sizeof b - 1) n = (int) sizeof b - 1;
    (void) !write(1, b, (size_t) n);
}

static void sleep_ms(long ms)
{
    struct timespec ts = { ms / 1000, (ms % 1000) * 1000000L };
    if (ms <= 0) ts.tv_nsec = 1000000L;     /* never a zero timeout */
    nanosleep(&ts, NULL);
}

int main(int argc, char** argv)
{
    const char* m = argc > 1 ? argv[1] : "args";
    if (!strcmp(m, "args")) {
        out("argc=%d\n", argc);
        for (int i = 0; i < argc; i++) out("arg %d=%s\n", i, argv[i]);
    } else if (!strcmp(m, "env")) {
        for (int i = 2; i < argc; i++) {
            const char* v = getenv(argv[i]);
            if (v) out("env %s=%s\n", argv[i], v); else out("env %s unset\n", argv[i]);
        }
    } else if (!strcmp(m, "envall")) {
        extern char** environ;
        for (char** e = environ; e && *e; e++) out("envall %s\n", *e);
    } else if (!strcmp(m, "cwd")) {
        char b[512];
        out("cwd %s\n", getcwd(b, sizeof b) ? b : "(getcwd failed)");
    } else if (!strcmp(m, "wxcwd")) {
        char b[512]; uint32_t n = sizeof b;
        memset(b, 0, sizeof b);
        if (c_getcwd(b, &n) == 0) out("wxcwd %s\n", b); else out("wxcwd (failed)\n");
    } else if (!strcmp(m, "cat") || !strcmp(m, "echo") || !strcmp(m, "hold")) {
        char b[4096];
        long total = 0, lines = 0;
        for (;;) {
            ssize_t n = read(0, b, sizeof b);
            if (n < 0) { if (errno == EINTR) continue; out("read error errno=%d\n", errno); return 70; }
            if (n == 0) break;
            total += n;
            for (ssize_t i = 0; i < n; i++) if (b[i] == '\n') lines++;
            if (!strcmp(m, "echo")) (void) !write(1, b, (size_t) n);
        }
        if (!strcmp(m, "cat")) out("cat %ld bytes, %ld lines\n", total, lines);
    } else if (!strcmp(m, "fds")) {
        int lo = argc > 2 ? atoi(argv[2]) : 0, hi = argc > 3 ? atoi(argv[3]) : 15;
        for (int fd = lo; fd <= hi; fd++) {
            struct stat st;
            if (fstat(fd, &st) == 0)
                out("fd %d open type=%s\n", fd, S_ISREG(st.st_mode) ? "regular" : S_ISCHR(st.st_mode) ? "char" :
                    S_ISDIR(st.st_mode) ? "dir" : S_ISFIFO(st.st_mode) ? "fifo" : S_ISSOCK(st.st_mode) ? "socket" : "other");
        }
    } else if (!strcmp(m, "out")) {
        long n = argc > 2 ? atol(argv[2]) : 0;
        char b[4096];
        memset(b, 'x', sizeof b);
        while (n > 0) {
            size_t k = n > (long) sizeof b ? sizeof b : (size_t) n;
            ssize_t w = write(1, b, k);
            if (w <= 0) return 71;
            n -= w;
        }
        out("\nout done\n");
    } else if (!strcmp(m, "err")) {
        const char* t = argc > 2 ? argv[2] : "err";
        (void) !write(2, t, strlen(t));
    } else if (!strcmp(m, "exit")) {
        return argc > 2 ? atoi(argv[2]) : 0;
    } else if (!strcmp(m, "sleep")) {
        sleep_ms(argc > 2 ? atol(argv[2]) : 1000);
        return argc > 3 ? atoi(argv[3]) : 0;
    } else if (!strcmp(m, "spin")) {
        for (;;) sleep_ms(50);
    } else if (!strcmp(m, "ids")) {
        int32_t pid = -1, ppid = -1;
        int32_t e1 = c_proc_id(&pid), e2 = c_proc_parent(pid, &ppid);
        out("ids pid=%d ppid=%d (errno %d, %d)\n", pid, ppid, e1, e2);
    } else if (!strcmp(m, "argstat")) {
        size_t total = 0;
        for (int i = 0; i < argc; i++) total += strlen(argv[i]);
        out("argstat argc=%d total=%zu last=%zu\n", argc, total, argc ? strlen(argv[argc - 1]) : 0);
    } else if (!strcmp(m, "abort")) {
        abort();
    } else if (!strcmp(m, "spawn")) {
        const char* child = argc > 2 ? argv[2] : "wp1c.wasm";
        const char* av[] = { child, "exit", "9", NULL };
        int32_t pid = -1;
        int32_t e = c_proc_spawn3(child, (uint32_t) strlen(child), av, 3, NULL, 0, NULL, 0, NULL, 0, 0, "", 0, &pid);
        if (e) { out("spawn child failed errno=%d\n", e); return 1; }
        struct { uint32_t tag; int32_t pid; } opt = { 1, pid };
        struct { uint8_t tag, pad; uint16_t code, sig; } st;
        memset(&st, 0, sizeof st);
        e = c_proc_join(&opt, 0, &st);
        out("spawn child join errno=%d tag=%d code=%d\n", e, st.tag, st.code);
    } else {
        out("wx31c: unknown mode %s\n", m);
        return 99;
    }
    return 0;
}
