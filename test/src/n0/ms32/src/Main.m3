MODULE Main;

(* ms32 (Modula-3 half): Process.Create, Process.Wait and pipes on wasm32 through the process shim
   (neocore unix/WASI/WasixProc.c, neolib os/POSIX/ProcessWasi.m3, WThread.WaitProcess).  The C half
   of the tier (wp1.c) tests the shim itself; this program tests the Modula-3 layers above it.

   Run it under Wasmer with the tier's directory mounted at /w, so that the child module can be found:
        wasmer run wasm32/ms32 --volume .:/w -- /w/wp1c.wasm
   The child module (wp1c.wasm) is built by wp1.sh.  No --net is needed.

     1. Create a child that exits with 7; Wait returns 7.
     2. Create a child that prints its arguments into a pipe; the text comes back through a reader.
     3. A child with stdin from a pipe ("cat"): write 64 lines, close, the child reaches end of stream
        and the reader of its stdout gets the count.
     4. A missing program raises OSError.E.
     5. Four threads each create and wait for a child, with their own exit status.
     6. A Wait that blocks does not stop a collection: while a child sleeps for a second, another
        thread allocates until RTCollector has run (the waiter is in a safe region).

   Report on stderr (RTIO).  Success ends with "mainMS32 END" (exit 0); failures print "FAIL:" lines and
   the run ends with "mainMS32 FAILED (n)" and exit status 1. *)

IMPORT Thread, RTCollector, RTIO, Text, Fmt, Rd, Wr, Pipe, FileRd, FileWr, Process, OSError, Params,
       Atom, AtomList, FS;

<*FATAL Rd.Failure, Wr.Failure, Thread.Alerted*>

VAR
  child : TEXT := "/w/wp1c.wasm";
  fails : INTEGER := 0;

PROCEDURE Say (t: TEXT) =
  BEGIN RTIO.PutText (t); RTIO.PutText ("\n"); RTIO.Flush (); END Say;

PROCEDURE ErrText (a: AtomList.T): TEXT =
  VAR r := "";
  BEGIN
    WHILE a # NIL DO r := r & " " & Atom.ToText (a.head); a := a.tail END;
    RETURN r
  END ErrText;

PROCEDURE Check (ok: BOOLEAN; what: TEXT) =
  BEGIN
    IF ok THEN Say ("ok   " & what) ELSE Say ("FAIL: " & what); INC (fails) END;
  END Check;

(* 1 *)
PROCEDURE TestExit () =
  VAR p: Process.T; code: Process.ExitCode;
  BEGIN
    TRY
      p := Process.Create (child, ARRAY OF TEXT {"exit", "7"});
      code := Process.Wait (p);
      Check (code = 7, "exit status 7 (got " & Fmt.Int (code) & ")");
    EXCEPT OSError.E (a) => Check (FALSE, "Process.Create raised OSError.E:" & ErrText (a));
    END;
  END TestExit;

(* 2 *)
PROCEDURE TestOutput () =
  VAR hr, hw: Pipe.T; p: Process.T; rd: Rd.T; text: TEXT; code: Process.ExitCode;
  BEGIN
    TRY
      Pipe.Open (hr, hw);
      p := Process.Create (child, ARRAY OF TEXT {"args", "alpha", "two words"}, stdout := hw);
      hw.close ();                          (* ours; the child has its own *)
      rd := NEW (FileRd.T).init (hr);
      text := Rd.GetText (rd, 4096);
      code := Process.Wait (p);
      Check (code = 0, "args child exits 0");
      Check (Text.FindChar (text, 'a') >= 0 AND Text.Length (text) > 20, "the child's output arrives: " & Fmt.Int (Text.Length (text)) & " bytes");
      Check (TextFind (text, "arg 2=alpha") AND TextFind (text, "arg 3=two words"), "arguments and an embedded space arrive");
    EXCEPT OSError.E (a) => Check (FALSE, "TestOutput raised OSError.E:" & ErrText (a));
    END;
  END TestOutput;

PROCEDURE TextFind (t, sub: TEXT): BOOLEAN =
  VAR n := Text.Length (sub);
  BEGIN
    FOR i := 0 TO Text.Length (t) - n DO
      IF Text.Equal (Text.Sub (t, i, n), sub) THEN RETURN TRUE END
    END;
    RETURN FALSE
  END TextFind;

