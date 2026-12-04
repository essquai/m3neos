# try.s - ms26c test support: run a procedure, and turn a runtime fault into
# a return value.  GNU as, i386, Intel syntax, cdecl.
#
#   int try_call (void (*f)(void))   calls f; returns 0 if f returned, 1 if f
#                                    ended in a runtime fault
#   void try_unwind (void)           never returns: abandons whatever was
#                                    running under try_call and makes
#                                    try_call return 1
#
# The generated fault stub (makereportproc) calls RTHooks.ReportFault and
# assumes it never returns, so a fault must not come back through it; this
# discards those frames instead.  EBX, ESI, EDI and EBP are restored.
        .intel_syntax noprefix
        .code32
        .text

        .globl try_call
try_call:
        push ebp
        mov ebp, esp
        push ebx
        push esi
        push edi
        mov [try_esp], esp
        mov eax, [ebp+8]
        call eax
        xor eax, eax
try_exit:
        pop edi
        pop esi
        pop ebx
        pop ebp
        ret

        .globl try_unwind
try_unwind:
        mov esp, [try_esp]
        mov eax, 1
        jmp try_exit

        .data
try_esp: .long 0
