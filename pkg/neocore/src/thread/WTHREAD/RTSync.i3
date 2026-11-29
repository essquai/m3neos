(* Copyright (C) 2026 Sunil Khare. All rights reserved. *)

(*
 * RTSync.i3
 *
 * M3 neos synchronisation module.
 * 
 * Design notes:
 *   - Fair (strict FIFO) locking via a ticket-lock algorithm. No thread can
 *     starve regardless of thread count vs. core count.
 *   - Fast path for these locks treat the record as atomic 32-bit unsigneds.
 *   - slower path uses wait32/wake32 depending upon implementation architecture
 *     available primitives; otherwise lock logic is identical
 *   - Avoids other runtime dependenices, making it suitable for freestanding OR
 *     minimal runtime environments (e.g. wasm32-unknown-unknown with the 
 *     threads+atomics proposal enabled, run under Wasmer/WAMR).
 *
 * WARNING HACK ALERT: nsyn.c is a module in runtime/common, this wraps it. But
 * WThread's "nexus" requires a state change when entering a blocking state.
 * Specifically nexus.watch must be set as 'deferred'. This module's Wait PROC
 * blocks, so nsyn_wait is substituted with nthr_wait. It is ugly, but a
 * callback function from nsyn_wait itself would also be unwieldy.
 *)

INTERFACE RTSync;

FROM Cstdint IMPORT uint32_t;

TYPE
  T = RECORD
    next_ticket  : uint32_t;
    next_serving : uint32_t;
    cond_seq     : uint32_t;
  END;


<* EXTERNAL "nsyn_init"*>
PROCEDURE Init(VAR lock: T);
(* Initialise a lock prior to use *)

<*EXTERNAL "nsyn_lock"*>
PROCEDURE Lock(VAR lock: T);
(* Acquire the lock. Blocks (parks the calling thread) until it is this
   threads turn. Fair: tickets are served strictly in issue order. *)

<*EXTERNAL "nsyn_unlock"*>
PROCEDURE Unlock(VAR lock: T);
(* Release the lock. Must be called by the same thread that acquired it,
   and must not be reached via longjmp — see header discipline notes above. *)

<*EXTERNAL "nthr_wait"*>
PROCEDURE Wait(VAR lock: T; hence: LONGREAL := -1.0D0);
(* Await a lock condition. The lock must have first been acquired. This
 * function will wait until something else signals a change in condition. *)

<*EXTERNAL "nsyn_signal"*>
PROCEDURE Signal(VAR lock: T);
(* Signal a lock condition. Ensure state is changed and comitted. This
 * function informs one observer of a change in condition. *)

<*EXTERNAL "nsyn_broadcast"*>
PROCEDURE Broadcast(VAR lock: T);
(* Broadcast a lock condition. Ensure state is changed and comitted. This
 * function informs all observers the lock condition has changed. *)

<*EXTERNAL "nsyn_trylock"*>
PROCEDURE TryLock(VAR lock: T) : INTEGER;
(* Non-blocking attempt to acquire the lock. Returns 1 on success (caller now
   holds the lock and must eventually call nsyn_unlock), 0 if the lock was
   already held by someone else. Does not participate in / consume a ticket
   on failure, so it cannot cause starvation of waiting threads. *)

<*EXTERNAL "nthr_resume"*>
PROCEDURE Resume(hence: LONGREAL);
(* Block and resume 'hence' seconds from now. No lock is needed, this
   synchronisation is to a specified point in time in the future. Like Wait,
   the blocked thread is deferred for the duration, so a stop-the-world does
   not wait for it. *)

END RTSync.
