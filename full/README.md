# Full bridgeboard: 486, SRAM, PC chipset, DMA, ISA and Janus

**Status: Verilog simulated and fitted to the chips. In simulation it boots FreeDOS from floppy and
hard disk. Schematic drawn, PCB laid out on 6 layers. Nothing built.**

**The Verilog is now ahead of the schematic and the board.** It has two more FPGAs, one for video (`VIDEO.md`) and one for the Amiga's bus, Zorro II or III (`ZORRO3.md`).
`kicad/`, the factory files and the sections below on video, pins and layout still describe the card with two. The last Verilog for that board is commit `2550314`;
`sim/timing.sh` and `sim/gate.sh`, which need a board's real delays, work only there until the new one is laid out.

Two LFE5U-45F-6TG144, joined by 12 wires (`rtl/link.v`):

| FPGA | Does | Pins of 98 |
|---|---|---|
| `fpga_cpu` | 486 bus, SRAM, DMA (2x 8237), interrupts (2x 8259), 8254, CMOS clock, keyboard, VGA registers and memory, BIOS loader | 98 |
| `fpga_bridge` | Zorro II, Janus registers and 128 kB shared RAM, ISA bus, DRQ and IRQ inputs, wires to the Pico | 95, and 3 for its flash |

It replaces the Zorro + ISA card; it is not an add-on for it.

## Choosing the 486
**Set the jumpers before fitting the chip. JP3 on the wrong chip can destroy it: leave it off if in doubt.** A 5 V chip at
3.45 V just does not run.

| Chip | JP1 bus speed | JP3 voltage | JP4 multiplier |
|---|---|---|---|
| Intel or AMD DX2-66, 5 V | A (33 MHz) | fitted (5 V) | any, no such pin |
| AMD DX2-66, 3 V type | A (33 MHz) | open (3.45 V) | fitted (x2) |
| AMD DX2-80 | B (40 MHz) | as printed on the chip | 3 V type: fitted |
| DX4-100 | A (33 MHz) | open | open (x3) |
| AMD DX4-120 | B (40 MHz) | open | open (x3) |

JP1 with nothing fitted is 25 MHz, the setting for a first test of any chip. A and B together are the same as A. There is no
50 MHz setting: the memory path does not fit in 20 ns. So a DX2-100 (2 x 50 MHz) would run at 80 with JP1 at B.

- The voltage is printed on the chip. Many 3 V chips also ground their VOLDET pin; the card then refuses 5 V even with JP3
  fitted. Older 3 V chips may not, so do not count on it. D4 lights when the socket gets 5 V.
- The chip needs a heatsink; a DX4-120 or a 5 V DX2-66 (up to 6 W) should have a fan too.
- A 5 V DX2-66 takes up to 1.2 A from the slot's 5 V, on top of the rest of the card.
- Not every maker's 486 has been checked. Cyrix, IBM and ST chips use some pins differently (IBM application note 40004).

PC time, the ISA bus and the Amiga side always run from the 50 MHz oscillator, so none of this changes them.

## Bus and cache
- SRAM: 3 clocks for a single read or write (T1 T2 T2), 9 for a cache line. At 40 MHz 4 and 13: the address comes too late there to be used at once.
- **The Janus shared memory is there twice.** The real 128 KB are in `fpga_bridge`; `fpga_cpu` has a copy (64 of its memory blocks), from which the 486 reads without crossing
  the link. At 25 MHz a word takes 245 ns to read (825 before) and 400 ns to write (784); at 33 MHz 185 and 300. The rules that keep the two the same:
  - every write, by either side, is done in `fpga_bridge` first and then said over the link in that order; interrupts and answers wait until all writes before them have been said;
  - the 486's writes do not wait for an answer (8 at most on their way), but it does not read the copy until its own have come back;
  - the first 16 KB, where Janus has its locks and lists, the I/O page, and anything with LOCK# always go to `fpga_bridge`;
  - after a reset of the Amiga, or when `fpga_cpu` wakes up, `fpga_bridge` says all of it (5 ms or so), and the copy is not used before that is done.
