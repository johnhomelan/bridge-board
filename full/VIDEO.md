# The video chip
A VGA in an FPGA of its own, with its own memory. The logic is simulated with the whole card, and it is on the board: U41, its SRAM U42 and the Pico U39.

- `rtl/fpga_video.v`: MachXO2-4000 in TQFP-144 (-6 grade) and a 512K x 16, 10 ns SRAM in TSOP-44 (IS61WV51216BLL-10TLI), both solderable with an iron.
- `rtl/vga_host.v`, in `fpga_cpu`: which cycles are for it, and the read copy.
- `pico/`: the Pico 2's firmware, new.

## How it works
- It listens to the 486's local bus. `v_sel` says that a cycle is its own, `v_ok` that there is room or that the answer has come.
- Port and memory writes go into one queue of 512, in order. The 486 ends each after three clocks (four at 40 MHz) and goes on.
- The planar logic works from that queue on the chip's SRAM, an access every 20 ns. The screen comes first, then reads, then writes.
- A read waits for all writes before it. If DMA wants the bus meanwhile, the read is broken off with BOFF# and its answer kept until the 486 asks again.
- **Read copy**: 64 KB in `fpga_cpu`'s spare memory holds what a 256-colour program has written or read. Each word says which 64 KB bank it belongs to, so changing banks loses nothing.
- The picture goes to the Pico in screen order: eight data wires, a strobe for dots, a strobe for control bytes, and one wire back.

## Speed
MB/s in the test bench, many accesses one after the other, 40 MHz bus:

| | 8 bits | 16 bits | 32 bits | before, 32 bits |
|---|---|---|---|---|
| planar write | 10 | 20 | 40, 23 or so once the queue is full | 7.8 |
| planar read | 2.7 | 4.4 | 6.7 | 2.9 |
| 256 colours, write | 10 | 20 | 40 | 31 |
| 256 colours, read, in the copy | 6.7 | 13 | 27 | 21 |
| 256 colours, read, not in the copy | 4.6 | 9.3 | 15 | 21 |

The bench's 486 leaves no gap between cycles; a program will. For comparison, a VLB ET4000/W32p in a 133 MHz 486 was measured writing 8, 16 and 32 MB/s (vogons.org, post 172991).

## Modes
All of the VGA BIOS's, and VESA modes through the registers of Bochs' display adapter, which the LGPL VGA BIOS drives as it is. Memory in 64 KB banks at A0000 or in one piece at E0000000.

| | colours | HDMI |
|---|---|---|
| to 640 x 480 | 16, 256, 32768, 65536 | 640 x 480, 60 Hz |
| 320 x 200 to 400 x 300 | the same | doubled |
| 800 x 600 | 16, 256 | 800 x 600, 60 Hz: **the Pico's HDMI block then runs at 200 MHz and is sold for 150** |

What stands in the way of more, with 1 MB on the chip:
- 800 x 600 in 65536 colours and 640 x 480 in 16.7 million need about 60 MB/s to the Pico. Eight wires at 50 MHz carry 50. The BIOS is told of 896 KB, so it does not offer the first.
- 1024 x 768 at 60 Hz needs 650 Mbit/s on each HDMI pair, more than twice what the Pico is rated for.

## Size
- Video chip: about 3700 of 4320 logic cells, 5 of 10 memory blocks, 110 pins. The part has 114, and the four for JTAG are among them, so none is left.
- Clock 43-53 MHz by placement on the board's pins (two of four seeds pass), where 50 is needed. The free tools do not know the MachXO2-4000, so these figures are for the MachXO3LF-4300; **Lattice's Diamond has to confirm them.**
- `fpga_cpu`: 62 MHz where 40 is needed, 96 of 108 memory blocks. The speaker and the clock chip's data line moved to `fpga_bridge` to free its two pins.
- Pico 2: 11 pins for this and 8 for HDMI of 26. Free: GP11, 20-22, 26-28.

## Checked
- `sim/vga.sh`: every BIOS mode, 12 pictures and 27,000 reads against a second VGA (QEMU's, from tiny386), no dot different. `sim/vga.sh vesa`: 11 pictures and 35,000 reads in VESA modes.
- `sim/tb.sh`: with separate clocks for the bus and the chip, DMA breaking into reads behind a full queue, and the copy against bytes, plane masks, banks and planar writes.
- FreeDOS, EMM386 and the boot test with it on the card.
- `pico/check_timing.py`: the wires are read correctly with data up to 6.5 ns early or late, and drawing takes at most 77% of a line's time.

- With real delays of chips and tracks (`sim/timing.sh`): the local bus with this chip on it, and its own SRAM, whose address, write pulse and data keep the data sheet's times.

- Doom (`sim/doom.sh`), its demo and a game under JEMM386: 29 pictures and 476,000 reads against the second VGA, no dot different.

Not checked: a real Pico, MachXO2 or SRAM.

## Known differences from a real VGA
- A 256-colour read answered from the copy does not load the latches.
- Pictures that change their palette in the middle of a frame show the last one.
- The HDMI side runs at 60 Hz whatever the PC's side does, so fast movement may tear.
- Switching a VESA mode on clears 1 MB, which takes 10 ms; memory accesses wait for it.
