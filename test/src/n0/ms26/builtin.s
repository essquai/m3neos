# rt.s - helper routines the m3x86 generator calls instead of inlining.
# GNU as, i386, Intel syntax.  No C library, no stack frames, no unwinding.
#
# Calling conventions, as the generated call sites use them on this target
# (m3cg_id is 0 off NT, so "stdcall" in the generator's builtin table is
# plain cdecl here):
#
#   set_*, memcmp   cdecl: the caller removes the arguments.  EBX, ESI, EDI
#                   and EBP are preserved.  Result in EAX.
#   _allmul, m3_div64, m3_mod64
#                   the generator's custom 64-bit convention (call_64 sets
#                   the parameter size to 0): arguments pushed, the CALLEE
#                   removes them (ret 16).  Result in EDX:EAX.
#
# m3_div64 (b, a) and m3_mod64 (b, a) take the divisor first, as in hand.c:
# [esp+4] = b, [esp+12] = a.  They return a DIV b and a MOD b with Modula-3
# semantics (round toward minus infinity, MOD takes the sign of b).
# Division by zero is for the front end to trap; here it does not hang.
#
# Reference for the semantics: m3-libs/m3core/src/Csupport/hand.c.

        .intel_syntax noprefix
        .code32

        .text

# ------------------------------------------------------------- sets ------
# Set routines work in whole 32-bit words: n_words = n_bits / 32.

# void set_union          (n_bits, *c, *b, *a)   a = b + c
# void set_intersection   (n_bits, *c, *b, *a)   a = b * c
# void set_sym_difference (n_bits, *c, *b, *a)   a = b / c
# void set_difference     (n_bits, *c, *b, *a)   a = b - c
        .macro SETOP name, pre, op
        .globl \name
\name:
        push ebx
        push esi
        push edi
        mov  ecx, [esp+16]          # n_bits
        shr  ecx, 5
        mov  esi, [esp+20]          # c
        mov  ebx, [esp+24]          # b
        mov  edi, [esp+28]          # a
        xor  edx, edx
1:      cmp  edx, ecx
        jae  2f
        mov  eax, [esi+edx*4]       # c[i]
        \pre
        \op  eax, [ebx+edx*4]       # b[i] op c[i]
        mov  [edi+edx*4], eax
        inc  edx
        jmp  1b
2:      pop  edi
        pop  esi
        pop  ebx
        ret
        .endm

        SETOP set_union,          nop,   or
        SETOP set_intersection,   nop,   and
        SETOP set_sym_difference, nop,   xor
        SETOP set_difference,     "not eax", and

# word_t set_le (n_bits, *b, *a)   a <= b   (a is a subset of b)
# word_t set_lt (n_bits, *b, *a)   a <  b   (a is a proper subset of b)
# word_t set_ge (n_bits, *b, *a)   a >= b   (= set_le with b and a swapped)
# word_t set_gt (n_bits, *b, *a)   a >  b   (= set_lt with b and a swapped)
#
# ESI points at the set that must contain the other (x), EDI at the other
# (y).  Fails if any y[i] has a bit x[i] lacks.  The strict forms also
# need some difference, accumulated in EBX.
        .macro SETREL name, swap, strict
        .globl \name
\name:
        push ebx
        push esi
        push edi
        mov  ecx, [esp+16]          # n_bits
        shr  ecx, 5
        .if \swap
        mov  esi, [esp+24]          # x = a
        mov  edi, [esp+20]          # y = b
        .else
        mov  esi, [esp+20]          # x = b
        mov  edi, [esp+24]          # y = a
        .endif
        xor  ebx, ebx
        xor  edx, edx
1:      cmp  edx, ecx
        jae  2f
        mov  eax, [esi+edx*4]       # x[i]
        not  eax
        and  eax, [edi+edx*4]       # y[i] & ~x[i]
        jnz  3f                     # a bit of y is missing from x
        .if \strict
        mov  eax, [esi+edx*4]
        xor  eax, [edi+edx*4]
        or   ebx, eax               # note any difference
        .endif
        inc  edx
        jmp  1b
2:      mov  eax, 1
        .if \strict
        test ebx, ebx
        jnz  4f
3:      xor  eax, eax
4:
        .else
        jmp  4f
3:      xor  eax, eax
4:
        .endif
        pop  edi
        pop  esi
        pop  ebx
        ret
        .endm

        SETREL set_le, 0, 0
        SETREL set_lt, 0, 1
        SETREL set_ge, 1, 0
        SETREL set_gt, 1, 1

# void set_range (b, a, *s)   s |= {a .. b}   (nothing if a > b)
        .globl set_range
set_range:
        push ebx
        push esi
        push edi
        mov  eax, [esp+16]          # b
        mov  edx, [esp+20]          # a
        mov  ebx, [esp+24]          # s
        cmp  edx, eax
        ja   9f
        mov  esi, -1
        mov  ecx, edx               # shift counts are taken mod 32
        shl  esi, cl                # high_bits: bit (a mod 32) and up
        shr  edx, 5                 # a_word
        mov  ecx, eax
        not  ecx                    # (~b) mod 32 = 31 - (b mod 32)
        mov  edi, -1
        shr  edi, cl                # low_bits: bit (b mod 32) and down
        shr  eax, 5                 # b_word
        cmp  edx, eax
        jne  1f
        and  esi, edi
        or   [ebx+edx*4], esi
        jmp  9f
