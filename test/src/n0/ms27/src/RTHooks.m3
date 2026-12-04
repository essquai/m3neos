(* RTHooks.m3 - the compiler-called runtime hooks for the bare i686 target.
   The interface is the one in neocore, unchanged.

   ms27: the exception hooks are the real ones.  Raise, ResumeRaise,
   ReportFault and AssertFailed are copied from neocore's RTHooks.m3 without
   change; PushEFrame and PopEFrame are neocore's WThread versions over the
   RTThread stand-in.  The rest are still stubs that report their number and
   exit QEMU, so the first hook a program really needs shows up as "RTH#nn".
   Replace the stubs one by one as the runtime grows; NoOp is already final.

   TextLiteral is deliberately not revealed here: a program that never uses
   TEXT literals does not need it. *)

UNSAFE MODULE RTHooks;

IMPORT Boot, RT0, RTException, RTThread, Word, RuntimeError;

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

PROCEDURE Raise (ex     : ADDRESS; (*RT0.ExceptionPtr*)
                 arg    : ADDRESS; (*RT0.ExceptionArg*)
                 module : ADDRESS; (*RT0.ModulePtr*)
                 line   : INTEGER) RAISES ANY =
  VAR a: RT0.RaiseActivation;
  BEGIN
    a.exception   := ex;
    a.arg         := arg;
    a.module      := module;
    a.line        := line;
    a.pc          := NIL;
    a.info0       := NIL;
    a.info1       := NIL;
    a.un_except   := NIL;
    a.un_arg      := NIL;
    RTException.Raise (a);
  END Raise;

PROCEDURE ResumeRaise (info: ADDRESS) RAISES ANY =
  BEGIN
    RTException.ResumeRaise (LOOPHOLE (info, UNTRACED REF RT0.RaiseActivation)^);
  END ResumeRaise;

PROCEDURE PushEFrame (frame: ADDRESS) =
  (* as in neocore's WThread, over the RTThread stand-in's handler chain *)
  TYPE Frame = UNTRACED REF RECORD next: ADDRESS END;
  VAR f: Frame := frame;
  BEGIN
    f.next := RTThread.GetCurrentHandlers ();
    RTThread.SetCurrentHandlers (f);
  END PushEFrame;

PROCEDURE PopEFrame (frame: ADDRESS) =
  BEGIN
    RTThread.SetCurrentHandlers (frame);
  END PopEFrame;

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

CONST
  MIN_RTErr = ORD (FIRST (RuntimeError.T));
  MAX_RTErr = ORD (LAST (RuntimeError.T));

PROCEDURE ReportFault (module: ADDRESS(*RT0.ModulePtr*);  info: INTEGER)
  RAISES ANY =
   (* 1F: see M3CG.RuntimeError, RuntimeError.T *)
  VAR a: RT0.RaiseActivation;  code := Word.And (info, 16_1f);
  BEGIN
    a.exception   := RuntimeError.Self ();
    a.arg         := LOOPHOLE (code, RT0.ExceptionArg);
    a.module      := module;
    a.line        := Word.RightShift (info, 5); (* 5: due to 1F *)
    a.pc          := NIL;
    a.info0       := NIL;
    a.info1       := NIL;
    a.un_except   := NIL;
    a.un_arg      := NIL;
    IF (code < MIN_RTErr) OR (MAX_RTErr < code) THEN
      a.arg := LOOPHOLE (ORD (RuntimeError.T.Unknown), RT0.ExceptionArg);
      a.info0 := LOOPHOLE (code, ADDRESS);
    END;
    RTException.Raise (a);
  END ReportFault;

PROCEDURE AssertFailed (module: ADDRESS(*RT0.ModulePtr*);  line: INTEGER;
                        msg: TEXT) RAISES ANY =
  CONST Err = ORD (RuntimeError.T.AssertFailed);
  VAR a: RT0.RaiseActivation;
  BEGIN
    a.exception   := RuntimeError.Self ();
    a.arg         := LOOPHOLE (Err, RT0.ExceptionArg);
    a.module      := module;
    a.line        := line;
    a.pc          := NIL;
    a.info0       := LOOPHOLE (msg, ADDRESS);
    a.info1       := NIL;
    a.un_except   := NIL;
    a.un_arg      := NIL;
    RTException.Raise (a);
  END AssertFailed;

(*------------------------------------------------------------- debugging ---*)

PROCEDURE DebugMsg (module: ADDRESS;  line: INTEGER;
                    READONLY msg: ARRAY OF TEXT) RAISES ANY =
  BEGIN Fail (28); END DebugMsg;

BEGIN
END RTHooks.
