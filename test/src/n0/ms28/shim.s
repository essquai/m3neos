# shim.s - connects the harness to the compiled Modula-3 units.
#
# What a generated program startup does, in the small: hand every unit of the
# image, by its binder, to RTLinker.AddUnit, with the main module last.
# AddUnit links the unit and what it imports and runs the module bodies, each
# after the bodies of its imports, so Hello's body (the test) runs inside the
# last call.  A binder takes a mode: 0 returns the module descriptor, any
# other value runs the body.
#
# The table is the list of units in llvm.mk (X_i.o is X_I3, X_m.o is X_M3).
# Main_I3 is left out: it imports its implementation, Hello, and Hello must
# be the last to run.

        .intel_syntax noprefix
        .code32

        .text
        .globl kmain
kmain:
1:      mov eax, [cursor]
        mov ecx, [eax]
        test ecx, ecx
        jz 2f
        add eax, 4
        mov [cursor], eax
        push ecx
        call RTLinker__AddUnit
        add esp, 4
        jmp 1b
2:      push offset Hello_M3
        call RTLinker__AddUnit
        add esp, 4
        ret

        .data
cursor: .long binders

        .section .rodata
        .align 4
binders:
        .long Probe_I3
        .long Order_I3
        .long InitA_I3
        .long InitA_M3
        .long InitB_I3
        .long InitB_M3
        .long Boot_I3
        .long BasicCtypes_I3
        .long Ctypes_I3
        .long Csetjmp_I3
        .long RT0_I3
        .long Compiler_I3
        .long Compiler_M3
        .long RuntimeError_I3
        .long RuntimeError_M3
        .long RTException_I3
        .long RTException_M3
        .long RTExFrame_M3
        .long RTThread_I3
        .long RTThread_M3
        .long RTIO_I3
        .long RTIO_M3
        .long RTOS_I3
        .long RTOS_M3
        .long RTParams_I3
        .long RTParams_M3
        .long RTError_I3
        .long RTError_M3
        .long M3toC_I3
        .long M3toC_M3
        .long Thread_I3
        .long Thread_M3
        .long RTLinker_I3
        .long RTLinker_M3
        .long RTHooks_I3
        .long RTHooks_M3
        .long LongRep_I3
        .long Long_I3
        .long Long_M3
        .long WordRep_I3
        .long Word_I3
        .long Word_M3
        .long 0
