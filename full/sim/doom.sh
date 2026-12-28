#!/bin/sh
# Doom on the simulated card: a DOS extender (DOS/4GW), 32-bit protected mode, and unchained 256 colours (mode X) through to the Pico's picture.
# doom.sh DIR [play]: DIR holds DOOM.EXE and DOOM1.WAD, which are not in this repository. Run vga.sh, dos.sh and emm.sh first.
#   without play: HIMEM only, and the first TICS (70) tics of the game's own first demo, as fast as they will go
#   play: JEMM386 as well (Doom then runs under it by VCPI), and the Amiga's keyboard walks, shoots and quits
# Every SHOTEVERY ms the picture is compared with the reference VGA's, in build/full/doom/shots. An hour or so each.
set -e
S=$(cd "$(dirname "$0")" && pwd); O=$(cd "$S/../../build/full" && pwd); G=$(cd "$1" && pwd); P=$2; mkdir -p "$O/doom/shots"; cd "$O/doom"; export MTOOLS_SKIP_CHECK=1
HIMEMX=${HIMEMX:-$O/emm/HimemX/HimemX.exe}; JEMM386=${JEMM386:-$O/emm/Jemm/build/JEMM386/JEMM386.EXE}; F=$O/dos/fdboot.bin
# the demo cut short, and a 10 MB disk with one FAT16 partition
python3 - "$G/DOOM1.WAD" ${TICS:-70} <<'P'
import struct,sys
w=open(sys.argv[1],'rb').read(); n,o=struct.unpack('<II',w[4:12]); t=int(sys.argv[2])
for i in range(n):
    p,s,name=struct.unpack('<II8s',w[o+16*i:o+16*i+16])
    if name.rstrip(b'\0')==b'DEMO1': d=w[p:p+s]
open('SHORT.LMP','wb').write(d[:13+4*t]+b'\x80')
s=20*16*63; m=bytearray(512); m[446:462]=bytes([0x80,1,1,0,6,15,63,19])+struct.pack('<II',63,s-63); m[510:]=b'\x55\xaa'
open('hd.img','wb').write(m+bytes(512*(s-1)))
P
mformat -i hd.img@@32256 -T $((20*16*63-63)) -h 16 -s 63 -H 63 -c 4 -v DOOM ::
mcopy -i hd.img@@32256 "$G/DOOM.EXE" "$G/DOOM1.WAD" SHORT.LMP ::
rm -f fd.img; mformat -C -i fd.img -f 1440 -v DOOMBOOT ::
dd if="$F" of=fd.img conv=notrunc bs=1 count=3 2>/dev/null; dd if="$F" of=fd.img conv=notrunc bs=1 skip=62 seek=62 2>/dev/null
D='DOS=HIGH'; A='-timedemo short'
if [ -n "$P" ]; then D='DEVICE=A:\JEMM386.EXE X=D000-DFFF I=E000-EFFF FRAME=E000
DOS=HIGH,UMB'; A='-skill 3 -warp 1 1'; export GKEYS=${GKEYS:-2300:48,3300:c8,3400:1d,3700:9d,4300:44,4350:c4,4900:15,4950:95}; fi
printf 'DEVICE=A:\\HIMEMX.EXE\n%s\nFILES=30\nBUFFERS=20\nSHELL=A:\\COMMAND.COM A:\\ /E:512 /P\n' "$D" | sed 's/$/\r/' > config.sys
printf '@echo off\r\nc:\r\ndoom %s\r\necho Doom has ended\r\n' "$A" > autoexec.bat
mcopy -i fd.img "$O/emm/kernel.sys" ::KERNEL.SYS; mcopy -i fd.img "$O/dos/c/xmsswap/command.com" ::COMMAND.COM
mcopy -i fd.img "$HIMEMX" ::HIMEMX.EXE; mcopy -i fd.img "$JEMM386" ::JEMM386.EXE; mcopy -i fd.img config.sys autoexec.bat ::
[ -n "$IMGONLY" ] || VGA=1 FAST=1 NOISARAM=1 SHOTS=shots SHOTEVERY=${SHOTEVERY:-300} "$O/sim/obj/cosim" "$O/sim/vga.img" -fd fd.img -hd hd.img -ms ${MS:-40000} -wait "Doom has ended"
