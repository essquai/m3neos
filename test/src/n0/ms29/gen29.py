#!/usr/bin/env python3
# gen29.py - writes src/Hello.m3, expected.txt and forms.txt for ms29 (x87).
# Run from the ms29 directory:  python3 gen29.py [--no-deep]
# Oracle: indexes into host-sorted tables of exactly representable values,
# and exact rational arithmetic (fractions) for the expression trees.
import os, sys, math, random, re, struct
from fractions import Fraction

DEEP = "--no-deep" not in sys.argv

def f32(x): return struct.unpack("<f", struct.pack("<f", x))[0]

def lit(v, T):
    s = repr(float(v))
    assert "e" not in s and "inf" not in s and "nan" not in s, s
    if T == "D": s += "D0"
    elif T == "X": s += "X0"
    return "(" + s + ")" if s.startswith("-") else s

def m3x(expr, T):
    """python-ish expression text -> M3 text of type T"""
    e = re.sub(r"P2\((-?\d+)\)", lambda m: "P2%s (%s)" % (T, m.group(1)), expr)
    suffix = {"D": "D0", "R": "", "X": "X0"}[T]
    e = re.sub(r"(\d+\.\d+)", lambda m: m.group(1) + suffix, e)
    return e

def P2(k): return 2.0 ** k

TYP = {"D": "LONGREAL", "R": "REAL", "X": "EXTENDED"}

# --- tables: (python expression, value) in ascending order ---------------
DTAB = [("-P2(60)", -P2(60)), ("-P2(40)", -P2(40)), ("-3.5", -3.5),
        ("-(1.0 + P2(-52))", -(1 + P2(-52))), ("-1.0", -1.0), ("-0.5", -0.5),
        ("-P2(-52)", -P2(-52)), ("0.0", 0.0), ("P2(-52)", P2(-52)),
        ("0.5", 0.5), ("1.0", 1.0), ("(1.0 + P2(-52))", 1 + P2(-52)),
        ("3.5", 3.5), ("2147483648.0", 2.0 ** 31), ("4294967297.0", 4294967297.0),
        ("P2(53)", P2(53)), ("(P2(53) + 2.0)", P2(53) + 2.0), ("P2(60)", P2(60))]
RTAB = [("-P2(100)", -P2(100)), ("-16777216.0", -16777216.0), ("-3.5", -3.5),
        ("-(1.0 + P2(-23))", -(1 + P2(-23))), ("-1.0", -1.0), ("-0.5", -0.5),
        ("-P2(-23)", -P2(-23)), ("0.0", 0.0), ("P2(-23)", P2(-23)),
        ("0.5", 0.5), ("1.0", 1.0), ("(1.0 + P2(-23))", 1 + P2(-23)),
        ("3.5", 3.5), ("16777216.0", 16777216.0), ("16777218.0", 16777218.0),
        ("P2(100)", P2(100))]
for tab in (DTAB, RTAB):
    vals = [v for _, v in tab]
    assert all(a < b for a, b in zip(vals, vals[1:])), "table not strictly ascending"
RTAB_f32 = all(f32(v) == v for _, v in RTAB)
assert RTAB_f32
# constants whose decimal literal is short and exact
DCONST = [2, 4, 5, 7, 9, 10, 12, 13, 14]
RCONST = [1, 2, 4, 5, 7, 9, 10, 12, 13, 14]
TABLES = {"D": DTAB, "R": RTAB}
CONSTS = {"D": DCONST, "R": RCONST}
TBLNAME = {"D": "dv", "R": "rv"}
NNAME = {"D": "ND", "R": "NR"}

def absexpr(e, v):
    if v < 0:
        assert e.startswith("-")
        return e[1:]
    return e
def negexpr(e, v):
    if v < 0: return e[1:]
    if v == 0: return "0.0"
    return "-(" + e + ")"

SOPS = ["<", "<=", ">", ">=", "=", "#"]
def sexp(l, r, op): return "%s %s %s" % (l, SOPS[op], r)

