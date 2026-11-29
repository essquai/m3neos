MODULE Main;

(* ms22: TCP and UDP over loopback, through the reactor on wasm32 (and, as a control,
   the same code on x86_64).  Needs the package "neonet" (tcp + udp) and neolib.

   TCP
     1. a connector on an ephemeral port; a client connects and an echo thread accepts;
     2. a small echo, byte for byte;
     3. get with a timeout on an idle connection raises ConnFD.TimedOut after about it;
     4. 256 KiB written by one thread and read back (echoed) by another, checked byte
        for byte, then end of stream after shutdownOut;
     5. connect to a closed connector raises IP.Error (with TCP.Refused);
     6. a thread blocked in TCP.Accept is ended by Thread.Alert.
   UDP, over two sockets on fixed ports 20031 and 20032
     7. a datagram out and a reply back, with the sender's endpoint reported;
     8. receive with a timeout raises UDP.Timeout after about it;
     9. a thread blocked in receive is ended by Thread.Alert;
    10. one hundred datagrams in a burst all arrive.
   Both
    11. with a thread blocked in TCP.Accept and one in UDP receive, collections finish
        within Budget; each blocked thread keeps a list live on its stack and finds it
        intact; then both are woken by real traffic.

   Report on stderr (RTIO).  Success ends with "mainMS22 END"; failures print "FAIL:"
   lines and the run ends with "mainMS22 FAILED" and an assertion. *)

IMPORT Thread, RTCollector, RTIO, Time, Text, Atom, AtomList, Rd, Wr, IP, TCP, UDP, ConnFD;

<*FATAL Rd.Failure, Wr.Failure*>

CONST
  Budget    = 1.0D0;
  Rounds    = 5;
  Bulk      = 256 * 1024;
  PortA     = 20031;
  PortB     = 20032;
  Datagrams = 100;

VAR
  loop  := IP.Address{a := ARRAY OF BITS 8 FOR [0..255] {127, 0, 0, 1}};
  mu    : MUTEX := NEW (MUTEX);
  cond  : Thread.Condition := NEW (Thread.Condition);
  started : INTEGER := 0;
  fails : INTEGER := 0;

TYPE
  Node = REF RECORD v: INTEGER; next: Node END;

(*----------------------------------------------------------------- report ---*)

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

PROCEDURE Atoms (l: AtomList.T): TEXT =
  VAR t := "";
  BEGIN
    WHILE l # NIL DO
      t := t & " " & Atom.ToText (l.head);
      l := l.tail;
    END;
    RETURN t;
  END Atoms;

PROCEDURE HasAtom (l: AtomList.T;  a: Atom.T): BOOLEAN =
  BEGIN
    WHILE l # NIL DO
      IF l.head = a THEN RETURN TRUE END;
      l := l.tail;
    END;
    RETURN FALSE;
  END HasAtom;

PROCEDURE Fail (what: TEXT;  l: AtomList.T) =
  BEGIN
    Check (FALSE, what & ": IP.Error" & Atoms (l));
  END Fail;

(*------------------------------------------------------------------- misc ---*)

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

PROCEDURE SameAddr (READONLY x, y: IP.Address): BOOLEAN =
  BEGIN
    RETURN x.a[0] = y.a[0] AND x.a[1] = y.a[1] AND x.a[2] = y.a[2] AND x.a[3] = y.a[3];
  END SameAddr;

PROCEDURE Pat (i: INTEGER): CHAR =
  BEGIN
    RETURN VAL ((i * 7 + i DIV 251) MOD 256, CHAR);
  END Pat;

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

PROCEDURE AwaitStarted (n: INTEGER) =
  BEGIN
    Thread.Acquire (mu);
    WHILE started < n DO Thread.Wait (mu, cond) END;
    Thread.Release (mu);
    Thread.Pause (0.3D0);            (* well inside the blocking call now *)
  END AwaitStarted;

PROCEDURE Announce () =
  BEGIN
    Thread.Acquire (mu);
    INC (started);
    Thread.Release (mu);
    Thread.Broadcast (cond);
  END Announce;

