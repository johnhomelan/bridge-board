# Zorro II + ISA prototype card

The Zorro test card plus the ISA fingers, still with no PC processor. The Amiga drives the ISA slots through
the FPGA, so the ISA side can be tested with real cards first. The bus controller
(`rtl/isa_master.v`) has a plain request interface and is meant to be reused for the full card.

**Status: Verilog simulated, schematic drawn, board routed. Nothing has been built.**

## What the Amiga sees
Two boards in one slot: the A2386SX-compatible Janus board, then a 128 kB board, manufacturer 2011,
product 1. 2011 is the ID set aside for hackers' test boards; get a proper one before sharing hardware.

| Offset | Use |
|---|---|
| 00000-0FEFF | ISA I/O ports 0000-FEFF |
| 0FF00-0FFFF | registers, listed at the top of `rtl/z2_isa.v` |
| 10000-1FFFF | 64 kB window on ISA memory, address bits 23-16 from the PAGE register |

The Amiga waits (XRDY) while an ISA cycle runs. A card that never answers is given up on after
about 19 us, reads FF and sets a flag.

## Supported
- 8 and 16-bit memory and I/O cycles, split automatically for 8-bit cards, IOCHRDY waits, refresh,
  11 interrupt lines and IOCHCK. BCLK is 8.33 MHz, OSC 14.318 MHz.

Not on this board: DMA (so no floppy controllers or Sound Blaster playback; see `full/`), bus-master cards, 0WS (ignored).

## Checks
- `sim/run.sh`: 582 checks through a model of the whole card with five ISA cards, including bus-rule
  checks on setup, hold and strobe widths. Planted faults are caught.
- All 98 ISA fingers traced to the right FPGA pin in KiCad's netlist; 1076 connections match the table.
- KiCad ERC: 0 errors, 5 expected warnings (unused inputs of the one-way buffer U13 tied to GND).
- Fits the LFE5U-45F-6TG144 on its real pins: 91 I/O, 3% of logic, 84 MHz against 50 needed.
- /SLAVE: about 22 ns after /AS, 27 ns after the address, against the 35 ns limit. U5 is an LVC part
  here and /AS goes straight to the last gate in the FPGA.

- Board (`kicad/isa_proto.kicad_pcb`): 280 x 85 mm, 4 layers, 0.2 mm tracks, 0.3 mm holes. KiCad DRC: 0 violations,
  0 unconnected. 1076 pins on the board match the netlist.

## Watch on the first board
- The tracks from the FPGA to the ISA buffers are up to 250 mm long and run side by side for much of that. The FPGA
  drives them with its slow edges, but crosstalk has not been simulated. Look at the ISA strobes, BALE and BCLK with a scope.
- The +5 V copper on the back is in pieces, joined by 1.5 mm links on the inner power layer. The longest
  (60 mm, along RN3) leaves a slot in the 3.3 V copper that some back-layer signals cross.
- Gold-plate and bevel the finger edges. The board outline has not been tried in a real A2000.

## Mechanical
Measured from the rhaamo/kicad-amiga2000 motherboard and checked on photos of a real A2386SX
(Big Book of Amiga Hardware): the spacing agrees to 0.3 mm, all three groups of fingers reach the same
depth, and the notches are about 7.6 mm deep. The ISA fingers sit
in line with the Zorro ones, odd Zorro pins on the same face as ISA rows B and D (the back). Distances
along the card from Zorro pins 1/2, away from pin 100:

| Finger | mm |
|---|---|
| D18/C18 | 12.47 |
| D1/C1 | 55.65 |
| B31/A31 | 65.80 |
| B1/A1 | 142.00 |

Only the two 16-bit ISA slots are in line with a Zorro slot.

## ISA strobes on the A2000
Nothing needs measuring first. The recreated motherboard joins C9 (MEMR#), C10 (MEMW#) and B12 (SMEMR#), which would make
this card's drivers fight, but that is a labelling mistake in the recreation. Commodore's own schematic (A2000-CR, drawing
312721, sheet 7 of 12, copy at http://amiga.serveftp.net/Schematics/A2000_schematics/A2000-ISAslots.jpg) shows B11, B12, C9
and C10 as four separate wires, each with its own 4.7k pull-up in RP705; C10 is merely labelled MEMR there too.
RP705 also pulls up B13, B14, MEMCS16 and IOCS16. The address and data lines each have 1000 pF and 1k in series to ground
(RP700 to RP704). This is the A2000-CR (rev 4 and later); the older German A2000 has not been checked.

## Rebuild
`CARD=isa tools/build.sh` regenerates the schematic and `isa_proto.lpf`. `CARD=isa tools/autoroute.sh` places and
routes the board from nothing, which takes about 25 minutes and replaces the tracks in the board file.
`CARD=isa python3 tools/audit.py` compares the board with the netlist.
