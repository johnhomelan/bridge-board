# Making and loading the programming files, from a Linux PC
Nothing here has been tried on a real card yet.

## 1. Make the files
| File | For | Made with |
|---|---|---|
| `cpu.bit`, `bridge.bit` | U1, U2 | `full/build.sh` (Yosys and nextpnr, free) |
| BIOS image | U3, beside `cpu.bit` | `sim/mkimage.py`, see README |
| `video.jed`, `zorro.jed` | U41, U40 | `full/diamond/build.sh` (Lattice Diamond, free licence) |
| `bridge_hdmi.uf2` | Pico 2 | the Pico SDK, see README |

Diamond 3.14 for Linux is made for Red Hat 7.9 and 8.8 and Ubuntu 20.04 and 22.04. Get the Linux RPM from latticesemi.com/diamond with a free account, and ask there for the free
**node-locked** licence. It wants the network card's address (`ip link`, the 12 digits after `link/ether`, without the colons) and lasts a year. It comes by e-mail as `license.dat`.

### On Fedora
Newer than anything Lattice supports, so give Diamond an Ubuntu 22.04 of its own inside Fedora. Toolbx does that; your home folder is the same inside and out.

    sudo dnf install toolbox git
    git clone https://github.com/johnhomelan/bridge-board
    toolbox create --distro ubuntu --release 22.04 diamond
    toolbox enter diamond

The rest is typed inside it, as on Ubuntu itself. `exit` leaves it, `toolbox rm -f diamond` removes it and Diamond with it.

### On Ubuntu, or inside that toolbox
    sudo apt update
    sudo apt install alien csh python3 libxt6 libxi6 libxft2 libxext6 libxrender1 libsm6 libice6 libfontconfig1 libfreetype6 libglib2.0-0 libusb-0.1-4
    cd ~/Downloads
    sudo alien --scripts diamond*.rpm
    sudo dpkg -i diamond*.deb
    ls /usr/local/diamond
    sudo cp license.dat /usr/local/diamond/3.14/license/
    cd ~/bridge-board
    full/diamond/build.sh

Turning the RPM into a package takes a while and needs some 15 GB of free disk. If `ls` shows another name than 3.14, use that. `build.sh` makes both files and prints how fast each chip may run.
**The video chip needs 50 MHz: do this before ordering boards.**

## 2. The adapter
Any USB JTAG adapter with 3.3 V signals that openFPGALoader knows (`openFPGALoader --list-cables`), for example an FT232H board. On Ubuntu: `sudo apt install openfpgaloader`. On Fedora, outside the toolbox:
`sudo dnf copr enable mobicarte/openFPGALoader`, then `sudo dnf install openFPGALoader`.

| Header pin | | FT232H |
|---|---|---|
| 1 | 3.3 V of the card, to measure; **do not connect it to the adapter's supply** | - |
| 2 | ground | GND |
| 3 | TCK | AD0 |
| 4 | TDI | AD1 |
| 5 | TDO | AD2 |
| 6 | TMS | AD3 |

## 3. Load them
The card needs its own power, 5 V at the edge connector. **Leave the 486 and the Pico out**, and measure 3.3 V, 2.5 V, 1.1 V and the socket's supply first (README). Ask each header what it sees before writing:

    openFPGALoader -c ft232 --detect

| Header | Chips | Command |
|---|---|---|
| J5 | U1 and its flash U3 | `openFPGALoader -c ft232 -f --verify cpu.bit` |
| J5 | the BIOS, same flash, 2 MB further | `openFPGALoader -c ft232 -f --verify -o 0x200000 --file-type raw bios.img` |
| J6 | U2 and its flash U4 | `openFPGALoader -c ft232 -f --verify bridge.bit` |
| J9 | U40 LCMXO2-1200HC, U41 LCMXO2-4000HC | `openFPGALoader -c ft232 --index-chain N -f zorro.jed`, then the same for `video.jed` |

J9 has two chips in a chain. `--detect` lists both with their numbers: take N from there, the 1200 for `zorro.jed` and the 4000 for `video.jed`.

The Pico: hold its button while plugging in its USB cable, and copy `bridge_hdmi.uf2` to the drive that appears.
