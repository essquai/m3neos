#!/usr/bin/env python3
"""ms30 generator: packed fields (BITS n FOR ...) in records and arrays.

Writes src/Hello.m3, expected.txt and forms.txt.   python3 gen30.py [--long]
(--long adds the LONGINT record L and two LONGINT packed arrays: see MANIFEST, ms30b)

Oracle: none of the expected values is computed by the code under test.
 - isolation tests need no knowledge of the layout: every field of a record
   (every element of an array) is filled with a background, one field is
   set to a value, and all fields are read back: the one holds the value,
   the others still hold their background;
 - the layout test (T6) packs the same values into 32-bit words on the host
   and compares with LOOPHOLE (record, ARRAY OF INTEGER).
"""
import sys

LONG = "--long" in sys.argv

forms = []
def form(name):
    forms.append(name)
    return len(forms)

# ------------------------------------------------------------------ fields --

class Fld:
    def __init__(self, kind, size, signed=False, packed=True, lo=None, hi=None):
        self.kind = kind          # int long bool enum char
        self.size = size
        self.signed = signed
        self.packed = packed
        if kind in ("int", "long"):
            if lo is None:
                lo = -(1 << (size - 1)) if signed else 0
                hi = (1 << (size - 1)) - 1 if signed else (1 << size) - 1
        elif kind == "bool":
            lo, hi = 0, 1
        elif kind == "enum":
            lo, hi = 0, 4
        elif kind == "char":
            lo, hi = 0, 255
        self.lo, self.hi = lo, hi
        self.name = None

    def mask(self):
        return (1 << self.size) - 1

    def type_text(self):
        k = self.kind
        if not self.packed:
            return {"int": "INTEGER", "char": "CHAR", "bool": "BOOLEAN"}[k]
        if k == "int":
            if self.size == 32 and self.signed:
                return "BITS 32 FOR INTEGER"
            return "BITS %d FOR [%d..%d]" % (self.size, self.lo, self.hi)
        if k == "long":
            return "BITS %d FOR [%dL..%dL]" % (self.size, self.lo, self.hi)
        return "BITS %d FOR %s" % (self.size, {"bool": "BOOLEAN", "enum": "Color", "char": "CHAR"}[k])

    def alts(self):
        """two distinct bit patterns, as field values"""
        pat1 = 0x5555555555555555 & self.mask()
        pat2 = (~pat1) & self.mask()
        out = []
        for p in (pat1, pat2):
            if self.kind in ("int", "long"):
                if self.signed and p >= (1 << (self.size - 1)):
                    p -= (1 << self.size)
                if not (self.lo <= p <= self.hi):
                    p = self.hi
            else:
                p = p % (self.hi + 1)
            out.append(p)
        return out

    def values(self):
        lo, hi = self.lo, self.hi
        a1, a2 = self.alts()
        zero = 0 if lo <= 0 <= hi else lo
        one = 1 if hi >= 1 else hi
        hm = hi - 1 if hi - 1 >= lo else hi
        lp = lo + 1 if lo + 1 <= hi else lo
        return [lo, hi, zero, one, hm, lp, a1, a2]

    def bgs(self, K):
        a1, a2 = self.alts()
        return [0 if self.lo <= 0 <= self.hi else self.lo,
                -1 if self.lo < 0 else self.hi,
                a1 if K % 2 == 0 else a2]

    def is_long(self):
        return self.kind == "long"

    def conv(self, e):
        """INTEGER (or LONGINT) expression e -> a value of the field type"""
        k = self.kind
        if k in ("int", "long"): return e
        if k == "bool": return "(%s # 0)" % e
        if k == "enum": return "VAL (%s, Color)" % e
        return "VAL (%s, CHAR)" % e

    def rd(self, e):
        """field designator e -> INTEGER (or LONGINT)"""
        if self.kind in ("int", "long"): return e
        return "ORD (%s)" % e

    def litv(self, v):
        """a constant of the field type, for a record constructor"""
        k = self.kind
        if k == "int":
            return "FIRST (INTEGER)" if v == -(1 << 31) else str(v)
        if k == "long":
            return "%dL" % v
        if k == "bool": return "TRUE" if v else "FALSE"
        if k == "enum": return "Color.%s" % ["Red", "Orange", "Yellow", "Green", "Blue"][v]
        return "VAL (%d, CHAR)" % v


