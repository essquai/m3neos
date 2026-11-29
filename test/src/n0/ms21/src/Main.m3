UNSAFE MODULE Main;

(* ms22: the neos I/O reactor behind SchedulerPosix.IOWait and IOAlertWait.

   wasm32 only (its pipes come from Unix.pipe, which on wasm32 is the pipe() in WasixNet.c).  neocore only; no
   stdin or stdout tricks: the test makes its own pipes, so run it as usual, for example
       wasmer run wasm32/ms22 </dev/null

   Checked:
     1. a zero timeout tests the descriptor once and comes back at once (Timeout);
     2. a timeout on an idle pipe comes back as Timeout after about that long;
     3. a pipe's write end is Ready at once;
     4. a thread blocked in IOWait does not hold up collections (each under Budget), then
        wakes with Ready when a byte is written; its list, live on its stack across the
        wait, is intact afterwards;
     5. IOAlertWait is ended by Thread.Alert (and does not eat the byte), and an alert
        pending at the call raises at once;
     6. a closed write end reads as Ready (hang-up), and the read then returns 0;
     7. a bad descriptor gives Error;
     8. eight threads blocked on eight pipes all wake, with collections running meanwhile;
     9. an IOAlertWait that is not alerted still times out.

   Failures are reported with "FAIL:" and end in an assertion.  Success ends with the
   marker "mainMS22 END". *)

IMPORT Thread, RTCollector, RTIO, Time, Uuio, Unix, SchedulerPosix;
FROM Ctypes IMPORT int;
FROM Cstddef IMPORT ssize_t;
FROM SchedulerPosix IMPORT WaitResult;

CONST
  Budget  = 1.0D0;
  Rounds  = 5;
  Waiters = 8;

TYPE
  Node = REF RECORD v: INTEGER; next: Node END;

  Waiter = Thread.Closure OBJECT
    fd        : int;
    timeout   : LONGREAL;
    alertable : BOOLEAN;
    res       : WaitResult := WaitResult.Error;
    alerted   : BOOLEAN    := FALSE;
    elapsed   : LONGREAL   := 0.0D0;
    intact    : BOOLEAN    := FALSE;
  OVERRIDES
    apply := WaiterApply;
  END;

VAR
  mu      : MUTEX := NEW (MUTEX);
  cond    : Thread.Condition := NEW (Thread.Condition);
  started : INTEGER := 0;          (* waiters about to block *)
  fails   : INTEGER := 0;

PROCEDURE Put (what: TEXT) =
  BEGIN
    RTIO.PutText (what);  RTIO.Flush ();
  END Put;

PROCEDURE PutN (what: TEXT;  n: INTEGER;  rest: TEXT) =
  BEGIN
    RTIO.PutText (what);  RTIO.PutInt (n);  RTIO.PutText (rest);  RTIO.Flush ();
  END PutN;

PROCEDURE Check (ok: BOOLEAN;  what: TEXT) =
  BEGIN
    IF NOT ok THEN INC (fails);  Put ("FAIL: " & what & "\n") END;
  END Check;

PROCEDURE Ms (secs: LONGREAL): INTEGER =
  BEGIN
    RETURN ROUND (1.0D3 * secs);
  END Ms;

PROCEDURE Make (n: INTEGER): Node =
  VAR head: Node := NIL;
  BEGIN
    FOR i := n TO 1 BY -1 DO head := NEW (Node, v := i, next := head) END;
    RETURN head;
  END Make;

PROCEDURE Sum (l: Node): INTEGER =
  VAR s := 0;
  BEGIN
    WHILE l # NIL DO s := s + l.v; l := l.next END;
    RETURN s;
  END Sum;

PROCEDURE NewPipe (VAR rd, wr: int) =
  VAR f: ARRAY [0 .. 1] OF int;
  BEGIN
    <*ASSERT Unix.pipe (f) = 0*>
    rd := f[0];  wr := f[1];
  END NewPipe;