1:      or   [ebx+edx*4], esi       # first word
        inc  edx
2:      cmp  edx, eax
        jae  3f
        mov  dword ptr [ebx+edx*4], -1
        inc  edx
        jmp  2b
3:      or   [ebx+eax*4], edi       # last word
9:      pop  edi
        pop  esi
        pop  ebx
        ret

# ----------------------------------------------------------- memcmp ------
# int memcmp (*a, *b, n)    <0, 0, >0 by unsigned byte comparison
        .globl memcmp
memcmp:
        push esi
        push edi
        mov  esi, [esp+12]
        mov  edi, [esp+16]
        mov  ecx, [esp+20]
        xor  eax, eax
        test ecx, ecx
        jz   1f
        cld
        repe cmpsb
        je   1f
        movzx eax, byte ptr [esi-1]
        movzx edx, byte ptr [edi-1]
        sub  eax, edx
1:      pop  edi
        pop  esi
        ret

# --------------------------------------------------------- 64-bit --------

# long long _allmul (a, b)    low 64 bits of a * b; callee removes 16 bytes
        .globl _allmul
_allmul:
        mov  eax, [esp+8]           # a_hi
        mov  ecx, [esp+16]          # b_hi
        or   ecx, eax
        mov  ecx, [esp+12]          # b_lo
        jnz  1f
        mov  eax, [esp+4]           # both high words zero: one MUL
        mul  ecx
        ret  16
1:      push ebx
        mul  ecx                    # a_hi * b_lo
        mov  ebx, eax
        mov  eax, [esp+8]           # a_lo
        mul  dword ptr [esp+20]     # a_lo * b_hi
        add  ebx, eax
        mov  eax, [esp+8]           # a_lo
        mul  ecx                    # a_lo * b_lo
        add  edx, ebx
        pop  ebx
        ret  16

# Unsigned 64-bit divide, internal.
#   in:  dividend EDX:EAX, divisor ECX:EBX
#   out: quotient EDX:EAX, remainder ESI:EDI; ECX:EBX unchanged
#   clobbers EBP.  Shift and subtract: 64 steps, simple and exact.
udivmod64:
        xor  esi, esi
        xor  edi, edi
        mov  ebp, 64
1:      shl  eax, 1
        rcl  edx, 1
        rcl  edi, 1
        rcl  esi, 1                 # (ESI:EDI:EDX:EAX) <<= 1
        jc   3f                     # remainder overflowed 64 bits: >= divisor
        cmp  esi, ecx
        jb   2f
        ja   3f
        cmp  edi, ebx
        jb   2f
3:      sub  edi, ebx
        sbb  esi, ecx
        or   eax, 1                 # quotient bit
2:      dec  ebp
        jnz  1b
        ret

# long long m3_div64 (b, a)   a DIV b      callee removes 16 bytes
# long long m3_mod64 (b, a)   a MOD b
#
# Work on |a| and |b|, then fix up by sign.  With (q, r) = |a| divmod |b|:
#   same signs:  DIV = q,                MOD = sign(a) * r
#   differ:      DIV = -(q + [r # 0]),   MOD = r = 0 ? 0 : sign(b) * (|b| - r)
# EBP holds the signs: bit 0 = a negative, bit 1 = b negative.
        .macro SDIVMOD name, ismod
        .globl \name
\name:
        push ebx
        push esi
        push edi
        push ebp
        mov  eax, [esp+28]          # a_lo
        mov  edx, [esp+32]          # a_hi
        mov  ebx, [esp+20]          # b_lo
        mov  ecx, [esp+24]          # b_hi
        xor  esi, esi
        test edx, edx
        jns  1f
        or   esi, 1
        neg  edx
        neg  eax
        sbb  edx, 0                 # |a|
1:      test ecx, ecx
        jns  2f
        or   esi, 2
        neg  ecx
        neg  ebx
        sbb  ecx, 0                 # |b|
2:      push esi
        call udivmod64
        pop  ebp                    # signs
        .if \ismod
        mov  eax, edi
        mov  edx, esi               # r
        cmp  ebp, 1
        je   3f
        cmp  ebp, 2
        je   3f
        cmp  ebp, 3                 # same signs: MOD = sign(a) * r
        jne  9f
        neg  edx
        neg  eax
        sbb  edx, 0
        jmp  9f
3:      xor  edx, edx               # signs differ
        mov  eax, edi
        or   eax, esi
        jz   9f                     # r = 0: MOD = 0
        mov  eax, ebx
        mov  edx, ecx
        sub  eax, edi
        sbb  edx, esi               # |b| - r
        cmp  ebp, 2
        jne  9f
        neg  edx
        neg  eax
        sbb  edx, 0                 # b negative: result negative
        .else
        cmp  ebp, 1
        je   3f
        cmp  ebp, 2
        jne  9f                     # same signs: DIV = q
