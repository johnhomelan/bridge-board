# Full bridgeboard: 386DX, SRAM, PC chipset, DMA, ISA and Janus

**Status: Verilog simulated and fitted to the chips. In simulation it boots FreeDOS from floppy and
hard disk. Schematic drawn. No PCB, nothing built.**

Two LFE5U-45F-6TG144, joined by 12 wires (`rtl/link.v`):

| FPGA | Does | Pins of 98 |
|---|---|---|
| `fpga_cpu` | 386DX bus, SRAM, DMA (2x 8237), interrupts (2x 8259), 8254, CMOS clock, keyboard, BIOS loader | 98 |
| `fpga_bridge` | Zorro II, Janus registers and 128 kB shared RAM, ISA bus, DRQ and IRQ inputs | 94, and 3 for its flash |

It replaces the Zorro + ISA card; it is not an add-on for it.

## 386 speed
Set JP1 to suit the chip. It is read once, at power-up; the 386 stays in reset until its clock is right. PC time, the ISA
bus and the Amiga side always run from the 50 MHz oscillator, so nothing else changes.

| JP1 | 386 | RAM wait states |
|---|---|---|
| nothing fitted | 16 MHz | 0 |
| A (1-2) | 20 MHz | 0 |
| B (3-4) | 25 MHz | 0 |
| A and B | 33 MHz | 1 |

Use the 33 MHz setting for a 40 MHz part. A chip may always be run slower than its marking, not faster.

## Schematic
`kicad/`, 11 sheets, drawn by `tools/gen_full.py`, which also writes `cpu.lpf`, `bridge.lpf` and the parts list.
`tools/check_full.py` compares KiCad's netlist with the intended one and follows the 386, memory, Zorro and ISA lines from
end to end. KiCad ERC: 0 errors, 6 expected warnings (386 outputs into the two-way pins of U6).

- 386 pinout checked on all 132 pins against Intel 231630-011, Intel 231746-001 (1986) and ardent-tool.com.
- SRAM pins read from the drawing in ISSI's data sheet. Its text layer lists pins 36 and 37 in the wrong order: 36 is VDD, 37 is VSS.
- U14 and U15 are for 16 MB. Leave them out for 8 MB; fitting them also needs `RAM_MB = 16` in `fpga_cpu.v`.
- U5's socket footprint is not drawn yet.

## Memory map
| Address | |
|---|---|
| 000000-09FFFF, 100000-7FFFFF | SRAM (8 MB; 2x IS61WV204816BLL-10TLI, TSOP-48) |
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
Data sheet figures for the 386DX-25 and -33 from Intel 231630-011, 74LVCH16245A 4.5 ns. The 16 and 20 MHz figures are
cautious guesses.

- CLK2 needs 3.7 V for a high, so it goes through U7 at 5 V. The PLL sends it early so that the 386's clock edge comes
  about 2.5 ns before the FPGA's. **The PLL phase in `clocks.v` is an estimate**: check it with a scope and adjust `CPHASE`.
- RESET phase: figure 5-28 of the data sheet shows that the first CLK2 edge to see RESET low starts phase 1. The logic does that.
- At 33 MHz the address is decoded a clock after it is latched, which is the wait state.

## Checks
- `sim/boot.sh`: boots the Bochs project's BIOS on the whole card. The instructions run in tiny386; every bus cycle goes
  through a model of the 386's pins into this Verilog, with an Amiga reading the screen over Zorro and models of an IDE disk
  and a floppy controller on ISA. The boot floppy (`sim/boottest.asm`) reads and writes both disks through the BIOS and echoes
  keys typed on the Amiga. A self-test ROM (`sim/selftest.asm`) runs first. About two minutes. Fetches tiny386 and
  the BIOS from GitHub; neither is included here. Protected-mode paging is not modelled.
- `sim/dos.sh`: FreeDOS (kernel ke2045, FreeCOM 0.86) from a floppy: runs a batch file that writes, copies and deletes files
  on both disks, makes the hard disk bootable with `SYS`, then boots from it and answers a command typed on the
  Amiga. The copied files are compared from outside. About ten minutes. No HIMEM or EMM386, so DOS stays below 640K.
- `sim/tb.sh`: about 470 checks on the whole card at each of the four speeds. The 386 pin model uses the slowest data sheet
  delays and drives X until then; the Amiga runs at 7.09 MHz; ISA cards cover memory, I/O and DMA. It also checks that
  two drivers are never on one wire. 20 of 21 planted faults were caught; the other cannot show with 68000 timing.
- The boot and DOS simulations run at 25 MHz only.
`build.sh`: on the schematic's pins `fpga_cpu` reaches 69 MHz where 66.7 is needed (it tries placements until one passes) and
`fpga_bridge` 85 where 50 is needed.
## Open
- BIOS. The Bochs project's `BIOS-bochs-legacy` (LGPL) works in simulation together with `sim/videorom.asm`, a small text-only
  video ROM. Commodore's own BIOS programs a chipset this card does not have.
- The battery-backed clock chip (U29) is wired but the logic does not use it yet, so the date is lost at power-off.
- Keyboard codes from the Amiga are passed on as they come; check them against the real Janus software.
- No 387 socket: the 387DX is not made any more.
