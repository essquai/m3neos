(* RTError.i3 - ms27 stand-in with the signatures of neocore's RTError.
   The real one formats a message; this one only says that it was reached
   ("RTERR:c", c identifying the entry) and ends the run.  It is reached for
   an uncaught exception or a corrupt handler chain. *)

INTERFACE RTError;

PROCEDURE Msg (file: TEXT;  line: INTEGER;  a, b, c: TEXT := NIL);
PROCEDURE MsgS (file: ADDRESS;  line: INTEGER;  a, b, c: TEXT := NIL);
PROCEDURE MsgI (file: TEXT;  line: INTEGER;  msg: TEXT := NIL;  i: INTEGER);
PROCEDURE MsgPC (pc: INTEGER;  a, b, c: TEXT := NIL);
PROCEDURE ReportPC (pc: INTEGER;  a, b, c: TEXT := NIL);

END RTError.
