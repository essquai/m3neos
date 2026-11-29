/* Copyright (C) 2026 Sunil Khare. All rights reserved. */

/*
 * nior.h -- the neos I/O reactor.
 *
 * One thread, started lazily by the first IOWait, blocks in poll() over every file
 * descriptor somebody is waiting for, plus the read end of a private wake pipe.  When
 * poll reports a descriptor, the reactor records the outcome in the waiter's node and
 * signals the waiter's own lock.  Waiting itself (timeouts, alerts) stays on the nthr
 * primitives, in WThread.m3; the reactor only ever answers "is fd ready".
 *
 * Rules the code relies on (see nior.c for why):
 *   - The reactor thread goes deferred for good (nthr_safe_begin) and never comes back,
 *     so a collection never waits for it.  It therefore touches ONLY untraced memory:
 *     malloc'd nodes, its own arrays, and nsyn locks.  No Modula-3 calls, no traced
 *     objects.  The same discipline holds for the nodes a waiter hands in.
 *   - Lock order: the table lock first, then a waiter's lock.  A waiter must never call
 *     nior_add or nior_remove while holding the lock it passed to nior_add.
 *   - Results are level triggered and may be stale; a waiter loops on its own predicate.
 *
 * Portable: the same source serves wasm32 (where poll(0) hangs, so 0 becomes 1 ms, and
 * pipe() comes from WasixNet.c) and the x86_64 WTHREAD personality.
 */
#ifndef NIOR_H
#define NIOR_H

#include "nsyn.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Outcome codes.  WThread.m3 maps them to SchedulerPosix.WaitResult. */
typedef enum { NIOR_NONE, NIOR_READY, NIOR_ERROR, NIOR_FDERROR } iostate_t;

typedef struct nior_node nior_node;

/* Register interest in fd (write != 0: writable, otherwise readable).  The reactor will
   lock *syn, store the outcome, unlock and signal *syn.  Returns NULL if the reactor
   could not be set up (no memory, no pipe).  Safe from any thread; creates the table
   and the wake pipe on first use, but does not start the reactor thread. */
nior_node *nior_add(int fd, int write, nsyn_lock_t *syn);

/* The outcome so far (NIOR_NONE until the reactor has seen the fd).  The caller must
   hold the lock that was given to nior_add. */
iostate_t nior_result(const nior_node *n);

/* Withdraw a registration and free the node.  Must not be called with the node's lock
   held.  The node is dead afterwards. */
void nior_remove(nior_node *n);

/* One inline test of fd, at most about a millisecond: the caller's own, bounded probe.
   Returns an outcome code (NIOR_NONE if fd is not ready). */
iostate_t nior_probe(int fd, int write);

/* Returns 1 exactly once per process: the caller must then start the reactor thread
   (a Modula-3 thread whose apply calls nior_loop).  Returns 0 to every other caller. */
int nior_claim(void);

/* Seconds on a monotonic clock, for the waiter's own deadline arithmetic. */
double nior_clock(void);

/* The reactor body.  Goes deferred and never returns. */
void nior_loop(void);

#ifdef __cplusplus
}
#endif
#endif
