# A2000 486 bridgeboard: Zorro II / Janus prototype

The Amiga side of the bridgeboard (FPGA B), for a Zorro-only test card with no PC processor.
It has not run on hardware yet.

The next step, the same card with the ISA slots added, is in `isa/`.
The full card, with a 486 (DX2-66 to DX4-120), up to 32 MB and DMA, is in `full/`, with VGA to HDMI through a Raspberry Pi Pico 2: schematic drawn and a 6-layer PCB laid out, nothing built; the logic boots FreeDOS in simulation.

Simulation: `simulation/setup.sh`, then `simulation/test.sh`; see `simulation/README.md`.

## Files
- `rtl/z2_janus.v`      Zorro II slave, address windows, read path
- `rtl/z2_autoconfig.v` manufacturer 513, product 0x67, 512 kB
- `rtl/janus_regs.v`    Janus control registers and interrupts
- `rtl/janus_ram.v`     128 kB dual-port RAM
- `rtl/proto_top.v`     pins for the prototype card
- `sim/tb.v`, `sim/run.sh`  self-checking testbench (needs Icarus Verilog)
- `proto.lpf`           clock and pin locations, generated from the same table as the schematic
- `kicad/`              KiCad schematic (saved in KiCad 7 format), symbols, footprint, BOM, PDFs and the routed board

## Results
- Layout: 4 layers (signals, GND, 3.3 V with a 1.1 V area, signals), 0.2 mm tracks, 0.15 mm gaps,
  0.5 mm vias with 0.3 mm holes. KiCad's design rule check finds no errors, no warnings and nothing unconnected.
- Independent audit (`tools/audit.py`): all 634 pins on the board match the schematic netlist.
- Simulation: 517 checks pass at 7.09 MHz 68000 timing with a 50 MHz FPGA clock.
- LFE5U-45F-6TG144 on the schematic's pins: 54 I/O, 64 of 108 block RAMs, about 1% of logic,
  72 to 78 MHz maximum against 50 MHz needed.
- Schematic: 634 pin connections in KiCad's exported netlist match the design table.
  KiCad 7.0.11's Electrical Rules Checker reports 0 errors and 0 warnings.

Build with Yosys 0.33, run from this folder:

    yosys -p "read_verilog -sv rtl/*.v; synth_ecp5 -top proto_top -json p.json"
    nextpnr-ecp5 --45k --package TQFP144 --speed 6 --json p.json --lpf proto.lpf --textcfg p.config
    ecppack --compress --freq 62.0 p.config p.bit

## Where the behaviour comes from
WinUAE's `x86.cpp` (board type 2386). That is an emulator, not Commodore documentation.

Differences and unknowns to check against a real A2386SX or its schematics:
1. **Byte accesses in the word view.** WinUAE reads an odd address as that same byte.
   Hardware that swaps byte lanes returns the other byte of the pair. This design swaps lanes.
2. **16-bit accesses to the I/O view.** WinUAE puts the even byte in the low half.
   This design uses normal 68000 lanes. Byte accesses to the registers agree.
3. **Reading 1FF5 (release PC reset).** WinUAE also stalls the Amiga for about one raster line,
   because janus.library uses a CPU delay loop. This design does not stall.
4. Writes in the graphics view are ignored, as in WinUAE.

## Board notes
- Zorro signals pass through 74LVC16245A buffers at 3.3 V.
- `z_dbuf_dir` high means card to Amiga. Pull `z_dbuf_oe_n` up so the buffers stay off
  until the FPGA has loaded.
- Pull `z_slave_n` and `z_cfgout_n` up for the same reason.
- `int2_drive` is active high. Use it to switch an open-drain driver on /INT2.
- With no PC fitted, writing a keyboard byte to I/O offset 1FFF sets status bit 4.
  Clear the mask at 1FF9 first and you get an INT2, which tests interrupts from the Amiga alone.

## Before ordering a PCB
1. Rerun KiCad's Electrical Rules Checker after any schematic change.
2. Edge connector: 50 fingers a side at 2.54 mm, even pins on the component side, odd on the back.
   With the fingers down and components facing you, pins 1/2 are at the far right.
   The layout matches three published boards (Sgw32/AmigaSID, call286/AmigaSID, ZoRAM).
   call286 reports its boards working in a Zorro II adapter on an A500, not in an A2000.
   Order 1.6 mm board, gold fingers (ENIG or hard gold) and a bevelled edge.
   Before first power-up, meter the empty A2000 slot: pins 5 and 6 should be +5 V.
3. Confirm on Lattice's package drawing that the 144-pin TQFP has no metal pad underneath.
   The pinout file lists none.

## Checked against published data
- FPGA power and configuration pins: Lattice ECP5U-45 pinout, FPGA-SC-02034 rev 3.0.
  Pins 109 and 144 are VCC (1.1 V) on the 45F but unconnected on the 25F.
- Bucks: TI TLV62569 datasheet. Pinout, feedback (0.6 V reference, lower resistor under 200k),
  10 to 47 uF total output capacitance, 4.7 uF or more at the input. TI also suggests an optional
  6.8 pF feed-forward capacitor, which is not fitted.
- /SLAVE: the Zorro II limit is 35 ns after /AS (A500/A2000 Technical Reference Manual).
  Estimated worst case about 28 ns: buffer 4.0, FPGA fabric 10.9, FPGA pins 5 (an allowance, as
  nextpnr does not model them), U5 8.5. From /AS alone it is about 24 ns.

## Start-up
This package cannot load by quad SPI. The compressed file is about 334 kB, so roughly 45 ms at
62 MHz one bit wide (150 ms uncompressed). The size grows as logic is added.

## Regenerating the schematic
`tools/pcb.py` places the parts and discards any layout work in the board file.
`tools/autoroute.sh` places, lays the power copper, runs Freerouting 1.9.0 and checks the result.
The router is random: it took several runs to get a complete board, and a rerun will differ from the
committed one. Capacitors C29, C38, C42 and C46 under the FPGA have no printed label; all are 100n.
`tools/build.sh` rebuilds the schematic and `proto.lpf` from one connection table in
`tools/gen.py`, then checks KiCad's netlist against it. It overwrites hand edits to the schematic,
so stop using it once you start editing in KiCad.

## Licence
MIT, covering the hardware design files as well as the code. See `LICENSE`.
