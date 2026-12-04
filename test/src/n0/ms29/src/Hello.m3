(* ms29: floating point (x87) in the m3x86 generator.

   ms24 T10 was the only float test: one multiply, a compare, TRUNC and
   FLOOR on LONGREAL.  This image covers the rest of what m3x86 does with
   REAL and LONGREAL, and a little EXTENDED (the language lets it be as wide
   as LONGREAL; on this target it is whatever Target says, and the checks
   hold either way).  Every value is exactly representable and every
   intermediate is exact, so no result depends on rounding order, except the
   places that are about rounding itself (T7 and the RoundChk calls in T8),
   whose expected values are the IEEE round-to-nearest-even results.

   Oracles, none of them computed by the code under test:
     - compare matrices: the tables rv and dv are ascending (the generator
       sorted and checked them); "a OP b" is expected to equal the same
       compare of the two table indexes, which are INTEGERs;
     - expression trees: exact rational arithmetic on the host;
     - conversions: the host's correctly rounded int-to-float, and for REAL
       the host's IEEE single rounding.

   Output: "Tn:Y", or "Tn:N f<form> i<i> j<j> o<op>" naming the first failing
   form (see forms.txt), two indexes and the operator
   (0 < 1 <= 2 > 3 >= 4 = 5 #).  After DONE one informational line "I:NAN"
   reports what the generator does for unordered (NaN) compares.  That line
   is not checked: Modula-3 does not say what a NaN compare yields, and the
   code m3x86 emits is FCOM, FNSTSW, SAHF then an unsigned condition, which
   treats "unordered" like "equal" or "below" depending on the condition.

   Groups (forms.txt names each form):
     T1  forms   1-28  REAL: expression trees (depth up to 10)
     T2  forms  29-56  LONGREAL: the same trees
     T3  forms  57-68  REAL compare matrix: parameters, globals, fields, elements
     T4  forms  69-108 REAL compare against constants on either side
     T5  forms 109-120 LONGREAL compare matrix: parameters, globals, fields, elements
     T6  forms 121-156 LONGREAL compare against constants on either side
     T7  forms 157-214 conversions: INTEGER, LONGINT, REAL, LONGREAL
     T8  forms 215-222 TRUNC FLOOR CEILING ROUND, and the FPU state afterwards
     T9  forms 223-241 calls: arguments, results, VAR, open arrays, nested, live x87 stack
     T10 forms 242-257 MAX MIN ABS and negate, REAL and LONGREAL
     T11 forms 258-262 loops, accumulation, negative zero
     T12 forms 263-263 EXTENDED, a few operations *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot, RT0, RTException;

CONST
  ND = 18;
  NR = 16;

TYPE
  RecD = RECORD pad: INTEGER;  x, y: LONGREAL END;
  RecR = RECORD pad: INTEGER;  x, y: REAL END;
  PRD  = UNTRACED REF RecD;
  PRR  = UNTRACED REF RecR;
  FnD  = PROCEDURE (x: LONGREAL): LONGREAL;
  Rec3 = RECORD a, b, c: LONGREAL END;

VAR
  dv, adv, ndv: ARRAY [0 .. ND - 1] OF LONGREAL;
  rv, arv, nrv: ARRAY [0 .. NR - 1] OF REAL;
  gD1, gD2: LONGREAL;  sD: LONGREAL;  sR: REAL;
  gR1, gR2: REAL;
  recD: RecD;  recR: RecR;
  prD: PRD;  prR: PRR;
  vD0, vD1, vD2, vD3, vD4, vD5, vD6, vD7: LONGREAL;
  vR0, vR1, vR2, vR3, vR4, vR5, vR6, vR7: REAL;
  dr0, dr1, dr2, dr3, dr4, dr5, dr6, dr7, dr8, dr9, dr10, dr11, dr12, dr13,
    dr14, dr15: LONGREAL;
  swA, swB: LONGREAL;
  arrD: ARRAY [0 .. 9] OF LONGREAL;
  arrR: ARRAY [0 .. 9] OF REAL;
  r3, r3b: Rec3;
  ok: BOOLEAN;
  badForm, badI, badJ, badOp: INTEGER;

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
    ok := TRUE;
  END Begin;

PROCEDURE Bad (form, i, j, op: INTEGER) =
  BEGIN
    IF ok THEN badForm := form;  badI := i;  badJ := j;  badOp := op END;
    ok := FALSE;
  END Bad;

PROCEDURE Finish () =
  BEGIN
    IF ok THEN
      Ch ('Y');
    ELSE
      Ch ('N');
      Ch (' ');  Ch ('f');  PutInt (badForm);
      Ch (' ');  Ch ('i');  PutInt (badI);
      Ch (' ');  Ch ('j');  PutInt (badJ);
      Ch (' ');  Ch ('o');  PutInt (badOp);
    END;
    Ch ('\n');
  END Finish;

PROCEDURE Backstop (<*UNUSED*> VAR a: RT0.RaiseActivation;
                    <*UNUSED*> raises: BOOLEAN) =
  BEGIN
    Ch ('\n');  Ch ('B');  Ch ('\n');
    Boot.Exit (1);
  END Backstop;

PROCEDURE Exp (i, j, op: INTEGER): BOOLEAN =
  (* the same compare, on the table indexes *)
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := i < j
    | 1 => r := i <= j
    | 2 => r := i > j
    | 3 => r := i >= j
    | 4 => r := i = j
    | 5 => r := i # j
    ELSE r := FALSE
    END;
    RETURN r;
  END Exp;

PROCEDURE P2D (k: INTEGER): LONGREAL =
  VAR x := 1.0D0;
  BEGIN
    IF k >= 0 THEN
      FOR i := 1 TO k DO x := x * 2.0D0 END;
    ELSE
      FOR i := 1 TO -k DO x := x / 2.0D0 END;
    END;
    RETURN x;
  END P2D;

PROCEDURE P2R (k: INTEGER): REAL =
  VAR x := 1.0;
  BEGIN
    IF k >= 0 THEN
      FOR i := 1 TO k DO x := x * 2.0 END;
    ELSE
      FOR i := 1 TO -k DO x := x / 2.0 END;
    END;
    RETURN x;
  END P2R;

PROCEDURE I2D (i: INTEGER): LONGREAL = BEGIN RETURN FLOAT (i, LONGREAL) END I2D;
PROCEDURE I2R (i: INTEGER): REAL = BEGIN RETURN FLOAT (i, REAL) END I2R;
PROCEDURE L2D (l: LONGINT): LONGREAL = BEGIN RETURN FLOAT (l, LONGREAL) END L2D;
PROCEDURE L2R (l: LONGINT): REAL = BEGIN RETURN FLOAT (l, REAL) END L2R;
PROCEDURE R2D (r: REAL): LONGREAL = BEGIN RETURN FLOAT (r, LONGREAL) END R2D;
PROCEDURE D2R (d: LONGREAL): REAL = BEGIN RETURN FLOAT (d, REAL) END D2R;

PROCEDURE TruncD (x: LONGREAL): INTEGER = BEGIN RETURN TRUNC (x) END TruncD;
PROCEDURE FloorD (x: LONGREAL): INTEGER = BEGIN RETURN FLOOR (x) END FloorD;
PROCEDURE CeilD (x: LONGREAL): INTEGER = BEGIN RETURN CEILING (x) END CeilD;
PROCEDURE RoundD (x: LONGREAL): INTEGER = BEGIN RETURN ROUND (x) END RoundD;
PROCEDURE TruncR (x: REAL): INTEGER = BEGIN RETURN TRUNC (x) END TruncR;
PROCEDURE FloorR (x: REAL): INTEGER = BEGIN RETURN FLOOR (x) END FloorR;
PROCEDURE CeilR (x: REAL): INTEGER = BEGIN RETURN CEILING (x) END CeilR;
PROCEDURE RoundR (x: REAL): INTEGER = BEGIN RETURN ROUND (x) END RoundR;

PROCEDURE RoundChk (): INTEGER =
  (* 0 if the FPU is still in round-to-nearest, extended precision *)
  VAR a := 1.0D0;  b := 3.0D0;  t, p: LONGREAL;  s := 1.0;  u := 3.0;  q: REAL;
  BEGIN
    t := a / b;
    p := t * b;   (* stored: rounds the 64-bit-mantissa product to 53 bits *)
    IF p # 1.0D0 THEN RETURN 1 END;
    q := s / u;
    IF q # 0.33333334 THEN RETURN 2 END;
    RETURN 0;
  END RoundChk;

PROCEDURE MixA (a: INTEGER; x: LONGREAL; b: INTEGER; y: REAL; z: LONGREAL): LONGREAL =
  BEGIN
    RETURN FLOAT (a, LONGREAL) * x + FLOAT (b, LONGREAL) * FLOAT (y, LONGREAL) - z;
  END MixA;

PROCEDURE Fact (n: INTEGER): LONGREAL =
  BEGIN
    IF n <= 1 THEN RETURN 1.0D0 END;
    RETURN FLOAT (n, LONGREAL) * Fact (n - 1);
  END Fact;

PROCEDURE FibR (n: INTEGER): REAL =
  BEGIN
    IF n < 2 THEN RETURN FLOAT (n, REAL) END;
    RETURN FibR (n - 1) + FibR (n - 2);
  END FibR;

PROCEDURE Swap (VAR a, b: LONGREAL) =
  VAR t := a;
  BEGIN
    a := b;  b := t;
  END Swap;

PROCEDURE SumA (READONLY a: ARRAY OF LONGREAL): LONGREAL =
  VAR s := 0.0D0;
  BEGIN
    FOR i := FIRST (a) TO LAST (a) DO s := s + a[i] END;
    RETURN s;
  END SumA;

PROCEDURE ScaleR (VAR a: ARRAY OF REAL; k: REAL) =
  BEGIN
    FOR i := FIRST (a) TO LAST (a) DO a[i] := a[i] * k END;
  END ScaleR;

PROCEDURE Dbl (x: LONGREAL): LONGREAL = BEGIN RETURN x * 2.0D0 END Dbl;
PROCEDURE Apply (f: FnD; x: LONGREAL): LONGREAL = BEGIN RETURN f (x) + 1.0D0 END Apply;

PROCEDURE Outer (x: LONGREAL): LONGREAL =
  VAR k := x;
  PROCEDURE Inner (y: LONGREAL): LONGREAL = BEGIN RETURN y * k END Inner;
  BEGIN
    RETURN Inner (3.0D0) + Inner (k);
  END Outer;

PROCEDURE Sq1 (v: LONGREAL): LONGREAL = BEGIN RETURN v * v - 1.0D0 END Sq1;

PROCEDURE InExpr (x, y, z, q: LONGREAL): LONGREAL =
  (* calls while the x87 stack holds live values *)
  BEGIN
    RETURN x + Sq1 (y) * (z + Sq1 (q));
  END InExpr;

PROCEDURE Sum3 (r: Rec3): LONGREAL = BEGIN RETURN r.a + r.b * r.c END Sum3;

PROCEDURE Sign (x, y: LONGREAL): INTEGER =
  BEGIN
    IF x < y THEN RETURN -1 ELSIF x > y THEN RETURN 1 ELSE RETURN 0 END;
  END Sign;

PROCEDURE Doubling (): INTEGER =
  VAR x := 1.0D0;  n := 0;
  BEGIN
    WHILE x < 100.0D0 DO x := x * 2.0D0;  INC (n) END;
    RETURN n;
  END Doubling;

PROCEDURE SumTo (n: INTEGER): LONGREAL =
  VAR s := 0.0D0;
  BEGIN
    FOR i := 1 TO n DO s := s + FLOAT (i, LONGREAL) END;
    RETURN s;
  END SumTo;

PROCEDURE Halving (): INTEGER =
  VAR x := 1.0;  n := 0;
  BEGIN
    REPEAT x := x / 2.0;  INC (n) UNTIL x <= 0.001;
    RETURN n;
  END Halving;

PROCEDURE Climb (): INTEGER =
  VAR x := 0.0D0;  n := 0;
  BEGIN
    LOOP
      x := x + 0.5D0;  INC (n);
      IF x >= 10.0D0 THEN EXIT END;
    END;
    RETURN n;
  END Climb;

PROCEDURE NegZero (): INTEGER =
  (* -0.0 equals 0.0 and is not less than it: 0 if so *)
  VAR x := 0.0D0;  y: LONGREAL;  r := 0;
  BEGIN
    y := -x;
    IF NOT (x = y) THEN r := r + 1 END;
    IF x < y THEN r := r + 2 END;
    IF y > x THEN r := r + 4 END;
    IF NOT (x <= y) THEN r := r + 8 END;
    IF NOT (x >= y) THEN r := r + 16 END;
    IF x # y THEN r := r + 32 END;
    RETURN r;
  END NegZero;

PROCEDURE ExtT (): INTEGER =
  VAR a := 1.5X0;  b := 2.25X0;  c: EXTENDED;  r := 0;  big: LONGINT;
  BEGIN
    c := a * b;
    IF c # 3.375X0 THEN r := r + 1 END;
    IF NOT (a < b) THEN r := r + 2 END;
    c := FLOAT (7, EXTENDED) / 2.0X0;
    IF c # 3.5X0 THEN r := r + 4 END;
    IF TRUNC (c) # 3 THEN r := r + 8 END;
    IF FLOOR (-c) # -4 THEN r := r + 16 END;
    IF FLOAT (a, LONGREAL) # 1.5D0 THEN r := r + 32 END;
    IF FLOAT (1.25D0, EXTENDED) # 1.25X0 THEN r := r + 64 END;
    IF FLOAT (4294967296L, EXTENDED) # 4294967296.0X0 THEN r := r + 128 END;
    big := 4294967296L;
    IF FLOAT (big, EXTENDED) # 4294967296.0X0 THEN r := r + 1024 END;
    IF FLOAT (4294967297L, LONGREAL) # 4294967297.0D0 THEN r := r + 2048 END;
    IF FLOAT (-4294967297L, EXTENDED) # -4294967297.0X0 THEN r := r + 4096 END;
    IF MAX (a, b) # b THEN r := r + 256 END;
    IF ABS (-a) # a THEN r := r + 512 END;
    RETURN r;
  END ExtT;

PROCEDURE Init () =
  BEGIN
    dv[0] := -P2D (60);
    dv[1] := -P2D (40);
    dv[2] := -3.5D0;
    dv[3] := -(1.0D0 + P2D (-52));
    dv[4] := -1.0D0;
    dv[5] := -0.5D0;
    dv[6] := -P2D (-52);
    dv[7] := 0.0D0;
    dv[8] := P2D (-52);
    dv[9] := 0.5D0;
    dv[10] := 1.0D0;
    dv[11] := (1.0D0 + P2D (-52));
    dv[12] := 3.5D0;
    dv[13] := 2147483648.0D0;
    dv[14] := 4294967297.0D0;
    dv[15] := P2D (53);
    dv[16] := (P2D (53) + 2.0D0);
    dv[17] := P2D (60);
    adv[0] := P2D (60);
    ndv[0] := P2D (60);
    adv[1] := P2D (40);
    ndv[1] := P2D (40);
    adv[2] := 3.5D0;
    ndv[2] := 3.5D0;
    adv[3] := (1.0D0 + P2D (-52));
    ndv[3] := (1.0D0 + P2D (-52));
    adv[4] := 1.0D0;
    ndv[4] := 1.0D0;
    adv[5] := 0.5D0;
    ndv[5] := 0.5D0;
    adv[6] := P2D (-52);
    ndv[6] := P2D (-52);
    adv[7] := 0.0D0;
    ndv[7] := 0.0D0;
    adv[8] := P2D (-52);
    ndv[8] := -(P2D (-52));
    adv[9] := 0.5D0;
    ndv[9] := -(0.5D0);
    adv[10] := 1.0D0;
    ndv[10] := -(1.0D0);
    adv[11] := (1.0D0 + P2D (-52));
    ndv[11] := -((1.0D0 + P2D (-52)));
    adv[12] := 3.5D0;
    ndv[12] := -(3.5D0);
    adv[13] := 2147483648.0D0;
    ndv[13] := -(2147483648.0D0);
    adv[14] := 4294967297.0D0;
    ndv[14] := -(4294967297.0D0);
    adv[15] := P2D (53);
    ndv[15] := -(P2D (53));
    adv[16] := (P2D (53) + 2.0D0);
    ndv[16] := -((P2D (53) + 2.0D0));
    adv[17] := P2D (60);
    ndv[17] := -(P2D (60));
    rv[0] := -P2R (100);
    rv[1] := -16777216.0;
    rv[2] := -3.5;
    rv[3] := -(1.0 + P2R (-23));
    rv[4] := -1.0;
    rv[5] := -0.5;
    rv[6] := -P2R (-23);
    rv[7] := 0.0;
    rv[8] := P2R (-23);
    rv[9] := 0.5;
    rv[10] := 1.0;
    rv[11] := (1.0 + P2R (-23));
    rv[12] := 3.5;
    rv[13] := 16777216.0;
    rv[14] := 16777218.0;
    rv[15] := P2R (100);
    arv[0] := P2R (100);
    nrv[0] := P2R (100);
    arv[1] := 16777216.0;
    nrv[1] := 16777216.0;
    arv[2] := 3.5;
    nrv[2] := 3.5;
    arv[3] := (1.0 + P2R (-23));
    nrv[3] := (1.0 + P2R (-23));
    arv[4] := 1.0;
    nrv[4] := 1.0;
    arv[5] := 0.5;
    nrv[5] := 0.5;
    arv[6] := P2R (-23);
    nrv[6] := P2R (-23);
    arv[7] := 0.0;
    nrv[7] := 0.0;
    arv[8] := P2R (-23);
    nrv[8] := -(P2R (-23));
    arv[9] := 0.5;
    nrv[9] := -(0.5);
    arv[10] := 1.0;
    nrv[10] := -(1.0);
    arv[11] := (1.0 + P2R (-23));
    nrv[11] := -((1.0 + P2R (-23)));
    arv[12] := 3.5;
    nrv[12] := -(3.5);
    arv[13] := 16777216.0;
    nrv[13] := -(16777216.0);
    arv[14] := 16777218.0;
    nrv[14] := -(16777218.0);
    arv[15] := P2R (100);
    nrv[15] := -(P2R (100));
    vD0 := 3.0D0;
    vR0 := 3.0;
    vD1 := (-2.0D0);
    vR1 := (-2.0);
    vD2 := 0.5D0;
    vR2 := 0.5;
    vD3 := 7.0D0;
    vR3 := 7.0;
    vD4 := 1.0D0;
    vR4 := 1.0;
    vD5 := (-0.25D0);
    vR5 := (-0.25);
    vD6 := 4.0D0;
    vR6 := 4.0;
    vD7 := 1.5D0;
    vR7 := 1.5;
    dr0 := -P2D (100);
    dr1 := -16777216.0D0;
    dr2 := -3.5D0;
    dr3 := -(1.0D0 + P2D (-23));
    dr4 := -1.0D0;
    dr5 := -0.5D0;
    dr6 := -P2D (-23);
    dr7 := 0.0D0;
    dr8 := P2D (-23);
    dr9 := 0.5D0;
    dr10 := 1.0D0;
    dr11 := (1.0D0 + P2D (-23));
    dr12 := 3.5D0;
    dr13 := 16777216.0D0;
    dr14 := 16777218.0D0;
    dr15 := P2D (100);
    prD := LOOPHOLE (ADR (recD), PRD);
    prR := LOOPHOLE (ADR (recR), PRR);
  END Init;

PROCEDURE VPD (a, b: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < b
    | 1 => r := a <= b
    | 2 => r := a > b
    | 3 => r := a >= b
    | 4 => r := a = b
    | 5 => r := a # b
    ELSE r := FALSE
    END;
    RETURN r;
  END VPD;

PROCEDURE BPD (a, b: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < b THEN RETURN TRUE END
    | 1 => IF a <= b THEN RETURN TRUE END
    | 2 => IF a > b THEN RETURN TRUE END
    | 3 => IF a >= b THEN RETURN TRUE END
    | 4 => IF a = b THEN RETURN TRUE END
    | 5 => IF a # b THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BPD;

PROCEDURE VGD (op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := gD1 < gD2
    | 1 => r := gD1 <= gD2
    | 2 => r := gD1 > gD2
    | 3 => r := gD1 >= gD2
    | 4 => r := gD1 = gD2
    | 5 => r := gD1 # gD2
    ELSE r := FALSE
    END;
    RETURN r;
  END VGD;

PROCEDURE BGD (op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF gD1 < gD2 THEN RETURN TRUE END
    | 1 => IF gD1 <= gD2 THEN RETURN TRUE END
    | 2 => IF gD1 > gD2 THEN RETURN TRUE END
    | 3 => IF gD1 >= gD2 THEN RETURN TRUE END
    | 4 => IF gD1 = gD2 THEN RETURN TRUE END
    | 5 => IF gD1 # gD2 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BGD;

PROCEDURE VRD (p: PRD; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := p.x < p.y
    | 1 => r := p.x <= p.y
    | 2 => r := p.x > p.y
    | 3 => r := p.x >= p.y
    | 4 => r := p.x = p.y
    | 5 => r := p.x # p.y
    ELSE r := FALSE
    END;
    RETURN r;
  END VRD;

PROCEDURE BRD (p: PRD; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF p.x < p.y THEN RETURN TRUE END
    | 1 => IF p.x <= p.y THEN RETURN TRUE END
    | 2 => IF p.x > p.y THEN RETURN TRUE END
    | 3 => IF p.x >= p.y THEN RETURN TRUE END
    | 4 => IF p.x = p.y THEN RETURN TRUE END
    | 5 => IF p.x # p.y THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BRD;

PROCEDURE VIxD (i, j: INTEGER; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := dv[i] < dv[j]
    | 1 => r := dv[i] <= dv[j]
    | 2 => r := dv[i] > dv[j]
    | 3 => r := dv[i] >= dv[j]
    | 4 => r := dv[i] = dv[j]
    | 5 => r := dv[i] # dv[j]
    ELSE r := FALSE
    END;
    RETURN r;
  END VIxD;

PROCEDURE BIxD (i, j: INTEGER; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF dv[i] < dv[j] THEN RETURN TRUE END
    | 1 => IF dv[i] <= dv[j] THEN RETURN TRUE END
    | 2 => IF dv[i] > dv[j] THEN RETURN TRUE END
    | 3 => IF dv[i] >= dv[j] THEN RETURN TRUE END
    | 4 => IF dv[i] = dv[j] THEN RETURN TRUE END
    | 5 => IF dv[i] # dv[j] THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BIxD;

PROCEDURE VPAD (a: LONGREAL; j: INTEGER; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < dv[j]
    | 1 => r := a <= dv[j]
    | 2 => r := a > dv[j]
    | 3 => r := a >= dv[j]
    | 4 => r := a = dv[j]
    | 5 => r := a # dv[j]
    ELSE r := FALSE
    END;
    RETURN r;
  END VPAD;

PROCEDURE BPAD (a: LONGREAL; j: INTEGER; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < dv[j] THEN RETURN TRUE END
    | 1 => IF a <= dv[j] THEN RETURN TRUE END
    | 2 => IF a > dv[j] THEN RETURN TRUE END
    | 3 => IF a >= dv[j] THEN RETURN TRUE END
    | 4 => IF a = dv[j] THEN RETURN TRUE END
    | 5 => IF a # dv[j] THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BPAD;

PROCEDURE VAPD (i: INTEGER; b: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := dv[i] < b
    | 1 => r := dv[i] <= b
    | 2 => r := dv[i] > b
    | 3 => r := dv[i] >= b
    | 4 => r := dv[i] = b
    | 5 => r := dv[i] # b
    ELSE r := FALSE
    END;
    RETURN r;
  END VAPD;

PROCEDURE BAPD (i: INTEGER; b: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF dv[i] < b THEN RETURN TRUE END
    | 1 => IF dv[i] <= b THEN RETURN TRUE END
    | 2 => IF dv[i] > b THEN RETURN TRUE END
    | 3 => IF dv[i] >= b THEN RETURN TRUE END
    | 4 => IF dv[i] = b THEN RETURN TRUE END
    | 5 => IF dv[i] # b THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BAPD;

PROCEDURE VSR2D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-3.5D0)
    | 1 => r := a <= (-3.5D0)
    | 2 => r := a > (-3.5D0)
    | 3 => r := a >= (-3.5D0)
    | 4 => r := a = (-3.5D0)
    | 5 => r := a # (-3.5D0)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR2D;

PROCEDURE BSR2D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-3.5D0) THEN RETURN TRUE END
    | 1 => IF a <= (-3.5D0) THEN RETURN TRUE END
    | 2 => IF a > (-3.5D0) THEN RETURN TRUE END
    | 3 => IF a >= (-3.5D0) THEN RETURN TRUE END
    | 4 => IF a = (-3.5D0) THEN RETURN TRUE END
    | 5 => IF a # (-3.5D0) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR2D;

PROCEDURE VSL2D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-3.5D0) < a
    | 1 => r := (-3.5D0) <= a
    | 2 => r := (-3.5D0) > a
    | 3 => r := (-3.5D0) >= a
    | 4 => r := (-3.5D0) = a
    | 5 => r := (-3.5D0) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL2D;

PROCEDURE BSL2D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-3.5D0) < a THEN RETURN TRUE END
    | 1 => IF (-3.5D0) <= a THEN RETURN TRUE END
    | 2 => IF (-3.5D0) > a THEN RETURN TRUE END
    | 3 => IF (-3.5D0) >= a THEN RETURN TRUE END
    | 4 => IF (-3.5D0) = a THEN RETURN TRUE END
    | 5 => IF (-3.5D0) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL2D;

PROCEDURE VSR4D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-1.0D0)
    | 1 => r := a <= (-1.0D0)
    | 2 => r := a > (-1.0D0)
    | 3 => r := a >= (-1.0D0)
    | 4 => r := a = (-1.0D0)
    | 5 => r := a # (-1.0D0)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR4D;

PROCEDURE BSR4D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-1.0D0) THEN RETURN TRUE END
    | 1 => IF a <= (-1.0D0) THEN RETURN TRUE END
    | 2 => IF a > (-1.0D0) THEN RETURN TRUE END
    | 3 => IF a >= (-1.0D0) THEN RETURN TRUE END
    | 4 => IF a = (-1.0D0) THEN RETURN TRUE END
    | 5 => IF a # (-1.0D0) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR4D;

PROCEDURE VSL4D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-1.0D0) < a
    | 1 => r := (-1.0D0) <= a
    | 2 => r := (-1.0D0) > a
    | 3 => r := (-1.0D0) >= a
    | 4 => r := (-1.0D0) = a
    | 5 => r := (-1.0D0) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL4D;

PROCEDURE BSL4D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-1.0D0) < a THEN RETURN TRUE END
    | 1 => IF (-1.0D0) <= a THEN RETURN TRUE END
    | 2 => IF (-1.0D0) > a THEN RETURN TRUE END
    | 3 => IF (-1.0D0) >= a THEN RETURN TRUE END
    | 4 => IF (-1.0D0) = a THEN RETURN TRUE END
    | 5 => IF (-1.0D0) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL4D;

PROCEDURE VSR5D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-0.5D0)
    | 1 => r := a <= (-0.5D0)
    | 2 => r := a > (-0.5D0)
    | 3 => r := a >= (-0.5D0)
    | 4 => r := a = (-0.5D0)
    | 5 => r := a # (-0.5D0)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR5D;

PROCEDURE BSR5D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-0.5D0) THEN RETURN TRUE END
    | 1 => IF a <= (-0.5D0) THEN RETURN TRUE END
    | 2 => IF a > (-0.5D0) THEN RETURN TRUE END
    | 3 => IF a >= (-0.5D0) THEN RETURN TRUE END
    | 4 => IF a = (-0.5D0) THEN RETURN TRUE END
    | 5 => IF a # (-0.5D0) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR5D;

PROCEDURE VSL5D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-0.5D0) < a
    | 1 => r := (-0.5D0) <= a
    | 2 => r := (-0.5D0) > a
    | 3 => r := (-0.5D0) >= a
    | 4 => r := (-0.5D0) = a
    | 5 => r := (-0.5D0) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL5D;

PROCEDURE BSL5D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-0.5D0) < a THEN RETURN TRUE END
    | 1 => IF (-0.5D0) <= a THEN RETURN TRUE END
    | 2 => IF (-0.5D0) > a THEN RETURN TRUE END
    | 3 => IF (-0.5D0) >= a THEN RETURN TRUE END
    | 4 => IF (-0.5D0) = a THEN RETURN TRUE END
    | 5 => IF (-0.5D0) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL5D;

PROCEDURE VSR7D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 0.0D0
    | 1 => r := a <= 0.0D0
    | 2 => r := a > 0.0D0
    | 3 => r := a >= 0.0D0
    | 4 => r := a = 0.0D0
    | 5 => r := a # 0.0D0
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR7D;

PROCEDURE BSR7D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 0.0D0 THEN RETURN TRUE END
    | 1 => IF a <= 0.0D0 THEN RETURN TRUE END
    | 2 => IF a > 0.0D0 THEN RETURN TRUE END
    | 3 => IF a >= 0.0D0 THEN RETURN TRUE END
    | 4 => IF a = 0.0D0 THEN RETURN TRUE END
    | 5 => IF a # 0.0D0 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR7D;

PROCEDURE VSL7D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 0.0D0 < a
    | 1 => r := 0.0D0 <= a
    | 2 => r := 0.0D0 > a
    | 3 => r := 0.0D0 >= a
    | 4 => r := 0.0D0 = a
    | 5 => r := 0.0D0 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL7D;

PROCEDURE BSL7D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 0.0D0 < a THEN RETURN TRUE END
    | 1 => IF 0.0D0 <= a THEN RETURN TRUE END
    | 2 => IF 0.0D0 > a THEN RETURN TRUE END
    | 3 => IF 0.0D0 >= a THEN RETURN TRUE END
    | 4 => IF 0.0D0 = a THEN RETURN TRUE END
    | 5 => IF 0.0D0 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL7D;

PROCEDURE VSR9D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 0.5D0
    | 1 => r := a <= 0.5D0
    | 2 => r := a > 0.5D0
    | 3 => r := a >= 0.5D0
    | 4 => r := a = 0.5D0
    | 5 => r := a # 0.5D0
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR9D;

PROCEDURE BSR9D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 0.5D0 THEN RETURN TRUE END
    | 1 => IF a <= 0.5D0 THEN RETURN TRUE END
    | 2 => IF a > 0.5D0 THEN RETURN TRUE END
    | 3 => IF a >= 0.5D0 THEN RETURN TRUE END
    | 4 => IF a = 0.5D0 THEN RETURN TRUE END
    | 5 => IF a # 0.5D0 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR9D;

PROCEDURE VSL9D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 0.5D0 < a
    | 1 => r := 0.5D0 <= a
    | 2 => r := 0.5D0 > a
    | 3 => r := 0.5D0 >= a
    | 4 => r := 0.5D0 = a
    | 5 => r := 0.5D0 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL9D;

PROCEDURE BSL9D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 0.5D0 < a THEN RETURN TRUE END
    | 1 => IF 0.5D0 <= a THEN RETURN TRUE END
    | 2 => IF 0.5D0 > a THEN RETURN TRUE END
    | 3 => IF 0.5D0 >= a THEN RETURN TRUE END
    | 4 => IF 0.5D0 = a THEN RETURN TRUE END
    | 5 => IF 0.5D0 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL9D;

PROCEDURE VSR10D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 1.0D0
    | 1 => r := a <= 1.0D0
    | 2 => r := a > 1.0D0
    | 3 => r := a >= 1.0D0
    | 4 => r := a = 1.0D0
    | 5 => r := a # 1.0D0
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR10D;

PROCEDURE BSR10D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 1.0D0 THEN RETURN TRUE END
    | 1 => IF a <= 1.0D0 THEN RETURN TRUE END
    | 2 => IF a > 1.0D0 THEN RETURN TRUE END
    | 3 => IF a >= 1.0D0 THEN RETURN TRUE END
    | 4 => IF a = 1.0D0 THEN RETURN TRUE END
    | 5 => IF a # 1.0D0 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR10D;

PROCEDURE VSL10D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 1.0D0 < a
    | 1 => r := 1.0D0 <= a
    | 2 => r := 1.0D0 > a
    | 3 => r := 1.0D0 >= a
    | 4 => r := 1.0D0 = a
    | 5 => r := 1.0D0 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL10D;

PROCEDURE BSL10D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 1.0D0 < a THEN RETURN TRUE END
    | 1 => IF 1.0D0 <= a THEN RETURN TRUE END
    | 2 => IF 1.0D0 > a THEN RETURN TRUE END
    | 3 => IF 1.0D0 >= a THEN RETURN TRUE END
    | 4 => IF 1.0D0 = a THEN RETURN TRUE END
    | 5 => IF 1.0D0 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL10D;

PROCEDURE VSR12D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 3.5D0
    | 1 => r := a <= 3.5D0
    | 2 => r := a > 3.5D0
    | 3 => r := a >= 3.5D0
    | 4 => r := a = 3.5D0
    | 5 => r := a # 3.5D0
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR12D;

PROCEDURE BSR12D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 3.5D0 THEN RETURN TRUE END
    | 1 => IF a <= 3.5D0 THEN RETURN TRUE END
    | 2 => IF a > 3.5D0 THEN RETURN TRUE END
    | 3 => IF a >= 3.5D0 THEN RETURN TRUE END
    | 4 => IF a = 3.5D0 THEN RETURN TRUE END
    | 5 => IF a # 3.5D0 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR12D;

PROCEDURE VSL12D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 3.5D0 < a
    | 1 => r := 3.5D0 <= a
    | 2 => r := 3.5D0 > a
    | 3 => r := 3.5D0 >= a
    | 4 => r := 3.5D0 = a
    | 5 => r := 3.5D0 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL12D;

PROCEDURE BSL12D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 3.5D0 < a THEN RETURN TRUE END
    | 1 => IF 3.5D0 <= a THEN RETURN TRUE END
    | 2 => IF 3.5D0 > a THEN RETURN TRUE END
    | 3 => IF 3.5D0 >= a THEN RETURN TRUE END
    | 4 => IF 3.5D0 = a THEN RETURN TRUE END
    | 5 => IF 3.5D0 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL12D;

PROCEDURE VSR13D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 2147483648.0D0
    | 1 => r := a <= 2147483648.0D0
    | 2 => r := a > 2147483648.0D0
    | 3 => r := a >= 2147483648.0D0
    | 4 => r := a = 2147483648.0D0
    | 5 => r := a # 2147483648.0D0
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR13D;

PROCEDURE BSR13D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 2147483648.0D0 THEN RETURN TRUE END
    | 1 => IF a <= 2147483648.0D0 THEN RETURN TRUE END
    | 2 => IF a > 2147483648.0D0 THEN RETURN TRUE END
    | 3 => IF a >= 2147483648.0D0 THEN RETURN TRUE END
    | 4 => IF a = 2147483648.0D0 THEN RETURN TRUE END
    | 5 => IF a # 2147483648.0D0 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR13D;

PROCEDURE VSL13D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 2147483648.0D0 < a
    | 1 => r := 2147483648.0D0 <= a
    | 2 => r := 2147483648.0D0 > a
    | 3 => r := 2147483648.0D0 >= a
    | 4 => r := 2147483648.0D0 = a
    | 5 => r := 2147483648.0D0 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL13D;

PROCEDURE BSL13D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 2147483648.0D0 < a THEN RETURN TRUE END
    | 1 => IF 2147483648.0D0 <= a THEN RETURN TRUE END
    | 2 => IF 2147483648.0D0 > a THEN RETURN TRUE END
    | 3 => IF 2147483648.0D0 >= a THEN RETURN TRUE END
    | 4 => IF 2147483648.0D0 = a THEN RETURN TRUE END
    | 5 => IF 2147483648.0D0 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL13D;

PROCEDURE VSR14D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 4294967297.0D0
    | 1 => r := a <= 4294967297.0D0
    | 2 => r := a > 4294967297.0D0
    | 3 => r := a >= 4294967297.0D0
    | 4 => r := a = 4294967297.0D0
    | 5 => r := a # 4294967297.0D0
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR14D;

PROCEDURE BSR14D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 4294967297.0D0 THEN RETURN TRUE END
    | 1 => IF a <= 4294967297.0D0 THEN RETURN TRUE END
    | 2 => IF a > 4294967297.0D0 THEN RETURN TRUE END
    | 3 => IF a >= 4294967297.0D0 THEN RETURN TRUE END
    | 4 => IF a = 4294967297.0D0 THEN RETURN TRUE END
    | 5 => IF a # 4294967297.0D0 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR14D;

PROCEDURE VSL14D (a: LONGREAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 4294967297.0D0 < a
    | 1 => r := 4294967297.0D0 <= a
    | 2 => r := 4294967297.0D0 > a
    | 3 => r := 4294967297.0D0 >= a
    | 4 => r := 4294967297.0D0 = a
    | 5 => r := 4294967297.0D0 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL14D;

PROCEDURE BSL14D (a: LONGREAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 4294967297.0D0 < a THEN RETURN TRUE END
    | 1 => IF 4294967297.0D0 <= a THEN RETURN TRUE END
    | 2 => IF 4294967297.0D0 > a THEN RETURN TRUE END
    | 3 => IF 4294967297.0D0 >= a THEN RETURN TRUE END
    | 4 => IF 4294967297.0D0 = a THEN RETURN TRUE END
    | 5 => IF 4294967297.0D0 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL14D;

PROCEDURE VPR (a, b: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < b
    | 1 => r := a <= b
    | 2 => r := a > b
    | 3 => r := a >= b
    | 4 => r := a = b
    | 5 => r := a # b
    ELSE r := FALSE
    END;
    RETURN r;
  END VPR;

PROCEDURE BPR (a, b: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < b THEN RETURN TRUE END
    | 1 => IF a <= b THEN RETURN TRUE END
    | 2 => IF a > b THEN RETURN TRUE END
    | 3 => IF a >= b THEN RETURN TRUE END
    | 4 => IF a = b THEN RETURN TRUE END
    | 5 => IF a # b THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BPR;

PROCEDURE VGR (op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := gR1 < gR2
    | 1 => r := gR1 <= gR2
    | 2 => r := gR1 > gR2
    | 3 => r := gR1 >= gR2
    | 4 => r := gR1 = gR2
    | 5 => r := gR1 # gR2
    ELSE r := FALSE
    END;
    RETURN r;
  END VGR;

PROCEDURE BGR (op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF gR1 < gR2 THEN RETURN TRUE END
    | 1 => IF gR1 <= gR2 THEN RETURN TRUE END
    | 2 => IF gR1 > gR2 THEN RETURN TRUE END
    | 3 => IF gR1 >= gR2 THEN RETURN TRUE END
    | 4 => IF gR1 = gR2 THEN RETURN TRUE END
    | 5 => IF gR1 # gR2 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BGR;

PROCEDURE VRR (p: PRR; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := p.x < p.y
    | 1 => r := p.x <= p.y
    | 2 => r := p.x > p.y
    | 3 => r := p.x >= p.y
    | 4 => r := p.x = p.y
    | 5 => r := p.x # p.y
    ELSE r := FALSE
    END;
    RETURN r;
  END VRR;

PROCEDURE BRR (p: PRR; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF p.x < p.y THEN RETURN TRUE END
    | 1 => IF p.x <= p.y THEN RETURN TRUE END
    | 2 => IF p.x > p.y THEN RETURN TRUE END
    | 3 => IF p.x >= p.y THEN RETURN TRUE END
    | 4 => IF p.x = p.y THEN RETURN TRUE END
    | 5 => IF p.x # p.y THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BRR;

PROCEDURE VIxR (i, j: INTEGER; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := rv[i] < rv[j]
    | 1 => r := rv[i] <= rv[j]
    | 2 => r := rv[i] > rv[j]
    | 3 => r := rv[i] >= rv[j]
    | 4 => r := rv[i] = rv[j]
    | 5 => r := rv[i] # rv[j]
    ELSE r := FALSE
    END;
    RETURN r;
  END VIxR;

PROCEDURE BIxR (i, j: INTEGER; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF rv[i] < rv[j] THEN RETURN TRUE END
    | 1 => IF rv[i] <= rv[j] THEN RETURN TRUE END
    | 2 => IF rv[i] > rv[j] THEN RETURN TRUE END
    | 3 => IF rv[i] >= rv[j] THEN RETURN TRUE END
    | 4 => IF rv[i] = rv[j] THEN RETURN TRUE END
    | 5 => IF rv[i] # rv[j] THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BIxR;

PROCEDURE VPAR (a: REAL; j: INTEGER; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < rv[j]
    | 1 => r := a <= rv[j]
    | 2 => r := a > rv[j]
    | 3 => r := a >= rv[j]
    | 4 => r := a = rv[j]
    | 5 => r := a # rv[j]
    ELSE r := FALSE
    END;
    RETURN r;
  END VPAR;

PROCEDURE BPAR (a: REAL; j: INTEGER; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < rv[j] THEN RETURN TRUE END
    | 1 => IF a <= rv[j] THEN RETURN TRUE END
    | 2 => IF a > rv[j] THEN RETURN TRUE END
    | 3 => IF a >= rv[j] THEN RETURN TRUE END
    | 4 => IF a = rv[j] THEN RETURN TRUE END
    | 5 => IF a # rv[j] THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BPAR;

PROCEDURE VAPR (i: INTEGER; b: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := rv[i] < b
    | 1 => r := rv[i] <= b
    | 2 => r := rv[i] > b
    | 3 => r := rv[i] >= b
    | 4 => r := rv[i] = b
    | 5 => r := rv[i] # b
    ELSE r := FALSE
    END;
    RETURN r;
  END VAPR;

PROCEDURE BAPR (i: INTEGER; b: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF rv[i] < b THEN RETURN TRUE END
    | 1 => IF rv[i] <= b THEN RETURN TRUE END
    | 2 => IF rv[i] > b THEN RETURN TRUE END
    | 3 => IF rv[i] >= b THEN RETURN TRUE END
    | 4 => IF rv[i] = b THEN RETURN TRUE END
    | 5 => IF rv[i] # b THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BAPR;

PROCEDURE VSR1R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-16777216.0)
    | 1 => r := a <= (-16777216.0)
    | 2 => r := a > (-16777216.0)
    | 3 => r := a >= (-16777216.0)
    | 4 => r := a = (-16777216.0)
    | 5 => r := a # (-16777216.0)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR1R;

PROCEDURE BSR1R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-16777216.0) THEN RETURN TRUE END
    | 1 => IF a <= (-16777216.0) THEN RETURN TRUE END
    | 2 => IF a > (-16777216.0) THEN RETURN TRUE END
    | 3 => IF a >= (-16777216.0) THEN RETURN TRUE END
    | 4 => IF a = (-16777216.0) THEN RETURN TRUE END
    | 5 => IF a # (-16777216.0) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR1R;

PROCEDURE VSL1R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-16777216.0) < a
    | 1 => r := (-16777216.0) <= a
    | 2 => r := (-16777216.0) > a
    | 3 => r := (-16777216.0) >= a
    | 4 => r := (-16777216.0) = a
    | 5 => r := (-16777216.0) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL1R;

PROCEDURE BSL1R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-16777216.0) < a THEN RETURN TRUE END
    | 1 => IF (-16777216.0) <= a THEN RETURN TRUE END
    | 2 => IF (-16777216.0) > a THEN RETURN TRUE END
    | 3 => IF (-16777216.0) >= a THEN RETURN TRUE END
    | 4 => IF (-16777216.0) = a THEN RETURN TRUE END
    | 5 => IF (-16777216.0) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL1R;

PROCEDURE VSR2R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-3.5)
    | 1 => r := a <= (-3.5)
    | 2 => r := a > (-3.5)
    | 3 => r := a >= (-3.5)
    | 4 => r := a = (-3.5)
    | 5 => r := a # (-3.5)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR2R;

PROCEDURE BSR2R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-3.5) THEN RETURN TRUE END
    | 1 => IF a <= (-3.5) THEN RETURN TRUE END
    | 2 => IF a > (-3.5) THEN RETURN TRUE END
    | 3 => IF a >= (-3.5) THEN RETURN TRUE END
    | 4 => IF a = (-3.5) THEN RETURN TRUE END
    | 5 => IF a # (-3.5) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR2R;

PROCEDURE VSL2R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-3.5) < a
    | 1 => r := (-3.5) <= a
    | 2 => r := (-3.5) > a
    | 3 => r := (-3.5) >= a
    | 4 => r := (-3.5) = a
    | 5 => r := (-3.5) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL2R;

PROCEDURE BSL2R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-3.5) < a THEN RETURN TRUE END
    | 1 => IF (-3.5) <= a THEN RETURN TRUE END
    | 2 => IF (-3.5) > a THEN RETURN TRUE END
    | 3 => IF (-3.5) >= a THEN RETURN TRUE END
    | 4 => IF (-3.5) = a THEN RETURN TRUE END
    | 5 => IF (-3.5) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL2R;

PROCEDURE VSR4R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-1.0)
    | 1 => r := a <= (-1.0)
    | 2 => r := a > (-1.0)
    | 3 => r := a >= (-1.0)
    | 4 => r := a = (-1.0)
    | 5 => r := a # (-1.0)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR4R;

PROCEDURE BSR4R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-1.0) THEN RETURN TRUE END
    | 1 => IF a <= (-1.0) THEN RETURN TRUE END
    | 2 => IF a > (-1.0) THEN RETURN TRUE END
    | 3 => IF a >= (-1.0) THEN RETURN TRUE END
    | 4 => IF a = (-1.0) THEN RETURN TRUE END
    | 5 => IF a # (-1.0) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR4R;

PROCEDURE VSL4R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-1.0) < a
    | 1 => r := (-1.0) <= a
    | 2 => r := (-1.0) > a
    | 3 => r := (-1.0) >= a
    | 4 => r := (-1.0) = a
    | 5 => r := (-1.0) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL4R;

PROCEDURE BSL4R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-1.0) < a THEN RETURN TRUE END
    | 1 => IF (-1.0) <= a THEN RETURN TRUE END
    | 2 => IF (-1.0) > a THEN RETURN TRUE END
    | 3 => IF (-1.0) >= a THEN RETURN TRUE END
    | 4 => IF (-1.0) = a THEN RETURN TRUE END
    | 5 => IF (-1.0) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL4R;

PROCEDURE VSR5R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-0.5)
    | 1 => r := a <= (-0.5)
    | 2 => r := a > (-0.5)
    | 3 => r := a >= (-0.5)
    | 4 => r := a = (-0.5)
    | 5 => r := a # (-0.5)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR5R;

PROCEDURE BSR5R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-0.5) THEN RETURN TRUE END
    | 1 => IF a <= (-0.5) THEN RETURN TRUE END
    | 2 => IF a > (-0.5) THEN RETURN TRUE END
    | 3 => IF a >= (-0.5) THEN RETURN TRUE END
    | 4 => IF a = (-0.5) THEN RETURN TRUE END
    | 5 => IF a # (-0.5) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR5R;

PROCEDURE VSL5R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-0.5) < a
    | 1 => r := (-0.5) <= a
    | 2 => r := (-0.5) > a
    | 3 => r := (-0.5) >= a
    | 4 => r := (-0.5) = a
    | 5 => r := (-0.5) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL5R;

PROCEDURE BSL5R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-0.5) < a THEN RETURN TRUE END
    | 1 => IF (-0.5) <= a THEN RETURN TRUE END
    | 2 => IF (-0.5) > a THEN RETURN TRUE END
    | 3 => IF (-0.5) >= a THEN RETURN TRUE END
    | 4 => IF (-0.5) = a THEN RETURN TRUE END
    | 5 => IF (-0.5) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL5R;

