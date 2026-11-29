/* wx3.c: our own thread start (as in nthr_wasi.s) plus raw WASIX imports.
 * MODE 0: no WASIX import (control)   MODE 1: WASIX in main only
 * MODE 2: WASIX in main and in the thread, pipe from thread to main
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#ifndef MODE
#define MODE 0
#endif
#define WX(n) __attribute__((__import_module__("wasix_32v1"), __import_name__(n)))
#if MODE >= 1
extern int32_t wx_proc_id(int32_t out)                    WX("proc_id");
extern int32_t wx_thread_id(int32_t out)                  WX("thread_id");
extern int32_t wx_fd_pipe(int32_t rd, int32_t wr)         WX("fd_pipe");
extern int32_t wx_sock_open(int32_t af, int32_t ty, int32_t pr, int32_t out) WX("sock_open");
#endif
extern int32_t wasi_thread_spawn(void *arg) __attribute__((__import_module__("wasi"), __import_name__("thread-spawn")));
extern void __wasm_init_tls(void *);

typedef struct ctx {
    uint32_t stack_top;   /* offset 0: read by wasi_thread_start */
    uint32_t ended; /* offset 4 */
    void *tls_base;
    void (*fn)(void *);
    void *arg;
} ctx_t;

__attribute__((visibility("hidden")))
void thr_main(int tid, ctx_t *c) {
    (void) tid;
    __wasm_init_tls(c->tls_base);
    c->fn(c->arg);
}

static int32_t rfd = -1, wfd = -1;
#define LOG(...) do { printf(__VA_ARGS__); printf("\n"); fflush(stdout); } while (0)

static void worker(void *arg) {
    (void) arg;
    LOG("  thread: started");
#if MODE >= 2
    int32_t tid = -1, sfd = -1;
    int32_t e1 = wx_thread_id((int32_t)(intptr_t)&tid);
    LOG("  thread: thread_id errno=%d tid=%d", e1, tid);
    int32_t e2 = wx_sock_open(1, 2, 17, (int32_t)(intptr_t)&sfd);
    LOG("  thread: sock_open(udp) errno=%d fd=%d", e2, sfd);
    const char msg[] = "from-thread";
    ssize_t n = write(wfd, msg, sizeof msg);
    LOG("  thread: write to pipe n=%d (want %d)", (int)n, (int)sizeof msg);
#endif
}

int main(void) {
    LOG("main: MODE %d", MODE);
#if MODE >= 1
    int32_t pid = -1;
    LOG("main: proc_id errno=%d pid=%d", wx_proc_id((int32_t)(intptr_t)&pid), pid);
#endif
#if MODE >= 2
    int32_t ep = wx_fd_pipe((int32_t)(intptr_t)&rfd, (int32_t)(intptr_t)&wfd);
    LOG("main: fd_pipe errno=%d rfd=%d wfd=%d", ep, rfd, wfd);
#endif
    size_t stack = 64 * 1024;
    ctx_t *c = calloc(1, sizeof *c);
    char *sbase = malloc(stack);
    c->stack_top = (uint32_t)(uintptr_t)(sbase + stack);
    c->tls_base = malloc(__builtin_wasm_tls_size() + 16);
    c->fn = worker;
    int32_t r = wasi_thread_spawn(c);
    LOG("main: thread-spawn returned %d", r);
    if (r > 0) {
        while (__atomic_load_n(&c->ended, __ATOMIC_ACQUIRE) == 0)
            __builtin_wasm_memory_atomic_wait32((int32_t *)&c->ended, 0, -1);
        LOG("main: thread ended");
    }
#if MODE >= 2
    char buf[32] = {0};
    ssize_t n = read(rfd, buf, sizeof buf - 1);
    LOG("main: read from pipe n=%d data=\"%s\"", (int)n, buf);
    int ok = (ep == 0 && r > 0 && n > 0 && strcmp(buf, "from-thread") == 0);
#else
    int ok = (r > 0);
#endif
    LOG("RESULT: %s", ok ? "PASS" : "FAIL");
    return ok ? 0 : 1;
}
