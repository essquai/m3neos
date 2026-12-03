ENTRY(_start)

SECTIONS
{
  . = 1M;

  .multiboot : { KEEP(*(.multiboot)) }
  .text      : { *(.text .text.*) }
  .rodata    : { *(.rodata .rodata.*) }
  .data      : { *(.data .data.*) }
  .bss       : { *(.bss .bss.*) *(COMMON) }

  /DISCARD/ : { *(.note.*) *(.comment) *(.eh_frame) }
}
