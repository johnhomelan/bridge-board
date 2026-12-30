#!/bin/sh
# Synthesise and place the video FPGA. Free tools have no timing data for the MachXO2-4000 (yowasp-nextpnr-machxo2 knows it not), so this uses the MachXO3LF-4300,
# the same logic made later, speed grade 6. Lattice's Diamond must confirm it for the real part.
cd "$(dirname "$0")/.."; O=build/video; mkdir -p $O
yowasp-yosys -q -p "read_verilog full/rtl/fpga_video.v; synth_lattice -family xo3 -top fpga_video; tee -o $O/stat.txt stat; write_json $O/v.json" > $O/syn.log 2>&1 || { tail -5 $O/syn.log; exit 1; }
printf 'FREQUENCY PORT "hclk" 40 MHZ;\nFREQUENCY PORT "clk50" 50 MHZ;\nFREQUENCY PORT "cclk" 50 MHZ;\n' > $O/v.lpf
for s in ${SEEDS:-1 2 3 4}; do yowasp-nextpnr-machxo2 --device LCMXO3LF-4300C-6BG400C --json $O/v.json --lpf $O/v.lpf --lpf-allow-unconstrained --timing-allow-fail --seed $s > $O/pnr$s.log 2>&1
  echo "seed $s: $(grep -E 'Max frequency for clock.*(clk50|hclk)' $O/pnr$s.log | tail -2 | sed 's/.*clock *.\([a-z0-9]*\).*: \([0-9.]* MHz\).*/\1 \2/' | tr '\n' ' ')"; done
grep -E 'TRELLIS_COMB|TRELLIS_FF|DP8KC|TRELLIS_IO' $O/pnr$s.log | head -4
