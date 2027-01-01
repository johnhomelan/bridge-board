# First power-up, one step at a time

Do this on the bench, outside the Amiga, with a supply whose current you can limit. J10 feeds 5 V in: the square pin is +, the round one ground.
**Never connect J10 while the card is in a slot**: it is joined to the Amiga's own 5 V.

You need: a bench supply with a current limit, a multimeter, a 3.3 V JTAG adapter (`PROGRAMMING.md`), and from step 6 on an oscilloscope if you have one.

Stop at the first step that does not come out as written. Nothing later will work, and carrying on can cost chips.

## 1. Nothing connected
Look at pin 1 of every chip against `fab/bridgeboard486-assembly.pdf` (red dots). No 486, no Pico, no battery. JP1 to JP6 open.

Measure to ground (TP4 or TP5), minus lead on ground. The figures are a rough guide, not measured on a real card; what matters is that none is near 0 ohm.

| Where | Supply | Bad if |
|---|---|---|
| J10, square pin | 5 V | under 50 ohm |
| TP6 | 3.3 V | under 10 ohm |
| TP1 | 1.1 V | under 2 ohm: two large FPGAs hang on it, so it reads low when healthy |
| TP2 | 2.5 V | under 20 ohm |
| TP3 | 486 | under 50 ohm |

## 2. Supplies
Set the supply to 5.0 V and 300 mA and switch on. It must not stay in current limit. D2 (3.3V) lights.

| Where | Wanted |
|---|---|
| TP6 | 3.23 to 3.40 V |
| TP1 | 1.05 to 1.15 V |
| TP2 | 2.43 to 2.57 V |
| TP3 | 3.35 to 3.57 V, with JP3 open |

U30, U31, U38 and their coils stay cool to the touch. If one supply is missing, look at its regulator first: turned round, or a pin not soldered.
If 3.3 V is missing the 1.1 V is missing too, because it waits for the 3.3 V.

Fit JP3 only for a 5 V 486. Many 3.45 V chips ground their VOLDET pin, and TP3 then stays at 3.45 V all the same, but not all do: go by the voltage printed on the chip. With the socket empty and JP3 fitted TP3 goes to 5 V: a good
test of Q2 and Q3. Take JP3 out again.

## 3. The four FPGAs answer
Raise the limit to 1 A. With `openFPGALoader --detect`, or Diamond's programmer:

| Header | Must find |
|---|---|
| J5 | LFE5U-45 |
| J6 | LFE5U-45 |
| J9 | LCMXO2-1200HC and LCMXO2-4000HC, both in one chain |

No answer: check 3.3 V and ground on the header's pins 1 and 2, then the four JTAG pins of that chip under a magnifier.

## 4. Program them
Zorro and video chip first (J9), then the bridge (J6), then the CPU FPGA and the BIOS (J5): order and commands in `PROGRAMMING.md`. Switch off and on.

R26 and R14, at the end away from 3.3 V, are DONE of the bridge and the CPU FPGA: both must be at 3.3 V within a second of switching on. If not, press SW2 or SW1: if that helps, see `tools/powerup.py`
in `README.md`; if not, read the flash back.

The supply now gives a few hundred milliamperes. Feel U1, U2, U40 and U41: warm is right, too hot to hold a finger on is not.

## 5. In the Amiga, without a 486
Switch both off and take the bench supply off J10. Fit the Zorro slot that has an ISA slot in line. Fit JP6 in an A3000 or A4000 for this first try, so that the card stays a simple Zorro II one.

- The Amiga must start as it does without the card. If the screen stays black, take the card out at once and look at U16, U17, U18 and U45 to U49: these are the chips that can hold the bus.
- D3 lights: Kickstart has found the card and given it an address. `ShowConfig` lists it.
- Measure 5 V on C103 under load: 4.75 V at least.

## 6. The 486
Switch off. Start with a 3.45 V chip and JP1 open (25 MHz), JP3 open, heatsink on. Mind pin A1.

- TP3 again: 3.35 to 3.57 V.
- D1 lights when the 486 is let out of reset.
- With a scope, at the socket's pins on the back of the card: C3 is its clock, 25 MHz, clean, from about 0 to 3.3 V. S17 is ADS#: short low pulses mean that it fetches code.
- Then the Amiga side: Commodore's Janus software as in `simulation/README.md`, and its PC window.

## 7. The rest
The Pico with its firmware, then HDMI. ISA cards after that, one at a time. Zorro III by taking JP6 out. 33 MHz (JP1, pins 1-2) only when everything has run for a while at 25, 40 MHz (pins 3-4) last. If 33 MHz is not reliable fit both: 33 MHz with more time for the memory.

## Where to measure
| What | Where |
|---|---|
| 1.1 V, 2.5 V, 486, 3.3 V, 5 V | TP1, TP2, TP3, TP6, J10 |
| Ground | TP4, TP5, the bracket |
| 50 MHz | R116 (Zorro), R117 (video), R2 (CPU FPGA), R3 (bridge) |
| 486 clock | R35; socket pin C3 |
| Every 486 signal | the socket's pins, on the back |
| 486 reset, high while it waits | R44 |
| Zorro and ISA | the contacts themselves, or the 48-pin chips above them |