PROCEDURE VSR7R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 0.0
    | 1 => r := a <= 0.0
    | 2 => r := a > 0.0
    | 3 => r := a >= 0.0
    | 4 => r := a = 0.0
    | 5 => r := a # 0.0
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR7R;

PROCEDURE BSR7R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 0.0 THEN RETURN TRUE END
    | 1 => IF a <= 0.0 THEN RETURN TRUE END
    | 2 => IF a > 0.0 THEN RETURN TRUE END
    | 3 => IF a >= 0.0 THEN RETURN TRUE END
    | 4 => IF a = 0.0 THEN RETURN TRUE END
    | 5 => IF a # 0.0 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR7R;

PROCEDURE VSL7R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 0.0 < a
    | 1 => r := 0.0 <= a
    | 2 => r := 0.0 > a
    | 3 => r := 0.0 >= a
    | 4 => r := 0.0 = a
    | 5 => r := 0.0 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL7R;

PROCEDURE BSL7R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 0.0 < a THEN RETURN TRUE END
    | 1 => IF 0.0 <= a THEN RETURN TRUE END
    | 2 => IF 0.0 > a THEN RETURN TRUE END
    | 3 => IF 0.0 >= a THEN RETURN TRUE END
    | 4 => IF 0.0 = a THEN RETURN TRUE END
    | 5 => IF 0.0 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL7R;

