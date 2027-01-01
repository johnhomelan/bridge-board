#!/bin/sh
# The bench again with real delays (delays.v, video_delays.vh, zorro_delays.vh): the 486's data sheet, buffers, SRAMs, the board's tracks as ngspice has them (tools/si),
# and the pins of the four FPGA images as nextpnr left them (tools/pintimes.py, tools/xo2times.py). Run full/build.sh, zorro.sh and video.sh first. Needs Icarus Verilog.
# Every run is: bus speed (0-3: 25, 33, 40 MHz, 33 with a clock more), CPU and bridge FPGA, other chips and tracks, Zorro and video FPGA (0 slow, 1 fast), Zorro slot (0: II, 1: III, 2: III held to II).
# VGA=0 (the default): 4 minutes a run; VGA=1: longer. RUNS="1 0 0 0 0, ..." picks some; LEAD=ns overrides the clock lead, to see what it does.
cd "$(dirname "$0")/../.."; O=build/full; V=${VGA:-0}; Z=${ZSEED:-1}; Y=${VSEED:-1}
python3 tools/pintimes.py $O/cpu.sdf $O/bridge.sdf $O/d1.vh > $O/pintimes.txt || exit 1; head -1 $O/pintimes.txt
python3 tools/xo2times.py build/zorro/z$Z.sdf build/video/v$Y.sdf $O/d2.vh >> $O/pintimes.txt || exit 1; tail -1 $O/pintimes.txt; cat $O/d1.vh $O/d2.vh > $O/delays.vh
for z in 0 1 2; do iverilog -g2012 -Ifull/sim -DDELAYS -P tb.BANKS=${BANKS:-1} -P tb.VGA=$V -P tb.Z3=$z -o $O/timing$V$z.vvp $O/delays.vh full/sim/tb_full.v full/sim/board.v full/sim/delays.v \
  $(ls full/rtl/*.v | grep -v video_top) isa/rtl/isa_master.v rtl/janus_regs.v rtl/janus_ram.v || exit 1; done
echo "${RUNS:-0 0 0 0 0, 1 0 0 0 1, 2 0 0 0 1, 2 1 1 1 0, 1 1 1 1 1, 2 0 0 1 0, 2 1 1 0 1, 1 0 1 0 0, 2 1 0 1 1, 0 1 1 1 2}" | tr ',' '\n' > $O/runs.txt; bad=0
while read s f r x z; do
  L=${LEAD:-$(sed -n "s/.*LEAD $((s == 3 ? 1 : s)) $f //p" $O/pintimes.txt)}; w(){ [ $1 = 0 ] && echo slow || echo fast; }
  R=$(vvp $O/timing$V$z.vvp +speed=$s +fpga=$f +rest=$r +xo=$x +lead=$L | grep -a 'FAIL\|PASS')
  echo "$(w $f) FPGAs, $(w $r) board, $(w $x) Zorro and video, slot $z, lead $L ns: $(echo "$R" | tail -1)"; echo "$R" | grep 'FAIL ' | head -5
  case "$R" in *PASS*) ;; *) bad=1;; esac
done < $O/runs.txt
[ $bad = 0 ] && echo PASS || { echo FAIL; exit 1; }