def lit(v, long):
    if long: return "%dL" % v
    return "FIRST (INTEGER)" if v == -(1 << 31) else str(v)

def U(k, **kw): return Fld("int", k, False, **kw)
def S(k, **kw): return Fld("int", k, True, **kw)

RECS = {}
RECS["A"] = [U(1), S(3), U(5), S(7), U(16)]
RECS["B"] = [U(8), S(8), U(8), S(8)]
RECS["C"] = [U(3), S(5), U(9), S(15)]
RECS["D"] = [S(13), U(19)]
RECS["E"] = [U(31), U(1)]
RECS["F"] = [U(2), S(6), U(24), S(12), U(4), S(16), U(9), S(9), U(9), S(5)]
RECS["G"] = [Fld("bool", 1), Fld("enum", 3), Fld("char", 8),
             Fld("int", 4, False, lo=0, hi=9), S(16)]
RECS["H"] = [Fld("int", 32, True, packed=False, lo=-(1 << 31), hi=(1 << 31) - 1),
             U(5), S(11), Fld("char", 8, packed=False), U(3),
             Fld("bool", 8, packed=False), U(20)]
if LONG:
    RECS["L"] = [Fld("long", 20, False), Fld("long", 12, True), Fld("long", 32, True),
                 Fld("long", 5, False), Fld("long", 27, True)]
ORDER = list(RECS)

def layout(fields):
    """offsets, total size; asserts that no packed scalar crosses a 32-bit word"""
    off = 0; offs = []
    for f in fields:
        if f.packed:
            assert (off % 32) + f.size <= 32, "straddle"
        else:
            al = 32 if f.kind == "int" else 8
            off = (off + al - 1) // al * al
        offs.append(off)
        off += f.size
    return offs, off

for r, fl in RECS.items():
    for i, f in enumerate(fl): f.name = "f%d" % i
    layout(fl)

# ------------------------------------------------------------------ output --
out = []
def w(s=""): out.append(s)
groups = []; gends = []
def addg(title, body): groups.append((title, body)); gends.append(len(forms))

def rtype(r): return "Rec" + r
def is_long_rec(r): return RECS[r][0].is_long()
def T(r): return "LONGINT" if is_long_rec(r) else "INTEGER"

# --------------------------------------------------- per-record helpers ------
def rec_decls(r):
    fl = RECS[r]
    w("  Rec%s = RECORD" % r)
    for f in fl:
        w("    %s: %s;" % (f.name, f.type_text()))
    w("  END;")
    w("  PRec%s = UNTRACED REF Rec%s;" % (r, r))

def rec_helpers(r):
    fl = RECS[r]; nf = len(fl); t = T(r)
    # expected value of field K, after setting field f to value vi and a delta d
    w("PROCEDURE Ex%s (K, f, vi, b, d: INTEGER): %s =" % (r, t))
    w("  BEGIN")
    one = "1L" if is_long_rec(r) else "1"
    w("    IF K # f THEN RETURN Ba%s[K, b] END;" % r)
    w("    IF d = 0 THEN RETURN Va%s[K, vi] END;" % r)
    w("    IF d > 0 THEN RETURN Va%s[K, vi] + %s END;" % (r, one))
    w("    RETURN Va%s[K, vi] - %s;" % (r, one))
    w("  END Ex%s;" % r)
    w()
    for mode, nm in (("READONLY ", "Chk"), ("", "ChkV")):
        w("PROCEDURE %s%s (%sr: Rec%s; f, vi, b: INTEGER): INTEGER =" % (nm, r, mode, r))
        w("  BEGIN")
        for K, f in enumerate(fl):
            w("    IF %s # Ex%s (%d, f, vi, b, 0) THEN RETURN %d END;" % (f.rd("r." + f.name), r, K, K))
        w("    RETURN -1;")
        w("  END %s%s;" % (nm, r))
        w()

def fill_lines(r, acc, ind):
    return ["%s%s.%s := %s;" % (ind, acc, f.name, f.conv("Ba%s[%d, b]" % (r, K)))
            for K, f in enumerate(RECS[r])]

