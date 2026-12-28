#!/bin/sh
# HIMEM and EMM386 on the simulated card: FreeDOS with HimemX and JEMM386, then memtest.asm. Run boot.sh and dos.sh first (they make the
# simulation and fetch DOS). JEMM386=file and HIMEMX=file name the two programs; without them they are built from their author's source
# (needs git, gcc, make). JEMMOPT: options for JEMM386, by default the Janus buffer kept out of its way.
set -e
S=$(cd "$(dirname "$0")" && pwd); O=$S/../../build/full; mkdir -p "$O/emm"; cd "$O/emm"; export MTOOLS_SKIP_CHECK=1
if [ -z "$JEMM386" ] || [ -z "$HIMEMX" ]; then
  mkdir -p bin; export PATH=$PWD/bin:$PATH; G=https://github.com/Baron-von-Riedesel
  for r in JWasm jwlink Jemm HimemX; do [ -d $r ] || git clone -q --depth 1 $G/$r.git; done
  [ -x bin/jwasm ] || { make -C JWasm -f GccUnix.mak > jw.log 2>&1; cp JWasm/build/GccUnixR/jwasm bin/; }
  [ -x bin/jwlink ] || { make -C jwlink -f GccUnix.mak > jl.log 2>&1; cp jwlink/build/jwlinkLR/jwlink bin/; }
  for d in Jemm/Include Jemm/src; do (cd $d; for f in *; do l=$(echo "$f"|tr A-Z a-z); [ -e "$l" ] || ln -s "$f" "$l"; done); done
  (cd Jemm; mkdir -p build/JEMM386 build/JEMMEX; make -f Linux.mak > ../jemm.log 2>&1); (cd HimemX; jwasm -nologo -mz -Sg -Sn -Fo=HimemX.exe HimemX.asm > /dev/null)
  JEMM386=Jemm/build/JEMM386/JEMM386.EXE; HIMEMX=HimemX/HimemX.exe
fi
D=$O/dos; F=$D/fdboot.bin
# A20OFF=1: DOS starts with A20 off, so that HIMEM has to switch it itself
if [ -n "$A20OFF" ]; then F=fdboot.bin; nasm -f bin -DA20OFF -DSECTORS=$(( ($(stat -c %s "$D/k/bin/kernel.sys") + 511) / 512 )) -o $F "$S/dosboot.asm"; fi
nasm -f bin -o memtest.com "$S/memtest.asm"
python3 -c "import struct;open('test.dat','wb').write(struct.pack('<8192H',*((0x701+i*0x1235)&0xffff for i in range(8192))))"
rm -f fd.img; mformat -C -i fd.img -f 1440 -v EMMTEST ::
dd if="$F" of=fd.img conv=notrunc bs=1 count=3 2>/dev/null; dd if="$F" of=fd.img conv=notrunc bs=1 skip=62 seek=62 2>/dev/null
printf 'DEVICE=A:\\HIMEMX.EXE\r\nDEVICE=A:\\JEMM386.EXE %s\r\nDOS=HIGH,UMB\r\nFILES=20\r\nBUFFERS=10\r\nSHELL=A:\\COMMAND.COM A:\\ /E:512 /P\r\n' "${JEMMOPT-X=D000-DFFF I=E000-EFFF FRAME=E000}" > config.sys
printf '@echo off\r\nmemtest\r\necho Back in DOS\r\n' > autoexec.bat
# the kernel, without its two seconds for F5 and F8
python3 -c "import sys;d=bytearray(open(sys.argv[1],'rb').read());i=d.find(b'CONFIG');d[i+10]=0;open('kernel.sys','wb').write(d)" "$D/k/bin/kernel.sys"
mcopy -i fd.img kernel.sys ::KERNEL.SYS; mcopy -i fd.img "$D/c/xmsswap/command.com" ::COMMAND.COM; mcopy -i fd.img "$HIMEMX" ::HIMEMX.EXE; mcopy -i fd.img "$JEMM386" ::JEMM386.EXE
mcopy -i fd.img memtest.com test.dat config.sys autoexec.bat ::
NOISARAM=1 FAST=1 "$O/sim/obj/cosim" "${IMG:-$O/sim/bios.img}" -fd fd.img -ms ${MS:-20000} -wait "MEMTEST FINISHED" -then "Back in DOS" "$@"