(*------------------------------------------------------------------- TCP ---*)

TYPE
  Echo = Thread.Closure OBJECT
    c     : TCP.Connector;
    bytes : INTEGER := 0;
    ok    : BOOLEAN := FALSE;
  OVERRIDES
    apply := EchoApply;
  END;

PROCEDURE EchoApply (self: Echo): REFANY =
  VAR conn: TCP.T;  buf: ARRAY [0 .. 4095] OF CHAR;  n: CARDINAL;
  BEGIN
    TRY
      conn := TCP.Accept (self.c);
      LOOP
        n := conn.get (buf);
        IF n = 0 THEN EXIT END;
        conn.put (SUBARRAY (buf, 0, n));
        INC (self.bytes, n);
      END;
      TCP.Close (conn);
      self.ok := TRUE;
    EXCEPT
    | IP.Error, Thread.Alerted, ConnFD.TimedOut =>
    END;
    RETURN NIL;
  END EchoApply;

TYPE
  Writer = Thread.Closure OBJECT
    conn : TCP.T;
  OVERRIDES
    apply := WriterApply;
  END;

PROCEDURE WriterApply (self: Writer): REFANY =
  VAR buf: ARRAY [0 .. 4095] OF CHAR;  i := 0;
  BEGIN
    TRY
      WHILE i < Bulk DO
        FOR k := 0 TO LAST (buf) DO buf[k] := Pat (i + k) END;
        self.conn.put (buf);
        INC (i, NUMBER (buf));
      END;
      self.conn.shutdownOut ();
    EXCEPT
    | Thread.Alerted =>
    END;
    RETURN NIL;
  END WriterApply;

PROCEDURE ReadFully (conn: TCP.T;  want: INTEGER;  VAR buf: ARRAY OF CHAR): BOOLEAN
  RAISES {ConnFD.TimedOut, Thread.Alerted} =
(* the first "want" bytes of the stream arrive as the pattern "Pat" starting at 0 *)
  VAR pos := 0;  n: CARDINAL;  good := TRUE;
  BEGIN
    WHILE pos < want DO
      n := conn.get (SUBARRAY (buf, 0, MIN (NUMBER (buf), want - pos)), 10.0D0);
      IF n = 0 THEN RETURN FALSE END;
      FOR k := 0 TO n - 1 DO
        IF buf[k] # Pat (pos + k) THEN good := FALSE END;
      END;
      INC (pos, n);
    END;
    RETURN good;
  END ReadFully;

