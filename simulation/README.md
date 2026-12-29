# Simulating the card

The whole card in Verilog, with emulated processors on both sides, on an ordinary Linux PC. Nothing here needs the hardware.

    simulation/setup.sh        # tools, tiny386, the simulation (Debian or Ubuntu)
    simulation/setup.sh all    # the Amiga emulator as well: half an hour
    simulation/test.sh         # lists the tests
    simulation/test.sh boot vga amiga
    simulation/test.sh janus   # after putting your Janus disk into simulation/files

| Part | Stands for | Where |
|---|---|---|
| Verilator, Icarus Verilog | the card: both FPGAs, SRAM, buffers | `full/rtl`, `full/sim/board.v` |
| tiny386 | the 486, and a second VGA to compare pictures with | fetched |
| vAmiga | the Amiga: 68000, chips, floppy | fetched, patched by `full/sim/amiga/patch_vamiga.py` so that its accesses to the card become Zorro II cycles |
| `firmware/` | PC BIOS, VGA BIOS, AROS Kickstart, FreeDOS | here, see its `NOTICE.md` |
| `files/` | Commodore's Janus disks, a real Kickstart, Doom | your own copies: they are under copyright and this repository is public |

`timing` needs the FPGAs' delay files, which `full/build.sh` makes with Yosys and nextpnr.

## Janus
Commodore's bridgeboards start Janus from their BIOS. `full/bios/janusrom.asm` is a 1 KB add-on ROM at C8000 that does it for an ordinary BIOS:

1. janus.library fills the first two bytes of the shared memory with FF, lets the PC go and waits until the first byte is 00. The ROM writes it.
2. The library writes its table, loads `sys:pc/system/pc.boot.2386sx` at D4000 and, last of all, writes 7F, an open lock, into the first byte. The ROM waits for that.
3. The BIOS goes on looking for ROMs and finds pc.boot, which is an ordinary option ROM. It announces its version, sets the lock free and leaves the mark BT at offset 30.

Tested with janus.library 36.83 and handler 36.85 under AROS, started by Commodore's own Binddrivers. The library's preferences file must have the Janus colour and
mono screens off when the card's own VGA is used, as PCPrefs does it. Its locks turn out to be three flag bytes in the table and not TAS; LOCK# is there for programs that use XCHG.
Not tested yet: a real Kickstart, PCWindow, the Janus disk drives, and the PC programs AREAD, AWRITE and JDISK.