forms = []
def form(name): forms.append(name); return len(forms)
out = []
def w(s=""): out.append(s)
groups = []; gends = []
def addg(title, body):
    groups.append((title, body)); gends.append(len(forms))

# ---------------------------------------------------------------- procs ----
def value_proc(name, params, fn):
    w("PROCEDURE %s (%sop: INTEGER): BOOLEAN =" % (name, params + "; " if params else ""))
    w("  VAR r: BOOLEAN;")
    w("  BEGIN")
    w("    CASE op OF")
    for k in range(6): w("    | %d => r := %s" % (k, fn(k)))
    w("    ELSE r := FALSE")
    w("    END;")
    w("    RETURN r;")
    w("  END %s;" % name)
    w()

def branch_proc(name, params, fn):
    w("PROCEDURE %s (%sop: INTEGER): BOOLEAN =" % (name, params + "; " if params else ""))
    w("  BEGIN")
    w("    CASE op OF")
    for k in range(6): w("    | %d => IF %s THEN RETURN TRUE END" % (k, fn(k)))
    w("    ELSE")
    w("    END;")
    w("    RETURN FALSE;")
    w("  END %s;" % name)
    w()

def pair(name, params, fn):
    value_proc("V" + name, params, fn)
    branch_proc("B" + name, params, fn)

def cmp_procs(T):
    ty = TYP[T]; tb = TBLNAME[T]
    pair("P" + T, "a, b: %s" % ty, lambda k: sexp("a", "b", k))
    pair("G" + T, "", lambda k: sexp("g%s1" % T, "g%s2" % T, k))
    pair("R" + T, "p: PR%s" % T, lambda k: sexp("p.x", "p.y", k))
    pair("Ix" + T, "i, j: INTEGER", lambda k: sexp("%s[i]" % tb, "%s[j]" % tb, k))
    pair("PA" + T, "a: %s; j: INTEGER" % ty, lambda k: sexp("a", "%s[j]" % tb, k))
    pair("AP" + T, "i: INTEGER; b: %s" % ty, lambda k: sexp("%s[i]" % tb, "b", k))
    for c in CONSTS[T]:
        K = lit(TABLES[T][c][1], T)
        pair("SR%d%s" % (c, T), "a: %s" % ty, lambda k, K=K: sexp("a", K, k))
        pair("SL%d%s" % (c, T), "a: %s" % ty, lambda k, K=K: sexp(K, "a", k))

# --------------------------------------------------------------- trees -----
LEAF = [3.0, -2.0, 0.5, 7.0, 1.0, -0.25, 4.0, 1.5]
rnd = random.Random(29)

def okval(v):
    return abs(v) < 2 ** 20 and (v.denominator <= 1024)

def gen_tree(depth):
    """returns (kind-tree) where tree is ('leaf',i) or (op, a, b)"""
    if depth == 0 or (depth < 3 and rnd.random() < 0.25):
        return ("leaf", rnd.randrange(8))
    op = rnd.choice(["+", "-", "*", "+", "-", "half", "quarter", "neg", "abs", "max", "min"])
    if op in ("half", "quarter", "neg", "abs"):
        return (op, gen_tree(depth - 1))
    return (op, gen_tree(depth - 1), gen_tree(depth - 1))

def chain(n, right):
    t = ("leaf", rnd.randrange(8))
    for _ in range(n - 1):
        op = rnd.choice(["+", "-", "+", "*"])
        leaf = ("leaf", rnd.randrange(8))
        t = (op, leaf, t) if right else (op, t, leaf)
    return t

def evaltree(t):
    k = t[0]
    if k == "leaf": return Fraction(LEAF[t[1]])
    if k in ("half", "quarter", "neg", "abs"):
        a = evaltree(t[1])
        if a is None: return None
        r = {"half": a / 2, "quarter": a / 4, "neg": -a, "abs": abs(a)}[k]
    else:
        a = evaltree(t[1]); b = evaltree(t[2])
        if a is None or b is None: return None
        r = {"+": a + b, "-": a - b, "*": a * b, "max": max(a, b), "min": min(a, b)}[k]
    return r if okval(r) else None

