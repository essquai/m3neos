# m3neos proof point: runtime-layer inventory

Taken from the ms30b directory (the reference point for the packed-record tests)
and from `pkg/neocore/src` in the scratch clone.  "Verified" means I compared or
read it for this inventory; "inferred" means I read it but did not build or run
anything to confirm it.  The runtime layer has not changed since ms27f; ms28 to
ms30b changed only `src/Hello.m3` and the test files that go with it.

The image is made of five layers.  Everything above the compiled test unit is the
runtime layer.

    1. boot.s, linker.ld            entry, stack, serial, exit          (assembler, rig)
    2. ex.s, builtin.s              what the m3x86 code generator calls (assembler, rig)
    3. shim.s                       stand-in for the generated program startup
    4. Modula-3 runtime units       copied, stand-in, or rig-written
    5. Hello.m3 and test units      the test itself

---------------------------------------------------------------------------------

## 1. Assembler, all written for the rig

| File | Supplies | Real counterpart |
|---|---|---|
| `boot.s` | `_start` (multiboot header, 16 KB stack, `cli`/`cld`, `serial_init`, `kmain`, exit 0x10), `putc`, `outb`, `inb`, `exit` (QEMU isa-debug-exit, status 33 is clean) | a real boot stage; `putc`/`outb`/`inb` become a console and port-I/O interface |
| `linker.ld` | load at 1 MB; `.multiboot`, `.text`, `.rodata`, `.data`, `.bss`; discards `.note`, `.comment`, `.eh_frame` | the kernel linker script |
| `ex.s` | `_setjmp`/`setjmp`, `Csetjmp__m3_longjmp`, `__chkstk` (the generator's alloca), `m3_jmpbuf_size` (24) | `Csupport`/libc setjmp; the jmp_buf layout is ours (6 words) |
| `builtin.s` | set ops (`set_union`, `set_intersection`, `set_sym_difference`, `set_difference`, `set_le/lt/ge/gt`, `set_range`), `memcmp`, `memcpy`, `memmove`, `memset`, `_allmul`, `m3_div64`, `m3_mod64`, `_aulldiv`, `_aullrem`, `m3_rotate_left64`, `m3_rotate_right64`, `m3_rotate64` | `Csupport/hand.c`, `libgcc.c`, `old_divmod.c` (reference for the semantics only); `RTMiscC.c` for Copy/Zero |
| `shim.s` | `kmain`: calls `RTLinker__AddUnit` on every binder in a hand-written table, `Hello_M3` last | the generated program startup (`main` that calls `RTLinker.InitRuntime`, `AddUnit` per unit, `RunMainBody`) |

Verified facts about the table in `shim.s`: it lists 42 units (every `_I3` and `_M3`
of the image except `Main_I3` and `Hello_M3`).  It must be edited by hand whenever
a unit is added, and it is matched by hand to the `M3OBJS` list in `llvm.mk`.

Not provided at all (so nothing in the image depends on them): GDT/IDT, interrupts
(they are off), paging, a heap, a timer, a keyboard, a second thread, signals, a
command line or environment, a file system, an FPU initialisation beyond the
reset state.  The floating-point tests passed on the reset x87 state (extended
precision control word); no code sets it.

---------------------------------------------------------------------------------

## 2. Modula-3 units: origin and status

### 2a. Copied from neocore, byte for byte (verified with `cmp`)

| Unit(s) | neocore home |
|---|---|
| `RT0.i3` | `runtime/common` |
| `RTException.i3/.m3`, `RuntimeError.i3/.m3`, `Compiler.m3`, `RTHooks.i3` | `runtime/common` |
| `Compiler.i3` | generated from `runtime/common/Compiler.tmpl` (OS_TYPE=POSIX, TARGET_ENDIAN=LITTLE) |
| `RTExFrame.m3` | `runtime/ex_frame` |
| `Csetjmp.i3`, `Ctypes.i3` | `C/Common` |
| `BasicCtypes.i3` | `C/32BITS` |
| `Word.i3/.m3`, `Long.i3/.m3`, `GenWord.ig/.mg`, `WordRep.i3`, `LongRep.i3` | `word` |

Note for dispersal: the earlier manifests call `Word`/`Long`/`GenWord` "the test
rig's copies".  They are identical to `pkg/neocore/src/word`, so nothing in the
rig differs from the real units there.

### 2b. Mixed: real text inside a stub

`RTHooks.m3` (193 lines; neocore's is 136).  The interface is neocore's, unchanged.
- Real, copied from neocore: `Raise`, `ResumeRaise`, `ReportFault`, `AssertFailed`.
- Real, taken from `WThread` over the `RTThread` stand-in: `PushEFrame`, `PopEFrame`.
- Final: `NoOp`.
- Stubs that print `RTH#nn` and exit QEMU with status 1 (nn is the number):

| nn | hook | nn | hook |
|---|---|---|---|
| 1 | CheckIsType | 14 | Allocate |
| 2 | ScanTypecase | 15 | AllocateTracedObj |
| 7 | Concat | 16 | AllocateTracedRef |
| 8 | MultiCat | 17 | AllocateOpenArray |
| 9 | TextLitInfo | 18 | AllocateUntracedObj |
| 10 | TextLitGetChar | 19 | AllocateUntracedRef |
| 11 | TextLitGetWideChar | 20 | AllocateUntracedOpenArray |
| 12 | TextLitGetChars | 21 | DisposeUntracedRef |
| 13 | TextLitGetWideChars | 22 | DisposeUntracedObj |
| 23 | CheckLoadTracedRef | 24 | CheckStoreTraced |
| 28 | DebugMsg | | |

So the image cannot yet do: `NEW` of anything (traced or untraced), TEXT literals
or concatenation, `TYPECASE`, `ISTYPE`/`NARROW` on objects, traced-reference
checks, or `<*DEBUG*>` messages.  No test so far has used any of them.

### 2c. Stand-ins, each only the subset of the real interface that the copied units name

| Stand-in | What it does | Real unit and what it needs |
|---|---|---|
| `RTThread` | one global handler-chain pointer (`Get`/`SetCurrentHandlers`) | `RTThread.i3` in `runtime/common` (interface only; implementation is under `thread/`, with `FloatMode`, `RTHeapRep` and the thread package behind it) |
| `RTIO` | no-ops | `RTIO.m3`: imports `RT0`, `RTOS`, `Text`, `Word`; plus `RTIOc.c` |
| `RTOS` | `LockHeap`/`UnlockHeap` no-ops | `runtime/POSIX/RTOS.m3`: imports `Unix`, `Uuio`, `Cstdlib`; plus `RTOSc.c` (the only RTOS implementation in neocore is the POSIX one) |
| `RTParams` | `IsPresent` returns FALSE | `RTParams.m3`: imports `RTLinker`, `RTArgs`, `M3toC`, `Text` |
| `RTError` | prints `RTERR:c` and exits | `RTError.m3`: imports `RTHeapRep`, `RTProcedure`, `RTProcedureSRC`, `RTProcess`, `RTIO` |
| `M3toC` | `StoT` returns NIL | `C/Common/M3toC.m3`: imports `Ctypes`, `RTReference`, `Cstring`, `Text`, `TextClass`, `Text8`, `Text8CString`, `Scheduler` |
| `Thread` | `Release` prints `THR` and exits | `thread/Common/Thread.i3`; implementation is `WThread` (WTHREAD) or the PTHREAD one |
| `RTLinker` | `AddUnit` only: import-link walk and module bodies, imports first (details in 3) | `RTLinker.m3` (586 lines, see 3) |

### 2d. Rig-written test units

`Boot.i3` (imports `putc`/`exit` from `boot.s` as `Boot.Putc`/`Boot.Exit`),
`Main.i3`, `Probe.i3` (two interface exceptions), `Order.i3`, `InitA`, `InitB`
(module-body ordering), and `Hello.m3`.  These stay in the tests.

---------------------------------------------------------------------------------

## 3. RTLinker: stand-in against the real thing

Stand-in (63 lines): `Link` fills each import link by calling the binder with mode 0
and recurses; `Run` runs bodies, imports first.  A unit that is in progress when
it is met again is skipped.  `link_state` values 0..3 are private to the stand-in.

Real `RTLinker.m3` (586 lines), by procedure:
`InitRuntime`, `FixImports`, `AddUnitI`, `AddUnit`, `AddUnitImports`, `DumpModules`,
`FindModules`, `LinkModule`, `ExpandModuleTable`, `FixTypes`, `DeclareModuleTypes`,
`ResolveTypeLinks`, `VerifyModuleTypes`, `RunMainBody` (SEARHC), `ExpandInitStack`,
`Count`, `Get`, `FromDataAddress`, and the trace output.

The stand-in has the equivalent of `FixImports`/`FindModules` and a simplified
`RunMainBody`.  It lacks: the module table (`Count`/`Get`/`FromDataAddress`),
type declaration and fixing (`FixTypes` and the three after it), `InitRuntime`,
trace, and SEARHC ordering.  The stand-in's own comment argues that "skip a unit
in progress" gives the same order as SEARHC for the cycles in this image
(an interface and its implementation); I have not proved that for larger cycles.

`InitRuntime` calls, in order, `RTSignal.InstallHandlers`, `RTParams.Init`,
`RTThread.Init`, `RTHeapRep.Init`, `RTDebug.Init`, `RTHeapInfo.Init`, and
adds those units by name through `RTLinkerX`.  Its imports are `Cstdlib`,
`Cstring`, `RT0`, `RTParams`, `RTDebug`, `RTHeapRep`, `RTCollectorSRC`,
`RTTypeSRC`, `RTSignal`, `RTThread`, `RTHeapInfo`, `RTLinkerX`, `RTReference`.
`RTLinker.i3` also declares `<*EXTERNAL*>` `PrintString`, `PrintText`, `PrintInt`,
`PrintModule`, which are C in `RTLinkerC.c`.

The two interfaces differ (`RTLinker.i3` is not byte-identical), because the
stand-in's interface has `AddUnit` only.

---------------------------------------------------------------------------------

## 4. What the real runtime needs that this image does not have

Dependency fan-out, from the real units' import lists (inferred; I did not build
the real runtime):

- **Types and allocation.** `RTType` (870 lines) imports `RTMisc`, `RTHeapRep`,
  `RTModule`, `M3toC`, `Cstring`, `RTReference`, `Word`, `RuntimeError`.
  `RTAllocator` (477) imports `RTType`, `RTOS`, `Scheduler`, `RTThread`.
  `RTCollector` (2834) imports `RTHeapEvent`, `RTHeapMap`, `RTIO`, `RTMisc`, `RTOS`,
  `RTParams`, `RTPerfTool`, `RTProcess`, `RTType`, `Thread`, `RTThread`.
  `RTHeap` imports `RTType`, `RT0`, `TextLiteral`.  All of the hooks 1 to 24 above
  sit on top of this group.
- **Text.** The TEXT literal hooks need `TextLiteral` and the `Text` family.
- **Signals.** `RTSignal.m3` (33 lines) imports `RTSignalC` and `RTError`;
  `RTSignalC.c` (226) installs POSIX handlers.  On bare metal the equivalent is
  an IDT with fault handlers that raise `RuntimeError` exceptions (null
  dereference, divide by zero).  Nothing of that exists yet.
- **Threads.** `WThread.m3` imports `FloatMode`, `MutexRep`, `RTHeapRep`,
  `RTThread`, `Thread`, `RT0`, `RTLinker`, `RTError`; the WTHREAD directory carries
  C and assembler (`nthr*.c`, `nthr_sysv.s`, ...).
- **C files in the runtime.**  `RTBuiltin.c`, `RTDebugC.c`, `RTIOc.c`,
  `RTLinkerC.c`, `RTMiscC.c`, `RTProcessC.c`, `ngcs.c`, `nref.c`, `nsyn*.c`
  under `runtime/common`; `RTOSc.c`, `RTSignalC.c` under `runtime/POSIX`;
  `Csupport/{hand,libgcc,old_divmod,dtoa,...}.c`.  Whether any C is allowed on the
  target is a decision I have not seen recorded: "LLVM/C++ never on the target"
  does not say.  If C is excluded, each of these needs a Modula-3 or assembler
  replacement, and `RTMiscC.c` (Copy, Zero, Align, Upper) is the smallest.
- **A memory source.** There is no heap, and the multiboot memory map is not read.
  Allocation needs at least a region of RAM and a way to find its size.
- **Stack.** 16 KB, no guard page; `__chkstk` does not probe.

---------------------------------------------------------------------------------

## 5. Startup: what replaces `shim.s`

`shim.s` takes the place of a generated `main`.  The real sequence (from the real
`RTLinker`) is `InitRuntime`, then `AddUnit` for each unit, then `RunMainBody` on
the main module.  Three things differ from the shim:
1. The unit list is generated by the build, not written by hand.
2. `Main_I3` is not left out; ordering comes from SEARHC.
3. The unit's type table is declared and fixed (`FixTypes`), which the stand-in
   skips.  Until the first test that needs a type code (`TYPECASE`, `NEW`, an
   object), nothing exercises that.

---------------------------------------------------------------------------------

## 6. Where each piece ends up (dispersal)

- Copied neocore files (2a, and the real parts of 2b): they came from neocore, so
  they go back to their homes; the image should take them from there.
- Rig assembler (`boot.s`, `linker.ld`, `ex.s`, `builtin.s`, `shim.s`): none exists
  in neocore.  `ex.s` and `builtin.s` are the target-support layer for m3x86;
  `boot.s`/`linker.ld`/`shim.s` are the kernel's.
- Stand-ins (2c): temporary.  Each is deleted when the real unit's dependencies
  exist; the table in 2c lists them.
- Rig-written test units (2d): stay with the tests.

## 7. A dependency-ordered way to replace the stand-ins (my suggestion, serial)

1. `RTMisc` (Copy, Zero; the C file is 38 lines) and the other leaf units.
2. A memory region and a first allocator, then hooks 14 to 22.
3. `Text`/`TextLiteral`, then hooks 7 to 13.
4. `RTType` and `FixTypes` in the linker, then hooks 1, 2, 23, 24.
5. Fault handlers (IDT), replacing `RTSignal`.
6. Real `RTLinker` with a generated unit list, replacing `shim.s`.
7. Threads last.

Each step is one test tier, as the earlier tiers have been.

## 8. Test history of the runtime layer

| Tier | Runtime change |
|---|---|
| ms26 series | `builtin.s`, `Word`/`Long` rig, `RTHooks` stubs (from the earlier manifests; not re-checked) |
| ms27 | `ex.s`; copied exception units; the stand-ins in 2c (except `RTLinker`); real exception hooks |
| ms27d | `Probe.i3` |
| ms27e | `RTLinker` stand-in with import links |
| ms27f | module bodies, `Order`, `InitA`, `InitB`; shim hands every unit's binder to `AddUnit` |
| ms28 to ms30b | none; `Hello.m3` and test files only |
