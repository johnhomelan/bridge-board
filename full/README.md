# Full bridgeboard: 386DX, SRAM, PC chipset, DMA, ISA and Janus

**Status: Verilog simulated and fitted to the chips. In simulation it boots FreeDOS from floppy and
hard disk. No schematic or PCB, nothing built.**

Two LFE5U-45F-6TG144 on one 50 MHz clock, joined by 12 wires (`rtl/link.v`):

| FPGA | Does | Pins of 98 |
|---|---|---|
| `fpga_cpu` | 386DX-25 bus, SRAM, DMA (2x 8237), interrupts (2x 8259), 8254, CMOS clock, keyboard, BIOS loader | 96 |
| `fpga_bridge` | Zorro II, Janus registers and 128 kB shared RAM, ISA bus, DRQ and IRQ inputs | 92 |

It replaces the Zorro + ISA card; it is not an add-on for it.

## Memory map
| Address | |
|---|---|
| 000000-09FFFF, 100000-7FFFFF | SRAM, no wait states (8 MB; 2x IS61WV204816BLL-10TLI, TSOP-48) |
| D0000 or A0000 | Janus buffer, 64 kB |
| B0000-B1FFF, B8000-BFFFF | Janus mono and colour memory, when switched on by the Amiga; otherwise ISA |
| C0000-FFFFF | copied from flash to SRAM at power-up, per 16 kB block; blocks not loaded go to ISA |
| the rest below 16 MB | ISA |

PC ports 3B0-3BF, 3D0-3DF, 2F8-2FF, 378-37A and 62 land in the Janus I/O page as in WinUAE's `x86.cpp`.

## DMA
Channels 0-3 (bytes) and 5-7 (words): single, demand and block mode, auto-initialise, both directions. Each transfer is
one ISA cycle plus one SRAM cycle; the 386 only stops for the SRAM cycle. DRQ is read again after each transfer before
the next can start. Not supported: bus-master cards, memory-to-memory, DMA to memory on an ISA card.

## TIMING
Worst-case 386DX-25 figures from Intel data sheet 231630, 74LVC16245A 4.5 ns.

- CLK2 needs 3.7 V for a high, so it goes through a 74AHCT buffer at 5 V. The PLL sends it early so that the 386's
  clock edge comes about 2 ns before the FPGA's. **The PLL phase in `fpga_cpu.v` is a first guess**: set it from the
  buffer's data sheet and check it with a scope.
- Address and ADS# are valid 25.5 ns after a state starts and are latched at 42 ns. READY#, HOLD and RESET meet setup
  and hold with that offset.
- **RESET phase**: RESET falls so that the first edge to see it low starts a bus state. The figure that settles this
  was not readable in the copy used. If the 386 never fetches, try `PHASE = 1`.

## Checks
- `sim/boot.sh`: boots the Bochs project's BIOS on the whole card. The instructions run in tiny386; every bus cycle goes
  through a model of the 386's pins into this Verilog, with an Amiga reading the screen over Zorro and models of an IDE disk
  and a floppy controller on ISA. The boot floppy (`sim/boottest.asm`) reads and writes both disks through the BIOS and echoes
  keys typed on the Amiga. A self-test ROM (`sim/selftest.asm`) runs first. About two minutes. Fetches tiny386 and
  the BIOS from GitHub; neither is included here. Protected-mode paging is not modelled.
- `sim/dos.sh`: FreeDOS (kernel ke2045, FreeCOM 0.86) from a floppy: runs a batch file that writes, copies and deletes files
  on both disks, makes the hard disk bootable with `SYS`, then boots from it and answers a command typed on the
  Amiga. The copied files are compared from outside. About ten minutes. No HIMEM or EMM386, so DOS stays below 640K.
- `sim/tb.sh`: 468 checks on the whole card, with a 386 pin model that uses the slowest data sheet delays and drives X
until then, an Amiga at 7.09 MHz, and ISA cards for memory, I/O and DMA. It also checks that two drivers are never on
one wire. 20 of 21 planted faults are caught; the other cannot show with 68000 timing.
`build.sh`: `fpga_cpu` reaches 53-58 MHz depending on placement, `fpga_bridge` 79, against 50 needed. No pins are fixed yet.

## Open
- BIOS. The Bochs project's `BIOS-bochs-legacy` (LGPL) works in simulation together with `sim/videorom.asm`, a small text-only
  video ROM. Commodore's own BIOS programs a chipset this card does not have.
- CMOS and clock have no battery. Two FPGA pins are left for an I2C clock chip.
- Keyboard codes from the Amiga are passed on as they come; check them against the real Janus software.
- No 387 socket: the 387DX is not made any more.
