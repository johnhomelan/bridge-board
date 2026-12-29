#!/bin/sh
# Synthesise and place both FPGAs of the full card. Needs yosys and nextpnr-ecp5 (or yowasp-nextpnr-ecp5).
set -e
cd "$(dirname "$0")/.."; mkdir -p build/full
PNR=$(command -v nextpnr-ecp5 || command -v yowasp-nextpnr-ecp5)
CPU="full/rtl/fpga_cpu.v full/rtl/vga.v full/rtl/clocks.v full/rtl/chipset.v full/rtl/link.v full/rtl/pit8254.v full/rtl/pic8259.v full/rtl/dma8237.v full/rtl/rtc_cmos.v full/rtl/kbc8042.v"
BR="full/rtl/fpga_bridge.v full/rtl/vga.v full/rtl/link.v full/rtl/isa_scan.v isa/rtl/isa_master.v rtl/z2_janus.v rtl/z2_autoconfig.v rtl/janus_regs.v rtl/janus_ram.v"
for t in ${1:-cpu bridge}; do
  [ $t = cpu ] && S=$CPU || S=$BR
  # The CPU FPGA's clock buffer goes next to its PLL, and what ends the SRAM's write pulse next to that pin (121).
  PIN=; [ $t = cpu ] && PIN="cd fpga_cpu; select -set wn we_n %ci:+TRELLIS_FF[Q] t:TRELLIS_FF %i; select -set wx sr_we_n %ci:+LUT4[Z] t:LUT4 %i; select -assert-count 1 @wn; select -assert-count 1 @wx;
    setattr -set BEL \"X60/Y2/SLICEA.FF0\" @wn; setattr -set BEL \"X60/Y2/SLICEB.K0\" @wx; setattr -set BEL \"X87/Y34/RDCC1\" u_clk.u_d; cd ..;"
  yosys -q -l build/full/$t.syn.log -p "read_verilog -DSYNTHESIS $S; synth_ecp5 -top fpga_$t; $PIN write_json build/full/$t.json"
  # what simulation accepts and synthesis quietly leaves unconnected
  if grep -E "implicitly declared|has no driver" build/full/$t.syn.log; then echo "$t: something is not connected"; exit 1; fi
  LPF=; [ -f full/$t.lpf ] && LPF="--lpf full/$t.lpf"
  # placement is a matter of luck near the limit: try seeds until every clock passes, and in the CPU FPGA the pins and the clock lead too (tools/pintimes.py)
  for seed in 1 2 3 4 5 6 7 8; do
    $PNR --45k --package TQFP144 --speed 6 --json build/full/$t.json $LPF --freq 50 --timing-allow-fail --lpf-allow-unconstrained --seed $seed \
      --textcfg build/full/$t.config --sdf build/full/$t.sdf --report build/full/$t.rpt > build/full/$t.pnr.log 2>&1 || { tail -5 build/full/$t.pnr.log; exit 1; }
    ok=1; grep "Max frequency" build/full/$t.pnr.log | tail -2 | grep -q FAIL && ok=0
    if [ $t = cpu ]; then python3 tools/pintimes.py --check build/full/cpu.sdf || ok=0; fi
    [ $ok = 1 ] && break
  done
  if [ $ok = 0 ]; then echo "$t: no placement met timing"; exit 1; fi; echo "$t: seed $seed"
  grep -E "TRELLIS_IO|DP16KD|TRELLIS_COMB|TRELLIS_FF|EHXPLLL|MULT18" build/full/$t.pnr.log | head -8; grep "Max frequency" build/full/$t.pnr.log | tail -2 | cut -c1-120
  # the image for the flash, at address 0. Compressed and clocked fast it loads in about 75 ms; ecppack's own settings take
  # 4 seconds, and the Amiga would have finished looking for cards by then.
  PACK=$(command -v ecppack || command -v yowasp-ecppack); (cd build/full && $PACK --compress --freq 38.8 $t.config --bit $t.bit); wc -c build/full/$t.bit
done
