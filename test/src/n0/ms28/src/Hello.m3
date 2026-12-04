(* ms28: the 64-bit compare sweep.

   Every ordered or equality compare of two 64-bit values in m3x86 ends in
   Codex86.compare_double (reached through binOp and immOp).  Five sites read
   its flags wrongly for signed ordered conditions (fixed earlier: docmp64br,
   docmp64set, docheck64, doabs,
   domaxmin).  The read found no further caller with the flaw, but this image
   does not rest on a reading: it drives every path that reaches
   compare_double, with a host-made oracle.

   The oracle.  Two tables hold the same twenty 64-bit patterns, chosen so
   that the high words are equal while the low words cross the signed
   boundary, the high words differ while the low words disagree, and the
   extremes are present.  sv is in ascending signed order and uv in ascending
   unsigned order, both sorted by the generator (gen28.py), not by the code
   under test.  The expected result of "sv[i] OP sv[j]" is the same compare
   done on the two indexes i and j, which are 32-bit INTEGERs.

   Each group runs all 20 x 20 pairs and all six operators, in value form
   (r := a OP b) and branch form (IF a OP b THEN ...), with the operands as
   parameters, globals, record fields through a pointer, array elements,
   a register against memory (a + gZ against a global, both orders), and an
   immediate on either side or against a register.  Unsigned groups use
   Long.LT/LE/GT/GE (Word64 compare); = and # are shared.  Further groups:
   FOR around the word boundaries, range checks at their bounds, INC/DEC of a
   subrange variable, MAX/MIN in every operand combination, and ABS.

   Output: "Tn:Y" for a group, or "Tn:N f<form> i<i> j<j> o<op>" naming the
   first failing form, the indexes (or the constant's index) and operator
   (0 < 1 <= 2 > 3 >= 4 = 5 #).  The form numbers are in the table below
   and in forms.txt.

   The module body also runs RTLinker's module-body initialisation and the
   exception runtime of ms27: the range-check groups catch the fault with
   an ELSE, as ms27's T8 does.

   Groups (and the form numbers each one uses; forms.txt names them):
     T1  forms   1-2   signed, value and branch, operands are parameters
     T2  forms   3-4   signed, operands are globals
     T3  forms   5-6   signed, operands are fields reached through a pointer
     T4  forms   7-12  signed, array elements and parameter-vs-element
     T5  forms  13-15  signed, WHILE and compound AND/OR/NOT forms
     T6  forms  16-19  signed, register against memory and memory against register
     T7  forms  20-59  signed, immediate on the right, operand in memory
     T8  forms  60-99  signed, immediate on the left, operand in memory
     T9  forms 100-139 signed, immediate on the right, operand in a register
     T10 forms 140-143 unsigned (Long.LT etc.), parameters and globals
     T11 forms 144-150 unsigned, pointer fields, array elements, WHILE and compound
     T12 forms 151-154 unsigned, register against memory and memory against register
     T13 forms 155-194 unsigned, immediate on the right, operand in memory
     T14 forms 195-234 unsigned, immediate on the left, operand in memory
     T15 forms 235-274 unsigned, immediate on the right, operand in a register
     T16 forms 275-276 FOR over LONGINT around the word boundaries, up and down
     T17 forms 277-277 range check, assignment to a subrange: lower and upper
     T18 forms 278-280 range check, one-sided subranges and a negative one
     T19 forms 281-283 INC and DEC of a subrange variable across the bounds
     T20 forms 284-290 MAX on LONGINT, operands in every combination
     T21 forms 291-297 MIN on LONGINT, operands in every combination
     T22 forms 298-417 MAX and MIN against an immediate, both sides and a register
     T23 forms 418-421 ABS on LONGINT (FIRST excluded: it overflows) *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot, Long, RT0, RTException;

CONST N = 20;

TYPE
  Rec = RECORD pad: INTEGER;  x, y: LONGINT END;
  PR  = UNTRACED REF Rec;
  Pos = [0L .. 5000000000L];
  Lo1 = [-4294967296L .. LAST (LONGINT)];
  Hi1 = [FIRST (LONGINT) .. 4294967295L];
  Neg = [-5000000000L .. -1L];

VAR
  sv, uv, av: ARRAY [0 .. N - 1] OF LONGINT;
  gA, gB, gZ: LONGINT;
  rec: Rec;
  pr: PR;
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

PROCEDURE Init () =
  BEGIN
    sv[0] := FIRST (LONGINT);
    sv[1] := -9223372036854775807L;
    sv[2] := -4294967297L;
    sv[3] := -4294967296L;
    sv[4] := -2147483649L;
    sv[5] := -2147483648L;
    sv[6] := -2L;
    sv[7] := -1L;
    sv[8] := 0L;
    sv[9] := 1L;
    sv[10] := 2147483647L;
    sv[11] := 2147483648L;
    sv[12] := 4294967295L;
    sv[13] := 4294967296L;
    sv[14] := 4294967297L;
    sv[15] := 6442450944L;
    sv[16] := 4611686018427387904L;
    sv[17] := 9223372034707292160L;
    sv[18] := 9223372036854775806L;
    sv[19] := LAST (LONGINT);
    uv[0] := 0L;
    uv[1] := 1L;
    uv[2] := 2147483647L;
    uv[3] := 2147483648L;
    uv[4] := 4294967295L;
    uv[5] := 4294967296L;
    uv[6] := 4294967297L;
    uv[7] := 6442450944L;
    uv[8] := 4611686018427387904L;
    uv[9] := 9223372034707292160L;
    uv[10] := 9223372036854775806L;
    uv[11] := LAST (LONGINT);
    uv[12] := FIRST (LONGINT);
    uv[13] := -9223372036854775807L;
    uv[14] := -4294967297L;
    uv[15] := -4294967296L;
    uv[16] := -2147483649L;
    uv[17] := -2147483648L;
    uv[18] := -2L;
    uv[19] := -1L;
    av[0] := LAST (LONGINT);
    av[1] := LAST (LONGINT);
    av[2] := 4294967297L;
    av[3] := 4294967296L;
    av[4] := 2147483649L;
    av[5] := 2147483648L;
    av[6] := 2L;
    av[7] := 1L;
    av[8] := 0L;
    av[9] := 1L;
    av[10] := 2147483647L;
    av[11] := 2147483648L;
    av[12] := 4294967295L;
    av[13] := 4294967296L;
    av[14] := 4294967297L;
    av[15] := 6442450944L;
    av[16] := 4611686018427387904L;
    av[17] := 9223372034707292160L;
    av[18] := 9223372036854775806L;
    av[19] := LAST (LONGINT);
    gZ := 0L;
    pr := LOOPHOLE (ADR (rec), PR);
  END Init;

PROCEDURE VP (a, b: LONGINT; op: INTEGER): BOOLEAN =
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
  END VP;

PROCEDURE BP (a, b: LONGINT; op: INTEGER): BOOLEAN =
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
  END BP;

PROCEDURE VG (op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := gA < gB
    | 1 => r := gA <= gB
    | 2 => r := gA > gB
    | 3 => r := gA >= gB
    | 4 => r := gA = gB
    | 5 => r := gA # gB
    ELSE r := FALSE
    END;
    RETURN r;
  END VG;

PROCEDURE BG (op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF gA < gB THEN RETURN TRUE END
    | 1 => IF gA <= gB THEN RETURN TRUE END
    | 2 => IF gA > gB THEN RETURN TRUE END
    | 3 => IF gA >= gB THEN RETURN TRUE END
    | 4 => IF gA = gB THEN RETURN TRUE END
    | 5 => IF gA # gB THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BG;

PROCEDURE VR (p: PR; op: INTEGER): BOOLEAN =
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
  END VR;

PROCEDURE BR (p: PR; op: INTEGER): BOOLEAN =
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
  END BR;

PROCEDURE VA (i, j: INTEGER; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := sv[i] < sv[j]
    | 1 => r := sv[i] <= sv[j]
    | 2 => r := sv[i] > sv[j]
    | 3 => r := sv[i] >= sv[j]
    | 4 => r := sv[i] = sv[j]
    | 5 => r := sv[i] # sv[j]
    ELSE r := FALSE
    END;
    RETURN r;
  END VA;

PROCEDURE BA (i, j: INTEGER; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF sv[i] < sv[j] THEN RETURN TRUE END
    | 1 => IF sv[i] <= sv[j] THEN RETURN TRUE END
    | 2 => IF sv[i] > sv[j] THEN RETURN TRUE END
    | 3 => IF sv[i] >= sv[j] THEN RETURN TRUE END
    | 4 => IF sv[i] = sv[j] THEN RETURN TRUE END
    | 5 => IF sv[i] # sv[j] THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BA;

PROCEDURE VPA (a: LONGINT; j: INTEGER; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < sv[j]
    | 1 => r := a <= sv[j]
    | 2 => r := a > sv[j]
    | 3 => r := a >= sv[j]
    | 4 => r := a = sv[j]
    | 5 => r := a # sv[j]
    ELSE r := FALSE
    END;
    RETURN r;
  END VPA;

PROCEDURE BPA (a: LONGINT; j: INTEGER; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < sv[j] THEN RETURN TRUE END
    | 1 => IF a <= sv[j] THEN RETURN TRUE END
    | 2 => IF a > sv[j] THEN RETURN TRUE END
    | 3 => IF a >= sv[j] THEN RETURN TRUE END
    | 4 => IF a = sv[j] THEN RETURN TRUE END
    | 5 => IF a # sv[j] THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BPA;

PROCEDURE VAP (i: INTEGER; b: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := sv[i] < b
    | 1 => r := sv[i] <= b
    | 2 => r := sv[i] > b
    | 3 => r := sv[i] >= b
    | 4 => r := sv[i] = b
    | 5 => r := sv[i] # b
    ELSE r := FALSE
    END;
    RETURN r;
  END VAP;

PROCEDURE BAP (i: INTEGER; b: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF sv[i] < b THEN RETURN TRUE END
    | 1 => IF sv[i] <= b THEN RETURN TRUE END
    | 2 => IF sv[i] > b THEN RETURN TRUE END
    | 3 => IF sv[i] >= b THEN RETURN TRUE END
    | 4 => IF sv[i] = b THEN RETURN TRUE END
    | 5 => IF sv[i] # b THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BAP;

PROCEDURE VRM (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < gB
    | 1 => r := a + gZ <= gB
    | 2 => r := a + gZ > gB
    | 3 => r := a + gZ >= gB
    | 4 => r := a + gZ = gB
    | 5 => r := a + gZ # gB
    ELSE r := FALSE
    END;
    RETURN r;
  END VRM;

PROCEDURE BRM (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < gB THEN RETURN TRUE END
    | 1 => IF a + gZ <= gB THEN RETURN TRUE END
    | 2 => IF a + gZ > gB THEN RETURN TRUE END
    | 3 => IF a + gZ >= gB THEN RETURN TRUE END
    | 4 => IF a + gZ = gB THEN RETURN TRUE END
    | 5 => IF a + gZ # gB THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BRM;

PROCEDURE VMR (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := gB < a + gZ
    | 1 => r := gB <= a + gZ
    | 2 => r := gB > a + gZ
    | 3 => r := gB >= a + gZ
    | 4 => r := gB = a + gZ
    | 5 => r := gB # a + gZ
    ELSE r := FALSE
    END;
    RETURN r;
  END VMR;

PROCEDURE BMR (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF gB < a + gZ THEN RETURN TRUE END
    | 1 => IF gB <= a + gZ THEN RETURN TRUE END
    | 2 => IF gB > a + gZ THEN RETURN TRUE END
    | 3 => IF gB >= a + gZ THEN RETURN TRUE END
    | 4 => IF gB = a + gZ THEN RETURN TRUE END
    | 5 => IF gB # a + gZ THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BMR;

PROCEDURE VUP (a, b: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, b)
    | 1 => r := Long.LE (a, b)
    | 2 => r := Long.GT (a, b)
    | 3 => r := Long.GE (a, b)
    | 4 => r := a = b
    | 5 => r := a # b
    ELSE r := FALSE
    END;
    RETURN r;
  END VUP;

PROCEDURE BUP (a, b: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, b) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, b) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, b) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, b) THEN RETURN TRUE END
    | 4 => IF a = b THEN RETURN TRUE END
    | 5 => IF a # b THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUP;

PROCEDURE VUG (op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (gA, gB)
    | 1 => r := Long.LE (gA, gB)
    | 2 => r := Long.GT (gA, gB)
    | 3 => r := Long.GE (gA, gB)
    | 4 => r := gA = gB
    | 5 => r := gA # gB
    ELSE r := FALSE
    END;
    RETURN r;
  END VUG;

PROCEDURE BUG (op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (gA, gB) THEN RETURN TRUE END
    | 1 => IF Long.LE (gA, gB) THEN RETURN TRUE END
    | 2 => IF Long.GT (gA, gB) THEN RETURN TRUE END
    | 3 => IF Long.GE (gA, gB) THEN RETURN TRUE END
    | 4 => IF gA = gB THEN RETURN TRUE END
    | 5 => IF gA # gB THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUG;

PROCEDURE VUR (p: PR; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (p.x, p.y)
    | 1 => r := Long.LE (p.x, p.y)
    | 2 => r := Long.GT (p.x, p.y)
    | 3 => r := Long.GE (p.x, p.y)
    | 4 => r := p.x = p.y
    | 5 => r := p.x # p.y
    ELSE r := FALSE
    END;
    RETURN r;
  END VUR;

PROCEDURE BUR (p: PR; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (p.x, p.y) THEN RETURN TRUE END
    | 1 => IF Long.LE (p.x, p.y) THEN RETURN TRUE END
    | 2 => IF Long.GT (p.x, p.y) THEN RETURN TRUE END
    | 3 => IF Long.GE (p.x, p.y) THEN RETURN TRUE END
    | 4 => IF p.x = p.y THEN RETURN TRUE END
    | 5 => IF p.x # p.y THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUR;

PROCEDURE VUA (i, j: INTEGER; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (uv[i], uv[j])
    | 1 => r := Long.LE (uv[i], uv[j])
    | 2 => r := Long.GT (uv[i], uv[j])
    | 3 => r := Long.GE (uv[i], uv[j])
    | 4 => r := uv[i] = uv[j]
    | 5 => r := uv[i] # uv[j]
    ELSE r := FALSE
    END;
    RETURN r;
  END VUA;

PROCEDURE BUA (i, j: INTEGER; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (uv[i], uv[j]) THEN RETURN TRUE END
    | 1 => IF Long.LE (uv[i], uv[j]) THEN RETURN TRUE END
    | 2 => IF Long.GT (uv[i], uv[j]) THEN RETURN TRUE END
    | 3 => IF Long.GE (uv[i], uv[j]) THEN RETURN TRUE END
    | 4 => IF uv[i] = uv[j] THEN RETURN TRUE END
    | 5 => IF uv[i] # uv[j] THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUA;

PROCEDURE VURM (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, gB)
    | 1 => r := Long.LE (a + gZ, gB)
    | 2 => r := Long.GT (a + gZ, gB)
    | 3 => r := Long.GE (a + gZ, gB)
    | 4 => r := a + gZ = gB
    | 5 => r := a + gZ # gB
    ELSE r := FALSE
    END;
    RETURN r;
  END VURM;

PROCEDURE BURM (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, gB) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, gB) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, gB) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, gB) THEN RETURN TRUE END
    | 4 => IF a + gZ = gB THEN RETURN TRUE END
    | 5 => IF a + gZ # gB THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BURM;

PROCEDURE VUMR (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (gB, a + gZ)
    | 1 => r := Long.LE (gB, a + gZ)
    | 2 => r := Long.GT (gB, a + gZ)
    | 3 => r := Long.GE (gB, a + gZ)
    | 4 => r := gB = a + gZ
    | 5 => r := gB # a + gZ
    ELSE r := FALSE
    END;
    RETURN r;
  END VUMR;

PROCEDURE BUMR (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (gB, a + gZ) THEN RETURN TRUE END
    | 1 => IF Long.LE (gB, a + gZ) THEN RETURN TRUE END
    | 2 => IF Long.GT (gB, a + gZ) THEN RETURN TRUE END
    | 3 => IF Long.GE (gB, a + gZ) THEN RETURN TRUE END
    | 4 => IF gB = a + gZ THEN RETURN TRUE END
    | 5 => IF gB # a + gZ THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUMR;

PROCEDURE WhileP (a, b: LONGINT; op: INTEGER): BOOLEAN =
  VAR r := FALSE;
  BEGIN
    CASE op OF
    | 0 => WHILE a < b DO r := TRUE; EXIT END
    | 1 => WHILE a <= b DO r := TRUE; EXIT END
    | 2 => WHILE a > b DO r := TRUE; EXIT END
    | 3 => WHILE a >= b DO r := TRUE; EXIT END
    | 4 => WHILE a = b DO r := TRUE; EXIT END
    | 5 => WHILE a # b DO r := TRUE; EXIT END
    ELSE
    END;
    RETURN r;
  END WhileP;

PROCEDURE WhileU (a, b: LONGINT; op: INTEGER): BOOLEAN =
  VAR r := FALSE;
  BEGIN
    CASE op OF
    | 0 => WHILE Long.LT (a, b) DO r := TRUE; EXIT END
    | 1 => WHILE Long.LE (a, b) DO r := TRUE; EXIT END
    | 2 => WHILE Long.GT (a, b) DO r := TRUE; EXIT END
    | 3 => WHILE Long.GE (a, b) DO r := TRUE; EXIT END
    | 4 => WHILE a = b DO r := TRUE; EXIT END
    | 5 => WHILE a # b DO r := TRUE; EXIT END
    ELSE
    END;
    RETURN r;
  END WhileU;

PROCEDURE VCP (a, b: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (a <= b) AND (a # b)
    | 1 => r := (a < b) OR (a = b)
    | 2 => r := NOT (a <= b)
    | 3 => r := NOT (a < b)
    | 4 => r := (a <= b) AND (a >= b)
    | 5 => r := (a < b) OR (a > b)
    ELSE r := FALSE
    END;
    RETURN r;
  END VCP;

PROCEDURE BCP (a, b: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (a <= b) AND (a # b) THEN RETURN TRUE END
    | 1 => IF (a < b) OR (a = b) THEN RETURN TRUE END
    | 2 => IF NOT (a <= b) THEN RETURN TRUE END
    | 3 => IF NOT (a < b) THEN RETURN TRUE END
    | 4 => IF (a <= b) AND (a >= b) THEN RETURN TRUE END
    | 5 => IF (a < b) OR (a > b) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BCP;

PROCEDURE VUCP (a, b: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LE (a, b) AND (a # b)
    | 1 => r := Long.LT (a, b) OR (a = b)
    | 2 => r := NOT Long.LE (a, b)
    | 3 => r := NOT Long.LT (a, b)
    | 4 => r := Long.LE (a, b) AND Long.GE (a, b)
    | 5 => r := Long.LT (a, b) OR Long.GT (a, b)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUCP;

PROCEDURE BUCP (a, b: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LE (a, b) AND (a # b) THEN RETURN TRUE END
    | 1 => IF Long.LT (a, b) OR (a = b) THEN RETURN TRUE END
    | 2 => IF NOT Long.LE (a, b) THEN RETURN TRUE END
    | 3 => IF NOT Long.LT (a, b) THEN RETURN TRUE END
    | 4 => IF Long.LE (a, b) AND Long.GE (a, b) THEN RETURN TRUE END
    | 5 => IF Long.LT (a, b) OR Long.GT (a, b) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUCP;

PROCEDURE VSR0 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < FIRST (LONGINT)
    | 1 => r := a <= FIRST (LONGINT)
    | 2 => r := a > FIRST (LONGINT)
    | 3 => r := a >= FIRST (LONGINT)
    | 4 => r := a = FIRST (LONGINT)
    | 5 => r := a # FIRST (LONGINT)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR0;

PROCEDURE BSR0 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < FIRST (LONGINT) THEN RETURN TRUE END
    | 1 => IF a <= FIRST (LONGINT) THEN RETURN TRUE END
    | 2 => IF a > FIRST (LONGINT) THEN RETURN TRUE END
    | 3 => IF a >= FIRST (LONGINT) THEN RETURN TRUE END
    | 4 => IF a = FIRST (LONGINT) THEN RETURN TRUE END
    | 5 => IF a # FIRST (LONGINT) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR0;

PROCEDURE VSL0 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := FIRST (LONGINT) < a
    | 1 => r := FIRST (LONGINT) <= a
    | 2 => r := FIRST (LONGINT) > a
    | 3 => r := FIRST (LONGINT) >= a
    | 4 => r := FIRST (LONGINT) = a
    | 5 => r := FIRST (LONGINT) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL0;

PROCEDURE BSL0 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF FIRST (LONGINT) < a THEN RETURN TRUE END
    | 1 => IF FIRST (LONGINT) <= a THEN RETURN TRUE END
    | 2 => IF FIRST (LONGINT) > a THEN RETURN TRUE END
    | 3 => IF FIRST (LONGINT) >= a THEN RETURN TRUE END
    | 4 => IF FIRST (LONGINT) = a THEN RETURN TRUE END
    | 5 => IF FIRST (LONGINT) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL0;

PROCEDURE VSX0 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < FIRST (LONGINT)
    | 1 => r := a + gZ <= FIRST (LONGINT)
    | 2 => r := a + gZ > FIRST (LONGINT)
    | 3 => r := a + gZ >= FIRST (LONGINT)
    | 4 => r := a + gZ = FIRST (LONGINT)
    | 5 => r := a + gZ # FIRST (LONGINT)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX0;

PROCEDURE BSX0 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < FIRST (LONGINT) THEN RETURN TRUE END
    | 1 => IF a + gZ <= FIRST (LONGINT) THEN RETURN TRUE END
    | 2 => IF a + gZ > FIRST (LONGINT) THEN RETURN TRUE END
    | 3 => IF a + gZ >= FIRST (LONGINT) THEN RETURN TRUE END
    | 4 => IF a + gZ = FIRST (LONGINT) THEN RETURN TRUE END
    | 5 => IF a + gZ # FIRST (LONGINT) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX0;

PROCEDURE VUI0 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, 0L)
    | 1 => r := Long.LE (a, 0L)
    | 2 => r := Long.GT (a, 0L)
    | 3 => r := Long.GE (a, 0L)
    | 4 => r := a = 0L
    | 5 => r := a # 0L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI0;

PROCEDURE BUI0 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, 0L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, 0L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, 0L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, 0L) THEN RETURN TRUE END
    | 4 => IF a = 0L THEN RETURN TRUE END
    | 5 => IF a # 0L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI0;

PROCEDURE VUL0 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (0L, a)
    | 1 => r := Long.LE (0L, a)
    | 2 => r := Long.GT (0L, a)
    | 3 => r := Long.GE (0L, a)
    | 4 => r := 0L = a
    | 5 => r := 0L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL0;

PROCEDURE BUL0 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (0L, a) THEN RETURN TRUE END
    | 1 => IF Long.LE (0L, a) THEN RETURN TRUE END
    | 2 => IF Long.GT (0L, a) THEN RETURN TRUE END
    | 3 => IF Long.GE (0L, a) THEN RETURN TRUE END
    | 4 => IF 0L = a THEN RETURN TRUE END
    | 5 => IF 0L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL0;

PROCEDURE VUX0 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, 0L)
    | 1 => r := Long.LE (a + gZ, 0L)
    | 2 => r := Long.GT (a + gZ, 0L)
    | 3 => r := Long.GE (a + gZ, 0L)
    | 4 => r := a + gZ = 0L
    | 5 => r := a + gZ # 0L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX0;

PROCEDURE BUX0 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, 0L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, 0L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, 0L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, 0L) THEN RETURN TRUE END
    | 4 => IF a + gZ = 0L THEN RETURN TRUE END
    | 5 => IF a + gZ # 0L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX0;

PROCEDURE VSR1 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-9223372036854775807L)
    | 1 => r := a <= (-9223372036854775807L)
    | 2 => r := a > (-9223372036854775807L)
    | 3 => r := a >= (-9223372036854775807L)
    | 4 => r := a = (-9223372036854775807L)
    | 5 => r := a # (-9223372036854775807L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR1;

PROCEDURE BSR1 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-9223372036854775807L) THEN RETURN TRUE END
    | 1 => IF a <= (-9223372036854775807L) THEN RETURN TRUE END
    | 2 => IF a > (-9223372036854775807L) THEN RETURN TRUE END
    | 3 => IF a >= (-9223372036854775807L) THEN RETURN TRUE END
    | 4 => IF a = (-9223372036854775807L) THEN RETURN TRUE END
    | 5 => IF a # (-9223372036854775807L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR1;

PROCEDURE VSL1 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-9223372036854775807L) < a
    | 1 => r := (-9223372036854775807L) <= a
    | 2 => r := (-9223372036854775807L) > a
    | 3 => r := (-9223372036854775807L) >= a
    | 4 => r := (-9223372036854775807L) = a
    | 5 => r := (-9223372036854775807L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL1;

PROCEDURE BSL1 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-9223372036854775807L) < a THEN RETURN TRUE END
    | 1 => IF (-9223372036854775807L) <= a THEN RETURN TRUE END
    | 2 => IF (-9223372036854775807L) > a THEN RETURN TRUE END
    | 3 => IF (-9223372036854775807L) >= a THEN RETURN TRUE END
    | 4 => IF (-9223372036854775807L) = a THEN RETURN TRUE END
    | 5 => IF (-9223372036854775807L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL1;

PROCEDURE VSX1 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < (-9223372036854775807L)
    | 1 => r := a + gZ <= (-9223372036854775807L)
    | 2 => r := a + gZ > (-9223372036854775807L)
    | 3 => r := a + gZ >= (-9223372036854775807L)
    | 4 => r := a + gZ = (-9223372036854775807L)
    | 5 => r := a + gZ # (-9223372036854775807L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX1;

PROCEDURE BSX1 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < (-9223372036854775807L) THEN RETURN TRUE END
    | 1 => IF a + gZ <= (-9223372036854775807L) THEN RETURN TRUE END
    | 2 => IF a + gZ > (-9223372036854775807L) THEN RETURN TRUE END
    | 3 => IF a + gZ >= (-9223372036854775807L) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-9223372036854775807L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-9223372036854775807L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX1;

PROCEDURE VUI1 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, 1L)
    | 1 => r := Long.LE (a, 1L)
    | 2 => r := Long.GT (a, 1L)
    | 3 => r := Long.GE (a, 1L)
    | 4 => r := a = 1L
    | 5 => r := a # 1L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI1;

PROCEDURE BUI1 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, 1L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, 1L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, 1L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, 1L) THEN RETURN TRUE END
    | 4 => IF a = 1L THEN RETURN TRUE END
    | 5 => IF a # 1L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI1;

PROCEDURE VUL1 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (1L, a)
    | 1 => r := Long.LE (1L, a)
    | 2 => r := Long.GT (1L, a)
    | 3 => r := Long.GE (1L, a)
    | 4 => r := 1L = a
    | 5 => r := 1L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL1;

PROCEDURE BUL1 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (1L, a) THEN RETURN TRUE END
    | 1 => IF Long.LE (1L, a) THEN RETURN TRUE END
    | 2 => IF Long.GT (1L, a) THEN RETURN TRUE END
    | 3 => IF Long.GE (1L, a) THEN RETURN TRUE END
    | 4 => IF 1L = a THEN RETURN TRUE END
    | 5 => IF 1L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL1;

PROCEDURE VUX1 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, 1L)
    | 1 => r := Long.LE (a + gZ, 1L)
    | 2 => r := Long.GT (a + gZ, 1L)
    | 3 => r := Long.GE (a + gZ, 1L)
    | 4 => r := a + gZ = 1L
    | 5 => r := a + gZ # 1L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX1;

PROCEDURE BUX1 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, 1L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, 1L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, 1L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, 1L) THEN RETURN TRUE END
    | 4 => IF a + gZ = 1L THEN RETURN TRUE END
    | 5 => IF a + gZ # 1L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX1;

PROCEDURE VSR2 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-4294967297L)
    | 1 => r := a <= (-4294967297L)
    | 2 => r := a > (-4294967297L)
    | 3 => r := a >= (-4294967297L)
    | 4 => r := a = (-4294967297L)
    | 5 => r := a # (-4294967297L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR2;

PROCEDURE BSR2 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-4294967297L) THEN RETURN TRUE END
    | 1 => IF a <= (-4294967297L) THEN RETURN TRUE END
    | 2 => IF a > (-4294967297L) THEN RETURN TRUE END
    | 3 => IF a >= (-4294967297L) THEN RETURN TRUE END
    | 4 => IF a = (-4294967297L) THEN RETURN TRUE END
    | 5 => IF a # (-4294967297L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR2;

PROCEDURE VSL2 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-4294967297L) < a
    | 1 => r := (-4294967297L) <= a
    | 2 => r := (-4294967297L) > a
    | 3 => r := (-4294967297L) >= a
    | 4 => r := (-4294967297L) = a
    | 5 => r := (-4294967297L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL2;

PROCEDURE BSL2 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-4294967297L) < a THEN RETURN TRUE END
    | 1 => IF (-4294967297L) <= a THEN RETURN TRUE END
    | 2 => IF (-4294967297L) > a THEN RETURN TRUE END
    | 3 => IF (-4294967297L) >= a THEN RETURN TRUE END
    | 4 => IF (-4294967297L) = a THEN RETURN TRUE END
    | 5 => IF (-4294967297L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL2;

PROCEDURE VSX2 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < (-4294967297L)
    | 1 => r := a + gZ <= (-4294967297L)
    | 2 => r := a + gZ > (-4294967297L)
    | 3 => r := a + gZ >= (-4294967297L)
    | 4 => r := a + gZ = (-4294967297L)
    | 5 => r := a + gZ # (-4294967297L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX2;

PROCEDURE BSX2 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < (-4294967297L) THEN RETURN TRUE END
    | 1 => IF a + gZ <= (-4294967297L) THEN RETURN TRUE END
    | 2 => IF a + gZ > (-4294967297L) THEN RETURN TRUE END
    | 3 => IF a + gZ >= (-4294967297L) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-4294967297L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-4294967297L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX2;

PROCEDURE VUI2 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, 2147483647L)
    | 1 => r := Long.LE (a, 2147483647L)
    | 2 => r := Long.GT (a, 2147483647L)
    | 3 => r := Long.GE (a, 2147483647L)
    | 4 => r := a = 2147483647L
    | 5 => r := a # 2147483647L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI2;

PROCEDURE BUI2 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, 2147483647L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, 2147483647L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, 2147483647L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, 2147483647L) THEN RETURN TRUE END
    | 4 => IF a = 2147483647L THEN RETURN TRUE END
    | 5 => IF a # 2147483647L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI2;

PROCEDURE VUL2 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (2147483647L, a)
    | 1 => r := Long.LE (2147483647L, a)
    | 2 => r := Long.GT (2147483647L, a)
    | 3 => r := Long.GE (2147483647L, a)
    | 4 => r := 2147483647L = a
    | 5 => r := 2147483647L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL2;

PROCEDURE BUL2 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (2147483647L, a) THEN RETURN TRUE END
    | 1 => IF Long.LE (2147483647L, a) THEN RETURN TRUE END
    | 2 => IF Long.GT (2147483647L, a) THEN RETURN TRUE END
    | 3 => IF Long.GE (2147483647L, a) THEN RETURN TRUE END
    | 4 => IF 2147483647L = a THEN RETURN TRUE END
    | 5 => IF 2147483647L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL2;

PROCEDURE VUX2 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, 2147483647L)
    | 1 => r := Long.LE (a + gZ, 2147483647L)
    | 2 => r := Long.GT (a + gZ, 2147483647L)
    | 3 => r := Long.GE (a + gZ, 2147483647L)
    | 4 => r := a + gZ = 2147483647L
    | 5 => r := a + gZ # 2147483647L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX2;

PROCEDURE BUX2 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, 2147483647L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, 2147483647L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, 2147483647L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, 2147483647L) THEN RETURN TRUE END
    | 4 => IF a + gZ = 2147483647L THEN RETURN TRUE END
    | 5 => IF a + gZ # 2147483647L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX2;

PROCEDURE VSR3 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-4294967296L)
    | 1 => r := a <= (-4294967296L)
    | 2 => r := a > (-4294967296L)
    | 3 => r := a >= (-4294967296L)
    | 4 => r := a = (-4294967296L)
    | 5 => r := a # (-4294967296L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR3;

PROCEDURE BSR3 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-4294967296L) THEN RETURN TRUE END
    | 1 => IF a <= (-4294967296L) THEN RETURN TRUE END
    | 2 => IF a > (-4294967296L) THEN RETURN TRUE END
    | 3 => IF a >= (-4294967296L) THEN RETURN TRUE END
    | 4 => IF a = (-4294967296L) THEN RETURN TRUE END
    | 5 => IF a # (-4294967296L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR3;

PROCEDURE VSL3 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-4294967296L) < a
    | 1 => r := (-4294967296L) <= a
    | 2 => r := (-4294967296L) > a
    | 3 => r := (-4294967296L) >= a
    | 4 => r := (-4294967296L) = a
    | 5 => r := (-4294967296L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL3;

PROCEDURE BSL3 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-4294967296L) < a THEN RETURN TRUE END
    | 1 => IF (-4294967296L) <= a THEN RETURN TRUE END
    | 2 => IF (-4294967296L) > a THEN RETURN TRUE END
    | 3 => IF (-4294967296L) >= a THEN RETURN TRUE END
    | 4 => IF (-4294967296L) = a THEN RETURN TRUE END
    | 5 => IF (-4294967296L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL3;

PROCEDURE VSX3 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < (-4294967296L)
    | 1 => r := a + gZ <= (-4294967296L)
    | 2 => r := a + gZ > (-4294967296L)
    | 3 => r := a + gZ >= (-4294967296L)
    | 4 => r := a + gZ = (-4294967296L)
    | 5 => r := a + gZ # (-4294967296L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX3;

PROCEDURE BSX3 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < (-4294967296L) THEN RETURN TRUE END
    | 1 => IF a + gZ <= (-4294967296L) THEN RETURN TRUE END
    | 2 => IF a + gZ > (-4294967296L) THEN RETURN TRUE END
    | 3 => IF a + gZ >= (-4294967296L) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-4294967296L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-4294967296L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX3;

PROCEDURE VUI3 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, 2147483648L)
    | 1 => r := Long.LE (a, 2147483648L)
    | 2 => r := Long.GT (a, 2147483648L)
    | 3 => r := Long.GE (a, 2147483648L)
    | 4 => r := a = 2147483648L
    | 5 => r := a # 2147483648L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI3;

PROCEDURE BUI3 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, 2147483648L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, 2147483648L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, 2147483648L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, 2147483648L) THEN RETURN TRUE END
    | 4 => IF a = 2147483648L THEN RETURN TRUE END
    | 5 => IF a # 2147483648L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI3;

PROCEDURE VUL3 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (2147483648L, a)
    | 1 => r := Long.LE (2147483648L, a)
    | 2 => r := Long.GT (2147483648L, a)
    | 3 => r := Long.GE (2147483648L, a)
    | 4 => r := 2147483648L = a
    | 5 => r := 2147483648L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL3;

PROCEDURE BUL3 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (2147483648L, a) THEN RETURN TRUE END
    | 1 => IF Long.LE (2147483648L, a) THEN RETURN TRUE END
    | 2 => IF Long.GT (2147483648L, a) THEN RETURN TRUE END
    | 3 => IF Long.GE (2147483648L, a) THEN RETURN TRUE END
    | 4 => IF 2147483648L = a THEN RETURN TRUE END
    | 5 => IF 2147483648L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL3;

PROCEDURE VUX3 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, 2147483648L)
    | 1 => r := Long.LE (a + gZ, 2147483648L)
    | 2 => r := Long.GT (a + gZ, 2147483648L)
    | 3 => r := Long.GE (a + gZ, 2147483648L)
    | 4 => r := a + gZ = 2147483648L
    | 5 => r := a + gZ # 2147483648L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX3;

PROCEDURE BUX3 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, 2147483648L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, 2147483648L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, 2147483648L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, 2147483648L) THEN RETURN TRUE END
    | 4 => IF a + gZ = 2147483648L THEN RETURN TRUE END
    | 5 => IF a + gZ # 2147483648L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX3;

PROCEDURE VSR4 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-2147483649L)
    | 1 => r := a <= (-2147483649L)
    | 2 => r := a > (-2147483649L)
    | 3 => r := a >= (-2147483649L)
    | 4 => r := a = (-2147483649L)
    | 5 => r := a # (-2147483649L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR4;

PROCEDURE BSR4 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-2147483649L) THEN RETURN TRUE END
    | 1 => IF a <= (-2147483649L) THEN RETURN TRUE END
    | 2 => IF a > (-2147483649L) THEN RETURN TRUE END
    | 3 => IF a >= (-2147483649L) THEN RETURN TRUE END
    | 4 => IF a = (-2147483649L) THEN RETURN TRUE END
    | 5 => IF a # (-2147483649L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR4;

PROCEDURE VSL4 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-2147483649L) < a
    | 1 => r := (-2147483649L) <= a
    | 2 => r := (-2147483649L) > a
    | 3 => r := (-2147483649L) >= a
    | 4 => r := (-2147483649L) = a
    | 5 => r := (-2147483649L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL4;

PROCEDURE BSL4 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-2147483649L) < a THEN RETURN TRUE END
    | 1 => IF (-2147483649L) <= a THEN RETURN TRUE END
    | 2 => IF (-2147483649L) > a THEN RETURN TRUE END
    | 3 => IF (-2147483649L) >= a THEN RETURN TRUE END
    | 4 => IF (-2147483649L) = a THEN RETURN TRUE END
    | 5 => IF (-2147483649L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL4;

PROCEDURE VSX4 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < (-2147483649L)
    | 1 => r := a + gZ <= (-2147483649L)
    | 2 => r := a + gZ > (-2147483649L)
    | 3 => r := a + gZ >= (-2147483649L)
    | 4 => r := a + gZ = (-2147483649L)
    | 5 => r := a + gZ # (-2147483649L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX4;

PROCEDURE BSX4 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < (-2147483649L) THEN RETURN TRUE END
    | 1 => IF a + gZ <= (-2147483649L) THEN RETURN TRUE END
    | 2 => IF a + gZ > (-2147483649L) THEN RETURN TRUE END
    | 3 => IF a + gZ >= (-2147483649L) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-2147483649L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-2147483649L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX4;

PROCEDURE VUI4 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, 4294967295L)
    | 1 => r := Long.LE (a, 4294967295L)
    | 2 => r := Long.GT (a, 4294967295L)
    | 3 => r := Long.GE (a, 4294967295L)
    | 4 => r := a = 4294967295L
    | 5 => r := a # 4294967295L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI4;

