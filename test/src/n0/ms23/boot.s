# boot.s - multiboot entry, serial and port I/O stubs (GNU as, i386, Intel syntax)
# All routines use the cdecl convention: args on the stack, result in eax,
# edx/ecx/eax clobbered.  No leading underscore on symbol names.

        .intel_syntax noprefix
        .code32

        .set MAGIC, 0x1BADB002
        .set FLAGS, 0
        .set CHECK, -(MAGIC + FLAGS)

        .section .multiboot, "a"
        .align 4
        .long MAGIC, FLAGS, CHECK

        .section .bss
        .align 16
stack_bottom:
        .skip 16384
stack_top:

        .text
        .globl _start
_start:
        cli
        cld
        mov esp, offset stack_top
        call serial_init
        call kmain                  # the program under test
        push 0x10
        call exit                   # QEMU status 33 = clean finish

# void serial_init (void)   COM1, 115200 8N1, FIFO on
        .globl serial_init
serial_init:
        mov edx,0x3F9
        xor al, al
        out dx, al                  # interrupts off
        mov edx,0x3FB
        mov al, 0x80
        out dx, al                  # DLAB on
        mov edx,0x3F8
        mov al, 1
        out dx, al                  # divisor low  = 1
        mov edx,0x3F9
        xor al, al
        out dx, al                  # divisor high = 0
        mov edx,0x3FB
        mov al, 0x03
        out dx, al                  # 8N1, DLAB off
        mov edx,0x3FA
        mov al, 0xC7
        out dx, al                  # FIFO enable and clear
        ret

# void putc (int c)         waits for THR empty, then sends one byte
        .globl putc
putc:
1:      mov edx,0x3FD
        in al, dx
        test al, 0x20
        jz 1b
        mov edx,0x3F8
        mov al, byte ptr [esp+4]
        out dx, al
        ret

# void outb (int port, int val)
        .globl outb
outb:
        mov edx, [esp+4]
        mov eax, [esp+8]
        out dx, al
        ret

# int inb (int port)
        .globl inb
inb:
        mov edx, [esp+4]
        xor eax, eax
        in al, dx
        ret

# void exit (int code)      QEMU isa-debug-exit at 0xF4: status = (code<<1)|1
        .globl exit
exit:
        mov eax, [esp+4]
        mov edx, 0xF4
        out dx, al
1:      hlt
        jmp 1b