def m3tree(t, T):
    k = t[0]
    two = {"D": "2.0D0", "R": "2.0"}[T]; four = {"D": "4.0D0", "R": "4.0"}[T]
    if k == "leaf": return "v%s%d" % (T, t[1])
    if k == "half": return "(%s / %s)" % (m3tree(t[1], T), two)
    if k == "quarter": return "(%s / %s)" % (m3tree(t[1], T), four)
    if k == "neg": return "(-%s)" % m3tree(t[1], T)
    if k == "abs": return "ABS (%s)" % m3tree(t[1], T)
    if k == "max": return "MAX (%s, %s)" % (m3tree(t[1], T), m3tree(t[2], T))
    if k == "min": return "MIN (%s, %s)" % (m3tree(t[1], T), m3tree(t[2], T))
    return "(%s %s %s)" % (m3tree(t[1], T), k, m3tree(t[2], T))

def depth_of(t):
    if t[0] == "leaf": return 1
    return 1 + max(depth_of(x) for x in t[1:])

TREES = []
def make_trees():
    shapes = []
    while len(shapes) < 14:
        t = gen_tree(rnd.randrange(3, 7))
        if evaltree(t) is not None and depth_of(t) >= 3: shapes.append(t)
    for n in (4, 5, 6, 7, 8) + ((9, 10) if DEEP else ()):
        for right in (True, False):
            while True:
                t = chain(n, right)
                if evaltree(t) is not None: break
            shapes.append(t)
    for t in shapes:
        TREES.append((t, evaltree(t)))

def tree_procs(T):
    ty = TYP[T]
    for n, (t, v) in enumerate(TREES):
        w("PROCEDURE Tr%s%d (): %s = BEGIN RETURN %s END Tr%s%d;" % (T, n, ty, m3tree(t, T), T, n))
    w()

# -------------------------------------------------------- hand-written ----
def misc_procs():
    w(r'''PROCEDURE P2D (k: INTEGER): LONGREAL =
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
''')

# ------------------------------------------------------------- groups ------
def matrix(T, name, call, setup="", exp="Exp (i, j, op)"):
    fid = form(name)
    N = NNAME[T]
    lines = ["    FOR i := 0 TO %s - 1 DO FOR j := 0 TO %s - 1 DO" % (N, N)]
    if setup: lines.append("      %s" % setup)
    lines += ["      FOR op := 0 TO 5 DO",
              "        IF %s # %s THEN Bad (%d, i, j, op) END;" % (call, exp, fid),
              "      END;", "    END END;"]
    return lines

def cmp_group_vars(T):
    tb = TBLNAME[T]; body = []
    g1, g2 = "g%s1" % T, "g%s2" % T
    for fam, args, setup in (("P", "%s[i], %s[j]" % (tb, tb), ""),
                             ("G", "", "%s := %s[i]; %s := %s[j];" % (g1, tb, g2, tb)),
                             ("R", "pr%s" % T, "rec%s.x := %s[i]; rec%s.y := %s[j];" % (T, tb, T, tb)),
                             ("Ix", "i, j", ""),
                             ("PA", "%s[i], j" % tb, ""),
                             ("AP", "i, %s[j]" % tb, "")):
        for kind in ("V", "B"):
            nm = kind + fam + T
            call = "%s (%sop)" % (nm, (args + ", ") if args else "")
            body += matrix(T, nm, call, setup)
    return body

