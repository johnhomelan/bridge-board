#!/bin/sh
# Boots FreeDOS on the simulated card: from floppy, tests both disks, makes the hard disk bootable with SYS, then boots from
# it. Run boot.sh first. Needs mtools, unzip, curl. The FreeDOS kernel (ke2045) and FreeCOM (0.86) are fetched from
# the project's releases (GPL), not included here.
set -e
S=$(cd "$(dirname "$0")" && pwd); O=$S/../../build/full; mkdir -p "$O/dos"; cd "$O/dos"; export MTOOLS_SKIP_CHECK=1
G=https://github.com/FDOS
[ -f k.zip ] || curl -sSfL -o k.zip $G/kernel/releases/download/ke2045/ke2045_86f16.zip
[ -f c.zip ] || curl -sSfL -o c.zip $G/freecom/releases/download/com086/English.zip
unzip -qo k.zip -d k; unzip -qo c.zip -d c
N=$(( ($(stat -c %s k/bin/kernel.sys) + 511) / 512 ))
nasm -f bin -DSECTORS=$N -o fdboot.bin "$S/dosboot.asm"; nasm -f bin -o mbr.bin "$S/mbr.asm"
rm -f fd.img hd.img; mformat -C -i fd.img -f 1440 -v FDTEST ::
dd if=fdboot.bin of=fd.img conv=notrunc bs=1 count=3 2>/dev/null; dd if=fdboot.bin of=fd.img conv=notrunc bs=1 skip=62 seek=62 2>/dev/null
dd if=/dev/zero of=hd.img bs=512 count=8064 2>/dev/null; dd if=mbr.bin of=hd.img conv=notrunc 2>/dev/null
mformat -i hd.img@@32256 -T 8001 -h 16 -s 63 -H 63 -c 4 -v HDTEST ::
printf 'FILES=20\r\nBUFFERS=10\r\nSHELL=A:\\COMMAND.COM A:\\ /E:512 /P\r\n' > config.sys
cat > auto.txt <<'B'
@echo off
echo Welcome to FreeDOS on the bridgeboard
ver
echo made by DOS > c:\made.txt
copy a:\sys.com c:\copy1.com > nul
copy c:\copy1.com c:\copy2.com > nul
copy c:\copy2.com a:\back.com > nul
md c:\sub
for %%f in (1 2 3) do echo file %%f > c:\sub\f%%f.txt
del c:\sub\f2.txt
dir c:\ /w
sys a: c:
copy a:\hdauto.txt c:\autoexec.bat > nul
echo Batch file finished
B
printf '@echo off\r\necho Started from the hard disk\r\ntype c:\\made.txt\r\ndir c:\\sub /b\r\necho Hard disk batch finished\r\n' > hdauto.txt
sed 's/$/\r/' auto.txt > autoexec.bat
mcopy -i fd.img k/bin/kernel.sys ::KERNEL.SYS; mcopy -i fd.img c/xmsswap/command.com ::COMMAND.COM; mcopy -i fd.img k/bin/sys.com config.sys autoexec.bat hdauto.txt ::
C="$O/sim/obj/cosim $O/sim/bios.img"
# the Amiga types "dir /w" at the prompt
echo; FAST=1 $C -fd fd.img -hd hd.img -ms ${MS:-15000} -wait "Batch file finished" -keys 20a01797139339b935b511911c9c -then "FDTEST" -wfd fd2.img -whd hd2.img
# what DOS wrote, checked from outside
mcopy -no -i hd2.img@@32256 ::COPY1.COM ::COPY2.COM ::MADE.TXT ::KERNEL.SYS .; mcopy -no -i fd2.img ::BACK.COM .
for f in COPY1.COM COPY2.COM BACK.COM; do cmp $f k/bin/sys.com; done; cmp KERNEL.SYS k/bin/kernel.sys && echo "PASS: files on both disks are right"
# no floppy this time; the Amiga types "vol"
echo; FAST=1 $C -hd hd2.img -ms ${MS:-15000} -wait "Hard disk batch finished" -keys 2faf189826a61c9c -then "HDTEST"