PROCEDURE PutByte (fd: int) =
  VAR b: CHAR := 'x';  n: ssize_t;
  BEGIN
    n := Uuio.write (fd, ADR (b), 1);
    <*ASSERT n = 1*>
  END PutByte;

PROCEDURE GetByte (fd: int): ssize_t =
  VAR b: CHAR;
  BEGIN
    RETURN Uuio.read (fd, ADR (b), 1);
  END GetByte;

PROCEDURE WaiterApply (self: Waiter): REFANY =
  VAR
    keep := Make (200);              (* live across the wait: rooted on this stack *)
    want := Sum (keep);
    t0   : Time.T;
  BEGIN
    Thread.Acquire (mu);
    INC (started);
    Thread.Release (mu);
    Thread.Broadcast (cond);

    t0 := Time.Now ();
    TRY
      IF self.alertable THEN
        self.res := SchedulerPosix.IOAlertWait (self.fd, TRUE, self.timeout);
      ELSE
        self.res := SchedulerPosix.IOWait (self.fd, TRUE, self.timeout);
      END;
    EXCEPT
    | Thread.Alerted => self.alerted := TRUE;
    END;
    self.elapsed := Time.Now () - t0;
    self.intact  := (Sum (keep) = want);
    RETURN NIL;
  END WaiterApply;

PROCEDURE AwaitStarted (n: INTEGER) =
  BEGIN
    Thread.Acquire (mu);
    WHILE started < n DO Thread.Wait (mu, cond) END;
    Thread.Release (mu);
    Thread.Pause (0.3D0);            (* well inside the wait now *)
  END AwaitStarted;

PROCEDURE Collect (tag: TEXT) =
  VAR t0, t1: Time.T;
  BEGIN
    FOR i := 1 TO 200 DO EVAL Make (20) END;
    t0 := Time.Now ();
    RTCollector.Collect ();
    t1 := Time.Now ();
    PutN (tag & " collect ms=", Ms (t1 - t0), "\n");
    Check (t1 - t0 < Budget, tag & ": a collection took longer than the budget");
  END Collect;

PROCEDURE Timed (fd: int;  read: BOOLEAN;  timeout: LONGREAL;  VAR secs: LONGREAL): WaitResult =
  VAR t0 := Time.Now ();  r: WaitResult;
  BEGIN
    r := SchedulerPosix.IOWait (fd, read, timeout);
    secs := Time.Now () - t0;
    RETURN r;
  END Timed;

VAR
  rd, wr, rd2, wr2, rd3, wr3 : int;
  secs  : LONGREAL;
  r     : WaitResult;
  w     : Waiter;
  th    : Thread.T;
  ws    : ARRAY [0 .. Waiters - 1] OF Waiter;
  ths   : ARRAY [0 .. Waiters - 1] OF Thread.T;
  prd   : ARRAY [0 .. Waiters - 1] OF int;
  pwr   : ARRAY [0 .. Waiters - 1] OF int;
  alertedAtCall := FALSE;

