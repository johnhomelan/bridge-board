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
   Before that the ROM also waits, up to ten seconds, for the library's list of services (parameter 14): pc.boot started without it later jumps into nowhere.

Tested with janus.library 36.83 and handler 36.85 under AROS, started by Commodore's own Binddrivers. The library's preferences file must have the Janus colour and
mono screens off when the card's own VGA is used, as PCPrefs does it. Its locks turn out to be three flag bytes in the table and not TAS; LOCK# is there for programs that use XCHG.

The PC side asks for the Amiga's DOSServ as soon as DOS looks for a hard disk, and waits for ever if nobody answers. So the Amiga needs `AutoLoad`, `DOSServ` and
`DOSServ.info` in `sys:pc/services`, and a `run` command, as on Commodore's disk. `copy` tests that: FreeDOS on the 486, AREAD and AWRITE, a text and a binary file each way.

`disk` tests the PC's hard disk as a file on the Amiga's: `sys:pc/system/aboot.ctrl` holds the file's name, and `full/sim/janusdisk.py` writes the file as MakeAB does, 512 bytes
of header and then the sectors. DOS makes it bootable and fills it; then the PC starts from it without a floppy. What it wrote is compared outside both machines.

Two things about AROS, not the card. Its shell refuses `run >NIL: x >NIL:`, which janus.library and AutoLoad use, so the test blanks the second pair in its own copies of them.
And with the PC's disk on an emulated Amiga *floppy*, sectors written there went missing in runs that begin at the start of a floppy track; on an emulated hard disk all is well.

## A real Kickstart
Put it into `files/` as `kick.rom`. An A3000 one needs the machine it was made for: `MODEL=A3000 simulation/test.sh amiga copy disk` gives vAmiga's 68030, 32-bit memory and SCSI
chip. Tested with Kickstart 3.2 (47.96, A3000): Commodore's janus.library, Binddrivers, AutoLoad and DOSServ work as they are, nothing blanked, and DOS copies files, fills
its hard disk and starts from it. The ROM's `run` is used. Only `icon.library` is a small one of ours (`full/sim/amiga/icon.c`), as 3.2 keeps it on the Workbench disk.

- The A3000's SCSI chip moves sectors by DMA straight into the card's memory. vAmiga ignores that for expansion cards, so the patch turns it into byte accesses to the card;
  a real one moves words or longs, at its own pace.
- A 68020 or 68030 does TAS as two bus cycles, and Zorro II has no wire that ties them together, so a program that takes locks in the shared memory with TAS is only safe with
  a 68000. No card can help that. janus.library does not use TAS. The `amiga` test leaves its lock contest out on these processors.
- vAmiga never lets the 68030 cache an expansion card. `Z2CACHE=1` changes that, `DCACHE=0x100` switches the data cache on in the `amiga` test (which then fails, as it should)
  and in the Janus tests, `DCACHE=0` off. `JP2=1` fits that jumper.
- `Z3=1` makes the card a Zorro III board for the Amiga's software: Kickstart puts it at 40000000 and Janus works there. The bus itself is not simulated, see `full/ZORRO3.md`.
- `ZLOG=file` writes down every access with the Amiga's own time.

Not tested yet: a Kickstart on a 68000 (2.04 or an A500/A2000 3.x), PCWindow, DJMount and JDISK.