def cmp_group_consts(T):
    tb = TBLNAME[T]; body = []; N = NNAME[T]
    for c in CONSTS[T]:
        for side, expf in (("SR", "Exp (i, %d, op)" % c), ("SL", "Exp (%d, i, op)" % c)):
            for kind in ("V", "B"):
                nm = "%s%s%d%s" % (kind, side, c, T)
                fid = form(nm)
                body += ["    FOR i := 0 TO %s - 1 DO FOR op := 0 TO 5 DO" % N,
                         "      IF %s (%s[i], op) # %s THEN Bad (%d, i, %d, op) END;" % (nm, tb, expf, fid, c),
                         "    END END;"]
    return body

def tree_group(T):
    body = []
    for n, (t, v) in enumerate(TREES):
        fid = form("Tr%s%d" % (T, n))
        body.append("    IF Tr%s%d () # %s THEN Bad (%d, %d, %d, 0) END;" % (T, n, lit(float(v), T), fid, n, depth_of(t)))
    return body

def conv_group():
    body = []
    def chk(name, call, val, T):
        fid = form(name)
        # The call result is stored first, so it is rounded to its declared
        # width: a function returning in ST(0) may hand back an extended value.
        body.append("    s%s := %s;  IF s%s # %s THEN Bad (%d, %d, 0, 0) END;" % (T, call, T, val, fid, len(body)))
    ints = [("FIRST (INTEGER)", -2147483648), ("LAST (INTEGER)", 2147483647), ("0", 0),
            ("-1", -1), ("123456789", 123456789), ("16777217", 16777217), ("16777219", 16777219),
            ("-16777217", -16777217)]
    for a, v in ints:
        chk("I2D", "I2D (%s)" % a, lit(float(v), "D"), "D")
    for a, v in ints:
        chk("I2R", "I2R (%s)" % a, lit(f32(float(v)), "R"), "R")
    longs = [("4294967296L", 4294967296), ("4294967297L", 4294967297), ("-4294967297L", -4294967297),
             ("1099511627776L", 1099511627776), ("9007199254740993L", 9007199254740993),
             ("9007199254740995L", 9007199254740995), ("LAST (LONGINT)", 2 ** 63 - 1),
             ("FIRST (LONGINT)", -2 ** 63), ("-1L", -1), ("0L", 0)]
    def exprD(v):
        x = float(v)
        if abs(x) >= 1e15:
            k = round(math.log2(abs(x)))
            if 2.0 ** k == abs(x): return ("-" if x < 0 else "") + "P2D (%d)" % k
            # 2^53 + 4
            base = 2.0 ** int(math.log2(abs(x)))
            rest = abs(x) - base
            return ("-" if x < 0 else "") + "(P2D (%d) + %s)" % (int(math.log2(abs(x))), lit(rest, "D"))
        return lit(x, "D")
    def exprR(v):
        x = f32(float(v))
        if abs(x) >= 1e15:
            k = round(math.log2(abs(x)))
            assert 2.0 ** k == abs(x), x
            return ("-" if x < 0 else "") + "P2R (%d)" % k
        return lit(x, "R")
    for a, v in longs:
        chk("L2D", "L2D (%s)" % a, exprD(v), "D")
    for a, v in longs:
        chk("L2R", "L2R (%s)" % a, exprR(v), "R")
    # REAL -> LONGREAL is exact
    for e, v in RTAB:
        chk("R2D", "R2D (rv[%d])" % [x[1] for x in RTAB].index(v), "(" + m3x(e, "D") + ")" if False else
            ("dr%d" % [x[1] for x in RTAB].index(v)), "D")
    # LONGREAL -> REAL, with rounding
    cases = [("D2R (1.0D0 + P2D (-24))", "1.0"),                     # tie -> even (1.0)
             ("D2R (1.0D0 + P2D (-24) + P2D (-40))", "(1.0 + P2R (-23))"),  # above the tie
             ("D2R (1.0D0 + P2D (-23))", "(1.0 + P2R (-23))"),
             ("D2R (-3.5D0)", "(-3.5)"),
             ("D2R (P2D (60))", "P2R (60)"),
             ("D2R (0.0D0)", "0.0")]
    for call, val in cases:
        chk("D2R", call, val, "R")
    return body

