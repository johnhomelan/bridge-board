#!/bin/sh
# Commodore's own janus.library and Binddrivers on the emulated Amiga, its pc.boot on the 486, both talking through the simulated card. Run run.sh, vga.sh and amiga.sh first.
# With COPY=PCJanus.zip as well (Commodore's PC disk), DOSServ is started, FreeDOS boots on the 486 and its AREAD and AWRITE copy files both ways.
# With DISK=1 too, the PC gets a hard disk that is a file on the Amiga's own: DOS on A: fills C: and makes it bootable, then a second run starts with no PC floppy at all.
# janus.sh AmigaJanus.adf: the "AmigaJanus 2.1" disk (janus.library 36.83), not included here; xdms turns a .dms into an .adf. Needs amitools (pip) and nasm.
set -e
S=$(cd "$(dirname "$0")" && pwd); O=$(cd "$S/../../build/full" && pwd); D=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); cd "$O/amiga"; X=m68k-linux-gnu; mkdir -p j
for f in Expansion/Janus.library Expansion/Janus.library.info PC/System/pc.boot PC/System/pc.boot.2386sx PC/System/2500prefs c/Binddrivers PC/Services/DOSServ PC/Services/DOSServ.info PC/Services/AutoLoad; do rm -f "j/$(basename $f)"; xdftool "$D" read "$f" "j/$(basename $f)"; done
$X-gcc -m68000 -mpcrel -Os -ffreestanding -fno-builtin -fno-delete-null-pointer-checks -fno-toplevel-reorder -nostdlib -fomit-frame-pointer ${COPY:+-DCOPY} ${DISK:+-DDISK} -Wl,-Ttext=0,--entry=_start -o jl.elf "$S/amiga/janlib.c"
$X-objcopy -O binary -j .text -j .rodata -j .data jl.elf jl.bin; python3 "$S/amiga/mkhunk.py" jl.bin 0x8000 j/janlib
printf 'c:Binddrivers\nc:janlib\n' > j/startup-sequence
# The preferences as PCPrefs writes them with a VGA card in the PC: the Janus colour and mono screens off (bits 4 and 3), the rest as on the disk
printf '\306\001' > j/2500prefs
AROS=1; [ -z "$KICK" ] || [ -n "$KICKEXT" ] || AROS=      # with a real Kickstart, which needs no extension ROM, Commodore's files are used as they are
[ -z "$COPY" ] || [ -z "$AROS" ] || python3 -c "
for n,o,k in (('Janus.library',b'services/autoload',b' >NIL: <NIL:'),('AutoLoad',b'Services/%s',b' <NIL: >NIL:')):      # they redirect twice, 'run >NIL: x >NIL:', which AROS's shell refuses (217)
    d=open('j/'+n,'rb').read(); assert o+k in d; open('j/'+n,'wb').write(d.replace(o+k,o+b' '*len(k)))"
rm -f jtest.adf; xdftool jtest.adf create + format JanusTest + boot install boot1x + makedir c + makedir s + makedir pc + makedir pc/system + makedir expansion + makedir libs + makedir devs + makedir l
xdftool jtest.adf write j/Binddrivers c/Binddrivers + write j/janlib c/janlib + write j/startup-sequence s/startup-sequence + write j/Janus.library expansion/janus.library + write j/Janus.library.info expansion/janus.library.info \
  + write j/pc.boot pc/system/pc.boot + write j/pc.boot.2386sx pc/system/pc.boot.2386sx + write j/2500prefs pc/system/2500prefs
