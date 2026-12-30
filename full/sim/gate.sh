#!/bin/sh
# The bench again, on what Yosys made of the Verilog: the cells that go into the FPGAs. Needs Yosys and Icarus Verilog. An hour a run with the VGA (VGA=1, the default),
# twenty minutes without (VGA=0).
# Two lengths are cut for the simulation, as in tb.sh: the BIOS image (1 KB) and the ISA reset pulse.
echo "This one still knows only the card with two FPGAs (commit 2550314): it needs the pins and tracks of the new board."; exit 1
set -e
cd "$(dirname "$0")/../.."; mkdir -p build/full/gate
Y=$(command -v yosys || command -v yowasp-yosys); G=build/full/gate
CPU="full/rtl/fpga_cpu.v full/rtl/vga.v full/rtl/clocks.v full/rtl/chipset.v full/rtl/link.v full/rtl/pit8254.v full/rtl/pic8259.v full/rtl/dma8237.v full/rtl/rtc_cmos.v full/rtl/kbc8042.v"
BR="full/rtl/fpga_bridge.v full/rtl/vga.v full/rtl/link.v full/rtl/isa_scan.v isa/rtl/isa_master.v rtl/z2_janus.v rtl/z2_autoconfig.v rtl/janus_regs.v rtl/janus_ram.v"
KEEP="setattr -set keep 1 w:isa_irq w:banks w:irq"
$Y -q -p "read_verilog -DSYNTHESIS $CPU; chparam -set ROM_BYTES 1024 fpga_cpu; synth_ecp5 -top fpga_cpu; write_verilog -noattr $G/cpu.v" > $G/cpu.log 2>&1
$Y -q -p "read_verilog -DSYNTHESIS $BR; chparam -set RESET_CLKS 2000 fpga_bridge; synth_ecp5 -top fpga_bridge; write_verilog -noattr $G/bridge.v" > $G/bridge.log 2>&1
C=$(find / -path '*ecp5/cells_sim.v' 2>/dev/null | head -1)
# memories start at zero (checked), as the model does
if grep -hE 'INITVAL_[0-9A-F]{2}\(' $G/cpu.v $G/bridge.v | grep -vqE "320'h[0x]+\)"; then echo 'a memory with contents: not modelled'; exit 1; fi
sed -i -E '/INITVAL_[0-9A-F]{2}\(/d' $G/cpu.v $G/bridge.v
# same board and bench; the flash clock leaves through the configuration pin, and the 486's clock is early by what pad, buffer and track take
sed -e 's/#(.ROM_BYTES(ROM_BYTES)) u_cpu/u_cpu/; s/#(.RESET_CLKS(2000)) u_br/u_br/; s/, .fl_sck(fsck)//; s/.cpu_clk(ck2)/.cpu_clk(ck2p)/; s/assign post = u_cpu.post;/assign post = 0; assign fsck = u_cpu.u_mclk.USRMCLKI; wire ck2p; assign #3.75 ck2 = ck2p;/' full/sim/board.v > $G/board.v
sed '/^module DP16KD/,/^endmodule/d' "$C" > $G/cells.v                                  # its memory block is an empty shell
sed "s/b.u_cpu.u_c.u_d.st/0/" full/sim/tb_full.v > $G/tb.v
iverilog -g2012 -I "$(dirname "$C")" -P tb.VGA=${VGA:-1} -o $G/gate.vvp $G/tb.v $G/board.v $G/cpu.v $G/bridge.v full/sim/gates.v $G/cells.v
for s in ${1:-2 1 0}; do vvp $G/gate.vvp +speed=$s; done
