# Full bridgeboard: 486, SRAM, PC chipset, DMA, ISA and Janus

**Status: Verilog simulated and fitted to the chips. In simulation it boots FreeDOS from floppy and
hard disk. Schematic drawn, PCB laid out on 6 layers. Nothing built.**

Four FPGAs, all in packages that can be soldered with an iron:

| FPGA | Does | Pins used |
|---|---|---|
| U1 `fpga_cpu`, LFE5U-45F-6TG144 | 486 bus, SRAM, DMA (2x 8237), interrupts (2x 8259), 8254, CMOS clock, keyboard, BIOS loader | 98 of 98 |
| U2 `fpga_bridge`, LFE5U-45F-6TG144 | Janus registers and 128 kB shared RAM, ISA bus, DRQ and IRQ inputs, speaker | 82, and 3 for its flash, of 98 |
| U40 `fpga_zorro`, LCMXO2-1200HC-6TG144 | the Amiga's bus, Zorro II or III by itself (`ZORRO3.md`) | 92 |
| U41 `fpga_video`, LCMXO2-4000HC-6TG144 | VGA with its own 1 MB SRAM, wires to the Pico (`VIDEO.md`) | 110, all it has but JTAG |

U1 and U2 are joined by 12 wires (`rtl/link.v`), U2 and U40 by 25; U41 sits on the 486's local bus. An older card with two FPGAs is in the history, commit `2550314`.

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

JP1 with nothing fitted is 25 MHz, the setting for a first test of any chip. **A and B together are 33 MHz with one clock more for each word**, as at 40: a
cache line takes 390 ns instead of 270, and the timing has nanoseconds to spare. Use it if A alone is not reliable. There is no
50 MHz setting: the memory path does not fit in 20 ns. So a DX2-100 (2 x 50 MHz) would run at 80 with JP1 at B.

- The voltage is printed on the chip. Many 3 V chips also ground their VOLDET pin; the card then refuses 5 V even with JP3
  fitted. Older 3 V chips may not, so do not count on it. D4 lights when the socket gets 5 V.
- The chip needs a heatsink; a DX4-120 or a 5 V DX2-66 (up to 6 W) should have a fan too.
- A 5 V DX2-66 takes up to 1.2 A from the slot's 5 V, on top of the rest of the card.
- Not every maker's 486 has been checked. Cyrix, IBM and ST chips use some pins differently (IBM application note 40004).

PC time, the ISA bus and the Amiga side always run from the 50 MHz oscillator, so none of this changes them.

## Bus and cache
- SRAM: 3 clocks for a single read or write (T1 T2 T2), 9 for a cache line. At 40 MHz, and at 33 with both jumpers, 4 and 13: at 40 the address comes too late to be used at once.
- Line cache in the CPU FPGA (`rtl/line_cache.v`): 16 KB, direct mapped, 1024 lines of 16 bytes. The first word of a line comes from the SRAM as ever; on a hit the other three
  come out of the FPGA, and the line takes 7 clocks instead of 9, 11 instead of 13 at 40 MHz. Writes go to the SRAM and into the cache, DMA puts the line out, the BIOS copy and
  shared memory never get in. **It gains little:** of 3.5 million lines that Doom fetched in play a quarter were hits, and the run as a whole took 0.5 % less time. The 486's own
  cache has had most of the repeats already (`tools/l2study.cpp` shows other sizes: 64 KB would hit two times in three). `CACHE = 0` in `fpga_cpu` leaves it out.
- More than half of the memory's time in Doom is writes, which no read cache helps. At 40 MHz a write takes 3 clocks, not 4: the FPGA looks at the address while it waits for it, and
  the data buffers go on half a clock early. That took 5.4 % off the Doom run. The simulated 486 waits for every write; a real one has four write buffers and may gain less.
  33 MHz with both jumpers keeps 4 clocks, as the setting with time to spare.
  At 40 MHz every memory line may now be 4 ns slower than worst case before the bench fails; without the quick write it was 6.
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
A VGA with VESA modes in an FPGA of its own, U41, and a Raspberry Pi Pico 2 (U39) that makes the HDMI picture. Modes, speeds and limits: `VIDEO.md`.

