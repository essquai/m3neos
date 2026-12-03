(* ms24: self-checking control-flow and data tests for the m3x86 generator.
   Each test prints "Tn:Y" or "Tn:N" on the serial port, then "DONE".
   Nothing here allocates, raises, or uses TEXT, so the RTHooks stubs
   must never fire. *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot;

TYPE
  Rec = RECORD a, b, c: INTEGER END;

(* ---------------------------------------------------------- output --- *)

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

(* ----------------------------------------------------------- tests --- *)

(* T1: FOR loop *)
PROCEDURE Sum (): BOOLEAN =
  VAR s := 0;
  BEGIN
    FOR i := 1 TO 100 DO s := s + i END;
    RETURN s = 5050;
  END Sum;

(* T2: LOOP / EXIT / IF / DIV / MOD  (Collatz steps for 27 is 111) *)
PROCEDURE Collatz (): BOOLEAN =
  VAR n := 27;  steps := 0;
  BEGIN
    LOOP
      IF n = 1 THEN EXIT END;
      IF n MOD 2 = 0 THEN n := n DIV 2 ELSE n := 3 * n + 1 END;
      INC (steps);
    END;
    RETURN steps = 111;
  END Collatz;

(* T3: nested FOR with a loop bound that depends on the outer index *)
PROCEDURE Pairs (): BOOLEAN =
  VAR c := 0;
  BEGIN
    FOR i := 1 TO 10 DO
      FOR j := i + 1 TO 10 DO INC (c) END;
    END;
    RETURN c = 45;
  END Pairs;

(* T4: CASE with a single value, a list, a range, and ELSE *)
PROCEDURE Classify (n: INTEGER): INTEGER =
  VAR r: INTEGER;
  BEGIN
    CASE n OF
    | 0       => r := 10
    | 1, 2, 3 => r := 20
    | 4 .. 9  => r := 30
    ELSE         r := 40
    END;
    RETURN r;
  END Classify;

PROCEDURE Cases (): BOOLEAN =
  VAR s := 0;
  BEGIN
    FOR i := -2 TO 12 DO s := s + Classify (i) END;
    RETURN s = 450;
  END Cases;

(* T5: recursion *)
PROCEDURE Fib (n: INTEGER): INTEGER =
  VAR r: INTEGER;
  BEGIN
    IF n < 2 THEN r := n ELSE r := Fib (n - 1) + Fib (n - 2) END;
    RETURN r;
  END Fib;

PROCEDURE Recurse (): BOOLEAN =
  BEGIN
    RETURN Fib (20) = 6765;
  END Recurse;

(* T6: DIV and MOD round toward minus infinity; MOD takes the divisor's sign *)
PROCEDURE DivMod (): BOOLEAN =
  VAR a := -7;  b := 2;  c := 7;  d := -2;
  BEGIN
    RETURN (a DIV b = -4) AND (a MOD b = 1)
       AND (c DIV d = -4) AND (c MOD d = -1);
  END DivMod;

(* T7: six arguments, and a VAR parameter *)
PROCEDURE Weigh (a, b, c, d, e, f: INTEGER): INTEGER =
  BEGIN
    RETURN a + 2 * b + 3 * c + 4 * d + 5 * e + 6 * f;
  END Weigh;

PROCEDURE Swap (VAR x, y: INTEGER) =
  VAR t := x;
  BEGIN
    x := y;
    y := t;
  END Swap;

PROCEDURE Calls (): BOOLEAN =
  VAR p := 1;  q := 2;
  BEGIN
    Swap (p, q);
    RETURN (Weigh (1, 2, 3, 4, 5, 6) = 91) AND (p = 2) AND (q = 1);
  END Calls;

(* T8: local array initialised from a constructor, indexed loads and stores *)
PROCEDURE Sorted (): BOOLEAN =
  VAR
    a := ARRAY [0..7] OF INTEGER {5, 2, 8, 1, 9, 3, 7, 4};
    t: INTEGER;
  BEGIN
    FOR i := 0 TO 6 DO
      FOR j := 0 TO 6 - i DO
        IF a[j] > a[j + 1] THEN
          t := a[j];  a[j] := a[j + 1];  a[j + 1] := t;
        END;
      END;
    END;
    FOR i := 0 TO 6 DO
      IF a[i] > a[i + 1] THEN RETURN FALSE END;
    END;
    RETURN (a[0] = 1) AND (a[7] = 9);
  END Sorted;

(* T9: a record returned by value, and passed by value (callee modifies its copy) *)
PROCEDURE MakeRec (a, b, c: INTEGER): Rec =
  VAR r: Rec;
  BEGIN
    r.a := a;  r.b := b;  r.c := c;
    RETURN r;
  END MakeRec;

PROCEDURE SumRec (r: Rec): INTEGER =
  BEGIN
    r.a := r.a + 100;
    RETURN r.a + r.b + r.c;
  END SumRec;

PROCEDURE Records (): BOOLEAN =
  VAR r := MakeRec (1, 2, 3);  s: INTEGER;
  BEGIN
    s := SumRec (r);
    RETURN (s = 106) AND (r.a = 1) AND (r.b = 2) AND (r.c = 3);
  END Records;

(* T10: x87: multiply, compare, TRUNC and FLOOR (these touch the control word) *)
PROCEDURE Floats (): BOOLEAN =
  VAR x := 1.5D0;  y := 4.0D0;  z: LONGREAL;
  BEGIN
    z := x * y;
    RETURN (z = 6.0D0) AND (TRUNC (z + 0.75D0) = 6) AND (FLOOR (-0.5D0) = -1);
  END Floats;

(* ------------------------------------------------------------ body --- *)

BEGIN
  Report ( 1, Sum ());
  Report ( 2, Collatz ());
  Report ( 3, Pairs ());
  Report ( 4, Cases ());
  Report ( 5, Recurse ());
  Report ( 6, DivMod ());
  Report ( 7, Calls ());
  Report ( 8, Sorted ());
  Report ( 9, Records ());
  Report (10, Floats ());
  Ch ('D');  Ch ('O');  Ch ('N');  Ch ('E');  Ch ('\n');
END Hello.
