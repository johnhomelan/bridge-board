# Zorro II and Zorro III on one card: what it would take
Not built. The present board is Zorro II only; it works in an A3000 or A4000 as such. Bus facts are from Dave Haynie's Zorro III specification.

## Would the software take it?
Yes, in simulation. With `Z3=1` the test Amiga (Kickstart 3.2, 68030) sees the card as a Zorro III board of 512 KB. Kickstart puts it at 40000000. Commodore's own janus.library,
Binddrivers, AutoLoad and DOSServ, unaltered, work there; DOS fills a hard disk kept by the Amiga and starts from it. Kickstart 2 or later and a 32-bit processor are needed.

## Would it be faster?
Not much by itself. One Janus disk request of 17 sectors (8.5 KB, its largest), times in ms:

| | now, Zorro II | Zorro III only | faster PC side only | both |
|---|---|---|---|---|
| Amiga moves the data | 2.5 | 0.6 | 2.5 | 0.6 |
| PC moves the data | 3.6 | 3.6 | 0.9 | 0.9 |
| Amiga's software | 2.1 | 2.1 | 2.1 | 2.1 |
| together | 8.1 | 6.3 | 5.4 | 3.6 |
| MB/s | 1.1 | 1.4 | 1.6 | 2.4 |

- Amiga: 4 clocks of 7.09 MHz for a word on Zorro II; 13.5 MB/s for Zorro III, the figure usually given for the A3000's and A4000's Buster.
- PC: measured, 825 ns for a word read through the wires between the two FPGAs. "Faster" supposes 200 ns, for example by reading ahead or by a second copy of the shared memory
  in `fpga_cpu`, which has room for one (64 of its 108 memory blocks, 8 are in use). That is a change of logic, not of the board, and helps on every Amiga.
- Software: measured in the emulator, whose disk needs no time. A real disk adds its own.
- A request for a single sector takes about 2.5 ms, of which Zorro II is 0.14. There the bus hardly matters.

## What else Zorro III brings
- /CINH: the card can say that it must not be cached. Zorro II has nothing like it.
- /LOCK: tells the card that TAS's two cycles belong together, which Zorro II with a 68020 or better cannot.

## The hardware
Same 100-pin edge. Address and data share pins: A8-A31 first, then D0-D31.

| Pins | Zorro II | Zorro III |
|---|---|---|
| A8-A15, A16-A23 | address | address, then D0-D7, D8-D15 |
| D8-D15 | data | A24-A31, then D24-D31 |
| D0-D7 | data | D16-D23 |
| A1 | address | /LOCK |
| /AS, /UDS, /LDS | strobes | /CCS, /DS3, /DS2 |
| 17, 18, 48 | /OVR, XRDY, /VPA | /CINH, /MTCR, /MTACK |
| 91 | ground | SenseZ3: floats, so a pull-up tells the slots apart |
| 97, 98 | not connected | /FCS, /DS1 |

- The address must be caught at /FCS (15 ns before to 10 ns after) and /SLAVE given within 25 ns.
- The address buffers for A8-A23 have to work both ways, and all 32 data lines are in use at once.
- **`fpga_bridge` has no pin left**: 95 and 3 for its flash, of 98. Zorro III needs about 15 more. There is no larger ECP5 without BGA.
- So a third chip, for Zorro only: a MachXO2 in TQFP-100 (79 I/O) or TQFP-144 (107-114), which can be soldered with an iron and starts at once, without a flash chip. It would do
  the decoding, /SLAVE, autoconfig for both buses and the address/data turn-round, and pass 16-bit halves to `fpga_bridge` over the pins that Zorro uses there now.
- The slot tells the card what it is, so it can choose by itself. A jumper is still wanted, to force Zorro II in an A3000 or A4000.
- This means new schematic sheets for Zorro, one more chip and buffer, and laying that end of the board again. Burst cycles (/MTCR) are best left out: many Busters do not do them.
