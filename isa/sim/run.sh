#!/bin/sh
cd "$(dirname "$0")/../.." && iverilog -g2012 -o /tmp/tbi.vvp isa/sim/tb_isa.v isa/rtl/*.v rtl/z2_autoconfig.v rtl/janus_ram.v rtl/janus_regs.v rtl/z2_janus.v && vvp /tmp/tbi.vvp "$@"
