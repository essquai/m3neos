# ex.s - runtime support for the setjmp exception model on i686.
# GNU as, i386, Intel syntax, cdecl (caller removes arguments); EBX, ESI, EDI
# and EBP are preserved by everything here except where noted.
#
#   int  _setjmp (jmp_buf env)
#        Saves EBX, ESI, EDI, EBP, the caller's ESP and the return address in
#        env.  Returns 0.  Returns a second time, with the value given to
#        m3_longjmp, when m3_longjmp is called with the same env.
#   void Csetjmp__m3_longjmp (jmp_buf env, int val)
#        The name RTExFrame reaches through Csetjmp.i3.  Never returns; makes
#        the matching _setjmp return val (1 if val is 0).
#   __chkstk
#        What the generator's alloca is: the size in bytes arrives in EAX and
#        the stack pointer is lowered by that size, rounded up to a multiple
#        of 4; the caller then takes the result from ESP.  There are no guard
#        pages on this target, so there is nothing to probe.  EAX and ECX are
#        clobbered.
#   m3_jmpbuf_size
#        INTEGER constant read by the front end: the size of a jmp_buf.
#
# jmp_buf layout (6 words, 24 bytes):
#   +0 ebx  +4 esi  +8 edi  +12 ebp  +16 esp (after the return)  +20 eip
        .intel_syntax noprefix
        .code32
        .text

        .globl _setjmp
        .globl setjmp
_setjmp:
setjmp:
        mov eax, [esp+4]
        mov [eax],    ebx
        mov [eax+4],  esi
        mov [eax+8],  edi
        mov [eax+12], ebp
        lea ecx, [esp+4]
        mov [eax+16], ecx
        mov ecx, [esp]
        mov [eax+20], ecx
        xor eax, eax
        ret

        .globl Csetjmp__m3_longjmp
Csetjmp__m3_longjmp:
        mov edx, [esp+4]
        mov eax, [esp+8]
        test eax, eax
        jnz 1f
        inc eax
1:      mov ebx, [edx]
        mov esi, [edx+4]
        mov edi, [edx+8]
        mov ebp, [edx+12]
        mov esp, [edx+16]
        jmp [edx+20]

        .globl __chkstk
__chkstk:
        pop ecx
        add eax, 3
        and eax, -4
        sub esp, eax
        jmp ecx

        .section .rodata
        .align 4
        .globl m3_jmpbuf_size
m3_jmpbuf_size:
        .long 24
