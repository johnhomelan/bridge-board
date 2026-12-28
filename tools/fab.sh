#!/bin/sh
# Files for PCBWay from the board file, into full/fab: Gerbers, parts list, placement list. fab.sh [8|16|24|32] MB. Needs KiCad 7 and gerbonara.
set -e
cd "$(dirname "$0")/.."; B=full/kicad/bridgeboard486.kicad_pcb; O=build/full/fab; rm -rf $O; mkdir -p $O/g full/fab
kicad-cli pcb export gerbers -o $O/g -l F.Cu,In1.Cu,In2.Cu,In3.Cu,In4.Cu,B.Cu,F.Paste,B.Paste,F.Silkscreen,B.Silkscreen,F.Mask,B.Mask,Edge.Cuts --subtract-soldermask $B
kicad-cli pcb export drill -o $O/g/ --excellon-units mm --excellon-separate-th --generate-map --map-format gerberx2 $B
kicad-cli pcb export pos -o $O/pos.csv --format csv --units mm --side both $B
python3 tools/fablists.py $1
python3 tools/gerbcheck.py
