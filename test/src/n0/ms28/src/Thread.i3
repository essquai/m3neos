(* Thread.i3 - ms27 stand-in: RTExFrame releases the mutex of an unwound
   LOCK statement.  This test has none, so Release is never reached. *)

INTERFACE Thread;

TYPE Mutex = MUTEX;

PROCEDURE Release (m: Mutex);

END Thread.
