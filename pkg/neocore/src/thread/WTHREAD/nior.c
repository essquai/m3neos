/* Copyright (C) 2026 Sunil Khare. All rights reserved. */

/* nior.c -- the neos I/O reactor.  See nior.h for the contract. */

#include "nior.h"
#include "nthr.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <poll.h>
#include <time.h>

#ifdef __wasi__
/* wasi-libc has no pipe(); WasixNet.c supplies the POSIX one, as the reactor's wake pipe needs */
int pipe(int fds[2]);
#endif

struct nior_node {
    nior_node    *next, *prev;     /* table list; table lock */
    nsyn_lock_t  *syn;             /* the waiter's lock */
    int           fd;
    short         events;
    iostate_t     result;          /* written by the reactor under *syn */
    int           fired;           /* table lock: the reactor has answered, stop polling it */
    unsigned long snap;            /* table lock: snapshot this node's slot belongs to */
    size_t        slot;            /* table lock: index in the snapshot's pollfd array */
};

static nsyn_lock_t tabSyn;                     /* table lock; zero is initialised */
static nior_node  *tabHead;
static size_t      tabCount;

static nsyn_lock_t initSyn;
static _Atomic int ready;                      /* the wake pipe exists */
static int         wakeRd = -1, wakeWr = -1;
static _Atomic int wakePending;
static _Atomic int claimed;

/* poll without a zero timeout: Wasmer hangs on it (measured, 7.0.1 and 7.5.0) */
static int nior_poll(struct pollfd *p, nfds_t n, int ms) {
#ifdef __wasi__
    if (ms == 0) ms = 1;
#endif
    return poll(p, n, ms);
}

static int nior_init(void) {
    if (atomic_load_explicit(&ready, memory_order_acquire)) return 1;
    nsyn_lock(&initSyn);
    if (!atomic_load_explicit(&ready, memory_order_relaxed)) {
        int f[2];
        if (pipe(f) == 0) {
            wakeRd = f[0]; wakeWr = f[1];
            atomic_store_explicit(&ready, 1, memory_order_release);
        }
    }
    nsyn_unlock(&initSyn);
    return atomic_load_explicit(&ready, memory_order_acquire);
}

/* Wake the reactor.  At most one byte is ever in the pipe, so this cannot fill it and
   block.  Order matters; see nior_loop. */
static void nior_wake(void) {
    if (atomic_exchange_explicit(&wakePending, 1, memory_order_acq_rel) == 0) {
        char b = 1;
        ssize_t r;
        do { r = write(wakeWr, &b, 1); } while (r < 0 && errno == EINTR);
    }
}

double nior_clock(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double) ts.tv_sec + (double) ts.tv_nsec * 1e-9;
}

int nior_claim(void) { return atomic_exchange_explicit(&claimed, 1, memory_order_acq_rel) == 0; }

nior_node *nior_add(int fd, int write, nsyn_lock_t *syn) {
    nior_node *n;
    if (!nior_init()) return NULL;
    n = calloc(1, sizeof *n);
    if (n == NULL) return NULL;
    n->syn = syn; n->fd = fd; n->events = write ? POLLOUT : POLLIN;
    nsyn_lock(&tabSyn);
    n->next = tabHead;
    if (tabHead != NULL) tabHead->prev = n;
    tabHead = n; tabCount++;
    nsyn_unlock(&tabSyn);
    nior_wake();                                /* after the insert, see nior_loop */
    return n;
}

iostate_t nior_result(const nior_node *n) { return n->result; }

void nior_remove(nior_node *n) {
    nsyn_lock(&tabSyn);
    if (n->prev != NULL) n->prev->next = n->next; else tabHead = n->next;
    if (n->next != NULL) n->next->prev = n->prev;
    tabCount--;
    nsyn_unlock(&tabSyn);
    free(n);
}

/* revents -> outcome.  HUP and ERR are "ready": the next call returns the real errno or
   EOF, and callers (TCP.EOF, the connect loop, UDP) depend on that.  NVAL is a bad fd. */
static iostate_t classify(short ev, short want) {
    if (ev & POLLNVAL) return NIOR_ERROR;
    if (ev & (want | POLLHUP | POLLERR)) return NIOR_READY;
    if (ev & POLLPRI) return NIOR_FDERROR;
    return NIOR_NONE;
}

iostate_t nior_probe(int fd, int write) {
    struct pollfd p;
    int r;
    p.fd = fd; p.events = write ? POLLOUT : POLLIN; p.revents = 0;
    do { r = nior_poll(&p, 1, 0); } while (r < 0 && errno == EINTR);
    if (r < 0) return NIOR_ERROR;
    if (r == 0) return NIOR_NONE;
    return classify(p.revents, p.events);
}

