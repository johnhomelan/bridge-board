#!/bin/sh
# Two real processors on the card: vAmiga's 68000 with a Kickstart (AROS, or your own) and tiny386 as the 486, each running half of a test
# (amiga/test.c, amiga/pc.asm). Every access of the 68000 to the card is a Zorro II cycle on the Verilog. Run run.sh first, or better simulation/setup.sh all.
# Needs git, cmake, gcc-m68k-linux-gnu and nasm. vAmiga (MPL) and its AROS ROMs are fetched, not included here; the first build takes half an hour.
# KICK=file and KICKEXT=file: another Kickstart and extension. ADF=file: another floppy, for example a Workbench. IMG=file: another flash image for the card.
# CARD="-fd file -wfd file": more for the card's simulation, such as a PC floppy.
# MODEL=A3000: another Amiga that vAmiga knows (68030, AmigaOS 3.x ROMs for it); the default is an A500 with 1 MB, which to the card is the same as an A2000.
# Z2CACHE=1: the 68030 may cache the card, as accelerators do. DCACHE=0x100 or 0: the test switches the data cache on or off first. JP2=1: that jumper is fitted.
# SLOWRAM=1536: KB of memory besides the 512 KB of chip RAM.
# SECONDS_=n Amiga seconds before a screenshot (build/full/amiga). NOLOCK=1 cuts LOCK#: the last test then fails.
set -e
S=$(cd "$(dirname "$0")" && pwd); O=$S/../../build/full; mkdir -p "$O/amiga"; O=$(cd "$O" && pwd); cd "$O/amiga"; X=m68k-linux-gnu
[ -n "$VAMIGA" ] || [ -d vAmiga ] || { git clone -q --depth 1 https://github.com/dirkwhoffmann/vAmiga.git; python3 "$S/amiga/patch_vamiga.py" vAmiga/Core; }
VA=${VAMIGA:-$PWD/vb/VAHeadless}; [ -x "$VA" ] || { mkdir -p vb; (cd vb; cmake -DCMAKE_BUILD_TYPE=Release ../vAmiga/Core; make -j2) > vb.log 2>&1; }
[ -n "$KICK" ] || { [ -d roms ] || git clone -q --depth 1 https://github.com/vAmigaWeb/vAmigaWeb.git roms; KICK=$PWD/roms/roms/aros-rom-20260820.bin; KICKEXT=$PWD/roms/roms/aros-ext-20260820.bin; }
nasm -f bin -o pc.bin "$S/amiga/pc.asm"; python3 "$S/mkimage.py" pc.img F0000=pc.bin
$X-as -m68000 -o b.o "$S/amiga/boot.s"; $X-objcopy -O binary b.o b.bin
$X-gcc -m68000 -mpcrel -Os -ffreestanding -fno-builtin -fno-toplevel-reorder -nostdlib -fomit-frame-pointer -Wl,-Ttext=0,--entry=_start ${DCACHE:+-DDCACHE=$DCACHE} -o t.elf "$S/amiga/test.c"
$X-objcopy -O binary -j .text -j .rodata -j .data t.elf t.bin; python3 "$S/amiga/mkadf.py" b.bin t.bin test.adf
M=; SR=${SLOWRAM:-512}     # MODEL=A3000: another machine that vAmiga knows; choosing it forgets the ROM, and its memory is the 32-bit kind
[ -z "$MODEL" ] || { SR=0; M=$(printf 'amiga init %s\nmem set MOBO_RAM 4096\nmem load rom %s\n%s' "$MODEL" "$KICK" "${KICKEXT:+mem load ext $KICKEXT
}")
M="$M
"; }
printf 'regression setup A500_ECS_1MB %s %s\nmem set SLOW_RAM %s\n%sdf0 insert %s\n%samiga power on\nwait %s\nscreenshot save shot\nshutdown\n' "$KICK" "$KICKEXT" "$SR" "$M" "${ADF:-$PWD/test.adf}" "${HDF:+hd0 attach $HDF
}" "${SECONDS_:-90}" > run.ini
export ZSOCK=$PWD/z.sock; rm -f "$ZSOCK"; VGA=1 NOISARAM=1 "$O/sim/obj/cosim" "${IMG:-pc.img}" -ms 600000 $CARD > card.log 2>&1 & C=$!
n=0; while [ ! -S "$ZSOCK" ] && [ $n -lt 200 ]; do sleep .3; n=$((n+1)); done
"$VA" run.ini | tee amiga.log || true
wait $C || { tail -5 card.log; exit 1; }
grep -q 'accesses' card.log && grep 'accesses' card.log; [ -n "$ADF" ] || grep -q 'AMIGA TESTS PASSED' amiga.log