- It is a DVI signal on an HDMI socket: picture only, and the monitor is not asked what it can show. For a VGA monitor use an HDMI-to-VGA adapter.
- **JP5 fitted: video off.** A0000-BFFFF, 3B0-3DF and C0000-C7FFF then belong to a VGA card in an ISA slot. The Pico can be left out.
- The Janus colour and mono screens and the A0000 buffer come first where the Amiga has them switched on.
- The flash needs a VGA BIOS at C0000, for example the LGPL one from the Bochs project (`sim/vga.sh` shows how).
- Some televisions expect 720 x 480 in the narrower video range and will lose the darkest and brightest shades.
- J8 has 0.5 mm pins: it can be soldered with an iron, but needs flux and care.

Pico firmware: `PICO_SDK_PATH=... cmake -S full/pico -B build/pico && cmake --build build/pico`, then copy `bridge_hdmi.uf2` to
the Pico with its button held down. **It has never run on a real Pico.** `pico/check_timing.py` emulates the compiled code; `pico/main.c` (DMA, clocks, HSTX set-up, the two cores) has only been compiled.

## Schematic
`kicad/`, 15 sheets, drawn by `tools/gen_full.py`, which also writes the four `.lpf` files and the parts list.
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
| Address, at the SRAMs | 7.0 ns | 6.4 ns | 10.8 ns |
| Address, at `fpga_cpu` | 8.6 ns | 9.0 ns | 9.1 ns |
| Data read, at the buffers | 6.7 ns or less | 6.7 ns or less | 6.5 ns |
| WE#, OE# | 8.3 ns | 5.7 ns | 4.7 ns |

**The address lines ring** (1.0 V below ground with normal chips, 1.4 V with strong ones, 2.0 V on the first chip select; the SRAM allows 2 V for 2 ns), so the card
has to wait for them. With the video chip on them the lines are longer than on the card before, and data settle about a nanosecond later. Verdict, from the bench with all delays:

| Bus | Verdict |
|---|---|
| 25 MHz | safe |
| 33 MHz | passes with every chip and track at its slowest. The tightest path of the card is here, the address into `fpga_cpu`. Its registers are now placed beside their pins (`tools/pin_regs.py`), which leaves 3.8 ns where it was 1.4 and no longer depends on luck (`tools/pintimes.py`; `build.sh` keeps the best of 12 placements) |
| 33 MHz, A and B | a clock more a word, as at 40 |
| 40 MHz | safe, with its one clock more a word: every memory line may come 6 ns later, not 8 |

- With all neighbours switching at once WE# and OE# move by at most 0.34 V, the video SRAM's WE# by 0.48 V, the 486's clock by 0.10 V and the video chip's copy of it by 0.22 V, against 0.8 V allowed. ISA_IOW# moves by 0.31 V: it was laid again at a distance from its neighbours (`APART=` in `tools/memroute.py`; 0.90 V before).
- **Gaps in the supply layer** (`tools/si/cavity.py`, `tools/splits.py`): `si.py` takes unbroken copper under every track, but In4 is cut into four areas. This solves the areas, the ground layer above them, the ground
  copper on the back and every capacitor as a grid in time while a whole bus switches one way. It asked for 27 more capacitors of 100 nF (C197 to C223) where fast lines cross and under the contacts, which had none.
  The 5 V copper under the ISA contacts then moves 1.4 V instead of 5.2, strobes and clocks at most 0.51 V (V_SEL was at 0.71), and a memory data line that changes with all others is at most
  0.9 ns late instead of 1.5. That is with strong, fast chips; with slow ones (`-weak`), the corner in which the timing is tight, 0.3 ns. The grid leaves out losses in the tracks.
- The 486's clock goes from one pin through R35 to the 486 and through R118 to the video chip, which sees each edge about 1 ns earlier. Neither end rings (`tools/si/clk.py`).
- 74LVCH162245A in place of U8-U11 (same pins, 30 ohm built in) would damp the ringing but settle too late: 12 ns on the address lines before they were laid again.
- `tools/memroute.py` lays every memory line chip after chip along the two rows; Freerouting had joined them like a tree. That
  took the worst dip below ground on the older card from 2.15 to 1.72 V and cleaned up WE# and OE#, but did not shorten the settling.