PROCEDURE TestTcp () =
  VAR
    c     : TCP.Connector;
    ep    : IP.Endpoint;
    target : IP.Endpoint;
    conn  : TCP.T;
    echo  := NEW (Echo);
    th    : Thread.T;
    wth   : Thread.T;
    buf   : ARRAY [0 .. 8191] OF CHAR;
    hello := ARRAY [0 .. 4] OF CHAR {'h', 'e', 'l', 'l', 'o'};
    t0    : Time.T;
    n     : CARDINAL;
    timedOut := FALSE;
    good  : BOOLEAN;
  BEGIN
    TRY
      c  := TCP.NewConnector (IP.Endpoint {loop, IP.NullPort});
      ep := TCP.GetEndPoint (c);
      target := IP.Endpoint {loop, ep.port};
      PutN ("1 connector port ", ep.port, "\n");
      echo.c := c;
      th := Thread.Fork (echo);

      t0 := Time.Now ();
      conn := TCP.Connect (target);
      PutN ("1 connected ms=", Ms (Time.Now () - t0), "\n");

      (* 2 *)
      conn.put (hello);
      n := 0;
      WHILE n < 5 DO
        INC (n, conn.get (SUBARRAY (buf, n, 5 - n), 5.0D0));
      END;
      Check (n = 5 AND buf[0] = 'h' AND buf[4] = 'o', "2: the echo of hello is wrong");
      Put ("2 echo ok\n");

      (* 3 *)
      t0 := Time.Now ();
      TRY
        n := conn.get (buf, 0.3D0);
      EXCEPT
      | ConnFD.TimedOut => timedOut := TRUE;
      END;
      PutN ("3 get timeout ms=", Ms (Time.Now () - t0), "\n");
      Check (timedOut, "3: get on an idle connection did not time out");
      Check (Time.Now () - t0 > 0.25D0 AND Time.Now () - t0 < 1.0D0, "3: the timeout was not about 0.3 s");

      (* 4 *)
      wth := Thread.Fork (NEW (Writer, conn := conn));
      t0 := Time.Now ();
      good := ReadFully (conn, Bulk, buf);
      PutN ("4 bulk ms=", Ms (Time.Now () - t0), "\n");
      Check (good, "4: the echoed bulk data was wrong or short");
      n := conn.get (buf, 10.0D0);
      Check (n = 0, "4: no end of stream after shutdownOut");
      EVAL Thread.Join (wth);
      TCP.Close (conn);
      EVAL Thread.Join (th);
      Check (echo.ok, "4: the echo thread did not finish cleanly");
      Check (echo.bytes = 5 + Bulk, "4: the echo thread moved the wrong number of bytes");
    EXCEPT
    | IP.Error (e)      => Fail ("TCP test", e);
                           IF th # NIL THEN Thread.Alert (th) END;
    | Thread.Alerted    => Check (FALSE, "TCP test: alerted");
    | ConnFD.TimedOut   => Check (FALSE, "TCP test: unexpected timeout");
    END;
    IF c # NIL THEN TCP.CloseConnector (c) END;
  END TestTcp;

PROCEDURE TestRefused () =
  VAR c: TCP.Connector;  ep: IP.Endpoint;  conn: TCP.T;  raised := FALSE;  t0: Time.T;
  BEGIN
    TRY
      c  := TCP.NewConnector (IP.Endpoint {loop, IP.NullPort});
      ep := TCP.GetEndPoint (c);
      TCP.CloseConnector (c);
      t0 := Time.Now ();
      TRY
        conn := TCP.Connect (IP.Endpoint {loop, ep.port});
        TCP.Close (conn);
      EXCEPT
      | IP.Error (e) =>
          raised := TRUE;
          PutN ("5 refused ms=", Ms (Time.Now () - t0), " :" & Atoms (e) & "\n");
          Check (HasAtom (e, TCP.Refused), "5: the error list does not contain TCP.Refused");
      END;
      Check (raised, "5: connect to a closed connector succeeded");
    EXCEPT
    | IP.Error (e)   => Fail ("5 setup", e);
    | Thread.Alerted => Check (FALSE, "5: alerted");
    END;
  END TestRefused;

TYPE
  Acceptor = Thread.Closure OBJECT
    c       : TCP.Connector;
    alerted : BOOLEAN  := FALSE;
    got     : BOOLEAN  := FALSE;
    err     : BOOLEAN  := FALSE;
    elapsed : LONGREAL := 0.0D0;
    intact  : BOOLEAN  := FALSE;
  OVERRIDES
    apply := AcceptorApply;
  END;

PROCEDURE AcceptorApply (self: Acceptor): REFANY =
  VAR
    keep := Make (200);
    want := Sum (keep);
    t0   := Time.Now ();
    conn : TCP.T;
  BEGIN
    Announce ();
    TRY
      conn := TCP.Accept (self.c);
      self.got := TRUE;
      TCP.Close (conn);
    EXCEPT
    | Thread.Alerted => self.alerted := TRUE;
    | IP.Error       => self.err := TRUE;
    END;
    self.elapsed := Time.Now () - t0;
    self.intact  := (Sum (keep) = want);
    RETURN NIL;
  END AcceptorApply;

