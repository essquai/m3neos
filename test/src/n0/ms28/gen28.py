#!/usr/bin/env python3
# gen28.py - writes src/Hello.m3 and expected.txt for ms28.
# The oracle is the *index* of a value in a table sorted by the host
# (signed order for sv, unsigned order for uv), never a compare done by the
# compiler under test.  Run: python3 gen28.py   (from the ms28 directory)
import os

M = 1 << 64
def s64(x): x &= M - 1; return x - M if x >> 63 else x
def u64(x): return x & (M - 1)

PAT = [-(1 << 63), -(1 << 63) + 1, -(1 << 32) - 1, -(1 << 32), -(1 << 31) - 1,
       -(1 << 31), -2, -1, 0, 1, (1 << 31) - 1, 1 << 31, (1 << 32) - 1,
       1 << 32, (1 << 32) + 1, (1 << 32) + (1 << 31), 1 << 62,
       0x7FFFFFFF80000000, (1 << 63) - 2, (1 << 63) - 1]
N = len(PAT)
SV = sorted(PAT, key=s64)
UV = sorted(PAT, key=u64)
assert SV == PAT, "pattern list must already be in signed order"
assert len(set(PAT)) == N

def lit(v):
    if v == -(1 << 63): return "FIRST (LONGINT)"
    if v == (1 << 63) - 1: return "LAST (LONGINT)"
    return "%dL" % v
def lit_e(v):                      # as an operand inside an expression
    t = lit(v)
    return "(" + t + ")" if t.startswith("-") else t

SOPS = ["<", "<=", ">", ">=", "=", "#"]
UOPS = ["Long.LT", "Long.LE", "Long.GT", "Long.GE"]
def sexp(l, r, op): return "%s %s %s" % (l, SOPS[op], r)
def uexp(l, r, op):
    if op < 4: return "%s (%s, %s)" % (UOPS[op], l, r)
    return sexp(l, r, op)

forms = []
def form(name):
    forms.append(name); return len(forms)

out = []
def w(s=""): out.append(s)

def value_proc(name, params, expr, op_expr_fn):
    w("PROCEDURE %s (%sop: INTEGER): BOOLEAN =" % (name, params + "; " if params else ""))
    w("  VAR r: BOOLEAN;")
    w("  BEGIN")
    w("    CASE op OF")
    for k in range(6):
        w("    | %d => r := %s" % (k, op_expr_fn(k)))
    w("    ELSE r := FALSE")
    w("    END;")
    w("    RETURN r;")
    w("  END %s;" % name)
    w()

def branch_proc(name, params, op_expr_fn):
    w("PROCEDURE %s (%sop: INTEGER): BOOLEAN =" % (name, params + "; " if params else ""))
    w("  BEGIN")
    w("    CASE op OF")
    for k in range(6):
        w("    | %d => IF %s THEN RETURN TRUE END" % (k, op_expr_fn(k)))
    w("    ELSE")
    w("    END;")
    w("    RETURN FALSE;")
    w("  END %s;" % name)
    w()

def pair(name, params, fn):
    value_proc("V" + name, params, None, fn)
    branch_proc("B" + name, params, fn)

