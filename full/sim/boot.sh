#!/bin/sh
# Self-test ROM, then the Bochs BIOS booting the test floppy, on the simulated card. Also needs nasm and curl.
# RAM=8, 16 or 24 simulates fewer memory chips than 32 MB. Set BIOS to a 64 KB BIOS file to try another one.
set -e
S=$(cd "$(dirname "$0")" && pwd); "$S/run.sh"; cd "$S/../../build/full/sim"
BIOS=${BIOS:-BIOS-bochs-legacy}
[ -f "$BIOS" ] || curl -sSfL -o "$BIOS" https://raw.githubusercontent.com/bochs-emu/Bochs/master/bochs/bios/BIOS-bochs-legacy
nasm -f bin -o selftest.bin "$S/selftest.asm"; nasm -f bin -o video.rom "$S/videorom.asm"; nasm -f bin -DWANT_MB=${RAM:-32} -o boot.img "$S/boottest.asm"
python3 "$S/mkimage.py" selftest.img F0000=selftest.bin; python3 "$S/mkimage.py" bios.img C0000=video.rom F0000="$BIOS"; python3 "$S/mkdisk.py" hd.img
obj/cosim selftest.img -ms 400 -wait "ALL TESTS PASSED"
FAST=1 obj/cosim bios.img -fd boot.img -hd hd.img -ms 3000 -wait "BOOT TESTS PASSED" -keys 23a31797399915951c9c -then goodbye
