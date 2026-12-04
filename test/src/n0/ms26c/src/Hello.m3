(* ms26c: do the 64-bit range checks reject bad values, as well as accept
   good ones?  (ms26b covers only the accepting side.)

   Each scenario is one assignment into a subrange, run by Try.Call (try.s).
   A runtime fault does not return through the generated fault stub, which
   assumes ReportFault never returns; RTHooks.m3 here calls Try.Unwind, which
   abandons the scenario and makes Try.Call return 1.  So a scenario that must
   fault is expected to give 1, one that must not to give 0 and, for the
   accepting ones, to read the value back unchanged.

   A group prints Tn:Y when every scenario behaved, else Tn:N followed by
   "!" and the number of each scenario that did not (Sn in this file).

     T1 below Pos  T2 above Pos  T3 inside Pos
     T4 outside Sym  T5 inside Sym
     T6 INTEGER subrange, outside  T7 INTEGER subrange, inside (32-bit control) *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot, Try;

TYPE
  Fn = PROCEDURE ();
  Pos = [0L .. 5000000000L];
  Sym = [-5000000000L .. 5000000000L];
  Pct = [0 .. 100];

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

PROCEDURE Report (n: INTEGER;  ok: BOOLEAN) =
  BEGIN
    Ch ('T');  PutInt (n);  Ch (':');
    IF ok THEN Ch ('Y') ELSE Ch ('N') END;
    Ch ('\n');
  END Report;


VAR bad := 0;     (* number of a scenario whose value read back wrong *)

PROCEDURE S1 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := -1L;  p := v;
  END S1;

PROCEDURE S2 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := -2147483648L;  p := v;
  END S2;

PROCEDURE S3 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := -3000000000L;  p := v;
  END S3;

PROCEDURE S4 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := -4294967296L;  p := v;
  END S4;

PROCEDURE S5 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := -9000000000L;  p := v;
  END S5;

PROCEDURE S6 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := (-9223372036854775807L - 1L);  p := v;
  END S6;

PROCEDURE S7 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 5000000001L;  p := v;
  END S7;

PROCEDURE S8 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 6000000000L;  p := v;
  END S8;

PROCEDURE S9 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 9000000000L;  p := v;
  END S9;

PROCEDURE S10 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 1099511627776L;  p := v;
  END S10;

PROCEDURE S11 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 9223372036854775807L;  p := v;
  END S11;

PROCEDURE S12 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 0L;  p := v;  IF p # v THEN bad := 12 END;
  END S12;

PROCEDURE S13 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 1L;  p := v;  IF p # v THEN bad := 13 END;
  END S13;

PROCEDURE S14 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 2147483647L;  p := v;  IF p # v THEN bad := 14 END;
  END S14;

PROCEDURE S15 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 2147483648L;  p := v;  IF p # v THEN bad := 15 END;
  END S15;

PROCEDURE S16 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 3000000000L;  p := v;  IF p # v THEN bad := 16 END;
  END S16;

PROCEDURE S17 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 4294967295L;  p := v;  IF p # v THEN bad := 17 END;
  END S17;

PROCEDURE S18 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 4294967296L;  p := v;  IF p # v THEN bad := 18 END;
  END S18;

PROCEDURE S19 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 4999999999L;  p := v;  IF p # v THEN bad := 19 END;
  END S19;

PROCEDURE S20 () =
  VAR p: Pos;  v: LONGINT;
  BEGIN
    v := 5000000000L;  p := v;  IF p # v THEN bad := 20 END;
  END S20;

PROCEDURE S21 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := 5000000001L;  q := v;
  END S21;

PROCEDURE S22 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := -5000000001L;  q := v;
  END S22;

PROCEDURE S23 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := -9000000000L;  q := v;
  END S23;

PROCEDURE S24 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := 9000000000L;  q := v;
  END S24;

PROCEDURE S25 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := 1099511627776L;  q := v;
  END S25;

PROCEDURE S26 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := -1099511627776L;  q := v;
  END S26;

PROCEDURE S27 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := -5000000000L;  q := v;  IF q # v THEN bad := 27 END;
  END S27;

PROCEDURE S28 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := -4999999999L;  q := v;  IF q # v THEN bad := 28 END;
  END S28;

PROCEDURE S29 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := -4294967296L;  q := v;  IF q # v THEN bad := 29 END;
  END S29;

PROCEDURE S30 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := -2147483649L;  q := v;  IF q # v THEN bad := 30 END;
  END S30;

PROCEDURE S31 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := -2147483648L;  q := v;  IF q # v THEN bad := 31 END;
  END S31;

PROCEDURE S32 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := -1L;  q := v;  IF q # v THEN bad := 32 END;
  END S32;

PROCEDURE S33 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := 0L;  q := v;  IF q # v THEN bad := 33 END;
  END S33;

PROCEDURE S34 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := 2147483648L;  q := v;  IF q # v THEN bad := 34 END;
  END S34;

PROCEDURE S35 () =
  VAR q: Sym;  v: LONGINT;
  BEGIN
    v := 5000000000L;  q := v;  IF q # v THEN bad := 35 END;
  END S35;

PROCEDURE S36 () =
  VAR c: Pct;  v: INTEGER;
  BEGIN
    v := -1;  c := v;
  END S36;

PROCEDURE S37 () =
  VAR c: Pct;  v: INTEGER;
  BEGIN
    v := 101;  c := v;
  END S37;

PROCEDURE S38 () =
  VAR c: Pct;  v: INTEGER;
  BEGIN
    v := 2147483647;  c := v;
  END S38;

PROCEDURE S39 () =
  VAR c: Pct;  v: INTEGER;
  BEGIN
    v := 0;  c := v;  IF c # v THEN bad := 39 END;
  END S39;

PROCEDURE S40 () =
  VAR c: Pct;  v: INTEGER;
  BEGIN
    v := 50;  c := v;  IF c # v THEN bad := 40 END;
  END S40;

PROCEDURE S41 () =
  VAR c: Pct;  v: INTEGER;
  BEGIN
    v := 100;  c := v;  IF c # v THEN bad := 41 END;
  END S41;

PROCEDURE Run (READONLY ids: ARRAY OF Fn;  first: INTEGER;  fault: BOOLEAN): BOOLEAN =
  VAR ok := TRUE;  r: INTEGER;
  BEGIN
    FOR i := 0 TO LAST (ids) DO
      bad := 0;
      r := Try.Call (ids[i]);
      IF (r = 1) # fault OR bad # 0 THEN
        ok := FALSE;
        Ch ('!');  PutInt (first + i);  Ch (' ');
      END;
    END;
    RETURN ok;
  END Run;

PROCEDURE G1 (): BOOLEAN =
  VAR a := ARRAY [0..5] OF Fn {S1, S2, S3, S4, S5, S6};
  BEGIN
    RETURN Run (a, 1, TRUE);
  END G1;

PROCEDURE G2 (): BOOLEAN =
  VAR a := ARRAY [0..4] OF Fn {S7, S8, S9, S10, S11};
  BEGIN
    RETURN Run (a, 7, TRUE);
  END G2;

PROCEDURE G3 (): BOOLEAN =
  VAR a := ARRAY [0..8] OF Fn {S12, S13, S14, S15, S16, S17, S18, S19, S20};
  BEGIN
    RETURN Run (a, 12, FALSE);
  END G3;

PROCEDURE G4 (): BOOLEAN =
  VAR a := ARRAY [0..5] OF Fn {S21, S22, S23, S24, S25, S26};
  BEGIN
    RETURN Run (a, 21, TRUE);
  END G4;

PROCEDURE G5 (): BOOLEAN =
  VAR a := ARRAY [0..8] OF Fn {S27, S28, S29, S30, S31, S32, S33, S34, S35};
  BEGIN
    RETURN Run (a, 27, FALSE);
  END G5;

PROCEDURE G6 (): BOOLEAN =
  VAR a := ARRAY [0..2] OF Fn {S36, S37, S38};
  BEGIN
    RETURN Run (a, 36, TRUE);
  END G6;

PROCEDURE G7 (): BOOLEAN =
  VAR a := ARRAY [0..2] OF Fn {S39, S40, S41};
  BEGIN
    RETURN Run (a, 39, FALSE);
  END G7;

BEGIN
  Report (1, G1 ());
  Report (2, G2 ());
  Report (3, G3 ());
  Report (4, G4 ());
  Report (5, G5 ());
  Report (6, G6 ());
  Report (7, G7 ());
  Ch ('D');  Ch ('O');  Ch ('N');  Ch ('E');  Ch ('\n');
END Hello.
