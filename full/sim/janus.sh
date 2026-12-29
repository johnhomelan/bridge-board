#!/bin/sh
# Commodore's own janus.library and Binddrivers on the emulated Amiga, its pc.boot on the 486, both talking through the simulated card. Run run.sh, vga.sh and amiga.sh first.
# janus.sh AmigaJanus.adf: the "AmigaJanus 2.1" disk (janus.library 36.83), not included here; xdms turns a .dms into an .adf. Needs amitools (pip) and nasm.
set -e
S=$(cd "$(dirname "$0")" && pwd); O=$(cd "$S/../../build/full" && pwd); D=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); cd "$O/amiga"; X=m68k-linux-gnu; mkdir -p j
for f in Expansion/Janus.library Expansion/Janus.library.info PC/System/pc.boot PC/System/pc.boot.2386sx PC/System/2500prefs c/Binddrivers; do rm -f "j/$(basename $f)"; xdftool "$D" read "$f" "j/$(basename $f)"; done
$X-gcc -m68000 -mpcrel -Os -ffreestanding -fno-builtin -fno-toplevel-reorder -nostdlib -fomit-frame-pointer -Wl,-Ttext=0,--entry=_start -o jl.elf "$S/amiga/janlib.c"
$X-objcopy -O binary -j .text -j .rodata -j .data jl.elf jl.bin; python3 "$S/amiga/mkhunk.py" jl.bin 0x3000 j/janlib
printf 'c:Binddrivers\nc:janlib\n' > j/startup-sequence
# The preferences as PCPrefs writes them with a VGA card in the PC: the Janus colour and mono screens off (bits 4 and 3), the rest as on the disk
printf '\306\001' > j/2500prefs
rm -f jtest.adf; xdftool jtest.adf create + format JanusTest + boot install boot1x + makedir c + makedir s + makedir pc + makedir pc/system + makedir expansion + makedir libs + makedir devs + makedir l
xdftool jtest.adf write j/Binddrivers c/Binddrivers + write j/janlib c/janlib + write j/startup-sequence s/startup-sequence + write j/Janus.library expansion/janus.library + write j/Janus.library.info expansion/janus.library.info \
  + write j/pc.boot pc/system/pc.boot + write j/pc.boot.2386sx pc/system/pc.boot.2386sx + write j/2500prefs pc/system/2500prefs
nasm -f bin -o janusrom.bin "$S/../bios/janusrom.asm"; python3 "$S/mkimage.py" janus.img C0000="${VGABIOS:-$O/sim/VGABIOS-lgpl-latest.bin}" C8000=janusrom.bin F0000="${BIOS:-$O/sim/BIOS-bochs-legacy}"
ADF=$PWD/jtest.adf IMG=$PWD/janus.img SECONDS_=${SECONDS_:-120} FAST=1 "$S/amiga.sh"
grep -a 'JANUS LIBRARY TESTS PASSED' amiga.log
