(* RTOS.i3 - ms27 stand-in: RTExFrame takes the heap lock around the stack
   dump only.  One thread, nothing to lock. *)

INTERFACE RTOS;

PROCEDURE LockHeap ();
PROCEDURE UnlockHeap ();

END RTOS.