PROCEDURE TestAcceptAlert () =
  VAR c: TCP.Connector;  a := NEW (Acceptor);  th: Thread.T;
  BEGIN
    TRY
      c := TCP.NewConnector (IP.Endpoint {loop, IP.NullPort});
    EXCEPT
    | IP.Error (e) => Fail ("6 setup", e);  RETURN;
    END;
    a.c := c;
    started := 0;
    th := Thread.Fork (a);
    AwaitStarted (1);
    Thread.Alert (th);
    EVAL Thread.Join (th);
    PutN ("6 accept alerted ms=", Ms (a.elapsed), "\n");
    Check (a.alerted, "6: Accept was not ended by Alert");
    Check (a.elapsed < 3.0D0, "6: the alert was slow to be noticed");
    TCP.CloseConnector (c);
  END TestAcceptAlert;

(*------------------------------------------------------------------- UDP ---*)

PROCEDURE NewDatagram (): UDP.Datagram =
  VAR d: UDP.Datagram;
  BEGIN
    d.bytes := NEW (REF ARRAY OF CHAR, 512);
    d.len   := 512;
    RETURN d;
  END NewDatagram;

PROCEDURE Body (READONLY d: UDP.Datagram): TEXT =
  BEGIN
    RETURN Text.FromChars (SUBARRAY (d.bytes^, 0, d.len));
  END Body;

TYPE
  Receiver = Thread.Closure OBJECT
    u        : UDP.T;
    timeout  : LONGREAL;
    announce : BOOLEAN  := FALSE;
    got      : TEXT     := NIL;
    timedOut : BOOLEAN  := FALSE;
    alerted  : BOOLEAN  := FALSE;
    err      : BOOLEAN  := FALSE;
    elapsed  : LONGREAL := 0.0D0;
    intact   : BOOLEAN  := FALSE;
  OVERRIDES
    apply := ReceiverApply;
  END;

PROCEDURE ReceiverApply (self: Receiver): REFANY =
  VAR
    keep := Make (200);
    want := Sum (keep);
    t0   := Time.Now ();
    d    := NewDatagram ();
  BEGIN
    IF self.announce THEN Announce () END;
    TRY
      self.u.receive (d, self.timeout);
      self.got := Body (d);
    EXCEPT
    | UDP.Timeout    => self.timedOut := TRUE;
    | Thread.Alerted => self.alerted := TRUE;
    | IP.Error       => self.err := TRUE;
    END;
    self.elapsed := Time.Now () - t0;
    self.intact  := (Sum (keep) = want);
    RETURN NIL;
  END ReceiverApply;

PROCEDURE TestUdp () =
  VAR
    a, b  : UDP.T;
    d     := NewDatagram ();
    t0    : Time.T;
    sent  : INTEGER;
    r     : Receiver;
    th    : Thread.T;
    count := 0;
    timedOut := FALSE;
  BEGIN
    TRY
      a := NEW (UDP.T).init (PortA);
      b := NEW (UDP.T).init (PortB);

      (* 7 *)
      sent := a.sendText (IP.Endpoint {loop, PortB}, "ping");
      Check (sent = 4, "7: sendText did not send 4 bytes");
      b.receive (d, 2.0D0);
      Check (Text.Equal (Body (d), "ping"), "7: the datagram body is wrong");
      Check (d.other.port = PortA, "7: the sender's port is wrong");
      Check (SameAddr (d.other.addr, loop), "7: the sender's address is wrong");
      sent := b.sendText (d.other, "pong");
      d := NewDatagram ();
      a.receive (d, 2.0D0);
      Check (Text.Equal (Body (d), "pong"), "7: the reply body is wrong");
      Put ("7 ping pong ok\n");

      (* 8 *)
      d := NewDatagram ();
      t0 := Time.Now ();
      TRY
        a.receive (d, 0.3D0);
      EXCEPT
      | UDP.Timeout => timedOut := TRUE;
      END;
      PutN ("8 receive timeout ms=", Ms (Time.Now () - t0), "\n");
      Check (timedOut, "8: receive did not time out");
      Check (Time.Now () - t0 > 0.25D0 AND Time.Now () - t0 < 1.0D0, "8: the timeout was not about 0.3 s");

      (* 9 *)
      started := 0;
      r  := NEW (Receiver, u := a, timeout := -1.0D0, announce := TRUE);
      th := Thread.Fork (r);
      AwaitStarted (1);
      Thread.Alert (th);
      EVAL Thread.Join (th);
      PutN ("9 receive alerted ms=", Ms (r.elapsed), "\n");
      Check (r.alerted, "9: receive was not ended by Alert");
      Check (r.elapsed < 3.0D0, "9: the alert was slow to be noticed");
      Check (r.intact, "9: the receiver's list was damaged");

      (* 10 *)
      FOR i := 1 TO Datagrams DO
        sent := a.sendText (IP.Endpoint {loop, PortB}, "dg" & Text.FromChar (VAL (i, CHAR)));
      END;
      FOR i := 1 TO Datagrams DO
        d := NewDatagram ();
        b.receive (d, 2.0D0);
        IF d.len = 3 AND d.bytes[0] = 'd' AND d.bytes[1] = 'g' THEN INC (count) END;
      END;
      PutN ("10 burst received ", count, "\n");
      Check (count = Datagrams, "10: not every datagram arrived");

      a.close ();
      b.close ();
    EXCEPT
    | UDP.Timeout    => Check (FALSE, "UDP test: unexpected timeout");
    | Thread.Alerted => Check (FALSE, "UDP test: alerted");
    | IP.Error (e)   => Fail ("UDP test", e);
    END;
  END TestUdp;

