# A chip of its own for the VGA?
Not built, nothing on the board yet. `proto/` has a prototype in Verilog; `proto/run.sh` repeats the figures.

## Where the time goes now
The picture is in the 486's own SRAM. In 256 colours the 486 writes there directly, but 16-colour modes and mode X go through the planar logic, which needs four times the
SRAM accesses and has to take the bus from the 486 for them. Sending changed words to the Pico takes the bus as well.

Many writes to different addresses, or reads, MB/s in simulation:

| bus | mode | size | now: write, read | with its own chip: write, read |
|---|---|---|---|---|
| 33 MHz | planar | 8, 16, 32 bits | 4.0 5.3 6.7, 1.1 1.8 2.9 | 8.3 16.7 22.6, 2.8 4.6 6.5 |
| 40 MHz | planar | 8, 16, 32 bits | 4.0 5.5 7.8, 1.1 2.0 2.9 | 8.0 16.0 22.6, 3.2 4.9 7.1 |
| 33 MHz | 256 colours | 8, 16, 32 bits | 9.0 20.1 35.8, 6.6 11.8 26.4 | 11.1 22.2 44.4, 2.8 5.6 11.0 |
| 40 MHz | 256 colours | 8, 16, 32 bits | 7.8 15.4 31.4, 5.1 10.2 21.0 | 13.3 26.7 53.3, 3.3 6.7 12.7 |

For comparison, a VLB ET4000/W32p in a 133 MHz 486 was measured at 8, 16 and 32 MB/s writing (vogons.org, post 172991).

## The chip
A MachXO2-4000 in TQFP-144 with a 256K x 16, 10 ns or faster SRAM, both solderable with an iron.
- It listens to the local bus. Port and memory writes go into one queue in the order in which they come; the 486 does not wait unless the queue is full.
- The planar logic works from that queue on the chip's own SRAM at 50 MHz, an access a clock.
- It reads the picture out in screen order, with a VGA's own timing, and sends colour numbers and palette changes to the Pico over 10 wires.
- 512 KB leave room for a 640 x 480 mode in 256 colours, which the present design cannot have.

Size: about 2700 of 4320 logic cells and 106 of 114 pins. Clock: 45-63 MHz by placement in the fastest grade (-6), 42-50 in -5, where 50 is wanted: use -6.
The tool at hand does not know the MachXO2-4000, so these are for its relative, the MachXO3LF-4300.

Checked: 4000 random operations in all write and read modes against a reference, and a 640 x 480 x 16 picture while the 486 writes flat out, every dot right.
Not checked: text and 256 colours on the screen side, the SRAM's timing at the pins, and all of the Pico's side, whose firmware would be new.

## What it costs
- Reads in 256 colours get slower, 13 MB/s for 21. Reading ahead would help.
- Every data and address line of the local bus gets one more load and a longer track. It has little to spare at 40 MHz, so ringing and timing have to be done again.
- `fpga_cpu` has no free pin. It needs two for this (select, ready); its clock-chip and speaker lines can move to `fpga_bridge`, which has room once Zorro has its own chip.
