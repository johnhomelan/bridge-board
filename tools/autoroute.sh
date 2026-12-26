#!/bin/sh
# Prepare, autoroute and check. Set FREEROUTING to a Freerouting 1.9.0 jar; needs a display (Xvfb will do).
# Starts from the placement, so it discards any tracks already in the board file.
set -e
cd "$(dirname "$0")/.."
B=build; [ "$CARD" = isa ] && B=build/isa
python3 tools/pcb.py > $B/place.txt
python3 tools/route.py prep
rm -f $B/board.ses
java -jar "$FREEROUTING" -de $B/board.dsn -do $B/board.ses -mp "${PASSES:-100}" $OPTS > $B/freerouting.log 2>&1
python3 tools/route.py finish
