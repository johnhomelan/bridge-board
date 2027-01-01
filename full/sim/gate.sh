#!/bin/sh
# The bench on what Yosys made of the Verilog: the cells that go into the four FPGAs. They run beside the Verilog, on the same pins, and every output is compared (lockstep.py).
# Needs Yosys and Icarus Verilog. Two lengths are cut, as in tb.sh: the BIOS image (1 KB) and the ISA reset pulse. The clock parts (PLLs) are left out: timing.sh is about time.
# phase: the 486's clock and the 50 MHz never tick at the same instant, where source and cells could each take the other's change a clock sooner or later.
# RUNS="speed vga zorro, ...": as in tb.sh. An hour and a half each; CHIPS="zorro video" compares only those, and is quicker. KEEP=1 leaves out Yosys.
set -e; N=$(echo $CHIPS | tr -d ' ')
cd "$(dirname "$0")/../.."; G=build/full/gate; mkdir -p $G; Y=$(command -v yosys || command -v yowasp-yosys)
CPU="full/rtl/fpga_cpu.v full/rtl/vga_host.v full/rtl/line_cache.v $G/clk.v full/rtl/chipset.v full/rtl/link.v full/rtl/pit8254.v full/rtl/pic8259.v full/rtl/dma8237.v full/rtl/rtc_cmos.v full/rtl/kbc8042.v"
BR="full/rtl/fpga_bridge.v full/rtl/janus_port.v full/rtl/link.v full/rtl/isa_scan.v isa/rtl/isa_master.v rtl/janus_regs.v rtl/janus_ram.v"
# the clock part becomes an empty box, to be filled in by lock.v
{ echo '(* blackbox *) module clocks (input wire clk50, input wire [1:0] speed, output wire cclk, cpu); endmodule'; sed '/^module clocks /,/^endmodule/d' full/rtl/clocks.v; } > $G/clk.v
syn(){ case $1 in zorro|video) Y=$(command -v yowasp-yosys || echo $Y);; esac; $Y -q -p "read_verilog -DSYNTHESIS $2; $3; $4 -top fpga_$1; write_json $G/$1.json; write_verilog -noattr $G/$1.v" > $G/$1.log 2>&1 || { tail -5 $G/$1.log; exit 1; }; }
if [ -z "$KEEP" ]; then
  syn cpu "$CPU" "chparam -set ROM_BYTES 1024 fpga_cpu" synth_ecp5; syn bridge "$BR" "chparam -set RESET_CLKS 2000 fpga_bridge" synth_ecp5
  syn zorro full/rtl/fpga_zorro.v "" "synth_lattice -family xo2"; syn video full/rtl/fpga_video.v "" "synth_lattice -family xo3"
fi
# memories start at zero (checked), as the models do; the cells keep their own names apart from the sources'
if grep -hE 'INITVAL_[0-9A-F]{2}\(' $G/*.v | grep -vqE "320'h[0x]+\)"; then echo 'a memory with contents: not modelled'; exit 1; fi
for t in cpu bridge zorro video; do sed -E "/INITVAL_[0-9A-F]{2}\(/d; s/^module fpga_$t/module fpga_${t}_g/; s/^module \\\\?fpga_$t /module fpga_${t}_g /" $G/$t.v > $G/$t.g.v; done
python3 full/sim/lockstep.py $G $G/lock$$.v
sed -i 's/^  clocks /  clocks_g /; s/^  \\clocks /  clocks_g /' $G/cpu.g.v
C=$(find / -path '*lattice/cells_sim_ecp5.v' 2>/dev/null | tail -1); L=$(dirname "$C"); sed '/^module DP16KD/,/^endmodule/d; /^(\* blackbox \*)/d' "$C" > $G/cells.v; echo '`include "ccu2d_sim.vh"' >> $G/cells.v
# their flip-flops may start as unknown in simulation; the chips start them all as configured
sed 's/^\tinitial Q = srval;/\tinitial Q = (LSRMODE != "PRLD" \&\& REGSET == "SET");/' "$L/common_sim.vh" > $G/common_sim.vh
S="full/sim/tb_full.v full/sim/board.v $(ls full/rtl/*.v | grep -v video_top) isa/rtl/isa_master.v rtl/janus_regs.v rtl/janus_ram.v"; bad=0
# the Amiga's strobes come at any moment, in the bench now and then at the very instant of a clock edge: 0.3 ns later for both
D=; I=; for p in rst as uds lds fcs ds1 ds0 berr cfgin; do D="$D wire #0.3 q_$p = z_${p}_n;"; done; D="$D wire [7:1] #0.3 q_al = z_a[7:1];"
sed -E "/^    fpga_zorro u_z /{s/\\.z_(rst|as|uds|lds|berr|cfgin)_n\\(z_\\1_n\\)/.z_\\1_n(q_\\1)/g; s/z_(fcs|ds1|ds0)_n \\|/q_\\1 |/g; s/^/$D/}; s/\\.z_al\\(z_a\\[7:1\\]\\)/.z_al(q_al)/" full/sim/board.v > $G/board$$.g.v; [ $(grep -o 'q_[a-z0-9]*' $G/board$$.g.v | wc -l) = 20 ] || { echo 'board.v has changed: strobes not found'; exit 1; }
S=$(echo "$S" | sed "s|full/sim/board.v|$G/board$$.g.v|")
echo "${RUNS:-2 1 1, 1 1 0, 0 0 1}" | tr ',' '\n' > $G/runs$$
while read s v z; do
  iverilog -g2012 -DLOCKSTEP -gno-specify -I $G -I "$L" -s tb -s lock -P tb.VGA=$v -P tb.Z3=$z -o $G/gate$s$v$z$N.vvp $S $G/lock$$.v $G/cpu.g.v $G/bridge.g.v $G/zorro.g.v $G/video.g.v full/sim/gates.v $G/cells.v || exit 1
  R=$(stdbuf -oL vvp $G/gate$s$v$z$N.vvp +speed=$s +phase=0.7 | tee $G/run$s$v$z$N.txt | grep -a "FAIL\|PASS\|pins comp"); echo "speed $s, VGA $v, slot $z:"; echo "$R" | head -30; case "$R" in *FAIL*) bad=1;; *PASS*) ;; *) bad=1;; esac
done < $G/runs$$
[ $bad = 0 ] && echo PASS || { echo FAIL; exit 1; }
