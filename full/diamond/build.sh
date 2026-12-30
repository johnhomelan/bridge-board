#!/bin/bash
# Makes the programming files of the video and Zorro FPGAs with Lattice Diamond on Linux, and says whether they are fast enough. No hardware needed.
#   full/diamond/build.sh                     both chips
#   DIAMOND=/path/to/diamond/3.14 ...         if it is not under /usr/local/diamond
#   SYN=synplify ...                          the other of Diamond's two synthesis programs; lse is the default here
# Results: build/diamond/video.jed, build/diamond/zorro.jed, and the timing reports beside them.
# NOT TRIED YET: written without Diamond at hand.
set -e
R=$(cd "$(dirname "$0")/../.." && pwd); D=${DIAMOND:-$(ls -d /usr/local/diamond/*/ 2>/dev/null | sort -V | tail -1)}; D=${D%/}; C=$D/bin/lin64/diamondc; O=$R/build/diamond; SYN=${SYN:-lse}
[ -x "$C" ] || { echo "Diamond not found (looked for $C). Set DIAMOND=/usr/local/diamond/<version>"; exit 1; }
mkdir -p "$O"; ok=1
one(){ # name, device, top, sources
  local W=$O/$1; rm -rf "$W"; mkdir -p "$W"; cp "$R/full/$1.lpf" "$W/$1.lpf"
  { echo "prj_project new -name $1 -impl impl1 -dev $2 -synthesis $SYN -lpf $W/$1.lpf"
    for f in $4; do echo "prj_src add $R/full/rtl/$f"; done
    echo "prj_impl option top $3"
    echo "prj_project save"
    echo "prj_run Synthesis -impl impl1"; echo "prj_run Translate -impl impl1"; echo "prj_run Map -impl impl1"
    echo "prj_run PAR -impl impl1"; echo "prj_run PAR -impl impl1 -task PARTrace"; echo "prj_run Export -impl impl1 -task Jedecgen"; echo "prj_project close"; } > "$W/run.tcl"
  (cd "$W" && "$C" run.tcl) > "$O/$1.log" 2>&1 || { echo "$1: Diamond stopped. The end of $O/$1.log:"; tail -20 "$O/$1.log"; ok=0; return 0; }
  local J T; J=$(find "$W" -name '*.jed' | head -1); T=$(find "$W" -name '*.twr' | head -1)
  [ -n "$J" ] && cp "$J" "$O/$1.jed" || { echo "$1: no .jed file was made, see $O/$1.log"; ok=0; }
  [ -n "$T" ] || { echo "$1: no timing report, see $O/$1.log"; ok=0; return 0; }
  cp "$T" "$O/$1.twr"; echo "$1:"; grep -E '^Preference:|^ *Report:|timing errors|WARNING.*timing|is the maximum frequency' "$T" | sort -u | head -20
  grep -qE 'Timing errors: *[1-9]' "$T" && { echo "$1: TOO SLOW somewhere, see $O/$1.twr"; ok=0; } || true
}
one video LCMXO2-4000HC-6TG144C fpga_video_top "fpga_video_top.v fpga_video.v"
one zorro LCMXO2-1200HC-6TG144C fpga_zorro "fpga_zorro.v"
[ $ok = 1 ] && echo "Both made: $O/video.jed, $O/zorro.jed" || exit 1