def set_cases(r, acc, ind, only=None, stmt=None):
    fl = RECS[r]
    ls = [ind + "CASE f OF"]
    for K, f in enumerate(fl):
        if only is not None and K not in only: continue
        if stmt is None:
            ls.append(ind + "| %d => %s.%s := %s" % (K, acc, f.name, f.conv("Va%s[%d, vi]" % (r, K))))
        else:
            ls.append(ind + "| %d => %s" % (K, stmt(f, acc)))
    ls.append(ind + "ELSE")
    ls.append(ind + "END;")
    return ls

def check_lines(r, acc, ind, fid, d=0):
    ls = []
    for K, f in enumerate(RECS[r]):
        ls.append("%sIF %s # Ex%s (%d, f, vi, b, %d) THEN Bad (%d, f, vi * 3 + b, %d) END;"
                  % (ind, f.rd("%s.%s" % (acc, f.name)), r, K, d, fid, K))
    return ls

# one record, one access form ---------------------------------------------------
def rec_form(r, X):
    """X: L local, G global, R through a pointer, V VAR parameter, A array element"""
    fl = RECS[r]; nf = len(fl)
    name = "F%s%s" % (r, X)
    fid = form(name)
    ind = "          "
    if X == "L":
        w("PROCEDURE %s () =" % name)
        w("  VAR r: Rec%s;  k: INTEGER;" % r); acc = "r"
    elif X == "G":
        w("PROCEDURE %s () =" % name)
        w("  VAR k: INTEGER;"); acc = "g%s" % r
    elif X == "R":
        w("PROCEDURE %s () =" % name)
        w("  VAR loc: Rec%s;  p: PRec%s;  k: INTEGER;" % (r, r)); acc = "p^"
    elif X == "V":
        w("PROCEDURE %sx (VAR r: Rec%s) =" % (name, r))
        w("  VAR k: INTEGER;"); acc = "r"
    elif X == "A":
        w("PROCEDURE %s () =" % name)
        w("  VAR ar: ARRAY [0 .. 2] OF Rec%s;  k: INTEGER;" % r); acc = "ar[ai]"
    w("  BEGIN")
    if X == "R":
        w("    p := LOOPHOLE (ADR (loc), PRec%s);" % r)
    if X == "A":
        w("    FOR ai := 0 TO 2 DO")
    w("    FOR f := 0 TO %d DO" % (nf - 1))
    w("      FOR vi := 0 TO 7 DO")
    w("        FOR b := 0 TO 2 DO")
    if X == "A":
        w("          FOR j := 0 TO 2 DO")
        for l in fill_lines(r, "ar[j]", "            "): w(l)
        w("          END;")
    else:
        for l in fill_lines(r, acc, ind): w(l)
    for l in set_cases(r, acc, ind): w(l)
    for l in check_lines(r, acc, ind, fid): w(l)
    w("%sk := Chk%s (%s, f, vi, b);" % (ind, r, acc))
    w("%sIF k >= 0 THEN Bad (%d, f, vi * 3 + b, 100 + k) END;" % (ind, fid))
    if X == "A":
        w("          FOR j := 0 TO 2 DO")
        w("            IF j # ai THEN")
        w("              k := Chk%s (ar[j], -1, 0, b);" % r)
        w("              IF k >= 0 THEN Bad (%d, f, vi * 3 + b, 200 + k) END;" % fid)
        w("            END;")
        w("          END;")
    w("        END;")
    w("      END;")
    w("    END;")
    if X == "A":
        w("    END;")
    w("  END %s%s;" % (name, "x" if X == "V" else ""))
    w()
    if X == "V":
        w("PROCEDURE %s () =" % name)
        w("  VAR t: Rec%s;" % r)
        w("  BEGIN")
        w("    %sx (t);" % name)
        w("  END %s;" % name)
        w()
    return name

