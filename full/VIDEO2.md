# A chip of its own for the VGA?
Not built, nothing on the board yet. `proto/` has a prototype in Verilog; `proto/run.sh` repeats the figures.

## Where the time goes now
The picture is in the 486's own SRAM. In 256 colours the 486 writes there directly, but 16-colour modes and mode X go through the planar logic, which needs four times the
SRAM accesses and has to take the bus from the 486 for them. Sending changed words to the Pico takes the bus as well.

Many writes to different addresses, or reads, MB/s in simulation:

| 40 MHz bus | size | now: write, read | with its own chip: write, read |
|---|---|---|---|
| planar | 8, 16, 32 bits | 4.0 5.5 7.8, 1.1 2.0 2.9 | 13.3 26.7 27.1, 3.0 4.6 6.0 |
| 256 colours | 8, 16, 32 bits | 7.8 15.4 31.4, 5.1 10.2 21.0 | 13.3 26.7 53.3, 3.0 6.0 11.9 |

These suppose that `fpga_cpu` ends a planar write after three clocks, as it does in 256 colours today; the chip's queue takes them all the same. With five, as planar writes take
now, 8 and 16 bits come to 8 and 16 MB/s.

For comparison, a VLB ET4000/W32p in a 133 MHz 486 was measured at 8, 16 and 32 MB/s writing (vogons.org, post 172991).

## A long queue for the 486's writes
In the video chip, 512 deep (3 of its 10 memory blocks; one more is the palette). Planar writes of 32 bits come in faster than the SRAM takes them, about 23 MB/s:

| writes of 32 bits in one go | 486 busy, 12 deep | 486 busy, 500 deep |
|---|---|---|
| 100 | 15.5 us | 7.5 us |
| 500 | 87 us | 37.5 us |
| 1000 | 176 us | 87 us |
| 9600, a whole 640 x 480 x 16 screen | 1705 us | 1617 us |

In all other cases the SRAM keeps up and the length makes no difference. The same queue in `fpga_cpu` would gain nothing more: there are no wires from there to the video chip but the
486's own bus, so everything would cross that a second time. What `fpga_cpu`'s spare memory could do is keep a copy of the 64 KB of a 256-colour picture for **reading**, like the one of the
Janus memory; by that one's times about 20 MB/s instead of 12. It would leave 4 of 108 blocks. Not tried.

## The chip
A MachXO2-4000 in TQFP-144 with a 256K x 16, 10 ns or faster SRAM, both solderable with an iron.
- It listens to the local bus. Port and memory writes go into one queue in the order in which they come; the 486 does not wait unless the queue is full.
- The planar logic works from that queue on the chip's own SRAM at 50 MHz, an access a clock.
- It reads the picture out in screen order, with a VGA's own timing, and sends colour numbers and palette changes to the Pico over 10 wires.
- 512 KB leave room for a 640 x 480 mode in 256 colours, which the present design cannot have.

Size: about 2700 of 4320 logic cells, 4 of 10 memory blocks, 107 of 114 pins. Clock: 47-59 MHz by placement in the fastest grade (-6), where 50 is wanted.
The tool at hand does not know the MachXO2-4000, so these are for its relative, the MachXO3LF-4300.

Checked: 4000 random operations in all write and read modes against a reference, and a 640 x 480 x 16 picture while the 486 writes flat out, every dot right; with the times of a
10 ns SRAM, 6.5 ns out of the chip and 5.5 in. For that the chip takes the SRAM's data in a quarter clock late, and WE# is low for the middle half of the clock.
Not checked: text and 256 colours on the screen side, and all of the Pico's side, whose firmware would be new.

## What it costs
- Reads in 256 colours get slower, 12 MB/s for 21, unless something is done for them: the copy above, or reading ahead.
- Every data and address line of the local bus gets one more load and a longer track. It has little to spare at 40 MHz, so ringing and timing have to be done again.
- `fpga_cpu` has no free pin. It needs two for this (select, ready); its clock-chip and speaker lines can move to `fpga_bridge`, which has room once Zorro has its own chip.
