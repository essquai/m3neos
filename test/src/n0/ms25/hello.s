# hello.s - stage 1 program under test: print "OK" and return.
# Stage 2 replaces this file with the object compiled from Modula-3.

        .intel_syntax noprefix
        .code32

        .macro PUTC ch
        push \ch
        call putc
        add esp, 4
        .endm

        .text
        .globl kmain
kmain:
        mov dword ptr [0xB8000], 0x0F4B0F4F   # "OK" in VGA text, white on black
        PUTC 0x4F                             # 'O'
        PUTC 0x4B                             # 'K'
        PUTC 0x0A                             # newline
        ret
