#!/bin/sh
# Test bench for the full card: every jumper setting for the bus speed, 8 to 32 MB, VGA off and on. Needs Icarus Verilog.
cd "$(dirname "$0")/../.."; mkdir -p build/full
S="full/sim/tb_full.v full/sim/board.v full/rtl/*.v isa/rtl/isa_master.v rtl/z2_janus.v rtl/z2_autoconfig.v rtl/janus_regs.v rtl/janus_ram.v"
for c in "1 0 0" "2 1 1" "3 0 2" "4 1 0" "4 1 1" "4 1 2" "1 1 2" "4 0 3"; do set -- $c
  iverilog -g2012 -P tb.BANKS=$1 -P tb.VGA=$2 -o build/full/tb.vvp $S || exit 1; echo "$(($1 * 8)) MB, VGA $2:"; vvp build/full/tb.vvp +speed=$3; done