def trunc_group():
    body = []
    vals = [-2.75, -2.5, -2.25, -1.0, -0.75, -0.5, -0.25, 0.0, 0.25, 0.5, 0.75, 1.0,
            2.5, 2.75, 1000000.5, -1000000.5, 2147483520.0, -2147483520.0]
    rvals = [v for v in vals]
    def rnd_nonTie(v):
        return abs(v) % 1.0 != 0.5
    for T, vs in (("D", vals), ("R", rvals)):
        for fn, py in (("Trunc", math.trunc), ("Floor", math.floor), ("Ceil", math.ceil)):
            fid = form("%s%s" % (fn, T))
            for i, v in enumerate(vs):
                body.append("    IF %s%s (%s) # %d THEN Bad (%d, %d, 0, 0) END;" % (fn, T, lit(v, T), py(v), fid, i))
            body.append("    IF RoundChk () # 0 THEN Bad (%d, 99, RoundChk (), 0) END;" % fid)
        fid = form("Round%s" % T)
        for i, v in enumerate(vs):
            if rnd_nonTie(v):
                r = int(math.floor(v + 0.5))
                body.append("    IF Round%s (%s) # %d THEN Bad (%d, %d, 0, 0) END;" % (T, lit(v, T), r, fid, i))
        body.append("    IF RoundChk () # 0 THEN Bad (%d, 99, RoundChk (), 0) END;" % fid)
    return body

def calls_group():
    body = []
    def chk(name, call, val):
        fid = form(name)
        body.append("    IF %s # %s THEN Bad (%d, 0, 0, 0) END;" % (call, val, fid))
    chk("MixA", "MixA (3, 2.5D0, -2, 1.5, 0.25D0)", "4.25D0")
    chk("MixA2", "MixA (-7, 0.5D0, 4, -0.25, 8.0D0)", lit(-7 * 0.5 + 4 * -0.25 - 8.0, "D"))
    chk("Fact10", "Fact (10)", "3628800.0D0")
    chk("Fact15", "Fact (15)", "1307674368000.0D0")
    chk("FibR", "FibR (20)", "6765.0")
    chk("Apply", "Apply (Dbl, 2.5D0)", "6.0D0")
    chk("Outer", "Outer (2.0D0)", "10.0D0")
    chk("InExpr", "InExpr (1.5D0, 3.0D0, 0.5D0, 2.0D0)", "29.5D0")
    chk("Sign1", "Sign (1.5D0, 2.5D0)", "-1")
    chk("Sign2", "Sign (2.5D0, 1.5D0)", "1")
    chk("Sign3", "Sign (2.5D0, 2.5D0)", "0")
    body.append("    swA := 1.5D0;  swB := -4.0D0;  Swap (swA, swB);")
    chk("Swap1", "swA", "(-4.0D0)")
    chk("Swap2", "swB", "1.5D0")
    body.append("    FOR i := 0 TO 9 DO arrD[i] := FLOAT (i, LONGREAL) * 0.5D0 END;")
    chk("SumA", "SumA (arrD)", "22.5D0")
    chk("SumA2", "SumA (SUBARRAY (arrD, 2, 3))", "4.5D0")
    body.append("    FOR i := 0 TO 9 DO arrR[i] := FLOAT (i, REAL) END;  ScaleR (arrR, 0.25);")
    chk("ScaleR1", "arrR[3]", "0.75")
    chk("ScaleR2", "arrR[9]", "2.25")
    body.append("    r3.a := 1.0D0;  r3.b := 2.5D0;  r3.c := 4.0D0;")
    chk("Sum3", "Sum3 (r3)", "11.0D0")
    body.append("    r3b := r3;  r3b.b := 0.5D0;")
    chk("RecCopy", "r3.b + r3b.b", "3.0D0")
    return body

