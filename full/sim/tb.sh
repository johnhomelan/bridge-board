#!/bin/sh
# Test bench for the full card: every jumper setting for the bus speed, 8 to 32 MB, VGA off (0), on (1), on with a BIOS at E0000 too (2), in a Zorro II slot (0), a Zorro III slot (1), a Zorro III slot with the jumper for Zorro II (2). Needs Icarus Verilog.
cd "$(dirname "$0")/../.."; mkdir -p build/full
S="full/sim/tb_full.v full/sim/board.v $(ls full/rtl/*.v | grep -v video_top) isa/rtl/isa_master.v rtl/janus_regs.v rtl/janus_ram.v"
for c in "1 0 0 1" "2 1 1 0" "3 0 2 1" "4 1 0 0" "4 1 1 1" "4 1 2 1" "1 1 2 0" "4 0 3 2" "1 2 1 0"; do set -- $c
  iverilog -g2012 -P tb.BANKS=$1 -P tb.VGA=$2 -P tb.Z3=$4 -o build/full/tb.vvp $S || exit 1; echo "$(($1 * 8)) MB, VGA $2, Zorro $4:"; vvp build/full/tb.vvp +speed=$3; done
# the two FPGAs load from their own flash and may wake in either order (nanoseconds late: CPU, bridge)
for c in "200000 0 1" "900000 0 0" "1300000 0 0" "0 9000 0" "0 20000 1"; do set -- $c
  iverilog -g2012 -P tb.VGA=1 -P tb.TC=$1 -P tb.TB=$2 -P tb.Z3=$3 -o build/full/tb.vvp $S || exit 1; echo "CPU FPGA $1 ns late, bridge $2 ns late:"; vvp build/full/tb.vvp +speed=2; done