PROCEDURE BUI4 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, 4294967295L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, 4294967295L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, 4294967295L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, 4294967295L) THEN RETURN TRUE END
    | 4 => IF a = 4294967295L THEN RETURN TRUE END
    | 5 => IF a # 4294967295L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI4;

PROCEDURE VUL4 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (4294967295L, a)
    | 1 => r := Long.LE (4294967295L, a)
    | 2 => r := Long.GT (4294967295L, a)
    | 3 => r := Long.GE (4294967295L, a)
    | 4 => r := 4294967295L = a
    | 5 => r := 4294967295L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL4;

PROCEDURE BUL4 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (4294967295L, a) THEN RETURN TRUE END
    | 1 => IF Long.LE (4294967295L, a) THEN RETURN TRUE END
    | 2 => IF Long.GT (4294967295L, a) THEN RETURN TRUE END
    | 3 => IF Long.GE (4294967295L, a) THEN RETURN TRUE END
    | 4 => IF 4294967295L = a THEN RETURN TRUE END
    | 5 => IF 4294967295L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL4;

PROCEDURE VUX4 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, 4294967295L)
    | 1 => r := Long.LE (a + gZ, 4294967295L)
    | 2 => r := Long.GT (a + gZ, 4294967295L)
    | 3 => r := Long.GE (a + gZ, 4294967295L)
    | 4 => r := a + gZ = 4294967295L
    | 5 => r := a + gZ # 4294967295L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX4;

PROCEDURE BUX4 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, 4294967295L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, 4294967295L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, 4294967295L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, 4294967295L) THEN RETURN TRUE END
    | 4 => IF a + gZ = 4294967295L THEN RETURN TRUE END
    | 5 => IF a + gZ # 4294967295L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX4;

PROCEDURE VSR5 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-2147483648L)
    | 1 => r := a <= (-2147483648L)
    | 2 => r := a > (-2147483648L)
    | 3 => r := a >= (-2147483648L)
    | 4 => r := a = (-2147483648L)
    | 5 => r := a # (-2147483648L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR5;

PROCEDURE BSR5 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-2147483648L) THEN RETURN TRUE END
    | 1 => IF a <= (-2147483648L) THEN RETURN TRUE END
    | 2 => IF a > (-2147483648L) THEN RETURN TRUE END
    | 3 => IF a >= (-2147483648L) THEN RETURN TRUE END
    | 4 => IF a = (-2147483648L) THEN RETURN TRUE END
    | 5 => IF a # (-2147483648L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR5;

PROCEDURE VSL5 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-2147483648L) < a
    | 1 => r := (-2147483648L) <= a
    | 2 => r := (-2147483648L) > a
    | 3 => r := (-2147483648L) >= a
    | 4 => r := (-2147483648L) = a
    | 5 => r := (-2147483648L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL5;

PROCEDURE BSL5 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-2147483648L) < a THEN RETURN TRUE END
    | 1 => IF (-2147483648L) <= a THEN RETURN TRUE END
    | 2 => IF (-2147483648L) > a THEN RETURN TRUE END
    | 3 => IF (-2147483648L) >= a THEN RETURN TRUE END
    | 4 => IF (-2147483648L) = a THEN RETURN TRUE END
    | 5 => IF (-2147483648L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL5;

PROCEDURE VSX5 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < (-2147483648L)
    | 1 => r := a + gZ <= (-2147483648L)
    | 2 => r := a + gZ > (-2147483648L)
    | 3 => r := a + gZ >= (-2147483648L)
    | 4 => r := a + gZ = (-2147483648L)
    | 5 => r := a + gZ # (-2147483648L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX5;

PROCEDURE BSX5 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < (-2147483648L) THEN RETURN TRUE END
    | 1 => IF a + gZ <= (-2147483648L) THEN RETURN TRUE END
    | 2 => IF a + gZ > (-2147483648L) THEN RETURN TRUE END
    | 3 => IF a + gZ >= (-2147483648L) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-2147483648L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-2147483648L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX5;

PROCEDURE VUI5 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, 4294967296L)
    | 1 => r := Long.LE (a, 4294967296L)
    | 2 => r := Long.GT (a, 4294967296L)
    | 3 => r := Long.GE (a, 4294967296L)
    | 4 => r := a = 4294967296L
    | 5 => r := a # 4294967296L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI5;

PROCEDURE BUI5 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, 4294967296L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, 4294967296L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, 4294967296L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, 4294967296L) THEN RETURN TRUE END
    | 4 => IF a = 4294967296L THEN RETURN TRUE END
    | 5 => IF a # 4294967296L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI5;

PROCEDURE VUL5 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (4294967296L, a)
    | 1 => r := Long.LE (4294967296L, a)
    | 2 => r := Long.GT (4294967296L, a)
    | 3 => r := Long.GE (4294967296L, a)
    | 4 => r := 4294967296L = a
    | 5 => r := 4294967296L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL5;

PROCEDURE BUL5 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (4294967296L, a) THEN RETURN TRUE END
    | 1 => IF Long.LE (4294967296L, a) THEN RETURN TRUE END
    | 2 => IF Long.GT (4294967296L, a) THEN RETURN TRUE END
    | 3 => IF Long.GE (4294967296L, a) THEN RETURN TRUE END
    | 4 => IF 4294967296L = a THEN RETURN TRUE END
    | 5 => IF 4294967296L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL5;

PROCEDURE VUX5 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, 4294967296L)
    | 1 => r := Long.LE (a + gZ, 4294967296L)
    | 2 => r := Long.GT (a + gZ, 4294967296L)
    | 3 => r := Long.GE (a + gZ, 4294967296L)
    | 4 => r := a + gZ = 4294967296L
    | 5 => r := a + gZ # 4294967296L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX5;

PROCEDURE BUX5 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, 4294967296L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, 4294967296L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, 4294967296L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, 4294967296L) THEN RETURN TRUE END
    | 4 => IF a + gZ = 4294967296L THEN RETURN TRUE END
    | 5 => IF a + gZ # 4294967296L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX5;

