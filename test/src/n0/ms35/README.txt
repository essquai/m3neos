ms35 -- one atomics test, any back end: the C back end now implements the atomic operations

This directory is the test tier test/src/n0/ms35.  It is ms34 (same Hello.m3, same checker, same oracle and
controls, same expected.txt, byte for byte) plus a way to pick the back end, and the results of running it on the
C back end after beta34-m3c-atomics.patch.  Deliver it whole; it replaces ms34.

Result (beta.34 + beta34-atomics.patch + beta34-m3c-atomics.patch, built from the C bootstrap in a sandbox,
TARGET=i686, run as a 32-bit Linux process)

  back end   make testlinux (T1..T13 vs expected.txt)   make check (the instructions)
  X86        all Y, DONE, exit 16, identical             51 pass, 17 note, 0 FAIL   (as ms34)
  C          all Y, DONE, exit 16, identical             68 pass,  0 note, 0 FAIL

  The control: the same tier on the C back end WITHOUT the patch builds and runs, and is wrong:
  results/run-output-C-before-patch.txt has T1:Y, T2..T11 N1/N2, T12:Y, T13:Y, DONE.  (The old exchange,
  compare_exchange and fetch_and_op were empty and left the expression stack unbalanced; ordered loads and
  stores were plain accesses; the fence was an empty function.)
  The C objects also: link into boot_m3.elf (make boot_m3.elf; Intel 80386, not booted here, no qemu in the
  sandbox); give the same output when the generated Hello C is recompiled by hand with gcc and with clang 18, at
  -O0 and at -O2 (4 of 4 agree).  Of the 68 procedures the checker judged, C comes out with no NOTE because gcc
  honours the memory order that m3x86 ignores: a useful picture of what m3x86's order-aware lowering should reach.

How to run
  make matrix                      build and run for X86 and then C (BACKENDS="X86 C"); one result line each
  make test35 BACKEND=C            one back end: clean build into ./i686, testlinux, check, summary
  make build BACKEND=C             only the build: cd src && m3neos -DTARGET=i686 -DM3_BACKEND=C -keep
  make testlinux | check           as ms34, on whatever is in ./i686 (M3DIR to point elsewhere)
  make runm3 | testm3              as ms34: the boot image under qemu (X86 or C objects)
  M3NEOS=/path/to/m3neos           which compiler (default: m3neos on PATH)
  Per back end it leaves out-<B>.txt, check-<B>.txt, dis33-<B>.txt; results/ holds the ones from the sandbox run.
  Llvm and Wasm are not in the matrix: they are stand-alone executables here and not built in the sandbox.
  The C back end compiles the generated *.m3.cpp with SYSTEM_CC from etc/i686 (cc -g -m32 -ffreestanding ...).

What the C change is (beta34-m3c-atomics.patch: cmd/m3be/m3C/src/M3C.m3 only, +332 lines)
  The atomic part of cm3 commit 9a74511 (#1624), re-ported onto our M3C.m3 (our identifiers: M3IR, IRType); 5 of
  its 7 hunks applied as they were.  Each atomic operation is a call of an m3_atomic_* macro printed once per
  unit: the __atomic builtins, which take the memory order, for gcc and clang; the _Interlocked intrinsics for
  MSVC.  An operation that produces a value is a statement with its value in a temp, so it runs exactly once.
  compare_exchange follows the front end's contract: s1 is the ADDRESS of "expected", the old value is written
  back to it on failure.  Nothing else of cm3's change is in: no front-end change, no CM3_ATOMICS, no m3core
  makefile, no p418.  The only mention of 128 is an MSVC-only 8-byte SSE2 load (__m128i); no 128-bit float.

What this does NOT show
  Other instances: the tier uses AtomicInteger only (INTEGER = 32 bits on i686, so N=4).  AtomicChar, AtomicBoolean,
  AtomicAddress, AtomicRefany (sub-word and Addr) and AtomicLongint (8 bytes) go through the same macros but are
  not run here.  Hello.m3 is unchanged.  The MSVC branch has not been compiled at all.  Atomicity between cores
  is not covered (one core).  The front end still warns for every order but the one it says it supports; those
  warnings are in the build logs.  The front end still needs the three .mg edits of beta34-atomics.patch
  (CompareSwap, Load, Swap) for "IF AtomicInteger.CompareSwap (...) THEN".  Nothing exports AtomicInteger from
  neocore yet: this tier instantiates its own (src/Atomic.ig, src/Integer.i3, src/m3makefile), as in ms34.

What each file is: as ms34 (gen33.sh, src/Hello.m3, check33.sh, ref/, expected.txt, boot.s ...).  New or changed:
  Makefile (BACKEND, build, test35, matrix, ms35lin), results/ (per back end), this README.
