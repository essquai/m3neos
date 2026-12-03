(* ms26: self-checking tests for the m3x86 generator, third tier
   (generator-only: nothing here allocates, raises or needs type cells).

     T1   MAX / MIN on LONGINT (equal high words, low words across 2^31)
     T2   Long.Shift       T3  Long.Rotate      T4  Word.Shift/Rotate
     T5   Word/Long Extract and Insert
     T6   unsigned 64-bit Long.Divide / Long.Mod
     T7   unsigned 64-bit Long.LT/LE/GT/GE
     T8-T11  large record / array copies, fills, odd sizes (mem* helpers)

   64-bit range checks and CASE on LONGINT live in ms26b, a separate
   image, because a generator assert there would hide every result here.

   Operands are variables so the front end cannot fold the expression. *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot, Word, Long;

TYPE
  Wide   = RECORD a: ARRAY [0..63] OF INTEGER END;
  Guard  = RECORD pre: ARRAY [0..3] OF CHAR;
                  body: ARRAY [0..36] OF CHAR;
                  post: ARRAY [0..3] OF CHAR END;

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

(* T1 *)
PROCEDURE MaxMin64 (): BOOLEAN =
  VAR a, b: LONGINT;
  BEGIN
    a := 4294967297L;  b := 8589934591L;
    IF MAX (a, b) # 8589934591L THEN RETURN FALSE END;
    IF MIN (a, b) # 4294967297L THEN RETURN FALSE END;
    a := 8589934591L;  b := 4294967297L;
    IF MAX (a, b) # 8589934591L THEN RETURN FALSE END;
    IF MIN (a, b) # 4294967297L THEN RETURN FALSE END;
    a := -4294967295L;  b := -2147483648L;
    IF MAX (a, b) # -2147483648L THEN RETURN FALSE END;
    IF MIN (a, b) # -4294967295L THEN RETURN FALSE END;
    a := 9223372032559808512L;  b := 9223372034707292160L;
    IF MAX (a, b) # 9223372034707292160L THEN RETURN FALSE END;
    IF MIN (a, b) # 9223372032559808512L THEN RETURN FALSE END;
    a := 5L;  b := -5L;
    IF MAX (a, b) # 5L THEN RETURN FALSE END;
    IF MIN (a, b) # -5L THEN RETURN FALSE END;
    a := (-9223372036854775807L - 1L);  b := 9223372036854775807L;
    IF MAX (a, b) # 9223372036854775807L THEN RETURN FALSE END;
    IF MIN (a, b) # (-9223372036854775807L - 1L) THEN RETURN FALSE END;
    a := 3L;  b := 3L;
    IF MAX (a, b) # 3L THEN RETURN FALSE END;
    IF MIN (a, b) # 3L THEN RETURN FALSE END;
    a := 8589934592L;  b := 8589934591L;
    IF MAX (a, b) # 8589934592L THEN RETURN FALSE END;
    IF MIN (a, b) # 8589934591L THEN RETURN FALSE END;
    a := -8589934587L;  b := -6442450939L;
    IF MAX (a, b) # -6442450939L THEN RETURN FALSE END;
    IF MIN (a, b) # -8589934587L THEN RETURN FALSE END;
    RETURN TRUE;
  END MaxMin64;

(* T2 *)
PROCEDURE LongShift (): BOOLEAN =
  VAR v := 81985529216486895L;  w := -81985529216486896L;
      n1 := 12;  n2 := -12;  n3 := 64;  n4 := -64;  n5 := 0;  n6 := 32;  n7 := -32;  n8 := 63;  n9 := -63;
  BEGIN
    IF Long.Shift (v, 4) # 1311768467463790320L THEN RETURN FALSE END;
    IF Long.Shift (v, -4) # 5124095576030430L THEN RETURN FALSE END;
    IF Long.Shift (v, 36) # -7296712173873528832L THEN RETURN FALSE END;
    IF Long.Shift (v, -36) # 1193046L THEN RETURN FALSE END;
    IF Long.Shift (v, 63) # (-9223372036854775807L - 1L) THEN RETURN FALSE END;
    IF Long.Shift (v, -63) # 0L THEN RETURN FALSE END;
    IF Long.Shift (v, 1) # 163971058432973790L THEN RETURN FALSE END;
    IF Long.Shift (v, -1) # 40992764608243447L THEN RETURN FALSE END;
    IF Long.Shift (v, n1) # 3771334343958392832L THEN RETURN FALSE END;
    IF Long.Shift (v, n2) # 20015998343868L THEN RETURN FALSE END;
    IF Long.Shift (v, n3) # 0L THEN RETURN FALSE END;
    IF Long.Shift (v, n4) # 0L THEN RETURN FALSE END;
    IF Long.Shift (v, n5) # 81985529216486895L THEN RETURN FALSE END;
    IF Long.Shift (v, n6) # -8526495043115024384L THEN RETURN FALSE END;
    IF Long.Shift (v, n7) # 19088743L THEN RETURN FALSE END;
    IF Long.Shift (v, n8) # (-9223372036854775807L - 1L) THEN RETURN FALSE END;
    IF Long.Shift (v, n9) # 0L THEN RETURN FALSE END;
    IF Long.Shift (w, 4) # -1311768467463790336L THEN RETURN FALSE END;
    IF Long.Shift (w, -4) # 1147797409030816545L THEN RETURN FALSE END;
    IF Long.Shift (w, 36) # 7296712105154052096L THEN RETURN FALSE END;
    IF Long.Shift (w, -36) # 267242409L THEN RETURN FALSE END;
    IF Long.Shift (w, 63) # 0L THEN RETURN FALSE END;
    IF Long.Shift (w, -63) # 1L THEN RETURN FALSE END;
    IF Long.Shift (w, 1) # -163971058432973792L THEN RETURN FALSE END;
    IF Long.Shift (w, -1) # 9182379272246532360L THEN RETURN FALSE END;
    IF Long.Shift (w, n1) # -3771334343958396928L THEN RETURN FALSE END;
    IF Long.Shift (w, n2) # 4483583629026627L THEN RETURN FALSE END;
    IF Long.Shift (w, n3) # 0L THEN RETURN FALSE END;
    IF Long.Shift (w, n4) # 0L THEN RETURN FALSE END;
    IF Long.Shift (w, n5) # -81985529216486896L THEN RETURN FALSE END;
    IF Long.Shift (w, n6) # 8526495038820057088L THEN RETURN FALSE END;
    IF Long.Shift (w, n7) # 4275878552L THEN RETURN FALSE END;
    IF Long.Shift (w, n8) # 0L THEN RETURN FALSE END;
    IF Long.Shift (w, n9) # 1L THEN RETURN FALSE END;
    RETURN TRUE;
  END LongShift;

(* T3 *)
PROCEDURE LongRotate (): BOOLEAN =
  VAR v := 81985529216486895L;  w := -81985529216486896L;
      n1 := 12;  n2 := -12;  n3 := 64;  n4 := -64;  n5 := 0;  n6 := 32;  n7 := -32;  n8 := 63;  n9 := -63;
  BEGIN
    IF Long.Rotate (v, 4) # 1311768467463790320L THEN RETURN FALSE END;
    IF Long.Rotate (v, -4) # -1147797409030816546L THEN RETURN FALSE END;
    IF Long.Rotate (v, 36) # -7296712173568108936L THEN RETURN FALSE END;
    IF Long.Rotate (v, -36) # 8690466096661279830L THEN RETURN FALSE END;
    IF Long.Rotate (v, 63) # -9182379272246532361L THEN RETURN FALSE END;
    IF Long.Rotate (v, -63) # 163971058432973790L THEN RETURN FALSE END;
    IF Long.Rotate (v, 1) # 163971058432973790L THEN RETURN FALSE END;
    IF Long.Rotate (v, -1) # -9182379272246532361L THEN RETURN FALSE END;
    IF Long.Rotate (v, 32) # -8526495043095935641L THEN RETURN FALSE END;
    IF Long.Rotate (v, -32) # -8526495043095935641L THEN RETURN FALSE END;
    IF Long.Rotate (v, n1) # 3771334343958392850L THEN RETURN FALSE END;
    IF Long.Rotate (v, n2) # -2382384186880648516L THEN RETURN FALSE END;
    IF Long.Rotate (v, n3) # 81985529216486895L THEN RETURN FALSE END;
    IF Long.Rotate (v, n4) # 81985529216486895L THEN RETURN FALSE END;
    IF Long.Rotate (v, n5) # 81985529216486895L THEN RETURN FALSE END;
    IF Long.Rotate (v, n6) # -8526495043095935641L THEN RETURN FALSE END;
    IF Long.Rotate (v, n7) # -8526495043095935641L THEN RETURN FALSE END;
    IF Long.Rotate (v, n8) # -9182379272246532361L THEN RETURN FALSE END;
    IF Long.Rotate (v, n9) # 163971058432973790L THEN RETURN FALSE END;
    IF Long.Rotate (w, 4) # -1311768467463790321L THEN RETURN FALSE END;
    IF Long.Rotate (w, -4) # 1147797409030816545L THEN RETURN FALSE END;
    IF Long.Rotate (w, 36) # 7296712173568108935L THEN RETURN FALSE END;
    IF Long.Rotate (w, -36) # -8690466096661279831L THEN RETURN FALSE END;
    IF Long.Rotate (w, 63) # 9182379272246532360L THEN RETURN FALSE END;
    IF Long.Rotate (w, -63) # -163971058432973791L THEN RETURN FALSE END;
    IF Long.Rotate (w, 1) # -163971058432973791L THEN RETURN FALSE END;
    IF Long.Rotate (w, -1) # 9182379272246532360L THEN RETURN FALSE END;
    IF Long.Rotate (w, 32) # 8526495043095935640L THEN RETURN FALSE END;
    IF Long.Rotate (w, -32) # 8526495043095935640L THEN RETURN FALSE END;
    IF Long.Rotate (w, n1) # -3771334343958392851L THEN RETURN FALSE END;
    IF Long.Rotate (w, n2) # 2382384186880648515L THEN RETURN FALSE END;
    IF Long.Rotate (w, n3) # -81985529216486896L THEN RETURN FALSE END;
    IF Long.Rotate (w, n4) # -81985529216486896L THEN RETURN FALSE END;
    IF Long.Rotate (w, n5) # -81985529216486896L THEN RETURN FALSE END;
    IF Long.Rotate (w, n6) # 8526495043095935640L THEN RETURN FALSE END;
    IF Long.Rotate (w, n7) # 8526495043095935640L THEN RETURN FALSE END;
    IF Long.Rotate (w, n8) # 9182379272246532360L THEN RETURN FALSE END;
    IF Long.Rotate (w, n9) # -163971058432973791L THEN RETURN FALSE END;
    RETURN TRUE;
  END LongRotate;

(* T4 *)
PROCEDURE WordShiftRotate (): BOOLEAN =
  VAR v := 305419896;  w := -1698898192;
      n1 := 5;  n2 := -5;  n3 := 32;  n4 := -32;  n5 := 0;  n6 := 31;  n7 := -31;  n8 := 17;
  BEGIN
    IF Word.Shift (v, 4) # 591751040 THEN RETURN FALSE END;
    IF Word.Rotate (v, 4) # 591751041 THEN RETURN FALSE END;
    IF Word.Shift (v, -4) # 19088743 THEN RETURN FALSE END;
    IF Word.Rotate (v, -4) # -2128394905 THEN RETURN FALSE END;
    IF Word.Shift (v, 16) # 1450704896 THEN RETURN FALSE END;
    IF Word.Rotate (v, 16) # 1450709556 THEN RETURN FALSE END;
    IF Word.Shift (v, -16) # 4660 THEN RETURN FALSE END;
    IF Word.Rotate (v, -16) # 1450709556 THEN RETURN FALSE END;
    IF Word.Shift (v, 31) # 0 THEN RETURN FALSE END;
    IF Word.Rotate (v, 31) # 152709948 THEN RETURN FALSE END;
    IF Word.Shift (v, -31) # 0 THEN RETURN FALSE END;
    IF Word.Rotate (v, -31) # 610839792 THEN RETURN FALSE END;
    IF Word.Shift (v, 1) # 610839792 THEN RETURN FALSE END;
    IF Word.Rotate (v, 1) # 610839792 THEN RETURN FALSE END;
    IF Word.Shift (v, -1) # 152709948 THEN RETURN FALSE END;
    IF Word.Rotate (v, -1) # 152709948 THEN RETURN FALSE END;
    IF Word.Shift (v, n1) # 1183502080 THEN RETURN FALSE END;
    IF Word.Rotate (v, n1) # 1183502082 THEN RETURN FALSE END;
    IF Word.Shift (v, n2) # 9544371 THEN RETURN FALSE END;
    IF Word.Rotate (v, n2) # -1064197453 THEN RETURN FALSE END;
    IF Word.Shift (v, n3) # 0 THEN RETURN FALSE END;
    IF Word.Rotate (v, n3) # 305419896 THEN RETURN FALSE END;
    IF Word.Shift (v, n4) # 0 THEN RETURN FALSE END;
    IF Word.Rotate (v, n4) # 305419896 THEN RETURN FALSE END;
    IF Word.Shift (v, n5) # 305419896 THEN RETURN FALSE END;
    IF Word.Rotate (v, n5) # 305419896 THEN RETURN FALSE END;
    IF Word.Shift (v, n6) # 0 THEN RETURN FALSE END;
    IF Word.Rotate (v, n6) # 152709948 THEN RETURN FALSE END;
    IF Word.Shift (v, n7) # 0 THEN RETURN FALSE END;
    IF Word.Rotate (v, n7) # 610839792 THEN RETURN FALSE END;
    IF Word.Shift (v, n8) # -1393557504 THEN RETURN FALSE END;
    IF Word.Rotate (v, n8) # -1393548184 THEN RETURN FALSE END;
    IF Word.Shift (w, 4) # -1412567296 THEN RETURN FALSE END;
    IF Word.Rotate (w, 4) # -1412567287 THEN RETURN FALSE END;
    IF Word.Shift (w, -4) # 162254319 THEN RETURN FALSE END;
    IF Word.Rotate (w, -4) # 162254319 THEN RETURN FALSE END;
    IF Word.Shift (w, 16) # -554696704 THEN RETURN FALSE END;
    IF Word.Rotate (w, 16) # -554657092 THEN RETURN FALSE END;
    IF Word.Shift (w, -16) # 39612 THEN RETURN FALSE END;
    IF Word.Rotate (w, -16) # -554657092 THEN RETURN FALSE END;
    IF Word.Shift (w, 31) # 0 THEN RETURN FALSE END;
    IF Word.Rotate (w, 31) # 1298034552 THEN RETURN FALSE END;
    IF Word.Shift (w, -31) # 1 THEN RETURN FALSE END;
    IF Word.Rotate (w, -31) # 897170913 THEN RETURN FALSE END;
    IF Word.Shift (w, 1) # 897170912 THEN RETURN FALSE END;
    IF Word.Rotate (w, 1) # 897170913 THEN RETURN FALSE END;
    IF Word.Shift (w, -1) # 1298034552 THEN RETURN FALSE END;
    IF Word.Rotate (w, -1) # 1298034552 THEN RETURN FALSE END;
    IF Word.Shift (w, n1) # 1469832704 THEN RETURN FALSE END;
    IF Word.Rotate (w, n1) # 1469832723 THEN RETURN FALSE END;
    IF Word.Shift (w, n2) # 81127159 THEN RETURN FALSE END;
    IF Word.Rotate (w, n2) # -2066356489 THEN RETURN FALSE END;
    IF Word.Shift (w, n3) # 0 THEN RETURN FALSE END;
    IF Word.Rotate (w, n3) # -1698898192 THEN RETURN FALSE END;
    IF Word.Shift (w, n4) # 0 THEN RETURN FALSE END;
    IF Word.Rotate (w, n4) # -1698898192 THEN RETURN FALSE END;
    IF Word.Shift (w, n5) # -1698898192 THEN RETURN FALSE END;
    IF Word.Rotate (w, n5) # -1698898192 THEN RETURN FALSE END;
    IF Word.Shift (w, n6) # 0 THEN RETURN FALSE END;
    IF Word.Rotate (w, n6) # 1298034552 THEN RETURN FALSE END;
    IF Word.Shift (w, n7) # 1 THEN RETURN FALSE END;
    IF Word.Rotate (w, n7) # 897170913 THEN RETURN FALSE END;
    IF Word.Shift (w, n8) # -1109393408 THEN RETURN FALSE END;
    IF Word.Rotate (w, n8) # -1109314183 THEN RETURN FALSE END;
    RETURN TRUE;
  END WordShiftRotate;

(* T5 *)
PROCEDURE ExtractInsert (): BOOLEAN =
  VAR v := 305419896;  w := -1698898192;  lv := 81985529216486895L;  lw := -81985529216486896L;
      i := 4;  n := 12;  j := 20;  m := 8;  y := 21845;  ly := 1431655765L;
  BEGIN
    IF Word.Extract (v, 0, 8) # 120 THEN RETURN FALSE END;
    IF Word.Extract (v, 4, 8) # 103 THEN RETURN FALSE END;
    IF Word.Extract (v, 8, 16) # 13398 THEN RETURN FALSE END;
    IF Word.Extract (v, 0, 32) # 305419896 THEN RETURN FALSE END;
    IF Word.Extract (v, 28, 4) # 1 THEN RETURN FALSE END;
    IF Word.Extract (v, 31, 1) # 0 THEN RETURN FALSE END;
    IF Word.Extract (v, 0, 0) # 0 THEN RETURN FALSE END;
    IF Word.Extract (v, 5, 27) # 9544371 THEN RETURN FALSE END;
    IF Word.Extract (v, i, n) # 1383 THEN RETURN FALSE END;
    IF Word.Extract (v, j, m) # 35 THEN RETURN FALSE END;
    IF Word.Insert (v, 21845, 0, 8) # 305419861 THEN RETURN FALSE END;
    IF Word.Insert (v, 21845, 4, 8) # 305419608 THEN RETURN FALSE END;
    IF Word.Insert (v, 21845, 8, 16) # 307582328 THEN RETURN FALSE END;
    IF Word.Insert (v, 21845, 0, 32) # 21845 THEN RETURN FALSE END;
    IF Word.Insert (v, 21845, 28, 4) # 1379161720 THEN RETURN FALSE END;
    IF Word.Insert (v, 21845, 31, 1) # -1842063752 THEN RETURN FALSE END;
    IF Word.Insert (v, 21845, 5, 27) # 699064 THEN RETURN FALSE END;
    IF Word.Insert (v, y, i, n) # 305419608 THEN RETURN FALSE END;
    IF Word.Insert (v, y, j, m) # 357848696 THEN RETURN FALSE END;
    IF Word.Extract (w, 0, 8) # 240 THEN RETURN FALSE END;
    IF Word.Extract (w, 4, 8) # 239 THEN RETURN FALSE END;
    IF Word.Extract (w, 8, 16) # 48350 THEN RETURN FALSE END;
    IF Word.Extract (w, 0, 32) # -1698898192 THEN RETURN FALSE END;
    IF Word.Extract (w, 28, 4) # 9 THEN RETURN FALSE END;
    IF Word.Extract (w, 31, 1) # 1 THEN RETURN FALSE END;
    IF Word.Extract (w, 0, 0) # 0 THEN RETURN FALSE END;
    IF Word.Extract (w, 5, 27) # 81127159 THEN RETURN FALSE END;
    IF Word.Extract (w, i, n) # 3567 THEN RETURN FALSE END;
    IF Word.Extract (w, j, m) # 171 THEN RETURN FALSE END;
    IF Word.Insert (w, 21845, 0, 8) # -1698898347 THEN RETURN FALSE END;
    IF Word.Insert (w, 21845, 4, 8) # -1698900656 THEN RETURN FALSE END;
    IF Word.Insert (w, 21845, 8, 16) # -1705683472 THEN RETURN FALSE END;
    IF Word.Insert (w, 21845, 0, 32) # 21845 THEN RETURN FALSE END;
    IF Word.Insert (w, 21845, 28, 4) # 1522327280 THEN RETURN FALSE END;
    IF Word.Insert (w, 21845, 31, 1) # -1698898192 THEN RETURN FALSE END;
    IF Word.Insert (w, 21845, 5, 27) # 699056 THEN RETURN FALSE END;
    IF Word.Insert (w, y, i, n) # -1698933424 THEN RETURN FALSE END;
    IF Word.Insert (w, y, j, m) # -1789075728 THEN RETURN FALSE END;
    IF Long.Extract (lv, 0, 8) # 239L THEN RETURN FALSE END;
    IF Long.Extract (lv, 4, 8) # 222L THEN RETURN FALSE END;
    IF Long.Extract (lv, 8, 16) # 43981L THEN RETURN FALSE END;
    IF Long.Extract (lv, 0, 32) # 2309737967L THEN RETURN FALSE END;
    IF Long.Extract (lv, 28, 4) # 8L THEN RETURN FALSE END;
    IF Long.Extract (lv, 31, 1) # 1L THEN RETURN FALSE END;
    IF Long.Extract (lv, 32, 8) # 103L THEN RETURN FALSE END;
    IF Long.Extract (lv, 36, 28) # 1193046L THEN RETURN FALSE END;
    IF Long.Extract (lv, 0, 64) # 81985529216486895L THEN RETURN FALSE END;
    IF Long.Extract (lv, 63, 1) # 0L THEN RETURN FALSE END;
    IF Long.Extract (lv, 0, 0) # 0L THEN RETURN FALSE END;
    IF Long.Extract (lv, i, n) # 3294L THEN RETURN FALSE END;
    IF Long.Extract (lv, j, m) # 154L THEN RETURN FALSE END;
    IF Long.Insert (lv, 1431655765L, 0, 8) # 81985529216486741L THEN RETURN FALSE END;
    IF Long.Insert (lv, 1431655765L, 4, 8) # 81985529216484703L THEN RETURN FALSE END;
    IF Long.Insert (lv, 1431655765L, 8, 16) # 81985529210820079L THEN RETURN FALSE END;
    IF Long.Insert (lv, 1431655765L, 0, 32) # 81985528338404693L THEN RETURN FALSE END;
    IF Long.Insert (lv, 1431655765L, 28, 4) # 81985528411180527L THEN RETURN FALSE END;
    IF Long.Insert (lv, 1431655765L, 31, 1) # 81985529216486895L THEN RETURN FALSE END;
    IF Long.Insert (lv, 1431655765L, 32, 8) # 81985451907075567L THEN RETURN FALSE END;
    IF Long.Insert (lv, 1431655765L, 36, 28) # 6148914700704533999L THEN RETURN FALSE END;
    IF Long.Insert (lv, 1431655765L, 63, 1) # -9141386507638288913L THEN RETURN FALSE END;
    IF Long.Insert (lv, ly, i, n) # 81985529216456031L THEN RETURN FALSE END;
    IF Long.Insert (lv, ly, j, m) # 81985529144135151L THEN RETURN FALSE END;
    IF Long.Extract (lw, 0, 8) # 16L THEN RETURN FALSE END;
    IF Long.Extract (lw, 4, 8) # 33L THEN RETURN FALSE END;
    IF Long.Extract (lw, 8, 16) # 21554L THEN RETURN FALSE END;
    IF Long.Extract (lw, 0, 32) # 1985229328L THEN RETURN FALSE END;
    IF Long.Extract (lw, 28, 4) # 7L THEN RETURN FALSE END;
    IF Long.Extract (lw, 31, 1) # 0L THEN RETURN FALSE END;
    IF Long.Extract (lw, 32, 8) # 152L THEN RETURN FALSE END;
    IF Long.Extract (lw, 36, 28) # 267242409L THEN RETURN FALSE END;
    IF Long.Extract (lw, 0, 64) # -81985529216486896L THEN RETURN FALSE END;
    IF Long.Extract (lw, 63, 1) # 1L THEN RETURN FALSE END;
    IF Long.Extract (lw, 0, 0) # 0L THEN RETURN FALSE END;
    IF Long.Extract (lw, i, n) # 801L THEN RETURN FALSE END;
    IF Long.Extract (lw, j, m) # 101L THEN RETURN FALSE END;
    IF Long.Insert (lw, 1431655765L, 0, 8) # -81985529216486827L THEN RETURN FALSE END;
    IF Long.Insert (lw, 1431655765L, 4, 8) # -81985529216486064L THEN RETURN FALSE END;
    IF Long.Insert (lw, 1431655765L, 8, 16) # -81985529216412400L THEN RETURN FALSE END;
    IF Long.Insert (lw, 1431655765L, 0, 32) # -81985529770060459L THEN RETURN FALSE END;
    IF Long.Insert (lw, 1431655765L, 28, 4) # -81985529753357808L THEN RETURN FALSE END;
    IF Long.Insert (lw, 1431655765L, 31, 1) # -81985527069003248L THEN RETURN FALSE END;
    IF Long.Insert (lw, 1431655765L, 32, 8) # -81985816979295728L THEN RETURN FALSE END;
    IF Long.Insert (lw, 1431655765L, 36, 28) # 6148914704674992656L THEN RETURN FALSE END;
    IF Long.Insert (lw, 1431655765L, 63, 1) # -81985529216486896L THEN RETURN FALSE END;
    IF Long.Insert (lw, ly, i, n) # -81985529216477872L THEN RETURN FALSE END;
    IF Long.Insert (lw, ly, j, m) # -81985529233264112L THEN RETURN FALSE END;
    RETURN TRUE;
  END ExtractInsert;

(* T6 *)
PROCEDURE UDivMod (): BOOLEAN =
  VAR a, b: LONGINT;
  BEGIN
    a := (-9223372036854775807L - 1L);  b := 3L;
    IF Long.Divide (a, b) # 3074457345618258602L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 2L THEN RETURN FALSE END;
    a := (-9223372036854775807L - 1L);  b := 4294967297L;
    IF Long.Divide (a, b) # 2147483647L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 2147483649L THEN RETURN FALSE END;
    a := -1L;  b := 4294967295L;
    IF Long.Divide (a, b) # 4294967297L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 0L THEN RETURN FALSE END;
    a := -1L;  b := 16L;
    IF Long.Divide (a, b) # 1152921504606846975L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 15L THEN RETURN FALSE END;
    a := 10000000000L;  b := 3L;
    IF Long.Divide (a, b) # 3333333333L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 1L THEN RETURN FALSE END;
    a := 1311768467463790320L;  b := 74565L;
    IF Long.Divide (a, b) # 17592281465349L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 42135L THEN RETURN FALSE END;
    a := -4294967296L;  b := 2147483648L;
    IF Long.Divide (a, b) # 8589934590L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 0L THEN RETURN FALSE END;
    a := 7L;  b := -1L;
    IF Long.Divide (a, b) # 0L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 7L THEN RETURN FALSE END;
    a := (-9223372036854775807L - 1L);  b := (-9223372036854775807L - 1L);
    IF Long.Divide (a, b) # 1L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 0L THEN RETURN FALSE END;
    a := -81985529216486896L;  b := 1L;
    IF Long.Divide (a, b) # -81985529216486896L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 0L THEN RETURN FALSE END;
    a := 100L;  b := 7L;
    IF Long.Divide (a, b) # 14L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 2L THEN RETURN FALSE END;
    a := 4294967296L;  b := 4294967296L;
    IF Long.Divide (a, b) # 1L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # 0L THEN RETURN FALSE END;
    a := -2L;  b := -1L;
    IF Long.Divide (a, b) # 0L THEN RETURN FALSE END;
    IF Long.Mod (a, b) # -2L THEN RETURN FALSE END;
    RETURN TRUE;
  END UDivMod;

(* T7 *)
PROCEDURE UCompare (): BOOLEAN =
  VAR a, b: LONGINT;
  BEGIN
    a := (-9223372036854775807L - 1L);  b := 3L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := (-9223372036854775807L - 1L);  b := 4294967297L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := -1L;  b := 4294967295L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := -1L;  b := 16L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := 10000000000L;  b := 3L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := 1311768467463790320L;  b := 74565L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := -4294967296L;  b := 2147483648L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := 7L;  b := -1L;
    IF Long.LT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.LE (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GE (a, b) # FALSE THEN RETURN FALSE END;
    a := (-9223372036854775807L - 1L);  b := (-9223372036854775807L - 1L);
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := -81985529216486896L;  b := 1L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := 100L;  b := 7L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := 4294967296L;  b := 4294967296L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := -2L;  b := -1L;
    IF Long.LT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.LE (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GE (a, b) # FALSE THEN RETURN FALSE END;
    a := 4294967297L;  b := 8589934591L;
    IF Long.LT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.LE (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GE (a, b) # FALSE THEN RETURN FALSE END;
    a := 8589934591L;  b := 4294967297L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GT (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    a := 5L;  b := 5L;
    IF Long.LT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.LE (a, b) # TRUE THEN RETURN FALSE END;
    IF Long.GT (a, b) # FALSE THEN RETURN FALSE END;
    IF Long.GE (a, b) # TRUE THEN RETURN FALSE END;
    RETURN TRUE;
  END UCompare;

(* T8: whole-record copy of 512 bytes, source unchanged, copy exact *)
PROCEDURE RecCopy (): BOOLEAN =
  VAR x, y: Wide;  ok := TRUE;
  BEGIN
    FOR i := 0 TO 63 DO x.a[i] := i * 1000003 + 7; y.a[i] := -1 END;
    y := x;
    FOR i := 0 TO 63 DO
      IF y.a[i] # i * 1000003 + 7 THEN ok := FALSE END;
      IF x.a[i] # i * 1000003 + 7 THEN ok := FALSE END;
    END;
    RETURN ok;
  END RecCopy;

(* T9: copy of an odd-sized (37 byte) array between guard bytes *)
PROCEDURE OddCopy (): BOOLEAN =
  VAR s, d: Guard;  ok := TRUE;
  BEGIN
    FOR i := 0 TO 3 DO s.pre[i] := 'a'; s.post[i] := 'z'; d.pre[i] := 'A'; d.post[i] := 'Z' END;
    FOR i := 0 TO 36 DO s.body[i] := VAL (ORD ('0') + i MOD 10, CHAR); d.body[i] := '?' END;
    d.body := s.body;
    FOR i := 0 TO 36 DO
      IF d.body[i] # VAL (ORD ('0') + i MOD 10, CHAR) THEN ok := FALSE END;
    END;
    FOR i := 0 TO 3 DO
      IF d.pre[i] # 'A' OR d.post[i] # 'Z' THEN ok := FALSE END;
    END;
    RETURN ok;
  END OddCopy;

(* T10: constructor fills with a repeated value, byte and word sized *)
PROCEDURE Fills (): BOOLEAN =
  VAR
    c := ARRAY [0..199] OF CHAR {'x', ..};
    w := ARRAY [0..99] OF INTEGER {7, ..};
    z := ARRAY [0..99] OF INTEGER {0, ..};
    ok := TRUE;
  BEGIN
    FOR i := 0 TO 199 DO IF c[i] # 'x' THEN ok := FALSE END END;
    FOR i := 0 TO 99 DO
      IF w[i] # 7 THEN ok := FALSE END;
      IF z[i] # 0 THEN ok := FALSE END;
    END;
    RETURN ok;
  END Fills;

(* T11: record passed by value and returned through a VAR, 512 bytes *)
PROCEDURE Bump (r: Wide;  VAR out: Wide) =
  BEGIN
    FOR i := 0 TO 63 DO r.a[i] := r.a[i] + 1 END;
    out := r;
  END Bump;

PROCEDURE ByValue (): BOOLEAN =
  VAR x, y: Wide;  ok := TRUE;
  BEGIN
    FOR i := 0 TO 63 DO x.a[i] := i * 3 END;
    Bump (x, y);
    FOR i := 0 TO 63 DO
      IF x.a[i] # i * 3 OR y.a[i] # i * 3 + 1 THEN ok := FALSE END;
    END;
    RETURN ok;
  END ByValue;

BEGIN
  Report ( 1, MaxMin64 ());
  Report ( 2, LongShift ());
  Report ( 3, LongRotate ());
  Report ( 4, WordShiftRotate ());
  Report ( 5, ExtractInsert ());
  Report ( 6, UDivMod ());
  Report ( 7, UCompare ());
  Report ( 8, RecCopy ());
  Report ( 9, OddCopy ());
  Report (10, Fills ());
  Report (11, ByValue ());
  Ch ('D');  Ch ('O');  Ch ('N');  Ch ('E');  Ch ('\n');
END Hello.
