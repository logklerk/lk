AS=as
LD=ld
SRC=$(wildcard src/*.asm src/core/* src/config/* src/modules/*.asm src/assets/*)
all: lk
src/modules.inc: $(wildcard src/modules/*.asm) scripts/genmods.sh
	sh scripts/genmods.sh src/modules > $@
lk.o: src/modules.inc $(SRC)
	$(AS) --64 -mx86-used-note=no -g -I src src/main.asm -o $@
lk: lk.o
	$(LD) -z noexecstack -z relro -z now -z noseparate-code --build-id=none -o $@ $<
clean:
	rm -f lk lk.o src/modules.inc
.PHONY: all clean
