ms33 -- 32-bit atomics (AtomicInteger) on the m3x86 generator: what instructions does it emit, and are they right?

This directory is the test tier (test/src/n0/ms33).  It tests the compiler as it stands; no source change is
in it.  It is the first step of "get AtomicInteger working", which is the step before nsyn.c and nthr.c
(WTHREAD) can become Modula-3.

The question
  The front end (cmd/m3fe/src/builtinAtomic) and the IR have atomic operations, and m3x86 has a handler for each,
  but nothing has ever run them on i686: the only test, p226, checks that they compile.  A reading of the source
  (claude/hermes-atomics.md in the Hermes project) found three suspects.  This tier turns them into
  measurements.  Predictions, to be confirmed or refuted by "make check":
    P1  FetchInc and FetchDec (every order, every form) FAIL.  The Add/Sub path of fetch_and_op looks as if it
        applies the XADD opcode to scratch registers and never touches the atomic variable; the XADD row of the
        opcode table has no register form and no 0x0F escape, so it would come out as byte C2, which is
        "ret imm16".  The checker flags exactly that ("ret with operand inside the body", "xadd without lock
        or without a memory operand", "read-modify-write without lock").
    P2  Store, Load and Fence at every order get NOTEs, not FAILs: the order argument is ignored, so every
        ordered load and store is bracketed by xchg fences (bar=2 in the table).  Correct, slow in a spin loop.
    P3  Swap, CompareSwap, FetchOr, FetchAnd and FetchXor PASS (xchg / lock cmpxchg, which are encoded).
    P4  Some address form (a local variable, a VAR parameter, an array element) trips one of the "bug" and
        "is this needed" markers or the assertion that the address operand is in a register.  That would be a
        compiler assertion, not a table line, and the module name and line are the finding.

Two phases.  The instructions first; QEMU only after they look right.

Phase 1: the instructions (nothing is run)
  1. Build src/ as the other n0 tiers are built: library "hello", TARGET=i686, M3_BACKEND=X86, and -keep so that
     the unit objects stay on disk (Boot.io Main.io RTHooks.io RTHooks.mo Hello.mo).  Expect front-end warnings:
     it warns for every order other than the one it says it supports (Store and Load: Relaxed; the other
     operations: Sequential) and for every use of the default order of Store and Load.  The warnings are
     expected and the order is still passed to the code generator.  A compile ERROR is a finding too; send it.
  2. make check M3DIR=<directory with the kept objects>        (default M3DIR=src/i686)
     This runs objdump on Hello.mo and prints PASS / NOTE / FAIL / MISS for each of 68 procedures, and writes
     the full per-procedure listing to dis33.txt.  If no symbol has the prefix Hello__ it prints the symbols
     it found; give the right one with PFX=<prefix>.
  Send back: the table, dis33.txt, and any compiler message.

Phase 2: the boot image (single core)
  make runm3  M3DIR=...        boots boot_m3.elf under qemu-system-i386, output on the terminal
  make testm3 M3DIR=...        the same, and diffs the serial output with expected.txt
  Each of T1..T13 prints "Tn:Y", or "Tn:Nk" where k is the first sub-check that failed; then "DONE".
  Image layout and link order are as in ms24/ms30: boot.s, shim.s (calls Hello_M3), ex.s, builtin.s, then the
  unit objects.  Nothing allocates, so the RTHooks stubs must never fire ("RTH#nn" would be the sign).
  This proves encodings and semantics on one core.  It does NOT prove atomicity between cores; that needs
  -smp 2 and a second core running, a later tier.

What each file is
  gen33.sh          writes src/Hello.m3 and ref/ref33.c.  The procedure names are the contract with check33.sh.
                    Edit the script, not the generated files.  POSIX sh only.
  src/Hello.m3      68 small procedures (operation x order, operation x address form, lock shapes) for the
                    disassembly, and 13 self-checking run-time tests over them.  Generated.
  check33.sh        the judge.  Reads objdump -dr -M intel, applies x86 rules per procedure (see its header),
                    runs nothing.  POSIX sh and awk.
  Makefile          check, runm3, testm3, and the controls below.
  expected.txt      the serial output of a clean run.
  ref/ref33.c       the same 68 procedures in C with the __atomic builtins, same names.  Built for i686 by the
                    host C compiler (make ref) it is the ORACLE: the rules were calibrated on it, it passes
                    with 68 pass, 0 FAIL.  Nothing in it is run.
  ref/bad33.s       seven deliberately wrong procedures (no barrier, xadd on registers, ret imm in the body,
                    lock on a register, wrong store order ...).  make selftest requires that the checker finds
                    exactly those seven.
  ref/mirror33.c    the run-time tests T1..T13 in C over the twin procedures, run natively (make mirror); it
                    tests the tests (the values they expect), not m3x86.

Controls (all run in the sandbox that wrote this, on x86_64, binutils, gcc)
  make ref        68 pass, 0 note, 0 FAIL, 0 missing  (gcc -m32 -O1 -march=i686 output through the same check)
  make selftest   the 7 planted defects are all found
  make mirror     the run-time tests agree with expected.txt (also at -O0 -O2 -O3; a planted wrong expectation
                  is caught)
  The boot image links with a stub Hello_M3 (ELF 32-bit, Intel 80386).
  NOT done in the sandbox: src/Hello.m3 was never compiled (there is no m3neos compiler there), and nothing was
  booted (there is no qemu there).  The Modula-3 is written to the constructs of ms24 and the signatures of the builtin interface (cmd/m3fe/src/builtinAtomic).  Things to look at first if it does not
  compile: the qualified enumeration constants (AtomicInteger.Order.Release), "a.rep" on a builtin record
  type, LOOPHOLE (ADR (A2), UNTRACED REF AtomicInteger.T), and "VAR e := AtomicInteger.Load (...)" passed as a
  VAR argument.

The LLVM control
  The same Hello.m3 through the Llvm back end (TARGET=i686, llc) gives a second opinion on the same source:
  point M3DIR at that build and set PFX if the symbol names differ.  Optional.

Where the files came from (cmp-verified against m3neos HEAD 00ddd6d)
  boot.s linker.ld builtin.s ex.s                 n0/ms30, byte for byte
  shim.s                                          n0/ms24, byte for byte
  src/Boot.i3 Main.i3 RTHooks.i3 RTHooks.m3       n0/ms24, byte for byte
  src/m3makefile                                  n0/ms24, byte for byte (interface Boot, Main; module RTHooks;
                                                  implementation Hello; Library "hello")
  Everything else is new in this tier.

Why the rules are what they are (x86, total store order)
  The only reordering x86 allows is a load passing an older store to a different location.  So: a plain mov is a correct relaxed or release store and a correct acquire load; a seq_cst
  store needs a full barrier after it (xchg with memory, or mov then mfence or a lock-prefixed instruction);
  a fence needs an instruction only for seq_cst; every read-modify-write is lock-prefixed (xchg with a memory
  operand is implicitly locked).  mfence needs SSE2 and the target baseline is Pentium Pro, so a barrier
  there is xchg or "lock or [esp],0".  Compiler reordering is not visible in a table; the message-passing
  shapes (MpProd, Unlock) are checked for the order of their stores, and the listing is there to be read.

Not covered (yet)
  64-bit and sub-word atomics; atomicity between cores; the order-aware lowering (an optimisation); anything
  but AtomicInteger.