(*------------------------------------------- collections while both block ---*)

PROCEDURE TestBlocked () =
  VAR
    c    : TCP.Connector;
    ep   : IP.Endpoint;
    u, v : UDP.T;
    acc  := NEW (Acceptor);
    rcv  : Receiver;
    tha, thr : Thread.T;
    conn : TCP.T;
    sent : INTEGER;
  BEGIN
    TRY
      c  := TCP.NewConnector (IP.Endpoint {loop, IP.NullPort});
      ep := TCP.GetEndPoint (c);
      u  := NEW (UDP.T).init (PortA);
      v  := NEW (UDP.T).init (PortB);
    EXCEPT
    | IP.Error (e) => Fail ("11 setup", e);  RETURN;
    END;

    started := 0;
    acc.c := c;
    rcv   := NEW (Receiver, u := u, timeout := 10.0D0, announce := TRUE);
    tha   := Thread.Fork (acc);
    thr   := Thread.Fork (rcv);
    AwaitStarted (2);

    FOR i := 1 TO Rounds DO Collect ("11") END;

    TRY
      conn := TCP.Connect (IP.Endpoint {loop, ep.port});
      TCP.Close (conn);
      sent := v.sendText (IP.Endpoint {loop, PortA}, "wake");
    EXCEPT
    | IP.Error (e)   => Fail ("11 wake", e);
    | Thread.Alerted => Check (FALSE, "11: alerted");
    END;

    EVAL Thread.Join (tha);
    EVAL Thread.Join (thr);
    PutN ("11 acceptor ms=", Ms (acc.elapsed), "");
    PutN ("  receiver ms=", Ms (rcv.elapsed), "\n");
    Check (acc.got, "11: Accept did not return the connection");
    Check (acc.intact, "11: the acceptor's list was damaged");
    Check (rcv.got # NIL AND Text.Equal (rcv.got, "wake"), "11: the receiver did not get the datagram");
    Check (rcv.intact, "11: the receiver's list was damaged");
    TCP.CloseConnector (c);
    TRY u.close (); v.close () EXCEPT IP.Error => END;
  END TestBlocked;

BEGIN
  TestTcp ();
  TestRefused ();
  TestAcceptAlert ();
  TestUdp ();
  TestBlocked ();

  IF fails = 0 THEN
    Put ("mainMS22 END\n");
  ELSE
    PutN ("mainMS22 FAILED, failures: ", fails, "\n");
    <*ASSERT FALSE*>
  END;
END Main.
