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
M3OBJS = Hello_m.o \
         Probe_i.o \
         Order_i.o \
         InitA_i.o \
         InitA_m.o \
         InitB_i.o \
         InitB_m.o \
         Boot_i.o \
         Main_i.o \
         BasicCtypes_i.o \
         Ctypes_i.o \
         Csetjmp_i.o \
         RT0_i.o \
         Compiler_i.o \
         Compiler_m.o \
         RuntimeError_i.o \
         RuntimeError_m.o \
         RTException_i.o \
         RTException_m.o \
         RTExFrame_m.o \
         RTThread_i.o \
         RTThread_m.o \
         RTIO_i.o \
         RTIO_m.o \
         RTOS_i.o \
         RTOS_m.o \
         RTParams_i.o \
         RTParams_m.o \
         RTError_i.o \
         RTError_m.o \
         M3toC_i.o \
         M3toC_m.o \
         Thread_i.o \
         Thread_m.o \
         RTLinker_i.o \
         RTLinker_m.o \
         RTHooks_i.o \
         RTHooks_m.o
M3WORD = LongRep_i.o  Long_i.o  Long_m.o  WordRep_i.o  Word_i.o  Word_m.o

boot_m3.elf: boot.o shim.o builtin.o ex.o $(M3OBJS) linker.ld
	$(LD) -T linker.ld -o $@ boot.o shim.o builtin.o ex.o $(M3WORD) $(M3OBJS) 

runm3: IMG = boot_m3.elf
runm3: boot_m3.elf
	$(QEMU) $(QFLAGS) -serial stdio; [ $$? -eq 33 ]

.PHONY: runll testll runm3
