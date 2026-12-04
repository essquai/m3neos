(* Boot.i3 - the freestanding stage-2 test imports Putc and Exit from the
   assembler stub (boot.s). *)

UNSAFE INTERFACE Boot;

<*EXTERNAL putc*>
PROCEDURE Putc (c: INTEGER);

<*EXTERNAL exit*>
PROCEDURE Exit (code: INTEGER);

END Boot.