PROCEDURE VSR6 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-2L)
    | 1 => r := a <= (-2L)
    | 2 => r := a > (-2L)
    | 3 => r := a >= (-2L)
    | 4 => r := a = (-2L)
    | 5 => r := a # (-2L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR6;

PROCEDURE BSR6 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-2L) THEN RETURN TRUE END
    | 1 => IF a <= (-2L) THEN RETURN TRUE END
    | 2 => IF a > (-2L) THEN RETURN TRUE END
    | 3 => IF a >= (-2L) THEN RETURN TRUE END
    | 4 => IF a = (-2L) THEN RETURN TRUE END
    | 5 => IF a # (-2L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR6;

PROCEDURE VSL6 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-2L) < a
    | 1 => r := (-2L) <= a
    | 2 => r := (-2L) > a
    | 3 => r := (-2L) >= a
    | 4 => r := (-2L) = a
    | 5 => r := (-2L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL6;

PROCEDURE BSL6 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-2L) < a THEN RETURN TRUE END
    | 1 => IF (-2L) <= a THEN RETURN TRUE END
    | 2 => IF (-2L) > a THEN RETURN TRUE END
    | 3 => IF (-2L) >= a THEN RETURN TRUE END
    | 4 => IF (-2L) = a THEN RETURN TRUE END
    | 5 => IF (-2L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL6;

PROCEDURE VSX6 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < (-2L)
    | 1 => r := a + gZ <= (-2L)
    | 2 => r := a + gZ > (-2L)
    | 3 => r := a + gZ >= (-2L)
    | 4 => r := a + gZ = (-2L)
    | 5 => r := a + gZ # (-2L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX6;

PROCEDURE BSX6 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < (-2L) THEN RETURN TRUE END
    | 1 => IF a + gZ <= (-2L) THEN RETURN TRUE END
    | 2 => IF a + gZ > (-2L) THEN RETURN TRUE END
    | 3 => IF a + gZ >= (-2L) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-2L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-2L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX6;

PROCEDURE VUI6 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, 4294967297L)
    | 1 => r := Long.LE (a, 4294967297L)
    | 2 => r := Long.GT (a, 4294967297L)
    | 3 => r := Long.GE (a, 4294967297L)
    | 4 => r := a = 4294967297L
    | 5 => r := a # 4294967297L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI6;

PROCEDURE BUI6 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, 4294967297L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, 4294967297L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, 4294967297L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, 4294967297L) THEN RETURN TRUE END
    | 4 => IF a = 4294967297L THEN RETURN TRUE END
    | 5 => IF a # 4294967297L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI6;

PROCEDURE VUL6 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (4294967297L, a)
    | 1 => r := Long.LE (4294967297L, a)
    | 2 => r := Long.GT (4294967297L, a)
    | 3 => r := Long.GE (4294967297L, a)
    | 4 => r := 4294967297L = a
    | 5 => r := 4294967297L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL6;

PROCEDURE BUL6 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (4294967297L, a) THEN RETURN TRUE END
    | 1 => IF Long.LE (4294967297L, a) THEN RETURN TRUE END
    | 2 => IF Long.GT (4294967297L, a) THEN RETURN TRUE END
    | 3 => IF Long.GE (4294967297L, a) THEN RETURN TRUE END
    | 4 => IF 4294967297L = a THEN RETURN TRUE END
    | 5 => IF 4294967297L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL6;

PROCEDURE VUX6 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, 4294967297L)
    | 1 => r := Long.LE (a + gZ, 4294967297L)
    | 2 => r := Long.GT (a + gZ, 4294967297L)
    | 3 => r := Long.GE (a + gZ, 4294967297L)
    | 4 => r := a + gZ = 4294967297L
    | 5 => r := a + gZ # 4294967297L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX6;

PROCEDURE BUX6 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, 4294967297L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, 4294967297L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, 4294967297L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, 4294967297L) THEN RETURN TRUE END
    | 4 => IF a + gZ = 4294967297L THEN RETURN TRUE END
    | 5 => IF a + gZ # 4294967297L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX6;

PROCEDURE VSR7 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < (-1L)
    | 1 => r := a <= (-1L)
    | 2 => r := a > (-1L)
    | 3 => r := a >= (-1L)
    | 4 => r := a = (-1L)
    | 5 => r := a # (-1L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR7;

PROCEDURE BSR7 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < (-1L) THEN RETURN TRUE END
    | 1 => IF a <= (-1L) THEN RETURN TRUE END
    | 2 => IF a > (-1L) THEN RETURN TRUE END
    | 3 => IF a >= (-1L) THEN RETURN TRUE END
    | 4 => IF a = (-1L) THEN RETURN TRUE END
    | 5 => IF a # (-1L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR7;

PROCEDURE VSL7 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := (-1L) < a
    | 1 => r := (-1L) <= a
    | 2 => r := (-1L) > a
    | 3 => r := (-1L) >= a
    | 4 => r := (-1L) = a
    | 5 => r := (-1L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL7;

PROCEDURE BSL7 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF (-1L) < a THEN RETURN TRUE END
    | 1 => IF (-1L) <= a THEN RETURN TRUE END
    | 2 => IF (-1L) > a THEN RETURN TRUE END
    | 3 => IF (-1L) >= a THEN RETURN TRUE END
    | 4 => IF (-1L) = a THEN RETURN TRUE END
    | 5 => IF (-1L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL7;

PROCEDURE VSX7 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < (-1L)
    | 1 => r := a + gZ <= (-1L)
    | 2 => r := a + gZ > (-1L)
    | 3 => r := a + gZ >= (-1L)
    | 4 => r := a + gZ = (-1L)
    | 5 => r := a + gZ # (-1L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX7;

PROCEDURE BSX7 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < (-1L) THEN RETURN TRUE END
    | 1 => IF a + gZ <= (-1L) THEN RETURN TRUE END
    | 2 => IF a + gZ > (-1L) THEN RETURN TRUE END
    | 3 => IF a + gZ >= (-1L) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-1L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-1L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX7;

PROCEDURE VUI7 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, 6442450944L)
    | 1 => r := Long.LE (a, 6442450944L)
    | 2 => r := Long.GT (a, 6442450944L)
    | 3 => r := Long.GE (a, 6442450944L)
    | 4 => r := a = 6442450944L
    | 5 => r := a # 6442450944L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI7;

PROCEDURE BUI7 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, 6442450944L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, 6442450944L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, 6442450944L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, 6442450944L) THEN RETURN TRUE END
    | 4 => IF a = 6442450944L THEN RETURN TRUE END
    | 5 => IF a # 6442450944L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI7;

PROCEDURE VUL7 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (6442450944L, a)
    | 1 => r := Long.LE (6442450944L, a)
    | 2 => r := Long.GT (6442450944L, a)
    | 3 => r := Long.GE (6442450944L, a)
    | 4 => r := 6442450944L = a
    | 5 => r := 6442450944L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL7;

PROCEDURE BUL7 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (6442450944L, a) THEN RETURN TRUE END
    | 1 => IF Long.LE (6442450944L, a) THEN RETURN TRUE END
    | 2 => IF Long.GT (6442450944L, a) THEN RETURN TRUE END
    | 3 => IF Long.GE (6442450944L, a) THEN RETURN TRUE END
    | 4 => IF 6442450944L = a THEN RETURN TRUE END
    | 5 => IF 6442450944L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL7;

PROCEDURE VUX7 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, 6442450944L)
    | 1 => r := Long.LE (a + gZ, 6442450944L)
    | 2 => r := Long.GT (a + gZ, 6442450944L)
    | 3 => r := Long.GE (a + gZ, 6442450944L)
    | 4 => r := a + gZ = 6442450944L
    | 5 => r := a + gZ # 6442450944L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX7;

PROCEDURE BUX7 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, 6442450944L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, 6442450944L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, 6442450944L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, 6442450944L) THEN RETURN TRUE END
    | 4 => IF a + gZ = 6442450944L THEN RETURN TRUE END
    | 5 => IF a + gZ # 6442450944L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX7;

PROCEDURE VSR8 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 0L
    | 1 => r := a <= 0L
    | 2 => r := a > 0L
    | 3 => r := a >= 0L
    | 4 => r := a = 0L
    | 5 => r := a # 0L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR8;

PROCEDURE BSR8 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 0L THEN RETURN TRUE END
    | 1 => IF a <= 0L THEN RETURN TRUE END
    | 2 => IF a > 0L THEN RETURN TRUE END
    | 3 => IF a >= 0L THEN RETURN TRUE END
    | 4 => IF a = 0L THEN RETURN TRUE END
    | 5 => IF a # 0L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR8;

PROCEDURE VSL8 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 0L < a
    | 1 => r := 0L <= a
    | 2 => r := 0L > a
    | 3 => r := 0L >= a
    | 4 => r := 0L = a
    | 5 => r := 0L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL8;

PROCEDURE BSL8 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 0L < a THEN RETURN TRUE END
    | 1 => IF 0L <= a THEN RETURN TRUE END
    | 2 => IF 0L > a THEN RETURN TRUE END
    | 3 => IF 0L >= a THEN RETURN TRUE END
    | 4 => IF 0L = a THEN RETURN TRUE END
    | 5 => IF 0L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL8;

PROCEDURE VSX8 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < 0L
    | 1 => r := a + gZ <= 0L
    | 2 => r := a + gZ > 0L
    | 3 => r := a + gZ >= 0L
    | 4 => r := a + gZ = 0L
    | 5 => r := a + gZ # 0L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX8;

PROCEDURE BSX8 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < 0L THEN RETURN TRUE END
    | 1 => IF a + gZ <= 0L THEN RETURN TRUE END
    | 2 => IF a + gZ > 0L THEN RETURN TRUE END
    | 3 => IF a + gZ >= 0L THEN RETURN TRUE END
    | 4 => IF a + gZ = 0L THEN RETURN TRUE END
    | 5 => IF a + gZ # 0L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX8;

PROCEDURE VUI8 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, 4611686018427387904L)
    | 1 => r := Long.LE (a, 4611686018427387904L)
    | 2 => r := Long.GT (a, 4611686018427387904L)
    | 3 => r := Long.GE (a, 4611686018427387904L)
    | 4 => r := a = 4611686018427387904L
    | 5 => r := a # 4611686018427387904L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI8;

PROCEDURE BUI8 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, 4611686018427387904L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, 4611686018427387904L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, 4611686018427387904L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, 4611686018427387904L) THEN RETURN TRUE END
    | 4 => IF a = 4611686018427387904L THEN RETURN TRUE END
    | 5 => IF a # 4611686018427387904L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI8;

PROCEDURE VUL8 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (4611686018427387904L, a)
    | 1 => r := Long.LE (4611686018427387904L, a)
    | 2 => r := Long.GT (4611686018427387904L, a)
    | 3 => r := Long.GE (4611686018427387904L, a)
    | 4 => r := 4611686018427387904L = a
    | 5 => r := 4611686018427387904L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL8;

PROCEDURE BUL8 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (4611686018427387904L, a) THEN RETURN TRUE END
    | 1 => IF Long.LE (4611686018427387904L, a) THEN RETURN TRUE END
    | 2 => IF Long.GT (4611686018427387904L, a) THEN RETURN TRUE END
    | 3 => IF Long.GE (4611686018427387904L, a) THEN RETURN TRUE END
    | 4 => IF 4611686018427387904L = a THEN RETURN TRUE END
    | 5 => IF 4611686018427387904L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL8;

PROCEDURE VUX8 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, 4611686018427387904L)
    | 1 => r := Long.LE (a + gZ, 4611686018427387904L)
    | 2 => r := Long.GT (a + gZ, 4611686018427387904L)
    | 3 => r := Long.GE (a + gZ, 4611686018427387904L)
    | 4 => r := a + gZ = 4611686018427387904L
    | 5 => r := a + gZ # 4611686018427387904L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX8;

PROCEDURE BUX8 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, 4611686018427387904L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, 4611686018427387904L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, 4611686018427387904L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, 4611686018427387904L) THEN RETURN TRUE END
    | 4 => IF a + gZ = 4611686018427387904L THEN RETURN TRUE END
    | 5 => IF a + gZ # 4611686018427387904L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX8;

PROCEDURE VSR9 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 1L
    | 1 => r := a <= 1L
    | 2 => r := a > 1L
    | 3 => r := a >= 1L
    | 4 => r := a = 1L
    | 5 => r := a # 1L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR9;

PROCEDURE BSR9 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 1L THEN RETURN TRUE END
    | 1 => IF a <= 1L THEN RETURN TRUE END
    | 2 => IF a > 1L THEN RETURN TRUE END
    | 3 => IF a >= 1L THEN RETURN TRUE END
    | 4 => IF a = 1L THEN RETURN TRUE END
    | 5 => IF a # 1L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR9;

PROCEDURE VSL9 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 1L < a
    | 1 => r := 1L <= a
    | 2 => r := 1L > a
    | 3 => r := 1L >= a
    | 4 => r := 1L = a
    | 5 => r := 1L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL9;

PROCEDURE BSL9 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 1L < a THEN RETURN TRUE END
    | 1 => IF 1L <= a THEN RETURN TRUE END
    | 2 => IF 1L > a THEN RETURN TRUE END
    | 3 => IF 1L >= a THEN RETURN TRUE END
    | 4 => IF 1L = a THEN RETURN TRUE END
    | 5 => IF 1L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL9;

PROCEDURE VSX9 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < 1L
    | 1 => r := a + gZ <= 1L
    | 2 => r := a + gZ > 1L
    | 3 => r := a + gZ >= 1L
    | 4 => r := a + gZ = 1L
    | 5 => r := a + gZ # 1L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX9;

PROCEDURE BSX9 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < 1L THEN RETURN TRUE END
    | 1 => IF a + gZ <= 1L THEN RETURN TRUE END
    | 2 => IF a + gZ > 1L THEN RETURN TRUE END
    | 3 => IF a + gZ >= 1L THEN RETURN TRUE END
    | 4 => IF a + gZ = 1L THEN RETURN TRUE END
    | 5 => IF a + gZ # 1L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX9;

PROCEDURE VUI9 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, 9223372034707292160L)
    | 1 => r := Long.LE (a, 9223372034707292160L)
    | 2 => r := Long.GT (a, 9223372034707292160L)
    | 3 => r := Long.GE (a, 9223372034707292160L)
    | 4 => r := a = 9223372034707292160L
    | 5 => r := a # 9223372034707292160L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI9;

PROCEDURE BUI9 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, 9223372034707292160L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, 9223372034707292160L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, 9223372034707292160L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, 9223372034707292160L) THEN RETURN TRUE END
    | 4 => IF a = 9223372034707292160L THEN RETURN TRUE END
    | 5 => IF a # 9223372034707292160L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI9;

PROCEDURE VUL9 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (9223372034707292160L, a)
    | 1 => r := Long.LE (9223372034707292160L, a)
    | 2 => r := Long.GT (9223372034707292160L, a)
    | 3 => r := Long.GE (9223372034707292160L, a)
    | 4 => r := 9223372034707292160L = a
    | 5 => r := 9223372034707292160L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL9;

PROCEDURE BUL9 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (9223372034707292160L, a) THEN RETURN TRUE END
    | 1 => IF Long.LE (9223372034707292160L, a) THEN RETURN TRUE END
    | 2 => IF Long.GT (9223372034707292160L, a) THEN RETURN TRUE END
    | 3 => IF Long.GE (9223372034707292160L, a) THEN RETURN TRUE END
    | 4 => IF 9223372034707292160L = a THEN RETURN TRUE END
    | 5 => IF 9223372034707292160L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL9;

PROCEDURE VUX9 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, 9223372034707292160L)
    | 1 => r := Long.LE (a + gZ, 9223372034707292160L)
    | 2 => r := Long.GT (a + gZ, 9223372034707292160L)
    | 3 => r := Long.GE (a + gZ, 9223372034707292160L)
    | 4 => r := a + gZ = 9223372034707292160L
    | 5 => r := a + gZ # 9223372034707292160L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX9;

PROCEDURE BUX9 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, 9223372034707292160L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, 9223372034707292160L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, 9223372034707292160L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, 9223372034707292160L) THEN RETURN TRUE END
    | 4 => IF a + gZ = 9223372034707292160L THEN RETURN TRUE END
    | 5 => IF a + gZ # 9223372034707292160L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX9;

PROCEDURE VSR10 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 2147483647L
    | 1 => r := a <= 2147483647L
    | 2 => r := a > 2147483647L
    | 3 => r := a >= 2147483647L
    | 4 => r := a = 2147483647L
    | 5 => r := a # 2147483647L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR10;

PROCEDURE BSR10 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 2147483647L THEN RETURN TRUE END
    | 1 => IF a <= 2147483647L THEN RETURN TRUE END
    | 2 => IF a > 2147483647L THEN RETURN TRUE END
    | 3 => IF a >= 2147483647L THEN RETURN TRUE END
    | 4 => IF a = 2147483647L THEN RETURN TRUE END
    | 5 => IF a # 2147483647L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR10;

PROCEDURE VSL10 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 2147483647L < a
    | 1 => r := 2147483647L <= a
    | 2 => r := 2147483647L > a
    | 3 => r := 2147483647L >= a
    | 4 => r := 2147483647L = a
    | 5 => r := 2147483647L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL10;

PROCEDURE BSL10 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 2147483647L < a THEN RETURN TRUE END
    | 1 => IF 2147483647L <= a THEN RETURN TRUE END
    | 2 => IF 2147483647L > a THEN RETURN TRUE END
    | 3 => IF 2147483647L >= a THEN RETURN TRUE END
    | 4 => IF 2147483647L = a THEN RETURN TRUE END
    | 5 => IF 2147483647L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL10;

PROCEDURE VSX10 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < 2147483647L
    | 1 => r := a + gZ <= 2147483647L
    | 2 => r := a + gZ > 2147483647L
    | 3 => r := a + gZ >= 2147483647L
    | 4 => r := a + gZ = 2147483647L
    | 5 => r := a + gZ # 2147483647L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX10;

PROCEDURE BSX10 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < 2147483647L THEN RETURN TRUE END
    | 1 => IF a + gZ <= 2147483647L THEN RETURN TRUE END
    | 2 => IF a + gZ > 2147483647L THEN RETURN TRUE END
    | 3 => IF a + gZ >= 2147483647L THEN RETURN TRUE END
    | 4 => IF a + gZ = 2147483647L THEN RETURN TRUE END
    | 5 => IF a + gZ # 2147483647L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX10;

PROCEDURE VUI10 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, 9223372036854775806L)
    | 1 => r := Long.LE (a, 9223372036854775806L)
    | 2 => r := Long.GT (a, 9223372036854775806L)
    | 3 => r := Long.GE (a, 9223372036854775806L)
    | 4 => r := a = 9223372036854775806L
    | 5 => r := a # 9223372036854775806L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI10;

PROCEDURE BUI10 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, 9223372036854775806L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, 9223372036854775806L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, 9223372036854775806L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, 9223372036854775806L) THEN RETURN TRUE END
    | 4 => IF a = 9223372036854775806L THEN RETURN TRUE END
    | 5 => IF a # 9223372036854775806L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI10;

PROCEDURE VUL10 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (9223372036854775806L, a)
    | 1 => r := Long.LE (9223372036854775806L, a)
    | 2 => r := Long.GT (9223372036854775806L, a)
    | 3 => r := Long.GE (9223372036854775806L, a)
    | 4 => r := 9223372036854775806L = a
    | 5 => r := 9223372036854775806L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL10;

PROCEDURE BUL10 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (9223372036854775806L, a) THEN RETURN TRUE END
    | 1 => IF Long.LE (9223372036854775806L, a) THEN RETURN TRUE END
    | 2 => IF Long.GT (9223372036854775806L, a) THEN RETURN TRUE END
    | 3 => IF Long.GE (9223372036854775806L, a) THEN RETURN TRUE END
    | 4 => IF 9223372036854775806L = a THEN RETURN TRUE END
    | 5 => IF 9223372036854775806L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL10;

PROCEDURE VUX10 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, 9223372036854775806L)
    | 1 => r := Long.LE (a + gZ, 9223372036854775806L)
    | 2 => r := Long.GT (a + gZ, 9223372036854775806L)
    | 3 => r := Long.GE (a + gZ, 9223372036854775806L)
    | 4 => r := a + gZ = 9223372036854775806L
    | 5 => r := a + gZ # 9223372036854775806L
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX10;

PROCEDURE BUX10 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, 9223372036854775806L) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, 9223372036854775806L) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, 9223372036854775806L) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, 9223372036854775806L) THEN RETURN TRUE END
    | 4 => IF a + gZ = 9223372036854775806L THEN RETURN TRUE END
    | 5 => IF a + gZ # 9223372036854775806L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX10;

PROCEDURE VSR11 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 2147483648L
    | 1 => r := a <= 2147483648L
    | 2 => r := a > 2147483648L
    | 3 => r := a >= 2147483648L
    | 4 => r := a = 2147483648L
    | 5 => r := a # 2147483648L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR11;

PROCEDURE BSR11 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 2147483648L THEN RETURN TRUE END
    | 1 => IF a <= 2147483648L THEN RETURN TRUE END
    | 2 => IF a > 2147483648L THEN RETURN TRUE END
    | 3 => IF a >= 2147483648L THEN RETURN TRUE END
    | 4 => IF a = 2147483648L THEN RETURN TRUE END
    | 5 => IF a # 2147483648L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR11;

PROCEDURE VSL11 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 2147483648L < a
    | 1 => r := 2147483648L <= a
    | 2 => r := 2147483648L > a
    | 3 => r := 2147483648L >= a
    | 4 => r := 2147483648L = a
    | 5 => r := 2147483648L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL11;

PROCEDURE BSL11 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 2147483648L < a THEN RETURN TRUE END
    | 1 => IF 2147483648L <= a THEN RETURN TRUE END
    | 2 => IF 2147483648L > a THEN RETURN TRUE END
    | 3 => IF 2147483648L >= a THEN RETURN TRUE END
    | 4 => IF 2147483648L = a THEN RETURN TRUE END
    | 5 => IF 2147483648L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL11;

PROCEDURE VSX11 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < 2147483648L
    | 1 => r := a + gZ <= 2147483648L
    | 2 => r := a + gZ > 2147483648L
    | 3 => r := a + gZ >= 2147483648L
    | 4 => r := a + gZ = 2147483648L
    | 5 => r := a + gZ # 2147483648L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX11;