def loops_group():
    body = []
    def chk(name, call, val):
        fid = form(name)
        body.append("    IF %s # %s THEN Bad (%d, 0, 0, 0) END;" % (call, val, fid))
    chk("Doubling", "Doubling ()", "7")
    chk("SumTo", "SumTo (100)", "5050.0D0")
    chk("Halving", "Halving ()", "10")
    chk("Climb", "Climb ()", "20")
    chk("NegZero", "NegZero ()", "0")
    return body

def maxmin_group(T):
    ty = TYP[T]; tb = TBLNAME[T]; N = NNAME[T]; body = []
    tab = TABLES[T]
    g1, g2 = "g%s1" % T, "g%s2" % T
    for nm, setup in (("P", ""), ("G", "%s := %s[i]; %s := %s[j];" % (g1, tb, g2, tb)),
                      ("R", "rec%s.x := %s[i]; rec%s.y := %s[j];" % (T, tb, T, tb))):
        args = {"P": "%s[i], %s[j]" % (tb, tb), "G": "", "R": "pr%s" % T}[nm]
        for kind, pick in (("Max", "MAX (i, j)"), ("Min", "MIN (i, j)")):
            fid = form("%s%s%s" % (kind, nm, T))
            call = "%s%s%s (%s)" % (kind, nm, T, args)
            body += ["    FOR i := 0 TO %s - 1 DO FOR j := 0 TO %s - 1 DO" % (N, N)]
            if setup: body.append("      " + setup)
            body += ["      IF %s # %s[%s] THEN Bad (%d, i, j, 0) END;" % (call, tb, pick, fid),
                     "    END END;"]
    # abs and negate against the expression tables
    for kind, tabn in (("Abs", "a" + tb), ("Neg", "n" + tb)):
        fid = form("%sP%s" % (kind, T))
        body += ["    FOR i := 0 TO %s - 1 DO" % N,
                 "      IF %sP%s (%s[i]) # %s[i] THEN Bad (%d, i, 0, 0) END;" % (kind, T, tb, tabn, fid),
                 "    END;"]
    return body

def maxmin_procs(T):
    ty = TYP[T]
    for kind, fn in (("Max", "MAX"), ("Min", "MIN")):
        w("PROCEDURE %sP%s (a, b: %s): %s = BEGIN RETURN %s (a, b) END %sP%s;" % (kind, T, ty, ty, fn, kind, T))
        w("PROCEDURE %sG%s (): %s = BEGIN RETURN %s (g%s1, g%s2) END %sG%s;" % (kind, T, ty, fn, T, T, kind, T))
        w("PROCEDURE %sR%s (p: PR%s): %s = BEGIN RETURN %s (p.x, p.y) END %sR%s;" % (kind, T, T, ty, fn, kind, T))
    w("PROCEDURE AbsP%s (a: %s): %s = BEGIN RETURN ABS (a) END AbsP%s;" % (T, ty, ty, T))
    w("PROCEDURE NegP%s (a: %s): %s = BEGIN RETURN -a END NegP%s;" % (T, ty, ty, T))
    w()

# -------------------------------------------------------------- build ------
HEAD = r'''(* ms29: floating point (x87) in the m3x86 generator.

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

@LEGEND@ *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot, RT0, RTException;

CONST
  ND = @ND@;
  NR = @NR@;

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

'''

