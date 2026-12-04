(* ms27f: exceptions and module initialisation.  TRY-EXCEPT and TRY-FINALLY on the setjmp model, with
   the real runtime: RTExFrame, RTException, RuntimeError and the exception
   hooks of RTHooks are neocore's, and ex.s supplies _setjmp, m3_longjmp and
   __chkstk.  The cases come from ms13 (exceptions) and ms16 (nested
   procedures, and a FINALLY that reaches up-level), with the assertions
   turned into Tn:Y/Tn:N lines.  A line is begun ("Tn:") before its scenarios
   run, so a crash shows which group it was in.

   A runtime fault is an ordinary exception: the generated fault stub calls
   RTHooks.ReportFault, which raises RuntimeError.E, and the TRY catches it.
   That retires try.s of ms26c.

   ms27b changes ms27's Hello.m3 only.  In ms27, T8 returned out of a TRY
   whose EXCEPT has an ELSE; Modula-3 sends such a RETURN to the ELSE (the
   compiler said so), so the accepted values read as faults.  The scenarios
   now set a result and return after the TRY.  The runtime-error groups with
   an exception argument moved to the end, after the nested-procedure ones,
   and a user exception with an enumeration argument (T9) is new, to tell an
   enumeration argument from RuntimeError.E in particular.

     T1  FINALLY alone (no setjmp)           T2  raise and catch, one procedure
     T3  raise across a frame, with an arg   T4  FINALLY on both paths
     T5  FINALLY in five frames in between   T6  exception passes an inner
     T7  RETURN and EXIT out of a TRY          handler; handler raises again
     T8  runtime faults caught by ELSE       T9  enumeration-valued argument
     T10 up-level access, two levels         T11 nested procedure by value
     T12 FINALLY reaching its parent's local T13 handler chain empty
     T14 Probe.P1 (ordinary, from an interface), caught by name
     T15 Probe.P2 (implicit, from an interface), caught by name
     T16 RAISE RuntimeError.E from here, caught by name
     T17 RuntimeError.Raise, caught by name
     T18 a runtime fault caught by name, argument unused
     T19 RuntimeError.E, code of a range fault
     T20 RuntimeError.E, code of a subscript fault
     T21 handler chain empty again
     T22 module bodies: InitA before InitB before Hello, each once, and
         an exported variable given its value by a body

   ms27d: ms27c's crash was a stack overflow.  Its backstop called
   RuntimeError.Self before printing; Self raises, nothing matched, the
   backstop was called again, and so on until the 16 KB stack was gone.  The
   backstop now prints only what is in the activation, then the handler
   chain, and ends the run:
     B <exception ptr> <its uid> <arg> <R|U>
     F <class> <first uid it handles>      (one line per frame, class 0 =
                                            EXCEPT without ELSE, 1 = ELSE)
   Comparing the uid in the B line with the uids in the F lines shows
   whether a by-name handler can match.  Note that in ms27 to ms27c the
   T8 faults were caught by the ELSE frame, not by the TRY inside
   RuntimeError.Self: Self's own RAISE never matched. *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot, RTThread, RuntimeError, RT0, RTException, Word, Probe,
  Order, InitA, InitB;

TYPE Color = {Red, Green, Blue};

EXCEPTION E1;  E2 (INTEGER);  E3 (Color);

TYPE
  Pos = [0L .. 5000000000L];
  Fn  = PROCEDURE (k: INTEGER): INTEGER;

VAR trace := 0;                      (* counts FINALLY blocks that ran *)

PROCEDURE Ch (c: CHAR) =
  BEGIN
    Boot.Putc (ORD (c));
  END Ch;

PROCEDURE PutInt (n: INTEGER) =
  VAR buf: ARRAY [0..11] OF CHAR;  i := 0;
  BEGIN
    IF n < 0 THEN Ch ('-');  n := -n END;
    IF n = 0 THEN Ch ('0');  RETURN END;
    WHILE n > 0 DO
      buf[i] := VAL (ORD ('0') + n MOD 10, CHAR);
      n := n DIV 10;
      INC (i);
    END;
    WHILE i > 0 DO
      DEC (i);
      Ch (buf[i]);
    END;
  END PutInt;

PROCEDURE Begin (n: INTEGER) =
  BEGIN
    Ch ('T');  PutInt (n);  Ch (':');
  END Begin;

PROCEDURE Finish (ok: BOOLEAN) =
  BEGIN
    IF ok THEN Ch ('Y') ELSE Ch ('N') END;
    Ch ('\n');
  END Finish;

PROCEDURE Show (what: INTEGER) =
  (* on a failure, say which scenario of the group and what it gave *)
  BEGIN
    Ch ('!');  PutInt (what);  Ch (' ');
  END Show;

(* ---- raisers ------------------------------------------------------------ *)

PROCEDURE Raise1 () RAISES {E1} =
  BEGIN
    RAISE E1;
  END Raise1;

PROCEDURE Raise2 (n: INTEGER) RAISES {E2} =
  BEGIN
    RAISE E2 (n);
  END Raise2;

(* ---- ms13 --------------------------------------------------------------- *)

PROCEDURE FinOnly (): INTEGER =
  VAR r := 0;
  BEGIN
    TRY
      r := 1;
    FINALLY
      INC (trace);
    END;
    RETURN r + 10 * trace;
  END FinOnly;

PROCEDURE Same (): INTEGER =
  VAR r := 0;
  BEGIN
    TRY
      Raise1 ();
      r := 1;
    EXCEPT
    | E1 => r := 2;
    END;
    RETURN r;
  END Same;

PROCEDURE Across (n: INTEGER): INTEGER =
  BEGIN
    TRY
      Raise2 (n);
      RETURN -1;
    EXCEPT
    | E2 (v) => RETURN v;
    END;
  END Across;

PROCEDURE Fin (raise: BOOLEAN): INTEGER =
  VAR r := 0;
  BEGIN
    TRY
      TRY
        IF raise THEN Raise1 () END;
        r := 10;
      FINALLY
        INC (trace);
      END;
    EXCEPT
    | E1 => r := 20;
    END;
    RETURN r;
  END Fin;

PROCEDURE Deep (depth: INTEGER) RAISES {E2} =
  BEGIN
    IF depth = 0 THEN
      Raise2 (42);
    ELSE
      TRY
        Deep (depth - 1);
      FINALLY
        INC (trace);
      END;
    END;
  END Deep;

(* ---- the exception passes an inner handler; a handler raises ------------ *)

PROCEDURE Pass (): INTEGER =
  VAR r := 0;
  BEGIN
    TRY
      TRY
        Raise2 (9);
      EXCEPT
      | E1 => r := 1;
      END;
      r := 2;
    EXCEPT
    | E2 (v) => r := 100 + v;
    END;
    RETURN r;
  END Pass;

PROCEDURE Reraise (): INTEGER =
  VAR r := 0;
  BEGIN
    TRY
      TRY
        Raise1 ();
      EXCEPT
      | E1 => RAISE E2 (77);
      END;
    EXCEPT
    | E2 (v) => r := v;
    END;
    RETURN r;
  END Reraise;

(* ---- RETURN and EXIT out of a TRY (these take the setjmp path) ---------- *)

PROCEDURE RetFin (): INTEGER =
  BEGIN
    TRY
      RETURN 5;
    FINALLY
      INC (trace);
    END;
  END RetFin;

PROCEDURE LoopExit (): INTEGER =
  VAR n := 0;
  BEGIN
    LOOP
      TRY
        INC (n);
        IF n = 3 THEN EXIT END;
      FINALLY
        INC (trace);
      END;
    END;
    RETURN n;
  END LoopExit;

(* ---- runtime faults as exceptions --------------------------------------- *)

PROCEDURE Assign (v: LONGINT): INTEGER =
  (* 0 if v was accepted and read back unchanged, 1 if it faulted *)
  VAR p: Pos;  r := 0;
  BEGIN
    TRY
      p := v;
      IF p # v THEN r := 2 END;
    EXCEPT
      ELSE r := 1;
    END;
    RETURN r;
  END Assign;

PROCEDURE Subscript (i: INTEGER): INTEGER =
  VAR a: ARRAY [0..3] OF INTEGER;  r := 0;
  BEGIN
    TRY
      a[i] := 1;
    EXCEPT
      ELSE r := 1;
    END;
    RETURN r;
  END Subscript;

PROCEDURE CaughtRange (v: LONGINT): INTEGER =
  VAR p: Pos;  r := 0;
  BEGIN
    TRY
      p := v;
    EXCEPT
    | RuntimeError.E => r := 1;
    END;
    RETURN r;
  END CaughtRange;

PROCEDURE CodeOfRange (v: LONGINT): INTEGER =
  VAR p: Pos;  r := -1;
  BEGIN
    TRY
      p := v;
    EXCEPT
    | RuntimeError.E (c) => r := ORD (c);
    END;
    RETURN r;
  END CodeOfRange;

PROCEDURE CodeOfSubscript (i: INTEGER): INTEGER =
  VAR a: ARRAY [0..3] OF INTEGER;  r := -1;
  BEGIN
    TRY
      a[i] := 1;
    EXCEPT
    | RuntimeError.E (c) => r := ORD (c);
    END;
    RETURN r;
  END CodeOfSubscript;

PROCEDURE Raise3 (c: Color) RAISES {E3} =
  BEGIN
    RAISE E3 (c);
  END Raise3;

PROCEDURE EnumArg (): INTEGER =
  VAR r := -1;
  BEGIN
    TRY
      Raise3 (Color.Blue);
    EXCEPT
    | E3 (c) => r := ORD (c);
    END;
    RETURN r;
  END EnumArg;

(* ---- ms16: nested procedures -------------------------------------------- *)

PROCEDURE ReadWrite (n: INTEGER): INTEGER =
  VAR a := n;  b := 0;
  PROCEDURE Bump () =
    BEGIN
      b := b + a;
      INC (a, 3);
    END Bump;
  BEGIN
    Bump ();  Bump ();
    RETURN a * 1000 + b;
  END ReadWrite;

PROCEDURE Doubly (n: INTEGER): INTEGER =
  VAR x := n;
  PROCEDURE Mid (): INTEGER =
    VAR y := 10;  p, q: INTEGER;
    PROCEDURE Inner (): INTEGER =
      BEGIN
        x := x + y;
        INC (y);
        RETURN x * 100 + y;
      END Inner;
    BEGIN
      p := Inner ();  q := Inner ();
      RETURN p + q;
    END Mid;
  VAR r: INTEGER;
  BEGIN
    r := Mid ();
    IF x # 26 THEN RETURN -1 END;
    RETURN r;
  END Doubly;

PROCEDURE Apply (f: Fn;  k: INTEGER): INTEGER =
  VAR a, b: INTEGER;
  BEGIN
    a := f (k);  b := f (k + 1);
    RETURN a + b;
  END Apply;

PROCEDURE Twice (f: Fn;  k: INTEGER): INTEGER =
  BEGIN
    RETURN Apply (f, k);
  END Twice;

PROCEDURE ByValue (base: INTEGER): INTEGER =
  VAR calls := 0;  r1, r2: INTEGER;
  PROCEDURE Add (k: INTEGER): INTEGER =
    BEGIN
      INC (calls);
      RETURN base + k;
    END Add;
  BEGIN
    r1 := Apply (Add, 10);
    r2 := Twice (Add, 20);
    IF calls # 4 THEN RETURN -1 END;
    RETURN r1 * 1000 + r2;
  END ByValue;

PROCEDURE Walk (n: INTEGER): INTEGER =
  VAR sum := 0;
  PROCEDURE Visit (k: INTEGER) =
    BEGIN
      IF k > 0 THEN
        sum := sum + k;
        Visit (k - 1);
      END;
    END Visit;
  BEGIN
    Visit (n);
    RETURN sum;
  END Walk;

PROCEDURE FinUp (raise: BOOLEAN): INTEGER =
  VAR x := 1;
  BEGIN
    TRY
      TRY
        x := x + 1;
        IF raise THEN RAISE E1 END;
        x := x + 10;
      FINALLY
        x := x * 3;          (* the handler reaches x through the static link *)
      END;
    EXCEPT
    | E1 => x := x + 100;
    END;
    RETURN x;
  END FinUp;

(* ---- diagnostics for the by-name handlers ------------------------------ *)

PROCEDURE PutHex (n: INTEGER) =
  VAR d: INTEGER;
  BEGIN
    FOR k := 7 TO 0 BY -1 DO
      d := Word.And (Word.RightShift (n, 4 * k), 15);
      IF d < 10 THEN Ch (VAL (ORD ('0') + d, CHAR))
      ELSE Ch (VAL (ORD ('a') + d - 10, CHAR)) END;
    END;
  END PutHex;

TYPE
  Frame = UNTRACED REF RECORD
    next: Frame;  class: INTEGER;  handles: UNTRACED REF INTEGER;
  END;

PROCEDURE Backstop (VAR a: RT0.RaiseActivation;  raises: BOOLEAN) =
  VAR f: Frame;  n := 0;
  BEGIN
    Ch ('\n');  Ch ('B');  Ch (' ');
    PutHex (LOOPHOLE (a.exception, INTEGER));  Ch (' ');
    IF a.exception # NIL THEN PutHex (a.exception.uid) END;
    Ch (' ');
    PutHex (LOOPHOLE (a.arg, INTEGER));  Ch (' ');
    IF raises THEN Ch ('R') ELSE Ch ('U') END;
    Ch ('\n');
    f := LOOPHOLE (RTThread.GetCurrentHandlers (), Frame);
    WHILE (f # NIL) AND (n < 8) DO
      Ch ('F');  Ch (' ');  PutInt (f.class);  Ch (' ');
      IF (f.class = 0) AND (f.handles # NIL) THEN PutHex (f.handles^) END;
      Ch ('\n');
      f := f.next;  INC (n);
    END;
    Boot.Exit (1);
  END Backstop;

PROCEDURE ViaP1 (): INTEGER =
  VAR r := 0;
  BEGIN
    TRY
      RAISE Probe.P1 (5);
    EXCEPT
    | Probe.P1 (v) => r := v;
    END;
    RETURN r;
  END ViaP1;

PROCEDURE ViaP2 (): INTEGER =
  VAR r := 0;
  BEGIN
    TRY
      RAISE Probe.P2 (6);
    EXCEPT
    | Probe.P2 (v) => r := v;
    END;
    RETURN r;
  END ViaP2;

PROCEDURE Explicit (): INTEGER =
  VAR r := 0;
  BEGIN
    TRY
      RAISE RuntimeError.E (RuntimeError.T.Unknown);
    EXCEPT
    | RuntimeError.E => r := 1;
    END;
    RETURN r;
  END Explicit;

PROCEDURE ViaRaise (): INTEGER =
  VAR r := 0;
  BEGIN
    TRY
      RuntimeError.Raise (RuntimeError.T.Unknown);
    EXCEPT
    | RuntimeError.E => r := 1;
    END;
    RETURN r;
  END ViaRaise;

(* ------------------------------------------------------------------------ *)

VAR
  g: INTEGER;
  ok: BOOLEAN;
  snapN, snapL0, snapL1, snapV, snapW: INTEGER;   (* the log, as Hello starts *)

PROCEDURE Check (what, got, want: INTEGER) =
  BEGIN
    IF got # want THEN
      ok := FALSE;
      Show (what);  PutInt (got);  Ch ('/');  PutInt (want);  Ch (' ');
    END;
  END Check;

BEGIN
  snapN := Order.n;  snapL0 := Order.log[0];  snapL1 := Order.log[1];
  snapV := InitA.v;  snapW := InitB.w;

  EVAL RTException.SetBackstop (Backstop);

  Begin (1);  ok := TRUE;  trace := 0;
  Check (1, FinOnly (), 11);
  Finish (ok);

  Begin (2);  ok := TRUE;
  Check (1, Same (), 2);
  Finish (ok);

  Begin (3);  ok := TRUE;
  Check (1, Across (7), 7);
  Finish (ok);

  Begin (4);  ok := TRUE;  trace := 0;
  Check (1, Fin (FALSE), 10);
  Check (2, Fin (TRUE), 20);
  Check (3, trace, 2);
  Finish (ok);

  Begin (5);  ok := TRUE;  trace := 0;  g := 0;
  TRY
    Deep (5);
  EXCEPT
  | E2 (v) => g := v;
  END;
  Check (1, g, 42);
  Check (2, trace, 5);
  Finish (ok);

  Begin (6);  ok := TRUE;
  Check (1, Pass (), 109);
  Check (2, Reraise (), 77);
  Finish (ok);

  Begin (7);  ok := TRUE;  trace := 0;
  Check (1, RetFin (), 5);
  Check (2, trace, 1);
  Check (3, LoopExit (), 3);
  Check (4, trace, 4);
  Finish (ok);

  Begin (8);  ok := TRUE;
  Check (1, Assign (-1L), 1);
  Check (2, Assign (5000000001L), 1);
  Check (3, Assign (0L), 0);
  Check (4, Assign (5000000000L), 0);
  Check (5, Assign (4294967296L), 0);
  Check (6, Subscript (4), 1);
  Check (7, Subscript (-1), 1);
  Check (8, Subscript (3), 0);
  Finish (ok);

  Begin (9);  ok := TRUE;
  Check (1, EnumArg (), 2);
  Finish (ok);

  Begin (10);  ok := TRUE;
  Check (1, ReadWrite (5), 11013);
  Check (2, Doubly (5), 4123);
  Finish (ok);

  Begin (11);  ok := TRUE;
  Check (1, ByValue (100), 221241);
  Check (2, Walk (4), 10);
  Finish (ok);

  Begin (12);  ok := TRUE;
  Check (1, FinUp (FALSE), 36);
  Check (2, FinUp (TRUE), 106);
  Finish (ok);

  Begin (13);
  Finish (RTThread.GetCurrentHandlers () = NIL);

  Begin (14);  ok := TRUE;
  Check (1, ViaP1 (), 5);
  Finish (ok);

  Begin (15);  ok := TRUE;
  Check (1, ViaP2 (), 6);
  Finish (ok);

  Begin (16);  ok := TRUE;
  Check (1, Explicit (), 1);
  Finish (ok);

  Begin (17);  ok := TRUE;
  Check (1, ViaRaise (), 1);
  Finish (ok);

  Begin (18);  ok := TRUE;
  Check (1, CaughtRange (-1L), 1);
  Check (2, CaughtRange (7L), 0);
  Finish (ok);

  Begin (19);  ok := TRUE;
  Check (1, CodeOfRange (-1L), ORD (RuntimeError.T.ValueOutOfRange));
  Check (2, CodeOfRange (7L), -1);
  Finish (ok);

  Begin (20);  ok := TRUE;
  Check (1, CodeOfSubscript (9), ORD (RuntimeError.T.SubscriptOutOfRange));
  Check (2, CodeOfSubscript (2), -1);
  Finish (ok);

  Begin (21);
  Finish (RTThread.GetCurrentHandlers () = NIL);

  Begin (22);  ok := TRUE;
  Check (1, snapN, 2);
  Check (2, snapL0, 1);
  Check (3, snapL1, 72);
  Check (4, snapV, 7);
  Check (5, snapW, 5);
  Check (6, Order.n, 2);
  Finish (ok);

  Ch ('D');  Ch ('O');  Ch ('N');  Ch ('E');  Ch ('\n');
END Hello.
