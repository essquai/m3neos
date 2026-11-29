UNSAFE MODULE Main;

(* ms19: a collection must not wait for a thread that is in Thread.Pause.

   One thread is forked and calls Thread.Pause (3 seconds) while holding a list of
   traced REFs on its stack.  The main thread waits until the pauser has started,
   gives it 0.3 s to be well inside the pause, then runs several collections (with
   heap churn before each).  A collection stops the world, so it has to count the
   pauser as safe.

   What is checked:
     1. every collection finishes within Budget (1 s), long before the pause ends.
        Before nthr_resume, a pausing thread stayed vigilant and a collection waited
        for the rest of the pause (about 2.7 s here);
     2. when each collection returns, the pauser is still pausing (not yet finished);
     3. the pause itself lasts about as long as it was asked to (a spurious wake
        would end it early);
     4. the pauser's list, live across the pause, is intact afterwards: its stack was
        published and scanned while it was deferred.

   Failures stop in an assertion.  Success ends with the marker "mainMS19 END". *)

IMPORT Thread, RTCollector, RTIO, Time;

CONST
  PauseSecs = 3.0D0;
  Slack     = 0.2D0;     (* the pause may come back this much early or late *)
  Budget    = 1.0D0;     (* a collection must finish within this *)
  Rounds    = 5;

TYPE
  Node = REF RECORD v: INTEGER; next: Node END;

  Pauser = Thread.Closure OBJECT
    intact  : BOOLEAN  := FALSE;
    elapsed : LONGREAL := 0.0D0;
  OVERRIDES
    apply := PauserApply;
  END;

VAR
  mu       : MUTEX := NEW (MUTEX);
  cond     : Thread.Condition := NEW (Thread.Condition);
  pausing  : BOOLEAN := FALSE;    (* the pauser is about to call Pause *)
  finished : BOOLEAN := FALSE;    (* the pause has ended *)
  fails    : INTEGER := 0;

PROCEDURE Put (what: TEXT) =
  BEGIN
    RTIO.PutText (what);  RTIO.Flush ();
  END Put;

PROCEDURE PutN (what: TEXT;  n: INTEGER;  rest: TEXT) =
  BEGIN
    RTIO.PutText (what);  RTIO.PutInt (n);  RTIO.PutText (rest);  RTIO.Flush ();
  END PutN;

PROCEDURE Ms (t0, t1: Time.T): INTEGER =
  BEGIN
    RETURN ROUND (1.0D3 * (t1 - t0));
  END Ms;

PROCEDURE Check (ok: BOOLEAN;  what: TEXT) =
  BEGIN
    IF NOT ok THEN
      INC (fails);
      Put ("FAIL: " & what & "\n");
    END;
  END Check;

PROCEDURE Make (n: INTEGER): Node =
  VAR head: Node := NIL;
  BEGIN
    FOR i := n TO 1 BY -1 DO
      head := NEW (Node, v := i, next := head);
    END;
    RETURN head;
  END Make;

PROCEDURE Sum (l: Node): INTEGER =
  VAR s := 0;
  BEGIN
    WHILE l # NIL DO s := s + l.v; l := l.next END;
    RETURN s;
  END Sum;

PROCEDURE PauserApply (self: Pauser): REFANY =
  VAR
    keep := Make (200);          (* live across the pause: rooted on this stack *)
    want := Sum (keep);
    t0, t1: Time.T;
  BEGIN
    Thread.Acquire (mu);
    pausing := TRUE;
    Thread.Release (mu);
    Thread.Broadcast (cond);

    t0 := Time.Now ();
    Thread.Pause (PauseSecs);
    t1 := Time.Now ();

    Thread.Acquire (mu);
    finished := TRUE;
    Thread.Release (mu);

    self.elapsed := t1 - t0;
    self.intact  := (Sum (keep) = want);
    RETURN NIL;
  END PauserApply;

PROCEDURE Collect (round: INTEGER) =
  VAR t0, t1: Time.T;  stillPausing: BOOLEAN;
  BEGIN
    FOR i := 1 TO 200 DO EVAL Make (20) END;       (* churn the heap *)
    t0 := Time.Now ();
    RTCollector.Collect ();
    t1 := Time.Now ();
    Thread.Acquire (mu);
    stillPausing := NOT finished;
    Thread.Release (mu);
    PutN ("collect#", round, " ms=");
    PutN ("", Ms (t0, t1), "");
    IF stillPausing THEN Put (" (pauser still pausing)\n")
    ELSE Put (" (pauser had finished)\n") END;
    Check (t1 - t0 < Budget, "a collection took longer than the budget");
    Check (stillPausing, "the pause ended before the collection did");
  END Collect;

VAR
  cl   := NEW (Pauser);
  th   : Thread.T;

BEGIN
  th := Thread.Fork (cl);

  (* wait until the pauser is about to pause, then let it get well inside *)
  Thread.Acquire (mu);
  WHILE NOT pausing DO Thread.Wait (mu, cond) END;
  Thread.Release (mu);
  Thread.Pause (0.3D0);

  FOR round := 1 TO Rounds DO Collect (round) END;

  EVAL Thread.Join (th);

  PutN ("pause lasted ms=", ROUND (1.0D3 * cl.elapsed), "\n");
  Check (cl.elapsed > PauseSecs - Slack, "Thread.Pause returned early");
  Check (cl.elapsed < PauseSecs + 3.0D0 * Slack + Budget, "Thread.Pause overran");
  Check (cl.intact, "the pauser's list was damaged across the pause");

  Put ("mainMS19 END\n");
  <*ASSERT fails = 0*>
END Main.