# read-modify-write -----------------------------------------------------------
def rmw_form(r, X):
    fl = RECS[r]; nf = len(fl)
    ks = [K for K, f in enumerate(fl) if f.kind in ("int", "long")]
    name = "Rmw%s%s" % (r, X)
    fi = form(name + "inc"); fd = form(name + "dec")
    ind = "          "
    if X == "L":
        w("PROCEDURE %s () =" % name)
        w("  VAR r: Rec%s;  k: INTEGER;  can: BOOLEAN;" % r); acc = "r"
    else:
        w("PROCEDURE %sx (VAR r: Rec%s) =" % (name, r))
        w("  VAR k: INTEGER;  can: BOOLEAN;"); acc = "r"
    w("  BEGIN")
    w("    FOR f := 0 TO %d DO" % (nf - 1))
    w("      CASE f OF")
    w("      | %s => can := TRUE" % ", ".join(str(k) for k in ks))
    w("      ELSE can := FALSE")
    w("      END;")
    w("      IF can THEN")
    w("        FOR vi := 0 TO 7 DO")
    w("          FOR b := 0 TO 2 DO")
    for dirn, fid, d, cmp, op in (("inc", fi, 1, "<", "INC"), ("dec", fd, -1, ">", "DEC")):
        bound = "Hi%s" % r if dirn == "inc" else "Lo%s" % r
        w("            IF Va%s[f, vi] %s %s[f] THEN" % (r, cmp, bound))
        for l in fill_lines(r, acc, "              "): w(l)
        for l in set_cases(r, acc, "              "): w(l)
        for l in set_cases(r, acc, "              ", only=ks,
                           stmt=lambda f, a, op=op: "%s (%s.%s)" % (op, a, f.name)): w(l)
        for l in check_lines(r, acc, "              ", fid, d): w(l)
        w("              k := Chk%s (%s, f, vi, b);" % (r, acc))
        w("              IF k >= 0 AND k # f THEN Bad (%d, f, vi * 3 + b, 100 + k) END;" % fid)
        w("            END;")
    w("          END;")
    w("        END;")
    w("      END;")
    w("    END;")
    w("  END %s%s;" % (name, "" if X == "L" else "x"))
    w()
    if X != "L":
        w("PROCEDURE %s () =" % name)
        w("  VAR t: Rec%s;" % r)
        w("  BEGIN")
        w("    %sx (t);" % name)
        w("  END %s;" % name)
        w()
    return name

# constructors, copies, value parameters, returns -------------------------------
def ctor_form(r):
    fl = RECS[r]; nf = len(fl)
    name = "K%s" % r
    f1 = form(name)
    # constant constructor: the b = 2 background
    w("PROCEDURE MkC%s (): Rec%s =" % (r, r))
    w("  BEGIN")
    w("    RETURN Rec%s {%s};" % (r, ", ".join("%s := %s" % (f.name, f.litv(f.bgs(K)[2])) for K, f in enumerate(fl))))
    w("  END MkC%s;" % r)
    w()
    w("PROCEDURE MkT%s (b: INTEGER): Rec%s =" % (r, r))
    w("  BEGIN")
    w("    RETURN Rec%s {%s};" % (r, ", ".join("%s := %s" % (f.name, f.conv("Ba%s[%d, b]" % (r, K))) for K, f in enumerate(fl))))
    w("  END MkT%s;" % r)
    w()
    w("PROCEDURE %s () =" % name)
    w("  VAR r, r2: Rec%s;  ar: ARRAY [0 .. 2] OF Rec%s;  k: INTEGER;" % (r, r))
    w("  BEGIN")
    w("    r := MkC%s ();" % r)
    w("    k := Chk%s (r, -1, 0, 2);  IF k >= 0 THEN Bad (%d, 0, 0, k) END;" % (r, f1))
    w("    r2 := r;")
    w("    k := Chk%s (r2, -1, 0, 2);  IF k >= 0 THEN Bad (%d, 1, 0, k) END;" % (r, f1))
    w("    k := ChkV%s (r2, -1, 0, 2);  IF k >= 0 THEN Bad (%d, 2, 0, k) END;" % (r, f1))
    w("    FOR b := 0 TO 2 DO")
    w("      ar[b] := MkT%s (b);" % r)
    w("    END;")
    w("    FOR b := 0 TO 2 DO")
    w("      k := Chk%s (ar[b], -1, 0, b);  IF k >= 0 THEN Bad (%d, 3, b, k) END;" % (r, f1))
    w("      r := ar[b];")
    w("      k := ChkV%s (r, -1, 0, b);  IF k >= 0 THEN Bad (%d, 4, b, k) END;" % (r, f1))
    w("    END;")
    w("    ar[1] := ar[2];  ar[2] := ar[0];")
    w("    k := Chk%s (ar[1], -1, 0, 2);  IF k >= 0 THEN Bad (%d, 5, 0, k) END;" % (r, f1))
    w("    k := Chk%s (ar[2], -1, 0, 0);  IF k >= 0 THEN Bad (%d, 5, 1, k) END;" % (r, f1))
    w("    k := Chk%s (ar[0], -1, 0, 0);  IF k >= 0 THEN Bad (%d, 5, 2, k) END;" % (r, f1))
    w("  END %s;" % name)
    w()
    return name

