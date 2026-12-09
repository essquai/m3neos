#!/bin/sh
# check33.sh - judge the instructions the code generator emitted for the ms33 atomics, procedure
# by procedure.  It reads a disassembly; it runs nothing.
#
#   usage: ./check33.sh [-p PREFIX] [-l LISTING] OBJECT...
#     PREFIX   symbol prefix of the procedures of module Hello (default Hello__, so that
#              Hello__StRlx is the procedure StRlx).  If no symbol has the prefix, the
#              function symbols that were found are printed and the exit status is 2.
#     LISTING  where the full per-procedure listing goes (default dis33.txt)
#     OBJECT   the object file(s): for m3x86, Hello.mo from the kept intermediate files
#   env: OBJDUMP (default objdump)
#
# Verdicts
#   PASS  correct for x86.
#   NOTE  correct, but conservative or roundabout: a barrier x86 does not need, a lock cmpxchg
#         loop where a lock xadd would do.  Counted and listed, never fatal.
#   FAIL  wrong: a read-modify-write without lock, no full barrier after a seq_cst store,
#         undecodable bytes or a "ret imm" in the middle of a body, a "lock" prefix without a
#         memory operand, an operation missing.
#   MISS  an expected procedure is not in the object.
# Exit status: 0 when there is no FAIL and no MISS, 1 otherwise, 2 when nothing matched.
#
# The rules are x86 (TSO): loads and stores are ordered except store->load, so a plain mov is a
# correct relaxed/release store and acquire load, a seq_cst store needs a full barrier after
# it (xchg with memory, or mov then mfence or a lock-prefixed instruction), and every
# read-modify-write is lock-prefixed (xchg with memory is implicitly locked).
PFX=Hello__
LISTING=dis33.txt
while [ $# -gt 0 ]; do
  case $1 in
    -p) PFX=$2; shift 2;;
    -l) LISTING=$2; shift 2;;
    --) shift; break;;
    -*) echo "unknown option $1" >&2; exit 2;;
    *) break;;
  esac