# ---- the generated procedures ---------------------------------------------
def gen_procs():
    # signed
    pair("P",  "a, b: LONGINT",            lambda k: sexp("a", "b", k))
    pair("G",  "",                         lambda k: sexp("gA", "gB", k))
    pair("R",  "p: PR",                    lambda k: sexp("p.x", "p.y", k))
    pair("A",  "i, j: INTEGER",            lambda k: sexp("sv[i]", "sv[j]", k))
    pair("PA", "a: LONGINT; j: INTEGER",   lambda k: sexp("a", "sv[j]", k))
    pair("AP", "i: INTEGER; b: LONGINT",   lambda k: sexp("sv[i]", "b", k))
    pair("RM", "a: LONGINT",               lambda k: sexp("a + gZ", "gB", k))
    pair("MR", "a: LONGINT",               lambda k: sexp("gB", "a + gZ", k))
    # unsigned
    pair("UP",  "a, b: LONGINT",           lambda k: uexp("a", "b", k))
    pair("UG",  "",                        lambda k: uexp("gA", "gB", k))
    pair("UR",  "p: PR",                   lambda k: uexp("p.x", "p.y", k))
    pair("UA",  "i, j: INTEGER",           lambda k: uexp("uv[i]", "uv[j]", k))
    pair("URM", "a: LONGINT",              lambda k: uexp("a + gZ", "gB", k))
    pair("UMR", "a: LONGINT",              lambda k: uexp("gB", "a + gZ", k))
    # while / compound
    sw = ["WHILE %s DO r := TRUE; EXIT END" % sexp("a", "b", k) for k in range(6)]
    w("PROCEDURE WhileP (a, b: LONGINT; op: INTEGER): BOOLEAN =")
    w("  VAR r := FALSE;")
    w("  BEGIN")
    w("    CASE op OF")
    for k in range(6): w("    | %d => %s" % (k, sw[k]))
    w("    ELSE")
    w("    END;")
    w("    RETURN r;")
    w("  END WhileP;")
    w()
    uw = ["WHILE %s DO r := TRUE; EXIT END" % uexp("a", "b", k) for k in range(6)]
    w("PROCEDURE WhileU (a, b: LONGINT; op: INTEGER): BOOLEAN =")
    w("  VAR r := FALSE;")
    w("  BEGIN")
    w("    CASE op OF")
    for k in range(6): w("    | %d => %s" % (k, uw[k]))
    w("    ELSE")
    w("    END;")
    w("    RETURN r;")
    w("  END WhileU;")
    w()
    def scomp(k):
        a, b = "a", "b"
        return ["(a <= b) AND (a # b)", "(a < b) OR (a = b)", "NOT (a <= b)",
                "NOT (a < b)", "(a <= b) AND (a >= b)", "(a < b) OR (a > b)"][k]
    def ucomp(k):
        return ["Long.LE (a, b) AND (a # b)", "Long.LT (a, b) OR (a = b)",
                "NOT Long.LE (a, b)", "NOT Long.LT (a, b)",
                "Long.LE (a, b) AND Long.GE (a, b)",
                "Long.LT (a, b) OR Long.GT (a, b)"][k]
    pair("CP", "a, b: LONGINT", scomp)      # VCP, BCP
    pair("UCP", "a, b: LONGINT", ucomp)     # VUCP, BUCP
    # immediates
    for k in range(N):
        K = lit_e(SV[k])
        pair("SR%d" % k, "a: LONGINT", lambda o, K=K: sexp("a", K, o))
        pair("SL%d" % k, "a: LONGINT", lambda o, K=K: sexp(K, "a", o))
        pair("SX%d" % k, "a: LONGINT", lambda o, K=K: sexp("a + gZ", K, o))
        K = lit_e(UV[k])
        pair("UI%d" % k, "a: LONGINT", lambda o, K=K: uexp("a", K, o))
        pair("UL%d" % k, "a: LONGINT", lambda o, K=K: uexp(K, "a", o))
        pair("UX%d" % k, "a: LONGINT", lambda o, K=K: uexp("a + gZ", K, o))

# ---- the groups -------------------------------------------------------------
groups = []   # (title, body lines)
gends = []    # forms numbered so far when the group was added
def addg(title, body):
    groups.append((title, body)); gends.append(len(forms))

def loops(form_id, call, setup="", ti="sv", tj="sv", exp="Exp (i, j, op)"):
    return ["    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO",
            "      %s" % setup if setup else None,
            "      FOR op := 0 TO 5 DO",
            "        IF %s # %s THEN Bad (%d, i, j, op) END;" % (call, exp, form_id),
            "      END;",
            "    END END;"]

def group(title, items):
    # items: list of (name, call, setup, table)
    body = []
    for item in items:
        name, call, setup, tbl = item[:4]
        fid = form(name)
        if len(item) > 4:
            body += [l for l in loops(fid, call, setup, tbl, tbl, item[4]) if l]
        else:
            body += [l for l in loops(fid, call, setup, tbl, tbl) if l]
    addg(title, body)

def sp(name, params_fn, setup="", tbl="sv"):
    return [("V" + name, "V%s (%s, op)" % (name, params_fn), setup, tbl),
            ("B" + name, "B%s (%s, op)" % (name, params_fn), setup, tbl)]

def items_pair(name, args, setup="", tbl="sv", exp="Exp (i, j, op)"):
    a = (args + ", ") if args else ""
    return [("V" + name, "V%s (%sop)" % (name, a), setup, tbl, exp),
            ("B" + name, "B%s (%sop)" % (name, a), setup, tbl, exp)]

