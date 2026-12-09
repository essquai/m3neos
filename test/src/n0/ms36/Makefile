AS   = as --32
LD   = ld -m elf_i386 -nostdlib -z noexecstack -z max-page-size=0x1000 --no-warn-rwx-segments
QEMU = qemu-system-i386
CC   = cc
OBJDUMP = objdump

# Where the code generator left the unit objects.  m3neos -keep in src/ builds in ../i686, i.e. ./i686,
# and names the objects <Unit>_i.o and <Unit>_m.o (older builds: <Unit>.io and <Unit>.mo; both are accepted).
# Override on the command line:   make check M3DIR=/path/to/objects
M3DIR ?= i686

# The back end that compiles src/ (m3neos -DM3_BACKEND=...).  The run-time tests give the same output for every
# back end; that is the point of this tier.  X86 = m3x86 + m3objfile (native i686 objects), C = generated C
# compiled by SYSTEM_CC (cc -m32 ...).  Llvm: see the comment at the end of section 3.
BACKEND  ?= X86
BACKENDS ?= X86 C
M3NEOS   ?= m3neos
# symbol prefix of module Hello's procedures; check33.sh prints the symbols it found if wrong
PFX   ?= Hello__

M3OBJS = $(wildcard $(M3DIR)/*.io) $(wildcard $(M3DIR)/*.mo) $(wildcard $(M3DIR)/*_i.o) $(wildcard $(M3DIR)/*_m.o)
HELLO  = $(firstword $(wildcard $(M3DIR)/Hello_m.o $(M3DIR)/Hello.mo))
IMG    = boot_m3.elf

# add -enable-kvm for the KVM run; drop "-display none" to see VGA text
QFLAGS = -kernel $(IMG) -no-reboot -display none \
         -device isa-debug-exit,iobase=0xf4,iosize=0x04

# --------------------------------------------------------------------------- 0. build, and run for one or all back ends
# build: compile src/ with $(BACKEND) into ./i686 (what "cd src && m3neos -DTARGET=i686 -DM3_BACKEND=$(BACKEND) -keep" does)
build:
	rm -rf i686
	cd src && $(M3NEOS) -DTARGET=i686 -DM3_BACKEND=$(BACKEND) -keep > ../build-$(BACKEND).log 2>&1; \
	  rc=$$?; [ $$rc -eq 0 ] || { tail -20 ../build-$(BACKEND).log; exit $$rc; }

# test36: build with $(BACKEND), run as a 32-bit Linux process, diff against expected.txt, and judge the code.
# The judge is a gate for FAIL and missing procedures; NOTEs (m3x86 ignores memory orders) do not fail it.
test36:
	rm -f ms36lin out.txt
	$(MAKE) build BACKEND=$(BACKEND)
	$(MAKE) testlinux
	cp out.txt out-$(BACKEND).txt
	obj=`ls $(M3DIR)/Hello_m.o $(M3DIR)/Hello.mo 2>/dev/null | head -1`; \
	  ./check33.sh -p $(PFX) -l dis33-$(BACKEND).txt $$obj > check-$(BACKEND).txt; rc=$$?; \
	  grep '^SUMMARY' check-$(BACKEND).txt; [ $$rc -eq 0 ]
	@echo "ms36 [$(BACKEND)]: run-time tests agree with expected.txt"

# matrix: test36 for each back end in $(BACKENDS), one after the other
matrix:
	for b in $(BACKENDS); do $(MAKE) test36 BACKEND=$$b || exit 1; done

# --------------------------------------------------------------------------- 1. the instructions
# check: disassemble Hello.mo and judge every procedure (nothing is run).  Writes dis33.txt.
check:
	./check33.sh -p $(PFX) -l dis33.txt $(HELLO)

# --------------------------------------------------------------------------- 2. the boot image
%.o: %.s
	$(AS) $< -o $@

$(IMG): boot.o shim.o ex.o builtin.o $(M3OBJS) linker.ld
	$(LD) -T linker.ld -o $@ boot.o shim.o ex.o builtin.o $(M3OBJS)

# debug-exit reports (code<<1)|1.  The image exits with 0x10, so a clean
# finish is status 33; a QEMU startup failure is 1 and is not mistaken for it.
runm3: $(IMG)
	$(QEMU) $(QFLAGS) -serial stdio; [ $$? -eq 33 ]

testm3: $(IMG)
	$(QEMU) $(QFLAGS) -serial file:out.txt; [ $$? -eq 33 ]
	diff out.txt expected.txt

# --------------------------------------------------------------------------- 2b. run it as a Linux process
# The same objects, but linked with linux_boot.s (putc = write(2), exit = exit(2)) into a 32-bit Linux
# executable.  No qemu needed; the host kernel must run 32-bit ELF.  Proves encodings and semantics on one
# core, exactly as runm3 does.  An exit status of 16 is a clean finish.
LINUXLD = ld -m elf_i386 -z noexecstack

ms36lin: linux_boot.o shim.o ex.o builtin.o $(M3OBJS)
	$(LINUXLD) -o $@ linux_boot.o shim.o ex.o builtin.o $(M3OBJS)

runlinux: ms36lin
	./ms36lin; [ $$? -eq 16 ]

testlinux: ms36lin
	./ms36lin > out.txt; [ $$? -eq 16 ]
	diff out.txt expected.txt && echo "testlinux: output agrees with expected.txt"

# bench: cycles per call of the lock/unlock, store, load and fence shapes (TSC, one core, indicative only: a VM
# gives noisy absolute numbers; compare the back ends and builds on the same machine).  Uses the objects in
# $(M3DIR), whichever back end built them.  "empty loop" is the cost of the loop; every other line includes a call.
BENCHSYMS = $(foreach s,Lock Unlock StRlx StRel StSeq LdAcq FnRlx FnSeq,--globalize-symbol=Hello__$(s))
bench: shim.o ex.o builtin.o bench/driver.c
	$(CC) -m32 -O1 -ffreestanding -nostdlib -fno-pie -fno-pic -fno-stack-protector -fcf-protection=none -c bench/driver.c -o bench-driver.o
	objcopy $(BENCHSYMS) $(HELLO) bench-hello.o
	$(LINUXLD) -o bench-run shim.o ex.o builtin.o bench-driver.o bench-hello.o $(filter-out $(HELLO),$(M3OBJS))
	./bench-run

# --------------------------------------------------------------------------- 3. controls
# ref: the C twin (ref/ref33.c) built for i686 by the host compiler and put through the same check.
# It must come out with no FAIL; that is what the rules were calibrated on.
REFFLAGS = -m32 -O1 -march=i686 -mno-sse -mno-mmx -ffreestanding -fno-pic -fno-pie \
           -fno-stack-protector -fcf-protection=none
ref33.o: ref/ref33.c
	$(CC) $(REFFLAGS) -c ref/ref33.c -o $@

ref: ref33.o
	./check33.sh -l ref33.dis ref33.o

# selftest: the checker must pass the twin and must FAIL the deliberately wrong bad33.s
bad33.o: ref/bad33.s
	$(AS) ref/bad33.s -o $@

selftest: ref33.o bad33.o
	./check33.sh -l ref33.dis ref33.o | tail -1
	./check33.sh -l ref33.dis ref33.o >/dev/null
	@n=`./check33.sh -l bad33.dis bad33.o | grep -c "^FAIL"`; \
	  if [ "$$n" -eq 7 ]; then echo "selftest: the 7 planted defects are all found"; \
	  else echo "selftest: expected 7 FAIL, saw $$n"; exit 1; fi

# mirror: the run-time tests (T1..T13) in C, on the host.  Tests the expectations, not m3x86.
mirror: ref/mirror33.c ref/ref33.c
	$(CC) -O1 -Iref ref/mirror33.c -o mirror33
	./mirror33 | diff - expected.txt && echo "mirror: the run-time tests agree with expected.txt"

# Llvm (not run here): m3neos -DTARGET=i686 -DM3_BACKEND=Llvm needs the llvm22api/llvm22host build; build it into a
# different directory, point M3DIR there and expect llc's symbol names to differ for "make check".

# regenerate src/Hello.m3 and ref/ref33.c
gen:
	./gen33.sh

clean:
	rm -rf bench-run *.o *.elf ms36lin out.txt dis33.txt dis33-*.txt check-*.txt out-*.txt ref33.dis bad33.dis mirror33 build-*.log i686

.PHONY: build test36 matrix bench check runm3 testm3 runlinux testlinux ref selftest mirror gen clean