- The 486 must see each clock edge a little before the FPGA does. How much depends on the routes inside the FPGA, which nextpnr reports but does not
  check. `tools/pintimes.py` adds them up from its delay file: 3 to 4 ns, and at least 1.8 ns to spare on every path of the 486 and the SRAM in the images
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
  at a time. All are caught with this board's logic. Running them all again showed three things the bench or the list had got wrong, none in the
  card: two drivers on the address lines for less than a clock went unseen, one fault no longer matched the text of the logic, and one had become harmless and was replaced. With the line cache and the quick write the list has 74; all are caught, and one more by the bench with delays (the last run of all 71 was before the quick write, after it those nearest to it were run again).
  The bench with delays also turned down a first placement with the cache: W/R# and M/IO# reached the registers too late at 33 MHz. `tools/pintimes.py` now looks at those lines too.
- `sim/amiga.sh`: two processors at once. vAmiga's 68000 boots a Kickstart (the free AROS one; `KICK=` takes your own) and every one of its accesses to the card is a
  Zorro II cycle on this Verilog, while the 486 runs a small ROM. Kickstart finds and places the card; then bytes, words, longs, MOVEM and TAS in the shared memory,
  16 KB passed over and back, 200 interrupts one way and 100 the other, a key, and one counter that both raise 1000 times behind a TAS/XCHG lock.
- `sim/janus.sh`: Commodore's own Binddrivers and janus.library 36.83 on that Amiga, its pc.boot on the 486. They find each other through the card with the add-on ROM
  `bios/janusrom.asm` in the flash at C8000: see `simulation/README.md`, which also says how to set all of this up and run it. With `COPY` DOS copies files to and from the Amiga, with `DISK` its hard disk is a file there. Passes under AROS on a 68000 and Kickstart 3.2 on a 68030.
- `tools/pcb_full.py` places the 449 parts, 193 of them on the back, on a 294 x 106 mm board and discards any routing: no overlaps, no clearance errors.
  `tools/pins_full.py` then exchanges FPGA pins and buffer channels so that fewer wires cross, and `tools/gen_full.py` draws the
  schematic to match.
- The rear edge is 25.4 mm past ISA pin A1, as on PC cards, with two holes (H1, H2) for a standard ISA bracket, Keystone 9202. Two
  published cards put them 20.4 and 21.3 mm from A1, so they are 4 mm wide: use M3 or 4-40 screws with washers. The bracket needs
  an opening for the HDMI plug. Not tried in a real A2000.
- **Fit in an A2000, A3000 and A4000**, on paper only; nothing has been tried. `kicad/bridgeboard486-fit-template.pdf` (`tools/template.py`) is the card at its real size on one A4 sheet.
  Commodore's drawing of a card with Zorro and ISA contacts (The Zorro III Bus Specification, 7.2) allows 337.2 mm by 114.5 mm above the slot; this one is 294.3 by 98.2 mm.

  | From Zorro pin 1, mm | D1 | A1 |
  |---|---|---|
  | this card | 55.65 | 142.00 |
  | Commodore's drawing | 55.88 | 142.24 |
  | A2000 recreations (rhaamo, iansbremner) | 55.65, 55.63 | 142.00, 141.99 |
  | A3000 daughterboard recreation (iansbremner) | 57.15 | 142.88 |

  The 0.24 mm to Commodore's figure is taken up by the ISA tongues, which are 0.9 and 0.3 mm narrower than Commodore's: none reaches more than 0.1 mm past where Commodore's would, the drawing's own tolerance. The A3000 recreation would not take Commodore's own cards either, so it is probably what is wrong: measure a real one.
  The rear edge is 25.4 mm from A1, Commodore's 23.5 mm, and the bracket holes are a PC bracket's, not a Commodore one's. Slots are 20.3 mm apart (A3000 about 20.8), so socket, 486 and heatsink
  have about 16 mm before they touch the next card; with a fan the next slot stays empty. The front end stops 43 mm short of the front card guides.
