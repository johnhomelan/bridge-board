#!/bin/sh
# Needs Icarus Verilog. Add +vcd after the script name to write tb.vcd.
cd "$(dirname "$0")/.." && iverilog -g2012 -o /tmp/tb.vvp sim/tb.v rtl/*.v && vvp /tmp/tb.vvp "$@"