PROCEDURE BSX11 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < 2147483648L THEN RETURN TRUE END
    | 1 => IF a + gZ <= 2147483648L THEN RETURN TRUE END
    | 2 => IF a + gZ > 2147483648L THEN RETURN TRUE END
    | 3 => IF a + gZ >= 2147483648L THEN RETURN TRUE END
    | 4 => IF a + gZ = 2147483648L THEN RETURN TRUE END
    | 5 => IF a + gZ # 2147483648L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX11;

PROCEDURE VUI11 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, LAST (LONGINT))
    | 1 => r := Long.LE (a, LAST (LONGINT))
    | 2 => r := Long.GT (a, LAST (LONGINT))
    | 3 => r := Long.GE (a, LAST (LONGINT))
    | 4 => r := a = LAST (LONGINT)
    | 5 => r := a # LAST (LONGINT)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI11;

PROCEDURE BUI11 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, LAST (LONGINT)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, LAST (LONGINT)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, LAST (LONGINT)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, LAST (LONGINT)) THEN RETURN TRUE END
    | 4 => IF a = LAST (LONGINT) THEN RETURN TRUE END
    | 5 => IF a # LAST (LONGINT) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI11;

PROCEDURE VUL11 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (LAST (LONGINT), a)
    | 1 => r := Long.LE (LAST (LONGINT), a)
    | 2 => r := Long.GT (LAST (LONGINT), a)
    | 3 => r := Long.GE (LAST (LONGINT), a)
    | 4 => r := LAST (LONGINT) = a
    | 5 => r := LAST (LONGINT) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL11;

PROCEDURE BUL11 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (LAST (LONGINT), a) THEN RETURN TRUE END
    | 1 => IF Long.LE (LAST (LONGINT), a) THEN RETURN TRUE END
    | 2 => IF Long.GT (LAST (LONGINT), a) THEN RETURN TRUE END
    | 3 => IF Long.GE (LAST (LONGINT), a) THEN RETURN TRUE END
    | 4 => IF LAST (LONGINT) = a THEN RETURN TRUE END
    | 5 => IF LAST (LONGINT) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL11;

PROCEDURE VUX11 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, LAST (LONGINT))
    | 1 => r := Long.LE (a + gZ, LAST (LONGINT))
    | 2 => r := Long.GT (a + gZ, LAST (LONGINT))
    | 3 => r := Long.GE (a + gZ, LAST (LONGINT))
    | 4 => r := a + gZ = LAST (LONGINT)
    | 5 => r := a + gZ # LAST (LONGINT)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX11;

PROCEDURE BUX11 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, LAST (LONGINT)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, LAST (LONGINT)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, LAST (LONGINT)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, LAST (LONGINT)) THEN RETURN TRUE END
    | 4 => IF a + gZ = LAST (LONGINT) THEN RETURN TRUE END
    | 5 => IF a + gZ # LAST (LONGINT) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX11;

PROCEDURE VSR12 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 4294967295L
    | 1 => r := a <= 4294967295L
    | 2 => r := a > 4294967295L
    | 3 => r := a >= 4294967295L
    | 4 => r := a = 4294967295L
    | 5 => r := a # 4294967295L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR12;

PROCEDURE BSR12 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 4294967295L THEN RETURN TRUE END
    | 1 => IF a <= 4294967295L THEN RETURN TRUE END
    | 2 => IF a > 4294967295L THEN RETURN TRUE END
    | 3 => IF a >= 4294967295L THEN RETURN TRUE END
    | 4 => IF a = 4294967295L THEN RETURN TRUE END
    | 5 => IF a # 4294967295L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR12;

PROCEDURE VSL12 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 4294967295L < a
    | 1 => r := 4294967295L <= a
    | 2 => r := 4294967295L > a
    | 3 => r := 4294967295L >= a
    | 4 => r := 4294967295L = a
    | 5 => r := 4294967295L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL12;

PROCEDURE BSL12 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 4294967295L < a THEN RETURN TRUE END
    | 1 => IF 4294967295L <= a THEN RETURN TRUE END
    | 2 => IF 4294967295L > a THEN RETURN TRUE END
    | 3 => IF 4294967295L >= a THEN RETURN TRUE END
    | 4 => IF 4294967295L = a THEN RETURN TRUE END
    | 5 => IF 4294967295L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL12;

PROCEDURE VSX12 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < 4294967295L
    | 1 => r := a + gZ <= 4294967295L
    | 2 => r := a + gZ > 4294967295L
    | 3 => r := a + gZ >= 4294967295L
    | 4 => r := a + gZ = 4294967295L
    | 5 => r := a + gZ # 4294967295L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX12;

PROCEDURE BSX12 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < 4294967295L THEN RETURN TRUE END
    | 1 => IF a + gZ <= 4294967295L THEN RETURN TRUE END
    | 2 => IF a + gZ > 4294967295L THEN RETURN TRUE END
    | 3 => IF a + gZ >= 4294967295L THEN RETURN TRUE END
    | 4 => IF a + gZ = 4294967295L THEN RETURN TRUE END
    | 5 => IF a + gZ # 4294967295L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX12;

PROCEDURE VUI12 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, FIRST (LONGINT))
    | 1 => r := Long.LE (a, FIRST (LONGINT))
    | 2 => r := Long.GT (a, FIRST (LONGINT))
    | 3 => r := Long.GE (a, FIRST (LONGINT))
    | 4 => r := a = FIRST (LONGINT)
    | 5 => r := a # FIRST (LONGINT)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI12;

PROCEDURE BUI12 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, FIRST (LONGINT)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, FIRST (LONGINT)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, FIRST (LONGINT)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, FIRST (LONGINT)) THEN RETURN TRUE END
    | 4 => IF a = FIRST (LONGINT) THEN RETURN TRUE END
    | 5 => IF a # FIRST (LONGINT) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI12;

PROCEDURE VUL12 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (FIRST (LONGINT), a)
    | 1 => r := Long.LE (FIRST (LONGINT), a)
    | 2 => r := Long.GT (FIRST (LONGINT), a)
    | 3 => r := Long.GE (FIRST (LONGINT), a)
    | 4 => r := FIRST (LONGINT) = a
    | 5 => r := FIRST (LONGINT) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL12;

PROCEDURE BUL12 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (FIRST (LONGINT), a) THEN RETURN TRUE END
    | 1 => IF Long.LE (FIRST (LONGINT), a) THEN RETURN TRUE END
    | 2 => IF Long.GT (FIRST (LONGINT), a) THEN RETURN TRUE END
    | 3 => IF Long.GE (FIRST (LONGINT), a) THEN RETURN TRUE END
    | 4 => IF FIRST (LONGINT) = a THEN RETURN TRUE END
    | 5 => IF FIRST (LONGINT) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL12;

PROCEDURE VUX12 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, FIRST (LONGINT))
    | 1 => r := Long.LE (a + gZ, FIRST (LONGINT))
    | 2 => r := Long.GT (a + gZ, FIRST (LONGINT))
    | 3 => r := Long.GE (a + gZ, FIRST (LONGINT))
    | 4 => r := a + gZ = FIRST (LONGINT)
    | 5 => r := a + gZ # FIRST (LONGINT)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX12;

PROCEDURE BUX12 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, FIRST (LONGINT)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, FIRST (LONGINT)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, FIRST (LONGINT)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, FIRST (LONGINT)) THEN RETURN TRUE END
    | 4 => IF a + gZ = FIRST (LONGINT) THEN RETURN TRUE END
    | 5 => IF a + gZ # FIRST (LONGINT) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX12;

PROCEDURE VSR13 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 4294967296L
    | 1 => r := a <= 4294967296L
    | 2 => r := a > 4294967296L
    | 3 => r := a >= 4294967296L
    | 4 => r := a = 4294967296L
    | 5 => r := a # 4294967296L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR13;

PROCEDURE BSR13 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 4294967296L THEN RETURN TRUE END
    | 1 => IF a <= 4294967296L THEN RETURN TRUE END
    | 2 => IF a > 4294967296L THEN RETURN TRUE END
    | 3 => IF a >= 4294967296L THEN RETURN TRUE END
    | 4 => IF a = 4294967296L THEN RETURN TRUE END
    | 5 => IF a # 4294967296L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR13;

PROCEDURE VSL13 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 4294967296L < a
    | 1 => r := 4294967296L <= a
    | 2 => r := 4294967296L > a
    | 3 => r := 4294967296L >= a
    | 4 => r := 4294967296L = a
    | 5 => r := 4294967296L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL13;

PROCEDURE BSL13 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 4294967296L < a THEN RETURN TRUE END
    | 1 => IF 4294967296L <= a THEN RETURN TRUE END
    | 2 => IF 4294967296L > a THEN RETURN TRUE END
    | 3 => IF 4294967296L >= a THEN RETURN TRUE END
    | 4 => IF 4294967296L = a THEN RETURN TRUE END
    | 5 => IF 4294967296L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL13;

PROCEDURE VSX13 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < 4294967296L
    | 1 => r := a + gZ <= 4294967296L
    | 2 => r := a + gZ > 4294967296L
    | 3 => r := a + gZ >= 4294967296L
    | 4 => r := a + gZ = 4294967296L
    | 5 => r := a + gZ # 4294967296L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX13;

PROCEDURE BSX13 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < 4294967296L THEN RETURN TRUE END
    | 1 => IF a + gZ <= 4294967296L THEN RETURN TRUE END
    | 2 => IF a + gZ > 4294967296L THEN RETURN TRUE END
    | 3 => IF a + gZ >= 4294967296L THEN RETURN TRUE END
    | 4 => IF a + gZ = 4294967296L THEN RETURN TRUE END
    | 5 => IF a + gZ # 4294967296L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX13;

PROCEDURE VUI13 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, (-9223372036854775807L))
    | 1 => r := Long.LE (a, (-9223372036854775807L))
    | 2 => r := Long.GT (a, (-9223372036854775807L))
    | 3 => r := Long.GE (a, (-9223372036854775807L))
    | 4 => r := a = (-9223372036854775807L)
    | 5 => r := a # (-9223372036854775807L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI13;