- **Layout: 6 layers** (signals, GND, signals, signals, supplies, signals), 0.16 mm tracks, 0.15 mm gaps, 0.5 mm vias with 0.2 mm holes, which leaves the
  0.15 mm of copper round a hole that PCBWay asks for (`tools/fabfix.py`).
  A 4-layer attempt with the older card did not converge. `tools/route_full.py` prepares the supplies, Freerouting 1.9.0 did
  the bulk, `tools/memroute.py` laid the memory lines again chip after chip and closed the last seven connections, `tools/edge5v.py` strengthened the
  +5 V contacts and `tools/labels.py` placed the part numbers.
- `tools/audit_full.py` and KiCad's rule check: all 3075 pins as in the schematic, nothing open, no shorts, no gaps too small. What
  is left: 13 harmless track ends, two labels that touch another line, and about 200 notes that the solder mask is open between the contacts, which is meant.
  The rule check cannot tell a contact's own track from a stray one there, so the audit looks for bare tracks among the contacts and near the bevel itself. Height 106.0 mm, 98.2 mm above the edge connector.
- `tools/necks.py`, run by the audit: how much copper is left at the tightest place on the way to each regulator and FPGA supply, holes taken off. Least: 1.62 mm for the 2 A of
  U30 and U31, 0.96 mm for 1.2 A from the 86-pin Zorro contacts. 1.4 mm carries 2 A some 20 degrees warmer (IPC-2221, 1 oz inside).
- **Boards made from the files of before 31 December 2026 must not be built**: I_AEN and I_IRQ3 ran bare between the ISA contacts, where the bevel cuts them, and the 5 V for the whole
  card had to pass 0.27 mm of copper beside J9.
- U30, U31 and U38 are the 6-pin TLV62569PDDC, which sheds heat better than the 5-pin one (106 instead of 188 degrees per watt); pin 5 stays open. The pull-ups that keep the card off the
  buses while the MachXO2 chips wake are 2.2k, since those chips pull down with up to 0.3 mA until then.
- `tools/eco.py` takes a change of the schematic over into the routed board; `ONLY=1` makes `tools/memroute.py` lay just what is missing.
- **Fixed on 1 January 2027:** if an ISA DMA request came in the very clock in which the 486 was about to use the link to the bridge, each waited for the other for ever, at any speed: a PC that freezes now and then while the
  floppy is read. The bench had not hit that clock until the new jumper setting moved it. It now aims for it ("ISA ports and DMA at the same moment"). CPU FPGA images from before must not be used.
- `tools/review.py` looks for what the rule check does not judge. Voltage lost in the supply layers: 25 mV at most. One hole
  (C148 pin 1) still sits in a solder pad and fourteen touch one: use a little more solder there.
- **5 V chips:** an early DX2-66 may draw 1.9 A, and Q3 then loses up to 0.11 V. Measure 5 V at the slot first; the chip wants 4.75 V.
  A 3.45 V chip is the better choice.
- `sim/timing.sh`: the bench with the real delays of chips, tracks and the four placed FPGAs. Ten combinations of slow and fast chips over the three bus speeds and both Zorro slots pass with this board's track figures,
  also with the tails of `tools/si/cavity.py` added to every memory line: 0.4 ns on data and 0.1 on addresses for slow chips, 1.0 ns on both for fast ones. The verdicts under TIMING were found by adding delay until it failed.
  At 40 MHz it was also run with VGA on, with slow and with fast chips and in a Zorro III slot.
- `sim/gate.sh`: the cells Yosys made of the Verilog run beside it on the simulated board, on the same pins, and every output pin of the four chips is compared all the time (`sim/lockstep.py`).
- `tools/powerup.py`: the supplies in ngspice, 5 V rising in 0.2 to 20 ms. No overshoot, no dips, 3.7 A at most with a 3.45 V chip and 6.8 A for a
  moment with a 5 V one if 5 V appears in 0.2 ms. Lattice wants the flash's 3.3 V up before the 1.1 V: typically 0.23 ms in hand. With every tolerance the wrong
  way it is 0.2 ms late; the FPGA then still spends its own start-up time (up to 33 ms) before it reads. If an FPGA fails to load when cold but loads with SW1 or
  SW2, look here first.
