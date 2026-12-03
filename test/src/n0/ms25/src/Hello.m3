(* ms25: self-checking tests for the m3x86 generator, second tier.
   Each test prints "Tn:Y" or "Tn:N" on the serial port, then "DONE".

     T1-T4    LONGINT: arithmetic, DIV/MOD, comparison, conversion
     T5-T9    sets: small (one word) and large (several words)
     T10-T14  nested procedures (static link) and procedure values
     T15-T19  pointers, open arrays and module-level data

   Nothing here allocates (no NEW), raises, or uses TEXT, so the RTHooks
   stubs must never fire.  Pointers refer to storage that already exists
   (ADR of a local), so the allocator stubs are not needed yet.

   Operands are variables, not constants, wherever the point is to
   exercise the generator: the front end folds constant expressions and
   would otherwise hide the code under test.

   T14 passes a nested procedure as a parameter.  If the compiler
   rejects that, delete T14 (the procedure, its Report line); the rest
   is independent. *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot;

TYPE
  Small  = SET OF [0..15];
  Big    = SET OF [0..99];
  Fn     = PROCEDURE (n: INTEGER): INTEGER;
  Rec    = RECORD a, b, c: INTEGER END;
  PRec   = UNTRACED REF Rec;
  Node   = UNTRACED REF NodeRec;
  NodeRec = RECORD val: INTEGER;  next: Node END;
  IntPtr = UNTRACED REF INTEGER;
  Bytes  = UNTRACED REF ARRAY [0..3] OF CHAR;

VAR
  gCount: INTEGER;                                    (* zero-filled *)
  gTable: ARRAY [0..255] OF INTEGER;                  (* zero-filled *)
  gInit  := 7;                                        (* initialised *)
  gArr   := ARRAY [0..3] OF INTEGER {1, 2, 3, 4};     (* initialised *)
  gRec   := Rec {a := 5, b := 6, c := 7};            (* initialised *)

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

(* ------------------------------------------------------- 1: LONGINT --- *)

(* T1: 64-bit add, subtract and multiply, with results beyond 32 bits *)
PROCEDURE LongArith (): BOOLEAN =
  VAR
    big := 1L;
    a := 123456789L;  b := 1000L;  m: LONGINT;
    p := 65536L;  q: LONGINT;
  BEGIN
    FOR i := 1 TO 40 DO big := big + big END;     (* 2^40 *)
    m := a * b;                                   (* 123456789000 *)
    q := p * p * 3L;                              (* 12884901888 *)
    RETURN (big = 1099511627776L)
       AND (big - 1L = 1099511627775L)
       AND (m = 123456789000L)
       AND (m - big = -976054838776L)
       AND (q = 12884901888L);
  END LongArith;

(* T2: 64-bit DIV and MOD, rounding toward minus infinity *)
PROCEDURE LongDivMod (): BOOLEAN =
  VAR
    a := 1099511627777L;  b := 1000L;  c := -1099511627777L;
    d := -7L;  e := 2L;  f := 4294967296L;
  BEGIN
    RETURN (a DIV b = 1099511627L) AND (a MOD b = 777L)
       AND (c DIV b = -1099511628L) AND (c MOD b = 223L)
       AND (d DIV e = -4L) AND (d MOD e = 1L)
       AND (a DIV f = 256L) AND (a MOD f = 1L);
  END LongDivMod;

(* T3: 64-bit comparison; the low words must compare unsigned and the
   high words signed *)
PROCEDURE LongCompare (): BOOLEAN =
  VAR
    hi := 4294967296L;
    x := hi + 2147483648L;                 (* high 1, low 16_80000000 *)
    y := hi + 1L;                          (* high 1, low 1 *)
    z := -1L;  zero := 0L;  one := 1L;
  BEGIN
    RETURN (x > y) AND (y < x) AND (x # y) AND (x >= x) AND (y <= x)
       AND NOT (x < y)
       AND (z < zero) AND (z < one)
       AND (-hi < hi) AND (-hi < z);
  END LongCompare;

(* T4: INTEGER <-> LONGINT, sign extension and truncation in range *)
PROCEDURE LongConvert (): BOOLEAN =
  VAR
    i := -5;  k := 1000000;
    l: LONGINT;  j: INTEGER;
  BEGIN
    l := VAL (i, LONGINT);
    j := VAL (l * VAL (k, LONGINT), INTEGER);
    RETURN (l = -5L) AND (l + 5L = 0L) AND (j = -5000000)
       AND (VAL (k, LONGINT) * VAL (k, LONGINT) = 1000000000000L);
  END LongConvert;

(* ----------------------------------------------------------- 2: sets --- *)

PROCEDURE CountS (s: Small): INTEGER =
  VAR n := 0;
  BEGIN
    FOR i := 0 TO 15 DO
      IF i IN s THEN INC (n) END;
    END;
    RETURN n;
  END CountS;

PROCEDURE CountB (s: Big): INTEGER =
  VAR n := 0;
  BEGIN
    FOR i := 0 TO 99 DO
      IF i IN s THEN INC (n) END;
    END;
    RETURN n;
  END CountB;

(* T5: small set union, intersection, difference, symmetric difference *)
PROCEDURE SmallOps (): BOOLEAN =
  VAR s := Small {1, 3, 5, 7};  u := Small {3, 4, 5};
  BEGIN
    RETURN (CountS (s + u) = 5) AND (CountS (s * u) = 2)
       AND (CountS (s - u) = 2) AND (CountS (s / u) = 3)
       AND (4 IN (s + u)) AND (3 IN (s * u))
       AND NOT (4 IN (s - u)) AND (4 IN (s / u)) AND NOT (3 IN (s / u));
  END SmallOps;

(* T6: small set relations; adding and removing a variable element
   (Modula-3 has no INCL or EXCL: it is s + Small {k} and s - Small {k}) *)
PROCEDURE SmallRel (): BOOLEAN =
  VAR
    s := Small {1, 3, 5, 7};  t := Small {3, 5};
    e := Small {};  k := 9;
  BEGIN
    e := e + Small {k};  e := e + Small {2};  e := e - Small {2};
    RETURN (t <= s) AND (s >= t) AND NOT (s <= t)
       AND (s = s) AND (s # t)
       AND (e = Small {9}) AND (k IN e) AND NOT (2 IN e)
       AND (Small {} <= e);
  END SmallRel;

(* T7: large set operations, with elements on the word boundaries *)
PROCEDURE BigOps (): BOOLEAN =
  VAR a := Big {0, 31, 32, 63, 64, 99};  b := Big {31, 32, 50, 99};
  BEGIN
    RETURN (CountB (a) = 6) AND (CountB (a + b) = 7)
       AND (CountB (a * b) = 3) AND (CountB (a - b) = 3)
       AND (CountB (a / b) = 4)
       AND (99 IN (a * b)) AND (31 IN (a * b)) AND NOT (0 IN (a * b))
       AND (50 IN (a / b)) AND (64 IN (a - b));
  END BigOps;

(* helper for T8: add and remove elements of a by-value large set *)
PROCEDURE IncExc (c: Big;  k: INTEGER): BOOLEAN =
  BEGIN
    c := c + Big {99};  c := c - Big {31};  c := c + Big {k};   (* {32, 64, 99} *)
    RETURN (CountB (c) = 3) AND (32 IN c) AND (64 IN c) AND (99 IN c)
       AND NOT (31 IN c);
  END IncExc;

(* T8: large set relations; add and remove with a variable element *)
PROCEDURE BigRel (): BOOLEAN =
  VAR
    a := Big {0, 31, 32, 63, 64, 99};  b := Big {31, 32, 50, 99};
    c := Big {31, 32};  k := 64;
  BEGIN
    RETURN (Big {31, 32} <= a) AND (a >= Big {99}) AND NOT (a <= b)
       AND (a = a) AND (a # b) AND (c <= a)
       AND IncExc (c, k);
  END BigRel;

(* T9: large set range constructors, constant and variable bounds *)
PROCEDURE BigRange (): BOOLEAN =
  VAR r := Big {10 .. 70};  n := 40;
  BEGIN
    RETURN (CountB (r) = 61) AND (10 IN r) AND (70 IN r)
       AND NOT (9 IN r) AND NOT (71 IN r)
       AND (CountB (Big {n .. 70}) = 31) AND (CountB (Big {}) = 0);
  END BigRange;

(* ------------------------------------------- 3: nested procedures --- *)

(* T10: a nested procedure updates its caller's local *)
PROCEDURE Nest (): BOOLEAN =
  VAR total := 0;

  PROCEDURE Add (n: INTEGER) =
    BEGIN
      total := total + n;
    END Add;

  BEGIN
    FOR i := 1 TO 10 DO Add (i) END;
    RETURN total = 55;
  END Nest;

(* T11: two levels of nesting; the inner procedure reaches both up-level
   frames *)
PROCEDURE Deep (): BOOLEAN =
  VAR x := 1;  r: INTEGER;

  PROCEDURE Mid (): INTEGER =
    VAR y := 10;  v: INTEGER;

    PROCEDURE Inner (): INTEGER =
      BEGIN
        x := x + 1;
        y := y + 1;
        RETURN x * 100 + y;
      END Inner;

    BEGIN
      v := Inner ();             (* x = 2, y = 11, v = 211 *)
      RETURN v + y;              (* 222 *)
    END Mid;

  BEGIN
    r := Mid ();
    RETURN (r = 222) AND (x = 2);
  END Deep;

(* T12: a recursive nested procedure that also updates an up-level local *)
PROCEDURE NestRec (): BOOLEAN =
  VAR calls := 0;  r: INTEGER;

  PROCEDURE F (n: INTEGER): INTEGER =
    BEGIN
      INC (calls);
      IF n <= 1 THEN RETURN 1 END;
      RETURN n * F (n - 1);
    END F;

  BEGIN
    r := F (6);
    RETURN (r = 720) AND (calls = 6);
  END NestRec;

(* T13: procedure variables, an array of them, and one as a parameter *)
PROCEDURE Double (n: INTEGER): INTEGER =
  BEGIN
    RETURN n * 2;
  END Double;

PROCEDURE Square (n: INTEGER): INTEGER =
  BEGIN
    RETURN n * n;
  END Square;

PROCEDURE Apply (f: Fn;  x: INTEGER): INTEGER =
  BEGIN
    RETURN f (x);
  END Apply;

PROCEDURE ProcVars (): BOOLEAN =
  VAR
    f: Fn := Double;
    tbl := ARRAY [0..1] OF Fn {Double, Square};
    s := 0;
  BEGIN
    FOR i := 0 TO 1 DO s := s + tbl[i] (7) END;       (* 14 + 49 *)
    RETURN (f (5) = 10) AND (Apply (Square, 6) = 36) AND (s = 63)
       AND (f = Double) AND (tbl[1] = Square) AND (tbl[1] # f);
  END ProcVars;

(* T14: a nested procedure passed as a parameter, called from outside its
   frame; it must still see its own frame's variable (changed between
   the two calls) *)
PROCEDURE Sum3 (f: Fn): INTEGER =
  VAR s := 0;
  BEGIN
    FOR i := 1 TO 3 DO s := s + f (i) END;
    RETURN s;
  END Sum3;

PROCEDURE NestParam (): BOOLEAN =
  VAR k := 10;  a, b: INTEGER;

  PROCEDURE AddK (n: INTEGER): INTEGER =
    BEGIN
      RETURN n + k;
    END AddK;

  BEGIN
    a := Sum3 (AddK);              (* 11 + 12 + 13 *)
    k := 20;
    b := Sum3 (AddK);              (* 21 + 22 + 23 *)
    RETURN (a = 36) AND (b = 66);
  END NestParam;

(* ------------------------------------ 4: pointers, arrays, globals --- *)

PROCEDURE Bump (p: PRec) =
  BEGIN
    p.a := p.a + 1;
    p.b := p.b * 2;
    p.c := p.a + p.b;
  END Bump;

(* T15: an untraced pointer to a local record; fields through the pointer *)
PROCEDURE PtrRecord (): BOOLEAN =
  VAR
    r := Rec {a := 1, b := 2, c := 0};
    p := LOOPHOLE (ADR (r), PRec);
  BEGIN
    Bump (p);                         (* a = 2, b = 4, c = 6 *)
    p^.c := p^.c + 100;
    RETURN (r.a = 2) AND (r.b = 4) AND (r.c = 106) AND (p.a = 2);
  END PtrRecord;

(* T16: a linked list threaded through a local array of nodes *)
PROCEDURE LinkedList (): BOOLEAN =
  VAR
    nodes: ARRAY [0..4] OF NodeRec;
    head, p: Node;
    prev: Node := NIL;
    sum := 0;  cnt := 0;
  BEGIN
    FOR i := 0 TO 4 DO
      nodes[i].val := (i + 1) * 10;
      nodes[i].next := prev;
      prev := LOOPHOLE (ADR (nodes[i]), Node);
    END;
    head := prev;                     (* nodes[4] *)
    p := head;
    WHILE p # NIL DO
      sum := sum + p.val;
      INC (cnt);
      p := p.next;
    END;
    RETURN (sum = 150) AND (cnt = 5)
       AND (head.val = 50) AND (head.next.val = 40)
       AND (head.next.next.next.next.val = 10)
       AND (head.next.next.next.next.next = NIL);
  END LinkedList;

(* T17: address arithmetic, and the byte order of a stored INTEGER *)
PROCEDURE PtrArith (): BOOLEAN =
  VAR
    arr := ARRAY [0..3] OF INTEGER {10, 20, 30, 40};
    a: ADDRESS := ADR (arr[0]);
    sum := 0;
    cell := 16_01020304;
    b: Bytes;
  BEGIN
    FOR i := 0 TO 3 DO
      sum := sum + LOOPHOLE (a, IntPtr)^;
      a := a + ADRSIZE (INTEGER);
    END;
    b := LOOPHOLE (ADR (cell), Bytes);
    RETURN (sum = 100) AND (a - ADR (arr[0]) = 4 * ADRSIZE (INTEGER))
       AND (ORD (b[0]) = 4) AND (ORD (b[1]) = 3)
       AND (ORD (b[2]) = 2) AND (ORD (b[3]) = 1);
  END PtrArith;

(* T18: open array parameters, READONLY and VAR, and SUBARRAY *)
PROCEDURE SumOpen (READONLY a: ARRAY OF INTEGER): INTEGER =
  VAR s := 0;
  BEGIN
    FOR i := 0 TO LAST (a) DO s := s + a[i] END;
    RETURN s;
  END SumOpen;

PROCEDURE FillSquares (VAR a: ARRAY OF INTEGER) =
  BEGIN
    FOR i := FIRST (a) TO LAST (a) DO a[i] := i * i END;
  END FillSquares;

PROCEDURE OpenArrays (): BOOLEAN =
  VAR
    v: ARRAY [0..9] OF INTEGER;
    w := ARRAY [1..4] OF INTEGER {1, 2, 3, 4};
  BEGIN
    FillSquares (v);
    RETURN (SumOpen (v) = 285) AND (SumOpen (w) = 10)
       AND (SumOpen (SUBARRAY (v, 2, 3)) = 4 + 9 + 16);
  END OpenArrays;

(* T19: module-level data, both zero-filled and initialised.  The table
   is read before it is written, so this is also the check that the
   zero-filled part really arrives zeroed. *)
PROCEDURE BumpGlobals () =
  BEGIN
    INC (gCount);
    gInit := gInit * 2;
    gArr[2] := gArr[2] + 10;
    gRec.b := gRec.b + gInit;
  END BumpGlobals;

PROCEDURE Globals (): BOOLEAN =
  VAR zero := TRUE;
  BEGIN
    FOR i := 0 TO 255 DO
      IF gTable[i] # 0 THEN zero := FALSE END;
    END;
    FOR i := 0 TO 255 DO gTable[i] := i END;
    BumpGlobals ();
    BumpGlobals ();
    RETURN zero AND (gCount = 2) AND (gInit = 28)
       AND (gArr[0] + gArr[3] = 5) AND (gArr[2] = 23)
       AND (gRec.a = 5) AND (gRec.b = 48) AND (gRec.c = 7)
       AND (gTable[200] = 200);
  END Globals;

(* ------------------------------------------------------------ body --- *)

BEGIN
  Report ( 1, LongArith ());
  Report ( 2, LongDivMod ());
  Report ( 3, LongCompare ());
  Report ( 4, LongConvert ());
  Report ( 5, SmallOps ());
  Report ( 6, SmallRel ());
  Report ( 7, BigOps ());
  Report ( 8, BigRel ());
  Report ( 9, BigRange ());
  Report (10, Nest ());
  Report (11, Deep ());
  Report (12, NestRec ());
  Report (13, ProcVars ());
  Report (14, NestParam ());
  Report (15, PtrRecord ());
  Report (16, LinkedList ());
  Report (17, PtrArith ());
  Report (18, OpenArrays ());
  Report (19, Globals ());
  Ch ('D');  Ch ('O');  Ch ('N');  Ch ('E');  Ch ('\n');
END Hello.
