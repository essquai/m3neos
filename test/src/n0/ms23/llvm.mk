# llvm.mk - stage 2 control: hello.ll (or m3llhost output) through llc into the boot image.
# Included from the Makefile.  `make runll` boots boot_ll.elf; it expects "M3!".

LLC = llc -mtriple=i686 -mcpu=i686 -relocation-model=static -O0 -filetype=obj

hello_ll.o: hello.ll
	$(LLC) $< -o $@

boot_ll.elf: boot.o hello_ll.o linker.ld
	$(LD) -T linker.ld -o $@ boot.o hello_ll.o

runll: IMG = boot_ll.elf
runll: boot_ll.elf
	$(QEMU) $(QFLAGS) -serial stdio; [ $$? -eq 33 ]

testll: IMG = boot_ll.elf
testll: boot_ll.elf
	$(QEMU) $(QFLAGS) -serial file:out_ll.txt; [ $$? -eq 33 ]
	printf 'M3!\n' | diff - out_ll.txt

# Modula-3 control: objects made by x86.sh from the .mc/.ic files; shim.s calls Hello_M3(1).
M3OBJS = Hello_mc_x86.o Boot_ic_x86.o Main_ic_x86.o RTHooks_ic_x86.o RTHooks_mc_x86.o

boot_m3.elf: boot.o shim.o $(M3OBJS) linker.ld
	$(LD) -T linker.ld -o $@ boot.o shim.o $(M3OBJS)

runm3: IMG = boot_m3.elf
runm3: boot_m3.elf
	$(QEMU) $(QFLAGS) -serial stdio; [ $$? -eq 33 ]

.PHONY: runll testll runm3