- FPGA pins: all 144 agree with Lattice's table FPGA-SC-02034, the 98 signal pins with Project Trellis as well. The Zorro edge agrees with LIV2's RIPPLE IDE
  card in position, side and signal of all 100 contacts, the ISA edge with KiCad's, the 486 socket's orientation with ST's top view.
- Read a second time, from the makers' papers and without the notes above: the regulators, gates, SRAM (its drawing), HDMI socket and Pico; both MachXO2 against Lattice's pinout file (pin 129, called VCCP in places, is not
  connected inside and open on Lattice's own board too); all 198 contacts of J1 and J4 against two recreated A2000 boards and an A3000 one. No differences.
- `tools/placecheck.py` builds every part anew from the placement list and looks for its pads on the board: all 2262 fall where they should. It also draws `fab/bridgeboard486-assembly.pdf`, with pin 1 in red.
- Parts looked up on 31 December 2026: Nexperia's 74LVCH16245ADGG is out of production, so U8 to U11 are TI's SN74LVCH16245ADGGR: same pins, 4.0 instead of 4.5 ns, and its slower switching off is what the bench had already.
  U40 (LCMXO2-1200HC-6TG144C) was out of stock at DigiKey, with more due in January 2027. The small parts were not looked up again.
- `tools/fab.sh` makes the files for PCBWay in `fab/` and `tools/gerbcheck.py` reads them back with gerbonara, rebuilds the connections from copper and holes
  alone and compares: 3083 pins, nothing open, nothing joined, 0.151 mm between nets, 0.30 mm from a hole's edge to other copper.
- The contacts end 0.8 mm from the edge (`tools/fingers.py`), clear of a 45 degree bevel.
- `build.sh` stops if synthesis leaves a signal unconnected. It once did, in the VGA's port decoding, and no simulation could show it.
- The boot and DOS simulations run everything on one clock; bus speeds are the bench's job.
`build.sh`: on the board's pins `fpga_cpu` reaches 66 MHz where 40 is needed and `fpga_bridge` 79 where 50 is needed. `zorro.sh`: 122 where 50 is needed. `video.sh`: 53 where 50 is needed, with a stand-in for the MachXO2-4000.

## Programming and first power-up
`build.sh` leaves `cpu.bit` and `bridge.bit` in `build/full`. They are compressed and set for a 38.8 MHz flash clock, so that each FPGA is awake about 75 ms after it
starts to read. ecppack's own settings take 4 seconds, and the Amiga would have finished looking for cards.

| Flash | Address | Contents |
|---|---|---|
| U3, through J5 | 000000 | `cpu.bit` |
| U3, through J5 | 200000 | BIOS image from `sim/mkimage.py`: VGA BIOS at C0000, `bios/janusrom.asm` assembled at C8000, PC BIOS at F0000, as `sim/janus.sh` makes it |
| U4, through J6 | 000000 | `bridge.bit` |
| U40, U41, through J9, one chain | inside the chips | `zorro.jed`, `video.jed`, made with Lattice's Diamond by `diamond/build.sh`. **Not done yet** |

A JTAG adapter with 3.3 V signals is needed. The commands, step by step: `PROGRAMMING.md`. **The first power-up, on the bench and then in the Amiga: `FIRST-POWER.md`.** Before the 486 and the Pico go in, measure 3.3 V, 2.5 V, 1.1 V and the 486's supply at the socket, with JP3 open.
Then start with JP1 open (25 MHz).

## Open
- BIOS. The Bochs project's `BIOS-bochs-legacy` (LGPL) works in simulation together with `sim/videorom.asm`, a small text-only
  video ROM. Commodore's own BIOS programs a chipset this card does not have.
- The battery-backed clock chip (U29) is wired (its clock line shares the speaker's pin) but the logic does not use it yet, so the date is lost at power-off.
- Keyboard codes from the Amiga are passed on as they come; check them against the real Janus software.
- The FPU and IRQ13 have only been tested as far as the interrupt.