S = "sv[i], sv[j]"
U = "uv[i], uv[j]"
gsetS = "gA := sv[i]; gB := sv[j];"
gsetU = "gA := uv[i]; gB := uv[j];"
rsetS = "rec.x := sv[i]; rec.y := sv[j];"
rsetU = "rec.x := uv[i]; rec.y := uv[j];"
mrS = "gB := sv[j];"
mrU = "gB := uv[j];"

group("signed, value and branch, operands are parameters",
      items_pair("P", S))
group("signed, operands are globals",
      items_pair("G", "", gsetS))
group("signed, operands are fields reached through a pointer",
      items_pair("R", "pr", rsetS))
group("signed, array elements and parameter-vs-element",
      items_pair("A", "i, j") + items_pair("PA", "sv[i], j") + items_pair("AP", "i, sv[j]"))
group("signed, WHILE and compound AND/OR/NOT forms",
      [("WhileP", "WhileP (sv[i], sv[j], op)", "", "sv")] +
      items_pair("CP", S))
group("signed, register against memory and memory against register",
      items_pair("RM", "sv[i]", mrS) + items_pair("MR", "sv[i]", mrS, "sv", "Exp (j, i, op)"))
# immediates, signed
def imm_group(title, prefix, tbl, left):
    body = []
    for k in range(N):
        for kind, nm in (("V", prefix + "%d" % k), ("B", prefix + "%d" % k)):
            fid = form("%s%s" % (kind, nm))
            call = "%s%s (%s[i], op)" % (kind, nm, tbl)
            exp = "Exp (%d, i, op)" % k if left else "Exp (i, %d, op)" % k
            body += ["    FOR i := 0 TO N - 1 DO FOR op := 0 TO 5 DO",
                     "      IF %s # %s THEN Bad (%d, i, %d, op) END;" % (call, exp, fid, k),
                     "    END END;"]
    addg(title, body)

imm_group("signed, immediate on the right, operand in memory", "SR", "sv", False)
imm_group("signed, immediate on the left, operand in memory", "SL", "sv", True)
imm_group("signed, immediate on the right, operand in a register", "SX", "sv", False)
# unsigned
group("unsigned (Long.LT etc.), parameters and globals",
      items_pair("UP", U) + items_pair("UG", "", gsetU, "uv"))
group("unsigned, pointer fields, array elements, WHILE and compound",
      items_pair("UR", "pr", rsetU, "uv") + items_pair("UA", "i, j", "", "uv") +
      [("WhileU", "WhileU (uv[i], uv[j], op)", "", "uv")] + items_pair("UCP", U, "", "uv"))
group("unsigned, register against memory and memory against register",
      items_pair("URM", "uv[i]", mrU, "uv") + items_pair("UMR", "uv[i]", mrU, "uv", "Exp (j, i, op)"))
imm_group("unsigned, immediate on the right, operand in memory", "UI", "uv", False)
imm_group("unsigned, immediate on the left, operand in memory", "UL", "uv", True)
imm_group("unsigned, immediate on the right, operand in a register", "UX", "uv", False)

# the two-line "items" helper above passes setup into the j loop (line 2 of loops)