PROCEDURE VSR9R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 0.5
    | 1 => r := a <= 0.5
    | 2 => r := a > 0.5
    | 3 => r := a >= 0.5
    | 4 => r := a = 0.5
    | 5 => r := a # 0.5
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR9R;

PROCEDURE BSR9R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 0.5 THEN RETURN TRUE END
    | 1 => IF a <= 0.5 THEN RETURN TRUE END
    | 2 => IF a > 0.5 THEN RETURN TRUE END
    | 3 => IF a >= 0.5 THEN RETURN TRUE END
    | 4 => IF a = 0.5 THEN RETURN TRUE END
    | 5 => IF a # 0.5 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR9R;

PROCEDURE VSL9R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 0.5 < a
    | 1 => r := 0.5 <= a
    | 2 => r := 0.5 > a
    | 3 => r := 0.5 >= a
    | 4 => r := 0.5 = a
    | 5 => r := 0.5 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL9R;

PROCEDURE BSL9R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 0.5 < a THEN RETURN TRUE END
    | 1 => IF 0.5 <= a THEN RETURN TRUE END
    | 2 => IF 0.5 > a THEN RETURN TRUE END
    | 3 => IF 0.5 >= a THEN RETURN TRUE END
    | 4 => IF 0.5 = a THEN RETURN TRUE END
    | 5 => IF 0.5 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL9R;

