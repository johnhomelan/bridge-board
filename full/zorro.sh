#!/bin/sh
# Synthesise and place the Zorro FPGA; worst delays from /FCS and the address to the pins are in build/zorro/*.sdf.
cd "$(dirname "$0")/.."; O=build/zorro; mkdir -p $O
yowasp-yosys -q -p "read_verilog full/rtl/fpga_zorro.v; synth_lattice -family xo2 -top fpga_zorro; tee -o $O/stat.txt stat; write_json $O/v.json" > $O/syn.log 2>&1 || { tail -5 $O/syn.log; exit 1; }
printf 'FREQUENCY PORT "clk50" 50 MHZ;\n' > $O/v.lpf
for s in ${SEEDS:-1 2}; do yowasp-nextpnr-machxo2 --device LCMXO2-1200HC-6TG144C --json $O/v.json --lpf $O/v.lpf --lpf-allow-unconstrained --timing-allow-fail --seed $s --sdf $O/z$s.sdf > $O/pnr$s.log 2>&1
  echo "seed $s: $(grep -E 'Max frequency for clock' $O/pnr$s.log | tail -2 | sed 's/.*clock *//' | tr '\n' ' ')"; grep 'Max delay' $O/pnr$s.log | tail -12; done
grep -E 'TRELLIS_COMB|TRELLIS_FF|DP8KC|TRELLIS_IO' $O/pnr$s.log | head -4
