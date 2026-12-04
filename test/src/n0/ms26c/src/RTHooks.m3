(* RTHooks.m3 - implementation shell of the compiler-called runtime hooks for
   the bare i686 target.  The interface is the one in neocore, unchanged.
   Every hook is a stub that reports its number and exits QEMU, so the first
   hook a program really needs shows up as "RTH#nn".  Replace the stubs one
   by one as the runtime grows; NoOp is already final.

   TextLiteral is deliberately not revealed here: a program that never uses
   TEXT literals does not need it. *)

UNSAFE MODULE RTHooks;

IMPORT Boot, Try;

PROCEDURE Fail (n: INTEGER) =
  BEGIN
    Boot.Putc (ORD ('R'));
    Boot.Putc (ORD ('T'));
    Boot.Putc (ORD ('H'));
    Boot.Putc (ORD ('#'));
    Boot.Putc (ORD ('0') + n DIV 10);
    Boot.Putc (ORD ('0') + n MOD 10);
    Boot.Putc (10);
    Boot.Exit (1);
  END Fail;

(*----------------------------------------------------------------- types ---*)

PROCEDURE CheckIsType (ref: REFANY;  type: ADDRESS): INTEGER =
  BEGIN Fail (1); RETURN 0; END CheckIsType;

PROCEDURE ScanTypecase (ref: REFANY;  x: ADDRESS): INTEGER =
  BEGIN Fail (2); RETURN 0; END ScanTypecase;

(*------------------------------------------------------------ exceptions ---*)

PROCEDURE Raise (ex: ADDRESS;  arg: ADDRESS;  module: ADDRESS;
                 line: INTEGER) RAISES ANY =
  BEGIN Fail (3); END Raise;

PROCEDURE ResumeRaise (a: ADDRESS) RAISES ANY =
  BEGIN Fail (4); END ResumeRaise;

PROCEDURE PushEFrame (frame: ADDRESS) =
  BEGIN Fail (5); END PushEFrame;

PROCEDURE PopEFrame (frame: ADDRESS) =
  BEGIN Fail (6); END PopEFrame;

(*----------------------------------------------- builtin TEXT operations ---*)

PROCEDURE Concat (a, b: TEXT): TEXT =
  BEGIN Fail (7); RETURN NIL; END Concat;

PROCEDURE MultiCat (READONLY x: ARRAY OF TEXT): TEXT =
  BEGIN Fail (8); RETURN NIL; END MultiCat;

PROCEDURE TextLitInfo (t: TextLiteral;  VAR i: TextInfo) =
  BEGIN Fail (9); END TextLitInfo;

PROCEDURE TextLitGetChar (t: TextLiteral;  i: CARDINAL): CHAR =
  BEGIN Fail (10); RETURN '\000'; END TextLitGetChar;

PROCEDURE TextLitGetWideChar (t: TextLiteral;  i: CARDINAL): WIDECHAR =
  BEGIN Fail (11); RETURN VAL (0, WIDECHAR); END TextLitGetWideChar;

PROCEDURE TextLitGetChars (t: TextLiteral;
                           VAR a: ARRAY OF CHAR;  start: CARDINAL) =
  BEGIN Fail (12); END TextLitGetChars;

PROCEDURE TextLitGetWideChars (t: TextLiteral;
                               VAR a: ARRAY OF WIDECHAR;  start: CARDINAL) =
  BEGIN Fail (13); END TextLitGetWideChars;

(*------------------------------------------------------------- allocator ---*)

PROCEDURE Allocate (t: ADDRESS): REFANY =
  BEGIN Fail (14); RETURN NIL; END Allocate;

PROCEDURE AllocateTracedObj (t: ADDRESS): ROOT =
  BEGIN Fail (15); RETURN NIL; END AllocateTracedObj;

PROCEDURE AllocateTracedRef (t: ADDRESS): REFANY =
  BEGIN Fail (16); RETURN NIL; END AllocateTracedRef;

PROCEDURE AllocateOpenArray (t: ADDRESS;  READONLY sizes: ArrayShape): REFANY =
  BEGIN Fail (17); RETURN NIL; END AllocateOpenArray;

PROCEDURE AllocateUntracedObj (t: ADDRESS): UNTRACED ROOT =
  BEGIN Fail (18); RETURN NIL; END AllocateUntracedObj;

PROCEDURE AllocateUntracedRef (t: ADDRESS): ADDRESS =
  BEGIN Fail (19); RETURN NIL; END AllocateUntracedRef;

PROCEDURE AllocateUntracedOpenArray (t: ADDRESS;
                                     READONLY sizes: ArrayShape): ADDRESS =
  BEGIN Fail (20); RETURN NIL; END AllocateUntracedOpenArray;

PROCEDURE DisposeUntracedRef (VAR a: ADDRESS) =
  BEGIN Fail (21); END DisposeUntracedRef;

PROCEDURE DisposeUntracedObj (VAR a: UNTRACED ROOT) =
  BEGIN Fail (22); END DisposeUntracedObj;

PROCEDURE CheckLoadTracedRef (ref: REFANY) =
  BEGIN Fail (23); END CheckLoadTracedRef;

PROCEDURE CheckStoreTraced (ref: REFANY) =
  BEGIN Fail (24); END CheckStoreTraced;

PROCEDURE NoOp () =
  BEGIN
  END NoOp;

(*-------------------------------------------------------- runtime errors ---*)

PROCEDURE ReportFault (module: ADDRESS;  info: INTEGER) RAISES ANY =
  BEGIN
    (* ms26c only: a fault ends the scenario under Try.Call, not the run *)
    EVAL module;  EVAL info;
    Try.Unwind ();
  END ReportFault;

PROCEDURE AssertFailed (module: ADDRESS;  line: INTEGER;
                        msg: TEXT) RAISES ANY =
  BEGIN Fail (27); END AssertFailed;

(*------------------------------------------------------------- debugging ---*)

PROCEDURE DebugMsg (module: ADDRESS;  line: INTEGER;
                    READONLY msg: ARRAY OF TEXT) RAISES ANY =
  BEGIN Fail (28); END DebugMsg;

BEGIN
END RTHooks.
