(* ms26b: 64-bit open sites, kept apart from ms26 because any of them may
   trip a generator ASSERT, which would hide every other result.

     T1  assignment to a LONGINT subrange (check_lo / check_hi)
     T2  ABS on LONGINT
     T3  CASE on LONGINT
     T4  FOR loop over LONGINT across 2^32, INC/DEC across the word carry
     T5  FIRST / LAST (LONGINT)

   Only in-range values are used: a failing check would exit with RTH#26.
   The values are chosen so the low word is "negative" as a signed 32-bit
   number while the high word is equal to the bound's: the shape that broke
   the signed 64-bit compare in ms25.  A fault here therefore means the
   same low-word flaw sits in check_lo/check_hi/domaxmin/case. *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot;

TYPE
  Pos = [0L .. 5000000000L];
  Sym = [-5000000000L .. 5000000000L];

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


PROCEDURE Ranges (): BOOLEAN =
  VAR p: Pos;  q: Sym;  v: LONGINT;
  BEGIN
    v := 0L;           p := v;  q := v;
    v := 3000000000L;  p := v;  q := v;       (* hi = 0, lo >= 2^31 *)
    v := 4294967296L;  p := v;  q := v;
    v := 4999999999L;  p := v;  q := v;
    v := 5000000000L;  p := v;  q := v;
    v := -1L;                   q := v;
    v := -3000000000L;          q := v;
    v := -4294967296L;          q := v;
    v := -5000000000L;          q := v;
    RETURN TRUE;
  END Ranges;

PROCEDURE AbsLong (): BOOLEAN =
  VAR a: LONGINT;
  BEGIN
    a := -3000000000L;   IF ABS (a) # 3000000000L THEN RETURN FALSE END;
    a := 3000000000L;    IF ABS (a) # 3000000000L THEN RETURN FALSE END;
    a := -4294967296L;   IF ABS (a) # 4294967296L THEN RETURN FALSE END;
    a := -1L;            IF ABS (a) # 1L THEN RETURN FALSE END;
    a := 0L;             IF ABS (a) # 0L THEN RETURN FALSE END;
    a := -2147483648L;   IF ABS (a) # 2147483648L THEN RETURN FALSE END;
    RETURN TRUE;
  END AbsLong;

PROCEDURE Which (v: LONGINT): INTEGER =
  BEGIN
    CASE v OF
    | 0L => RETURN 1;
    | 1L, 2L => RETURN 2;
    | 3000000000L => RETURN 3;
    | 4294967296L => RETURN 4;
    | -1L => RETURN 5;
    | -4294967296L => RETURN 6;
    ELSE RETURN 0;
    END;
  END Which;

PROCEDURE CaseLong (): BOOLEAN =
  BEGIN
    RETURN Which (0L) = 1 AND Which (2L) = 2 AND Which (3000000000L) = 3
       AND Which (4294967296L) = 4 AND Which (-1L) = 5
       AND Which (-4294967296L) = 6 AND Which (7L) = 0
       AND Which (4294967297L) = 0 AND Which (-3000000000L) = 0;
  END CaseLong;

PROCEDURE Loops (): BOOLEAN =
  VAR n := 0;  s := 0L;  v: LONGINT;
  BEGIN
    FOR i := 4294967290L TO 4294967300L DO INC (n); s := s + (i - 4294967290L) END;
    IF n # 11 OR s # 55L THEN RETURN FALSE END;
    FOR i := 2147483645L TO 2147483650L BY 2L DO INC (n) END;
    IF n # 14 THEN RETURN FALSE END;
    v := 4294967295L;  INC (v);  IF v # 4294967296L THEN RETURN FALSE END;
    DEC (v);  IF v # 4294967295L THEN RETURN FALSE END;
    v := 2147483647L;  INC (v, 2L);  IF v # 2147483649L THEN RETURN FALSE END;
    RETURN TRUE;
  END Loops;

PROCEDURE Bounds (): BOOLEAN =
  VAR a := FIRST (LONGINT);  b := LAST (LONGINT);
  BEGIN
    RETURN a = (-9223372036854775807L - 1L) AND b = 9223372036854775807L
       AND a < b AND b - 1L < b AND a + 1L > a;
  END Bounds;

BEGIN
  Report (1, Ranges ());
  Report (2, AbsLong ());
  Report (3, CaseLong ());
  Report (4, Loops ());
  Report (5, Bounds ());
  Ch ('D');  Ch ('O');  Ch ('N');  Ch ('E');  Ch ('\n');
END Hello.