void nior_loop(void) {
    struct pollfd *fds = NULL;
    size_t cap = 0;
    unsigned long gen = 0;
    char drain[16];

    /* The wake pipe must exist before the first poll, whoever got here first. */
    if (!nior_init()) { fprintf(stderr, "nior_loop: cannot create the wake pipe\n"); abort(); }

    /* Deferred for life.  The token is never used: this thread does not come back. */
    (void) nthr_safe_begin();

    for (;;) {
        size_t n = 1;
        nior_node *p;
        int r, retry;

        if (nthr_current != NULL && atomic_load(&nthr_current->watch) != deferred) {
            fprintf(stderr, "nior_loop: reactor thread is not deferred\n");
            abort();
        }

        /* snapshot: slot 0 is the wake pipe */
        nsyn_lock(&tabSyn);
        if (cap < tabCount + 1) {
            size_t want = (tabCount + 1) * 2;
            struct pollfd *g = realloc(fds, want * sizeof *g);
            if (g == NULL) { nsyn_unlock(&tabSyn); fprintf(stderr, "nior_loop: out of memory\n"); abort(); }
            fds = g; cap = want;
        }
        gen++;
        fds[0].fd = wakeRd; fds[0].events = POLLIN; fds[0].revents = 0;
        for (p = tabHead; p != NULL; p = p->next) {
            if (p->fired) continue;
            fds[n].fd = p->fd; fds[n].events = p->events; fds[n].revents = 0;
            p->snap = gen; p->slot = n; n++;
        }
        nsyn_unlock(&tabSyn);

        r = nior_poll(fds, (nfds_t) n, -1);
        if (r < 0) {
            size_t i;
            if (errno == EINTR) continue;
            /* One bad fd (closed under a waiter) fails the whole call on WASI (EBADF) rather
               than showing as POLLNVAL.  Find it by testing each fd alone, outside the table
               lock, and report it the way a single poll would. */
            for (i = 0; i < n; i++) {
                struct pollfd q = fds[i];
                int k;
                q.revents = 0;
                do { k = nior_poll(&q, 1, 0); } while (k < 0 && errno == EINTR);
                fds[i].revents = (k < 0) ? POLLNVAL : (k == 0 ? 0 : q.revents);
            }
            if (fds[0].revents & POLLNVAL) {
                /* Seen at process exit: the host has already dropped the pipe while main is
                   still leaving.  The process is going away, so wait for that quietly; only a
                   pipe that stays unusable for seconds is a real fault. */
                int tries;
                for (tries = 0; tries < 30; tries++) {
                    struct timespec ts = { 0, 100 * 1000 * 1000 };
                    nanosleep(&ts, NULL);
                }
                fprintf(stderr, "nior_loop: the wake pipe is unusable (errno %d)\n", errno);
                abort();
            }
        }

        /* Wake pipe: read first, then clear the flag, then (next iteration) snapshot.  An
           adder that inserted before clearing is in that snapshot; one that comes after
           the clear writes a fresh byte.  Clearing first could swallow that byte. */
        if (fds[0].revents & (POLLIN | POLLHUP | POLLERR)) {
            ssize_t k;
            do { k = read(wakeRd, drain, sizeof drain); } while (k < 0 && errno == EINTR);
            atomic_store_explicit(&wakePending, 0, memory_order_seq_cst);
        }

        /* Deliver.  The reactor never WAITS for a waiter's lock: that waiter may be parked
           for a collection inside its critical section, and a reactor stuck on its lock
           while holding the table lock would stall every thread that wants to register,
           which the collector then waits for.  So: trylock, and if the lock is busy leave
           the node unfired and look again in a millisecond. */
        retry = 0;
        nsyn_lock(&tabSyn);
        for (p = tabHead; p != NULL; p = p->next) {
            iostate_t res;
            if (p->fired || p->snap != gen || p->slot >= n || fds[p->slot].fd != p->fd) continue;
            res = classify(fds[p->slot].revents, p->events);
            if (res == NIOR_NONE) continue;
            if (!nsyn_trylock(p->syn)) { retry = 1; continue; }
            p->result = res;
            p->fired = 1;                       /* not polled again; the waiter removes it */
            nsyn_unlock(p->syn);
            nsyn_signal(p->syn);
        }
        nsyn_unlock(&tabSyn);
        if (retry) {
            struct timespec ts = { 0, 1000 * 1000 };
            nanosleep(&ts, NULL);
        }
    }
}
