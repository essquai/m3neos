ms34 -- 32-bit atomics (AtomicInteger) on the m3x86 generator: the first run, and the patches it needed

This directory is the test tier test/src/n0/ms34.  It is ms33 (same Hello.m3, same checker, same oracle and
controls) plus what it took to get Hello.m3 compiled and run for the first time.  Deliver it whole; it replaces ms33.

Result (beta.34 + patches below, built from the C bootstrap in a sandbox; X86 back end, TARGET=i686, -keep)
  Phase 1, the instructions   make check        51 pass, 17 note, 0 FAIL, 0 missing  (of 68 procedures)
  Phase 2, run-time tests     make testlinux    T1..T13 all Y, DONE, exit status 16 -- identical to expected.txt
  Controls                    make ref 68 pass / make selftest 7 planted defects found / make mirror agrees
  results/ has the table (check-table.txt), the per-procedure listing (dis33.txt) and the run output.
  Phase 2 ran as a 32-bit Linux process, not under qemu (none in the sandbox).  make runm3 / testm3 are
  unchanged and still the thing to run on the real boot image.  Not covered: atomicity between cores.

What the 17 NOTEs are: Store, Load and Fence at Relaxed/Release/Acquire order (and the loops that use them) come out
  bracketed by two xchg fences, because m3x86 ignores the order argument.  Correct on x86, slower than needed.
  No FAIL, nothing to fix for correctness; order-aware lowering is a later optimisation.

What had to change to get there (the predictions P1..P4 of ms33 were all about the generator; the first findings
were earlier in the chain)
  1. M3x86.m3 fence asserted u.call # NIL (stale copy from the call-parameter code); store_ordered/load_ordered
     crashed.  Fixed in beta.34 (the assertion is gone).
  2. M3x86 fetch_and_op, Add/Sub: applied oXADD (no immediate form, no register form) to scratch registers and
     never touched the variable: array subscript out of range in Codex86.immOp1.  Patch: a real "lock xadd"
     (new Codex86.lock_xadd), Sub negates the operand, AtomicOpToOp maps Add/Sub to oADD/oSUB for the
     compare-exchange loop used by 8/16-bit and 64-bit.  (P1 as predicted, only it stopped the compiler.)
  3. M3x86 compare_exchange took s1 as a VALUE.  The front end pushes "expected" as an ADDRESS and expects the
     old value written back on failure (WTHREAD's CAS loops rely on it).  Patch: compare_exchange_addr
     (mov eax,[expected]; lock cmpxchg [var],new; mov [expected],eax).  64-bit CompareSwap still has the old
     contract; not tested here.
  4. Front end: CompareSwap, Load and Swap registered CallExpr.NotBoolean as their branch methods, so
     "IF AtomicInteger.CompareSwap (...) THEN" was an ICE ("CallExpr.NotBoolean").  Now PrepNoBranch/NoBranch,
     as IsLockFree does.
  5. Link-time check: nothing exports the compiler-provided AtomicInteger interface.  neocore has the
     instantiation (src/atomic: Atomic.ig, atomic.tmpl) but its m3makefile has include_dir ("atomic") commented
     out ("DISABLE UNTIL I CHECK IN THE COMPILER FRONT-END FIXES").  Until neocore enables it, this tier carries
     its own: src/Atomic.ig (cmp-identical to pkg/neocore/src/atomic/Atomic.ig), src/Integer.i3 (a three-line
     stand-in for neocore's Integer, which would drag in Word), and in src/m3makefile
        generic_interface ("Atomic")
        build_generic_intf ("AtomicInteger", "Atomic", ["Integer"], VISIBLE)
     Only the interface is instantiated; the generic module is not needed to compile or link this tier.

How to run
  cd src && m3neos -DTARGET=i686 -DM3_BACKEND=X86 -keep        (objects land in ../i686 as <Unit>_i.o, <Unit>_m.o)
  cd .. && make check                                           (M3DIR=i686 by default)
  make testlinux                                                (needs a kernel that runs 32-bit ELF)
  make testm3                                                   (qemu, as ms33)
  Expect front-end warnings for every order other than the one the front end says it supports.

Files new or changed against ms33: src/m3makefile, src/Integer.i3, src/Atomic.ig, linux_boot.s, Makefile
  (object names, M3DIR, runlinux/testlinux), results/, this README.  Hello.m3, check33.sh, gen33.sh, ref/ and
  expected.txt are byte for byte ms33.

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
