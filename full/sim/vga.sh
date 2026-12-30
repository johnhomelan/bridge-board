#!/bin/sh
# The VGA: the LGPL VGA BIOS sets every mode on the simulated card, a boot floppy draws, and each read and each
# picture is compared with tiny386's VGA. Pictures go to build/full/sim/shots. VGABIOS names the ROM file.
set -e
S=$(cd "$(dirname "$0")" && pwd); "$S/run.sh"; cd "$S/../../build/full/sim"; mkdir -p shots
BIOS=${BIOS:-BIOS-bochs-legacy}; VGABIOS=${VGABIOS:-VGABIOS-lgpl-latest.bin}; U=https://raw.githubusercontent.com/bochs-emu/Bochs/master/bochs/bios
[ -f "$BIOS" ] || curl -sSfL -o "$BIOS" $U/BIOS-bochs-legacy
[ -f "$VGABIOS" ] || curl -sSfL -o "$VGABIOS" $U/VGABIOS-lgpl/VGABIOS-lgpl-latest.bin
nasm -f bin -o vgatest.img "$S/vgatest.asm"; python3 "$S/mkimage.py" vga.img C0000="$VGABIOS" F0000="$BIOS"
[ "$1" = vesa ] && { shift; nasm -f bin -o vesatest.img "$S/vesatest.asm"; VGA=1 FAST=1 SHOTS=shots exec obj/cosim vga.img -fd vesatest.img -ms ${MS:-6000} -wait "VESA TESTS DONE" "$@"; }
VGA=1 FAST=1 SHOTS=shots obj/cosim vga.img -fd vgatest.img -ms ${MS:-6000} -wait "VGA TESTS DONE" "$@"
