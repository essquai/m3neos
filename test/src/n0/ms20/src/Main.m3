UNSAFE MODULE Main;

(* ms21: a collection must not wait for threads blocked on stdin and stdout.

   Run it inside a pipeline, so that both ends are slow:

     (sleep 3; printf x) | wasmer run wasm32/ms21 | (sleep 3; cat > /dev/null)

   Needs neocore only (no neolib): the threads call Uuio.read and Uuio.write directly,
   which is the layer that brackets the host call as a safe region.

   A reader thread blocks in Uuio.read (0, ...) until the producer writes after 3 s.
   A writer thread writes 512 KiB to fd 1 with Uuio.write, which blocks once the pipe is
   full, until the consumer drains it after 3 s.  On Wasmer the host ignores O_NONBLOCK
   on stdio, so both threads sit inside a host call.  The main thread waits until both
   have started, gives them 0.5 s to be well inside, then runs five collections.

   What is checked:
     1. every collection finishes within Budget (1 s), and both threads are still blocked
        when it does.  Without the safe region in Uuio a collection waits for the
        blocked threads, about 2.5 s here;
     2. the reader got the character 'x' and waited about as long as the producer did;
     3. the writer's 512 KiB all went out (every Uuio.write succeeded).

   The report goes to stderr (RTIO).  Failures stop in an assertion.  Success ends
   with the marker "mainMS21 END".  Not for m3rep.sh as it stands: stdin must be the
   slow producer, not /dev/null. *)

IMPORT Thread, RTCollector, RTIO, Time, Uuio;

CONST
  Budget = 1.0D0;
  Rounds = 5;
  Chunks = 8;                       (* of 64 KiB *)

TYPE
  Node = REF RECORD v: INTEGER; next: Node END;

  Reader = Thread.Closure OBJECT
    got     : CHAR     := '-';
    elapsed : LONGREAL := 0.0D0;
  OVERRIDES
    apply := ReaderApply;
  END;

  Writer = Thread.Closure OBJECT
    ok      : BOOLEAN  := FALSE;
    elapsed : LONGREAL := 0.0D0;
  OVERRIDES
    apply := WriterApply;
  END;

VAR
  mu       : MUTEX := NEW (MUTEX);
  cond     : Thread.Condition := NEW (Thread.Condition);
  started  : INTEGER := 0;        (* threads about to block *)
  finished : INTEGER := 0;        (* threads that have come back *)
  fails    : INTEGER := 0;
  chunk    : ARRAY [0 .. 65535] OF CHAR;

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

PROCEDURE Started () =
  BEGIN
    Thread.Acquire (mu);
    INC (started);
    Thread.Release (mu);
    Thread.Broadcast (cond);
  END Started;

PROCEDURE Finished () =
  BEGIN
    Thread.Acquire (mu);
    INC (finished);
    Thread.Release (mu);
  END Finished;

PROCEDURE Make (n: INTEGER): Node =
  VAR head: Node := NIL;
  BEGIN
    FOR i := n TO 1 BY -1 DO
      head := NEW (Node, v := i, next := head);
    END;
    RETURN head;
  END Make;

PROCEDURE ReaderApply (self: Reader): REFANY =
  VAR t0, t1: Time.T;  c: CHAR := '-';  n: INTEGER;
  BEGIN
    Started ();
    t0 := Time.Now ();
    n := Uuio.read (0, ADR (c), 1);
    IF n = 1 THEN self.got := c ELSE self.got := '?' END;
    t1 := Time.Now ();
    self.elapsed := t1 - t0;
    Finished ();
    RETURN NIL;
  END ReaderApply;

PROCEDURE WriterApply (self: Writer): REFANY =
  VAR t0, t1: Time.T;  n, done: INTEGER;  ok := TRUE;
  BEGIN
    Started ();
    t0 := Time.Now ();
    FOR i := 1 TO Chunks DO
      done := 0;
      WHILE ok AND done < NUMBER (chunk) DO
        n := Uuio.write (1, ADR (chunk[done]), NUMBER (chunk) - done);
        IF n <= 0 THEN ok := FALSE ELSE INC (done, n) END;
      END;
    END;
    self.ok := ok;
    t1 := Time.Now ();
    self.elapsed := t1 - t0;
    Finished ();
    RETURN NIL;
  END WriterApply;

PROCEDURE Collect (round: INTEGER) =
  VAR t0, t1: Time.T;  nDone: INTEGER;
  BEGIN
    FOR i := 1 TO 200 DO EVAL Make (20) END;       (* churn the heap *)
    t0 := Time.Now ();
    RTCollector.Collect ();
    t1 := Time.Now ();
    Thread.Acquire (mu);
    nDone := finished;
    Thread.Release (mu);
    PutN ("collect#", round, " ms=");
    PutN ("", Ms (t0, t1), "");
    PutN (" (threads finished: ", nDone, ")\n");
    Check (t1 - t0 < Budget, "a collection took longer than the budget");
    Check (nDone = 0, "a blocked thread came back before the collection did");
  END Collect;

VAR
  rd := NEW (Reader);
  wr := NEW (Writer);
  thRd, thWr : Thread.T;

BEGIN
  FOR i := 0 TO LAST (chunk) DO chunk[i] := 'x' END;

  thRd := Thread.Fork (rd);
  thWr := Thread.Fork (wr);

  (* wait until both are about to block, then let them get well inside *)
  Thread.Acquire (mu);
  WHILE started < 2 DO Thread.Wait (mu, cond) END;
  Thread.Release (mu);
  Thread.Pause (0.5D0);

  FOR round := 1 TO Rounds DO Collect (round) END;

  EVAL Thread.Join (thRd);
  EVAL Thread.Join (thWr);

  PutN ("reader waited ms=", ROUND (1.0D3 * rd.elapsed), "\n");
  PutN ("writer waited ms=", ROUND (1.0D3 * wr.elapsed), "\n");
  Check (rd.got = 'x', "the reader did not get the character the producer wrote");
  Check (rd.elapsed > 2.0D0, "the reader did not wait for the producer (is stdin the slow producer?)");
  Check (wr.ok, "the writer did not get all its data out");
  Check (wr.elapsed > 2.0D0, "the writer did not wait for the consumer (is stdout the slow consumer?)");

  Put ("mainMS21 END\n");
  <*ASSERT fails = 0*>
END Main.
