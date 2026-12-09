# bad33.s - a deliberately WRONG set of procedures, to prove that check33.sh can fail.
# "make selftest" expects the failures below and nothing else.  Not part of the image.
        .intel_syntax noprefix
        .code32
        .text
        .globl Hello__StSeq
Hello__StSeq:                    # FAIL: seq_cst store is a plain mov, no barrier
        mov eax, [B]
        mov [A], eax
        ret
        .globl Hello__FiSeq
Hello__FiSeq:                    # FAIL: add on memory without lock
        mov eax, 1
        add [A], eax
        mov [C], eax
        ret
        .globl Hello__FdSeq
Hello__FdSeq:                    # FAIL: xadd on registers only (the suspected m3x86 symptom)
        mov eax, 0xffffffff
        xadd eax, ecx
        mov [C], eax
        ret
        .globl Hello__FoSeq
Hello__FoSeq:                    # FAIL: cmpxchg without lock, and ret with operand in the body
        mov eax, [A]
        cmpxchg [A], ecx
        .byte 0xc2, 0x08, 0x00   # ret 8, as an encoding without the 0x0f escape would give
        ret
        .globl Hello__FnSeq
Hello__FnSeq:                    # FAIL: seq_cst fence emits nothing
        ret
        .globl Hello__FnAcq
Hello__FnAcq:                    # NOTE: a fence xchg that x86 does not need
        xchg [esp-4], eax
        ret
        .globl Hello__LdSeq
Hello__LdSeq:                    # PASS
        mov eax, [A]
        mov [C], eax
        ret
        .globl Hello__CsSeqSeq
Hello__CsSeqSeq:                 # FAIL: lock prefix on a register-only instruction
        .byte 0xf0, 0x89, 0xc8   # lock mov eax, ecx
        ret
        .globl Hello__MpProd
Hello__MpProd:                   # FAIL: the data store comes after the release store
        mov dword ptr [A], 1
        mov dword ptr [G1], 0x2a
        ret
        .data
A: .long 0
B: .long 0
C: .long 0
G1: .long 0