PROCEDURE BUI13 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, (-9223372036854775807L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, (-9223372036854775807L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, (-9223372036854775807L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, (-9223372036854775807L)) THEN RETURN TRUE END
    | 4 => IF a = (-9223372036854775807L) THEN RETURN TRUE END
    | 5 => IF a # (-9223372036854775807L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI13;

PROCEDURE VUL13 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT ((-9223372036854775807L), a)
    | 1 => r := Long.LE ((-9223372036854775807L), a)
    | 2 => r := Long.GT ((-9223372036854775807L), a)
    | 3 => r := Long.GE ((-9223372036854775807L), a)
    | 4 => r := (-9223372036854775807L) = a
    | 5 => r := (-9223372036854775807L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL13;

PROCEDURE BUL13 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT ((-9223372036854775807L), a) THEN RETURN TRUE END
    | 1 => IF Long.LE ((-9223372036854775807L), a) THEN RETURN TRUE END
    | 2 => IF Long.GT ((-9223372036854775807L), a) THEN RETURN TRUE END
    | 3 => IF Long.GE ((-9223372036854775807L), a) THEN RETURN TRUE END
    | 4 => IF (-9223372036854775807L) = a THEN RETURN TRUE END
    | 5 => IF (-9223372036854775807L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL13;

PROCEDURE VUX13 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, (-9223372036854775807L))
    | 1 => r := Long.LE (a + gZ, (-9223372036854775807L))
    | 2 => r := Long.GT (a + gZ, (-9223372036854775807L))
    | 3 => r := Long.GE (a + gZ, (-9223372036854775807L))
    | 4 => r := a + gZ = (-9223372036854775807L)
    | 5 => r := a + gZ # (-9223372036854775807L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX13;

PROCEDURE BUX13 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, (-9223372036854775807L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, (-9223372036854775807L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, (-9223372036854775807L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, (-9223372036854775807L)) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-9223372036854775807L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-9223372036854775807L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX13;

PROCEDURE VSR14 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 4294967297L
    | 1 => r := a <= 4294967297L
    | 2 => r := a > 4294967297L
    | 3 => r := a >= 4294967297L
    | 4 => r := a = 4294967297L
    | 5 => r := a # 4294967297L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR14;

PROCEDURE BSR14 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 4294967297L THEN RETURN TRUE END
    | 1 => IF a <= 4294967297L THEN RETURN TRUE END
    | 2 => IF a > 4294967297L THEN RETURN TRUE END
    | 3 => IF a >= 4294967297L THEN RETURN TRUE END
    | 4 => IF a = 4294967297L THEN RETURN TRUE END
    | 5 => IF a # 4294967297L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR14;

PROCEDURE VSL14 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 4294967297L < a
    | 1 => r := 4294967297L <= a
    | 2 => r := 4294967297L > a
    | 3 => r := 4294967297L >= a
    | 4 => r := 4294967297L = a
    | 5 => r := 4294967297L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL14;

PROCEDURE BSL14 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 4294967297L < a THEN RETURN TRUE END
    | 1 => IF 4294967297L <= a THEN RETURN TRUE END
    | 2 => IF 4294967297L > a THEN RETURN TRUE END
    | 3 => IF 4294967297L >= a THEN RETURN TRUE END
    | 4 => IF 4294967297L = a THEN RETURN TRUE END
    | 5 => IF 4294967297L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL14;

PROCEDURE VSX14 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < 4294967297L
    | 1 => r := a + gZ <= 4294967297L
    | 2 => r := a + gZ > 4294967297L
    | 3 => r := a + gZ >= 4294967297L
    | 4 => r := a + gZ = 4294967297L
    | 5 => r := a + gZ # 4294967297L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX14;

PROCEDURE BSX14 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < 4294967297L THEN RETURN TRUE END
    | 1 => IF a + gZ <= 4294967297L THEN RETURN TRUE END
    | 2 => IF a + gZ > 4294967297L THEN RETURN TRUE END
    | 3 => IF a + gZ >= 4294967297L THEN RETURN TRUE END
    | 4 => IF a + gZ = 4294967297L THEN RETURN TRUE END
    | 5 => IF a + gZ # 4294967297L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX14;

PROCEDURE VUI14 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, (-4294967297L))
    | 1 => r := Long.LE (a, (-4294967297L))
    | 2 => r := Long.GT (a, (-4294967297L))
    | 3 => r := Long.GE (a, (-4294967297L))
    | 4 => r := a = (-4294967297L)
    | 5 => r := a # (-4294967297L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI14;

PROCEDURE BUI14 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, (-4294967297L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, (-4294967297L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, (-4294967297L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, (-4294967297L)) THEN RETURN TRUE END
    | 4 => IF a = (-4294967297L) THEN RETURN TRUE END
    | 5 => IF a # (-4294967297L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI14;

PROCEDURE VUL14 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT ((-4294967297L), a)
    | 1 => r := Long.LE ((-4294967297L), a)
    | 2 => r := Long.GT ((-4294967297L), a)
    | 3 => r := Long.GE ((-4294967297L), a)
    | 4 => r := (-4294967297L) = a
    | 5 => r := (-4294967297L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL14;

PROCEDURE BUL14 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT ((-4294967297L), a) THEN RETURN TRUE END
    | 1 => IF Long.LE ((-4294967297L), a) THEN RETURN TRUE END
    | 2 => IF Long.GT ((-4294967297L), a) THEN RETURN TRUE END
    | 3 => IF Long.GE ((-4294967297L), a) THEN RETURN TRUE END
    | 4 => IF (-4294967297L) = a THEN RETURN TRUE END
    | 5 => IF (-4294967297L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL14;

PROCEDURE VUX14 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, (-4294967297L))
    | 1 => r := Long.LE (a + gZ, (-4294967297L))
    | 2 => r := Long.GT (a + gZ, (-4294967297L))
    | 3 => r := Long.GE (a + gZ, (-4294967297L))
    | 4 => r := a + gZ = (-4294967297L)
    | 5 => r := a + gZ # (-4294967297L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX14;

PROCEDURE BUX14 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, (-4294967297L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, (-4294967297L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, (-4294967297L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, (-4294967297L)) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-4294967297L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-4294967297L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX14;

PROCEDURE VSR15 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 6442450944L
    | 1 => r := a <= 6442450944L
    | 2 => r := a > 6442450944L
    | 3 => r := a >= 6442450944L
    | 4 => r := a = 6442450944L
    | 5 => r := a # 6442450944L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR15;

PROCEDURE BSR15 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 6442450944L THEN RETURN TRUE END
    | 1 => IF a <= 6442450944L THEN RETURN TRUE END
    | 2 => IF a > 6442450944L THEN RETURN TRUE END
    | 3 => IF a >= 6442450944L THEN RETURN TRUE END
    | 4 => IF a = 6442450944L THEN RETURN TRUE END
    | 5 => IF a # 6442450944L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR15;

PROCEDURE VSL15 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 6442450944L < a
    | 1 => r := 6442450944L <= a
    | 2 => r := 6442450944L > a
    | 3 => r := 6442450944L >= a
    | 4 => r := 6442450944L = a
    | 5 => r := 6442450944L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL15;

PROCEDURE BSL15 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 6442450944L < a THEN RETURN TRUE END
    | 1 => IF 6442450944L <= a THEN RETURN TRUE END
    | 2 => IF 6442450944L > a THEN RETURN TRUE END
    | 3 => IF 6442450944L >= a THEN RETURN TRUE END
    | 4 => IF 6442450944L = a THEN RETURN TRUE END
    | 5 => IF 6442450944L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL15;

PROCEDURE VSX15 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < 6442450944L
    | 1 => r := a + gZ <= 6442450944L
    | 2 => r := a + gZ > 6442450944L
    | 3 => r := a + gZ >= 6442450944L
    | 4 => r := a + gZ = 6442450944L
    | 5 => r := a + gZ # 6442450944L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX15;

PROCEDURE BSX15 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < 6442450944L THEN RETURN TRUE END
    | 1 => IF a + gZ <= 6442450944L THEN RETURN TRUE END
    | 2 => IF a + gZ > 6442450944L THEN RETURN TRUE END
    | 3 => IF a + gZ >= 6442450944L THEN RETURN TRUE END
    | 4 => IF a + gZ = 6442450944L THEN RETURN TRUE END
    | 5 => IF a + gZ # 6442450944L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX15;

PROCEDURE VUI15 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, (-4294967296L))
    | 1 => r := Long.LE (a, (-4294967296L))
    | 2 => r := Long.GT (a, (-4294967296L))
    | 3 => r := Long.GE (a, (-4294967296L))
    | 4 => r := a = (-4294967296L)
    | 5 => r := a # (-4294967296L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI15;

PROCEDURE BUI15 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, (-4294967296L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, (-4294967296L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, (-4294967296L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, (-4294967296L)) THEN RETURN TRUE END
    | 4 => IF a = (-4294967296L) THEN RETURN TRUE END
    | 5 => IF a # (-4294967296L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI15;

PROCEDURE VUL15 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT ((-4294967296L), a)
    | 1 => r := Long.LE ((-4294967296L), a)
    | 2 => r := Long.GT ((-4294967296L), a)
    | 3 => r := Long.GE ((-4294967296L), a)
    | 4 => r := (-4294967296L) = a
    | 5 => r := (-4294967296L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL15;

PROCEDURE BUL15 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT ((-4294967296L), a) THEN RETURN TRUE END
    | 1 => IF Long.LE ((-4294967296L), a) THEN RETURN TRUE END
    | 2 => IF Long.GT ((-4294967296L), a) THEN RETURN TRUE END
    | 3 => IF Long.GE ((-4294967296L), a) THEN RETURN TRUE END
    | 4 => IF (-4294967296L) = a THEN RETURN TRUE END
    | 5 => IF (-4294967296L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL15;

PROCEDURE VUX15 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, (-4294967296L))
    | 1 => r := Long.LE (a + gZ, (-4294967296L))
    | 2 => r := Long.GT (a + gZ, (-4294967296L))
    | 3 => r := Long.GE (a + gZ, (-4294967296L))
    | 4 => r := a + gZ = (-4294967296L)
    | 5 => r := a + gZ # (-4294967296L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX15;

PROCEDURE BUX15 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, (-4294967296L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, (-4294967296L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, (-4294967296L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, (-4294967296L)) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-4294967296L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-4294967296L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX15;

PROCEDURE VSR16 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 4611686018427387904L
    | 1 => r := a <= 4611686018427387904L
    | 2 => r := a > 4611686018427387904L
    | 3 => r := a >= 4611686018427387904L
    | 4 => r := a = 4611686018427387904L
    | 5 => r := a # 4611686018427387904L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR16;

PROCEDURE BSR16 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 4611686018427387904L THEN RETURN TRUE END
    | 1 => IF a <= 4611686018427387904L THEN RETURN TRUE END
    | 2 => IF a > 4611686018427387904L THEN RETURN TRUE END
    | 3 => IF a >= 4611686018427387904L THEN RETURN TRUE END
    | 4 => IF a = 4611686018427387904L THEN RETURN TRUE END
    | 5 => IF a # 4611686018427387904L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR16;

PROCEDURE VSL16 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 4611686018427387904L < a
    | 1 => r := 4611686018427387904L <= a
    | 2 => r := 4611686018427387904L > a
    | 3 => r := 4611686018427387904L >= a
    | 4 => r := 4611686018427387904L = a
    | 5 => r := 4611686018427387904L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL16;

PROCEDURE BSL16 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 4611686018427387904L < a THEN RETURN TRUE END
    | 1 => IF 4611686018427387904L <= a THEN RETURN TRUE END
    | 2 => IF 4611686018427387904L > a THEN RETURN TRUE END
    | 3 => IF 4611686018427387904L >= a THEN RETURN TRUE END
    | 4 => IF 4611686018427387904L = a THEN RETURN TRUE END
    | 5 => IF 4611686018427387904L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL16;

PROCEDURE VSX16 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < 4611686018427387904L
    | 1 => r := a + gZ <= 4611686018427387904L
    | 2 => r := a + gZ > 4611686018427387904L
    | 3 => r := a + gZ >= 4611686018427387904L
    | 4 => r := a + gZ = 4611686018427387904L
    | 5 => r := a + gZ # 4611686018427387904L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX16;

PROCEDURE BSX16 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < 4611686018427387904L THEN RETURN TRUE END
    | 1 => IF a + gZ <= 4611686018427387904L THEN RETURN TRUE END
    | 2 => IF a + gZ > 4611686018427387904L THEN RETURN TRUE END
    | 3 => IF a + gZ >= 4611686018427387904L THEN RETURN TRUE END
    | 4 => IF a + gZ = 4611686018427387904L THEN RETURN TRUE END
    | 5 => IF a + gZ # 4611686018427387904L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX16;

PROCEDURE VUI16 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, (-2147483649L))
    | 1 => r := Long.LE (a, (-2147483649L))
    | 2 => r := Long.GT (a, (-2147483649L))
    | 3 => r := Long.GE (a, (-2147483649L))
    | 4 => r := a = (-2147483649L)
    | 5 => r := a # (-2147483649L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI16;

PROCEDURE BUI16 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, (-2147483649L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, (-2147483649L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, (-2147483649L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, (-2147483649L)) THEN RETURN TRUE END
    | 4 => IF a = (-2147483649L) THEN RETURN TRUE END
    | 5 => IF a # (-2147483649L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI16;

PROCEDURE VUL16 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT ((-2147483649L), a)
    | 1 => r := Long.LE ((-2147483649L), a)
    | 2 => r := Long.GT ((-2147483649L), a)
    | 3 => r := Long.GE ((-2147483649L), a)
    | 4 => r := (-2147483649L) = a
    | 5 => r := (-2147483649L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL16;

PROCEDURE BUL16 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT ((-2147483649L), a) THEN RETURN TRUE END
    | 1 => IF Long.LE ((-2147483649L), a) THEN RETURN TRUE END
    | 2 => IF Long.GT ((-2147483649L), a) THEN RETURN TRUE END
    | 3 => IF Long.GE ((-2147483649L), a) THEN RETURN TRUE END
    | 4 => IF (-2147483649L) = a THEN RETURN TRUE END
    | 5 => IF (-2147483649L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL16;

PROCEDURE VUX16 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, (-2147483649L))
    | 1 => r := Long.LE (a + gZ, (-2147483649L))
    | 2 => r := Long.GT (a + gZ, (-2147483649L))
    | 3 => r := Long.GE (a + gZ, (-2147483649L))
    | 4 => r := a + gZ = (-2147483649L)
    | 5 => r := a + gZ # (-2147483649L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX16;

PROCEDURE BUX16 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, (-2147483649L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, (-2147483649L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, (-2147483649L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, (-2147483649L)) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-2147483649L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-2147483649L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX16;

PROCEDURE VSR17 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 9223372034707292160L
    | 1 => r := a <= 9223372034707292160L
    | 2 => r := a > 9223372034707292160L
    | 3 => r := a >= 9223372034707292160L
    | 4 => r := a = 9223372034707292160L
    | 5 => r := a # 9223372034707292160L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR17;

PROCEDURE BSR17 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 9223372034707292160L THEN RETURN TRUE END
    | 1 => IF a <= 9223372034707292160L THEN RETURN TRUE END
    | 2 => IF a > 9223372034707292160L THEN RETURN TRUE END
    | 3 => IF a >= 9223372034707292160L THEN RETURN TRUE END
    | 4 => IF a = 9223372034707292160L THEN RETURN TRUE END
    | 5 => IF a # 9223372034707292160L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR17;

PROCEDURE VSL17 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 9223372034707292160L < a
    | 1 => r := 9223372034707292160L <= a
    | 2 => r := 9223372034707292160L > a
    | 3 => r := 9223372034707292160L >= a
    | 4 => r := 9223372034707292160L = a
    | 5 => r := 9223372034707292160L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL17;

PROCEDURE BSL17 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 9223372034707292160L < a THEN RETURN TRUE END
    | 1 => IF 9223372034707292160L <= a THEN RETURN TRUE END
    | 2 => IF 9223372034707292160L > a THEN RETURN TRUE END
    | 3 => IF 9223372034707292160L >= a THEN RETURN TRUE END
    | 4 => IF 9223372034707292160L = a THEN RETURN TRUE END
    | 5 => IF 9223372034707292160L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL17;

PROCEDURE VSX17 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < 9223372034707292160L
    | 1 => r := a + gZ <= 9223372034707292160L
    | 2 => r := a + gZ > 9223372034707292160L
    | 3 => r := a + gZ >= 9223372034707292160L
    | 4 => r := a + gZ = 9223372034707292160L
    | 5 => r := a + gZ # 9223372034707292160L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX17;

PROCEDURE BSX17 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < 9223372034707292160L THEN RETURN TRUE END
    | 1 => IF a + gZ <= 9223372034707292160L THEN RETURN TRUE END
    | 2 => IF a + gZ > 9223372034707292160L THEN RETURN TRUE END
    | 3 => IF a + gZ >= 9223372034707292160L THEN RETURN TRUE END
    | 4 => IF a + gZ = 9223372034707292160L THEN RETURN TRUE END
    | 5 => IF a + gZ # 9223372034707292160L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX17;

PROCEDURE VUI17 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, (-2147483648L))
    | 1 => r := Long.LE (a, (-2147483648L))
    | 2 => r := Long.GT (a, (-2147483648L))
    | 3 => r := Long.GE (a, (-2147483648L))
    | 4 => r := a = (-2147483648L)
    | 5 => r := a # (-2147483648L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI17;

PROCEDURE BUI17 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, (-2147483648L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, (-2147483648L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, (-2147483648L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, (-2147483648L)) THEN RETURN TRUE END
    | 4 => IF a = (-2147483648L) THEN RETURN TRUE END
    | 5 => IF a # (-2147483648L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI17;

PROCEDURE VUL17 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT ((-2147483648L), a)
    | 1 => r := Long.LE ((-2147483648L), a)
    | 2 => r := Long.GT ((-2147483648L), a)
    | 3 => r := Long.GE ((-2147483648L), a)
    | 4 => r := (-2147483648L) = a
    | 5 => r := (-2147483648L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL17;

PROCEDURE BUL17 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT ((-2147483648L), a) THEN RETURN TRUE END
    | 1 => IF Long.LE ((-2147483648L), a) THEN RETURN TRUE END
    | 2 => IF Long.GT ((-2147483648L), a) THEN RETURN TRUE END
    | 3 => IF Long.GE ((-2147483648L), a) THEN RETURN TRUE END
    | 4 => IF (-2147483648L) = a THEN RETURN TRUE END
    | 5 => IF (-2147483648L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL17;

PROCEDURE VUX17 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, (-2147483648L))
    | 1 => r := Long.LE (a + gZ, (-2147483648L))
    | 2 => r := Long.GT (a + gZ, (-2147483648L))
    | 3 => r := Long.GE (a + gZ, (-2147483648L))
    | 4 => r := a + gZ = (-2147483648L)
    | 5 => r := a + gZ # (-2147483648L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX17;

PROCEDURE BUX17 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, (-2147483648L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, (-2147483648L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, (-2147483648L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, (-2147483648L)) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-2147483648L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-2147483648L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX17;

PROCEDURE VSR18 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < 9223372036854775806L
    | 1 => r := a <= 9223372036854775806L
    | 2 => r := a > 9223372036854775806L
    | 3 => r := a >= 9223372036854775806L
    | 4 => r := a = 9223372036854775806L
    | 5 => r := a # 9223372036854775806L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR18;

PROCEDURE BSR18 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < 9223372036854775806L THEN RETURN TRUE END
    | 1 => IF a <= 9223372036854775806L THEN RETURN TRUE END
    | 2 => IF a > 9223372036854775806L THEN RETURN TRUE END
    | 3 => IF a >= 9223372036854775806L THEN RETURN TRUE END
    | 4 => IF a = 9223372036854775806L THEN RETURN TRUE END
    | 5 => IF a # 9223372036854775806L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR18;

PROCEDURE VSL18 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := 9223372036854775806L < a
    | 1 => r := 9223372036854775806L <= a
    | 2 => r := 9223372036854775806L > a
    | 3 => r := 9223372036854775806L >= a
    | 4 => r := 9223372036854775806L = a
    | 5 => r := 9223372036854775806L # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL18;

PROCEDURE BSL18 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF 9223372036854775806L < a THEN RETURN TRUE END
    | 1 => IF 9223372036854775806L <= a THEN RETURN TRUE END
    | 2 => IF 9223372036854775806L > a THEN RETURN TRUE END
    | 3 => IF 9223372036854775806L >= a THEN RETURN TRUE END
    | 4 => IF 9223372036854775806L = a THEN RETURN TRUE END
    | 5 => IF 9223372036854775806L # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL18;

PROCEDURE VSX18 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < 9223372036854775806L
    | 1 => r := a + gZ <= 9223372036854775806L
    | 2 => r := a + gZ > 9223372036854775806L
    | 3 => r := a + gZ >= 9223372036854775806L
    | 4 => r := a + gZ = 9223372036854775806L
    | 5 => r := a + gZ # 9223372036854775806L
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX18;

PROCEDURE BSX18 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < 9223372036854775806L THEN RETURN TRUE END
    | 1 => IF a + gZ <= 9223372036854775806L THEN RETURN TRUE END
    | 2 => IF a + gZ > 9223372036854775806L THEN RETURN TRUE END
    | 3 => IF a + gZ >= 9223372036854775806L THEN RETURN TRUE END
    | 4 => IF a + gZ = 9223372036854775806L THEN RETURN TRUE END
    | 5 => IF a + gZ # 9223372036854775806L THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX18;

PROCEDURE VUI18 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, (-2L))
    | 1 => r := Long.LE (a, (-2L))
    | 2 => r := Long.GT (a, (-2L))
    | 3 => r := Long.GE (a, (-2L))
    | 4 => r := a = (-2L)
    | 5 => r := a # (-2L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI18;

PROCEDURE BUI18 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, (-2L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, (-2L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, (-2L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, (-2L)) THEN RETURN TRUE END
    | 4 => IF a = (-2L) THEN RETURN TRUE END
    | 5 => IF a # (-2L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI18;

PROCEDURE VUL18 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT ((-2L), a)
    | 1 => r := Long.LE ((-2L), a)
    | 2 => r := Long.GT ((-2L), a)
    | 3 => r := Long.GE ((-2L), a)
    | 4 => r := (-2L) = a
    | 5 => r := (-2L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL18;

PROCEDURE BUL18 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT ((-2L), a) THEN RETURN TRUE END
    | 1 => IF Long.LE ((-2L), a) THEN RETURN TRUE END
    | 2 => IF Long.GT ((-2L), a) THEN RETURN TRUE END
    | 3 => IF Long.GE ((-2L), a) THEN RETURN TRUE END
    | 4 => IF (-2L) = a THEN RETURN TRUE END
    | 5 => IF (-2L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL18;

PROCEDURE VUX18 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, (-2L))
    | 1 => r := Long.LE (a + gZ, (-2L))
    | 2 => r := Long.GT (a + gZ, (-2L))
    | 3 => r := Long.GE (a + gZ, (-2L))
    | 4 => r := a + gZ = (-2L)
    | 5 => r := a + gZ # (-2L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX18;

PROCEDURE BUX18 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, (-2L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, (-2L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, (-2L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, (-2L)) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-2L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-2L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX18;

PROCEDURE VSR19 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a < LAST (LONGINT)
    | 1 => r := a <= LAST (LONGINT)
    | 2 => r := a > LAST (LONGINT)
    | 3 => r := a >= LAST (LONGINT)
    | 4 => r := a = LAST (LONGINT)
    | 5 => r := a # LAST (LONGINT)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSR19;

PROCEDURE BSR19 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a < LAST (LONGINT) THEN RETURN TRUE END
    | 1 => IF a <= LAST (LONGINT) THEN RETURN TRUE END
    | 2 => IF a > LAST (LONGINT) THEN RETURN TRUE END
    | 3 => IF a >= LAST (LONGINT) THEN RETURN TRUE END
    | 4 => IF a = LAST (LONGINT) THEN RETURN TRUE END
    | 5 => IF a # LAST (LONGINT) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSR19;

PROCEDURE VSL19 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := LAST (LONGINT) < a
    | 1 => r := LAST (LONGINT) <= a
    | 2 => r := LAST (LONGINT) > a
    | 3 => r := LAST (LONGINT) >= a
    | 4 => r := LAST (LONGINT) = a
    | 5 => r := LAST (LONGINT) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VSL19;

PROCEDURE BSL19 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF LAST (LONGINT) < a THEN RETURN TRUE END
    | 1 => IF LAST (LONGINT) <= a THEN RETURN TRUE END
    | 2 => IF LAST (LONGINT) > a THEN RETURN TRUE END
    | 3 => IF LAST (LONGINT) >= a THEN RETURN TRUE END
    | 4 => IF LAST (LONGINT) = a THEN RETURN TRUE END
    | 5 => IF LAST (LONGINT) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSL19;

PROCEDURE VSX19 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := a + gZ < LAST (LONGINT)
    | 1 => r := a + gZ <= LAST (LONGINT)
    | 2 => r := a + gZ > LAST (LONGINT)
    | 3 => r := a + gZ >= LAST (LONGINT)
    | 4 => r := a + gZ = LAST (LONGINT)
    | 5 => r := a + gZ # LAST (LONGINT)
    ELSE r := FALSE
    END;
    RETURN r;
  END VSX19;

PROCEDURE BSX19 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF a + gZ < LAST (LONGINT) THEN RETURN TRUE END
    | 1 => IF a + gZ <= LAST (LONGINT) THEN RETURN TRUE END
    | 2 => IF a + gZ > LAST (LONGINT) THEN RETURN TRUE END
    | 3 => IF a + gZ >= LAST (LONGINT) THEN RETURN TRUE END
    | 4 => IF a + gZ = LAST (LONGINT) THEN RETURN TRUE END
    | 5 => IF a + gZ # LAST (LONGINT) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BSX19;

PROCEDURE VUI19 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a, (-1L))
    | 1 => r := Long.LE (a, (-1L))
    | 2 => r := Long.GT (a, (-1L))
    | 3 => r := Long.GE (a, (-1L))
    | 4 => r := a = (-1L)
    | 5 => r := a # (-1L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUI19;

PROCEDURE BUI19 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a, (-1L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a, (-1L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a, (-1L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a, (-1L)) THEN RETURN TRUE END
    | 4 => IF a = (-1L) THEN RETURN TRUE END
    | 5 => IF a # (-1L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUI19;

PROCEDURE VUL19 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT ((-1L), a)
    | 1 => r := Long.LE ((-1L), a)
    | 2 => r := Long.GT ((-1L), a)
    | 3 => r := Long.GE ((-1L), a)
    | 4 => r := (-1L) = a
    | 5 => r := (-1L) # a
    ELSE r := FALSE
    END;
    RETURN r;
  END VUL19;

PROCEDURE BUL19 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT ((-1L), a) THEN RETURN TRUE END
    | 1 => IF Long.LE ((-1L), a) THEN RETURN TRUE END
    | 2 => IF Long.GT ((-1L), a) THEN RETURN TRUE END
    | 3 => IF Long.GE ((-1L), a) THEN RETURN TRUE END
    | 4 => IF (-1L) = a THEN RETURN TRUE END
    | 5 => IF (-1L) # a THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUL19;

PROCEDURE VUX19 (a: LONGINT; op: INTEGER): BOOLEAN =
  VAR r: BOOLEAN;
  BEGIN
    CASE op OF
    | 0 => r := Long.LT (a + gZ, (-1L))
    | 1 => r := Long.LE (a + gZ, (-1L))
    | 2 => r := Long.GT (a + gZ, (-1L))
    | 3 => r := Long.GE (a + gZ, (-1L))
    | 4 => r := a + gZ = (-1L)
    | 5 => r := a + gZ # (-1L)
    ELSE r := FALSE
    END;
    RETURN r;
  END VUX19;

PROCEDURE BUX19 (a: LONGINT; op: INTEGER): BOOLEAN =
  BEGIN
    CASE op OF
    | 0 => IF Long.LT (a + gZ, (-1L)) THEN RETURN TRUE END
    | 1 => IF Long.LE (a + gZ, (-1L)) THEN RETURN TRUE END
    | 2 => IF Long.GT (a + gZ, (-1L)) THEN RETURN TRUE END
    | 3 => IF Long.GE (a + gZ, (-1L)) THEN RETURN TRUE END
    | 4 => IF a + gZ = (-1L) THEN RETURN TRUE END
    | 5 => IF a + gZ # (-1L) THEN RETURN TRUE END
    ELSE
    END;
    RETURN FALSE;
  END BUX19;

PROCEDURE Up (lo, hi: LONGINT): INTEGER =
  VAR n := 0;
  BEGIN
    FOR i := lo TO hi DO
      IF i # lo + VAL (n, LONGINT) THEN RETURN -1000 END;
      INC (n);
    END;
    RETURN n;
  END Up;

PROCEDURE Down (hi, lo: LONGINT): INTEGER =
  VAR n := 0;
  BEGIN
    FOR i := hi TO lo BY -1L DO
      IF i # hi - VAL (n, LONGINT) THEN RETURN -1000 END;
      INC (n);
    END;
    RETURN n;
  END Down;

PROCEDURE AsPos (v: LONGINT): INTEGER =
  (* 0 accepted and read back unchanged, 1 faulted, 2 read back wrong *)
  VAR p: Pos;  r := 0;
  BEGIN
    TRY
      p := v;
      IF p # v THEN r := 2 END;
    EXCEPT
      ELSE r := 1;
    END;
    RETURN r;
  END AsPos;

PROCEDURE AsLo1 (v: LONGINT): INTEGER =
  (* 0 accepted and read back unchanged, 1 faulted, 2 read back wrong *)
  VAR p: Lo1;  r := 0;
  BEGIN
    TRY
      p := v;
      IF p # v THEN r := 2 END;
    EXCEPT
      ELSE r := 1;
    END;
    RETURN r;
  END AsLo1;

PROCEDURE AsHi1 (v: LONGINT): INTEGER =
  (* 0 accepted and read back unchanged, 1 faulted, 2 read back wrong *)
  VAR p: Hi1;  r := 0;
  BEGIN
    TRY
      p := v;
      IF p # v THEN r := 2 END;
    EXCEPT
      ELSE r := 1;
    END;
    RETURN r;
  END AsHi1;

PROCEDURE AsNeg (v: LONGINT): INTEGER =
  (* 0 accepted and read back unchanged, 1 faulted, 2 read back wrong *)
  VAR p: Neg;  r := 0;
  BEGIN
    TRY
      p := v;
      IF p # v THEN r := 2 END;
    EXCEPT
      ELSE r := 1;
    END;
    RETURN r;
  END AsNeg;

PROCEDURE IncTop (): INTEGER =
  (* 10 if the second INC faults and the first does not *)
  VAR p: Pos := 4999999999L;  r := 0;
  BEGIN
    TRY
      INC (p);
      IF p = 5000000000L THEN r := 1 END;
      INC (p);
      r := 3;
    EXCEPT
      ELSE IF r = 1 THEN r := 10 ELSE r := 20 END;
    END;
    RETURN r;
  END IncTop;

PROCEDURE DecBot (): INTEGER =
  VAR p: Pos := 4294967297L;  r := 0;
  BEGIN
    TRY
      DEC (p, 4294967296L);
      IF p = 1L THEN r := 1 END;
      DEC (p);
      IF p = 0L THEN r := r + 1 END;
      DEC (p);
      r := 3;
    EXCEPT
      ELSE IF r = 2 THEN r := 10 ELSE r := 20 END;
    END;
    RETURN r;
  END DecBot;

PROCEDURE IncBig (): INTEGER =
  (* a Neg that crosses -2^32 and -2^31 upward, then faults past -1 *)
  VAR p: Neg := -4294967298L;  r := 0;
  BEGIN
    TRY
      INC (p);  IF p = -4294967297L THEN INC (r) END;
      INC (p);  IF p = -4294967296L THEN INC (r) END;
      INC (p, 2147483648L);  IF p = -2147483648L THEN INC (r) END;
      INC (p, 2147483647L);  IF p = -1L THEN INC (r) END;
      INC (p);
      r := 99;
    EXCEPT
      ELSE IF r = 4 THEN r := 10 ELSE r := 20 + r END;
    END;
    RETURN r;
  END IncBig;

PROCEDURE MaxP (a, b: LONGINT): LONGINT = BEGIN RETURN MAX (a, b) END MaxP;
PROCEDURE MaxG (): LONGINT = BEGIN RETURN MAX (gA, gB) END MaxG;
PROCEDURE MaxR (p: PR): LONGINT = BEGIN RETURN MAX (p.x, p.y) END MaxR;
PROCEDURE MaxRM (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, gB) END MaxRM;
PROCEDURE MaxMR (a: LONGINT): LONGINT = BEGIN RETURN MAX (gB, a + gZ) END MaxMR;
PROCEDURE MaxPG (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, gB) END MaxPG;
PROCEDURE MaxGP (a: LONGINT): LONGINT = BEGIN RETURN MAX (gB, a) END MaxGP;
PROCEDURE MaxI0 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, FIRST (LONGINT)) END MaxI0;
PROCEDURE MaxJ0 (a: LONGINT): LONGINT = BEGIN RETURN MAX (FIRST (LONGINT), a) END MaxJ0;
PROCEDURE MaxX0 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, FIRST (LONGINT)) END MaxX0;
PROCEDURE MaxI1 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, (-9223372036854775807L)) END MaxI1;
PROCEDURE MaxJ1 (a: LONGINT): LONGINT = BEGIN RETURN MAX ((-9223372036854775807L), a) END MaxJ1;
PROCEDURE MaxX1 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, (-9223372036854775807L)) END MaxX1;
PROCEDURE MaxI2 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, (-4294967297L)) END MaxI2;
PROCEDURE MaxJ2 (a: LONGINT): LONGINT = BEGIN RETURN MAX ((-4294967297L), a) END MaxJ2;
PROCEDURE MaxX2 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, (-4294967297L)) END MaxX2;
PROCEDURE MaxI3 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, (-4294967296L)) END MaxI3;
PROCEDURE MaxJ3 (a: LONGINT): LONGINT = BEGIN RETURN MAX ((-4294967296L), a) END MaxJ3;
PROCEDURE MaxX3 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, (-4294967296L)) END MaxX3;
PROCEDURE MaxI4 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, (-2147483649L)) END MaxI4;
PROCEDURE MaxJ4 (a: LONGINT): LONGINT = BEGIN RETURN MAX ((-2147483649L), a) END MaxJ4;
PROCEDURE MaxX4 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, (-2147483649L)) END MaxX4;
PROCEDURE MaxI5 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, (-2147483648L)) END MaxI5;
PROCEDURE MaxJ5 (a: LONGINT): LONGINT = BEGIN RETURN MAX ((-2147483648L), a) END MaxJ5;
PROCEDURE MaxX5 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, (-2147483648L)) END MaxX5;
PROCEDURE MaxI6 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, (-2L)) END MaxI6;
PROCEDURE MaxJ6 (a: LONGINT): LONGINT = BEGIN RETURN MAX ((-2L), a) END MaxJ6;
PROCEDURE MaxX6 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, (-2L)) END MaxX6;
PROCEDURE MaxI7 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, (-1L)) END MaxI7;
PROCEDURE MaxJ7 (a: LONGINT): LONGINT = BEGIN RETURN MAX ((-1L), a) END MaxJ7;
PROCEDURE MaxX7 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, (-1L)) END MaxX7;
PROCEDURE MaxI8 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, 0L) END MaxI8;
PROCEDURE MaxJ8 (a: LONGINT): LONGINT = BEGIN RETURN MAX (0L, a) END MaxJ8;
PROCEDURE MaxX8 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, 0L) END MaxX8;
PROCEDURE MaxI9 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, 1L) END MaxI9;
PROCEDURE MaxJ9 (a: LONGINT): LONGINT = BEGIN RETURN MAX (1L, a) END MaxJ9;
PROCEDURE MaxX9 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, 1L) END MaxX9;
PROCEDURE MaxI10 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, 2147483647L) END MaxI10;
PROCEDURE MaxJ10 (a: LONGINT): LONGINT = BEGIN RETURN MAX (2147483647L, a) END MaxJ10;
PROCEDURE MaxX10 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, 2147483647L) END MaxX10;
PROCEDURE MaxI11 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, 2147483648L) END MaxI11;
PROCEDURE MaxJ11 (a: LONGINT): LONGINT = BEGIN RETURN MAX (2147483648L, a) END MaxJ11;
PROCEDURE MaxX11 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, 2147483648L) END MaxX11;
PROCEDURE MaxI12 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, 4294967295L) END MaxI12;
PROCEDURE MaxJ12 (a: LONGINT): LONGINT = BEGIN RETURN MAX (4294967295L, a) END MaxJ12;
PROCEDURE MaxX12 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, 4294967295L) END MaxX12;
PROCEDURE MaxI13 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, 4294967296L) END MaxI13;
PROCEDURE MaxJ13 (a: LONGINT): LONGINT = BEGIN RETURN MAX (4294967296L, a) END MaxJ13;
PROCEDURE MaxX13 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, 4294967296L) END MaxX13;
PROCEDURE MaxI14 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, 4294967297L) END MaxI14;
PROCEDURE MaxJ14 (a: LONGINT): LONGINT = BEGIN RETURN MAX (4294967297L, a) END MaxJ14;
PROCEDURE MaxX14 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, 4294967297L) END MaxX14;
PROCEDURE MaxI15 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, 6442450944L) END MaxI15;
PROCEDURE MaxJ15 (a: LONGINT): LONGINT = BEGIN RETURN MAX (6442450944L, a) END MaxJ15;
PROCEDURE MaxX15 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, 6442450944L) END MaxX15;
PROCEDURE MaxI16 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, 4611686018427387904L) END MaxI16;
PROCEDURE MaxJ16 (a: LONGINT): LONGINT = BEGIN RETURN MAX (4611686018427387904L, a) END MaxJ16;
PROCEDURE MaxX16 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, 4611686018427387904L) END MaxX16;
PROCEDURE MaxI17 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, 9223372034707292160L) END MaxI17;
PROCEDURE MaxJ17 (a: LONGINT): LONGINT = BEGIN RETURN MAX (9223372034707292160L, a) END MaxJ17;
PROCEDURE MaxX17 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, 9223372034707292160L) END MaxX17;
PROCEDURE MaxI18 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, 9223372036854775806L) END MaxI18;
PROCEDURE MaxJ18 (a: LONGINT): LONGINT = BEGIN RETURN MAX (9223372036854775806L, a) END MaxJ18;
PROCEDURE MaxX18 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, 9223372036854775806L) END MaxX18;
PROCEDURE MaxI19 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a, LAST (LONGINT)) END MaxI19;
PROCEDURE MaxJ19 (a: LONGINT): LONGINT = BEGIN RETURN MAX (LAST (LONGINT), a) END MaxJ19;
PROCEDURE MaxX19 (a: LONGINT): LONGINT = BEGIN RETURN MAX (a + gZ, LAST (LONGINT)) END MaxX19;

