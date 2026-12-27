# Full bridgeboard: 386DX, SRAM, PC chipset, DMA, ISA and Janus

**Status: Verilog simulated and fitted to the chips. In simulation it boots FreeDOS from floppy and
hard disk. Schematic drawn. No PCB, nothing built.**

Two LFE5U-45F-6TG144, joined by 12 wires (`rtl/link.v`):

| FPGA | Does | Pins of 98 |
|---|---|---|
| `fpga_cpu` | 386DX bus, SRAM, DMA (2x 8237), interrupts (2x 8259), 8254, CMOS clock, keyboard, BIOS loader | 97 |
| `fpga_bridge` | Zorro II, Janus registers and 128 kB shared RAM, ISA bus, DRQ and IRQ inputs | 95, and 3 for its flash |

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

## Memory: 8, 16, 24 or 32 MB
| Fit | Memory |
|---|---|
| U12, U13 | 8 MB |
| also U14, U15 | 16 MB |
| also U34, U35 | 24 MB |
| also U36, U37 | 32 MB |

All are IS61WV204816BLL-10TLI (2M x 16, TSOP-48). Fit them in that order. The card tests for each pair at power-up, before the
386 starts, and puts the size in CMOS where the BIOS reads it, so there is nothing to set. U33 picks the pair from A23 and A24.
DMA reaches the first 16 MB only, as on any AT. DOS programs need HIMEM or similar for memory above 1 MB, as usual.

Eight chips are about 50 pF on each address line and U33 adds up to 7 ns to the chip select. On paper every speed still works:
at 25 MHz read data is ready about 12 ns early. The tightest sum is WE# going off before the address changes, about 3.5 ns
at 33 MHz. **With all eight chips at 33 MHz, look at WE# with a scope.** The simulation has no delay in the SRAM or its wiring.

## Accelerators and caches (Vampire, 68030, 68040)
A cache in the Amiga's CPU can break Janus: the PC changes the shared memory behind its back, and the same memory shows up at
three addresses (byte, word and graphics views). Commodore's bridgeboards have the same problem. Their autoconfig asks for the
Zorro II memory space (200000-9FFFFF), which accelerators normally cache.

- 68030 and 68040: run `mmu.library` or Enforcer, which mark the card as not cached, or switch the data cache off.
- JP2 fitted: the card asks for I/O space instead, so Kickstart may put it at A00000-B7FFFF, which accelerators normally do
  not cache. Leave JP2 off to look exactly like an A2386SX. **Whether Kickstart and janus.library accept the card there is
  not known.** The logic is simulated, that is all.
- Vampire V2 (68080): no report was found of one with any bridgeboard, for or against, nor how it caches Zorro II space. Start
  with JP2 off and the data cache off, get Janus working, then try the cache and JP2 one at a time.
- The card's Zorro side was designed for 7.09 MHz 68000 bus timing, which the Vampire has to keep to for any Zorro card.

## VGA
Not on the card. `fpga_cpu` has the logic to spare but no pins: VGA needs about 20 and there is 1 spare. Block RAM is also short, 243 kB
against the 256 kB a full VGA has. It would take a third FPGA, one more SRAM and a resistor DAC. Until then use an ISA VGA card;
A0000-BFFFF, 3B0-3DF and C0000 go to the ISA slots unless the Amiga switches the Janus screens on.

## Schematic
`kicad/`, 11 sheets, drawn by `tools/gen_full.py`, which also writes `cpu.lpf`, `bridge.lpf` and the parts list.
`tools/check_full.py` compares KiCad's netlist with the intended one and follows the 386, memory, Zorro and ISA lines from
end to end. KiCad ERC: 0 errors, 6 expected warnings (386 outputs into the two-way pins of U6).

- 386 pinout checked on all 132 pins against Intel 231630-011, Intel 231746-001 (1986) and ardent-tool.com.
- SRAM pins read from the drawing in ISSI's data sheet. Its text layer lists pins 36 and 37 in the wrong order: 36 is VDD, 37 is VSS.
- U5's socket footprint is not drawn yet.

## Memory map
| Address | |
|---|---|
| 000000-09FFFF, 100000 to the end of the memory fitted | SRAM |
| D0000 or A0000 | Janus buffer, 64 kB |
| B0000-B1FFF, B8000-BFFFF | Janus mono and colour memory, when switched on by the Amiga; otherwise ISA |
| C0000-FFFFF | copied from flash to SRAM at power-up, per 16 kB block; blocks not loaded go to ISA |
| the rest below 16 MB | ISA |
| above that | reads FF, no ISA cycle |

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
  and a floppy controller on ISA. The boot floppy (`sim/boottest.asm`) reads and writes both disks through the BIOS, fills and checks a block in every 8 MB bank and echoes
  keys typed on the Amiga. A self-test ROM (`sim/selftest.asm`) runs first. About two minutes. Fetches tiny386 and
  the BIOS from GitHub; neither is included here. Protected-mode paging is not modelled.
- `sim/dos.sh`: FreeDOS (kernel ke2045, FreeCOM 0.86) from a floppy: runs a batch file that writes, copies and deletes files
  on both disks, makes the hard disk bootable with `SYS`, then boots from it and answers a command typed on the
  Amiga. The copied files are compared from outside. About ten minutes. No HIMEM or EMM386, so DOS stays below 640K.
- `sim/tb.sh`: about 480 checks on the whole card at each of the four speeds, and with 8, 16, 24 and 32 MB. The 386 pin model uses the slowest data sheet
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