3:      mov  ecx, edi
        or   ecx, esi
        jz   4f
        add  eax, 1
        adc  edx, 0                 # r # 0: q + 1
4:      neg  edx
        neg  eax
        sbb  edx, 0
        .endif
9:      pop  ebp
        pop  edi
        pop  esi
        pop  ebx
        ret  16
        .endm

        SDIVMOD m3_div64, 0
        SDIVMOD m3_mod64, 1

# ----------------------------------------------- unsigned 64-bit --------

# unsigned long long _aulldiv (b, a)   a DIV b      callee removes 16 bytes
# unsigned long long _aullrem (b, a)   a MOD b
#
# Same argument order as m3_div64: the divisor is [esp+4], the dividend
# [esp+12].  That is the order the generator pushes for Word64, which is
# the reverse of the Windows CRT routines of the same names, so these are
# ours and the names are only the generator's historical ones.
        .macro UDIVMOD name, ismod
        .globl \name
\name:
        push ebx
        push esi
        push edi
        push ebp
        mov  eax, [esp+28]          # a_lo
        mov  edx, [esp+32]          # a_hi
        mov  ebx, [esp+20]          # b_lo
        mov  ecx, [esp+24]          # b_hi
        call udivmod64
        .if \ismod
        mov  eax, edi
        mov  edx, esi
        .endif
        pop  ebp
        pop  edi
        pop  esi
        pop  ebx
        ret  16
        .endm

        UDIVMOD _aulldiv, 0
        UDIVMOD _aullrem, 1

# ------------------------------------------------------- rotates --------

# unsigned long long m3_rotate_left64  (value, count)   callee removes 12 bytes
# unsigned long long m3_rotate_right64 (value, count)
# unsigned long long m3_rotate64       (value, count)   count < 0 rotates right
#
# [esp+4] = value (lo, hi), [esp+12] = count.  The count is taken mod 64, so
# a negative count to m3_rotate64 is the same as a left rotate by 64 - |count|.
        .macro ROTATE name, dir
        .globl \name
\name:
        push esi
        mov  eax, [esp+8]           # lo
        mov  edx, [esp+12]          # hi
        mov  ecx, [esp+16]          # count
        and  ecx, 63
        test cl, 32
        jz   1f
        xchg eax, edx               # a rotation by 32 swaps the halves
1:      .if \dir == 0
        mov  esi, edx               # hi, before it is overwritten
        shld edx, eax, cl           # new hi = hi << c | lo >> (32 - c)
        shld eax, esi, cl           # new lo = lo << c | hi >> (32 - c)
        .else
        mov  esi, eax               # lo, before it is overwritten
        shrd eax, edx, cl           # new lo = lo >> c | hi << (32 - c)
        shrd edx, esi, cl           # new hi = hi >> c | lo << (32 - c)
        .endif
        pop  esi
        ret  12
        .endm

        ROTATE m3_rotate_left64,  0
        ROTATE m3_rotate64,       0
        ROTATE m3_rotate_right64, 1

# ------------------------------------------------------- memory ---------
# cdecl; each returns its first argument.

# void *memcpy (dest, src, n)         regions must not overlap
        .globl memcpy
memcpy:
        push esi
        push edi
        mov  edi, [esp+12]
        mov  esi, [esp+16]
        mov  ecx, [esp+20]
        mov  eax, edi
        cld
        mov  edx, ecx
        shr  ecx, 2
        rep  movsd
        mov  ecx, edx
        and  ecx, 3
        rep  movsb
        pop  edi
        pop  esi
        ret

# void *memmove (dest, src, n)        regions may overlap
        .globl memmove
memmove:
        push esi
        push edi
        mov  edi, [esp+12]
        mov  esi, [esp+16]
        mov  ecx, [esp+20]
        mov  eax, edi
        mov  edx, edi
        sub  edx, esi               # dest - src, unsigned
        cmp  edx, ecx
        jb   1f                     # src < dest < src + n: copy backwards
        cld
        mov  edx, ecx
        shr  ecx, 2
        rep  movsd
        mov  ecx, edx
        and  ecx, 3
        rep  movsb
        jmp  2f
1:      lea  esi, [esi+ecx-1]
        lea  edi, [edi+ecx-1]
        std
        rep  movsb
        cld
2:      pop  edi
        pop  esi
        ret

# void *memset (dest, c, n)
        .globl memset
memset:
        push edi
        mov  edi, [esp+8]
        movzx eax, byte ptr [esp+12]
        imul eax, eax, 0x01010101   # the byte in all four lanes
        mov  ecx, [esp+16]
        mov  edx, ecx
        cld
        shr  ecx, 2
        rep  stosd
        mov  ecx, edx
        and  ecx, 3
        rep  stosb
        mov  eax, [esp+8]
        pop  edi
        ret