PROCEDURE MinP (a, b: LONGINT): LONGINT = BEGIN RETURN MIN (a, b) END MinP;
PROCEDURE MinG (): LONGINT = BEGIN RETURN MIN (gA, gB) END MinG;
PROCEDURE MinR (p: PR): LONGINT = BEGIN RETURN MIN (p.x, p.y) END MinR;
PROCEDURE MinRM (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, gB) END MinRM;
PROCEDURE MinMR (a: LONGINT): LONGINT = BEGIN RETURN MIN (gB, a + gZ) END MinMR;
PROCEDURE MinPG (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, gB) END MinPG;
PROCEDURE MinGP (a: LONGINT): LONGINT = BEGIN RETURN MIN (gB, a) END MinGP;
PROCEDURE MinI0 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, FIRST (LONGINT)) END MinI0;
PROCEDURE MinJ0 (a: LONGINT): LONGINT = BEGIN RETURN MIN (FIRST (LONGINT), a) END MinJ0;
PROCEDURE MinX0 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, FIRST (LONGINT)) END MinX0;
PROCEDURE MinI1 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, (-9223372036854775807L)) END MinI1;
PROCEDURE MinJ1 (a: LONGINT): LONGINT = BEGIN RETURN MIN ((-9223372036854775807L), a) END MinJ1;
PROCEDURE MinX1 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, (-9223372036854775807L)) END MinX1;
PROCEDURE MinI2 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, (-4294967297L)) END MinI2;
PROCEDURE MinJ2 (a: LONGINT): LONGINT = BEGIN RETURN MIN ((-4294967297L), a) END MinJ2;
PROCEDURE MinX2 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, (-4294967297L)) END MinX2;
PROCEDURE MinI3 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, (-4294967296L)) END MinI3;
PROCEDURE MinJ3 (a: LONGINT): LONGINT = BEGIN RETURN MIN ((-4294967296L), a) END MinJ3;
PROCEDURE MinX3 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, (-4294967296L)) END MinX3;
PROCEDURE MinI4 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, (-2147483649L)) END MinI4;
PROCEDURE MinJ4 (a: LONGINT): LONGINT = BEGIN RETURN MIN ((-2147483649L), a) END MinJ4;
PROCEDURE MinX4 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, (-2147483649L)) END MinX4;
PROCEDURE MinI5 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, (-2147483648L)) END MinI5;
PROCEDURE MinJ5 (a: LONGINT): LONGINT = BEGIN RETURN MIN ((-2147483648L), a) END MinJ5;
PROCEDURE MinX5 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, (-2147483648L)) END MinX5;
PROCEDURE MinI6 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, (-2L)) END MinI6;
PROCEDURE MinJ6 (a: LONGINT): LONGINT = BEGIN RETURN MIN ((-2L), a) END MinJ6;
PROCEDURE MinX6 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, (-2L)) END MinX6;
PROCEDURE MinI7 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, (-1L)) END MinI7;
PROCEDURE MinJ7 (a: LONGINT): LONGINT = BEGIN RETURN MIN ((-1L), a) END MinJ7;
PROCEDURE MinX7 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, (-1L)) END MinX7;
PROCEDURE MinI8 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, 0L) END MinI8;
PROCEDURE MinJ8 (a: LONGINT): LONGINT = BEGIN RETURN MIN (0L, a) END MinJ8;
PROCEDURE MinX8 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, 0L) END MinX8;
PROCEDURE MinI9 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, 1L) END MinI9;
PROCEDURE MinJ9 (a: LONGINT): LONGINT = BEGIN RETURN MIN (1L, a) END MinJ9;
PROCEDURE MinX9 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, 1L) END MinX9;
PROCEDURE MinI10 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, 2147483647L) END MinI10;
PROCEDURE MinJ10 (a: LONGINT): LONGINT = BEGIN RETURN MIN (2147483647L, a) END MinJ10;
PROCEDURE MinX10 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, 2147483647L) END MinX10;
PROCEDURE MinI11 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, 2147483648L) END MinI11;
PROCEDURE MinJ11 (a: LONGINT): LONGINT = BEGIN RETURN MIN (2147483648L, a) END MinJ11;
PROCEDURE MinX11 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, 2147483648L) END MinX11;
PROCEDURE MinI12 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, 4294967295L) END MinI12;
PROCEDURE MinJ12 (a: LONGINT): LONGINT = BEGIN RETURN MIN (4294967295L, a) END MinJ12;
PROCEDURE MinX12 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, 4294967295L) END MinX12;
PROCEDURE MinI13 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, 4294967296L) END MinI13;
PROCEDURE MinJ13 (a: LONGINT): LONGINT = BEGIN RETURN MIN (4294967296L, a) END MinJ13;
PROCEDURE MinX13 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, 4294967296L) END MinX13;
PROCEDURE MinI14 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, 4294967297L) END MinI14;
PROCEDURE MinJ14 (a: LONGINT): LONGINT = BEGIN RETURN MIN (4294967297L, a) END MinJ14;
PROCEDURE MinX14 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, 4294967297L) END MinX14;
PROCEDURE MinI15 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, 6442450944L) END MinI15;
PROCEDURE MinJ15 (a: LONGINT): LONGINT = BEGIN RETURN MIN (6442450944L, a) END MinJ15;
PROCEDURE MinX15 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, 6442450944L) END MinX15;
PROCEDURE MinI16 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, 4611686018427387904L) END MinI16;
PROCEDURE MinJ16 (a: LONGINT): LONGINT = BEGIN RETURN MIN (4611686018427387904L, a) END MinJ16;
PROCEDURE MinX16 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, 4611686018427387904L) END MinX16;
PROCEDURE MinI17 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, 9223372034707292160L) END MinI17;
PROCEDURE MinJ17 (a: LONGINT): LONGINT = BEGIN RETURN MIN (9223372034707292160L, a) END MinJ17;
PROCEDURE MinX17 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, 9223372034707292160L) END MinX17;
PROCEDURE MinI18 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, 9223372036854775806L) END MinI18;
PROCEDURE MinJ18 (a: LONGINT): LONGINT = BEGIN RETURN MIN (9223372036854775806L, a) END MinJ18;
PROCEDURE MinX18 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, 9223372036854775806L) END MinX18;
PROCEDURE MinI19 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a, LAST (LONGINT)) END MinI19;
PROCEDURE MinJ19 (a: LONGINT): LONGINT = BEGIN RETURN MIN (LAST (LONGINT), a) END MinJ19;
PROCEDURE MinX19 (a: LONGINT): LONGINT = BEGIN RETURN MIN (a + gZ, LAST (LONGINT)) END MinX19;

PROCEDURE AbsP (a: LONGINT): LONGINT = BEGIN RETURN ABS (a) END AbsP;
PROCEDURE AbsG (): LONGINT = BEGIN RETURN ABS (gA) END AbsG;
PROCEDURE AbsR (p: PR): LONGINT = BEGIN RETURN ABS (p.x) END AbsR;
PROCEDURE AbsX (a: LONGINT): LONGINT = BEGIN RETURN ABS (a + gZ) END AbsX;

