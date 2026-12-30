#!/bin/sh
# Synthesise and place the video FPGA on the board's pins (full/video.lpf). The free timing tool does not know the MachXO2-4000, so the same pads of the MachXO3-6900
# stand in for its pins (tools/xo2_as_xo3.json, from Project Trellis): the same logic in a bigger, slower to cross chip, speed grade 6. Lattice's Diamond must confirm it for the real part.
cd "$(dirname "$0")/.."; O=build/video; mkdir -p $O
yowasp-yosys -q -p "read_verilog full/rtl/fpga_video.v full/rtl/fpga_video_top.v; synth_lattice -family xo3 -top fpga_video_top; tee -o $O/stat.txt stat; write_json $O/v.json" > $O/syn.log 2>&1 || { tail -5 $O/syn.log; exit 1; }
python3 - <<'P'
import json,re
m=json.load(open('tools/xo2_as_xo3.json')); o=[l for l in open('full/video.lpf').read().split('\n') if l and 'SYSCONFIG' not in l and l[0]!='#']
open('build/video/v.lpf','w').write('\n'.join(re.sub(r'SITE "(\d+)"',lambda x:f'SITE "{m[x[1]]}"',l) for l in o)+'\n')
P
for s in ${SEEDS:-1 2 3 4}; do yowasp-nextpnr-machxo2 --device LCMXO3LF-4300C-6BG400C --json $O/v.json --lpf $O/v.lpf --timing-allow-fail --seed $s --sdf $O/v$s.sdf > $O/pnr$s.log 2>&1 || tail -3 $O/pnr$s.log
  echo "seed $s: $(grep -E 'Max frequency for clock' $O/pnr$s.log | tail -2 | sed 's/.*clock *//' | tr '\n' ' ')"; done
grep -E 'TRELLIS_COMB|TRELLIS_FF|DP8KC|TRELLIS_IO:|EHXPLL' $O/pnr$s.log | head -5
