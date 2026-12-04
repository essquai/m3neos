AS   = as --32
LD   = ld -m elf_i386 -nostdlib -z noexecstack -z max-page-size=0x1000 --no-warn-rwx-segments
QEMU = qemu-system-i386
IMG  = boot.elf

# add -enable-kvm for the KVM run; drop "-display none" to see VGA text
QFLAGS = -kernel $(IMG) -no-reboot -display none \
         -device isa-debug-exit,iobase=0xf4,iosize=0x04

OBJS = boot.o hello.o

$(IMG): $(OBJS) linker.ld
	$(LD) -T linker.ld -o $@ $(OBJS)

%.o: %.s
	$(AS) $< -o $@

# debug-exit reports (code<<1)|1.  The image exits with 0x10, so a clean
# finish is status 33; a QEMU startup failure is 1 and is not mistaken for it.
run: $(IMG)
	$(QEMU) $(QFLAGS) -serial stdio; [ $$? -eq 33 ]

test: $(IMG)
	$(QEMU) $(QFLAGS) -serial file:out.txt; [ $$? -eq 33 ]
	printf 'OK\n' | diff - out.txt

-include llvm.mk

clean:
	rm -f *.o *.elf out.txt out_ll.txt

.PHONY: run test clean