# ---- loops, range checks, maxmin, abs -------------------------------------
def gen_misc_procs():
    w("PROCEDURE Up (lo, hi: LONGINT): INTEGER =")
    w("  VAR n := 0;")
    w("  BEGIN")
    w("    FOR i := lo TO hi DO")
    w("      IF i # lo + VAL (n, LONGINT) THEN RETURN -1000 END;")
    w("      INC (n);")
    w("    END;")
    w("    RETURN n;")
    w("  END Up;")
    w()
    w("PROCEDURE Down (hi, lo: LONGINT): INTEGER =")
    w("  VAR n := 0;")
    w("  BEGIN")
    w("    FOR i := hi TO lo BY -1L DO")
    w("      IF i # hi - VAL (n, LONGINT) THEN RETURN -1000 END;")
    w("      INC (n);")
    w("    END;")
    w("    RETURN n;")
    w("  END Down;")
    w()
    for nm, ty in (("Pos", "Pos"), ("Lo1", "Lo1"), ("Hi1", "Hi1"), ("Neg", "Neg")):
        w("PROCEDURE As%s (v: LONGINT): INTEGER =" % nm)
        w("  (* 0 accepted and read back unchanged, 1 faulted, 2 read back wrong *)")
        w("  VAR p: %s;  r := 0;" % ty)
        w("  BEGIN")
        w("    TRY")
        w("      p := v;")
        w("      IF p # v THEN r := 2 END;")
        w("    EXCEPT")
        w("      ELSE r := 1;")
        w("    END;")
        w("    RETURN r;")
        w("  END As%s;" % nm)
        w()
    w("PROCEDURE IncTop (): INTEGER =")
    w("  (* 10 if the second INC faults and the first does not *)")
    w("  VAR p: Pos := 4999999999L;  r := 0;")
    w("  BEGIN")
    w("    TRY")
    w("      INC (p);")
    w("      IF p = 5000000000L THEN r := 1 END;")
    w("      INC (p);")
    w("      r := 3;")
    w("    EXCEPT")
    w("      ELSE IF r = 1 THEN r := 10 ELSE r := 20 END;")
    w("    END;")
    w("    RETURN r;")
    w("  END IncTop;")
    w()
    w("PROCEDURE DecBot (): INTEGER =")
    w("  VAR p: Pos := 4294967297L;  r := 0;")
    w("  BEGIN")
    w("    TRY")
    w("      DEC (p, 4294967296L);")
    w("      IF p = 1L THEN r := 1 END;")
    w("      DEC (p);")
    w("      IF p = 0L THEN r := r + 1 END;")
    w("      DEC (p);")
    w("      r := 3;")
    w("    EXCEPT")
    w("      ELSE IF r = 2 THEN r := 10 ELSE r := 20 END;")
    w("    END;")
    w("    RETURN r;")
    w("  END DecBot;")
    w()
    w("PROCEDURE IncBig (): INTEGER =")
    w("  (* a Neg that crosses -2^32 and -2^31 upward, then faults past -1 *)")
    w("  VAR p: Neg := -4294967298L;  r := 0;")
    w("  BEGIN")
    w("    TRY")
    w("      INC (p);  IF p = -4294967297L THEN INC (r) END;")
    w("      INC (p);  IF p = -4294967296L THEN INC (r) END;")
    w("      INC (p, 2147483648L);  IF p = -2147483648L THEN INC (r) END;")
    w("      INC (p, 2147483647L);  IF p = -1L THEN INC (r) END;")
    w("      INC (p);")
    w("      r := 99;")
    w("    EXCEPT")
    w("      ELSE IF r = 4 THEN r := 10 ELSE r := 20 + r END;")
    w("    END;")
    w("    RETURN r;")
    w("  END IncBig;")
    w()
    # max / min
    for nm, fn in (("Max", "MAX"), ("Min", "MIN")):
        w("PROCEDURE %sP (a, b: LONGINT): LONGINT = BEGIN RETURN %s (a, b) END %sP;" % (nm, fn, nm))
        w("PROCEDURE %sG (): LONGINT = BEGIN RETURN %s (gA, gB) END %sG;" % (nm, fn, nm))
        w("PROCEDURE %sR (p: PR): LONGINT = BEGIN RETURN %s (p.x, p.y) END %sR;" % (nm, fn, nm))
        w("PROCEDURE %sRM (a: LONGINT): LONGINT = BEGIN RETURN %s (a + gZ, gB) END %sRM;" % (nm, fn, nm))
        w("PROCEDURE %sMR (a: LONGINT): LONGINT = BEGIN RETURN %s (gB, a + gZ) END %sMR;" % (nm, fn, nm))
        w("PROCEDURE %sPG (a: LONGINT): LONGINT = BEGIN RETURN %s (a, gB) END %sPG;" % (nm, fn, nm))
        w("PROCEDURE %sGP (a: LONGINT): LONGINT = BEGIN RETURN %s (gB, a) END %sGP;" % (nm, fn, nm))
        for k in range(N):
            K = lit_e(SV[k])
            w("PROCEDURE %sI%d (a: LONGINT): LONGINT = BEGIN RETURN %s (a, %s) END %sI%d;" % (nm, k, fn, K, nm, k))
            w("PROCEDURE %sJ%d (a: LONGINT): LONGINT = BEGIN RETURN %s (%s, a) END %sJ%d;" % (nm, k, fn, K, nm, k))
            w("PROCEDURE %sX%d (a: LONGINT): LONGINT = BEGIN RETURN %s (a + gZ, %s) END %sX%d;" % (nm, k, fn, K, nm, k))
        w()
    w("PROCEDURE AbsP (a: LONGINT): LONGINT = BEGIN RETURN ABS (a) END AbsP;")
    w("PROCEDURE AbsG (): LONGINT = BEGIN RETURN ABS (gA) END AbsG;")
    w("PROCEDURE AbsR (p: PR): LONGINT = BEGIN RETURN ABS (p.x) END AbsR;")
    w("PROCEDURE AbsX (a: LONGINT): LONGINT = BEGIN RETURN ABS (a + gZ) END AbsX;")
    w()