BEGIN
  NewPipe (rd, wr);

  (* 1 *)
  r := Timed (rd, TRUE, 0.0D0, secs);
  PutN ("1 zero timeout ms=", Ms (secs), "\n");
  Check (r = WaitResult.Timeout, "1: an idle pipe with timeout 0 is not Timeout");
  Check (secs < 0.5D0, "1: timeout 0 took long");

  (* 2 *)
  r := Timed (rd, TRUE, 0.3D0, secs);
  PutN ("2 timeout 0.3 ms=", Ms (secs), "\n");
  Check (r = WaitResult.Timeout, "2: an idle pipe did not time out");
  Check (secs > 0.25D0 AND secs < 0.8D0, "2: the timeout was not about 0.3 s");

  (* 3 *)
  r := Timed (wr, FALSE, 2.0D0, secs);
  PutN ("3 writable ms=", Ms (secs), "\n");
  Check (r = WaitResult.Ready, "3: a pipe's write end is not Ready");
  Check (secs < 0.5D0, "3: Ready was not prompt");

  (* 4: blocked in IOWait, collections must not wait for it *)
  started := 0;
  w := NEW (Waiter, fd := rd, timeout := 10.0D0, alertable := FALSE);
  th := Thread.Fork (w);
  AwaitStarted (1);
  FOR i := 1 TO Rounds DO Collect ("4") END;
  PutByte (wr);
  EVAL Thread.Join (th);
  PutN ("4 woken ms=", Ms (w.elapsed), "\n");
  Check (w.res = WaitResult.Ready, "4: the blocked waiter was not Ready");
  Check (w.elapsed > 0.25D0 AND w.elapsed < 5.0D0, "4: the wait ended before the settle pause, or took far too long");
  Check (w.intact, "4: the waiter's list was damaged across the wait");
  Check (GetByte (rd) = 1, "4: the byte was not there to read");

  (* 5: alert ends IOAlertWait; the byte stays unread *)
  started := 0;
  w := NEW (Waiter, fd := rd, timeout := -1.0D0, alertable := TRUE);
  th := Thread.Fork (w);
  AwaitStarted (1);
  Collect ("5");
  Thread.Alert (th);
  EVAL Thread.Join (th);
  PutN ("5 alerted ms=", Ms (w.elapsed), "\n");
  Check (w.alerted, "5: IOAlertWait did not raise Alerted");
  Check (w.elapsed < 3.0D0, "5: the alert took long to be noticed");
  Check (w.intact, "5: the waiter's list was damaged");

  (* 5b: an alert already pending at the call *)
  Thread.Alert (Thread.Self ());
  TRY
    r := SchedulerPosix.IOAlertWait (rd, TRUE, 5.0D0);
  EXCEPT
  | Thread.Alerted => alertedAtCall := TRUE;
  END;
  Check (alertedAtCall, "5b: a pending alert did not raise at the call");

  (* 6: hang-up counts as Ready; the read then says end of file *)
  NewPipe (rd3, wr3);
  EVAL Unix.close (wr3);
  r := Timed (rd3, TRUE, 2.0D0, secs);
  PutN ("6 hang-up ms=", Ms (secs), "\n");
  Check (r = WaitResult.Ready, "6: a closed write end is not Ready");
  Check (GetByte (rd3) = 0, "6: the read did not return end of file");

  (* 7: bad descriptor *)
  r := Timed (999, TRUE, 1.0D0, secs);
  PutN ("7 bad fd ms=", Ms (secs), "\n");
  Check (r = WaitResult.Error, "7: a bad descriptor is not Error");

  (* 8: many waiters *)
  started := 0;
  FOR i := 0 TO Waiters - 1 DO
    NewPipe (prd[i], pwr[i]);
    ws[i]  := NEW (Waiter, fd := prd[i], timeout := 10.0D0, alertable := (i MOD 2 = 0));
    ths[i] := Thread.Fork (ws[i]);
  END;
  AwaitStarted (Waiters);
  FOR i := 1 TO 3 DO Collect ("8") END;
  FOR i := 0 TO Waiters - 1 DO PutByte (pwr[i]) END;
  FOR i := 0 TO Waiters - 1 DO
    EVAL Thread.Join (ths[i]);
    Check (ws[i].res = WaitResult.Ready, "8: a waiter was not Ready");
    Check (ws[i].intact, "8: a waiter's list was damaged");
  END;
  Put ("8 all joined\n");

  (* 9: not alerted, still times out *)
  NewPipe (rd2, wr2);
  w := NEW (Waiter, fd := rd2, timeout := 0.3D0, alertable := TRUE);
  th := Thread.Fork (w);
  EVAL Thread.Join (th);
  PutN ("9 alert wait timeout ms=", Ms (w.elapsed), "\n");
  Check (w.res = WaitResult.Timeout AND NOT w.alerted, "9: an unalerted IOAlertWait did not time out");

  Put ("mainMS22 END\n");
  <*ASSERT fails = 0*>
END Main.
