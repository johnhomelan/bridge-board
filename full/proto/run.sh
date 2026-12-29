#!/bin/sh
# The prototype of the video chip: correctness and speed (Icarus Verilog), then size and clock (yowasp-yosys, yowasp-nextpnr-machxo2).
cd "$(dirname "$0")"; O=../../build/proto; mkdir -p $O
for q in 4 9; do iverilog -g2012 -P tb.QB=$q -o $O/q$q.vvp tb_vgachip.v vgachip.v || exit 1; for t in 5 3; do echo "40 MHz bus, queue 2^$q, $t clocks for a planar write:"; vvp $O/q$q.vvp +hp=25 +mp=20 +pt=$t | grep -v finish; done; done
[ "$1" ] && command -v yowasp-yosys > /dev/null || exit 0
yowasp-yosys -q -p "read_verilog vgachip.v vgachip_top.v; synth_lattice -family xo3 -top vtop; write_json $O/v.json"
for s in 1 2 3; do yowasp-nextpnr-machxo2 --device LCMXO3LF-4300C-6BG400C --json $O/v.json --lpf vgachip.lpf --lpf-allow-unconstrained --timing-allow-fail --seed $s 2>&1 | grep -E 'TRELLIS_COMB|clock .mclk' | tail -2; done
