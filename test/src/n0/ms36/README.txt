ms36 -- order-aware lowering in m3x86: the 17 NOTEs are gone, and lock/unlock cost half

This directory is the test tier test/src/n0/ms36.  It is ms35 (same Hello.m3, same checker, same oracle, same
expected.txt, same matrix) plus a cycle benchmark and the results of running it with beta34-m3x86-orders.patch.
Deliver it whole; it replaces ms35.

Result (beta.34 + beta34-atomics.patch + beta34-m3c-atomics.patch + beta34-m3x86-orders.patch, built from the
C bootstrap in a sandbox, TARGET=i686, run as a 32-bit Linux process)

  back end   make testlinux (T1..T13 vs expected.txt)   make check (the instructions)   was (ms35)
  X86        all Y, DONE, exit 16, identical             68 pass, 0 note, 0 FAIL         51 pass, 17 note
  C          all Y, DONE, exit 16, identical             68 pass, 0 note, 0 FAIL         68 pass, 0 note

  m3x86 now meets the table the C back end (gcc) gets.  results/check-table-X86-ms35-before.txt and
  dis33-X86-ms35-before.txt are the old X86 table and listing, for comparison.

What the patch changes (cmd/m3be/m3x86/src/M3x86.m3 only, 3 procedures)
  x86 is TSO: a load is not reordered with later loads or stores, a store not with earlier loads or stores; only
  an earlier store can pass a later load.  So:
    store_ordered   Relaxed, Release: one mov.  Sequential (and the non-C11 Acquire, AcquireRelease): one xchg
                    with memory (a full barrier, one locked operation); a byte store uses ECX, EDX or EBX.
    load_ordered    every order: one mov (a seq_cst load needs nothing when every seq_cst store is an xchg or
                    fenced, as here and as gcc does).
    fence           Sequential: one xchg on the per-procedure stack temp, as before.  Relaxed, Release, Acquire,
                    AcquireRelease: no instruction.
  Before, every ordered load and store was bracketed by two such xchg fences whatever its order.  exchange,
  compare_exchange and fetch_and_op are locked instructions at every order and are unchanged.  The 64-bit store
  and load are cmpxchg8b loops at every order and are unchanged.

Cost (make bench; results/bench.txt; cycles per call, TSC, a VM, indicative)
                          m3x86 ms35   m3x86 ms36   C back end
  Lock+Unlock pair           58.1         28.4         25.8
  Unlock (release store)     35.9          4.2          4.1
  Acquire load               30.7          4.6          3.7
  Relaxed or release store   ~37           4.1          3.7
  Seq_cst store              36.8         17.9         18.3     (one xchg; same as C)
  Relaxed fence              18.6          5.1          3.8
  Seq_cst fence              17.8         17.8         18.6
  The pair was about 3 locked operations beyond the necessary one; it is now the one lock cmpxchg and a mov.

How to run: as ms35 (make matrix | test36 BACKEND=X86|C | build | check | testlinux | runm3 | testm3), plus
  make bench                       time the lock/unlock, store, load and fence shapes of the objects in ./i686
  (bench/driver.c is freestanding C; the Hello__ procedures are made global with objcopy because m3x86 leaves
  some of them local.)

Checked outside the tier, by hand: a byte-sized seq_cst store (AtomicChar, AtomicBoolean: Store with
  Order.Sequential) compiles to "xchg BYTE PTR [esi], bl", stores the byte and leaves its neighbours alone;
  Release stores of a byte are a plain mov.  Hello.m3 does not exercise this, so the tier does not guard it.

What this does NOT show
  Other instances and 64-bit as in ms35.  Atomicity between cores: still one core, so the seq_cst cases are
  judged by the instructions (the checker's rule: a seq_cst store ends in a full barrier), not by an observed
  store-load reordering; that needs two cores (-smp 2, once a second core runs).
  Ordering against plain data: m3x86 emits operations in program order, so nothing is moved across a fence or an
  ordered access at run time; a plain load still pending on the expression stack (inside an expression, with the
  atomic call as a sub-expression) is not forced out by them, as before.  Atomics order the accesses a program
  makes to atomics and publishes with them; they do not make a data race well defined.
  The C objects still compile as in ms35; qemu is not in the sandbox (the boot image links).

Files new or changed against ms35: Makefile (bench, test36, ms36lin), bench/driver.c, results/, this README.
Everything else is byte for byte ms35.