def misc_groups():
    # FOR loops
    starts = [(1 << 31) - 2, (1 << 32) - 2, -(1 << 31) - 2, -2, -(1 << 32) - 2,
              (1 << 62) - 1, -(1 << 62), 0x7FFFFFFF7FFFFFFE, (1 << 32) + (1 << 31) - 2,
              -(1 << 63) + 2 + 3]
    body = []
    fid = form("Up")
    for t in starts:
        x = lit_e(t)
        body.append("    IF Up (%s, %s + 3L) # 4 THEN Bad (%d, 0, 0, 0) END;" % (x, x, fid))
        body.append("    IF Up (%s + 3L, %s) # 0 THEN Bad (%d, 0, 1, 0) END;" % (x, x, fid))
        body.append("    IF Up (%s, %s) # 1 THEN Bad (%d, 0, 2, 0) END;" % (x, x, fid))
    fid = form("Down")
    for t in starts:
        x = lit_e(t)
        body.append("    IF Down (%s + 3L, %s) # 4 THEN Bad (%d, 0, 0, 0) END;" % (x, x, fid))
        body.append("    IF Down (%s, %s + 3L) # 0 THEN Bad (%d, 0, 1, 0) END;" % (x, x, fid))
    addg("FOR over LONGINT around the word boundaries, up and down", body)

    # range checks
    def rng(nm, lo, hi):
        vals = set(PAT)
        for b in (lo, hi):
            for d in (-1, 0, 1): vals.add(b + d)
        vals = sorted(v for v in vals if -(1 << 63) <= v <= (1 << 63) - 1)
        fid = form("As" + nm)
        body = []
        for idx, v in enumerate(vals):
            want = 0 if lo <= v <= hi else 1
            body.append("    IF As%s (%s) # %d THEN Bad (%d, %d, 0, 0) END;" % (nm, lit_e(v), want, fid, idx))
        return body
    addg("range check, assignment to a subrange: lower and upper",
         rng("Pos", 0, 5000000000))
    addg("range check, one-sided subranges and a negative one",
         rng("Lo1", -(1 << 32), (1 << 63) - 1) +
         rng("Hi1", -(1 << 63), (1 << 32) - 1) +
         rng("Neg", -5000000000, -1))
    fid = form("IncTop"); f2 = form("DecBot"); f3 = form("IncBig")
    addg("INC and DEC of a subrange variable across the bounds",
         ["    IF IncTop () # 10 THEN Bad (%d, 0, 0, 0) END;" % fid,
          "    IF DecBot () # 10 THEN Bad (%d, 0, 0, 0) END;" % f2,
          "    IF IncBig () # 10 THEN Bad (%d, 0, 0, 0) END;" % f3])
    # max / min, variable forms
    def mm(nm, fn):
        body = []
        pick = "MAX (i, j)" if nm == "Max" else "MIN (i, j)"
        for suffix, call, setup in (
                ("P", "%sP (sv[i], sv[j])" % nm, ""),
                ("G", "%sG ()" % nm, gsetS),
                ("R", "%sR (pr)" % nm, rsetS),
                ("RM", "%sRM (sv[i])" % nm, mrS),
                ("MR", "%sMR (sv[i])" % nm, mrS),
                ("PG", "%sPG (sv[i])" % nm, mrS),
                ("GP", "%sGP (sv[i])" % nm, mrS)):
            fid = form(nm + suffix)
            body += ["    FOR i := 0 TO N - 1 DO FOR j := 0 TO N - 1 DO",
                     "      %s" % setup if setup else None,
                     "      IF %s # sv[%s] THEN Bad (%d, i, j, 0) END;" % (call, pick, fid),
                     "    END END;"]
        return [l for l in body if l]
    addg("MAX on LONGINT, operands in every combination", mm("Max", "MAX"))
    addg("MIN on LONGINT, operands in every combination", mm("Min", "MIN"))
    def mmi(nm):
        body = []
        for k in range(N):
            for pre in ("I", "J", "X"):
                fid = form("%s%s%d" % (nm, pre, k))
                pick = "MAX (i, %d)" % k if nm == "Max" else "MIN (i, %d)" % k
                body += ["    FOR i := 0 TO N - 1 DO",
                         "      IF %s%s%d (sv[i]) # sv[%s] THEN Bad (%d, i, %d, 0) END;" % (nm, pre, k, pick, fid, k),
                         "    END;"]
        return body
    addg("MAX and MIN against an immediate, both sides and a register", mmi("Max") + mmi("Min"))
    body = []
    for suffix, call, setup in (("P", "AbsP (sv[i])", ""), ("G", "AbsG ()", "gA := sv[i];"),
                                ("R", "AbsR (pr)", "rec.x := sv[i];"), ("X", "AbsX (sv[i])", "")):
        fid = form("Abs" + suffix)
        body += ["    FOR i := 1 TO N - 1 DO",
                 "      %s" % setup if setup else None,
                 "      IF %s # av[i] THEN Bad (%d, i, 0, 0) END;" % (call, fid),
                 "    END;"]
    addg("ABS on LONGINT (FIRST excluded: it overflows)", [l for l in body if l])

