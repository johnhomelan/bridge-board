#!/bin/sh
# simulation/test.sh name ...: runs tests one after another; logs go to build/full/logs. Run setup.sh first (setup.sh all for amiga and janus).
H=$(cd "$(dirname "$0")" && pwd); R=$(dirname "$H"); S=$R/full/sim; L=$R/build/full/logs; F=$H/files; mkdir -p "$L"
[ $# -gt 0 ] || { cat <<X
bench    every bus cycle and memory size against models of the 486, Zorro and ISA      10 minutes
timing   the same with real chip and track delays, slow and fast; needs build.sh        5 minutes
faults   plants 39 faults: does the bench notice?                                       an hour
boot     self-test ROM, PC BIOS, both disks, DMA, keyboard                              2 minutes
vga      every video mode against a second VGA                                          5 minutes
dos      FreeDOS from floppy and hard disk                                              10 minutes
emm      HIMEM and EMM386 (fetches and builds Jemm)                                     5 minutes
amiga    68000 under Kickstart and 486 together: memory, interrupts, locks              5 minutes
janus    Commodore's janus.library and pc.boot; needs files/AmigaJanus21-3683.dms       10 minutes
copy     DOS and Commodore's AREAD, AWRITE copy files both ways; needs files/PCJanus.zip too  20 minutes
disk     the Amiga keeps the PC's hard disk: DOS fills it, then starts from it; same files   an hour
doom     needs files/DOOM.EXE and DOOM1.WAD                                             two hours
X
exit; }
[ -f "$H/env.sh" ] || { echo "run simulation/setup.sh first"; exit 2; }; . "$H/env.sh"; bad=0
[ -f "$F/kick.rom" ] && { KICK=$F/kick.rom; KICKEXT=; export KICK KICKEXT; }
j() { D=$F/AmigaJanus21-3683.adf; [ -f "$D" ] || { [ -f "$F/AmigaJanus21-3683.dms" ] || { echo "put AmigaJanus21-3683.dms into simulation/files"; return 1; }; (cd "$F" && xdms -q u AmigaJanus21-3683.dms); }; "$S/janus.sh" "$D"; }
jp() { [ -f "$F/PCJanus.zip" ] || { echo "put PCJanus.zip into simulation/files"; return 1; }; COPY=$F/PCJanus.zip ZCAP=0.5 j; }
jd() { DISK=1 jp; }
vgaimg() { [ -f "$R/build/full/sim/vga.img" ] || "$S/vga.sh" > /dev/null; }
for t in "$@"; do echo "== $t"
  case $t in bench) c=$S/tb.sh;; timing) c=$S/timing.sh;; faults) c="python3 $S/faults.py";; boot) c=$S/boot.sh;; vga) c=$S/vga.sh;; dos) c=$S/dos.sh;; emm) c=$S/emm.sh;; amiga) c=$S/amiga.sh;; janus) c=j;; copy) c=jp;; disk) c=jd;; doom) vgaimg; c="$S/doom.sh $F";; *) echo "no such test"; bad=1; continue;; esac
  $c > "$L/$t.log" 2>&1; r=$?; grep -aE 'PASS|FAIL|MISSED|^ok|TESTS|put ' "$L/$t.log" | tail -25; if [ $r = 0 ] && ! grep -aqE '^FAIL|MISSED' "$L/$t.log"; then echo "$t passed"; else echo "$t FAILED, see $L/$t.log"; bad=1; fi
done; exit $bad
