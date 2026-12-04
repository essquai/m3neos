(* Try.i3 - ms26c test support, implemented in try.s. *)

UNSAFE INTERFACE Try;

<*EXTERNAL try_call*>
PROCEDURE Call (p: PROCEDURE ()): INTEGER;
(* 0 if p returned, 1 if p ended in a runtime fault *)

<*EXTERNAL try_unwind*>
PROCEDURE Unwind ();
(* called by ReportFault; does not return *)

END Try.
