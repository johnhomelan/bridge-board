#!/bin/sh
# Test bench for the full card, at all four 386 speeds (or: tb.sh 2). Needs Icarus Verilog.
cd "$(dirname "$0")/../.."; mkdir -p build/full
iverilog -g2012 -o build/full/tb_full.vvp full/sim/tb_full.v full/sim/board.v full/rtl/*.v isa/rtl/isa_master.v rtl/z2_janus.v rtl/z2_autoconfig.v rtl/janus_regs.v rtl/janus_ram.v || exit 1
for s in ${1:-0 1 2 3}; do vvp build/full/tb_full.vvp +speed=$s; done
