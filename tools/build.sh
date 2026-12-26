#!/bin/sh
# Regenerate the schematic and proto.lpf from tools/gen.py, then check the netlist.
# Overwrites hand edits to the kicad/*.kicad_sch files. Needs python3, curl, kicad-cli 7+.
# tools/pcb.py is separate: it recreates the starter board and discards any layout work.
set -e
cd "$(dirname "$0")/.."; mkdir -p build
[ -s build/iodb45.json ] || curl -sSfL -o build/iodb45.json \
  https://raw.githubusercontent.com/YosysHQ/prjtrellis-db/master/ECP5/LFE5U-45F/iodb.json
python3 tools/gen.py
kicad-cli sch export netlist --format kicadxml -o build/netlist.xml kicad/z2_janus_proto.kicad_sch
python3 tools/check.py
