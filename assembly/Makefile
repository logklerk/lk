# LogKlerk (LK) Assembly CSV v0.0.6
AS      = as
LD      = ld
# -mx86-used-note=no : no .note.gnu.property (0x30 bytes, v0.0.6 layout goal 2)
ASFLAGS = --64 -mx86-used-note=no -g -I src
# -z noseparate-code : ELF header shares a page with .text (layout goal 1)
LDFLAGS = -z noexecstack -z relro -z now -z noseparate-code --build-id=none
MODS    = $(wildcard src/modules/*.asm)

all: lk
src/modules.inc: $(MODS) scripts/genmods.sh
	sh scripts/genmods.sh src/modules > $@.tmp && mv $@.tmp $@ || { rm -f $@.tmp; exit 1; }
lk.o: src/main.asm src/modules.inc $(MODS) assets/banner.txt
	$(AS) $(ASFLAGS) src/main.asm -o $@
lk: lk.o
	$(LD) $(LDFLAGS) -o $@ lk.o
layout: lk
	readelf -lW lk
# fails when page faults rise above the last release (scripts/pf_budget.txt)
pfcheck: lk
	sh scripts/pf_budget.sh ./lk
clean:
	rm -f lk lk.o src/modules.inc
.PHONY: all layout pfcheck clean