def build():
    make_trees()
    misc_procs()
    w("PROCEDURE Init () =")
    w("  BEGIN")
    for i, (e, v) in enumerate(DTAB): w("    dv[%d] := %s;" % (i, m3x(e, "D")))
    for i, (e, v) in enumerate(DTAB):
        w("    adv[%d] := %s;" % (i, m3x(absexpr(e, v), "D")))
        w("    ndv[%d] := %s;" % (i, m3x(negexpr(e, v), "D")))
    for i, (e, v) in enumerate(RTAB): w("    rv[%d] := %s;" % (i, m3x(e, "R")))
    for i, (e, v) in enumerate(RTAB):
        w("    arv[%d] := %s;" % (i, m3x(absexpr(e, v), "R")))
        w("    nrv[%d] := %s;" % (i, m3x(negexpr(e, v), "R")))
    for i, x in enumerate(LEAF):
        w("    vD%d := %s;" % (i, lit(x, "D")))
        w("    vR%d := %s;" % (i, lit(x, "R")))
    drs = ["dr%d := %s;" % (i, m3x(e, "D")) for i, (e, v) in enumerate(RTAB)]
    for d in drs: w("    " + d)
    w("    prD := LOOPHOLE (ADR (recD), PRD);")
    w("    prR := LOOPHOLE (ADR (recR), PRR);")
    w("  END Init;")
    w()
    cmp_procs("D"); cmp_procs("R")
    tree_procs("D"); tree_procs("R")
    maxmin_procs("D"); maxmin_procs("R")

    addg("REAL: expression trees (depth up to %d)" % (10 if DEEP else 8), tree_group("R"))
    addg("LONGREAL: the same trees", tree_group("D"))
    addg("REAL compare matrix: parameters, globals, fields, elements", cmp_group_vars("R"))
    addg("REAL compare against constants on either side", cmp_group_consts("R"))
    addg("LONGREAL compare matrix: parameters, globals, fields, elements", cmp_group_vars("D"))
    addg("LONGREAL compare against constants on either side", cmp_group_consts("D"))
    addg("conversions: INTEGER, LONGINT, REAL, LONGREAL", conv_group())
    addg("TRUNC FLOOR CEILING ROUND, and the FPU state afterwards", trunc_group())
    addg("calls: arguments, results, VAR, open arrays, nested, live x87 stack", calls_group())
    addg("MAX MIN ABS and negate, REAL and LONGREAL", maxmin_group("R") + maxmin_group("D"))
    addg("loops, accumulation, negative zero", loops_group())
    fid = form("ExtT")
    addg("EXTENDED, a few operations", ["    IF ExtT () # 0 THEN Bad (%d, ExtT (), 0, 0) END;" % fid])

    procs = "\n".join(out)
    gs = []
    for n, (title, body) in enumerate(groups, 1):
        gs.append("PROCEDURE G%d () =" % n)
        gs.append("  (* %s *)" % title)
        gs.append("  BEGIN")
        gs += body
        gs.append("  END G%d;" % n)
        gs.append("")
    legend = ["   Groups (forms.txt names each form):"]
    prev = 0
    for n, (title, _) in enumerate(groups, 1):
        legend.append("     T%-2d forms %3d-%-3d %s" % (n, prev + 1, gends[n - 1], title))
        prev = gends[n - 1]
    open("forms.txt", "w").write("".join("%d %s\n" % (i, nm) for i, nm in enumerate(forms, 1)))
    head = HEAD.replace("@ND@", str(len(DTAB))).replace("@NR@", str(len(RTAB))).replace("@LEGEND@", "\n".join(legend))
    nan = r'''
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

'''
    tail = ["BEGIN", "  EVAL RTException.SetBackstop (Backstop);", "  Init ();", ""]
    for n in range(1, len(groups) + 1):
        tail.append("  Begin (%d);  G%d ();  Finish ();" % (n, n))
    tail += ["", "  Ch ('D');  Ch ('O');  Ch ('N');  Ch ('E');  Ch ('\\n');", "  NanInfo ();", "END Hello."]
    src = head + procs + "\n" + nan + "\n".join(gs) + "\n" + "\n".join(tail) + "\n"
    os.makedirs("src", exist_ok=True)
    open("src/Hello.m3", "w").write(src)
    open("expected.txt", "w").write("".join("T%d:Y\n" % n for n in range(1, len(groups) + 1)) + "DONE\n")
    print("groups", len(groups), "forms", len(forms), "lines", src.count("\n"), "trees", len(TREES), "deep", DEEP)

build()
