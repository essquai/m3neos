/* wx6z.c: zero timeouts under Wasmer. One case per run (argv[1]), so a hang costs only that run.
 * Cases: 1 nanosleep(0)  2 nanosleep(1 ms)  3 poll(idle pipe, 0 ms)  4 poll(idle pipe, 1 ms)
 *        5 poll(pipe with data, 0 ms)  6 poll(no fds, 0 ms)  7 usleep(0)
 * Why it matters: TCP.m3 EOF() calls IOWait(fd, TRUE, 0.0), and GetBytesFD(timeout = 0.0)
 * does the same; both become poll(..., 0) in the shim. */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <poll.h>
#include <time.h>
#include <unistd.h>
#define LOG(...) do { fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); fflush(stderr); } while (0)
extern int32_t wx_fd_pipe(int32_t, int32_t) __attribute__((__import_module__("wasix_32v1"), __import_name__("fd_pipe")));
int main(int argc, char **argv) {
    int rd = -1, wr = -1; wx_fd_pipe((int32_t)(intptr_t)&rd, (int32_t)(intptr_t)&wr);
    int which = argc > 1 ? atoi(argv[1]) : 0;
    struct pollfd p = { rd, POLLIN, 0 };
    switch (which) {
    case 1: { struct timespec t = {0, 0}; int r = nanosleep(&t, 0); LOG("nanosleep(0) rc=%d", r); break; }
    case 2: { struct timespec t = {0, 1000000}; int r = nanosleep(&t, 0); LOG("nanosleep(1 ms) rc=%d", r); break; }
    case 3: { int r = poll(&p, 1, 0); LOG("poll(idle pipe, 0 ms) rc=%d", r); break; }
    case 4: { int r = poll(&p, 1, 1); LOG("poll(idle pipe, 1 ms) rc=%d", r); break; }
    case 5: { write(wr, "x", 1); int r = poll(&p, 1, 0); LOG("poll(pipe with data, 0 ms) rc=%d", r); break; }
    case 6: { int r = poll(&p, 0, 0); LOG("poll(no fds, 0 ms) rc=%d", r); break; }
    case 7: { usleep(0); LOG("usleep(0) returned"); break; }
    default: LOG("usage: wx6z.wasm <1..7>"); return 2;
    }
    return 0;
}