- The 486's own cache holds SRAM only. Shared memory, the ISA bus and the BIOS copy are never cached (KEN#).
- Write-through only. A chip that can do write-back is told not to (WB/WT#).
- The card takes the bus with BOFF#, for DMA and for video memory. The 486 lets go at once, even in the middle of a cycle, and
  starts that cycle again afterwards. HOLD and HLDA are not used.
- When DMA writes to memory the card sends the address back to the 486 with EADS#, which drops its copy.
- A20 is masked inside the 486 (A20M#), which a chip with a cache needs.
- FPU errors arrive as IRQ13. IGNNE# is not connected, so a handler must clear the error with a non-waiting instruction.

## Memory: 8, 16, 24 or 32 MB
| Fit | Memory |
|---|---|
| U12, U13 | 8 MB |
| also U14, U15 | 16 MB |
| also U34, U35 | 24 MB |
| also U36, U37 | 32 MB |

All are IS61WV204816BLL-10TLI (2M x 16, TSOP-48). Fit them in that order. The card tests for each pair at power-up, before the
486 starts, and puts the size in CMOS where the BIOS reads it, so there is nothing to set. U33 picks the pair from A23 and A24.
DMA reaches the first 16 MB only, as on any AT. DOS programs need HIMEM or similar for memory above 1 MB, as usual.
For EMM386: `DEVICE=JEMM386.EXE X=D000-DFFF I=E000-EFFF FRAME=E000`. X keeps it off the Janus buffer (JEMM386 also finds that by itself). The Bochs BIOS
calls E8000-EFFFF reserved, so without I there is no room for the expanded memory window. Leave I out if an ISA card has memory there.

## Accelerators and caches (Vampire, 68030, 68040)
This is about the Amiga's processor, not the 486. A cache in it can break Janus: the PC changes the shared memory behind its back, and the same memory shows up at
three addresses (byte, word and graphics views). Commodore's bridgeboards have the same problem. Their autoconfig asks for the
Zorro II memory space (200000-9FFFFF), which accelerators normally cache.

- 68030 and 68040: run `mmu.library` or Enforcer, which mark the card as not cached, or switch the data cache off.
- JP2 fitted: the card asks for I/O space instead, in the hope of A00000-B7FFFF, which accelerators normally do not cache. **Kickstart 3.2 takes no
  notice**: it sees the flag and still puts the card at 200000. Janus works there. So JP2 is no cure for a cache.
- Tested with an emulated 68030 that is made to cache the card (`Z2CACHE=1`): plain reads of what the PC has changed go wrong at once; with the data cache off, or the card
  marked as not cached, all is well. Janus itself passed its library and file copy tests even with the card cached, but by luck: a 68030's cache is only 256 bytes.
  Zorro II has no signal by which a card could ask not to be cached. Zorro III has one, /CINH; see `ZORRO3.md`.
- Vampire V2 (68080): no report was found of one with any bridgeboard, for or against, nor how it caches Zorro II space. Start
  with JP2 off and the data cache off, get Janus working, then try the cache and JP2 one at a time.
- The card's Zorro side was designed for 7.09 MHz 68000 bus timing, which the Vampire has to keep to for any Zorro card.

## Video: VGA in the PC, HDMI out
*This is the board as laid out. For what comes next see `VIDEO.md`.*

On the card, with a jumper to turn it off. All the BIOS's modes to 640 x 480 in 16 colours and 320 x 200 in 256, and mode X; no SVGA.

- `rtl/vga.v`, in `fpga_cpu`: a VGA's registers and planar memory logic. The 256 kB of video memory are hidden parts of the
  SRAM, so they cost nothing.
- **256 colours at local-bus speed.** In the BIOS's 320 x 200 mode the 486 reads and writes video memory directly, 32 bits wide,
  as fast as any other uncached memory: three clocks a write, 43 MB/s at 33 MHz and 52 at 40 on the test bench.
- The card notes which words have changed and sends those, as they are by then, to `fpga_bridge` and on over three wires (25 MHz
  clock, two data) to a **Raspberry Pi Pico 2** (U39). Anything overwritten before its turn is never sent. The Pico keeps
  its own copy and makes the HDMI signal with its HSTX pins, in the full 18-bit colour of a VGA. Firmware in `pico/`.
- The HDMI side is always 60 Hz: 640 x 480, or 720 x 480 while the PC shows 720 dots, as in 80-column text. Modes of 400 or 350
  lines have black bars above and below. Going from one width to the other makes the monitor blink, like any change of mode.
- It is a DVI signal on an HDMI socket: picture only, and the monitor is not asked what it can show.
- The three wires only go one way. The card also sends the whole picture again about twice a second, so an error or a late
  start puts itself right.
- **JP5 fitted: video off.** A0000-BFFFF, 3B0-3DF and C0000-C7FFF then belong to a VGA card in an ISA slot. The Pico can be
  left out.
- The Janus colour and mono screens and the A0000 buffer come first where the Amiga has them switched on.
- The flash needs a VGA BIOS at C0000, for example the LGPL one from the Bochs project (`sim/vga.sh` shows how).
- Part of the video memory lies under E0000-EFFFF, so the VGA is off if the flash holds a BIOS there. The usual 64 kB ones do not.

Limits:
- The Pico's frames are not in step with the retrace bit in port 3DA, nor at the PC's 70 Hz, so fast animation may tear.
- The wires carry 5 MB/s or so: a whole 320 x 200 picture in about 13 ms, a whole 640 x 480 one in about 30.
- After a read in 256 colours the latches hold only the bytes that were read, where a real VGA loads all four.
- Palette and scroll changes are taken once a frame. Effects that change them in the middle of a frame do not show.
- The border colour is black.
- 16-colour modes and mode X go through the planar logic and a queue of 32 SRAM words, so that the bus changes hands once for many
  writes. At 40 MHz: 5.1 MB/s in single bytes, 7.4 in double words; at 33 MHz 4.2 and 5.9. Reads in these modes are slow.
- Some televisions expect 720 x 480 in the narrower video range and will lose the darkest and brightest shades.
- J8 has 0.5 mm pins: it can be soldered with an iron, but needs flux and care.

Pico firmware: `PICO_SDK_PATH=... cmake -S full/pico -B build/pico && cmake --build build/pico`, then copy `bridge_hdmi.uf2` to
the Pico with its button held down. **It has never run on a real Pico.** What has been checked:
- `pico/vga_core.c`, which decodes the words and draws the lines, is the same code in the simulation, and so is `pico/hdmi.h`,
  which makes the HDMI commands. The simulation expands them and checks every sync symbol and dot of the frame.
- `pico/check_timing.py`: the wires are read correctly with data up to 6 ns early or late, and drawing a line takes at most
  92% of the time there is, by emulating the compiled code with the Cortex-M4's timing table. That is tight. If a line is
  late an old one is shown in its place; the monitor stays in step.
- `pico/main.c` (DMA, clocks, HSTX set-up, the two cores) has only been compiled. Its HSTX set-up follows Raspberry Pi's
  `dvi_out_hstx_encoder` example.

## Schematic
`kicad/`, 13 sheets, drawn by `tools/gen_full.py`, which also writes `cpu.lpf`, `bridge.lpf` and the parts list.
`tools/check_full.py` compares KiCad's netlist with the intended one and follows the 486, memory, Zorro and ISA lines from
end to end. KiCad ERC: 0 errors, 6 expected warnings (486 outputs into the two-way pins of U6).

- 486 pinout: taken from the table in AMD 20736B and compared, all 168 pins, with the drawing in the same data sheet. J1 is wired
  for Intel's DX4 as well (VCC5).
- SRAM pins read from the drawing in ISSI's data sheet. Its text layer lists pins 36 and 37 in the wrong order: 36 is VDD, 37 is VSS.
- U5's footprint is a plain 168-pin 17 x 17 socket seen from the component side. Check it against the socket you buy: a 237-pin Socket 3
  does not fit it.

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
one ISA cycle plus one SRAM cycle; the 486 only gives up its bus for the SRAM cycle and goes on from its cache. DRQ is read again after each transfer before
the next can start. Not supported: bus-master cards, memory-to-memory, DMA to memory on an ISA card.

## TIMING
486 figures: Intel 271329-003 for the DX2-66 and AMD 20736B, both for a 33 MHz bus: outputs 14 ns, setup 5 ns, hold 3 ns.
**No 40 MHz figures from AMD were found**, so the 33 MHz ones are used there too. Buffers 4.5 ns, U33 6.5 ns, SRAM 10 ns. The tracks: `tools/si` rebuilds the 65 memory
lines from the board file for PCBWay's 6-layer build and runs them in ngspice, with weak, normal and strong chips. The chips are
estimated from their data sheets, not maker's models, so take the numbers as a guide.

| Settled at the listener after | weak | normal | strong |
|---|---|---|---|
| Address, at the SRAMs | 8.1 ns | 5.5 ns | 9.7 ns |
| Data read, at the buffers | 5.5 ns | 5.5 ns | 5.7 ns |
| WE#, OE# | 7.9 ns | 6.0 ns | 3.7 ns |

**The address lines ring** (1.2 V below ground with normal chips, 1.7 V with strong ones; the SRAM allows 2 V for 2 ns), so the card
has to wait for them. The next word of a burst, the tightest step, then needs 52 ns at worst:

| Bus | Have | Verdict |
|---|---|---|
| 25 MHz | 80 ns | safe |
| 33 MHz | 60 ns | safe, 8 ns over |
| 40 MHz | 75 ns, one clock more a word than the others | safe; the 50 ns of two clocks would not be with slow chips |

- With all neighbours switching at once WE# and OE# move by at most 0.44 V and the 486's clock by 0.24 V, against 0.8 V allowed.
- 74LVCH162245A in place of U8-U11 (same pins, 30 ohm built in) would damp the ringing but settle too late: 12 ns on the address lines before they were laid again.
- `tools/memroute.py` lays every memory line chip after chip along the two rows; Freerouting had joined them like a tree. That
  took the worst dip below ground from 2.15 to 1.72 V and cleaned up WE# and OE#, but did not shorten the settling.
- The 486 must see each clock edge a little before the FPGA does. How much depends on the routes inside the FPGA, which nextpnr reports but does not
  check. `tools/pintimes.py` adds them up from its delay file: 4 ns, and at least 1.2 ns to spare on every path of the 486 and the SRAM in the images
  that `build.sh` makes now. It refuses a placement with less than 1 ns. **Until this was looked at the images had a lead of 10 ns instead of the 2.5 meant,
  and would have failed at any speed**: the 486 moved its address while the SRAM was still being written.
- Pad delays are Project Trellis's, the clock tree is worked out from Lattice's data sheet and the fastest chip is taken as twice as fast as the slowest.
  A scope on U5 pin C3 and ADS# is still a good idea; `CPHASE` in `clocks.v` moves the lead in steps of 1.25 ns.

## LOCK#
Janus shares lock bytes that either processor takes by reading and writing them in one go: TAS on the Amiga, XCHG on the 486. The 486 marks its pair of
cycles with LOCK# (U5 N15, through a spare channel of U6 to pin 107 of U1). The Amiga cannot be made to wait, so the 486 gives way: see `fpga_bridge.v`.
Without it both can own a lock, or it stays taken for ever; the bench shows both within a few hundred tries.
With a 68020 or better in the Amiga TAS is two separate bus cycles and cannot be protected; see `simulation/README.md`. Janus itself uses flags, not TAS.

## Checks
- `sim/vga.sh`: the VGA BIOS sets 11 modes or variants and a test floppy draws in each, with thousands of random register and memory
  operations. Each read and each picture is compared with a second VGA (tiny386's, from QEMU): all the same, dot for dot.
  With one word in 5000 spoiled on the wires the picture is right again within 1.2 s. FreeDOS also runs on it.
- `sim/boot.sh`: boots the Bochs project's BIOS on the whole card. The instructions run in tiny386; every bus cycle goes
  through a model of the 486's pins and its 8 KB cache into this Verilog, with an Amiga reading the screen over Zorro and models of an IDE disk
  and a floppy controller on ISA. The boot floppy (`sim/boottest.asm`) reads and writes both disks through the BIOS, fills and checks a block in every 8 MB bank and echoes
  keys typed on the Amiga. A self-test ROM (`sim/selftest.asm`) runs first. About two minutes. Fetches tiny386 and
  the BIOS from GitHub; neither is included here. The FPU is not modelled. With
  invalidation switched off (`NOSNOOP=1`) the DMA and floppy tests fail, as they should.
- `sim/dos.sh`: FreeDOS (kernel ke2045, FreeCOM 0.86) from a floppy: runs a batch file that writes, copies and deletes files
  on both disks, makes the hard disk bootable with `SYS`, then boots from it and answers a command typed on the
  Amiga. The copied files are compared from outside. About ten minutes. HIMEM and EMM386: `sim/emm.sh`.
- `sim/emm.sh`: FreeDOS with HimemX 3.40 and JEMM386 5.87, the 486 in virtual 8086 mode with its page tables read and marked over the bus. `sim/memtest.asm`
  writes 28 MB of XMS (2 KB in each, across a page boundary) and 100 pages of EMS and reads them back, then has a file read from floppy, by DMA, into expanded and
  into upper memory. Passes with VGA off and on, and with A20 off at the start (`A20OFF=1`), so that HIMEM has to switch it. QEMU gives the same results.
  Microsoft's HIMEM.SYS and EMM386.EXE have not been tried, nor Windows. For a DOS extender see `sim/doom.sh`. About five minutes.
- `sim/doom.sh DIR`: Doom (shareware 1.9, not included) with VGA on: DOS/4GW, 32-bit protected mode and mode X. Two runs, both to the end and back to DOS:
  the first 70 tics of its first demo with HIMEM only, and a game under JEMM386 where the Amiga's keyboard walks, shoots and quits. The picture was compared
  with the reference VGA's 30 times: no dot differed. 2048 reads in each run were left out: Doom reads a few cells it has not written since leaving
  the BIOS's 256-colour mode, which the reference stores differently from a real VGA. No sound card is modelled, and the frame rate says nothing about the real card's. An hour or so each.
- `sim/tb.sh`: 560 to 2050 checks on the whole card at each bus speed, with 8, 16, 24 and 32 MB, with VGA off and on, and with the two FPGAs waking in either order. The 486 pin model uses the slowest data sheet
  delays, drives X until then and checks setup and hold; the Amiga runs at 7.09 MHz; ISA cards cover memory, I/O and DMA. It also checks that
  two drivers are never on one wire. `sim/faults.py` plants faults one
  at a time. The 22 that concern the video and Zorro chips, the read copy and the Amiga's locks are all caught; the others were last run with the older card.
- `sim/amiga.sh`: two processors at once. vAmiga's 68000 boots a Kickstart (the free AROS one; `KICK=` takes your own) and every one of its accesses to the card is a
  Zorro II cycle on this Verilog, while the 486 runs a small ROM. Kickstart finds and places the card; then bytes, words, longs, MOVEM and TAS in the shared memory,
  16 KB passed over and back, 200 interrupts one way and 100 the other, a key, and one counter that both raise 1000 times behind a TAS/XCHG lock.
- `sim/janus.sh`: Commodore's own Binddrivers and janus.library 36.83 on that Amiga, its pc.boot on the 486. They find each other through the card with the add-on ROM
  `bios/janusrom.asm` in the flash at C8000: see `simulation/README.md`, which also says how to set all of this up and run it. With `COPY` DOS copies files to and from the Amiga, with `DISK` its hard disk is a file there. Passes under AROS on a 68000 and Kickstart 3.2 on a 68030.
- `tools/pcb_full.py` places the 347 parts on a 294 x 106 mm board and discards any routing: no overlaps, no clearance errors.
  `tools/pins_full.py` then exchanges FPGA pins and buffer channels so that fewer wires cross, and `tools/gen_full.py` draws the
  schematic to match.
- The rear edge is 25.4 mm past ISA pin A1, as on PC cards, with two holes (H1, H2) for a standard ISA bracket, Keystone 9202. Two
  published cards put them 20.4 and 21.3 mm from A1, so they are 4 mm wide: use M3 or 4-40 screws with washers. The bracket needs
  an opening for the HDMI plug. Not tried in a real A2000.
- **Layout: 6 layers** (signals, GND, signals, signals, supplies, signals), 0.16 mm tracks, 0.15 mm gaps, 0.5 mm vias with 0.2 mm holes, which leaves the
  0.15 mm of copper round a hole that PCBWay asks for (`tools/fabfix.py`).
  A 4-layer attempt stayed at about 190 connections to sort out in each pass after twelve passes. `tools/route_full.py` prepares the supplies, Freerouting 1.9.0 did
  the bulk, `tools/finish_full.py` closed the last 14 connections, `tools/edge5v.py` strengthened the +5 V contacts, `tools/memroute.py`
  laid the memory lines again and `tools/labels.py` placed the part numbers.
- `tools/audit_full.py` and KiCad's rule check: all 2494 pins as in the schematic, nothing open, no shorts, no gaps too small. What
  is left: harmless track ends, three labels that touch another line, and about 210 notes that the solder mask is open between the contacts, which is meant. Height 106.0 mm, 98.2 mm above the edge connector.
- `tools/review.py` looks for what the rule check does not judge. Voltage lost in the supply layers: 26 mV at most. One hole
  (U26 pin 16) still sits in a solder pad and seven touch one: use a little more solder there.
- **5 V chips:** an early DX2-66 may draw 1.9 A, and Q3 then loses up to 0.11 V. Measure 5 V at the slot first; the chip wants 4.75 V.
  A 3.45 V chip is the better choice.
- `sim/gate.sh`: the same bench on the cells Yosys made of the Verilog, before placement. The BIOS image and the ISA reset pulse are shortened.
- `tools/powerup.py`: the supplies in ngspice, 5 V rising in 0.2 to 20 ms. No overshoot, no dips, 3.7 A at most with a 3.45 V chip and 6.8 A for a
  moment with a 5 V one if 5 V appears in 0.2 ms. Lattice wants the flash's 3.3 V up before the 1.1 V: typically 0.23 ms in hand. With every tolerance the wrong
  way it is 0.2 ms late; the FPGA then still spends its own start-up time (up to 33 ms) before it reads. If an FPGA fails to load when cold but loads with SW1 or
  SW2, look here first.
- FPGA pins: all 144 agree with Lattice's table FPGA-SC-02034, the 98 signal pins with Project Trellis as well. The Zorro edge agrees with LIV2's RIPPLE IDE
  card in position, side and signal of all 100 contacts, the ISA edge with KiCad's, the 486 socket's orientation with ST's top view.
- `tools/fab.sh` makes the files for PCBWay in `fab/` and `tools/gerbcheck.py` reads them back with gerbonara, rebuilds the connections from copper and holes
  alone and compares: 2502 pins, nothing open, nothing joined, 0.150 mm between nets, 0.30 mm from a hole's edge to other copper.
- The contacts end 0.8 mm from the edge (`tools/fingers.py`), clear of a 45 degree bevel.
- `build.sh` stops if synthesis leaves a signal unconnected. It once did, in the VGA's port decoding, and no simulation could show it.
- The boot and DOS simulations run everything on one clock; bus speeds are the bench's job.
`build.sh`: on the schematic's pins `fpga_cpu` reaches 65 MHz where 40 is needed and `fpga_bridge` 69 where 50 is needed.

## Programming and first power-up
`build.sh` leaves `cpu.bit` and `bridge.bit` in `build/full`. They are compressed and set for a 38.8 MHz flash clock, so that each FPGA is awake about 75 ms after it
starts to read. ecppack's own settings take 4 seconds, and the Amiga would have finished looking for cards.

| Flash | Address | Contents |
|---|---|---|
| U3, through J5 | 000000 | `cpu.bit` |
| U3, through J5 | 200000 | BIOS image from `sim/mkimage.py`: VGA BIOS at C0000, `bios/janusrom.asm` assembled at C8000, PC BIOS at F0000, as `sim/janus.sh` makes it |
| U4, through J6 | 000000 | `bridge.bit` |

A JTAG adapter with 3.3 V signals is needed. Before the 486 and the Pico go in, measure 3.3 V, 2.5 V, 1.1 V and the 486's supply at the socket, with JP3 open.
Then start with JP1 open (25 MHz).

## Open
- BIOS. The Bochs project's `BIOS-bochs-legacy` (LGPL) works in simulation together with `sim/videorom.asm`, a small text-only
  video ROM. Commodore's own BIOS programs a chipset this card does not have.
- The battery-backed clock chip (U29) is wired (its clock line shares the speaker's pin) but the logic does not use it yet, so the date is lost at power-off.
- Keyboard codes from the Amiga are passed on as they come; check them against the real Janus software.
- The FPU and IRQ13 have only been tested as far as the interrupt.
