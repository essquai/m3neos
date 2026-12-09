# shim.s - connects the harness to a compiled Modula-3 module body.
# A module body takes a mode argument: 0 returns the module descriptor,
# non-zero runs the body.  Hello_M3 is the body symbol seen in the IR.

        .intel_syntax noprefix
        .code32

        .text
        .globl kmain
kmain:
        push 1
        call Hello_M3
        add esp, 4
        ret