PROCEDURE VSR10R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 1.0
    | 1 => r := a <= 1.0
    | 2 => r := a > 1.0
    | 3 => r := a >= 1.0
    | 4 => r := a = 1.0
    | 5 => r := a # 1.0
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR10R;

PROCEDURE BSR10R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 1.0 THEN RETURN TRUE END
    | 1 => IF a <= 1.0 THEN RETURN TRUE END
    | 2 => IF a > 1.0 THEN RETURN TRUE END
    | 3 => IF a >= 1.0 THEN RETURN TRUE END
    | 4 => IF a = 1.0 THEN RETURN TRUE END
    | 5 => IF a # 1.0 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR10R;

PROCEDURE VSL10R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 1.0 < a
    | 1 => r := 1.0 <= a
    | 2 => r := 1.0 > a
    | 3 => r := 1.0 >= a
    | 4 => r := 1.0 = a
    | 5 => r := 1.0 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL10R;

PROCEDURE BSL10R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 1.0 < a THEN RETURN TRUE END
    | 1 => IF 1.0 <= a THEN RETURN TRUE END
    | 2 => IF 1.0 > a THEN RETURN TRUE END
    | 3 => IF 1.0 >= a THEN RETURN TRUE END
    | 4 => IF 1.0 = a THEN RETURN TRUE END
    | 5 => IF 1.0 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL10R;

PROCEDURE VSR12R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 3.5
    | 1 => r := a <= 3.5
    | 2 => r := a > 3.5
    | 3 => r := a >= 3.5
    | 4 => r := a = 3.5
    | 5 => r := a # 3.5
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR12R;

PROCEDURE BSR12R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 3.5 THEN RETURN TRUE END
    | 1 => IF a <= 3.5 THEN RETURN TRUE END
    | 2 => IF a > 3.5 THEN RETURN TRUE END
    | 3 => IF a >= 3.5 THEN RETURN TRUE END
    | 4 => IF a = 3.5 THEN RETURN TRUE END
    | 5 => IF a # 3.5 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR12R;

PROCEDURE VSL12R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 3.5 < a
    | 1 => r := 3.5 <= a
    | 2 => r := 3.5 > a
    | 3 => r := 3.5 >= a
    | 4 => r := 3.5 = a
    | 5 => r := 3.5 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL12R;

PROCEDURE BSL12R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 3.5 < a THEN RETURN TRUE END
    | 1 => IF 3.5 <= a THEN RETURN TRUE END
    | 2 => IF 3.5 > a THEN RETURN TRUE END
    | 3 => IF 3.5 >= a THEN RETURN TRUE END
    | 4 => IF 3.5 = a THEN RETURN TRUE END
    | 5 => IF 3.5 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL12R;

PROCEDURE VSR13R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 16777216.0
    | 1 => r := a <= 16777216.0
    | 2 => r := a > 16777216.0
    | 3 => r := a >= 16777216.0
    | 4 => r := a = 16777216.0
    | 5 => r := a # 16777216.0
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR13R;

PROCEDURE BSR13R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 16777216.0 THEN RETURN TRUE END
    | 1 => IF a <= 16777216.0 THEN RETURN TRUE END
    | 2 => IF a > 16777216.0 THEN RETURN TRUE END
    | 3 => IF a >= 16777216.0 THEN RETURN TRUE END
    | 4 => IF a = 16777216.0 THEN RETURN TRUE END
    | 5 => IF a # 16777216.0 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR13R;

PROCEDURE VSL13R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 16777216.0 < a
    | 1 => r := 16777216.0 <= a
    | 2 => r := 16777216.0 > a
    | 3 => r := 16777216.0 >= a
    | 4 => r := 16777216.0 = a
    | 5 => r := 16777216.0 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL13R;

PROCEDURE BSL13R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 16777216.0 < a THEN RETURN TRUE END
    | 1 => IF 16777216.0 <= a THEN RETURN TRUE END
    | 2 => IF 16777216.0 > a THEN RETURN TRUE END
    | 3 => IF 16777216.0 >= a THEN RETURN TRUE END
    | 4 => IF 16777216.0 = a THEN RETURN TRUE END
    | 5 => IF 16777216.0 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL13R;

PROCEDURE VSR14R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 16777218.0
    | 1 => r := a <= 16777218.0
    | 2 => r := a > 16777218.0
    | 3 => r := a >= 16777218.0
    | 4 => r := a = 16777218.0
    | 5 => r := a # 16777218.0
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR14R;

PROCEDURE BSR14R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 16777218.0 THEN RETURN TRUE END
    | 1 => IF a <= 16777218.0 THEN RETURN TRUE END
    | 2 => IF a > 16777218.0 THEN RETURN TRUE END
    | 3 => IF a >= 16777218.0 THEN RETURN TRUE END
    | 4 => IF a = 16777218.0 THEN RETURN TRUE END
    | 5 => IF a # 16777218.0 THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR14R;