done
[ $# -ge 1 ] || { sed -n '2,22p' "$0" >&2; exit 2; }
OBJDUMP=${OBJDUMP:-objdump}
for f in "$@"; do [ -f "$f" ] || { echo "no such object: $f" >&2; exit 2; }; done

for f in "$@"; do
  "$OBJDUMP" -dr -M intel --no-show-raw-insn "$f" || exit 2
done | awk -v PFX="$PFX" -v LISTING="$LISTING" '
function isMem(s) { return (s ~ /\[|ds:|cs:|es:|ss:|fs:|gs:/) }
function add(name,   i) { want[++nwant] = name }
function build(   o, i, p, a, n, f, s) {
  n = split("Rlx Rel Seq", a, " "); for (i = 1; i <= n; i++) add("St" a[i])
  n = split("Rlx Acq Seq", a, " "); for (i = 1; i <= n; i++) add("Ld" a[i])
  n = split("Rlx Rel Acq AcR Seq", a, " "); for (i = 1; i <= n; i++) add("Sw" a[i])
  n = split("SeqSeq AcRAcq AcqRlx RelRlx RlxRlx", a, " "); for (i = 1; i <= n; i++) add("Cs" a[i])
  n = split("Rlx AcR Seq", a, " ")
  for (i = 1; i <= n; i++) { add("Fi" a[i]); add("Fd" a[i]); add("Fo" a[i]); add("Fa" a[i]); add("Fx" a[i]) }
  n = split("Rlx Rel Acq AcR Seq", a, " "); for (i = 1; i <= n; i++) add("Fn" a[i])
  add("FiN"); add("FdN")
  n = split("Gl Lc Pm Fd Ix Pt", a, " ")
  for (i = 1; i <= n; i++) { add("Fi" a[i]); add("Cs" a[i]); add("St" a[i]); add("Ld" a[i]) }
  add("MpProd"); add("MpCons"); add("SpinAcq"); add("TryLock"); add("Lock"); add("Unlock")
}
BEGIN { build(); cur = ""; pend = "" }
/^[0-9a-f]+ <.*>:$/ {
  s = $0; sub(/^[0-9a-f]+ </, "", s); sub(/>:$/, "", s)
  allsym[++nall] = s
  if (index(s, PFX) == 1) { cur = substr(s, length(PFX) + 1); found[cur] = 1; nins[cur] = 0 } else cur = ""
  pend = ""
  next
}
/R_386_/ {
  if (cur != "" && nins[cur] > 0) { n = split($0, t, " "); ins[cur, nins[cur]] = ins[cur, nins[cur]] "  ;" t[n] }
  next
}
/^ *[0-9a-f]+:\t/ {
  if (cur == "") next
  s = $0; sub(/^ *[0-9a-f]+:\t/, "", s); gsub(/[ \t]+/, " ", s); sub(/ $/, "", s); s = tolower(s)
  if (s == "lock" || s == "repz" || s == "repnz" || s == "rep") { pend = pend s " "; next }
  s = pend s; pend = ""
  nins[cur]++; ins[cur, nins[cur]] = s
  next
}
function analyse(name,   n, i, s, lockp, m, rest, op1, op2, k, a) {
  # per-instruction facts, then the counters the rules use
  n = nins[name]
  nstore = 0; nload = 0; nxchg = 0; nlockrmw = 0; nmfence = 0; nxadd = 0; ncmpx = 0; nbar = 0
  nbad = 0; nlockbad = 0; nplainrmw = 0; nxaddbad = 0; njmp = 0; hasor = 0; hasand = 0; hasxor = 0
  firstStore = 0; lastStore = 0; firstImm2a = 0; mn = ""
  for (i = 1; i <= n; i++) {
    s = ins[name, i]; sub(/ *;.*$/, "", s)
    lockp = 0
    while (substr(s, 1, 5) == "lock ") { lockp = 1; s = substr(s, 6) }
    while (substr(s, 1, 4) == "rep " || substr(s, 1, 6) == "repnz " || substr(s, 1, 5) == "repz ") sub(/^[a-z]+ /, "", s)
    k = index(s, " ")
    if (k == 0) { m = s; rest = "" } else { m = substr(s, 1, k - 1); rest = substr(s, k + 1) }
    k = index(rest, ","); if (k == 0) { op1 = rest; op2 = "" } else { op1 = substr(rest, 1, k - 1); op2 = substr(rest, k + 1) }
    mn = mn (lockp ? "lock:" : "") m " "
    if (m == "(bad)" || m == "ud2" || m == ".byte") nbad++
    if (m == "ret" && op1 != "" && i < n) nbad++
    if (substr(m, 1, 1) == "j") njmp++
    if (lockp && !isMem(op1)) nlockbad++
    if (m == "mov" && isMem(op1)) { nstore++; if (!firstStore) firstStore = i; lastStore = i }
    if (m == "mov" && isMem(op2) && !isMem(op1)) nload++
    if (m == "mov" && index(op2, "0x2a") && !firstImm2a) firstImm2a = i
    if (m == "xchg" && (isMem(op1) || isMem(op2))) { nxchg++; nbar++; if (!firstStore) firstStore = i; lastStore = i }
    if (lockp && isMem(op1)) { nlockrmw++; nbar++ }
    if (m == "mfence") { nmfence++; nbar++ }
    if (m == "xadd") { if (lockp && isMem(op1)) nxadd++; else nxaddbad++ }
    if (m == "cmpxchg" && lockp && isMem(op1)) ncmpx++
    if (!lockp && isMem(op1) && (m == "add" || m == "sub" || m == "inc" || m == "dec" || m == "or" || m == "and" || m == "xor" || m == "neg" || m == "not")) nplainrmw++
    if (m == "or") hasor = 1
    if (m == "and") hasand = 1
    if (m == "xor") hasxor = 1
  }
  # a lock-prefixed instruction counts as the operation itself, not as an extra barrier
  extra = nbar
}
function verdict(name,   c, rest, ord, ord2, full, st, msg, a, b) {
  analyse(name)
  st = "PASS"; msg = ""
  c = substr(name, 1, 2); rest = substr(name, 3)
  full = 0
  ord = rest
  if (rest == "Seq" || rest == "N" || rest ~ /^(Gl|Lc|Pm|Fd|Ix|Pt)$/) full = 1
  if (c == "Cs" && length(rest) == 6) { ord = substr(rest, 1, 3); if (ord == "Seq") full = 1; ord2 = substr(rest, 4, 3) }
  if (name == "FdN" || name == "FiN") full = 1

  if (nbad > 0)     { st = "FAIL"; msg = "undecodable bytes or a ret with operand inside the body" }
  else if (nlockbad > 0) { st = "FAIL"; msg = "lock prefix without a memory operand" }
  else if (name == "MpProd") {
    if (nstore + nxchg == 0) { st = "FAIL"; msg = "no stores" }
    else if (!firstImm2a) { st = "FAIL"; msg = "the data store (0x2a) is missing" }
    else if (firstImm2a >= lastStore) { st = "FAIL"; msg = "data store is not before the release store" }
    else msg = "data store precedes release store"
  }
  else if (name == "MpCons") { if (nload == 0) { st = "FAIL"; msg = "no load" } else if (nbar) { st = "NOTE"; msg = nbar " barrier(s) around an acquire load" } }
  else if (name == "SpinAcq") {
    if (nload == 0 || njmp == 0) { st = "FAIL"; msg = "no load or no loop" }
    else if (nbar) { st = "NOTE"; msg = nbar " barrier(s) inside the spin loop" }
  }
  else if (name == "TryLock" || name == "Lock") {
    if (ncmpx == 0) { st = "FAIL"; msg = "no lock cmpxchg" }
    else if (name == "Lock" && njmp == 0) { st = "FAIL"; msg = "no loop" }
  }
  else if (name == "Unlock") { if (nstore + nxchg + nplainrmw < 2) { st = "FAIL"; msg = "needs the data update and the release store" } }
  else if (c == "St") {
    if (nstore + nxchg == 0) { st = "FAIL"; msg = "no store" }
    else if (full) {
      if (nxchg == 0 && nmfence == 0 && nlockrmw == 0) { st = "FAIL"; msg = "seq_cst store with no full barrier" }
      else msg = (nxchg ? "xchg store" : "mov + barrier")
    }
    else if (nbar) { st = "NOTE"; msg = nbar " barrier(s) on a " ord " store (x86 needs none)" }
  }
  else if (c == "Ld") {
    if (nload == 0) { st = "FAIL"; msg = "no load" }
    else if (nbar) { st = "NOTE"; msg = nbar " barrier(s) on a load (x86 needs none)" }
  }
  else if (c == "Sw") {
    if (nxchg == 0 && ncmpx == 0) { st = "FAIL"; msg = "no xchg with memory and no lock cmpxchg" }
    else if (nbar > 1) { st = "NOTE"; msg = (nbar - 1) " extra barrier(s)" }
  }
  else if (c == "Cs") {
    if (ncmpx == 0) { st = "FAIL"; msg = "no lock cmpxchg" }
    else if (nbar > 1) { st = "NOTE"; msg = (nbar - 1) " extra barrier(s)" }
  }
  else if (c == "Fi" || c == "Fd") {
    if (nxaddbad > 0) { st = "FAIL"; msg = "xadd without lock or without a memory operand" }
    else if (nplainrmw > 0) { st = "FAIL"; msg = "read-modify-write on memory without lock" }
    else if (nxadd > 0) msg = "lock xadd"
    else if (ncmpx > 0) { st = "NOTE"; msg = "lock cmpxchg loop (correct; lock xadd is one instruction)" }
    else { st = "FAIL"; msg = "neither lock xadd nor lock cmpxchg: not atomic" }
    if (st != "FAIL" && nbar > 1 + (nxadd == 0 && ncmpx > 0 ? 1 : 0)) { if (st == "PASS") st = "NOTE"; msg = msg "; " (nbar - 1) " extra barrier(s)" }
  }
  else if (c == "Fo" || c == "Fa" || c == "Fx") {
    if (nplainrmw > 0) { st = "FAIL"; msg = "read-modify-write on memory without lock" }
    else if (ncmpx == 0) { st = "FAIL"; msg = "no lock cmpxchg loop (the old value is needed)" }
    else if ((c == "Fo" && !hasor) || (c == "Fa" && !hasand) || (c == "Fx" && !hasxor)) { st = "FAIL"; msg = "the logical operation is missing" }
    else msg = "lock cmpxchg loop"
  }
  else if (c == "Fn") {
    if (full) { if (nbar == 0) { st = "FAIL"; msg = "seq_cst fence emits no full barrier" } else msg = "full barrier" }
    else if (nbar) { st = "NOTE"; msg = "barrier for a " ord " fence (x86 needs none)" }
  }
  vst = st; vmsg = msg; vbar = nbar
}
END {
  if (nall == 0) { print "no symbols at all: is this an object file?"; exit 2 }
  nf = 0; for (k in found) nf++
  if (nf == 0) {
    print "no symbol starts with the prefix \"" PFX "\"; the symbols found were:"
    for (i = 1; i <= nall; i++) print "  " allsym[i]
    print "rerun with -p <prefix>  (make: PFX=<prefix>)"; exit 2
  }
  npass = nnote = nfail = nmiss = 0
  nstat = 0
  printf "" > LISTING
  print "ms33 atomics: " PFX "*   (listing: " LISTING ")"
  printf "%-5s %-10s %-5s %s\n", "", "procedure", "bar", "instructions / finding"
  for (w = 1; w <= nwant; w++) {
    name = want[w]
    if (!(name in found)) { nmiss++; printf "%-5s %-10s\n", "MISS", name; print "== " name "  MISSING" >> LISTING; continue }
    verdict(name)
    if (vst == "PASS") npass++; else if (vst == "NOTE") nnote++; else nfail++
    short = mn; if (length(short) > 66) short = substr(short, 1, 63) "..."
    printf "%-5s %-10s %-5d %s\n", vst, name, vbar, (vmsg != "" ? vmsg : short)
    if (vst != "PASS" && vmsg != "") printf "%-5s %-10s %-5s   %s\n", "", "", "", short
    print "== " name "  " vst "  " vmsg >> LISTING
    for (i = 1; i <= nins[name]; i++) print "     " ins[name, i] >> LISTING
  }
  # procedures in the object that this script has no rule for
  for (k in found) { seen = 0; for (w = 1; w <= nwant; w++) if (want[w] == k) seen = 1; if (!seen) extra_ = extra_ " " k }
  print ""
  print "SUMMARY: " npass " pass, " nnote " note, " nfail " FAIL, " nmiss " missing   (of " nwant " procedures)"
  if (extra_ != "") print "not judged (no rule):" extra_
  exit (nfail + nmiss > 0 ? 1 : 0)
}
'