misc_groups_done = False

# ---- assemble ---------------------------------------------------------------
HEAD = r'''(* ms28: the 64-bit compare sweep.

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

@LEGEND@ *)

UNSAFE MODULE Hello EXPORTS Main;

IMPORT Boot, Long, RT0, RTException;

CONST N = @N@;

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
@INIT@
    gZ := 0L;
    pr := LOOPHOLE (ADR (rec), PR);
  END Init;

'''

def build():
    gen_procs()
    gen_misc_procs()
    misc_groups()
    procs = "\n".join(out)
    gs = []
    for n, (title, body) in enumerate(groups, 1):
        gs.append("PROCEDURE G%d () =" % n)
        gs.append("  (* %s *)" % title)
        gs.append("  BEGIN")
        gs += body
        gs.append("  END G%d;" % n)
        gs.append("")
    init = []
    for i, v in enumerate(SV): init.append("    sv[%d] := %s;" % (i, lit(v)))
    for i, v in enumerate(UV): init.append("    uv[%d] := %s;" % (i, lit(v)))
    for i, v in enumerate(SV):
        a = abs(v) if v != -(1 << 63) else (1 << 63) - 1
        init.append("    av[%d] := %s;" % (i, lit(a)))
    legend = ["   Groups (and the form numbers each one uses; forms.txt names them):"]
    prev = 0
    for n, (title, _) in enumerate(groups, 1):
        legend.append("     T%-2d forms %3d-%-3d %s" % (n, prev + 1, gends[n - 1], title))
        prev = gends[n - 1]
    open("forms.txt", "w").write("".join("%d %s\n" % (i, nm) for i, nm in enumerate(forms, 1)))
    head = HEAD.replace("@N@", str(N)).replace("@INIT@", "\n".join(init)).replace("@LEGEND@", "\n".join(legend))
    tail = ["BEGIN", "  EVAL RTException.SetBackstop (Backstop);", "  Init ();", ""]
    for n in range(1, len(groups) + 1):
        tail.append("  Begin (%d);  G%d ();  Finish ();" % (n, n))
    tail += ["", "  Ch ('D');  Ch ('O');  Ch ('N');  Ch ('E');  Ch ('\\n');", "END Hello."]
    src = head + procs + "\n" + "\n".join(gs) + "\n" + "\n".join(tail) + "\n"
    os.makedirs("src", exist_ok=True)
    open("src/Hello.m3", "w").write(src)
    open("expected.txt", "w").write("".join("T%d:Y\n" % n for n in range(1, len(groups) + 1)) + "DONE\n")
    print("groups", len(groups), "forms", len(forms), "lines", src.count("\n"))

build()
