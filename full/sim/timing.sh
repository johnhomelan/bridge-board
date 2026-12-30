#!/bin/sh
# The bench again with real delays (delays.v): the 486's data sheet, buffers, SRAM, the board's tracks as ngspice has them (tools/si), and the
# pins of the two FPGA images as nextpnr left them (tools/pintimes.py). Run full/build.sh first. Every speed, slow and fast FPGAs with slow and fast
# chips around them. Needs Icarus Verilog. VGA=0 (the default), a few minutes; VGA=1, an hour. LEAD=ns overrides the clock lead, to see what it does.
echo "This one still knows only the card with two FPGAs (commit 2550314): it needs the pins and tracks of the new board."; exit 1
cd "$(dirname "$0")/../.."; O=build/full
python3 tools/pintimes.py $O/cpu.sdf $O/bridge.sdf $O/delays.vh > $O/pintimes.txt || exit 1; head -1 $O/pintimes.txt
iverilog -g2012 -DDELAYS -P tb.BANKS=${BANKS:-1} -P tb.VGA=${VGA:-0} -o $O/timing$VGA.vvp $O/delays.vh full/sim/tb_full.v full/sim/board.v full/sim/delays.v full/rtl/*.v isa/rtl/isa_master.v rtl/janus_regs.v rtl/janus_ram.v || exit 1
bad=0
for s in ${SPEEDS:-0 1 2}; do for f in 0 1; do for r in 0 1; do
  L=${LEAD:-$(sed -n "s/.*LEAD $s $f //p" $O/pintimes.txt)}
  R=$(timeout ${LIMIT:-900} vvp $O/timing$VGA.vvp +speed=$s +fpga=$f +rest=$r +lead=$L | grep -a 'FAIL\|PASS'); n=$(echo "$R" | grep -c 'FAIL ')
  echo "$([ $f = 0 ] && echo slow || echo fast) FPGA, $([ $r = 0 ] && echo slow || echo fast) board, lead $L ns: $(echo "$R" | tail -1)"; [ $n = 0 ] || echo "$R" | head -4
  case "$R" in *PASS*) ;; *) bad=1;; esac
done; done; done
[ $bad = 0 ] && echo PASS || { echo FAIL; exit 1; }