PROCEDURE G1 () =
  (* signed, value and branch, operands are parameters *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF VP (sv[i], sv[j], op) # Exp (i, j, op) THEN Bad (1, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF BP (sv[i], sv[j], op) # Exp (i, j, op) THEN Bad (2, i, j, op) END;
      END;
    END END;
  END G1;

PROCEDURE G2 () =
  (* signed, operands are globals *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gA := sv[i]; gB := sv[j];
      FOR op := 0 TO 5 DO
        IF VG (op) # Exp (i, j, op) THEN Bad (3, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gA := sv[i]; gB := sv[j];
      FOR op := 0 TO 5 DO
        IF BG (op) # Exp (i, j, op) THEN Bad (4, i, j, op) END;
      END;
    END END;
  END G2;

PROCEDURE G3 () =
  (* signed, operands are fields reached through a pointer *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      rec.x := sv[i]; rec.y := sv[j];
      FOR op := 0 TO 5 DO
        IF VR (pr, op) # Exp (i, j, op) THEN Bad (5, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      rec.x := sv[i]; rec.y := sv[j];
      FOR op := 0 TO 5 DO
        IF BR (pr, op) # Exp (i, j, op) THEN Bad (6, i, j, op) END;
      END;
    END END;
  END G3;

PROCEDURE G4 () =
  (* signed, array elements and parameter-vs-element *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF VA (i, j, op) # Exp (i, j, op) THEN Bad (7, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF BA (i, j, op) # Exp (i, j, op) THEN Bad (8, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF VPA (sv[i], j, op) # Exp (i, j, op) THEN Bad (9, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF BPA (sv[i], j, op) # Exp (i, j, op) THEN Bad (10, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF VAP (i, sv[j], op) # Exp (i, j, op) THEN Bad (11, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF BAP (i, sv[j], op) # Exp (i, j, op) THEN Bad (12, i, j, op) END;
      END;
    END END;
  END G4;

PROCEDURE G5 () =
  (* signed, WHILE and compound AND/OR/NOT forms *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF WhileP (sv[i], sv[j], op) # Exp (i, j, op) THEN Bad (13, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF VCP (sv[i], sv[j], op) # Exp (i, j, op) THEN Bad (14, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF BCP (sv[i], sv[j], op) # Exp (i, j, op) THEN Bad (15, i, j, op) END;
      END;
    END END;
  END G5;

PROCEDURE G6 () =
  (* signed, register against memory and memory against register *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      FOR op := 0 TO 5 DO
        IF VRM (sv[i], op) # Exp (i, j, op) THEN Bad (16, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      FOR op := 0 TO 5 DO
        IF BRM (sv[i], op) # Exp (i, j, op) THEN Bad (17, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      FOR op := 0 TO 5 DO
        IF VMR (sv[i], op) # Exp (j, i, op) THEN Bad (18, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      FOR op := 0 TO 5 DO
        IF BMR (sv[i], op) # Exp (j, i, op) THEN Bad (19, i, j, op) END;
      END;
    END END;
  END G6;

PROCEDURE G7 () =
  (* signed, immediate on the right, operand in memory *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR0 (sv[i], op) # Exp (i, 0, op) THEN Bad (20, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR0 (sv[i], op) # Exp (i, 0, op) THEN Bad (21, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR1 (sv[i], op) # Exp (i, 1, op) THEN Bad (22, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR1 (sv[i], op) # Exp (i, 1, op) THEN Bad (23, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR2 (sv[i], op) # Exp (i, 2, op) THEN Bad (24, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR2 (sv[i], op) # Exp (i, 2, op) THEN Bad (25, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR3 (sv[i], op) # Exp (i, 3, op) THEN Bad (26, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR3 (sv[i], op) # Exp (i, 3, op) THEN Bad (27, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR4 (sv[i], op) # Exp (i, 4, op) THEN Bad (28, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR4 (sv[i], op) # Exp (i, 4, op) THEN Bad (29, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR5 (sv[i], op) # Exp (i, 5, op) THEN Bad (30, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR5 (sv[i], op) # Exp (i, 5, op) THEN Bad (31, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR6 (sv[i], op) # Exp (i, 6, op) THEN Bad (32, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR6 (sv[i], op) # Exp (i, 6, op) THEN Bad (33, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR7 (sv[i], op) # Exp (i, 7, op) THEN Bad (34, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR7 (sv[i], op) # Exp (i, 7, op) THEN Bad (35, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR8 (sv[i], op) # Exp (i, 8, op) THEN Bad (36, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR8 (sv[i], op) # Exp (i, 8, op) THEN Bad (37, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR9 (sv[i], op) # Exp (i, 9, op) THEN Bad (38, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR9 (sv[i], op) # Exp (i, 9, op) THEN Bad (39, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR10 (sv[i], op) # Exp (i, 10, op) THEN Bad (40, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR10 (sv[i], op) # Exp (i, 10, op) THEN Bad (41, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR11 (sv[i], op) # Exp (i, 11, op) THEN Bad (42, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR11 (sv[i], op) # Exp (i, 11, op) THEN Bad (43, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR12 (sv[i], op) # Exp (i, 12, op) THEN Bad (44, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR12 (sv[i], op) # Exp (i, 12, op) THEN Bad (45, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR13 (sv[i], op) # Exp (i, 13, op) THEN Bad (46, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR13 (sv[i], op) # Exp (i, 13, op) THEN Bad (47, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR14 (sv[i], op) # Exp (i, 14, op) THEN Bad (48, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR14 (sv[i], op) # Exp (i, 14, op) THEN Bad (49, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR15 (sv[i], op) # Exp (i, 15, op) THEN Bad (50, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR15 (sv[i], op) # Exp (i, 15, op) THEN Bad (51, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR16 (sv[i], op) # Exp (i, 16, op) THEN Bad (52, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR16 (sv[i], op) # Exp (i, 16, op) THEN Bad (53, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR17 (sv[i], op) # Exp (i, 17, op) THEN Bad (54, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR17 (sv[i], op) # Exp (i, 17, op) THEN Bad (55, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR18 (sv[i], op) # Exp (i, 18, op) THEN Bad (56, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR18 (sv[i], op) # Exp (i, 18, op) THEN Bad (57, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSR19 (sv[i], op) # Exp (i, 19, op) THEN Bad (58, i, 19, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSR19 (sv[i], op) # Exp (i, 19, op) THEN Bad (59, i, 19, op) END;
    END END;
  END G7;

PROCEDURE G8 () =
  (* signed, immediate on the left, operand in memory *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL0 (sv[i], op) # Exp (0, i, op) THEN Bad (60, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL0 (sv[i], op) # Exp (0, i, op) THEN Bad (61, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL1 (sv[i], op) # Exp (1, i, op) THEN Bad (62, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL1 (sv[i], op) # Exp (1, i, op) THEN Bad (63, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL2 (sv[i], op) # Exp (2, i, op) THEN Bad (64, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL2 (sv[i], op) # Exp (2, i, op) THEN Bad (65, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL3 (sv[i], op) # Exp (3, i, op) THEN Bad (66, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL3 (sv[i], op) # Exp (3, i, op) THEN Bad (67, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL4 (sv[i], op) # Exp (4, i, op) THEN Bad (68, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL4 (sv[i], op) # Exp (4, i, op) THEN Bad (69, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL5 (sv[i], op) # Exp (5, i, op) THEN Bad (70, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL5 (sv[i], op) # Exp (5, i, op) THEN Bad (71, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL6 (sv[i], op) # Exp (6, i, op) THEN Bad (72, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL6 (sv[i], op) # Exp (6, i, op) THEN Bad (73, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL7 (sv[i], op) # Exp (7, i, op) THEN Bad (74, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL7 (sv[i], op) # Exp (7, i, op) THEN Bad (75, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL8 (sv[i], op) # Exp (8, i, op) THEN Bad (76, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL8 (sv[i], op) # Exp (8, i, op) THEN Bad (77, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL9 (sv[i], op) # Exp (9, i, op) THEN Bad (78, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL9 (sv[i], op) # Exp (9, i, op) THEN Bad (79, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL10 (sv[i], op) # Exp (10, i, op) THEN Bad (80, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL10 (sv[i], op) # Exp (10, i, op) THEN Bad (81, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL11 (sv[i], op) # Exp (11, i, op) THEN Bad (82, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL11 (sv[i], op) # Exp (11, i, op) THEN Bad (83, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL12 (sv[i], op) # Exp (12, i, op) THEN Bad (84, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL12 (sv[i], op) # Exp (12, i, op) THEN Bad (85, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL13 (sv[i], op) # Exp (13, i, op) THEN Bad (86, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL13 (sv[i], op) # Exp (13, i, op) THEN Bad (87, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL14 (sv[i], op) # Exp (14, i, op) THEN Bad (88, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL14 (sv[i], op) # Exp (14, i, op) THEN Bad (89, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL15 (sv[i], op) # Exp (15, i, op) THEN Bad (90, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL15 (sv[i], op) # Exp (15, i, op) THEN Bad (91, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL16 (sv[i], op) # Exp (16, i, op) THEN Bad (92, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL16 (sv[i], op) # Exp (16, i, op) THEN Bad (93, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL17 (sv[i], op) # Exp (17, i, op) THEN Bad (94, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL17 (sv[i], op) # Exp (17, i, op) THEN Bad (95, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL18 (sv[i], op) # Exp (18, i, op) THEN Bad (96, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL18 (sv[i], op) # Exp (18, i, op) THEN Bad (97, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSL19 (sv[i], op) # Exp (19, i, op) THEN Bad (98, i, 19, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSL19 (sv[i], op) # Exp (19, i, op) THEN Bad (99, i, 19, op) END;
    END END;
  END G8;

PROCEDURE G9 () =
  (* signed, immediate on the right, operand in a register *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX0 (sv[i], op) # Exp (i, 0, op) THEN Bad (100, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX0 (sv[i], op) # Exp (i, 0, op) THEN Bad (101, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX1 (sv[i], op) # Exp (i, 1, op) THEN Bad (102, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX1 (sv[i], op) # Exp (i, 1, op) THEN Bad (103, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX2 (sv[i], op) # Exp (i, 2, op) THEN Bad (104, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX2 (sv[i], op) # Exp (i, 2, op) THEN Bad (105, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX3 (sv[i], op) # Exp (i, 3, op) THEN Bad (106, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX3 (sv[i], op) # Exp (i, 3, op) THEN Bad (107, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX4 (sv[i], op) # Exp (i, 4, op) THEN Bad (108, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX4 (sv[i], op) # Exp (i, 4, op) THEN Bad (109, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX5 (sv[i], op) # Exp (i, 5, op) THEN Bad (110, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX5 (sv[i], op) # Exp (i, 5, op) THEN Bad (111, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX6 (sv[i], op) # Exp (i, 6, op) THEN Bad (112, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX6 (sv[i], op) # Exp (i, 6, op) THEN Bad (113, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX7 (sv[i], op) # Exp (i, 7, op) THEN Bad (114, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX7 (sv[i], op) # Exp (i, 7, op) THEN Bad (115, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX8 (sv[i], op) # Exp (i, 8, op) THEN Bad (116, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX8 (sv[i], op) # Exp (i, 8, op) THEN Bad (117, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX9 (sv[i], op) # Exp (i, 9, op) THEN Bad (118, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX9 (sv[i], op) # Exp (i, 9, op) THEN Bad (119, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX10 (sv[i], op) # Exp (i, 10, op) THEN Bad (120, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX10 (sv[i], op) # Exp (i, 10, op) THEN Bad (121, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX11 (sv[i], op) # Exp (i, 11, op) THEN Bad (122, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX11 (sv[i], op) # Exp (i, 11, op) THEN Bad (123, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX12 (sv[i], op) # Exp (i, 12, op) THEN Bad (124, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX12 (sv[i], op) # Exp (i, 12, op) THEN Bad (125, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX13 (sv[i], op) # Exp (i, 13, op) THEN Bad (126, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX13 (sv[i], op) # Exp (i, 13, op) THEN Bad (127, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX14 (sv[i], op) # Exp (i, 14, op) THEN Bad (128, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX14 (sv[i], op) # Exp (i, 14, op) THEN Bad (129, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX15 (sv[i], op) # Exp (i, 15, op) THEN Bad (130, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX15 (sv[i], op) # Exp (i, 15, op) THEN Bad (131, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX16 (sv[i], op) # Exp (i, 16, op) THEN Bad (132, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX16 (sv[i], op) # Exp (i, 16, op) THEN Bad (133, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX17 (sv[i], op) # Exp (i, 17, op) THEN Bad (134, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX17 (sv[i], op) # Exp (i, 17, op) THEN Bad (135, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX18 (sv[i], op) # Exp (i, 18, op) THEN Bad (136, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX18 (sv[i], op) # Exp (i, 18, op) THEN Bad (137, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VSX19 (sv[i], op) # Exp (i, 19, op) THEN Bad (138, i, 19, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BSX19 (sv[i], op) # Exp (i, 19, op) THEN Bad (139, i, 19, op) END;
    END END;
  END G9;

PROCEDURE G10 () =
  (* unsigned (Long.LT etc.), parameters and globals *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF VUP (uv[i], uv[j], op) # Exp (i, j, op) THEN Bad (140, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF BUP (uv[i], uv[j], op) # Exp (i, j, op) THEN Bad (141, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gA := uv[i]; gB := uv[j];
      FOR op := 0 TO 5 DO
        IF VUG (op) # Exp (i, j, op) THEN Bad (142, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gA := uv[i]; gB := uv[j];
      FOR op := 0 TO 5 DO
        IF BUG (op) # Exp (i, j, op) THEN Bad (143, i, j, op) END;
      END;
    END END;
  END G10;

PROCEDURE G11 () =
  (* unsigned, pointer fields, array elements, WHILE and compound *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      rec.x := uv[i]; rec.y := uv[j];
      FOR op := 0 TO 5 DO
        IF VUR (pr, op) # Exp (i, j, op) THEN Bad (144, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      rec.x := uv[i]; rec.y := uv[j];
      FOR op := 0 TO 5 DO
        IF BUR (pr, op) # Exp (i, j, op) THEN Bad (145, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF VUA (i, j, op) # Exp (i, j, op) THEN Bad (146, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF BUA (i, j, op) # Exp (i, j, op) THEN Bad (147, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF WhileU (uv[i], uv[j], op) # Exp (i, j, op) THEN Bad (148, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF VUCP (uv[i], uv[j], op) # Exp (i, j, op) THEN Bad (149, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      FOR op := 0 TO 5 DO
        IF BUCP (uv[i], uv[j], op) # Exp (i, j, op) THEN Bad (150, i, j, op) END;
      END;
    END END;
  END G11;

PROCEDURE G12 () =
  (* unsigned, register against memory and memory against register *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := uv[j];
      FOR op := 0 TO 5 DO
        IF VURM (uv[i], op) # Exp (i, j, op) THEN Bad (151, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := uv[j];
      FOR op := 0 TO 5 DO
        IF BURM (uv[i], op) # Exp (i, j, op) THEN Bad (152, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := uv[j];
      FOR op := 0 TO 5 DO
        IF VUMR (uv[i], op) # Exp (j, i, op) THEN Bad (153, i, j, op) END;
      END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := uv[j];
      FOR op := 0 TO 5 DO
        IF BUMR (uv[i], op) # Exp (j, i, op) THEN Bad (154, i, j, op) END;
      END;
    END END;
  END G12;

PROCEDURE G13 () =
  (* unsigned, immediate on the right, operand in memory *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI0 (uv[i], op) # Exp (i, 0, op) THEN Bad (155, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI0 (uv[i], op) # Exp (i, 0, op) THEN Bad (156, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI1 (uv[i], op) # Exp (i, 1, op) THEN Bad (157, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI1 (uv[i], op) # Exp (i, 1, op) THEN Bad (158, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI2 (uv[i], op) # Exp (i, 2, op) THEN Bad (159, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI2 (uv[i], op) # Exp (i, 2, op) THEN Bad (160, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI3 (uv[i], op) # Exp (i, 3, op) THEN Bad (161, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI3 (uv[i], op) # Exp (i, 3, op) THEN Bad (162, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI4 (uv[i], op) # Exp (i, 4, op) THEN Bad (163, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI4 (uv[i], op) # Exp (i, 4, op) THEN Bad (164, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI5 (uv[i], op) # Exp (i, 5, op) THEN Bad (165, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI5 (uv[i], op) # Exp (i, 5, op) THEN Bad (166, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI6 (uv[i], op) # Exp (i, 6, op) THEN Bad (167, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI6 (uv[i], op) # Exp (i, 6, op) THEN Bad (168, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI7 (uv[i], op) # Exp (i, 7, op) THEN Bad (169, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI7 (uv[i], op) # Exp (i, 7, op) THEN Bad (170, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI8 (uv[i], op) # Exp (i, 8, op) THEN Bad (171, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI8 (uv[i], op) # Exp (i, 8, op) THEN Bad (172, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI9 (uv[i], op) # Exp (i, 9, op) THEN Bad (173, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI9 (uv[i], op) # Exp (i, 9, op) THEN Bad (174, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI10 (uv[i], op) # Exp (i, 10, op) THEN Bad (175, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI10 (uv[i], op) # Exp (i, 10, op) THEN Bad (176, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI11 (uv[i], op) # Exp (i, 11, op) THEN Bad (177, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI11 (uv[i], op) # Exp (i, 11, op) THEN Bad (178, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI12 (uv[i], op) # Exp (i, 12, op) THEN Bad (179, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI12 (uv[i], op) # Exp (i, 12, op) THEN Bad (180, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI13 (uv[i], op) # Exp (i, 13, op) THEN Bad (181, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI13 (uv[i], op) # Exp (i, 13, op) THEN Bad (182, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI14 (uv[i], op) # Exp (i, 14, op) THEN Bad (183, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI14 (uv[i], op) # Exp (i, 14, op) THEN Bad (184, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI15 (uv[i], op) # Exp (i, 15, op) THEN Bad (185, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI15 (uv[i], op) # Exp (i, 15, op) THEN Bad (186, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI16 (uv[i], op) # Exp (i, 16, op) THEN Bad (187, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI16 (uv[i], op) # Exp (i, 16, op) THEN Bad (188, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI17 (uv[i], op) # Exp (i, 17, op) THEN Bad (189, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI17 (uv[i], op) # Exp (i, 17, op) THEN Bad (190, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI18 (uv[i], op) # Exp (i, 18, op) THEN Bad (191, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI18 (uv[i], op) # Exp (i, 18, op) THEN Bad (192, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUI19 (uv[i], op) # Exp (i, 19, op) THEN Bad (193, i, 19, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUI19 (uv[i], op) # Exp (i, 19, op) THEN Bad (194, i, 19, op) END;
    END END;
  END G13;

PROCEDURE G14 () =
  (* unsigned, immediate on the left, operand in memory *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL0 (uv[i], op) # Exp (0, i, op) THEN Bad (195, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL0 (uv[i], op) # Exp (0, i, op) THEN Bad (196, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL1 (uv[i], op) # Exp (1, i, op) THEN Bad (197, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL1 (uv[i], op) # Exp (1, i, op) THEN Bad (198, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL2 (uv[i], op) # Exp (2, i, op) THEN Bad (199, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL2 (uv[i], op) # Exp (2, i, op) THEN Bad (200, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL3 (uv[i], op) # Exp (3, i, op) THEN Bad (201, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL3 (uv[i], op) # Exp (3, i, op) THEN Bad (202, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL4 (uv[i], op) # Exp (4, i, op) THEN Bad (203, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL4 (uv[i], op) # Exp (4, i, op) THEN Bad (204, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL5 (uv[i], op) # Exp (5, i, op) THEN Bad (205, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL5 (uv[i], op) # Exp (5, i, op) THEN Bad (206, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL6 (uv[i], op) # Exp (6, i, op) THEN Bad (207, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL6 (uv[i], op) # Exp (6, i, op) THEN Bad (208, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL7 (uv[i], op) # Exp (7, i, op) THEN Bad (209, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL7 (uv[i], op) # Exp (7, i, op) THEN Bad (210, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL8 (uv[i], op) # Exp (8, i, op) THEN Bad (211, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL8 (uv[i], op) # Exp (8, i, op) THEN Bad (212, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL9 (uv[i], op) # Exp (9, i, op) THEN Bad (213, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL9 (uv[i], op) # Exp (9, i, op) THEN Bad (214, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL10 (uv[i], op) # Exp (10, i, op) THEN Bad (215, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL10 (uv[i], op) # Exp (10, i, op) THEN Bad (216, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL11 (uv[i], op) # Exp (11, i, op) THEN Bad (217, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL11 (uv[i], op) # Exp (11, i, op) THEN Bad (218, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL12 (uv[i], op) # Exp (12, i, op) THEN Bad (219, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL12 (uv[i], op) # Exp (12, i, op) THEN Bad (220, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL13 (uv[i], op) # Exp (13, i, op) THEN Bad (221, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL13 (uv[i], op) # Exp (13, i, op) THEN Bad (222, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL14 (uv[i], op) # Exp (14, i, op) THEN Bad (223, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL14 (uv[i], op) # Exp (14, i, op) THEN Bad (224, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL15 (uv[i], op) # Exp (15, i, op) THEN Bad (225, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL15 (uv[i], op) # Exp (15, i, op) THEN Bad (226, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL16 (uv[i], op) # Exp (16, i, op) THEN Bad (227, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL16 (uv[i], op) # Exp (16, i, op) THEN Bad (228, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL17 (uv[i], op) # Exp (17, i, op) THEN Bad (229, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL17 (uv[i], op) # Exp (17, i, op) THEN Bad (230, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL18 (uv[i], op) # Exp (18, i, op) THEN Bad (231, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL18 (uv[i], op) # Exp (18, i, op) THEN Bad (232, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUL19 (uv[i], op) # Exp (19, i, op) THEN Bad (233, i, 19, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUL19 (uv[i], op) # Exp (19, i, op) THEN Bad (234, i, 19, op) END;
    END END;
  END G14;

PROCEDURE G15 () =
  (* unsigned, immediate on the right, operand in a register *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX0 (uv[i], op) # Exp (i, 0, op) THEN Bad (235, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX0 (uv[i], op) # Exp (i, 0, op) THEN Bad (236, i, 0, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX1 (uv[i], op) # Exp (i, 1, op) THEN Bad (237, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX1 (uv[i], op) # Exp (i, 1, op) THEN Bad (238, i, 1, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX2 (uv[i], op) # Exp (i, 2, op) THEN Bad (239, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX2 (uv[i], op) # Exp (i, 2, op) THEN Bad (240, i, 2, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX3 (uv[i], op) # Exp (i, 3, op) THEN Bad (241, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX3 (uv[i], op) # Exp (i, 3, op) THEN Bad (242, i, 3, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX4 (uv[i], op) # Exp (i, 4, op) THEN Bad (243, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX4 (uv[i], op) # Exp (i, 4, op) THEN Bad (244, i, 4, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX5 (uv[i], op) # Exp (i, 5, op) THEN Bad (245, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX5 (uv[i], op) # Exp (i, 5, op) THEN Bad (246, i, 5, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX6 (uv[i], op) # Exp (i, 6, op) THEN Bad (247, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX6 (uv[i], op) # Exp (i, 6, op) THEN Bad (248, i, 6, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX7 (uv[i], op) # Exp (i, 7, op) THEN Bad (249, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX7 (uv[i], op) # Exp (i, 7, op) THEN Bad (250, i, 7, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX8 (uv[i], op) # Exp (i, 8, op) THEN Bad (251, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX8 (uv[i], op) # Exp (i, 8, op) THEN Bad (252, i, 8, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX9 (uv[i], op) # Exp (i, 9, op) THEN Bad (253, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX9 (uv[i], op) # Exp (i, 9, op) THEN Bad (254, i, 9, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX10 (uv[i], op) # Exp (i, 10, op) THEN Bad (255, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX10 (uv[i], op) # Exp (i, 10, op) THEN Bad (256, i, 10, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX11 (uv[i], op) # Exp (i, 11, op) THEN Bad (257, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX11 (uv[i], op) # Exp (i, 11, op) THEN Bad (258, i, 11, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX12 (uv[i], op) # Exp (i, 12, op) THEN Bad (259, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX12 (uv[i], op) # Exp (i, 12, op) THEN Bad (260, i, 12, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX13 (uv[i], op) # Exp (i, 13, op) THEN Bad (261, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX13 (uv[i], op) # Exp (i, 13, op) THEN Bad (262, i, 13, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX14 (uv[i], op) # Exp (i, 14, op) THEN Bad (263, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX14 (uv[i], op) # Exp (i, 14, op) THEN Bad (264, i, 14, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX15 (uv[i], op) # Exp (i, 15, op) THEN Bad (265, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX15 (uv[i], op) # Exp (i, 15, op) THEN Bad (266, i, 15, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX16 (uv[i], op) # Exp (i, 16, op) THEN Bad (267, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX16 (uv[i], op) # Exp (i, 16, op) THEN Bad (268, i, 16, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX17 (uv[i], op) # Exp (i, 17, op) THEN Bad (269, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX17 (uv[i], op) # Exp (i, 17, op) THEN Bad (270, i, 17, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX18 (uv[i], op) # Exp (i, 18, op) THEN Bad (271, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX18 (uv[i], op) # Exp (i, 18, op) THEN Bad (272, i, 18, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF VUX19 (uv[i], op) # Exp (i, 19, op) THEN Bad (273, i, 19, op) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO
      IF BUX19 (uv[i], op) # Exp (i, 19, op) THEN Bad (274, i, 19, op) END;
    END END;
  END G15;

PROCEDURE G16 () =
  (* FOR over LONGINT around the word boundaries, up and down *)
  BEGIN
    IF Up (2147483646L, 2147483646L + 3L) # 4 THEN Bad (275, 0, 0, 0) END;
    IF Up (2147483646L + 3L, 2147483646L) # 0 THEN Bad (275, 0, 1, 0) END;
    IF Up (2147483646L, 2147483646L) # 1 THEN Bad (275, 0, 2, 0) END;
    IF Up (4294967294L, 4294967294L + 3L) # 4 THEN Bad (275, 0, 0, 0) END;
    IF Up (4294967294L + 3L, 4294967294L) # 0 THEN Bad (275, 0, 1, 0) END;
    IF Up (4294967294L, 4294967294L) # 1 THEN Bad (275, 0, 2, 0) END;
    IF Up ((-2147483650L), (-2147483650L) + 3L) # 4 THEN Bad (275, 0, 0, 0) END;
    IF Up ((-2147483650L) + 3L, (-2147483650L)) # 0 THEN Bad (275, 0, 1, 0) END;
    IF Up ((-2147483650L), (-2147483650L)) # 1 THEN Bad (275, 0, 2, 0) END;
    IF Up ((-2L), (-2L) + 3L) # 4 THEN Bad (275, 0, 0, 0) END;
    IF Up ((-2L) + 3L, (-2L)) # 0 THEN Bad (275, 0, 1, 0) END;
    IF Up ((-2L), (-2L)) # 1 THEN Bad (275, 0, 2, 0) END;
    IF Up ((-4294967298L), (-4294967298L) + 3L) # 4 THEN Bad (275, 0, 0, 0) END;
    IF Up ((-4294967298L) + 3L, (-4294967298L)) # 0 THEN Bad (275, 0, 1, 0) END;
    IF Up ((-4294967298L), (-4294967298L)) # 1 THEN Bad (275, 0, 2, 0) END;
    IF Up (4611686018427387903L, 4611686018427387903L + 3L) # 4 THEN Bad (275, 0, 0, 0) END;
    IF Up (4611686018427387903L + 3L, 4611686018427387903L) # 0 THEN Bad (275, 0, 1, 0) END;
    IF Up (4611686018427387903L, 4611686018427387903L) # 1 THEN Bad (275, 0, 2, 0) END;
    IF Up ((-4611686018427387904L), (-4611686018427387904L) + 3L) # 4 THEN Bad (275, 0, 0, 0) END;
    IF Up ((-4611686018427387904L) + 3L, (-4611686018427387904L)) # 0 THEN Bad (275, 0, 1, 0) END;
    IF Up ((-4611686018427387904L), (-4611686018427387904L)) # 1 THEN Bad (275, 0, 2, 0) END;
    IF Up (9223372034707292158L, 9223372034707292158L + 3L) # 4 THEN Bad (275, 0, 0, 0) END;
    IF Up (9223372034707292158L + 3L, 9223372034707292158L) # 0 THEN Bad (275, 0, 1, 0) END;
    IF Up (9223372034707292158L, 9223372034707292158L) # 1 THEN Bad (275, 0, 2, 0) END;
    IF Up (6442450942L, 6442450942L + 3L) # 4 THEN Bad (275, 0, 0, 0) END;
    IF Up (6442450942L + 3L, 6442450942L) # 0 THEN Bad (275, 0, 1, 0) END;
    IF Up (6442450942L, 6442450942L) # 1 THEN Bad (275, 0, 2, 0) END;
    IF Up ((-9223372036854775803L), (-9223372036854775803L) + 3L) # 4 THEN Bad (275, 0, 0, 0) END;
    IF Up ((-9223372036854775803L) + 3L, (-9223372036854775803L)) # 0 THEN Bad (275, 0, 1, 0) END;
    IF Up ((-9223372036854775803L), (-9223372036854775803L)) # 1 THEN Bad (275, 0, 2, 0) END;
    IF Down (2147483646L + 3L, 2147483646L) # 4 THEN Bad (276, 0, 0, 0) END;
    IF Down (2147483646L, 2147483646L + 3L) # 0 THEN Bad (276, 0, 1, 0) END;
    IF Down (4294967294L + 3L, 4294967294L) # 4 THEN Bad (276, 0, 0, 0) END;
    IF Down (4294967294L, 4294967294L + 3L) # 0 THEN Bad (276, 0, 1, 0) END;
    IF Down ((-2147483650L) + 3L, (-2147483650L)) # 4 THEN Bad (276, 0, 0, 0) END;
    IF Down ((-2147483650L), (-2147483650L) + 3L) # 0 THEN Bad (276, 0, 1, 0) END;
    IF Down ((-2L) + 3L, (-2L)) # 4 THEN Bad (276, 0, 0, 0) END;
    IF Down ((-2L), (-2L) + 3L) # 0 THEN Bad (276, 0, 1, 0) END;
    IF Down ((-4294967298L) + 3L, (-4294967298L)) # 4 THEN Bad (276, 0, 0, 0) END;
    IF Down ((-4294967298L), (-4294967298L) + 3L) # 0 THEN Bad (276, 0, 1, 0) END;
    IF Down (4611686018427387903L + 3L, 4611686018427387903L) # 4 THEN Bad (276, 0, 0, 0) END;
    IF Down (4611686018427387903L, 4611686018427387903L + 3L) # 0 THEN Bad (276, 0, 1, 0) END;
    IF Down ((-4611686018427387904L) + 3L, (-4611686018427387904L)) # 4 THEN Bad (276, 0, 0, 0) END;
    IF Down ((-4611686018427387904L), (-4611686018427387904L) + 3L) # 0 THEN Bad (276, 0, 1, 0) END;
    IF Down (9223372034707292158L + 3L, 9223372034707292158L) # 4 THEN Bad (276, 0, 0, 0) END;
    IF Down (9223372034707292158L, 9223372034707292158L + 3L) # 0 THEN Bad (276, 0, 1, 0) END;
    IF Down (6442450942L + 3L, 6442450942L) # 4 THEN Bad (276, 0, 0, 0) END;
    IF Down (6442450942L, 6442450942L + 3L) # 0 THEN Bad (276, 0, 1, 0) END;
    IF Down ((-9223372036854775803L) + 3L, (-9223372036854775803L)) # 4 THEN Bad (276, 0, 0, 0) END;
    IF Down ((-9223372036854775803L), (-9223372036854775803L) + 3L) # 0 THEN Bad (276, 0, 1, 0) END;
  END G16;

PROCEDURE G17 () =
  (* range check, assignment to a subrange: lower and upper *)
  BEGIN
    IF AsPos (FIRST (LONGINT)) # 1 THEN Bad (277, 0, 0, 0) END;
    IF AsPos ((-9223372036854775807L)) # 1 THEN Bad (277, 1, 0, 0) END;
    IF AsPos ((-4294967297L)) # 1 THEN Bad (277, 2, 0, 0) END;
    IF AsPos ((-4294967296L)) # 1 THEN Bad (277, 3, 0, 0) END;
    IF AsPos ((-2147483649L)) # 1 THEN Bad (277, 4, 0, 0) END;
    IF AsPos ((-2147483648L)) # 1 THEN Bad (277, 5, 0, 0) END;
    IF AsPos ((-2L)) # 1 THEN Bad (277, 6, 0, 0) END;
    IF AsPos ((-1L)) # 1 THEN Bad (277, 7, 0, 0) END;
    IF AsPos (0L) # 0 THEN Bad (277, 8, 0, 0) END;
    IF AsPos (1L) # 0 THEN Bad (277, 9, 0, 0) END;
    IF AsPos (2147483647L) # 0 THEN Bad (277, 10, 0, 0) END;
    IF AsPos (2147483648L) # 0 THEN Bad (277, 11, 0, 0) END;
    IF AsPos (4294967295L) # 0 THEN Bad (277, 12, 0, 0) END;
    IF AsPos (4294967296L) # 0 THEN Bad (277, 13, 0, 0) END;
    IF AsPos (4294967297L) # 0 THEN Bad (277, 14, 0, 0) END;
    IF AsPos (4999999999L) # 0 THEN Bad (277, 15, 0, 0) END;
    IF AsPos (5000000000L) # 0 THEN Bad (277, 16, 0, 0) END;
    IF AsPos (5000000001L) # 1 THEN Bad (277, 17, 0, 0) END;
    IF AsPos (6442450944L) # 1 THEN Bad (277, 18, 0, 0) END;
    IF AsPos (4611686018427387904L) # 1 THEN Bad (277, 19, 0, 0) END;
    IF AsPos (9223372034707292160L) # 1 THEN Bad (277, 20, 0, 0) END;
    IF AsPos (9223372036854775806L) # 1 THEN Bad (277, 21, 0, 0) END;
    IF AsPos (LAST (LONGINT)) # 1 THEN Bad (277, 22, 0, 0) END;
  END G17;

PROCEDURE G18 () =
  (* range check, one-sided subranges and a negative one *)
  BEGIN
    IF AsLo1 (FIRST (LONGINT)) # 1 THEN Bad (278, 0, 0, 0) END;
    IF AsLo1 ((-9223372036854775807L)) # 1 THEN Bad (278, 1, 0, 0) END;
    IF AsLo1 ((-4294967297L)) # 1 THEN Bad (278, 2, 0, 0) END;
    IF AsLo1 ((-4294967296L)) # 0 THEN Bad (278, 3, 0, 0) END;
    IF AsLo1 ((-4294967295L)) # 0 THEN Bad (278, 4, 0, 0) END;
    IF AsLo1 ((-2147483649L)) # 0 THEN Bad (278, 5, 0, 0) END;
    IF AsLo1 ((-2147483648L)) # 0 THEN Bad (278, 6, 0, 0) END;
    IF AsLo1 ((-2L)) # 0 THEN Bad (278, 7, 0, 0) END;
    IF AsLo1 ((-1L)) # 0 THEN Bad (278, 8, 0, 0) END;
    IF AsLo1 (0L) # 0 THEN Bad (278, 9, 0, 0) END;
    IF AsLo1 (1L) # 0 THEN Bad (278, 10, 0, 0) END;
    IF AsLo1 (2147483647L) # 0 THEN Bad (278, 11, 0, 0) END;
    IF AsLo1 (2147483648L) # 0 THEN Bad (278, 12, 0, 0) END;
    IF AsLo1 (4294967295L) # 0 THEN Bad (278, 13, 0, 0) END;
    IF AsLo1 (4294967296L) # 0 THEN Bad (278, 14, 0, 0) END;
    IF AsLo1 (4294967297L) # 0 THEN Bad (278, 15, 0, 0) END;
    IF AsLo1 (6442450944L) # 0 THEN Bad (278, 16, 0, 0) END;
    IF AsLo1 (4611686018427387904L) # 0 THEN Bad (278, 17, 0, 0) END;
    IF AsLo1 (9223372034707292160L) # 0 THEN Bad (278, 18, 0, 0) END;
    IF AsLo1 (9223372036854775806L) # 0 THEN Bad (278, 19, 0, 0) END;
    IF AsLo1 (LAST (LONGINT)) # 0 THEN Bad (278, 20, 0, 0) END;
    IF AsHi1 (FIRST (LONGINT)) # 0 THEN Bad (279, 0, 0, 0) END;
    IF AsHi1 ((-9223372036854775807L)) # 0 THEN Bad (279, 1, 0, 0) END;
    IF AsHi1 ((-4294967297L)) # 0 THEN Bad (279, 2, 0, 0) END;
    IF AsHi1 ((-4294967296L)) # 0 THEN Bad (279, 3, 0, 0) END;
    IF AsHi1 ((-2147483649L)) # 0 THEN Bad (279, 4, 0, 0) END;
    IF AsHi1 ((-2147483648L)) # 0 THEN Bad (279, 5, 0, 0) END;
    IF AsHi1 ((-2L)) # 0 THEN Bad (279, 6, 0, 0) END;
    IF AsHi1 ((-1L)) # 0 THEN Bad (279, 7, 0, 0) END;
    IF AsHi1 (0L) # 0 THEN Bad (279, 8, 0, 0) END;
    IF AsHi1 (1L) # 0 THEN Bad (279, 9, 0, 0) END;
    IF AsHi1 (2147483647L) # 0 THEN Bad (279, 10, 0, 0) END;
    IF AsHi1 (2147483648L) # 0 THEN Bad (279, 11, 0, 0) END;
    IF AsHi1 (4294967294L) # 0 THEN Bad (279, 12, 0, 0) END;
    IF AsHi1 (4294967295L) # 0 THEN Bad (279, 13, 0, 0) END;
    IF AsHi1 (4294967296L) # 1 THEN Bad (279, 14, 0, 0) END;
    IF AsHi1 (4294967297L) # 1 THEN Bad (279, 15, 0, 0) END;
    IF AsHi1 (6442450944L) # 1 THEN Bad (279, 16, 0, 0) END;
    IF AsHi1 (4611686018427387904L) # 1 THEN Bad (279, 17, 0, 0) END;
    IF AsHi1 (9223372034707292160L) # 1 THEN Bad (279, 18, 0, 0) END;
    IF AsHi1 (9223372036854775806L) # 1 THEN Bad (279, 19, 0, 0) END;
    IF AsHi1 (LAST (LONGINT)) # 1 THEN Bad (279, 20, 0, 0) END;
    IF AsNeg (FIRST (LONGINT)) # 1 THEN Bad (280, 0, 0, 0) END;
    IF AsNeg ((-9223372036854775807L)) # 1 THEN Bad (280, 1, 0, 0) END;
    IF AsNeg ((-5000000001L)) # 1 THEN Bad (280, 2, 0, 0) END;
    IF AsNeg ((-5000000000L)) # 0 THEN Bad (280, 3, 0, 0) END;
    IF AsNeg ((-4999999999L)) # 0 THEN Bad (280, 4, 0, 0) END;
    IF AsNeg ((-4294967297L)) # 0 THEN Bad (280, 5, 0, 0) END;
    IF AsNeg ((-4294967296L)) # 0 THEN Bad (280, 6, 0, 0) END;
    IF AsNeg ((-2147483649L)) # 0 THEN Bad (280, 7, 0, 0) END;
    IF AsNeg ((-2147483648L)) # 0 THEN Bad (280, 8, 0, 0) END;
    IF AsNeg ((-2L)) # 0 THEN Bad (280, 9, 0, 0) END;
    IF AsNeg ((-1L)) # 0 THEN Bad (280, 10, 0, 0) END;
    IF AsNeg (0L) # 1 THEN Bad (280, 11, 0, 0) END;
    IF AsNeg (1L) # 1 THEN Bad (280, 12, 0, 0) END;
    IF AsNeg (2147483647L) # 1 THEN Bad (280, 13, 0, 0) END;
    IF AsNeg (2147483648L) # 1 THEN Bad (280, 14, 0, 0) END;
    IF AsNeg (4294967295L) # 1 THEN Bad (280, 15, 0, 0) END;
    IF AsNeg (4294967296L) # 1 THEN Bad (280, 16, 0, 0) END;
    IF AsNeg (4294967297L) # 1 THEN Bad (280, 17, 0, 0) END;
    IF AsNeg (6442450944L) # 1 THEN Bad (280, 18, 0, 0) END;
    IF AsNeg (4611686018427387904L) # 1 THEN Bad (280, 19, 0, 0) END;
    IF AsNeg (9223372034707292160L) # 1 THEN Bad (280, 20, 0, 0) END;
    IF AsNeg (9223372036854775806L) # 1 THEN Bad (280, 21, 0, 0) END;
    IF AsNeg (LAST (LONGINT)) # 1 THEN Bad (280, 22, 0, 0) END;
  END G18;

PROCEDURE G19 () =
  (* INC and DEC of a subrange variable across the bounds *)
  BEGIN
    IF IncTop () # 10 THEN Bad (281, 0, 0, 0) END;
    IF DecBot () # 10 THEN Bad (282, 0, 0, 0) END;
    IF IncBig () # 10 THEN Bad (283, 0, 0, 0) END;
  END G19;

PROCEDURE G20 () =
  (* MAX on LONGINT, operands in every combination *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      IF MaxP (sv[i], sv[j]) # sv[MAX (i, j)] THEN Bad (284, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gA := sv[i]; gB := sv[j];
      IF MaxG () # sv[MAX (i, j)] THEN Bad (285, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      rec.x := sv[i]; rec.y := sv[j];
      IF MaxR (pr) # sv[MAX (i, j)] THEN Bad (286, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      IF MaxRM (sv[i]) # sv[MAX (i, j)] THEN Bad (287, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      IF MaxMR (sv[i]) # sv[MAX (i, j)] THEN Bad (288, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      IF MaxPG (sv[i]) # sv[MAX (i, j)] THEN Bad (289, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      IF MaxGP (sv[i]) # sv[MAX (i, j)] THEN Bad (290, i, j, 0) END;
    END END;
  END G20;

PROCEDURE G21 () =
  (* MIN on LONGINT, operands in every combination *)
  BEGIN
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      IF MinP (sv[i], sv[j]) # sv[MIN (i, j)] THEN Bad (291, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gA := sv[i]; gB := sv[j];
      IF MinG () # sv[MIN (i, j)] THEN Bad (292, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      rec.x := sv[i]; rec.y := sv[j];
      IF MinR (pr) # sv[MIN (i, j)] THEN Bad (293, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      IF MinRM (sv[i]) # sv[MIN (i, j)] THEN Bad (294, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      IF MinMR (sv[i]) # sv[MIN (i, j)] THEN Bad (295, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      IF MinPG (sv[i]) # sv[MIN (i, j)] THEN Bad (296, i, j, 0) END;
    END END;
    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO
      gB := sv[j];
      IF MinGP (sv[i]) # sv[MIN (i, j)] THEN Bad (297, i, j, 0) END;
    END END;
  END G21;

PROCEDURE G22 () =
  (* MAX and MIN against an immediate, both sides and a register *)
  BEGIN
    FOR i := 0 TO N - 1 DO
      IF MaxI0 (sv[i]) # sv[MAX (i, 0)] THEN Bad (298, i, 0, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ0 (sv[i]) # sv[MAX (i, 0)] THEN Bad (299, i, 0, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX0 (sv[i]) # sv[MAX (i, 0)] THEN Bad (300, i, 0, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI1 (sv[i]) # sv[MAX (i, 1)] THEN Bad (301, i, 1, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ1 (sv[i]) # sv[MAX (i, 1)] THEN Bad (302, i, 1, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX1 (sv[i]) # sv[MAX (i, 1)] THEN Bad (303, i, 1, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI2 (sv[i]) # sv[MAX (i, 2)] THEN Bad (304, i, 2, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ2 (sv[i]) # sv[MAX (i, 2)] THEN Bad (305, i, 2, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX2 (sv[i]) # sv[MAX (i, 2)] THEN Bad (306, i, 2, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI3 (sv[i]) # sv[MAX (i, 3)] THEN Bad (307, i, 3, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ3 (sv[i]) # sv[MAX (i, 3)] THEN Bad (308, i, 3, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX3 (sv[i]) # sv[MAX (i, 3)] THEN Bad (309, i, 3, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI4 (sv[i]) # sv[MAX (i, 4)] THEN Bad (310, i, 4, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ4 (sv[i]) # sv[MAX (i, 4)] THEN Bad (311, i, 4, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX4 (sv[i]) # sv[MAX (i, 4)] THEN Bad (312, i, 4, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI5 (sv[i]) # sv[MAX (i, 5)] THEN Bad (313, i, 5, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ5 (sv[i]) # sv[MAX (i, 5)] THEN Bad (314, i, 5, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX5 (sv[i]) # sv[MAX (i, 5)] THEN Bad (315, i, 5, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI6 (sv[i]) # sv[MAX (i, 6)] THEN Bad (316, i, 6, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ6 (sv[i]) # sv[MAX (i, 6)] THEN Bad (317, i, 6, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX6 (sv[i]) # sv[MAX (i, 6)] THEN Bad (318, i, 6, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI7 (sv[i]) # sv[MAX (i, 7)] THEN Bad (319, i, 7, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ7 (sv[i]) # sv[MAX (i, 7)] THEN Bad (320, i, 7, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX7 (sv[i]) # sv[MAX (i, 7)] THEN Bad (321, i, 7, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI8 (sv[i]) # sv[MAX (i, 8)] THEN Bad (322, i, 8, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ8 (sv[i]) # sv[MAX (i, 8)] THEN Bad (323, i, 8, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX8 (sv[i]) # sv[MAX (i, 8)] THEN Bad (324, i, 8, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI9 (sv[i]) # sv[MAX (i, 9)] THEN Bad (325, i, 9, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ9 (sv[i]) # sv[MAX (i, 9)] THEN Bad (326, i, 9, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX9 (sv[i]) # sv[MAX (i, 9)] THEN Bad (327, i, 9, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI10 (sv[i]) # sv[MAX (i, 10)] THEN Bad (328, i, 10, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ10 (sv[i]) # sv[MAX (i, 10)] THEN Bad (329, i, 10, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX10 (sv[i]) # sv[MAX (i, 10)] THEN Bad (330, i, 10, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI11 (sv[i]) # sv[MAX (i, 11)] THEN Bad (331, i, 11, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ11 (sv[i]) # sv[MAX (i, 11)] THEN Bad (332, i, 11, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX11 (sv[i]) # sv[MAX (i, 11)] THEN Bad (333, i, 11, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI12 (sv[i]) # sv[MAX (i, 12)] THEN Bad (334, i, 12, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ12 (sv[i]) # sv[MAX (i, 12)] THEN Bad (335, i, 12, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX12 (sv[i]) # sv[MAX (i, 12)] THEN Bad (336, i, 12, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI13 (sv[i]) # sv[MAX (i, 13)] THEN Bad (337, i, 13, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ13 (sv[i]) # sv[MAX (i, 13)] THEN Bad (338, i, 13, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX13 (sv[i]) # sv[MAX (i, 13)] THEN Bad (339, i, 13, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI14 (sv[i]) # sv[MAX (i, 14)] THEN Bad (340, i, 14, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ14 (sv[i]) # sv[MAX (i, 14)] THEN Bad (341, i, 14, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX14 (sv[i]) # sv[MAX (i, 14)] THEN Bad (342, i, 14, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI15 (sv[i]) # sv[MAX (i, 15)] THEN Bad (343, i, 15, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ15 (sv[i]) # sv[MAX (i, 15)] THEN Bad (344, i, 15, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX15 (sv[i]) # sv[MAX (i, 15)] THEN Bad (345, i, 15, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI16 (sv[i]) # sv[MAX (i, 16)] THEN Bad (346, i, 16, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ16 (sv[i]) # sv[MAX (i, 16)] THEN Bad (347, i, 16, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX16 (sv[i]) # sv[MAX (i, 16)] THEN Bad (348, i, 16, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI17 (sv[i]) # sv[MAX (i, 17)] THEN Bad (349, i, 17, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ17 (sv[i]) # sv[MAX (i, 17)] THEN Bad (350, i, 17, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX17 (sv[i]) # sv[MAX (i, 17)] THEN Bad (351, i, 17, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI18 (sv[i]) # sv[MAX (i, 18)] THEN Bad (352, i, 18, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ18 (sv[i]) # sv[MAX (i, 18)] THEN Bad (353, i, 18, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX18 (sv[i]) # sv[MAX (i, 18)] THEN Bad (354, i, 18, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxI19 (sv[i]) # sv[MAX (i, 19)] THEN Bad (355, i, 19, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxJ19 (sv[i]) # sv[MAX (i, 19)] THEN Bad (356, i, 19, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MaxX19 (sv[i]) # sv[MAX (i, 19)] THEN Bad (357, i, 19, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI0 (sv[i]) # sv[MIN (i, 0)] THEN Bad (358, i, 0, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ0 (sv[i]) # sv[MIN (i, 0)] THEN Bad (359, i, 0, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX0 (sv[i]) # sv[MIN (i, 0)] THEN Bad (360, i, 0, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI1 (sv[i]) # sv[MIN (i, 1)] THEN Bad (361, i, 1, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ1 (sv[i]) # sv[MIN (i, 1)] THEN Bad (362, i, 1, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX1 (sv[i]) # sv[MIN (i, 1)] THEN Bad (363, i, 1, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI2 (sv[i]) # sv[MIN (i, 2)] THEN Bad (364, i, 2, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ2 (sv[i]) # sv[MIN (i, 2)] THEN Bad (365, i, 2, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX2 (sv[i]) # sv[MIN (i, 2)] THEN Bad (366, i, 2, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI3 (sv[i]) # sv[MIN (i, 3)] THEN Bad (367, i, 3, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ3 (sv[i]) # sv[MIN (i, 3)] THEN Bad (368, i, 3, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX3 (sv[i]) # sv[MIN (i, 3)] THEN Bad (369, i, 3, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI4 (sv[i]) # sv[MIN (i, 4)] THEN Bad (370, i, 4, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ4 (sv[i]) # sv[MIN (i, 4)] THEN Bad (371, i, 4, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX4 (sv[i]) # sv[MIN (i, 4)] THEN Bad (372, i, 4, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI5 (sv[i]) # sv[MIN (i, 5)] THEN Bad (373, i, 5, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ5 (sv[i]) # sv[MIN (i, 5)] THEN Bad (374, i, 5, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX5 (sv[i]) # sv[MIN (i, 5)] THEN Bad (375, i, 5, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI6 (sv[i]) # sv[MIN (i, 6)] THEN Bad (376, i, 6, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ6 (sv[i]) # sv[MIN (i, 6)] THEN Bad (377, i, 6, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX6 (sv[i]) # sv[MIN (i, 6)] THEN Bad (378, i, 6, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI7 (sv[i]) # sv[MIN (i, 7)] THEN Bad (379, i, 7, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ7 (sv[i]) # sv[MIN (i, 7)] THEN Bad (380, i, 7, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX7 (sv[i]) # sv[MIN (i, 7)] THEN Bad (381, i, 7, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI8 (sv[i]) # sv[MIN (i, 8)] THEN Bad (382, i, 8, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ8 (sv[i]) # sv[MIN (i, 8)] THEN Bad (383, i, 8, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX8 (sv[i]) # sv[MIN (i, 8)] THEN Bad (384, i, 8, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI9 (sv[i]) # sv[MIN (i, 9)] THEN Bad (385, i, 9, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ9 (sv[i]) # sv[MIN (i, 9)] THEN Bad (386, i, 9, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX9 (sv[i]) # sv[MIN (i, 9)] THEN Bad (387, i, 9, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI10 (sv[i]) # sv[MIN (i, 10)] THEN Bad (388, i, 10, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ10 (sv[i]) # sv[MIN (i, 10)] THEN Bad (389, i, 10, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX10 (sv[i]) # sv[MIN (i, 10)] THEN Bad (390, i, 10, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI11 (sv[i]) # sv[MIN (i, 11)] THEN Bad (391, i, 11, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ11 (sv[i]) # sv[MIN (i, 11)] THEN Bad (392, i, 11, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX11 (sv[i]) # sv[MIN (i, 11)] THEN Bad (393, i, 11, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI12 (sv[i]) # sv[MIN (i, 12)] THEN Bad (394, i, 12, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ12 (sv[i]) # sv[MIN (i, 12)] THEN Bad (395, i, 12, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX12 (sv[i]) # sv[MIN (i, 12)] THEN Bad (396, i, 12, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI13 (sv[i]) # sv[MIN (i, 13)] THEN Bad (397, i, 13, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ13 (sv[i]) # sv[MIN (i, 13)] THEN Bad (398, i, 13, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX13 (sv[i]) # sv[MIN (i, 13)] THEN Bad (399, i, 13, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI14 (sv[i]) # sv[MIN (i, 14)] THEN Bad (400, i, 14, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ14 (sv[i]) # sv[MIN (i, 14)] THEN Bad (401, i, 14, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX14 (sv[i]) # sv[MIN (i, 14)] THEN Bad (402, i, 14, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI15 (sv[i]) # sv[MIN (i, 15)] THEN Bad (403, i, 15, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ15 (sv[i]) # sv[MIN (i, 15)] THEN Bad (404, i, 15, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX15 (sv[i]) # sv[MIN (i, 15)] THEN Bad (405, i, 15, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI16 (sv[i]) # sv[MIN (i, 16)] THEN Bad (406, i, 16, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ16 (sv[i]) # sv[MIN (i, 16)] THEN Bad (407, i, 16, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX16 (sv[i]) # sv[MIN (i, 16)] THEN Bad (408, i, 16, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI17 (sv[i]) # sv[MIN (i, 17)] THEN Bad (409, i, 17, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ17 (sv[i]) # sv[MIN (i, 17)] THEN Bad (410, i, 17, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX17 (sv[i]) # sv[MIN (i, 17)] THEN Bad (411, i, 17, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI18 (sv[i]) # sv[MIN (i, 18)] THEN Bad (412, i, 18, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ18 (sv[i]) # sv[MIN (i, 18)] THEN Bad (413, i, 18, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX18 (sv[i]) # sv[MIN (i, 18)] THEN Bad (414, i, 18, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinI19 (sv[i]) # sv[MIN (i, 19)] THEN Bad (415, i, 19, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinJ19 (sv[i]) # sv[MIN (i, 19)] THEN Bad (416, i, 19, 0) END;
    END;
    FOR i := 0 TO N - 1 DO
      IF MinX19 (sv[i]) # sv[MIN (i, 19)] THEN Bad (417, i, 19, 0) END;
    END;
  END G22;

PROCEDURE G23 () =
  (* ABS on LONGINT (FIRST excluded: it overflows) *)
  BEGIN
    FOR i := 1 TO N - 1 DO
      IF AbsP (sv[i]) # av[i] THEN Bad (418, i, 0, 0) END;
    END;
    FOR i := 1 TO N - 1 DO
      gA := sv[i];
      IF AbsG () # av[i] THEN Bad (419, i, 0, 0) END;
    END;
    FOR i := 1 TO N - 1 DO
      rec.x := sv[i];
      IF AbsR (pr) # av[i] THEN Bad (420, i, 0, 0) END;
    END;
    FOR i := 1 TO N - 1 DO
      IF AbsX (sv[i]) # av[i] THEN Bad (421, i, 0, 0) END;
    END;
  END G23;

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
  Begin (13);  G13 ();  Finish ();
  Begin (14);  G14 ();  Finish ();
  Begin (15);  G15 ();  Finish ();
  Begin (16);  G16 ();  Finish ();
  Begin (17);  G17 ();  Finish ();
  Begin (18);  G18 ();  Finish ();
  Begin (19);  G19 ();  Finish ();
  Begin (20);  G20 ();  Finish ();
  Begin (21);  G21 ();  Finish ();
  Begin (22);  G22 ();  Finish ();
  Begin (23);  G23 ();  Finish ();

  Ch ('D');  Ch ('O');  Ch ('N');  Ch ('E');  Ch ('\n');
END Hello.