(* 3 *)
PROCEDURE TestCat () =
  VAR inR, inW, outR, outW: Pipe.T; p: Process.T; wr: Wr.T; rd: Rd.T; text: TEXT; code: Process.ExitCode;
      line := "0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567\n";
  BEGIN
    TRY
      Pipe.Open (inR, inW); Pipe.Open (outR, outW);
      p := Process.Create (child, ARRAY OF TEXT {"cat"}, stdin := inR, stdout := outW);
      inR.close (); outW.close ();
      wr := NEW (FileWr.T).init (inW);
      FOR i := 1 TO 64 DO Wr.PutText (wr, line) END;      (* 64 lines, Text.Length (line) bytes each *)
      Wr.Close (wr);                                      (* the child must now see end of stream *)
      rd := NEW (FileRd.T).init (outR);
      text := Rd.GetText (rd, 4096);
      code := Process.Wait (p);
      Check (TextFind (text, "cat " & Fmt.Int (64 * Text.Length (line)) & " bytes, 64 lines"),
             "the child counted all " & Fmt.Int (64 * Text.Length (line)) & " bytes in 64 lines: '" & text & "'");
      Check (code = 0, "cat child exits 0");
    EXCEPT OSError.E (a) => Check (FALSE, "TestCat raised OSError.E:" & ErrText (a));
    END;
  END TestCat;

(* 4 *)
PROCEDURE TestMissing () =
  VAR p: Process.T;
  BEGIN
    TRY
      p := Process.Create ("/w/no-such-program.wasm", ARRAY OF TEXT {});
      Check (FALSE, "a missing program should have raised OSError.E");
    EXCEPT OSError.E (a) => Check (TRUE, "a missing program raises OSError.E:" & ErrText (a));
    END;
  END TestMissing;

(* 5 *)
TYPE Worker = Thread.Closure OBJECT id: INTEGER; bad: INTEGER := 0 OVERRIDES apply := WorkerApply END;

PROCEDURE WorkerApply (w: Worker): REFANY =
  VAR p: Process.T;
  BEGIN
    FOR i := 0 TO 4 DO
      TRY
        p := Process.Create (child, ARRAY OF TEXT {"sleep", "30", Fmt.Int (w.id * 10 + i)});
        IF Process.Wait (p) # w.id * 10 + i THEN INC (w.bad) END;
      EXCEPT OSError.E (a) => INC (w.bad); IF w.bad = 1 THEN Say ("  first failure:" & ErrText (a)) END;
      END;
    END;
    RETURN NIL
  END WorkerApply;

PROCEDURE TestThreads () =
  VAR ws: ARRAY [1..4] OF Worker; ts: ARRAY [1..4] OF Thread.T; bad := 0;
  BEGIN
    FOR i := 1 TO 4 DO
      ws[i] := NEW (Worker, id := i);
      ts[i] := Thread.Fork (ws[i]);
    END;
    FOR i := 1 TO 4 DO EVAL Thread.Join (ts[i]); INC (bad, ws[i].bad) END;
    Check (bad = 0, "four threads, five children each, all with their own status (" & Fmt.Int (bad) & " bad)");
  END TestThreads;

(* 6 *)
TYPE
  Node = REF RECORD v: INTEGER; next: Node END;
  Churn = Thread.Closure OBJECT done: BOOLEAN := FALSE; rounds: INTEGER := 0 OVERRIDES apply := ChurnApply END;

PROCEDURE ChurnApply (c: Churn): REFANY =
  VAR keep: Node := NIL;
  BEGIN
    WHILE NOT c.done DO
      FOR i := 1 TO 20000 DO keep := NEW (Node, v := i, next := NIL) END;
      RTCollector.Collect ();
      INC (c.rounds);
    END;
    RETURN NIL
  END ChurnApply;

PROCEDURE TestCollect () =
  VAR c := NEW (Churn); t: Thread.T; p: Process.T; code: Process.ExitCode;
  BEGIN
    TRY
      t := Thread.Fork (c);
      p := Process.Create (child, ARRAY OF TEXT {"sleep", "1000", "0"});
      code := Process.Wait (p);                 (* a blocking wait, while collections go on *)
      c.done := TRUE;
      EVAL Thread.Join (t);
      Check (code = 0 AND c.rounds >= 2, "collections went on during a blocking Wait (" & Fmt.Int (c.rounds) & " rounds)");
    EXCEPT OSError.E (a) => Check (FALSE, "TestCollect raised OSError.E:" & ErrText (a));
    END;
  END TestCollect;

BEGIN
  IF Params.Count > 1 THEN child := Params.Get (1) END;
  Say ("mainMS32 BEGIN, child " & child);
  TRY
    EVAL FS.Status (child);
  EXCEPT OSError.E (a) =>
    Say ("FAIL: the child module is not there:" & ErrText (a));
    Say ("      build it with wp1.sh (it makes wp1c.wasm next to wp1c.c) and mount that directory at /w:");
    Say ("      wasmer run wasm32/ms32 --volume <dir>:/w -- /w/wp1c.wasm");
    <*ASSERT FALSE*>
  END;
  TestExit ();
  TestOutput ();
  TestCat ();
  TestMissing ();
  TestThreads ();
  TestCollect ();
  IF fails = 0 THEN Say ("mainMS32 END") ELSE Say ("mainMS32 FAILED (" & Fmt.Int (fails) & ")"); Process.Exit (1) END;
END Main.
