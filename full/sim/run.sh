#!/bin/sh
# Builds the co-simulation. Needs verilator 5, g++, python3, git. tiny386 (BSD) is fetched, not included here.
# RAM is the memory fitted in MB: 8, 16, 24 or 32 (the default).
set -e; B=$(( ${RAM:-32} / 8 ))
cd "$(dirname "$0")/../.."; O=build/full/sim; mkdir -p $O
T=${TINY386:-$O/tiny386}; [ -d "$T" ] || git clone -q https://github.com/hchunhui/tiny386 "$T"
python3 full/sim/patch386.py "$T/i386.c" $O/i386_bus.c; cp "$T/i386.h" "$T/fpu.h" "$T/i386ins.def" $O/ 2>/dev/null || true; cp "$T"/*.inc "$T"/*.def "$T"/amd64.h $O/ 2>/dev/null || true
gcc -O2 -w -I$O -c $O/i386_bus.c -o $O/i386_bus.o
cp "$T"/vga.[ch] "$T"/vgafont.c "$T"/pci.h $O/; gcc -O2 -w -DBPP=32 -DFULL_UPDATE -I$O -c $O/vga.c -o $O/vga_ref.o; gcc -O2 -w -c $O/vgafont.c -o $O/vgafont.o; gcc -O2 -Wall -c full/pico/vga_core.c -o $O/vga_core.o
R=$PWD; verilator --cc --exe --build -j 2 -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-lint -Wno-style -Wno-SIDEEFFECT -Wno-MULTIDRIVEN --public-flat-rw -GBANKS=$B -CFLAGS "-DNBANKS=$B -O2 -w -I$R/$O" \
  --Mdir $O/obj --top-module board full/sim/board.v full/rtl/*.v isa/rtl/isa_master.v rtl/z2_janus.v rtl/z2_autoconfig.v rtl/janus_regs.v rtl/janus_ram.v $R/full/sim/cosim.cpp $R/$O/i386_bus.o $R/$O/vga_ref.o $R/$O/vgafont.o $R/$O/vga_core.o -LDFLAGS "-lm" -o cosim > $O/build.log 2>&1 || { grep -E "rror" $O/build.log | head -20; exit 1; }