# layout ------------------------------------------------------------------------
def layout_form(r):
    fl = RECS[r]; nf = len(fl)
    offs, total = layout(fl)
    assert total % 32 == 0 and all(f.packed for f in fl)
    nw = total // 32
    name = "Lay%s" % r
    fid = form(name)
    def word(vals):
        ws = [0] * nw
        for K, f in enumerate(fl):
            v = vals[K] & f.mask()
            ws[offs[K] // 32] |= v << (offs[K] % 32)
        return [x - (1 << 32) if x >= (1 << 31) else x for x in ws]
    pats = []
    pats.append([f.bgs(K)[2] for K, f in enumerate(fl)])
    pats.append([f.bgs(K)[1] for K, f in enumerate(fl)])
    for K, f in enumerate(fl):
        v = [f.bgs(J)[0] for J, g in enumerate(fl)]
        v[K] = f.values()[1]
        pats.append(v)
    w("PROCEDURE %s () =" % name)
    w("  VAR r: Rec%s;  x: W%d;" % (r, nw))
    w("  BEGIN")
    for n, vals in enumerate(pats):
        for K, f in enumerate(fl):
            w("    r.%s := %s;" % (f.name, f.litv(vals[K])))
        w("    x := LOOPHOLE (r, W%d);" % nw)
        for i, ex in enumerate(word(vals)):
            w("    IF x[%d] # %s THEN Bad (%d, %d, %d, 0) END;" % (i, lit(ex, False), fid, n, i))
    w("  END %s;" % name)
    w()
    return name

# ----------------------------------------------------------- packed arrays ----
class Arr:
    def __init__(self, k, signed, long=False):
        self.k, self.signed, self.long = k, signed, long
        self.lo = -(1 << (k - 1)) if signed else 0
        self.hi = (1 << (k - 1)) - 1 if signed else (1 << k) - 1
        maxn = 1000
        for i in range(1000):
            if (i * k) % 32 + k > 32:
                maxn = i; break
        self.n = min(maxn, max(3, 72 // k))
        assert self.n >= 2
        f = Fld("long" if long else "int", k, signed)
        self.f = f
        self.vals = f.values()
        self.a1, self.a2 = f.alts()
        self.id = "%s%d%s" % ("L" if long else "I", k, "s" if signed else "u")
    @property
    def t(self): return "LONGINT" if self.long else "INTEGER"
    def L(self, v): return lit(v, self.long)
    @property
    def elt(self):
        if self.long: return "BITS %d FOR [%dL..%dL]" % (self.k, self.lo, self.hi)
        return "BITS %d FOR [%d..%d]" % (self.k, self.lo, self.hi)

ARRS = [Arr(1, False), Arr(2, False), Arr(3, False), Arr(3, True), Arr(4, False),
        Arr(5, False), Arr(5, True), Arr(7, False), Arr(8, False), Arr(8, True),
        Arr(11, True), Arr(13, False), Arr(16, False), Arr(16, True)]
if LONG:
    ARRS += [Arr(7, False, True), Arr(12, True, True)]

def open_ok(a):
    return (not a.long) and 64 % a.k == 0

def arr_helpers(a):
    i = a.id; t = a.t; bg = "BgL" if a.long else "BgA"
    w("PROCEDURE ExP%s (j, i, vi, b: INTEGER): %s =" % (i, t))
    w("  BEGIN")
    w("    IF j = i THEN RETURN vv%s[vi] END;" % i)
    w("    RETURN %s (%s, %s, %s, %s, j, b);" % (bg, a.L(a.lo), a.L(a.hi), a.L(a.a1), a.L(a.a2)))
    w("  END ExP%s;" % i)
    w()
    w("PROCEDURE ChkP%s (READONLY a: PA%s; i, vi, b: INTEGER): INTEGER =" % (i, i))
    w("  BEGIN")
    w("    FOR j := 0 TO %d DO" % (a.n - 1))
    w("      IF a[j] # ExP%s (j, i, vi, b) THEN RETURN j END;" % i)
    w("    END;")
    w("    RETURN -1;")
    w("  END ChkP%s;" % i)
    w()
    if open_ok(a):
        w("PROCEDURE ChkO%s (READONLY a: ARRAY OF PE%s; i, vi, b: INTEGER): INTEGER =" % (i, i))
        w("  BEGIN")
        w("    FOR j := 0 TO LAST (a) DO")
        w("      IF a[j] # ExP%s (j, i, vi, b) THEN RETURN j END;" % i)
        w("    END;")
        w("    RETURN -1;")
        w("  END ChkO%s;" % i)
        w()

def arr_form(a, X):
    i = a.id; t = a.t; bg = "BgL" if a.long else "BgA"
    name = "P%s%s" % (i, X)
    fid = form(name)
    n = a.n
    bgcall = "%s (%s, %s, %s, %s, j, b)" % (bg, a.L(a.lo), a.L(a.hi), a.L(a.a1), a.L(a.a2))
    wrapper = None
    if X == "L":
        head = ["PROCEDURE %s () =" % name, "  VAR a: PA%s;  k: INTEGER;" % i]; acc = "a"; chk = "ChkP"
    elif X == "G":
        head = ["PROCEDURE %s () =" % name, "  VAR k: INTEGER;"]; acc = "ga%s" % i; chk = "ChkP"
    elif X == "R":
        head = ["PROCEDURE %s () =" % name,
                "  VAR la: PA%s;  p: PPA%s;  k: INTEGER;" % (i, i)]; acc = "p^"; chk = "ChkP"
    elif X == "V":
        head = ["PROCEDURE %sx (VAR a: PA%s) =" % (name, i), "  VAR k: INTEGER;"]; acc = "a"; chk = "ChkP"
        wrapper = ("PA%s" % i, name + "x")
    elif X == "O":
        head = ["PROCEDURE %sx (VAR a: ARRAY OF PE%s) =" % (name, i), "  VAR k: INTEGER;"]; acc = "a"; chk = "ChkO"
        wrapper = ("PA%s" % i, name + "x")
    elif X == "C":
        head = ["PROCEDURE %s () =" % name, "  VAR a: PA%s;  k: INTEGER;" % i]; acc = "a"; chk = "ChkP"
    for l in head: w(l)
    w("  BEGIN")
    if X == "R":
        w("    p := LOOPHOLE (ADR (la), PPA%s);" % i)
    w("    FOR i := 0 TO %d DO" % (n - 1))
    w("      FOR vi := 0 TO 7 DO")
    w("        FOR b := 0 TO 2 DO")
    w("          FOR j := 0 TO %d DO %s[j] := %s END;" % (n - 1, acc, bgcall))
    if X == "C":
        w("          CASE i OF")
        for j in range(n):
            w("          | %d => a[%d] := vv%s[vi]" % (j, j, i))
        w("          ELSE")
        w("          END;")
        for j in range(n):
            w("          IF a[%d] # ExP%s (%d, i, vi, b) THEN Bad (%d, i, vi * 3 + b, %d) END;" % (j, i, j, fid, j))
    else:
        w("          %s[i] := vv%s[vi];" % (acc, i))
        w("          FOR j := 0 TO %d DO" % (n - 1))
        w("            IF %s[j] # ExP%s (j, i, vi, b) THEN Bad (%d, i, vi * 3 + b, j) END;" % (acc, i, fid))
        w("          END;")
    w("          k := %s%s (%s, i, vi, b);" % (chk, i, acc))
    w("          IF k >= 0 THEN Bad (%d, i, vi * 3 + b, 100 + k) END;" % fid)
    w("        END;")
    w("      END;")
    w("    END;")
    w("  END %s%s;" % (name, "x" if wrapper else ""))
    w()
    if wrapper:
        w("PROCEDURE %s () =" % name)
        w("  VAR t: %s;" % wrapper[0])
        w("  BEGIN")
        w("    %s (t);" % wrapper[1])
        w("  END %s;" % name)
        w()
    return name

# ------------------------------------------------------------------- build ----
HEAD = r'''(* Hello.m3 -- ms30: packed fields.  GENERATED by gen30.py; do not edit.

   Every record type below has fields declared BITS n FOR ..., laid out so
   that no packed scalar crosses a 32-bit word (the compiler rejects that:
   "scalars in packed fields cannot cross boundaries").  Record H also has
   ordinary fields between the packed ones; record G has BOOLEAN, an
   enumeration, CHAR and a subrange; record L, when present, has LONGINT
   fields (load and store through a 64-bit stack type).

   Groups (forms.txt names each form):
@LEGEND@

   The access forms of a record are L (local variable), G (global), R (through
   an untraced pointer), V (VAR parameter) and A (element of an array, variable
   index).  A packed array is accessed as L, G, R, V, O (VAR open array
   parameter, only for element sizes that divide 64) and C (constant indices, a CASE on the index).

   Oracles, none of them computed by the code under test:
     - isolation: all fields get a background (zero, all ones, alternating
       patterns); one field is set to each of eight values; every field is read
       back (inline, then through a READONLY parameter, then through a value
       parameter) and must hold its value or its background;
     - layout (T6): the host packs the same values into 32-bit words and the
       result is compared with LOOPHOLE (record, ARRAY OF INTEGER);
   Output: "Tn:Y", or "Tn:N f<form> i<i> j<j> o<o>": i is the field (element)
   being set, j is value index * 3 + background, o is the field that read back
   wrong (100 + k when found through the READONLY parameter, 200 + k when it
   is another array element).  After DONE, one informational line "I:SZ"
   lists BITSIZE of each record. *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot, RT0, RTException;

TYPE
  Color = {Red, Orange, Yellow, Green, Blue};
@WTYPES@
@TYPES@

VAR
  ok: BOOLEAN;
  badForm, badI, badJ, badOp: INTEGER;
@VARS@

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

PROCEDURE BgA (lo, hi, a1, a2, j, b: INTEGER): INTEGER =
  (* the background of element j: 0, all ones, or alternating patterns *)
  BEGIN
    IF b = 0 THEN RETURN 0 END;
    IF b = 1 THEN
      IF lo < 0 THEN RETURN -1 ELSE RETURN hi END;
    END;
    IF j MOD 2 = 0 THEN RETURN a1 ELSE RETURN a2 END;
  END BgA;

PROCEDURE BgL (lo, hi, a1, a2: LONGINT;  j, b: INTEGER): LONGINT =
  BEGIN
    IF b = 0 THEN RETURN 0L END;
    IF b = 1 THEN
      IF lo < 0L THEN RETURN -1L ELSE RETURN hi END;
    END;
    IF j MOD 2 = 0 THEN RETURN a1 ELSE RETURN a2 END;
  END BgL;

'''

def build():
    global out
    types = []; vars_ = []; init = []
    # ----- record types and tables
    for r in ORDER:
        fl = RECS[r]; nf = len(fl); t = T(r); L = is_long_rec(r)
        buf = out; out = []
        rec_decls(r)
        types += out; out = buf
        vars_.append("  g%s: Rec%s;" % (r, r))
        vars_.append("  Va%s: ARRAY [0 .. %d], [0 .. 7] OF %s;" % (r, nf - 1, t))
        vars_.append("  Ba%s: ARRAY [0 .. %d], [0 .. 2] OF %s;" % (r, nf - 1, t))
        vars_.append("  Hi%s, Lo%s: ARRAY [0 .. %d] OF %s;" % (r, r, nf - 1, t))
        for K, f in enumerate(fl):
            for vi, v in enumerate(f.values()):
                init.append("  Va%s[%d, %d] := %s;" % (r, K, vi, lit(v, L)))
            for b, v in enumerate(f.bgs(K)):
                init.append("  Ba%s[%d, %d] := %s;" % (r, K, b, lit(v, L)))
            init.append("  Hi%s[%d] := %s;  Lo%s[%d] := %s;" % (r, K, lit(f.hi, L), r, K, lit(f.lo, L)))
    # ----- array types and tables
    for a in ARRS:
        types.append("  PE%s = %s;" % (a.id, a.elt))
        types.append("  PA%s = ARRAY [0 .. %d] OF PE%s;" % (a.id, a.n - 1, a.id))
        types.append("  PPA%s = UNTRACED REF PA%s;" % (a.id, a.id))
        vars_.append("  ga%s: PA%s;" % (a.id, a.id))
        vars_.append("  vv%s: ARRAY [0 .. 7] OF %s;" % (a.id, a.t))
        for vi, v in enumerate(a.vals):
            init.append("  vv%s[%d] := %s;" % (a.id, vi, a.L(v)))

    # ----- procedures
    out = []
    for r in ORDER: rec_helpers(r)
    for a in ARRS: arr_helpers(a)

    # groups of records, one per access form
    for X, title in (("L", "local record"), ("G", "global record"), ("R", "record through a pointer"),
                     ("V", "record through a VAR parameter"), ("A", "record in an array, variable index")):
        names = [rec_form(r, X) for r in ORDER]
        addg("records, %s: isolation of every field" % title, ["    %s ();" % n for n in names])
    # layout
    names = [layout_form(r) for r in ORDER if all(f.packed for f in RECS[r])
             and layout(RECS[r])[1] % 32 == 0]
    addg("record layout against host-packed words", ["    %s ();" % n for n in names])
    # read-modify-write
    names = [rmw_form(r, X) for r in ORDER for X in ("L", "V")]
    addg("INC and DEC of packed fields (local and VAR parameter)", ["    %s ();" % n for n in names])
    # constructors, copies
    names = [ctor_form(r) for r in ORDER]
    addg("record constructors, copies, value parameters", ["    %s ();" % n for n in names])
    # packed arrays
    for Xs, title in ((("L", "G"), "local and global"), (("R", "V"), "through a pointer and a VAR parameter"),
                      (("O", "C"), "open array parameter and constant indices")):
        names = []
        for X in Xs:
            for a in ARRS:
                if X == "C" and a.n > 24: continue
                if X == "O" and not open_ok(a): continue
                names.append(arr_form(a, X))
        addg("packed arrays, %s" % title, ["    %s ();" % n for n in names])
    procs = "\n".join(out)

    # ----- assemble
    gs = []
    for n, (title, body) in enumerate(groups, 1):
        gs += ["PROCEDURE G%d () =" % n, "  (* %s *)" % title, "  BEGIN"] + body + ["  END G%d;" % n, ""]
    legend = []
    prev = 0
    for n, (title, _) in enumerate(groups, 1):
        legend.append("     T%-2d forms %3d-%-3d %s" % (n, prev + 1, gends[n - 1], title))
        prev = gends[n - 1]
    open("forms.txt", "w").write("".join("%d %s\n" % (i, nm) for i, nm in enumerate(forms, 1)))
    head = (HEAD.replace("@LEGEND@", "\n".join(legend))
                .replace("@WTYPES@", "\n".join("  W%d = ARRAY [0 .. %d] OF INTEGER;" % (n, n - 1) for n in sorted(set(layout(RECS[r])[1] // 32 for r in ORDER if all(f.packed for f in RECS[r]) and layout(RECS[r])[1] % 32 == 0))))
                .replace("@TYPES@", "\n".join(types))
                .replace("@VARS@", "\n".join(vars_)))
    initp = ["PROCEDURE Init () =", "  BEGIN"] + init + ["  END Init;", ""]
    info = ["PROCEDURE SizeInfo () ="]
    info += ["  BEGIN", "    Ch ('I');  Ch (':');  Ch ('S');  Ch ('Z');"]
    for r in ORDER:
        info.append("    Ch (' ');  Ch ('%s');  Ch ('=');  PutInt (BITSIZE (Rec%s));" % (r, r))
    info += ["    Ch ('\\n');", "  END SizeInfo;", ""]
    tail = ["BEGIN", "  EVAL RTException.SetBackstop (Backstop);", "  Init ();", ""]
    for n in range(1, len(groups) + 1):
        tail.append("  Begin (%d);  G%d ();  Finish ();" % (n, n))
    tail += ["", "  Ch ('D');  Ch ('O');  Ch ('N');  Ch ('E');  Ch ('\\n');", "  SizeInfo ();", "END Hello."]
    src = head + procs + "\n" + "\n".join(initp) + "\n" + "\n".join(info) + "\n" + "\n".join(gs) + "\n" + "\n".join(tail) + "\n"
    import os
    os.makedirs("src", exist_ok=True)
    open("src/Hello.m3", "w").write(src)
    open("expected.txt", "w").write("".join("T%d:Y\n" % n for n in range(1, len(groups) + 1)) + "DONE\n")
    print("groups", len(groups), "forms", len(forms), "lines", src.count("\n"))

build()