PROCEDURE VSL14R (a: REAL; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 16777218.0 < a
    | 1 => r := 16777218.0 <= a
    | 2 => r := 16777218.0 > a
    | 3 => r := 16777218.0 >= a
    | 4 => r := 16777218.0 = a
    | 5 => r := 16777218.0 # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL14R;

PROCEDURE BSL14R (a: REAL; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 16777218.0 < a THEN RETURN TRUE END
    | 1 => IF 16777218.0 <= a THEN RETURN TRUE END
    | 2 => IF 16777218.0 > a THEN RETURN TRUE END
    | 3 => IF 16777218.0 >= a THEN RETURN TRUE END
    | 4 => IF 16777218.0 = a THEN RETURN TRUE END
    | 5 => IF 16777218.0 # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL14R;

PROCEDURE TrD0 (): LONGREAL = BEGIN RETURN (MAX (ABS (vD5), (vD0 + vD1)) / 2.0D0) END TrD0;
PROCEDURE TrD1 (): LONGREAL = BEGIN RETURN MIN (((((ABS (vD6) / 2.0D0) - ((vD3 * vD6) + MIN (vD3, vD6))) / 2.0D0) + ((((-vD2) + (vD7 - vD6)) - ((vD2 / 2.0D0) - (vD1 / 2.0D0))) - ABS (((vD7 / 4.0D0) / 4.0D0)))), (MAX (MIN (vD3, ((vD6 + vD6) + (vD6 * vD2))), ((MIN (vD4, vD1) + vD0) - ABS ((vD2 * vD7)))) - ((vD3 + (vD1 + (vD6 + vD3))) / 2.0D0))) END TrD1;
PROCEDURE TrD2 (): LONGREAL = BEGIN RETURN (MIN (ABS (vD5), vD0) + MAX (vD4, MIN ((vD5 + vD6), (vD4 * vD6)))) END TrD2;
PROCEDURE TrD3 (): LONGREAL = BEGIN RETURN (MIN (((vD2 / 4.0D0) / 2.0D0), (MAX (MIN ((vD5 - vD3), (vD7 + vD3)), (-vD5)) / 2.0D0)) + ((((-vD7) + (vD4 + vD3)) * (vD2 - ((vD5 / 2.0D0) - vD5))) * ((MIN (ABS (vD5), (-vD4)) + vD1) + (MAX (vD4, vD1) * (vD0 + (vD5 / 2.0D0)))))) END TrD3;
PROCEDURE TrD4 (): LONGREAL = BEGIN RETURN (MIN ((vD6 / 2.0D0), MIN (vD5, vD4)) - (ABS (vD5) - vD2)) END TrD4;
PROCEDURE TrD5 (): LONGREAL = BEGIN RETURN ((((-ABS ((vD3 + vD3))) / 4.0D0) + (-((ABS (vD3) - (vD3 + vD3)) / 2.0D0))) + ((MIN (vD4, ((vD2 / 4.0D0) + vD5)) + ((vD1 - (vD1 + vD4)) / 4.0D0)) + ((MIN ((vD2 / 2.0D0), (vD1 * vD5)) * (vD6 + vD0)) * (MIN ((vD3 / 4.0D0), MAX (vD5, vD3)) - vD4)))) END TrD5;
PROCEDURE TrD6 (): LONGREAL = BEGIN RETURN (MIN (MAX (vD4, vD0), MAX (ABS (MIN (vD2, vD7)), ((vD3 / 2.0D0) + vD5))) + (((vD2 + ABS (vD1)) - (vD7 + MAX (vD2, vD1))) + MIN ((vD4 + vD6), ABS ((vD1 / 4.0D0))))) END TrD6;
PROCEDURE TrD7 (): LONGREAL = BEGIN RETURN ((((vD0 + vD0) + MAX (vD3, vD4)) * (vD1 * (vD3 - vD0))) / 2.0D0) END TrD7;
PROCEDURE TrD8 (): LONGREAL = BEGIN RETURN (((vD1 / 2.0D0) / 2.0D0) / 2.0D0) END TrD8;
PROCEDURE TrD9 (): LONGREAL = BEGIN RETURN (MIN ((-(vD6 + vD0)), (((-vD4) / 2.0D0) - ((vD5 - vD2) / 2.0D0))) + (((-(vD2 + vD5)) + (vD5 + vD3)) + ABS (MAX (vD2, vD5)))) END TrD9;
PROCEDURE TrD10 (): LONGREAL = BEGIN RETURN (((((-MIN (vD4, vD6)) - (-(vD0 / 4.0D0))) * (ABS (vD4) - ABS ((vD5 + vD0)))) + (((-vD0) * ((-vD5) - ABS (vD3))) / 2.0D0)) - ((ABS (vD4) / 2.0D0) + ((vD3 + ((vD0 * vD2) + (vD3 + vD0))) - (MIN ((vD0 + vD5), (vD5 + vD5)) / 2.0D0)))) END TrD10;
PROCEDURE TrD11 (): LONGREAL = BEGIN RETURN ((((((vD7 * vD6) - ABS (vD4)) * vD6) + MIN (MIN (vD5, ABS (vD5)), (ABS (vD5) + vD0))) - ABS ((vD0 + ABS (MAX (vD3, vD4))))) + MAX (MIN (((ABS (vD4) / 4.0D0) / 2.0D0), (((vD5 / 2.0D0) / 4.0D0) + vD5)), (((vD7 + MAX (vD3, vD6)) - (-MAX (vD2, vD5))) / 4.0D0))) END TrD11;
PROCEDURE TrD12 (): LONGREAL = BEGIN RETURN ((-(((vD1 / 2.0D0) - (vD4 / 4.0D0)) * (vD2 / 4.0D0))) - ((vD7 + vD4) / 2.0D0)) END TrD12;
PROCEDURE TrD13 (): LONGREAL = BEGIN RETURN MIN ((-ABS (vD7)), (ABS (vD1) - (vD5 / 2.0D0))) END TrD13;
PROCEDURE TrD14 (): LONGREAL = BEGIN RETURN (vD1 - (vD5 - (vD6 + vD2))) END TrD14;
PROCEDURE TrD15 (): LONGREAL = BEGIN RETURN (((vD4 + vD4) * vD3) + vD7) END TrD15;
PROCEDURE TrD16 (): LONGREAL = BEGIN RETURN (vD4 + (vD6 - (vD2 - (vD7 + vD0)))) END TrD16;
PROCEDURE TrD17 (): LONGREAL = BEGIN RETURN ((((vD0 + vD3) + vD0) + vD3) + vD0) END TrD17;
PROCEDURE TrD18 (): LONGREAL = BEGIN RETURN (vD4 * (vD3 - (vD0 - (vD7 - (vD4 + vD7))))) END TrD18;
PROCEDURE TrD19 (): LONGREAL = BEGIN RETURN (((((vD1 + vD1) * vD6) * vD3) * vD2) + vD2) END TrD19;
PROCEDURE TrD20 (): LONGREAL = BEGIN RETURN (vD4 + (vD4 + (vD3 + (vD7 + (vD6 - (vD3 - vD7)))))) END TrD20;
PROCEDURE TrD21 (): LONGREAL = BEGIN RETURN ((((((vD6 * vD6) + vD5) * vD3) + vD6) - vD6) - vD3) END TrD21;
PROCEDURE TrD22 (): LONGREAL = BEGIN RETURN (vD3 - (vD5 + (vD0 + (vD2 + (vD6 + (vD2 * (vD6 * vD2))))))) END TrD22;
PROCEDURE TrD23 (): LONGREAL = BEGIN RETURN (((((((vD0 * vD3) + vD3) - vD3) * vD7) + vD6) + vD0) + vD1) END TrD23;
PROCEDURE TrD24 (): LONGREAL = BEGIN RETURN (vD6 - (vD6 - (vD7 + (vD0 + (vD5 + (vD5 + (vD5 + (vD2 * vD5)))))))) END TrD24;
PROCEDURE TrD25 (): LONGREAL = BEGIN RETURN ((((((((vD7 - vD6) + vD6) + vD3) * vD2) - vD3) * vD7) + vD3) + vD4) END TrD25;
PROCEDURE TrD26 (): LONGREAL = BEGIN RETURN (vD0 + (vD1 * (vD6 + (vD2 + (vD0 * (vD5 - (vD1 - (vD0 * (vD5 * vD1))))))))) END TrD26;
PROCEDURE TrD27 (): LONGREAL = BEGIN RETURN (((((((((vD3 - vD7) - vD3) + vD2) * vD6) + vD0) + vD0) + vD1) - vD2) - vD0) END TrD27;

PROCEDURE TrR0 (): REAL = BEGIN RETURN (MAX (ABS (vR5), (vR0 + vR1)) / 2.0) END TrR0;
PROCEDURE TrR1 (): REAL = BEGIN RETURN MIN (((((ABS (vR6) / 2.0) - ((vR3 * vR6) + MIN (vR3, vR6))) / 2.0) + ((((-vR2) + (vR7 - vR6)) - ((vR2 / 2.0) - (vR1 / 2.0))) - ABS (((vR7 / 4.0) / 4.0)))), (MAX (MIN (vR3, ((vR6 + vR6) + (vR6 * vR2))), ((MIN (vR4, vR1) + vR0) - ABS ((vR2 * vR7)))) - ((vR3 + (vR1 + (vR6 + vR3))) / 2.0))) END TrR1;
PROCEDURE TrR2 (): REAL = BEGIN RETURN (MIN (ABS (vR5), vR0) + MAX (vR4, MIN ((vR5 + vR6), (vR4 * vR6)))) END TrR2;
PROCEDURE TrR3 (): REAL = BEGIN RETURN (MIN (((vR2 / 4.0) / 2.0), (MAX (MIN ((vR5 - vR3), (vR7 + vR3)), (-vR5)) / 2.0)) + ((((-vR7) + (vR4 + vR3)) * (vR2 - ((vR5 / 2.0) - vR5))) * ((MIN (ABS (vR5), (-vR4)) + vR1) + (MAX (vR4, vR1) * (vR0 + (vR5 / 2.0)))))) END TrR3;
PROCEDURE TrR4 (): REAL = BEGIN RETURN (MIN ((vR6 / 2.0), MIN (vR5, vR4)) - (ABS (vR5) - vR2)) END TrR4;
PROCEDURE TrR5 (): REAL = BEGIN RETURN ((((-ABS ((vR3 + vR3))) / 4.0) + (-((ABS (vR3) - (vR3 + vR3)) / 2.0))) + ((MIN (vR4, ((vR2 / 4.0) + vR5)) + ((vR1 - (vR1 + vR4)) / 4.0)) + ((MIN ((vR2 / 2.0), (vR1 * vR5)) * (vR6 + vR0)) * (MIN ((vR3 / 4.0), MAX (vR5, vR3)) - vR4)))) END TrR5;
PROCEDURE TrR6 (): REAL = BEGIN RETURN (MIN (MAX (vR4, vR0), MAX (ABS (MIN (vR2, vR7)), ((vR3 / 2.0) + vR5))) + (((vR2 + ABS (vR1)) - (vR7 + MAX (vR2, vR1))) + MIN ((vR4 + vR6), ABS ((vR1 / 4.0))))) END TrR6;
PROCEDURE TrR7 (): REAL = BEGIN RETURN ((((vR0 + vR0) + MAX (vR3, vR4)) * (vR1 * (vR3 - vR0))) / 2.0) END TrR7;
PROCEDURE TrR8 (): REAL = BEGIN RETURN (((vR1 / 2.0) / 2.0) / 2.0) END TrR8;
PROCEDURE TrR9 (): REAL = BEGIN RETURN (MIN ((-(vR6 + vR0)), (((-vR4) / 2.0) - ((vR5 - vR2) / 2.0))) + (((-(vR2 + vR5)) + (vR5 + vR3)) + ABS (MAX (vR2, vR5)))) END TrR9;
PROCEDURE TrR10 (): REAL = BEGIN RETURN (((((-MIN (vR4, vR6)) - (-(vR0 / 4.0))) * (ABS (vR4) - ABS ((vR5 + vR0)))) + (((-vR0) * ((-vR5) - ABS (vR3))) / 2.0)) - ((ABS (vR4) / 2.0) + ((vR3 + ((vR0 * vR2) + (vR3 + vR0))) - (MIN ((vR0 + vR5), (vR5 + vR5)) / 2.0)))) END TrR10;
PROCEDURE TrR11 (): REAL = BEGIN RETURN ((((((vR7 * vR6) - ABS (vR4)) * vR6) + MIN (MIN (vR5, ABS (vR5)), (ABS (vR5) + vR0))) - ABS ((vR0 + ABS (MAX (vR3, vR4))))) + MAX (MIN (((ABS (vR4) / 4.0) / 2.0), (((vR5 / 2.0) / 4.0) + vR5)), (((vR7 + MAX (vR3, vR6)) - (-MAX (vR2, vR5))) / 4.0))) END TrR11;
PROCEDURE TrR12 (): REAL = BEGIN RETURN ((-(((vR1 / 2.0) - (vR4 / 4.0)) * (vR2 / 4.0))) - ((vR7 + vR4) / 2.0)) END TrR12;
PROCEDURE TrR13 (): REAL = BEGIN RETURN MIN ((-ABS (vR7)), (ABS (vR1) - (vR5 / 2.0))) END TrR13;
PROCEDURE TrR14 (): REAL = BEGIN RETURN (vR1 - (vR5 - (vR6 + vR2))) END TrR14;
PROCEDURE TrR15 (): REAL = BEGIN RETURN (((vR4 + vR4) * vR3) + vR7) END TrR15;
PROCEDURE TrR16 (): REAL = BEGIN RETURN (vR4 + (vR6 - (vR2 - (vR7 + vR0)))) END TrR16;
PROCEDURE TrR17 (): REAL = BEGIN RETURN ((((vR0 + vR3) + vR0) + vR3) + vR0) END TrR17;
PROCEDURE TrR18 (): REAL = BEGIN RETURN (vR4 * (vR3 - (vR0 - (vR7 - (vR4 + vR7))))) END TrR18;
PROCEDURE TrR19 (): REAL = BEGIN RETURN (((((vR1 + vR1) * vR6) * vR3) * vR2) + vR2) END TrR19;
PROCEDURE TrR20 (): REAL = BEGIN RETURN (vR4 + (vR4 + (vR3 + (vR7 + (vR6 - (vR3 - vR7)))))) END TrR20;
PROCEDURE TrR21 (): REAL = BEGIN RETURN ((((((vR6 * vR6) + vR5) * vR3) + vR6) - vR6) - vR3) END TrR21;
PROCEDURE TrR22 (): REAL = BEGIN RETURN (vR3 - (vR5 + (vR0 + (vR2 + (vR6 + (vR2 * (vR6 * vR2))))))) END TrR22;
PROCEDURE TrR23 (): REAL = BEGIN RETURN (((((((vR0 * vR3) + vR3) - vR3) * vR7) + vR6) + vR0) + vR1) END TrR23;
PROCEDURE TrR24 (): REAL = BEGIN RETURN (vR6 - (vR6 - (vR7 + (vR0 + (vR5 + (vR5 + (vR5 + (vR2 * vR5)))))))) END TrR24;
PROCEDURE TrR25 (): REAL = BEGIN RETURN ((((((((vR7 - vR6) + vR6) + vR3) * vR2) - vR3) * vR7) + vR3) + vR4) END TrR25;
PROCEDURE TrR26 (): REAL = BEGIN RETURN (vR0 + (vR1 * (vR6 + (vR2 + (vR0 * (vR5 - (vR1 - (vR0 * (vR5 * vR1))))))))) END TrR26;
PROCEDURE TrR27 (): REAL = BEGIN RETURN (((((((((vR3 - vR7) - vR3) + vR2) * vR6) + vR0) + vR0) + vR1) - vR2) - vR0) END TrR27;

PROCEDURE MaxPD (a, b: LONGREAL): LONGREAL = BEGIN RETURN MAX (a, b) END MaxPD;
PROCEDURE MaxGD (): LONGREAL = BEGIN RETURN MAX (gD1, gD2) END MaxGD;
PROCEDURE MaxRD (p: PRD): LONGREAL = BEGIN RETURN MAX (p.x, p.y) END MaxRD;
PROCEDURE MinPD (a, b: LONGREAL): LONGREAL = BEGIN RETURN MIN (a, b) END MinPD;
PROCEDURE MinGD (): LONGREAL = BEGIN RETURN MIN (gD1, gD2) END MinGD;
PROCEDURE MinRD (p: PRD): LONGREAL = BEGIN RETURN MIN (p.x, p.y) END MinRD;
PROCEDURE AbsPD (a: LONGREAL): LONGREAL = BEGIN RETURN ABS (a) END AbsPD;
PROCEDURE NegPD (a: LONGREAL): LONGREAL = BEGIN RETURN -a END NegPD;

PROCEDURE MaxPR (a, b: REAL): REAL = BEGIN RETURN MAX (a, b) END MaxPR;
PROCEDURE MaxGR (): REAL = BEGIN RETURN MAX (gR1, gR2) END MaxGR;
PROCEDURE MaxRR (p: PRR): REAL = BEGIN RETURN MAX (p.x, p.y) END MaxRR;
PROCEDURE MinPR (a, b: REAL): REAL = BEGIN RETURN MIN (a, b) END MinPR;
PROCEDURE MinGR (): REAL = BEGIN RETURN MIN (gR1, gR2) END MinGR;
PROCEDURE MinRR (p: PRR): REAL = BEGIN RETURN MIN (p.x, p.y) END MinRR;
PROCEDURE AbsPR (a: REAL): REAL = BEGIN RETURN ABS (a) END AbsPR;
PROCEDURE NegPR (a: REAL): REAL = BEGIN RETURN -a END NegPR;


PROCEDURE Bits (a, b: LONGREAL) =
  (* value form then branch form, six operators each, as 0/1 *)
  BEGIN
    FOR op := 0 TO 5 DO IF VPD (a, b, op) THEN Ch ('1') ELSE Ch ('0') END END;
    Ch ('/');
    FOR op := 0 TO 5 DO IF BPD (a, b, op) THEN Ch ('1') ELSE Ch ('0') END END;
  END Bits;

PROCEDURE NanInfo () =
  VAR z := 0.0D0;  n := z / z;  one := 1.0D0;
  BEGIN
    Ch ('I');  Ch (':');  Ch ('N');  Ch ('A');  Ch ('N');  Ch (' ');
    Bits (n, one);  Ch (' ');  Bits (one, n);  Ch (' ');  Bits (n, n);
    Ch ('\n');
  END NanInfo;

PROCEDURE G1 () =
  (* REAL: expression trees (depth up to 10) *)
  BEGIN
    IF TrR0 () # 0.5 THEN Bad (1, 0, 4, 0) END;
    IF TrR1 () # (-19.34375) THEN Bad (2, 1, 7, 0) END;
    IF TrR2 () # 4.0 THEN Bad (3, 2, 5, 0) END;
    IF TrR3 () # (-0.2421875) THEN Bad (4, 3, 7, 0) END;
    IF TrR4 () # 0.0 THEN Bad (5, 4, 4, 0) END;
    IF TrR5 () # 0.9375 THEN Bad (6, 5, 7, 0) END;
    IF TrR6 () # 4.0 THEN Bad (7, 6, 6, 0) END;
    IF TrR7 () # (-52.0) THEN Bad (8, 7, 5, 0) END;
    IF TrR8 () # (-0.25) THEN Bad (9, 8, 4, 0) END;
    IF TrR9 () # 0.0 THEN Bad (10, 9, 6, 0) END;
    IF TrR10 () # (-8.6875) THEN Bad (11, 10, 7, 0) END;
    IF TrR11 () # 12.0 THEN Bad (12, 11, 7, 0) END;
    IF TrR12 () # (-1.09375) THEN Bad (13, 12, 6, 0) END;
    IF TrR13 () # (-1.5) THEN Bad (14, 13, 4, 0) END;
    IF TrR14 () # 2.75 THEN Bad (15, 14, 4, 0) END;
    IF TrR15 () # 15.5 THEN Bad (16, 15, 4, 0) END;
    IF TrR16 () # 9.0 THEN Bad (17, 16, 5, 0) END;
    IF TrR17 () # 23.0 THEN Bad (18, 17, 5, 0) END;
    IF TrR18 () # 3.0 THEN Bad (19, 18, 6, 0) END;
    IF TrR19 () # (-55.5) THEN Bad (20, 19, 6, 0) END;
    IF TrR20 () # 9.0 THEN Bad (21, 20, 7, 0) END;
    IF TrR21 () # 103.25 THEN Bad (22, 21, 7, 0) END;
    IF TrR22 () # (-1.25) THEN Bad (23, 22, 8, 0) END;
    IF TrR23 () # 36.5 THEN Bad (24, 23, 8, 0) END;
    IF TrR24 () # 3.625 THEN Bad (25, 24, 9, 0) END;
    IF TrR25 () # 3.875 THEN Bad (26, 25, 9, 0) END;
    IF TrR26 () # (-25.5) THEN Bad (27, 26, 10, 0) END;
    IF TrR27 () # (-3.5) THEN Bad (28, 27, 10, 0) END;
  END G1;

PROCEDURE G2 () =
  (* LONGREAL: the same trees *)
  BEGIN
    IF TrD0 () # 0.5D0 THEN Bad (29, 0, 4, 0) END;
    IF TrD1 () # (-19.34375D0) THEN Bad (30, 1, 7, 0) END;
    IF TrD2 () # 4.0D0 THEN Bad (31, 2, 5, 0) END;
    IF TrD3 () # (-0.2421875D0) THEN Bad (32, 3, 7, 0) END;
    IF TrD4 () # 0.0D0 THEN Bad (33, 4, 4, 0) END;
    IF TrD5 () # 0.9375D0 THEN Bad (34, 5, 7, 0) END;
    IF TrD6 () # 4.0D0 THEN Bad (35, 6, 6, 0) END;
    IF TrD7 () # (-52.0D0) THEN Bad (36, 7, 5, 0) END;
    IF TrD8 () # (-0.25D0) THEN Bad (37, 8, 4, 0) END;
    IF TrD9 () # 0.0D0 THEN Bad (38, 9, 6, 0) END;
    IF TrD10 () # (-8.6875D0) THEN Bad (39, 10, 7, 0) END;
    IF TrD11 () # 12.0D0 THEN Bad (40, 11, 7, 0) END;
    IF TrD12 () # (-1.09375D0) THEN Bad (41, 12, 6, 0) END;
    IF TrD13 () # (-1.5D0) THEN Bad (42, 13, 4, 0) END;
    IF TrD14 () # 2.75D0 THEN Bad (43, 14, 4, 0) END;
    IF TrD15 () # 15.5D0 THEN Bad (44, 15, 4, 0) END;
    IF TrD16 () # 9.0D0 THEN Bad (45, 16, 5, 0) END;
    IF TrD17 () # 23.0D0 THEN Bad (46, 17, 5, 0) END;
    IF TrD18 () # 3.0D0 THEN Bad (47, 18, 6, 0) END;
    IF TrD19 () # (-55.5D0) THEN Bad (48, 19, 6, 0) END;
    IF TrD20 () # 9.0D0 THEN Bad (49, 20, 7, 0) END;
    IF TrD21 () # 103.25D0 THEN Bad (50, 21, 7, 0) END;
    IF TrD22 () # (-1.25D0) THEN Bad (51, 22, 8, 0) END;
    IF TrD23 () # 36.5D0 THEN Bad (52, 23, 8, 0) END;
    IF TrD24 () # 3.625D0 THEN Bad (53, 24, 9, 0) END;
    IF TrD25 () # 3.875D0 THEN Bad (54, 25, 9, 0) END;
    IF TrD26 () # (-25.5D0) THEN Bad (55, 26, 10, 0) END;
    IF TrD27 () # (-3.5D0) THEN Bad (56, 27, 10, 0) END;
  END G2;

PROCEDURE G3 () =
  (* REAL compare matrix: parameters, globals, fields, elements *)
  BEGIN
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      FOR op := 0 TO 5 DO
        IF VPR (rv[i], rv[j], op) # Exp (i, j, op) THEN Bad (57, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      FOR op := 0 TO 5 DO
        IF BPR (rv[i], rv[j], op) # Exp (i, j, op) THEN Bad (58, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      gR1 := rv[i]; gR2 := rv[j];
      FOR op := 0 TO 5 DO
        IF VGR (op) # Exp (i, j, op) THEN Bad (59, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      gR1 := rv[i]; gR2 := rv[j];
      FOR op := 0 TO 5 DO
        IF BGR (op) # Exp (i, j, op) THEN Bad (60, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      recR.x := rv[i]; recR.y := rv[j];
      FOR op := 0 TO 5 DO
        IF VRR (prR, op) # Exp (i, j, op) THEN Bad (61, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      recR.x := rv[i]; recR.y := rv[j];
      FOR op := 0 TO 5 DO
        IF BRR (prR, op) # Exp (i, j, op) THEN Bad (62, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      FOR op := 0 TO 5 DO
        IF VIxR (i, j, op) # Exp (i, j, op) THEN Bad (63, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      FOR op := 0 TO 5 DO
        IF BIxR (i, j, op) # Exp (i, j, op) THEN Bad (64, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      FOR op := 0 TO 5 DO
        IF VPAR (rv[i], j, op) # Exp (i, j, op) THEN Bad (65, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      FOR op := 0 TO 5 DO
        IF BPAR (rv[i], j, op) # Exp (i, j, op) THEN Bad (66, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      FOR op := 0 TO 5 DO
        IF VAPR (i, rv[j], op) # Exp (i, j, op) THEN Bad (67, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      FOR op := 0 TO 5 DO
        IF BAPR (i, rv[j], op) # Exp (i, j, op) THEN Bad (68, i, j, op) END;
      END;
    END END;
  END G3;

PROCEDURE G4 () =
  (* REAL compare against constants on either side *)
  BEGIN
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSR1R (rv[i], op) # Exp (i, 1, op) THEN Bad (69, i, 1, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSR1R (rv[i], op) # Exp (i, 1, op) THEN Bad (70, i, 1, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSL1R (rv[i], op) # Exp (1, i, op) THEN Bad (71, i, 1, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSL1R (rv[i], op) # Exp (1, i, op) THEN Bad (72, i, 1, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSR2R (rv[i], op) # Exp (i, 2, op) THEN Bad (73, i, 2, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSR2R (rv[i], op) # Exp (i, 2, op) THEN Bad (74, i, 2, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSL2R (rv[i], op) # Exp (2, i, op) THEN Bad (75, i, 2, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSL2R (rv[i], op) # Exp (2, i, op) THEN Bad (76, i, 2, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSR4R (rv[i], op) # Exp (i, 4, op) THEN Bad (77, i, 4, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSR4R (rv[i], op) # Exp (i, 4, op) THEN Bad (78, i, 4, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSL4R (rv[i], op) # Exp (4, i, op) THEN Bad (79, i, 4, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSL4R (rv[i], op) # Exp (4, i, op) THEN Bad (80, i, 4, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSR5R (rv[i], op) # Exp (i, 5, op) THEN Bad (81, i, 5, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSR5R (rv[i], op) # Exp (i, 5, op) THEN Bad (82, i, 5, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSL5R (rv[i], op) # Exp (5, i, op) THEN Bad (83, i, 5, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSL5R (rv[i], op) # Exp (5, i, op) THEN Bad (84, i, 5, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSR7R (rv[i], op) # Exp (i, 7, op) THEN Bad (85, i, 7, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSR7R (rv[i], op) # Exp (i, 7, op) THEN Bad (86, i, 7, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSL7R (rv[i], op) # Exp (7, i, op) THEN Bad (87, i, 7, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSL7R (rv[i], op) # Exp (7, i, op) THEN Bad (88, i, 7, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSR9R (rv[i], op) # Exp (i, 9, op) THEN Bad (89, i, 9, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSR9R (rv[i], op) # Exp (i, 9, op) THEN Bad (90, i, 9, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSL9R (rv[i], op) # Exp (9, i, op) THEN Bad (91, i, 9, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSL9R (rv[i], op) # Exp (9, i, op) THEN Bad (92, i, 9, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSR10R (rv[i], op) # Exp (i, 10, op) THEN Bad (93, i, 10, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSR10R (rv[i], op) # Exp (i, 10, op) THEN Bad (94, i, 10, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSL10R (rv[i], op) # Exp (10, i, op) THEN Bad (95, i, 10, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSL10R (rv[i], op) # Exp (10, i, op) THEN Bad (96, i, 10, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSR12R (rv[i], op) # Exp (i, 12, op) THEN Bad (97, i, 12, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSR12R (rv[i], op) # Exp (i, 12, op) THEN Bad (98, i, 12, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSL12R (rv[i], op) # Exp (12, i, op) THEN Bad (99, i, 12, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSL12R (rv[i], op) # Exp (12, i, op) THEN Bad (100, i, 12, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSR13R (rv[i], op) # Exp (i, 13, op) THEN Bad (101, i, 13, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSR13R (rv[i], op) # Exp (i, 13, op) THEN Bad (102, i, 13, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSL13R (rv[i], op) # Exp (13, i, op) THEN Bad (103, i, 13, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSL13R (rv[i], op) # Exp (13, i, op) THEN Bad (104, i, 13, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSR14R (rv[i], op) # Exp (i, 14, op) THEN Bad (105, i, 14, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSR14R (rv[i], op) # Exp (i, 14, op) THEN Bad (106, i, 14, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF VSL14R (rv[i], op) # Exp (14, i, op) THEN Bad (107, i, 14, op) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR op := 0 TO 5 DO
      IF BSL14R (rv[i], op) # Exp (14, i, op) THEN Bad (108, i, 14, op) END;
    END END;
  END G4;

PROCEDURE G5 () =
  (* LONGREAL compare matrix: parameters, globals, fields, elements *)
  BEGIN
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      FOR op := 0 TO 5 DO
        IF VPD (dv[i], dv[j], op) # Exp (i, j, op) THEN Bad (109, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      FOR op := 0 TO 5 DO
        IF BPD (dv[i], dv[j], op) # Exp (i, j, op) THEN Bad (110, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      gD1 := dv[i]; gD2 := dv[j];
      FOR op := 0 TO 5 DO
        IF VGD (op) # Exp (i, j, op) THEN Bad (111, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      gD1 := dv[i]; gD2 := dv[j];
      FOR op := 0 TO 5 DO
        IF BGD (op) # Exp (i, j, op) THEN Bad (112, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      recD.x := dv[i]; recD.y := dv[j];
      FOR op := 0 TO 5 DO
        IF VRD (prD, op) # Exp (i, j, op) THEN Bad (113, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      recD.x := dv[i]; recD.y := dv[j];
      FOR op := 0 TO 5 DO
        IF BRD (prD, op) # Exp (i, j, op) THEN Bad (114, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      FOR op := 0 TO 5 DO
        IF VIxD (i, j, op) # Exp (i, j, op) THEN Bad (115, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      FOR op := 0 TO 5 DO
        IF BIxD (i, j, op) # Exp (i, j, op) THEN Bad (116, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      FOR op := 0 TO 5 DO
        IF VPAD (dv[i], j, op) # Exp (i, j, op) THEN Bad (117, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      FOR op := 0 TO 5 DO
        IF BPAD (dv[i], j, op) # Exp (i, j, op) THEN Bad (118, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      FOR op := 0 TO 5 DO
        IF VAPD (i, dv[j], op) # Exp (i, j, op) THEN Bad (119, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      FOR op := 0 TO 5 DO
        IF BAPD (i, dv[j], op) # Exp (i, j, op) THEN Bad (120, i, j, op) END;
      END;
    END END;
  END G5;

PROCEDURE G6 () =
  (* LONGREAL compare against constants on either side *)
  BEGIN
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSR2D (dv[i], op) # Exp (i, 2, op) THEN Bad (121, i, 2, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSR2D (dv[i], op) # Exp (i, 2, op) THEN Bad (122, i, 2, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSL2D (dv[i], op) # Exp (2, i, op) THEN Bad (123, i, 2, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSL2D (dv[i], op) # Exp (2, i, op) THEN Bad (124, i, 2, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSR4D (dv[i], op) # Exp (i, 4, op) THEN Bad (125, i, 4, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSR4D (dv[i], op) # Exp (i, 4, op) THEN Bad (126, i, 4, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSL4D (dv[i], op) # Exp (4, i, op) THEN Bad (127, i, 4, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSL4D (dv[i], op) # Exp (4, i, op) THEN Bad (128, i, 4, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSR5D (dv[i], op) # Exp (i, 5, op) THEN Bad (129, i, 5, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSR5D (dv[i], op) # Exp (i, 5, op) THEN Bad (130, i, 5, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSL5D (dv[i], op) # Exp (5, i, op) THEN Bad (131, i, 5, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSL5D (dv[i], op) # Exp (5, i, op) THEN Bad (132, i, 5, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSR7D (dv[i], op) # Exp (i, 7, op) THEN Bad (133, i, 7, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSR7D (dv[i], op) # Exp (i, 7, op) THEN Bad (134, i, 7, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSL7D (dv[i], op) # Exp (7, i, op) THEN Bad (135, i, 7, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSL7D (dv[i], op) # Exp (7, i, op) THEN Bad (136, i, 7, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSR9D (dv[i], op) # Exp (i, 9, op) THEN Bad (137, i, 9, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSR9D (dv[i], op) # Exp (i, 9, op) THEN Bad (138, i, 9, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSL9D (dv[i], op) # Exp (9, i, op) THEN Bad (139, i, 9, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSL9D (dv[i], op) # Exp (9, i, op) THEN Bad (140, i, 9, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSR10D (dv[i], op) # Exp (i, 10, op) THEN Bad (141, i, 10, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSR10D (dv[i], op) # Exp (i, 10, op) THEN Bad (142, i, 10, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSL10D (dv[i], op) # Exp (10, i, op) THEN Bad (143, i, 10, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSL10D (dv[i], op) # Exp (10, i, op) THEN Bad (144, i, 10, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSR12D (dv[i], op) # Exp (i, 12, op) THEN Bad (145, i, 12, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSR12D (dv[i], op) # Exp (i, 12, op) THEN Bad (146, i, 12, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSL12D (dv[i], op) # Exp (12, i, op) THEN Bad (147, i, 12, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSL12D (dv[i], op) # Exp (12, i, op) THEN Bad (148, i, 12, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSR13D (dv[i], op) # Exp (i, 13, op) THEN Bad (149, i, 13, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSR13D (dv[i], op) # Exp (i, 13, op) THEN Bad (150, i, 13, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSL13D (dv[i], op) # Exp (13, i, op) THEN Bad (151, i, 13, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSL13D (dv[i], op) # Exp (13, i, op) THEN Bad (152, i, 13, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSR14D (dv[i], op) # Exp (i, 14, op) THEN Bad (153, i, 14, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSR14D (dv[i], op) # Exp (i, 14, op) THEN Bad (154, i, 14, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF VSL14D (dv[i], op) # Exp (14, i, op) THEN Bad (155, i, 14, op) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR op := 0 TO 5 DO
      IF BSL14D (dv[i], op) # Exp (14, i, op) THEN Bad (156, i, 14, op) END;
    END END;
  END G6;

PROCEDURE G7 () =
  (* conversions: INTEGER, LONGINT, REAL, LONGREAL *)
  BEGIN
    sD := I2D (FIRST (INTEGER));  IF sD # (-2147483648.0D0) THEN Bad (157, 0, 0, 0) END;
    sD := I2D (LAST (INTEGER));  IF sD # 2147483647.0D0 THEN Bad (158, 1, 0, 0) END;
    sD := I2D (0);  IF sD # 0.0D0 THEN Bad (159, 2, 0, 0) END;
    sD := I2D (-1);  IF sD # (-1.0D0) THEN Bad (160, 3, 0, 0) END;
    sD := I2D (123456789);  IF sD # 123456789.0D0 THEN Bad (161, 4, 0, 0) END;
    sD := I2D (16777217);  IF sD # 16777217.0D0 THEN Bad (162, 5, 0, 0) END;
    sD := I2D (16777219);  IF sD # 16777219.0D0 THEN Bad (163, 6, 0, 0) END;
    sD := I2D (-16777217);  IF sD # (-16777217.0D0) THEN Bad (164, 7, 0, 0) END;
    sR := I2R (FIRST (INTEGER));  IF sR # (-2147483648.0) THEN Bad (165, 8, 0, 0) END;
    sR := I2R (LAST (INTEGER));  IF sR # 2147483648.0 THEN Bad (166, 9, 0, 0) END;
    sR := I2R (0);  IF sR # 0.0 THEN Bad (167, 10, 0, 0) END;
    sR := I2R (-1);  IF sR # (-1.0) THEN Bad (168, 11, 0, 0) END;
    sR := I2R (123456789);  IF sR # 123456792.0 THEN Bad (169, 12, 0, 0) END;
    sR := I2R (16777217);  IF sR # 16777216.0 THEN Bad (170, 13, 0, 0) END;
    sR := I2R (16777219);  IF sR # 16777220.0 THEN Bad (171, 14, 0, 0) END;
    sR := I2R (-16777217);  IF sR # (-16777216.0) THEN Bad (172, 15, 0, 0) END;
    sD := L2D (4294967296L);  IF sD # 4294967296.0D0 THEN Bad (173, 16, 0, 0) END;
    sD := L2D (4294967297L);  IF sD # 4294967297.0D0 THEN Bad (174, 17, 0, 0) END;
    sD := L2D (-4294967297L);  IF sD # (-4294967297.0D0) THEN Bad (175, 18, 0, 0) END;
    sD := L2D (1099511627776L);  IF sD # 1099511627776.0D0 THEN Bad (176, 19, 0, 0) END;
    sD := L2D (9007199254740993L);  IF sD # P2D (53) THEN Bad (177, 20, 0, 0) END;
    sD := L2D (9007199254740995L);  IF sD # (P2D (53) + 4.0D0) THEN Bad (178, 21, 0, 0) END;
    sD := L2D (LAST (LONGINT));  IF sD # P2D (63) THEN Bad (179, 22, 0, 0) END;
    sD := L2D (FIRST (LONGINT));  IF sD # -P2D (63) THEN Bad (180, 23, 0, 0) END;
    sD := L2D (-1L);  IF sD # (-1.0D0) THEN Bad (181, 24, 0, 0) END;
    sD := L2D (0L);  IF sD # 0.0D0 THEN Bad (182, 25, 0, 0) END;
    sR := L2R (4294967296L);  IF sR # 4294967296.0 THEN Bad (183, 26, 0, 0) END;
    sR := L2R (4294967297L);  IF sR # 4294967296.0 THEN Bad (184, 27, 0, 0) END;
    sR := L2R (-4294967297L);  IF sR # (-4294967296.0) THEN Bad (185, 28, 0, 0) END;
    sR := L2R (1099511627776L);  IF sR # 1099511627776.0 THEN Bad (186, 29, 0, 0) END;
    sR := L2R (9007199254740993L);  IF sR # P2R (53) THEN Bad (187, 30, 0, 0) END;
    sR := L2R (9007199254740995L);  IF sR # P2R (53) THEN Bad (188, 31, 0, 0) END;
    sR := L2R (LAST (LONGINT));  IF sR # P2R (63) THEN Bad (189, 32, 0, 0) END;
    sR := L2R (FIRST (LONGINT));  IF sR # -P2R (63) THEN Bad (190, 33, 0, 0) END;
    sR := L2R (-1L);  IF sR # (-1.0) THEN Bad (191, 34, 0, 0) END;
    sR := L2R (0L);  IF sR # 0.0 THEN Bad (192, 35, 0, 0) END;
    sD := R2D (rv[0]);  IF sD # dr0 THEN Bad (193, 36, 0, 0) END;
    sD := R2D (rv[1]);  IF sD # dr1 THEN Bad (194, 37, 0, 0) END;
    sD := R2D (rv[2]);  IF sD # dr2 THEN Bad (195, 38, 0, 0) END;
    sD := R2D (rv[3]);  IF sD # dr3 THEN Bad (196, 39, 0, 0) END;
    sD := R2D (rv[4]);  IF sD # dr4 THEN Bad (197, 40, 0, 0) END;
    sD := R2D (rv[5]);  IF sD # dr5 THEN Bad (198, 41, 0, 0) END;
    sD := R2D (rv[6]);  IF sD # dr6 THEN Bad (199, 42, 0, 0) END;
    sD := R2D (rv[7]);  IF sD # dr7 THEN Bad (200, 43, 0, 0) END;
    sD := R2D (rv[8]);  IF sD # dr8 THEN Bad (201, 44, 0, 0) END;
    sD := R2D (rv[9]);  IF sD # dr9 THEN Bad (202, 45, 0, 0) END;
    sD := R2D (rv[10]);  IF sD # dr10 THEN Bad (203, 46, 0, 0) END;
    sD := R2D (rv[11]);  IF sD # dr11 THEN Bad (204, 47, 0, 0) END;
    sD := R2D (rv[12]);  IF sD # dr12 THEN Bad (205, 48, 0, 0) END;
    sD := R2D (rv[13]);  IF sD # dr13 THEN Bad (206, 49, 0, 0) END;
    sD := R2D (rv[14]);  IF sD # dr14 THEN Bad (207, 50, 0, 0) END;
    sD := R2D (rv[15]);  IF sD # dr15 THEN Bad (208, 51, 0, 0) END;
    sR := D2R (1.0D0 + P2D (-24));  IF sR # 1.0 THEN Bad (209, 52, 0, 0) END;
    sR := D2R (1.0D0 + P2D (-24) + P2D (-40));  IF sR # (1.0 + P2R (-23)) THEN Bad (210, 53, 0, 0) END;
    sR := D2R (1.0D0 + P2D (-23));  IF sR # (1.0 + P2R (-23)) THEN Bad (211, 54, 0, 0) END;
    sR := D2R (-3.5D0);  IF sR # (-3.5) THEN Bad (212, 55, 0, 0) END;
    sR := D2R (P2D (60));  IF sR # P2R (60) THEN Bad (213, 56, 0, 0) END;
    sR := D2R (0.0D0);  IF sR # 0.0 THEN Bad (214, 57, 0, 0) END;
  END G7;

PROCEDURE G8 () =
  (* TRUNC FLOOR CEILING ROUND, and the FPU state afterwards *)
  BEGIN
    IF TruncD ((-2.75D0)) # -2 THEN Bad (215, 0, 0, 0) END;
    IF TruncD ((-2.5D0)) # -2 THEN Bad (215, 1, 0, 0) END;
    IF TruncD ((-2.25D0)) # -2 THEN Bad (215, 2, 0, 0) END;
    IF TruncD ((-1.0D0)) # -1 THEN Bad (215, 3, 0, 0) END;
    IF TruncD ((-0.75D0)) # 0 THEN Bad (215, 4, 0, 0) END;
    IF TruncD ((-0.5D0)) # 0 THEN Bad (215, 5, 0, 0) END;
    IF TruncD ((-0.25D0)) # 0 THEN Bad (215, 6, 0, 0) END;
    IF TruncD (0.0D0) # 0 THEN Bad (215, 7, 0, 0) END;
    IF TruncD (0.25D0) # 0 THEN Bad (215, 8, 0, 0) END;
    IF TruncD (0.5D0) # 0 THEN Bad (215, 9, 0, 0) END;
    IF TruncD (0.75D0) # 0 THEN Bad (215, 10, 0, 0) END;
    IF TruncD (1.0D0) # 1 THEN Bad (215, 11, 0, 0) END;
    IF TruncD (2.5D0) # 2 THEN Bad (215, 12, 0, 0) END;
    IF TruncD (2.75D0) # 2 THEN Bad (215, 13, 0, 0) END;
    IF TruncD (1000000.5D0) # 1000000 THEN Bad (215, 14, 0, 0) END;
    IF TruncD ((-1000000.5D0)) # -1000000 THEN Bad (215, 15, 0, 0) END;
    IF TruncD (2147483520.0D0) # 2147483520 THEN Bad (215, 16, 0, 0) END;
    IF TruncD ((-2147483520.0D0)) # -2147483520 THEN Bad (215, 17, 0, 0) END;
    IF RoundChk () # 0 THEN Bad (215, 99, RoundChk (), 0) END;
    IF FloorD ((-2.75D0)) # -3 THEN Bad (216, 0, 0, 0) END;
    IF FloorD ((-2.5D0)) # -3 THEN Bad (216, 1, 0, 0) END;
    IF FloorD ((-2.25D0)) # -3 THEN Bad (216, 2, 0, 0) END;
    IF FloorD ((-1.0D0)) # -1 THEN Bad (216, 3, 0, 0) END;
    IF FloorD ((-0.75D0)) # -1 THEN Bad (216, 4, 0, 0) END;
    IF FloorD ((-0.5D0)) # -1 THEN Bad (216, 5, 0, 0) END;
    IF FloorD ((-0.25D0)) # -1 THEN Bad (216, 6, 0, 0) END;
    IF FloorD (0.0D0) # 0 THEN Bad (216, 7, 0, 0) END;
    IF FloorD (0.25D0) # 0 THEN Bad (216, 8, 0, 0) END;
    IF FloorD (0.5D0) # 0 THEN Bad (216, 9, 0, 0) END;
    IF FloorD (0.75D0) # 0 THEN Bad (216, 10, 0, 0) END;
    IF FloorD (1.0D0) # 1 THEN Bad (216, 11, 0, 0) END;
    IF FloorD (2.5D0) # 2 THEN Bad (216, 12, 0, 0) END;
    IF FloorD (2.75D0) # 2 THEN Bad (216, 13, 0, 0) END;
    IF FloorD (1000000.5D0) # 1000000 THEN Bad (216, 14, 0, 0) END;
    IF FloorD ((-1000000.5D0)) # -1000001 THEN Bad (216, 15, 0, 0) END;
    IF FloorD (2147483520.0D0) # 2147483520 THEN Bad (216, 16, 0, 0) END;
    IF FloorD ((-2147483520.0D0)) # -2147483520 THEN Bad (216, 17, 0, 0) END;
    IF RoundChk () # 0 THEN Bad (216, 99, RoundChk (), 0) END;
    IF CeilD ((-2.75D0)) # -2 THEN Bad (217, 0, 0, 0) END;
    IF CeilD ((-2.5D0)) # -2 THEN Bad (217, 1, 0, 0) END;
    IF CeilD ((-2.25D0)) # -2 THEN Bad (217, 2, 0, 0) END;
    IF CeilD ((-1.0D0)) # -1 THEN Bad (217, 3, 0, 0) END;
    IF CeilD ((-0.75D0)) # 0 THEN Bad (217, 4, 0, 0) END;
    IF CeilD ((-0.5D0)) # 0 THEN Bad (217, 5, 0, 0) END;
    IF CeilD ((-0.25D0)) # 0 THEN Bad (217, 6, 0, 0) END;
    IF CeilD (0.0D0) # 0 THEN Bad (217, 7, 0, 0) END;
    IF CeilD (0.25D0) # 1 THEN Bad (217, 8, 0, 0) END;
    IF CeilD (0.5D0) # 1 THEN Bad (217, 9, 0, 0) END;
    IF CeilD (0.75D0) # 1 THEN Bad (217, 10, 0, 0) END;
    IF CeilD (1.0D0) # 1 THEN Bad (217, 11, 0, 0) END;
    IF CeilD (2.5D0) # 3 THEN Bad (217, 12, 0, 0) END;
    IF CeilD (2.75D0) # 3 THEN Bad (217, 13, 0, 0) END;
    IF CeilD (1000000.5D0) # 1000001 THEN Bad (217, 14, 0, 0) END;
    IF CeilD ((-1000000.5D0)) # -1000000 THEN Bad (217, 15, 0, 0) END;
    IF CeilD (2147483520.0D0) # 2147483520 THEN Bad (217, 16, 0, 0) END;
    IF CeilD ((-2147483520.0D0)) # -2147483520 THEN Bad (217, 17, 0, 0) END;
    IF RoundChk () # 0 THEN Bad (217, 99, RoundChk (), 0) END;
    IF RoundD ((-2.75D0)) # -3 THEN Bad (218, 0, 0, 0) END;
    IF RoundD ((-2.25D0)) # -2 THEN Bad (218, 2, 0, 0) END;
    IF RoundD ((-1.0D0)) # -1 THEN Bad (218, 3, 0, 0) END;
    IF RoundD ((-0.75D0)) # -1 THEN Bad (218, 4, 0, 0) END;
    IF RoundD ((-0.25D0)) # 0 THEN Bad (218, 6, 0, 0) END;
    IF RoundD (0.0D0) # 0 THEN Bad (218, 7, 0, 0) END;
    IF RoundD (0.25D0) # 0 THEN Bad (218, 8, 0, 0) END;
    IF RoundD (0.75D0) # 1 THEN Bad (218, 10, 0, 0) END;
    IF RoundD (1.0D0) # 1 THEN Bad (218, 11, 0, 0) END;
    IF RoundD (2.75D0) # 3 THEN Bad (218, 13, 0, 0) END;
    IF RoundD (2147483520.0D0) # 2147483520 THEN Bad (218, 16, 0, 0) END;
    IF RoundD ((-2147483520.0D0)) # -2147483520 THEN Bad (218, 17, 0, 0) END;
    IF RoundChk () # 0 THEN Bad (218, 99, RoundChk (), 0) END;
    IF TruncR ((-2.75)) # -2 THEN Bad (219, 0, 0, 0) END;
    IF TruncR ((-2.5)) # -2 THEN Bad (219, 1, 0, 0) END;
    IF TruncR ((-2.25)) # -2 THEN Bad (219, 2, 0, 0) END;
    IF TruncR ((-1.0)) # -1 THEN Bad (219, 3, 0, 0) END;
    IF TruncR ((-0.75)) # 0 THEN Bad (219, 4, 0, 0) END;
    IF TruncR ((-0.5)) # 0 THEN Bad (219, 5, 0, 0) END;
    IF TruncR ((-0.25)) # 0 THEN Bad (219, 6, 0, 0) END;
    IF TruncR (0.0) # 0 THEN Bad (219, 7, 0, 0) END;
    IF TruncR (0.25) # 0 THEN Bad (219, 8, 0, 0) END;
    IF TruncR (0.5) # 0 THEN Bad (219, 9, 0, 0) END;
    IF TruncR (0.75) # 0 THEN Bad (219, 10, 0, 0) END;
    IF TruncR (1.0) # 1 THEN Bad (219, 11, 0, 0) END;
    IF TruncR (2.5) # 2 THEN Bad (219, 12, 0, 0) END;
    IF TruncR (2.75) # 2 THEN Bad (219, 13, 0, 0) END;
    IF TruncR (1000000.5) # 1000000 THEN Bad (219, 14, 0, 0) END;
    IF TruncR ((-1000000.5)) # -1000000 THEN Bad (219, 15, 0, 0) END;
    IF TruncR (2147483520.0) # 2147483520 THEN Bad (219, 16, 0, 0) END;
    IF TruncR ((-2147483520.0)) # -2147483520 THEN Bad (219, 17, 0, 0) END;
    IF RoundChk () # 0 THEN Bad (219, 99, RoundChk (), 0) END;
    IF FloorR ((-2.75)) # -3 THEN Bad (220, 0, 0, 0) END;
    IF FloorR ((-2.5)) # -3 THEN Bad (220, 1, 0, 0) END;
    IF FloorR ((-2.25)) # -3 THEN Bad (220, 2, 0, 0) END;
    IF FloorR ((-1.0)) # -1 THEN Bad (220, 3, 0, 0) END;
    IF FloorR ((-0.75)) # -1 THEN Bad (220, 4, 0, 0) END;
    IF FloorR ((-0.5)) # -1 THEN Bad (220, 5, 0, 0) END;
    IF FloorR ((-0.25)) # -1 THEN Bad (220, 6, 0, 0) END;
    IF FloorR (0.0) # 0 THEN Bad (220, 7, 0, 0) END;
    IF FloorR (0.25) # 0 THEN Bad (220, 8, 0, 0) END;
    IF FloorR (0.5) # 0 THEN Bad (220, 9, 0, 0) END;
    IF FloorR (0.75) # 0 THEN Bad (220, 10, 0, 0) END;
    IF FloorR (1.0) # 1 THEN Bad (220, 11, 0, 0) END;
    IF FloorR (2.5) # 2 THEN Bad (220, 12, 0, 0) END;
    IF FloorR (2.75) # 2 THEN Bad (220, 13, 0, 0) END;
    IF FloorR (1000000.5) # 1000000 THEN Bad (220, 14, 0, 0) END;
    IF FloorR ((-1000000.5)) # -1000001 THEN Bad (220, 15, 0, 0) END;
    IF FloorR (2147483520.0) # 2147483520 THEN Bad (220, 16, 0, 0) END;
    IF FloorR ((-2147483520.0)) # -2147483520 THEN Bad (220, 17, 0, 0) END;
    IF RoundChk () # 0 THEN Bad (220, 99, RoundChk (), 0) END;
    IF CeilR ((-2.75)) # -2 THEN Bad (221, 0, 0, 0) END;
    IF CeilR ((-2.5)) # -2 THEN Bad (221, 1, 0, 0) END;
    IF CeilR ((-2.25)) # -2 THEN Bad (221, 2, 0, 0) END;
    IF CeilR ((-1.0)) # -1 THEN Bad (221, 3, 0, 0) END;
    IF CeilR ((-0.75)) # 0 THEN Bad (221, 4, 0, 0) END;
    IF CeilR ((-0.5)) # 0 THEN Bad (221, 5, 0, 0) END;
    IF CeilR ((-0.25)) # 0 THEN Bad (221, 6, 0, 0) END;
    IF CeilR (0.0) # 0 THEN Bad (221, 7, 0, 0) END;
    IF CeilR (0.25) # 1 THEN Bad (221, 8, 0, 0) END;
    IF CeilR (0.5) # 1 THEN Bad (221, 9, 0, 0) END;
    IF CeilR (0.75) # 1 THEN Bad (221, 10, 0, 0) END;
    IF CeilR (1.0) # 1 THEN Bad (221, 11, 0, 0) END;
    IF CeilR (2.5) # 3 THEN Bad (221, 12, 0, 0) END;
    IF CeilR (2.75) # 3 THEN Bad (221, 13, 0, 0) END;
    IF CeilR (1000000.5) # 1000001 THEN Bad (221, 14, 0, 0) END;
    IF CeilR ((-1000000.5)) # -1000000 THEN Bad (221, 15, 0, 0) END;
    IF CeilR (2147483520.0) # 2147483520 THEN Bad (221, 16, 0, 0) END;
    IF CeilR ((-2147483520.0)) # -2147483520 THEN Bad (221, 17, 0, 0) END;
    IF RoundChk () # 0 THEN Bad (221, 99, RoundChk (), 0) END;
    IF RoundR ((-2.75)) # -3 THEN Bad (222, 0, 0, 0) END;
    IF RoundR ((-2.25)) # -2 THEN Bad (222, 2, 0, 0) END;
    IF RoundR ((-1.0)) # -1 THEN Bad (222, 3, 0, 0) END;
    IF RoundR ((-0.75)) # -1 THEN Bad (222, 4, 0, 0) END;
    IF RoundR ((-0.25)) # 0 THEN Bad (222, 6, 0, 0) END;
    IF RoundR (0.0) # 0 THEN Bad (222, 7, 0, 0) END;
    IF RoundR (0.25) # 0 THEN Bad (222, 8, 0, 0) END;
    IF RoundR (0.75) # 1 THEN Bad (222, 10, 0, 0) END;
    IF RoundR (1.0) # 1 THEN Bad (222, 11, 0, 0) END;
    IF RoundR (2.75) # 3 THEN Bad (222, 13, 0, 0) END;
    IF RoundR (2147483520.0) # 2147483520 THEN Bad (222, 16, 0, 0) END;
    IF RoundR ((-2147483520.0)) # -2147483520 THEN Bad (222, 17, 0, 0) END;
    IF RoundChk () # 0 THEN Bad (222, 99, RoundChk (), 0) END;
  END G8;

PROCEDURE G9 () =
  (* calls: arguments, results, VAR, open arrays, nested, live x87 stack *)
  BEGIN
    IF MixA (3, 2.5D0, -2, 1.5, 0.25D0) # 4.25D0 THEN Bad (223, 0, 0, 0) END;
    IF MixA (-7, 0.5D0, 4, -0.25, 8.0D0) # (-12.5D0) THEN Bad (224, 0, 0, 0) END;
    IF Fact (10) # 3628800.0D0 THEN Bad (225, 0, 0, 0) END;
    IF Fact (15) # 1307674368000.0D0 THEN Bad (226, 0, 0, 0) END;
    IF FibR (20) # 6765.0 THEN Bad (227, 0, 0, 0) END;
    IF Apply (Dbl, 2.5D0) # 6.0D0 THEN Bad (228, 0, 0, 0) END;
    IF Outer (2.0D0) # 10.0D0 THEN Bad (229, 0, 0, 0) END;
    IF InExpr (1.5D0, 3.0D0, 0.5D0, 2.0D0) # 29.5D0 THEN Bad (230, 0, 0, 0) END;
    IF Sign (1.5D0, 2.5D0) # -1 THEN Bad (231, 0, 0, 0) END;
    IF Sign (2.5D0, 1.5D0) # 1 THEN Bad (232, 0, 0, 0) END;
    IF Sign (2.5D0, 2.5D0) # 0 THEN Bad (233, 0, 0, 0) END;
    swA := 1.5D0;  swB := -4.0D0;  Swap (swA, swB);
    IF swA # (-4.0D0) THEN Bad (234, 0, 0, 0) END;
    IF swB # 1.5D0 THEN Bad (235, 0, 0, 0) END;
    FOR i := 0 TO 9 DO arrD[i] := FLOAT (i, LONGREAL) * 0.5D0 END;
    IF SumA (arrD) # 22.5D0 THEN Bad (236, 0, 0, 0) END;
    IF SumA (SUBARRAY (arrD, 2, 3)) # 4.5D0 THEN Bad (237, 0, 0, 0) END;
    FOR i := 0 TO 9 DO arrR[i] := FLOAT (i, REAL) END;  ScaleR (arrR, 0.25);
    IF arrR[3] # 0.75 THEN Bad (238, 0, 0, 0) END;
    IF arrR[9] # 2.25 THEN Bad (239, 0, 0, 0) END;
    r3.a := 1.0D0;  r3.b := 2.5D0;  r3.c := 4.0D0;
    IF Sum3 (r3) # 11.0D0 THEN Bad (240, 0, 0, 0) END;
    r3b := r3;  r3b.b := 0.5D0;
    IF r3.b + r3b.b # 3.0D0 THEN Bad (241, 0, 0, 0) END;
  END G9;

PROCEDURE G10 () =
  (* MAX MIN ABS and negate, REAL and LONGREAL *)
  BEGIN
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      IF MaxPR (rv[i], rv[j]) # rv[MAX (i, j)] THEN Bad (242, i, j, 0) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      IF MinPR (rv[i], rv[j]) # rv[MIN (i, j)] THEN Bad (243, i, j, 0) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      gR1 := rv[i]; gR2 := rv[j];
      IF MaxGR () # rv[MAX (i, j)] THEN Bad (244, i, j, 0) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      gR1 := rv[i]; gR2 := rv[j];
      IF MinGR () # rv[MIN (i, j)] THEN Bad (245, i, j, 0) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      recR.x := rv[i]; recR.y := rv[j];
      IF MaxRR (prR) # rv[MAX (i, j)] THEN Bad (246, i, j, 0) END;
    END END;
    FOR i := 0 TO NR - 1 DO FOR j := 0 TO NR - 1 DO
      recR.x := rv[i]; recR.y := rv[j];
      IF MinRR (prR) # rv[MIN (i, j)] THEN Bad (247, i, j, 0) END;
    END END;
    FOR i := 0 TO NR - 1 DO
      IF AbsPR (rv[i]) # arv[i] THEN Bad (248, i, 0, 0) END;
    END;
    FOR i := 0 TO NR - 1 DO
      IF NegPR (rv[i]) # nrv[i] THEN Bad (249, i, 0, 0) END;
    END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      IF MaxPD (dv[i], dv[j]) # dv[MAX (i, j)] THEN Bad (250, i, j, 0) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      IF MinPD (dv[i], dv[j]) # dv[MIN (i, j)] THEN Bad (251, i, j, 0) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      gD1 := dv[i]; gD2 := dv[j];
      IF MaxGD () # dv[MAX (i, j)] THEN Bad (252, i, j, 0) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      gD1 := dv[i]; gD2 := dv[j];
      IF MinGD () # dv[MIN (i, j)] THEN Bad (253, i, j, 0) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      recD.x := dv[i]; recD.y := dv[j];
      IF MaxRD (prD) # dv[MAX (i, j)] THEN Bad (254, i, j, 0) END;
    END END;
    FOR i := 0 TO ND - 1 DO FOR j := 0 TO ND - 1 DO
      recD.x := dv[i]; recD.y := dv[j];
      IF MinRD (prD) # dv[MIN (i, j)] THEN Bad (255, i, j, 0) END;
    END END;
    FOR i := 0 TO ND - 1 DO
      IF AbsPD (dv[i]) # adv[i] THEN Bad (256, i, 0, 0) END;
    END;
    FOR i := 0 TO ND - 1 DO
      IF NegPD (dv[i]) # ndv[i] THEN Bad (257, i, 0, 0) END;
    END;
  END G10;

PROCEDURE G11 () =
  (* loops, accumulation, negative zero *)
  BEGIN
    IF Doubling () # 7 THEN Bad (258, 0, 0, 0) END;
    IF SumTo (100) # 5050.0D0 THEN Bad (259, 0, 0, 0) END;
    IF Halving () # 10 THEN Bad (260, 0, 0, 0) END;
    IF Climb () # 20 THEN Bad (261, 0, 0, 0) END;
    IF NegZero () # 0 THEN Bad (262, 0, 0, 0) END;
  END G11;

PROCEDURE G12 () =
  (* EXTENDED, a few operations *)
  BEGIN
    IF ExtT () # 0 THEN Bad (263, ExtT (), 0, 0) END;
  END G12;

BEGIN
  EVAL RTException.SetBackstop (Backstop);
  Init ();

  Begin (1);  G1 ();  Finish ();
  Begin (2);  G2 ();  Finish ();
  Begin (3);  G3 ();  Finish ();
  Begin (4);  G4 ();  Finish ();
  Begin (5);  G5 ();  Finish ();
  Begin (6);  G6 ();  Finish ();
  Begin (7);  G7 ();  Finish ();
  Begin (8);  G8 ();  Finish ();
  Begin (9);  G9 ();  Finish ();
  Begin (10);  G10 ();  Finish ();
  Begin (11);  G11 ();  Finish ();
  Begin (12);  G12 ();  Finish ();

  Ch ('D');  Ch ('O');  Ch ('N');  Ch ('E');  Ch ('\n');
  NanInfo ();
END Hello.
