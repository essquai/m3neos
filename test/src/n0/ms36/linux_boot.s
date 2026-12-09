# linux_boot.s - run the ms33 image as a 32-bit Linux process (sandbox stand-in for boot.s).
        .intel_syntax noprefix
        .code32
        .section .bss
        .align 4
obuf:   .skip 4
        .text
        .globl _start
_start:
        cld
        call kmain
        push 0x10
        call exit
        .globl putc
putc:
        mov eax, dword ptr [esp+4]
        mov byte ptr [obuf], al
        push ebx
        mov eax, 4
        mov ebx, 1
        mov ecx, offset obuf
        mov edx, 1
        int 0x80
        pop ebx
        ret
        .globl exit
exit:
        mov ebx, dword ptr [esp+4]
        mov eax, 1
        int 0x80
