(* RTError.m3 *)

UNSAFE MODULE RTError;

IMPORT Boot;

PROCEDURE Die (c: CHAR) =
  BEGIN
    Boot.Putc (ORD ('R'));  Boot.Putc (ORD ('T'));  Boot.Putc (ORD ('E'));
    Boot.Putc (ORD ('R'));  Boot.Putc (ORD ('R'));  Boot.Putc (ORD (':'));
    Boot.Putc (ORD (c));    Boot.Putc (10);
    Boot.Exit (1);
  END Die;

PROCEDURE Msg (<*UNUSED*> file: TEXT;  <*UNUSED*> line: INTEGER;
               <*UNUSED*> a, b, c: TEXT := NIL) =
  BEGIN Die ('m'); END Msg;

PROCEDURE MsgS (<*UNUSED*> file: ADDRESS;  <*UNUSED*> line: INTEGER;
                <*UNUSED*> a, b, c: TEXT := NIL) =
  BEGIN Die ('s'); END MsgS;

PROCEDURE MsgI (<*UNUSED*> file: TEXT;  <*UNUSED*> line: INTEGER;
                <*UNUSED*> msg: TEXT := NIL;  <*UNUSED*> i: INTEGER) =
  BEGIN Die ('i'); END MsgI;

PROCEDURE MsgPC (<*UNUSED*> pc: INTEGER;  <*UNUSED*> a, b, c: TEXT := NIL) =
  BEGIN Die ('p'); END MsgPC;

PROCEDURE ReportPC (<*UNUSED*> pc: INTEGER;  <*UNUSED*> a, b, c: TEXT := NIL) =
  BEGIN Die ('r'); END ReportPC;

BEGIN
END RTError.
