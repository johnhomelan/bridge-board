#!/bin/sh
# Gets ready to simulate the card: tools from Debian or Ubuntu (as root or with sudo), the emulators at the versions that were tested, and the
# simulation itself. simulation/setup.sh [all]: "all" also builds the Amiga emulator (half an hour) for the tests with two processors.
set -e
H=$(cd "$(dirname "$0")" && pwd); R=$(dirname "$H"); E=$H/ext; O=$R/build/full; mkdir -p "$E" "$O/sim" "$O/dos"
need=; for t in git g++ cmake make nasm iverilog verilator mcopy unzip curl python3 xdms m68k-linux-gnu-gcc; do command -v $t > /dev/null || need="$need $t"; done
if [ -n "$need" ]; then echo "missing:$need"; S=; [ "$(id -u)" = 0 ] || S=sudo
  $S apt-get install -y git g++ cmake make nasm iverilog verilator mtools unzip curl python3 python3-pip xdms gcc-m68k-linux-gnu; fi
python3 -c 'import amitools' 2>/dev/null || pip install --break-system-packages -q amitools
get() { [ -d "$E/$1" ] || { git init -q "$E/$1"; git -C "$E/$1" fetch -q --depth 1 "$2" "$3"; git -C "$E/$1" checkout -q FETCH_HEAD; }; }
get tiny386 https://github.com/hchunhui/tiny386 10003c36b948662e5851cff5ca448aaeea78c207
(cd "$H/firmware" && sha256sum -c --quiet SHA256SUMS)
cp "$H/firmware/BIOS-bochs-legacy" "$H/firmware/VGABIOS-lgpl-latest.bin" "$O/sim/"; cp "$H/firmware/freedos-kernel-ke2045_86f16.zip" "$O/dos/k.zip"; cp "$H/firmware/freecom-0.86-English.zip" "$O/dos/c.zip"
if [ "$1" = all ]; then
  get vAmiga https://github.com/dirkwhoffmann/vAmiga.git ed25c800e3a30627004692690714d3c6ea6fde30
  python3 "$R/full/sim/amiga/patch_vamiga.py" "$E/vAmiga/Core"; mkdir -p "$E/vamiga-build"
  (cd "$E/vamiga-build"; cmake -DCMAKE_BUILD_TYPE=Release ../vAmiga/Core > cmake.log; make -j"$(nproc)" VAHeadless > make.log 2>&1) || { tail -5 "$E/vamiga-build/make.log"; exit 1; }
fi
cat > "$H/env.sh" <<X
export TINY386=$E/tiny386 BIOS=$H/firmware/BIOS-bochs-legacy VGABIOS=$H/firmware/VGABIOS-lgpl-latest.bin
export VAMIGA=\${VAMIGA:-$E/vamiga-build/VAHeadless} KICK=\${KICK:-$H/firmware/aros-rom-20260820.bin} KICKEXT=\${KICKEXT-$H/firmware/aros-ext-20260820.bin}
X
TINY386=$E/tiny386 "$R/full/sim/run.sh"; echo "ready: simulation/test.sh lists the tests"
