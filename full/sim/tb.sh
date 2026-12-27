#!/bin/sh
# Test bench for the full card, at every jumper setting for the bus speed and with 8, 16, 24 and 32 MB. Needs Icarus Verilog.
cd "$(dirname "$0")/../.."; mkdir -p build/full
S="full/sim/tb_full.v full/sim/board.v full/rtl/*.v isa/rtl/isa_master.v rtl/z2_janus.v rtl/z2_autoconfig.v rtl/janus_regs.v rtl/janus_ram.v"
for b in 1 2 3 4; do iverilog -g2012 -P tb.BANKS=$b -o build/full/tb_$b.vvp $S || exit 1; echo "$((b * 8)) MB:"; vvp build/full/tb_$b.vvp +speed=$((b - 1)); done
echo "8 MB:"; for s in 1 2 3; do vvp build/full/tb_1.vvp +speed=$s; done; echo "32 MB:"; for s in 0 1 2; do vvp build/full/tb_4.vvp +speed=$s; done