[ -z "$DCACHE" ] || { sh "$S/amiga/mklib.sh" "$S/amiga/dcache.c" j/dcache; printf 'c:dcache\nc:Binddrivers\nc:janlib\n' > j/ss2; xdftool jtest.adf write j/dcache c/dcache + delete s/startup-sequence + write j/ss2 s/startup-sequence; }     # the 68030's data cache on
[ -n "$AROS" ] || { sh "$S/amiga/mklib.sh" "$S/amiga/icon.c" j/icon.library; xdftool jtest.adf write j/icon.library libs/icon.library; }
[ -z "$COPY" ] || {
  printf 'Hello from the Amiga.\nThis is line two.\n' > j/hello.txt; python3 -c "import sys;x=1;b=bytearray()
for i in range(5000): x=x*69069+1&0xffffffff; b.append(x>>24)
open('j/data.bin','wb').write(b)"
  [ -z "$AROS" ] || { $X-gcc -m68000 -mpcrel -Os -ffreestanding -nostdlib -Wl,-Ttext=0,--entry=_start -o run.elf "$S/amiga/run.c"; $X-objcopy -O binary -j .text run.elf run.bin; python3 "$S/amiga/mkhunk.py" run.bin 0 j/run; xdftool jtest.adf write j/run c/run; }
  xdftool jtest.adf makedir pc/services + write j/DOSServ pc/services/DOSServ + write j/DOSServ.info pc/services/DOSServ.info + write j/AutoLoad pc/services/AutoLoad + write j/hello.txt hello.txt + write j/data.bin data.bin
  export MTOOLS_SKIP_CHECK=1; Z=$O/dos; [ -d "$Z/k" ] || unzip -qo "$Z/k.zip" -d "$Z/k"; [ -d "$Z/c" ] || unzip -qo "$Z/c.zip" -d "$Z/c"; rm -rf jpc; mkdir jpc; unzip -qoj "$COPY" -d jpc
  nasm -f bin -DSECTORS=$(( ($(stat -c %s "$Z/k/bin/kernel.sys") + 511) / 512 )) -o jboot.bin "$S/dosboot.asm"; rm -f jfd.img; mformat -C -i jfd.img -f 1440 -v JANUSPC ::
  dd if=jboot.bin of=jfd.img conv=notrunc bs=1 count=3 2>/dev/null; dd if=jboot.bin of=jfd.img conv=notrunc bs=1 skip=62 seek=62 2>/dev/null
  python3 -c "import sys;d=bytearray(open(sys.argv[1],'rb').read());i=d.find(b'CONFIG');d[i+10]=0;open('jkernel.sys','wb').write(d)" "$Z/k/bin/kernel.sys"          # no two seconds for F5 and F8
  printf 'FILES=20\r\nBUFFERS=10\r\nSHELL=A:\\COMMAND.COM A:\\ /E:512 /P\r\n' > config.sys; printf 'Hello from the PC.\r\nLine two, with a carriage return.\r\n' > pc.txt; printf 'done\r\n' > done.txt
  printf '@echo off\r\naread JanusTest:hello.txt a:\\hello.txt\r\naread JanusTest:data.bin a:\\data.bin /b\r\nawrite a:\\pc.txt JanusTest:pc.txt\r\nawrite a:\\data.bin JanusTest:data2.bin /b\r\nawrite a:\\done.txt JanusTest:done.txt\r\ndir a:\\*.txt\r\necho All copied\r\n' > autoexec.bat
  mcopy -i jfd.img jkernel.sys ::KERNEL.SYS; mcopy -i jfd.img "$Z/c/xmsswap/command.com" ::COMMAND.COM; mcopy -i jfd.img jpc/AREAD.EXE jpc/AWRITE.EXE config.sys autoexec.bat pc.txt done.txt ::
  [ -z "$DISK" ] || {
    nasm -f bin -o mbr.bin "$S/janusmbr.asm"; python3 "$S/janusdisk.py" mbr.bin drivec 4 17 120; mformat -i drivec@@9216 -h 4 -s 17 -H 17 -T 8143 -v AMIGADISK ::; cat j/data.bin j/data.bin j/data.bin j/data.bin > host.bin
    printf 'FILES=20\r\nBUFFERS=10\r\nSHELL=C:\\COMMAND.COM C:\\ /E:512 /P\r\n' > config.c; printf 'Written by DOS started from the Amiga.\r\n' > fromc.txt
    printf '@echo off\r\nver\r\ncopy c:\\back.bin c:\\third.bin\r\nawrite c:\\fromc.txt JanusTest:done.txt\r\ndir c:\\\r\n' > autoexec.c
    mcopy -i drivec@@9216 host.bin ::HOST.BIN; mcopy -i jfd.img "$Z/k/bin/sys.com" config.c autoexec.c fromc.txt ::
    printf '@echo off\r\nsys a: c:\r\ncopy a:\\command.com c:\\\r\ncopy a:\\config.c c:\\config.sys\r\ncopy a:\\autoexec.c c:\\autoexec.bat\r\ncopy a:\\awrite.exe c:\\\r\ncopy a:\\fromc.txt c:\\\r\ncopy c:\\host.bin a:\\\r\ncopy a:\\host.bin c:\\back.bin\r\ndir c:\\\r\nawrite a:\\done.txt JanusTest:done.txt\r\n' > autoexec.bat
    mcopy -oi jfd.img autoexec.bat ::; printf 'PCDrive:drivec\n' > aboot.ctrl; xdftool jtest.adf write aboot.ctrl pc/system/aboot.ctrl
    rm -f jdisk.hdf; rdbtool jdisk.hdf create chs=330,2,32 + init + add size=100% name=DH0 dostype=ffs bootable=0 > /dev/null; xdftool jdisk.hdf open part=DH0 + format PCDrive ffs + write drivec drivec; HDF=$PWD/jdisk.hdf; export HDF; }
  CARD="-fd $PWD/jfd.img -wfd $PWD/jfd2.img"; SLOWRAM=1536; export CARD SLOWRAM; SECONDS_=${SECONDS_:-900}; }
nasm -f bin -o janusrom.bin "$S/../bios/janusrom.asm"; python3 "$S/mkimage.py" janus.img C0000="${VGABIOS:-$O/sim/VGABIOS-lgpl-latest.bin}" C8000=janusrom.bin F0000="${BIOS:-$O/sim/BIOS-bochs-legacy}"
ADF=$PWD/jtest.adf IMG=$PWD/janus.img SECONDS_=${SECONDS_:-120} FAST=1 "$S/amiga.sh"
grep -a 'JANUS LIBRARY TESTS PASSED' amiga.log
if [ -n "$DISK" ]; then
  back() { rm -f drivec.out; xdftool hd0.out.hdf open part=DH0 + read drivec drivec.out; rm -f back.out; mcopy -no -i drivec.out@@9216 "::$1" back.out; cmp host.bin back.out; mdir -i drivec.out@@9216 ::; }
  back BACK.BIN; echo "PASS: DOS filled the hard disk that the Amiga keeps"
  cp card.log card1.log; mv hd0.out.hdf jdisk2.hdf; HDF=$PWD/jdisk2.hdf ADF=$PWD/jtest.adf IMG=$PWD/janus.img CARD= FAST=1 "$S/amiga.sh"; grep -a 'JANUS LIBRARY TESTS PASSED' amiga.log
  back THIRD.BIN; xdftool df0.out.adf read done.txt done.out; grep -q 'started from the Amiga' done.out; echo "PASS: the PC started from it, with no floppy of its own"; exit 0
fi
[ -z "$COPY" ] || { rm -f hello.out data.out; mcopy -no -i jfd2.img ::HELLO.TXT hello.out; mcopy -no -i jfd2.img ::DATA.BIN data.out; cmp j/data.bin data.out; sed 's/$/\r/' j/hello.txt | cmp - hello.out; echo "PASS: the PC's floppy has both files, line ends converted"; }
