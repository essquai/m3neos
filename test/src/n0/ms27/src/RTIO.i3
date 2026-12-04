(* RTIO.i3 - ms27 stand-in: the subset of neocore's RTIO that RTExFrame names.
   All of its uses are in diagnostics that run only when the "debugex" or
   "stackdump" parameters are present, which they never are here. *)

UNSAFE INTERFACE RTIO;

PROCEDURE PutText (t: TEXT);
PROCEDURE PutString (s: ADDRESS);
PROCEDURE PutInt (i: INTEGER;  width := 0);
PROCEDURE PutHex (i: INTEGER;  width := 0);
PROCEDURE PutAddr (a: ADDRESS;  width := 0);
PROCEDURE Flush ();

END RTIO.
