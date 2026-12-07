ms32 -- the process half of M8 (register 93), name resolution (88), getsockopt/SO_ERROR (89), and the clean-ups 90, 91, 92, 53

This directory is the test tier (test/src/n0/ms32).  The source changes it tests are in the same archive, at their
repository paths (see the list below).

Two halves
  wp1.sh, wp1.c, wp1c.c, stubs.c   C half.  Compiles the REAL shim (unix/WASI/WasixProc.c, WasixNet.c, nsyn) into a
                                   wasm32 test program and runs 14 modes on Wasmer, each in its own process under a
                                   hard kill.  No Modula-3 needed.  Run:
                                     SRC=<m3neos checkout> CLANG=clang SYSROOT=<wasi sysroot> WASMER=wasmer ./wp1.sh
                                   (WASMER_FLAGS=--llvm for the LLVM backend; WP1_NAMES=example.com,dns.google ./wp1.sh resolve
                                   to see real names resolved).  Result: wp1.rep.  Sandbox result: 14 passed, 0 failed on
                                   Cranelift and on --llvm (Wasmer 7.5.0, clang 22.1.0 / wasi-sdk 33).
  src/Main.m3, src/m3makefile      Modula-3 half (NOT built or run in the sandbox that wrote it: there is no cm3 or m3llwasm
                                   there).  Process.Create/Wait, pipes, threads, and a blocking Wait during collections.
                                     build as the other n0 tests, then
                                     wasmer run wasm32/ms32 --volume <this directory>:/w -- /w/wp1c.wasm
                                   (wp1c.wasm is built by wp1.sh).  Success ends with "mainMS32 END".

Changed or new source files (repository paths)
  pkg/neocore/src/unix/WASI/WasixProc.c       new   dup, dup2, waitpid, kill, the spawner thread, m3wx_spawn
  pkg/neocore/src/unix/WASI/WasixProc.i3      new   the Modula-3 view of it
  pkg/neocore/src/unix/WASI/WasixNet.c        88 resolve, 89 getsockopt, 91 the --net error, dup state copy
  pkg/neocore/src/unix/WASI/m3core.h          dup, dup2, waitpid, kill: declarations in place of the ENOSYS stubs; SO_ERROR, SO_TYPE
  pkg/neocore/src/unix/WASI/m3makefile        registers WasixProc (.i3 and .c)
  pkg/neocore/src/thread/WTHREAD/WThread.m3   WaitProcess is real (calls waitpid)
  pkg/neolib/src/os/POSIX/ProcessWasi.m3      new   Process.Create on wasm32 (spawner thread started on first use)
  pkg/neolib/src/os/POSIX/m3makefile          wasm32 uses ProcessWasi, everything else ProcessPosix (x86_64 unchanged)
  pkg/neolib/src/os/POSIX/FilePosix.m3        90 IntermittentRead/Write: an Error from IOWait raises instead of spinning  (shared with x86_64)
  pkg/neocore/src/runtime/common/RTProcess.m3 53 Exit flushes RTIO after the exitors                                         (shared with x86_64)
  etc/wasm32                                  92 assembly sources get assembler flags only

After applying: m3core.h changed, so rebuild neocore completely (-realclean), ship neocore, neolib, neonet, then build ms32 (register 69).

What was measured first: test/src/n0/ms31 (wx31.rep), and in this tier wp1.rep.
