# OpenFirmware-EverDrive-N8-ChinaVersion

[![Ko-fi](https://img.shields.io/badge/Ko--fi-apoya%20el%20proyecto%20%2F%20support%20the%20project-FF5E5B?logo=ko-fi&logoColor=white)](https://ko-fi.com/luiskaycardi)

🇪🇸 [Versión en español](#versión-en-español)

> ☕ If this firmware is useful to you, you can support its development with a donation on
> **[Ko-fi](https://ko-fi.com/luiskaycardi)**. Thank you!

**Complete free firmware** for the **EverDrive N8 China Version** (the Chinese clone of the EverDrive N8),
for both cartridge versions: **Famicom and NES**. Everything the cartridge reads from the microSD card comes from
here: **our own OS** (menu in English, Spanish, Portuguese, German, French, Polish and Russian, battery saves, Famicom Disk System), the menu RBF and
**199 mappers** in Verilog. Clean-room implementation, validated against the Mesen2 emulator with synthetic-ROM
fuzzing, simulation testbenches and real games on the console.

> 🧪 **Latest version: v1.3.0-beta7 (30 Dec 2026).** **Games and multicarts over 512 KiB**, loaded from the microSD card while
> you play and with save states (MMC5 up to 1 MiB + 1 MiB, multicarts up to 32 MiB); `.unif` ROMs; the **NSF player** opens
> `.nsfe` files and plays **all six expansion chips** at once. Both contributed by SCano92. The OS, `NSFPLAY.BIN` and every RBF
> file change, and `OSX.BIN` and the RBF files 111-119, 121, 122 and 124 are new: copy the whole `EDFC`
> folder again. Tested on a NES; not on a Famicom yet. Download it from
> [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases); details in
> [CHANGELOG.md](CHANGELOG.md).
>
> 🚀 **v1.2.1 (11 Dec 2026), minor revision.** The **NSF player** plays at the speed the file asks
> for, with the **VRC7** (`108.RBF`) and the **FDS** (`109.RBF`), a new grey screen and no screen garbage (contributed
> by SCano92); a new **"RESET restarts game"** option; menu polish. We recommend formatting the SD card and copying
> everything again. Download it from [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases); what is new in every version is in
> [CHANGELOG.md](CHANGELOG.md).
>
> 🚀 **v1.2.0 (10 Dec 2026).** **NES 2.0** headers (mappers 256-767 and submappers; new mappers 268,
> 286 and 319), an **NSF music player** with expansion sound chips (contributed by SCano92), a new **224-character
> menu font** (Windows-1252) with the selected row painted red by the
> FPGA, the game information line in its own colour (issue #16), **Game Genie** cheats you can switch on and off per
> game from the menu (and a global option, off by default), and ▲▼ that move to the next / previous page. Two more
> cartridges confirmed. Download it from [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases); what is new in every version is in
> [CHANGELOG.md](CHANGELOG.md).
>
> 🛠️ **v1.1.1 (3 Dec 2026), minor revision.** New **mapper 208** (Gouder's Street Fighter IV,
> contributed by Cappuccin0PT) and a fix for **mapper 51** (the 11-in-1 Ball Games / Side Pocket multicart did not
> start). Download it from [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases); what is new in every version is in
> [CHANGELOG.md](CHANGELOG.md).
>
> 🎉 **v1.1.0 (2 Dec 2026).** Long file names now scroll on the selected row, file extensions are
> visible, the expansion audio volume is set **per sound chip** (its own page in Options), there are **two "last game"
> options** (at power-on / after RESET), the cursor is kept after a reset in the menu, and the cursor repeat without
> delay is fixed (issue #3). Two more cartridges are confirmed: the blue EverGenesis N8 and Krikzz's original
> EverDrive N8. Download it from [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases); what is new in every version is in
> [CHANGELOG.md](CHANGELOG.md).

> Independent project: not affiliated with or endorsed by Krikzz or EverDrive. "EverDrive" is
> a trademark of its owner. This README is in English and Spanish; the rest of the documentation
> (`docs/`) is in Spanish.

## Contents

- [Tested cartridges](#tested-cartridges)
- [Installation](#installation)
- [FDS BIOS](#fds-bios)
- [Controls](#controls)
- [Menu options](#menu-options)
- [Status](#status)
- [Own OS](#own-os)
- [How it was made (clean room)](#how-it-was-made-clean-room)
- [Layout](#layout)
- [Usage (building)](#usage)
- [Thanks](#thanks)
- [License](#license)

## Tested cartridges

The firmware has been tested and works on these cartridges: Chinese clones of the EverDrive N8 and also
**Krikzz's original EverDrive N8** (the "legacy" one, with the same Cyclone II EP2C5 FPGA). **It does not work on
Krikzz's EverDrive N8 PRO**, which is different hardware. If you try it on
another cartridge, please tell us in an *issue* which one it is (ideally with a photo of the board) and how it went.

### EverDrive-N8 China Version (NES, 72 pins)

Board `V2.0 2025-1` (`WB211982`), Altera Cyclone II EP2C5 FPGA. The board the NES version was developed
on, and the one the automated test bench runs on.

<p>
<img src="docs/img/cartuchos/n8-nes-carcasa.jpg" alt="EverDrive-N8 NES, front" width="200">
<img src="docs/img/cartuchos/n8-nes-trasera.jpg" alt="EverDrive-N8 NES, back" width="200">
<img src="docs/img/cartuchos/n8-nes-placa-frente.jpg" alt="EverDrive-N8 NES, board, FRONT SIDE" width="200">
<img src="docs/img/cartuchos/n8-nes-placa-dorso.jpg" alt="EverDrive-N8 NES, board, BACK SIDE" width="200">
</p>

### EverGenesis-N8 (Famicom, 60 pins)

Board `V3.1 2024.07`, Altera Cyclone II EP2C5 FPGA. The Famicom version's board (the expansion audio
volume was calibrated with it).

<p>
<img src="docs/img/cartuchos/n8-fc-carcasa.jpg" alt="EverGenesis-N8 Famicom, front" width="200">
<img src="docs/img/cartuchos/n8-fc-trasera.jpg" alt="EverGenesis-N8 Famicom, back" width="200">
<img src="docs/img/cartuchos/n8-fc-placa-frente.jpg" alt="EverGenesis-N8 Famicom, board, FRONT SIDE" width="200">
<img src="docs/img/cartuchos/n8-fc-placa-dorso.jpg" alt="EverGenesis-N8 Famicom, board, BACK SIDE" width="200">
</p>

### EverDrive-N8 Plus, Low Power Consumption (NES)

"EverGenesis-N8 N8-Plus" shell; the board reads "Low Power Consumption".

<p>
<img src="docs/img/cartuchos/n8-plus-lp-carcasa.jpg" alt="EverDrive-N8 Plus Low Power Consumption, front" width="200">
<img src="docs/img/cartuchos/n8-plus-lp-trasera.jpg" alt="EverDrive-N8 Plus Low Power Consumption, back" width="200">
<img src="docs/img/cartuchos/n8-plus-lp-placa-frente.jpg" alt="EverDrive-N8 Plus Low Power Consumption, board (chips)" width="200">
<img src="docs/img/cartuchos/n8-plus-lp-placa-dorso.jpg" alt="EverDrive-N8 Plus Low Power Consumption, board (battery)" width="200">
</p>

### EverDrive-N8 Plus KY (NES)

"KY Technology Co., Ltd — Low Power Consumption" board, `N8 VerB`.

<p>
<img src="docs/img/cartuchos/n8-plus-ky-carcasa.jpg" alt="EverDrive-N8 Plus KY, front" width="200">
<img src="docs/img/cartuchos/n8-plus-ky-placa.jpg" alt="EverDrive-N8 Plus KY, board" width="200">
</p>

<sub>Photos by <a href="https://github.com/KRLP1">KRLP1</a>, who tested it in
<a href="https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/1">issue #1</a>.</sub>

### EverDrive-N8 Pro (clone)

Chinese clone sold as "N8 Pro"; it is not Krikzz's N8 PRO.

<p>
<img src="docs/img/cartuchos/n8-pro-placa.jpg" alt="EverDrive-N8 Pro (clone), board" width="300">
</p>

<sub>Photo by orbitaretro, from the
<a href="https://www.emu-land.net/forum/index.php?topic=70437">Emu-Land forum</a>.</sub>

Also sold on AliExpress in a blue "SuperGame N8 PRO" shell (Famicom), tested with v1.1.0 on a Twin Famicom and a
Japanese Famicom.

<p>
<img src="docs/img/cartuchos/n8-pro-supergame-frente.jpg" alt="SuperGame N8 PRO, front" width="200">
<img src="docs/img/cartuchos/n8-pro-supergame-dorso.jpg" alt="SuperGame N8 PRO, back" width="200">
</p>

<sub>Photos by <a href="https://github.com/SantiagoAcevedo">SantiagoAcevedo</a>, who tested it in
<a href="https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/8">issue #8</a>.</sub>

### Blue EverGenesis N8 (Famicom)

Translucent blue shell labelled "EverGenesis N8" and "EDN8"; board with an AGM AG16K FPGA and two Altera MAX II
CPLDs. Tested on a Simba's Junior II famiclone (it came with the factory firmware v1.24).

<p>
<img src="docs/img/cartuchos/evergenesis-n8-azul-carcasa.jpg" alt="Blue EverGenesis N8, front" width="300">
<img src="docs/img/cartuchos/evergenesis-n8-azul-placa.jpg" alt="Blue EverGenesis N8, board" width="300">
</p>

<sub>Photos by <a href="https://github.com/Kert">Kert</a>, who tested it in
<a href="https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/3">issue #3</a>.</sub>

### EverDive FC-N8 (Famicom)

Purple "EverDive" shell; board `EverDrive-N8_V01` with an Altera Cyclone II EP2C5T144C8N FPGA and an Altera MAX II
CPLD. Tested on a Famicom with Rockman 1 and 3, Gradius, Salamander, Super Mario Bros. 3 and Akumajou Dracula (FDS).

<p>
<img src="docs/img/cartuchos/everdive-fc-n8-carcasa.jpg" alt="EverDive FC-N8, front and back" width="200">
<img src="docs/img/cartuchos/everdive-fc-n8-placa-frente.jpg" alt="EverDive FC-N8, board, FRONT SIDE" width="250">
<img src="docs/img/cartuchos/everdive-fc-n8-placa-dorso.jpg" alt="EverDive FC-N8, board, BACK SIDE" width="250">
</p>

<sub>Photos by <a href="https://github.com/chipset-tech">chipset-tech</a>, who tested it in
<a href="https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/15">issue #15</a>.</sub>

### Krikzz's original EverDrive N8 ("legacy", NES)

Krikzz's original cartridge, board `V1.1 14.12.12`, with an Altera Cyclone II EP2C5T144C8N FPGA and an Altera
MAX II CPLD.

<p>
<img src="docs/img/cartuchos/n8-krikzz-v11-placa-frente.jpg" alt="Krikzz's original EverDrive N8, board, FRONT SIDE" width="300">
<img src="docs/img/cartuchos/n8-krikzz-v11-placa-dorso.jpg" alt="Krikzz's original EverDrive N8, board, BACK SIDE" width="300">
</p>

<sub>Photos by Angel Maya Marcelo, who tested it and reported it in the Facebook group, in
<a href="https://www.facebook.com/groups/592467477571536/posts/3829041603914091/?comment_id=3829180850566833&amp;reply_comment_id=3829234110561507">this comment</a>.</sub>

### EverDrive N8 China Version V1.2N (NES)

Older Chinese clone in a translucent blue shell, board revision `V1.2N 04.04.2013` with an Altera CPLD and Cypress
CY7C1049 SRAM for PRG and CHR. It works on a NES: loading is faster than with its factory firmware and it runs
unlicensed games that the factory firmware did not.

<p>
<img src="docs/img/cartuchos/n8-v12n-placa.jpg" alt="EverDrive N8 China Version V1.2N, board, BACK SIDE" width="300">
</p>

<sub>Photo by <a href="https://github.com/protoman">protoman</a>, who tested it in
<a href="https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/4">issue #4</a>.</sub>

## Installation

> **You don't need to build anything.** Everything comes in a zip from
> [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases), with more detailed
> instructions in its `LEEME.md`. Only the cartridge's BIOS (in its flash memory) is used, and it is left untouched:
> to go back to the factory firmware, just put your backup back on the microSD card.

1. **Backup.** Copy **everything** on your microSD card to a folder on your PC (above all `EDFC/` and your saves in
   `EDFC/SAVE/`).
2. **Format the microSD card as FAT32 with 32 KB clusters** (this erases everything: pick the right card).
   - **Windows** (up to 32 GB): File Explorer → right-click the card → Format → **FAT32**, allocation unit size
     **32 kilobytes**. Or in a console: `format X: /FS:FAT32 /A:32K /Q /V:N8`.
   - **Linux:** `sudo mkfs.fat -F 32 -s 64 -n N8 /dev/sdX1` (check the partition with `lsblk`).
   - **macOS:** `diskutil unmountDisk /dev/diskN` and `sudo newfs_msdos -F 32 -c 64 -v N8 /dev/rdiskNs1`.
   - The cartridge's BIOS only reads FAT16 and FAT32 (not exFAT) and needs the system files to be **contiguous**,
     which is what you get on a freshly formatted card.
3. Unzip the file and copy the `EDFC` folder inside `SD/` to the **root** of the card **first**.
4. **Then** copy your games (`.nes` and `.fds`) wherever you like: in the root or in folders (up to 8 levels).
5. If you are going to play Famicom Disk System disks, copy your FDS BIOS as `EDFC/DISKSYS.ROM` (see
   [below](#fds-bios)).
6. Eject the card, put it in the cartridge and switch on. The **"OpenFirmware N8"** menu appears, in English: change
   the language with **Select+Start** → "Language/Idioma".

**Do not copy anything from the backup** over it (not the factory `OS.BIN` or `.RBF` files). Emulator `.sav` saves
work: rename them to `.srm` and put them in `EDFC/SAVE/`.

### What ends up on the microSD card

```text
(microSD root)
├── EDFC/                  ← from the zip, copied first
│   ├── OS.BIN             the menu
│   ├── OSX.BIN            the rest of the menu (games over 512 KiB, UNIF)
│   ├── LANG.BIN           Spanish, Portuguese, German, French, Polish and Russian
│   ├── NSFPLAY.BIN        the NSF music player
│   ├── MAPROUT.BIN        which RBF each mapper uses
│   ├── DISKSYS.ROM        ← YOUR FDS BIOS (not in the zip)
│   ├── MAPS/
│   │   ├── 100.RBF … 106.RBF   mappers
│   │   ├── 107.RBF        the NSF music player
│   │   ├── 108.RBF        the NSF music player with the VRC7
│   │   ├── 109.RBF        the NSF music player with the FDS
│   │   ├── 111.RBF … 122.RBF   games over 512 KiB (without 120)
│   │   ├── 124.RBF        the NSF music player with all six chips at once
│   │   ├── 254.RBF        Famicom Disk System
│   │   └── 255.RBF        the menu's FPGA
│   └── SAVE/              saves (.srm)
├── Super Mario Bros. 3 (USA).nes
├── Zelda no Densetsu (Japan).fds
└── RPG/
    └── …
```

## FDS BIOS

Playing `.fds` disks needs the Famicom Disk System BIOS. **It belongs to Nintendo and is not distributed
here**: you have to provide your own dump.

- **Name and place:** `DISKSYS.ROM`, inside the **`EDFC`** folder in the root of the microSD card, next to `OS.BIN`:
  the full path is **`EDFC/DISKSYS.ROM`**. Not in `EDFC/MAPS/`, not in the root, not next to the games.
- **Size:** exactly **8 KB (8192 bytes)**, with no header. If your dump is called `disksys.rom`, `[BIOS] Family
  Computer Disk System (Japan).bin` or similar, rename it; case does not matter.
- **You can copy it at any time**, even after the games: the OS reads it with its own FAT code and it does not need
  to be contiguous.
- **Which one works:** the OS computes the file's CRC32 and only accepts BIOS dumps from a real console:

| Version | Status | CRC32 | MD5 | SHA-256 |
|---|---|---|---|---|
| Rev 1 (Japan) — **recommended** | ✅ accepted | `5E607DCF` | `ca30b50f880eb660a320674ed365ef7a` | `99c18490ed9002d9c6d999b9d8d15be5c051bdfa7cc7e73318053c9a994b0178` |
| Twin Famicom (Sharp) | ✅ accepted | `4DF24A6C` | — | — |
| Rev 0 | ✅ accepted | `1C7AE5D5` | — | — |
| GameCube | ❌ rejected | `0BA8D953` | | |
| 3DS Virtual Console | ❌ rejected | `17E30673`, `34E2B2C7` | | |
| Game & Watch | ❌ rejected | `7D8F0C3C` | | |

  Rev 1 is the most common one and the one used in every test; its SHA-1 is
  `57fe1bdee955bb48d357e463ccbf129496930b62`. For the Twin Famicom and Rev 0 only the CRC32 is given, which is what
  the OS checks. The official emulators' BIOS files carry changes that hang a real console. You can cross-check the
  hashes on the [Emulation General Wiki](https://emulation.gametechwiki.com/index.php/File_Hashes) and on
  [RetroBIOS](https://abdess.github.io/retrobios/emulators/nestopia/).
- **Check your file** (from the folder it is in):
  - **Windows** (Command Prompt): `certutil -hashfile DISKSYS.ROM SHA256` and `certutil -hashfile DISKSYS.ROM MD5`.
    In PowerShell: `Get-FileHash DISKSYS.ROM -Algorithm SHA256`.
  - **Linux:** `sha256sum DISKSYS.ROM`, `md5sum DISKSYS.ROM` and, for the CRC32,
    `python3 -c "import zlib,sys;print('%08X'%zlib.crc32(open(sys.argv[1],'rb').read()))" DISKSYS.ROM`.
  - **macOS:** `shasum -a 256 DISKSYS.ROM` and `md5 DISKSYS.ROM`.
  - The size must be 8192 bytes (Properties on Windows, `ls -l` on Linux and macOS).
- **What the menu says when you launch an `.fds`** if something is wrong:
  - "Missing EDFC/DISKSYS.ROM": it is not there, or not in `EDFC`, or not with that name.
  - "Emulator FDS BIOS": it is one of the rejected ones in the table.
  - "Unknown FDS BIOS": another file, another size or a damaged dump.
- Then `.fds` disks (with or without an fwNES header) are launched like an `.nes`. The FDS sound is only heard on the
  Famicom (the NES has no audio input on the cartridge port).

## Controls

Everything is done with controller 1.

| In the game list | |
|---|---|
| **A** or **Start** | Open the folder or play the game (with Game Genie cheats on, **Start** on a game with a cheats file opens its cheats screen first) |
| **B** | Go back to the parent folder (with the cursor where it was) |
| **Up / Down** | Move the cursor (hold to repeat). **Down on the last row goes to the next page** (cursor on its first row) and **up on the first row to the previous page** (cursor on its last row); they wrap around at the ends, as ◀ / ▶ do |
| **◀ / ▶** | Previous / next page (21 entries per page) |
| **Select + ◀ / ▶** | Jump to the previous / next letter |
| **Select + Start** | Open the **Options** |
| *Stay on a long name* | After 1 s the name scrolls to show it in full |

| In the Options | |
|---|---|
| **Up / Down** | Choose the option (highlighted in red, with its value) |
| **◀ / ▶** | Change the value |
| **A** or **▶** | Open "Volume", "Controls" or "About" |
| **B** | Save and go back to the list |
| **A, B or Start** | Leave "Controls" or "About" |
| **B or Start** | Leave "Volume" (back to the Options) |

| In the cheats screen (Start on a game) | |
|---|---|
| **Up / Down** | Choose a cheat (red) |
| **A** | Switch the cheat on / off (`[x]` / `[ ]`; remembered for that game) |
| **Start** | Launch the game with the cheats that are on |
| **B** | Back to the list |

| In "Volume" | |
|---|---|
| **Up / Down** | Choose the sound chip (FDS, VRC6, VRC7, 5B, N163, MMC5) |
| **◀ / ▶** | Change its volume (hold to repeat) |

| In a game | |
|---|---|
| Console **RESET** button | Back to the menu, with the cursor on the game. It **saves** the battery save and whatever the game wrote to an FDS disk. With the option **RESET restarts game**, a short press restarts the game like the original cartridge, and you go back to the menu by **holding RESET 3 s** (or with three quick presses) |
| **Lava RGB kit** (controller reset) | Hold **Select for 2.5 s**, then **Select + A for 5 s**: same as RESET (with **RESET restarts game**, its burst of resets also takes you back to the menu; Select + A for about 1 s only restarts the game) |
| **B + Select** ~1 s (FDS disks) | Flip the disk by hand, for the few disks with the same ID on both sides (normally sides switch automatically) |

- **Switching off:** battery saves are also kept if you switch off inside the game (written at the next power-on: "Game saved"). What the game writes to an **FDS disk** and to the **EEPROM** of the Bandai games
  (Dragon Ball Z, SD Gundam Gaiden, Datach…) **is only saved when you go back with RESET**: always leave with RESET
  before switching off.
- **Nothing is launched while Select is held**, so the Lava kit reset never opens a game by mistake. Select + B does
  not reset.
- The "Controls" screen in the Options shows this summary on the console itself.

## NSF music player

Opening an `.nsf` or `.nsfe` file plays it on the console, with the expansion sound chips it declares (VRC6, MMC5, Namco 163,
Sunsoft 5B, VRC7 and the FDS, also combined): title, author, track, clock, a level bar per channel, auto-advance and pause, in the menu language.
It needs `EDFC/NSFPLAY.BIN`, `EDFC/MAPS/107.RBF`, `EDFC/MAPS/108.RBF` (the one with the VRC7), `EDFC/MAPS/109.RBF`
(the one with the FDS) and `EDFC/MAPS/124.RBF` (the one with all six chips) from the zip. Contributed by [SCano92](https://github.com/SCano92); details in [docs/reproductor-nsf.md](docs/reproductor-nsf.md).

## Game Genie cheats

Switch them on in the Options: **Game Genie cheats: Yes** (off by default). Then put a text file in `EDFC/GG/` named like the ROM but
ending in `.txt` (`ZELDA.NES` -> `EDFC/GG/ZELDA.TXT`; long names work too). **Each line is one cheat**: one or more codes separated by spaces,
`+` or `,` (`SXIOPO+SZXLVK`; dashes inside a code are ignored), a Game Genie code (6 or 8 letters) or a raw one (`91D9:AD` or `91D9?XX:AD`
with a compare byte), and then its **name** (`SXIOPO  infinite lives`; the first word that is not a code starts the name, or put it after
a `#`). Lines starting with `#` or `;` are comments; at most 16 cheats and 32 codes.

**Start** on a game that has a cheats file opens its **cheats screen**: **Up/Down** choose, **A** switches a cheat on or off (it is remembered for
that game, for the last 16 games, even after switching the console off), **Start** launches the game, **B** goes back. Each line also shows the
result of the last launch: *applied*, *not found* (the compare byte did not match, or no bank could be chosen) or *invalid*. **A** on the
game launches it straight away, after a two-second notice with the number of active cheats. Cheats are applied when the game is
launched (not switchable in game, not for `.fds`). 6-letter codes only work on 32 KiB PRG or less, or in `$C000-$FFFF` on bigger
ones; 8-letter codes patch every 8 KiB page where the compare byte matches. Details in [os/LEEME.md](os/LEEME.md).

## Menu options

**Select + Start** in the list. Everything is kept in the cartridge's battery-backed memory.

| Option | Values | What for |
|---|---|---|
| **Language/Idioma** | English, Español, Português, Deutsch, Français, Polski, Русский | Menu language. English by default. The others are in `EDFC/LANG.BIN`; if it is missing the menu stays in English and says so |
| **Diagnostics** | Yes / No | Shows SD card and controller information |
| **Colors** | Classic, Blue, Green, Amber | Menu colours |
| **Last game at power-on** | Yes / No | At power-on the menu opens the last game's folder with the cursor on it. With No, it opens the root |
| **Last game after RESET** | Yes / No | When a game goes back to the menu with RESET, the menu opens its folder with the cursor on it. With No, it opens the root (the battery save is written anyway) |
| **Hide EDFC folder** | Yes / No | **No by default.** With Yes, the `EDFC` folder is not shown in the menu list. The card is not changed: on a PC it looks the same |
| **Game Genie cheats** | Yes / No | **No by default.** With Yes, Start on a game with a file in `EDFC/GG` opens its cheats screen and the active cheats are applied when launching (see [Game Genie cheats](#game-genie-cheats)) |
| **RESET restarts game** | Yes / No | **No by default** (any RESET goes back to the menu). With Yes, a short RESET restarts the game like the original cartridge; **hold RESET 3 s**, or press it three times in a row, to go back to the menu (the Lava RGB kit's controller reset does the latter). NSF files always go back to the menu |
| **Save states** | page: On / Off, buttons for save, load and menu, messages On / Off | **Off by default.** Press A to open the page and turn them on. With messages off, the game goes on without the "Saved" / "Loaded" notice; errors are always shown |
| **Expansion audio volume** | page: FDS, VRC6, VRC7, 5B, N163, MMC5, each −4 … 0 … +4 | Cartridge sound volume against the console's, **per chip**. 0 = calibrated (games without a chip are unchanged). Only heard on a Famicom or a modded NES |
| **Controls** | | Button summary |
| **About** | | Version, developer, licence and links |

## Status

- **199 mappers**: the 178 of the official 1.26 firmware (since v0.6.0 also the **Famicom Disk System**, 254) plus
  21 more (46, 59, 83, 114, 116, 121, 153, 155, 157, 159, 192, 194, 195, 208, 209, 210, 215, 253 and, with an NES 2.0
  header, 268, 286 and 319).
- **ROMs over 512 KiB** of PRG or CHR (`111.RBF`–`119.RBF`, `121.RBF` and `122.RBF`): MMC5 up to 1 MiB + 1 MiB and multicarts up to
  32 MiB (mappers 45, 46, 53, 63, 90, 104, 126, 162, 176, 215, 228, 256, 268 and 289), loaded from the microSD card while you play;
  see [docs/cache-juegos-grandes.md](docs/cache-juegos-grandes.md).
- Seven RBF files (`100.RBF`–`106.RBF`) that the OS loads according to `MAPROUT.BIN`; each one fits in
  the EP2C5 with room to spare and meets timing at 50 MHz.
- Expansion audio: VRC6, Sunsoft 5B, Namco 163, MMC5 and **VRC7 (FM)**, our own synthesizer that
  produces exactly the same samples as emu2413.
  Its volume is set in the menu (Select+Start, "Options", −4 to +4; see `docs/sonido-volumen.md`).
- Validation: every mapper against Mesen2 with synthetic-ROM fuzzing, direct testbenches with mutation
  testing and hundreds of real games (frames compared one by one). Known differences are listed in
  `docs/fase4-mappers.md`.
- **Real hardware**: there is an **automated test bench with a real NTSC NES** (controller emulated
  by an Arduino Nano, wired reset, video capture and TASVideos TAS movies compared scene by scene
  against Mesen2; see `tools/consola/README.md`). Full movies without losing sync:
  Super Mario Bros. and Nuts & Milk (0), Rainbow Islands (2), Fire 'n Ice (4), Wizards & Warriors III
  (7) and Metal Force (156); plus stretches of mappers 3, 11, 30, 79 and 87 and the mapper 65 IRQ
  measured with a test ROM. **RBF 103 to 106** have been tested on the console too: 39 NTSC games picked by
  coverage, 20 seconds each (MMC5, VRC7 and mappers 35, 56, 59, 83, 90, 91, 105, 111, 114, 116, 117, 121,
  176, 194, 209, 211, 215, 219, 222 and 234). In more depth (playing, with their saves): six MMC5 games
  (`docs/mmc5-validacion.md`) and Kart Fighter and Somari (116), which work on the console although Kart Fighter
  differs in Mesen2. The remaining mappers have only been validated in the emulator.
- **Clean RBF files**: each RBF gets the mapper number exactly as written in the ROM header. The factory OS
  v13 turns 219 into 0 and 220 into 4; until November 2026 the RTL undid that change, and it no longer does.
  With the factory OS, mapper 219 (Toy Story) fails again; with our own OS it should work, although it has
  not been tested on the console.
- **Own OS** (`os/`): stable since v1.0.0, tested on a real NES and a real Famicom. See [Own OS](#own-os).

## Own OS

`os/` is an `OS.BIN` written from scratch in 6502 assembly (ca65), licensed GPL-3.0-or-later. It
replaces the factory `EDFC/OS.BIN`. The cartridge BIOS is still used and left untouched. The `255.RBF` (the
RBF the BIOS loads at power-on) can be the factory one or **ours** (`hdl/out/255.RBF`, OS mode only, tested on
a NES): with ours no file from Krikzz is left on the SD card, but the factory OS no longer boots.

What it does today:
- It boots from the BIOS and tells apart a power-on, a reset in the menu and a return from a game. It handles
  the RESET button and the Lava RGB kit's controller reset.
- It reads the microSD card with its own driver: FAT16 and FAT32, SDHC and SDSC, with or without an MBR. The
  only thing it writes is saved games.
- It browses the card's folders (21 entries per page; A enters, B goes back; see [Controls](#controls)) and shows long file names with its
  own font, designed for CRT TVs and with the characters of the seven menu languages.
- **It launches games**: it reads the iNES or NES 2.0 header (mapper numbers up to 767 and the submapper reach the FPGA), looks up the RBF in `EDFC/MAPROUT.BIN` (1 KiB; 512 bytes still work below mapper 256), loads the RBF into
  the FPGA, copies the PRG and CHR data and jumps to the game with the header's mapper number, untranslated.

- **Battery saves** (since v0.5.0-beta): `EDFC/SAVE/<ROM name>.srm`, the same format as emulator `.sav`
  files. They are loaded when the game starts and saved when you go back to the menu with RESET (or at the next
  power-on).

Fast loading: SMB3 (384 KiB) loads in about 3.8 s (it used to take 9.5 s).

- **Sorted menu** (since v0.5.1-beta): alphabetical order with folders first, game information under the
  cursor (mapper, sizes, battery), the selected entry in red, ◀▶ changes page, Select+◀▶ jumps from letter to letter
  and, at power-on, it goes back to the last game.

- **Languages** (English, Spanish, Brazilian Portuguese, German, French, Polish and Russian): the menu is **in English by default** and the first
  Select+Start option ("Language/Idioma") changes the language, which is saved. English is inside `OS.BIN`;
  the others are in `EDFC/LANG.BIN` (`make -C os` leaves it in `os/build/LANG.BIN`; the release zip
  already includes it). If `EDFC/LANG.BIN` is missing the OS stays in English and says so. All texts come from
  `os/textos.json`.

Still missing: the game CRC. **It is experimental**: try it on a spare microSD card.

To try it:
1. `make -C os` (needs cc65 and Python 3).
2. On the microSD card, rename the factory `EDFC/OS.BIN` to `EDFC/OS_V13.BIN` and copy `os/build/OS.BIN` in
   its place. To go back to the factory OS, undo the change. For the other languages also copy
   `os/build/LANG.BIN` to `EDFC/`.
3. The files must end up **contiguous** on the card: the safest way is to copy them to a freshly formatted card.

Details are in `os/LEEME.md`. The BIOS and the boot process are studied in `docs/bios-n8-clon.md` and
`docs/os-propio-viabilidad.md`. `tools/bios/` is our own emulator of the cartridge that runs the real BIOS
(from a BIOS dump, which is not in the repository) so the OS can be tested on the PC before going to the
console.

## How it was made (clean room)

- The registers and behaviour of each mapper come from the public description (NESdev Wiki) and are
  checked against Mesen2, which acts as the test bench oracle. Mesen2's sources are read to learn
  facts (addresses, bits, order of events), never translated line by line.
- The N8 hardware (FPGA pinout, OS configuration protocol, SD card layout) was obtained by reverse
  engineering; it is documented in `docs/hardware-fpga.md`, `docs/sd-analisis.md` and
  `docs/mappers-n8-oficial.md`.
- Krikzz's public MIT-licensed N8 PRO reference was consulted to understand a few boards; no code was
  copied.
- For our own OS, the cartridge BIOS and the OS v13 were studied locally (running them in an emulator and
  observing their behaviour) only to learn the hardware interface. Our OS is written from scratch: it
  contains no code, tables or font from Krikzz.

**This repository does not contain** any firmware, BIOS, OS, RBF or code from Krikzz, nor any ROMs. Using
the RBF files requires an N8 with its BIOS and its SD card; the OS and the `255.RBF` can be the factory ones
or ours.

## Layout

| Folder | Contents |
|---|---|
| `hdl/rtl/` | Design: `n8_top.v` (mapper selection per RBF), mappers, sound chips, A12 filter, DAC. |
| `hdl/sim/` | iverilog simulation testbenches (`make sim`). |
| `hdl/tools/` | Quartus project generator, `MAPROUT.BIN`, inventories, mutation testing. |
| `hdl/quartus/` | Quartus II 13.0sp1 project template (pins and timing). |
| `os/` | Our own OS: `src/` (boot, SD, FAT, launcher, menu), font and tests (`make -C os`). |
| `tools/bios/` | Cartridge emulator (CPU, CPLD, FPGA in OS mode and SD) that runs the real BIOS to test the OS. |
| `tools/n8sim/` | Mesen2 + Verilator bench: the RTL runs inside Mesen2 and is compared with its mapper (`difftest.py`, `fuzz/`). |
| `tools/fm/` | Oracle and sample-exact test of the VRC7 FM. |
| `tools/consola/` | Automated tests on real hardware: Arduino-emulated controller, video capture and comparison. |
| `tools/pruebas-n8/`, `tools/pagina-pruebas/` | Console test plan and its results page. |
| `release/` | Release packager and SD card instructions. |

## Usage

This section is for building and testing the project. To use it on your cartridge, the
prebuilt version from [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases)
is all you need. The release package is built with `make -C hdl build`, `make -C os` and
`python3 -I release/make_release.py vX.Y.Z`.

Requirements: Icarus Verilog, Python 3, Quartus II 13.0sp1 (for the RBF files), Verilator and
.NET (for the Mesen2 bench), cc65 (for the OS) and mtools, mkfs.fat and sfdisk (for the OS tests).

```sh
make -C hdl sim                  # all simulation testbenches
make -C hdl build                # hdl/out/100.RBF ... 106.RBF (Quartus II 13.0sp1)

tools/mesen2-setup.sh            # clones Mesen2 at the pinned version and applies tools/mesen2-n8.patch
make -C tools/n8sim mesen        # Mesen2 with the bridge mapper
python3 -I tools/n8sim/difftest.py --instancias --clk-auto GAME.nes   # real game, N8 vs Mesen2
python3 -I tools/n8sim/fuzz/fuzz.py 4 85 --semilla 1                  # fuzz mappers 4 and 85

make -C os                       # os/build/OS.BIN and os/build/LANG.BIN (cc65)
python3 -I os/herramientas/probar_os.py --bios BIOS.bin --rbf 255.RBF --trabajo /tmp/carpeta-nueva
                                 # the OS with the real BIOS in the emulator (dump not included)
```

To use the RBF files on the N8: copy `hdl/out/1xx.RBF` into the SD card's `EDFC/MAPS/` and
generate `MAPROUT.BIN` with `hdl/tools/gen_maprout.py` (or edit an existing one with
`hdl/tools/maprout.py`).

## Thanks

- [Edwin Lagos](https://www.facebook.com/edwinlagos78), for his feedback on centering the menu font.

**Code contributions**

- [SCano92](https://github.com/SCano92): the NSF music player with expansion sound chips ([#10](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/pull/10)), NSFe files and all six
  chips at once ([#50](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/pull/50)), and games and multicarts over 512 KiB
  ([#48](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/pull/48)).
- [Cappuccin0PT](https://github.com/Cappuccin0PT): mapper 208, Gouder's Street Fighter IV ([#6](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/pull/6)).

**Reports of cartridges that work** (with photos, see [Tested cartridges](#tested-cartridges))

- [KRLP1](https://github.com/KRLP1): EverDrive-N8 Plus KY ([#1](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/1)).
- orbitaretro: EverDrive-N8 Pro clone ([Emu-Land forum](https://www.emu-land.net/forum/index.php?topic=70437)).
- [Kert](https://github.com/Kert): blue EverGenesis N8 ([#3](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/3)).
- Angel Maya Marcelo: Krikzz's original EverDrive N8 ([Facebook group](https://www.facebook.com/groups/592467477571536/posts/3829041603914091/?comment_id=3829180850566833&reply_comment_id=3829234110561507)).
- [SantiagoAcevedo](https://github.com/SantiagoAcevedo): SuperGame N8 PRO ([#8](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/8)).
- [chipset-tech](https://github.com/chipset-tech): EverDive FC-N8 ([#15](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/15)).
- [protoman](https://github.com/protoman): EverDrive N8 China Version V1.2N ([#4](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/4)).

## License

Copyright © 2026 Luis Carlos Aycardi Salgado.

This project is free software: you can redistribute it and/or modify it under the terms of the
**GNU General Public License** as published by the Free Software Foundation, either **version 3** of
the License, or (at your option) **any later version** (`SPDX-License-Identifier: GPL-3.0-or-later`).
It is distributed in the hope that it will be useful, but **without any warranty**; without even the
implied warranty of merchantability or fitness for a particular purpose. See `LICENSE` for the full
text.

**Third parties**

- `tools/mesen2-n8.patch` modifies [Mesen2](https://github.com/SourMesen/Mesen2) (GPL-3.0); Mesen2 is
  not included, `tools/mesen2-setup.sh` downloads it.
- `tools/fm/fmref.cpp` links at build time against emu2413 (MIT, Mitsutaka Okazaki), taken from the
  Mesen2 tree; it is only a test tool and is not part of the design.
- `hdl/rtl/vrc7_tables.v` is generated by `tools/fm/gen_vrc7_tables.py` from the public YM2413
  formulas and the VRC7 instrument set measured by Nuke.YKT.

---

# Versión en español

🇬🇧 [English version](#openfirmware-everdrive-n8-chinaversion)

> ☕ Si este firmware te resulta útil, puedes apoyar su desarrollo con una donación en
> **[Ko-fi](https://ko-fi.com/luiskaycardi)**. ¡Gracias!

**Firmware libre completo** para el **EverDrive N8 China Version** (el clon chino del EverDrive N8), en
sus dos versiones: **Famicom y NES**. Todo lo que el cartucho lee de la microSD sale de aquí: un **OS propio**
(menú en inglés, español, portugués, alemán, francés, polaco y ruso, partidas con pila, Famicom Disk System), el RBF del menú y **199 mappers** en
Verilog. Implementación clean room, validada contra el emulador Mesen2 con fuzz de ROMs sintéticas, bancos de
simulación y juegos reales en la consola.

> 🧪 **Última versión: v1.3.0-beta7 (30-12-2026).** **Juegos y multijuegos de más de 512 KiB**, que se cargan de la microSD
> mientras juegas y tienen save states (MMC5 de hasta 1 MiB + 1 MiB, multijuegos de hasta 32 MiB); ROM `.unif`; el
> **reproductor NSF** abre archivos `.nsfe` y toca **los seis chips de expansión** a la vez. Las dos cosas, aporte de SCano92.
> Cambian el OS, `NSFPLAY.BIN` y todos los RBF, y son nuevos `OSX.BIN` y los RBF 111-119, 121, 122 y 124: copia de
> nuevo la carpeta `EDFC` entera. Probada en una NES; en una Famicom, todavía no. Descárgala en
> [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases); el detalle en
> [CHANGELOG.md](CHANGELOG.md).
>
> 🚀 **v1.2.1 (11-12-2026), revisión menor.** El **reproductor NSF** suena a la velocidad que pide el
> archivo, con el **VRC7** (`108.RBF`) y el **FDS** (`109.RBF`), pantalla nueva en gris y sin basura en pantalla
> (aporte de SCano92); opción nueva **«RESET reinicia el juego»**; retoques del menú. Se recomienda formatear la SD y
> copiarlo todo de nuevo. Descárgala en [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases); las novedades de todas las versiones están en
> [CHANGELOG.md](CHANGELOG.md).
>
> 🚀 **v1.2.0 (10-12-2026).** Cabeceras **NES 2.0** (mappers 256-767 y submappers; mappers nuevos 268,
> 286 y 319), **reproductor de música NSF** con los chips de sonido de expansión (aporte de SCano92), **fuente nueva
> del menú de 224 caracteres** (Windows-1252: los acentos de casi todas las lenguas de Europa occidental) con la fila
> elegida pintada en rojo por la FPGA, la línea de información del juego en su propio color (issue #16), trucos
> **Game Genie** que se activan y desactivan por juego desde el menú (y una opción global, apagada de fábrica), y ▲▼
> que pasan a la página siguiente o anterior. Dos cartuchos más confirmados. Descárgala en [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases);
> las novedades de todas las versiones están en [CHANGELOG.md](CHANGELOG.md).
>
> 🛠️ **v1.1.1 (03-12-2026), revisión menor.** Nuevo **mapper 208** (Street Fighter IV de Gouder,
> aporte de Cappuccin0PT) y arreglo del **mapper 51** (el multijuego 11-in-1 Ball Games / Side Pocket no arrancaba).
> Descárgala en [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases); las novedades de todas las versiones están en
> [CHANGELOG.md](CHANGELOG.md).
>
> 🎉 **v1.1.0 (2-12-2026).** Los nombres largos se desplazan en la fila elegida, las extensiones de
> archivo son visibles, el volumen del sonido de expansión se ajusta **por chip** (con su propia página en Opciones),
> hay **dos opciones de «último juego»** (al encender / tras RESET), el cursor se conserva tras un reset en el menú y
> se ha arreglado la repetición del cursor sin espera (issue #3). Además, se confirman dos cartuchos más: el
> EverGenesis N8 azul y el EverDrive N8 original de Krikzz. Descárgala en [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases); las novedades de todas las
> versiones están en [CHANGELOG.md](CHANGELOG.md).

> Proyecto independiente: no está afiliado a Krikzz ni a EverDrive, ni respaldado por ellos.
> «EverDrive» es una marca de su autor. Este README está en inglés y español; el resto de la
> documentación (`docs/`) está en español.

## Índice

- [Cartuchos probados](#cartuchos-probados)
- [Instalación](#instalación)
- [BIOS del Famicom Disk System](#bios-del-famicom-disk-system)
- [Controles](#controles)
- [Opciones del menú](#opciones-del-menú)
- [Estado](#estado)
- [OS propio](#os-propio)
- [Cómo se ha hecho (clean room)](#cómo-se-ha-hecho-clean-room)
- [Estructura](#estructura)
- [Uso (compilar)](#uso)
- [Agradecimientos](#agradecimientos)
- [Licencia](#licencia)

## Cartuchos probados

El firmware se ha probado y funciona en estos cartuchos: clones chinos del EverDrive N8 y también el
**EverDrive N8 original de Krikzz** (el «legacy», con la misma FPGA Cyclone II EP2C5). **No sirve para el EverDrive N8
PRO de Krikzz**, que es otro hardware. Si lo pruebas en otro cartucho, cuéntanos
en un *issue* cuál es (mejor con una foto de la placa) y qué tal ha ido.

Las fotos de cada cartucho están en la [parte en inglés](#tested-cartridges).

### EverDrive-N8 China Version (NES, 72 pines)

Placa `V2.0 2025-1` (`WB211982`), FPGA Altera Cyclone II EP2C5. Es la placa en la que se ha desarrollado
la versión de NES y en la que corre el banco de pruebas automático. [Fotos](#everdrive-n8-china-version-nes-72-pins)

### EverGenesis-N8 (Famicom, 60 pines)

Placa `V3.1 2024.07`, FPGA Altera Cyclone II EP2C5. Es la placa de la versión de Famicom (con ella se
calibró el volumen del sonido de expansión). [Fotos](#evergenesis-n8-famicom-60-pins)

### EverDrive-N8 Plus, Low Power Consumption (NES)

Carcasa «EverGenesis-N8 N8-Plus»; en la placa, «Low Power Consumption». [Fotos](#everdrive-n8-plus-low-power-consumption-nes)

### EverDrive-N8 Plus KY (NES)

Placa «KY Technology Co., Ltd — Low Power Consumption», `N8 VerB`. [Fotos](#everdrive-n8-plus-ky-nes)

Fotos de [KRLP1](https://github.com/KRLP1), que lo probó en el
[issue #1](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/1).

### EverDrive-N8 Pro (clon)

Clon chino vendido como «N8 Pro»; no es el N8 PRO de Krikzz. [Foto](#everdrive-n8-pro-clone)

Foto de orbitaretro, del
[foro de Emu-Land](https://www.emu-land.net/forum/index.php?topic=70437).

También se vende en AliExpress con carcasa azul «SuperGame N8 PRO» (Famicom), probado con la v1.1.0 en una Twin
Famicom y una Famicom japonesa. Fotos de [SantiagoAcevedo](https://github.com/SantiagoAcevedo), que lo probó en el
[issue #8](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/8).

### EverGenesis N8 azul (Famicom)

Carcasa azul translúcida con la etiqueta «EverGenesis N8» y «EDN8»; placa con FPGA AGM AG16K y dos CPLD
Altera MAX II. Probado en una famiclón Simba's Junior II (venía con el firmware de fábrica v1.24). [Fotos](#blue-evergenesis-n8-famicom)

Fotos de [Kert](https://github.com/Kert), que lo probó en el
[issue #3](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/3).

### EverDive FC-N8 (Famicom)

Carcasa morada «EverDive»; placa `EverDrive-N8_V01` con FPGA Altera Cyclone II EP2C5T144C8N y CPLD Altera MAX II.
Probado en una Famicom con Rockman 1 y 3, Gradius, Salamander, Super Mario Bros. 3 y Akumajou Dracula (FDS). [Fotos](#everdive-fc-n8-famicom)

Fotos de [chipset-tech](https://github.com/chipset-tech), que lo probó en el
[issue #15](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/15).

### EverDrive N8 original de Krikzz («legacy», NES)

El cartucho original de Krikzz, placa `V1.1 14.12.12`, con FPGA Altera Cyclone II EP2C5T144C8N y CPLD
Altera MAX II. [Fotos](#krikzzs-original-everdrive-n8-legacy-nes)

Fotos de Angel Maya Marcelo, que lo probó y lo contó en el grupo de Facebook, en
[este comentario](https://www.facebook.com/groups/592467477571536/posts/3829041603914091/?comment_id=3829180850566833&reply_comment_id=3829234110561507).

### EverDrive N8 China Version V1.2N (NES)

Clon chino más antiguo con carcasa azul translúcida, placa de revisión `V1.2N 04.04.2013` con CPLD Altera y SRAM
Cypress CY7C1049 para PRG y CHR. Funciona en una NES: carga más rápido que con su firmware de fábrica y arranca
juegos sin licencia que el de fábrica no arrancaba. [Fotos](#everdrive-n8-china-version-v12n-nes)

Foto de [protoman](https://github.com/protoman), que lo probó en el
[issue #4](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/4).

## Instalación

> **No hace falta compilar nada.** Todo va en un zip de
> [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases), con instrucciones más
> detalladas en su `LEEME.md`. Del cartucho solo se usa su BIOS (en su memoria flash), que no se toca: para volver al
> firmware de fábrica basta con volver a poner tu copia de seguridad en la microSD.

1. **Copia de seguridad.** Copia **todo** el contenido de tu microSD a una carpeta del PC (sobre todo `EDFC/` y tus
   partidas de `EDFC/SAVE/`).
2. **Formatea la microSD en FAT32 con clúster de 32 KB** (borra todo: elige bien la tarjeta).
   - **Windows** (hasta 32 GB): Explorador → clic derecho en la tarjeta → Formatear → **FAT32**, tamaño de unidad
     de asignación **32 kilobytes**. O en una consola: `format X: /FS:FAT32 /A:32K /Q /V:N8`.
   - **Linux:** `sudo mkfs.fat -F 32 -s 64 -n N8 /dev/sdX1` (comprueba la partición con `lsblk`).
   - **macOS:** `diskutil unmountDisk /dev/diskN` y `sudo newfs_msdos -F 32 -c 64 -v N8 /dev/rdiskNs1`.
   - La BIOS del cartucho solo lee FAT16 y FAT32 (no exFAT) y necesita que los archivos del sistema estén
     **contiguos**, que es lo que pasa en una tarjeta recién formateada.
3. Descomprime el zip y copia **primero** la carpeta `EDFC` que hay dentro de `SD/` a la **raíz** de la tarjeta.
4. **Después** copia tus juegos (`.nes` y `.fds`) donde quieras: en la raíz o en carpetas (hasta 8 niveles).
5. Si vas a usar discos de Famicom Disk System, copia tu BIOS FDS como `EDFC/DISKSYS.ROM` (ver
   [más abajo](#bios-del-famicom-disk-system)).
6. Expulsa la tarjeta, ponla en el cartucho y enciende. Sale el menú **«OpenFirmware N8»**, en inglés: el idioma se
   cambia con **Select+Start** → «Language/Idioma».

**No copies nada de la copia de seguridad** encima (ni el `OS.BIN`, ni los `.RBF` de fábrica). Las partidas `.sav`
de los emuladores sirven: cámbiales la extensión a `.srm` y ponlas en `EDFC/SAVE/`.

### Qué queda en la microSD

```text
(raíz de la microSD)
├── EDFC/                  ← del zip, copiada la primera
│   ├── OS.BIN             el menú
│   ├── OSX.BIN            el resto del menú (juegos de más de 512 KiB, UNIF)
│   ├── LANG.BIN           español, portugués, alemán, francés, polaco y ruso
│   ├── NSFPLAY.BIN        el reproductor de música NSF
│   ├── MAPROUT.BIN        qué RBF usa cada mapper
│   ├── DISKSYS.ROM        ← TU BIOS FDS (no viene en el zip)
│   ├── MAPS/
│   │   ├── 100.RBF … 106.RBF   mappers
│   │   ├── 107.RBF        el reproductor de música NSF
│   │   ├── 108.RBF        el reproductor de música NSF con el VRC7
│   │   ├── 109.RBF        el reproductor de música NSF con el FDS
│   │   ├── 111.RBF … 122.RBF   juegos de más de 512 KiB (sin el 120)
│   │   ├── 124.RBF        el reproductor de música NSF con los seis chips a la vez
│   │   ├── 254.RBF        Famicom Disk System
│   │   └── 255.RBF        el FPGA del menú
│   └── SAVE/              partidas (.srm)
├── Super Mario Bros. 3 (USA).nes
├── Zelda no Densetsu (Japan).fds
└── RPG/
    └── …
```

## BIOS del Famicom Disk System

Para jugar a discos `.fds` hace falta la BIOS del Famicom Disk System. **Es de Nintendo y no se distribuye
aquí**: tienes que poner tu propio volcado.

- **Nombre y sitio:** `DISKSYS.ROM`, dentro de la carpeta **`EDFC`** de la raíz de la microSD, al lado de `OS.BIN`:
  la ruta completa es **`EDFC/DISKSYS.ROM`**. No va en `EDFC/MAPS/`, ni en la raíz, ni junto a los juegos.
- **Tamaño:** exactamente **8 KB (8192 bytes)**, sin cabecera. Si tu volcado se llama `disksys.rom`, `[BIOS] Family
  Computer Disk System (Japan).bin` o parecido, renómbralo; las mayúsculas dan igual.
- **Se puede copiar en cualquier momento**, también después de los juegos: el OS la lee con su propio código FAT y no
  necesita que esté contigua.
- **Cuál vale:** el OS calcula la suma CRC32 del archivo y solo acepta las BIOS de una consola real:

| Versión | Estado | CRC32 | MD5 | SHA-256 |
|---|---|---|---|---|
| Rev 1 (Japón) — **recomendada** | ✅ aceptada | `5E607DCF` | `ca30b50f880eb660a320674ed365ef7a` | `99c18490ed9002d9c6d999b9d8d15be5c051bdfa7cc7e73318053c9a994b0178` |
| Twin Famicom (Sharp) | ✅ aceptada | `4DF24A6C` | — | — |
| Rev 0 | ✅ aceptada | `1C7AE5D5` | — | — |
| GameCube | ❌ rechazada | `0BA8D953` | | |
| 3DS Virtual Console | ❌ rechazada | `17E30673`, `34E2B2C7` | | |
| Game & Watch | ❌ rechazada | `7D8F0C3C` | | |

  La Rev 1 es la más común y es la que se ha usado en todas las pruebas; su SHA-1 es
  `57fe1bdee955bb48d357e463ccbf129496930b62`. De la Twin Famicom y la Rev 0 solo se indica el CRC32, que es lo que
  comprueba el OS. Las BIOS de los emuladores oficiales llevan cambios que cuelgan una consola real. Las sumas se
  pueden contrastar en la [Emulation General Wiki](https://emulation.gametechwiki.com/index.php/File_Hashes) y en
  [RetroBIOS](https://abdess.github.io/retrobios/emulators/nestopia/).
- **Comprobar tu archivo** (desde la carpeta donde está):
  - **Windows** (símbolo del sistema): `certutil -hashfile DISKSYS.ROM SHA256` y `certutil -hashfile DISKSYS.ROM MD5`.
    En PowerShell: `Get-FileHash DISKSYS.ROM -Algorithm SHA256`.
  - **Linux:** `sha256sum DISKSYS.ROM`, `md5sum DISKSYS.ROM` y, para el CRC32,
    `python3 -c "import zlib,sys;print('%08X'%zlib.crc32(open(sys.argv[1],'rb').read()))" DISKSYS.ROM`.
  - **macOS:** `shasum -a 256 DISKSYS.ROM` y `md5 DISKSYS.ROM`.
  - El tamaño tiene que ser 8192 bytes (Propiedades en Windows, `ls -l` en Linux y macOS).
- **Qué dice el menú al lanzar un `.fds`** si algo no cuadra:
  - «Missing EDFC/DISKSYS.ROM» / «Falta EDFC/DISKSYS.ROM»: no está, o no está en `EDFC` o con ese nombre.
  - «Emulator FDS BIOS» / «BIOS FDS de emulador»: es una de las rechazadas de la tabla.
  - «Unknown FDS BIOS» / «BIOS FDS desconocida»: otro archivo, otro tamaño o un volcado dañado.
- Después, los discos `.fds` (con o sin cabecera fwNES) se lanzan como un `.nes`. El sonido del FDS solo se oye en la
  Famicom (la NES no tiene esa entrada de audio en el cartucho).

## Controles

Todo se maneja con el mando 1.

| En la lista de juegos | |
|---|---|
| **A** o **Start** | Abrir la carpeta o jugar al juego (con los trucos Game Genie activados, **Start** sobre un juego con archivo de trucos abre antes su pantalla de trucos) |
| **B** | Volver a la carpeta de arriba (con el cursor donde estaba) |
| **Arriba / Abajo** | Mover el cursor (mantenido, se repite). **Abajo en la última fila pasa a la página siguiente** (cursor en su primera fila) y **arriba en la primera fila, a la anterior** (cursor en su última fila); dan la vuelta en los extremos, como ◀ / ▶ |
| **◀ / ▶** | Página anterior / siguiente (21 entradas por página) |
| **Select + ◀ / ▶** | Saltar a la letra anterior / siguiente |
| **Select + Start** | Abrir las **Opciones** |
| *Quieto sobre un nombre largo* | Tras 1 s el nombre se desplaza para verse entero |

| En las Opciones | |
|---|---|
| **Arriba / Abajo** | Elegir la opción (se marca en rojo, con su valor) |
| **◀ / ▶** | Cambiar el valor |
| **A** o **▶** | Abrir «Volumen», «Controles» o «Acerca de» |
| **B** | Guardar y volver a la lista |
| **A, B o Start** | Salir de «Controles» o «Acerca de» |
| **B o Start** | Salir de «Volumen» (a las Opciones) |

| En la pantalla de trucos (Start sobre un juego) | |
|---|---|
| **Arriba / Abajo** | Elegir un truco (en rojo) |
| **A** | Activar / desactivar el truco (`[x]` / `[ ]`; se recuerda por juego) |
| **Start** | Lanzar el juego con los trucos activados |
| **B** | Volver a la lista |

| En «Volumen» | |
|---|---|
| **Arriba / Abajo** | Elegir el chip de sonido (FDS, VRC6, VRC7, 5B, N163, MMC5) |
| **◀ / ▶** | Cambiar su volumen (mantenido, se repite) |

| Durante el juego | |
|---|---|
| Botón **RESET** de la consola | Volver al menú, con el cursor sobre el juego. **Guarda** la partida con pila y lo que el juego haya escrito en un disco FDS. Con la opción **RESET reinicia el juego**, un toque corto reinicia el juego como el cartucho original, y se vuelve al menú **manteniendo RESET 3 s** (o con tres toques seguidos) |
| **Kit Lava RGB** (reset por mando) | Mantener **Select 2,5 s** y luego **Select + A 5 s**: hace lo mismo que RESET (con **RESET reinicia el juego**, su ráfaga de resets también lleva al menú; Select + A solo un segundo, más o menos, solo reinicia el juego) |
| **B + Select** ~1 s (discos FDS) | Dar la vuelta al disco a mano, para los pocos discos con el mismo ID en las dos caras (normalmente el cambio de cara es automático) |

- **Apagar:** las partidas con pila se guardan también si apagas dentro del juego (al encender sale «Partida
  guardada»). Lo que el juego escribe en un **disco FDS** y en la **EEPROM** de los Bandai (Dragon Ball Z, SD Gundam
  Gaiden, Datach…) **solo se guarda al volver con RESET**: sal siempre con RESET antes de apagar.
- **Con Select pulsado no se lanza nada**, para que el reset del kit Lava no abra un juego por error. Select + B no
  resetea.
- La pantalla «Controles» de las Opciones muestra este resumen en la propia consola.

## Reproductor de música NSF

Abrir un archivo `.nsf` o `.nsfe` lo reproduce en la consola con los chips de sonido de expansión que declare (VRC6, MMC5,
Namco 163, Sunsoft 5B, VRC7 y FDS, también combinados): título, autor, pista, reloj, una barra de volumen por canal, avance automático y pausa, en
el idioma del menú. Necesita `EDFC/NSFPLAY.BIN`, `EDFC/MAPS/107.RBF`, `EDFC/MAPS/108.RBF` (el del VRC7), `EDFC/MAPS/109.RBF` (el del
FDS) y `EDFC/MAPS/124.RBF` (el de los seis chips) del zip. Aporte de [SCano92](https://github.com/SCano92); detalles en [docs/reproductor-nsf.md](docs/reproductor-nsf.md).

## Trucos Game Genie

Se activan en las Opciones: **Trucos Game Genie: Sí** (de fábrica, No). Después pon un archivo de texto en `EDFC/GG/` con el nombre de la ROM acabado
en `.txt` (`ZELDA.NES` -> `EDFC/GG/ZELDA.TXT`; también con nombres largos). **Cada línea es un truco**: uno o varios códigos separados por espacios,
`+` o `,` (`SXIOPO+SZXLVK`; los guiones dentro de un código se ignoran), Game Genie (6 u 8 letras) o crudo (`91D9:AD` o `91D9?XX:AD` con byte
de comparación), y luego su **nombre** (`SXIOPO  vidas infinitas`; la primera palabra que no es un código empieza el nombre, o ponlo tras un `#`).
Las líneas que empiezan por `#` o `;` son comentarios; 16 trucos y 32 códigos como mucho.

**Start** sobre un juego con archivo de trucos abre su **pantalla de trucos**: **Arriba/Abajo** eligen, **A** activa o desactiva un truco (se recuerda por juego,
de los últimos 16, también al apagar la consola), **Start** lanza el juego y **B** vuelve. Cada línea muestra además el resultado del último lanzamiento:
*aplicado*, *no hallado* (la comparación no casó o no se pudo elegir banco) o *no válido*. **A** sobre el juego lo lanza directo, tras un aviso de dos segundos con el número de trucos activos.
Se aplican al lanzar el juego (no se activan ni desactivan jugando, no valen en `.fds`). Los de 6 letras solo valen con PRG de 32 KiB o menos,
o en `$C000-$FFFF` si es mayor; los de 8 letras parchean cada página de 8 KiB donde casa la comparación. Detalles en
[os/LEEME.md](os/LEEME.md).

## Opciones del menú

**Select + Start** en la lista. Todo se guarda en la memoria con pila del cartucho.

| Opción | Valores | Para qué |
|---|---|---|
| **Language/Idioma** | English, Español, Português, Deutsch, Français, Polski, Русский | Idioma del menú. De fábrica, inglés. Los demás están en `EDFC/LANG.BIN`; si falta, el menú sigue en inglés y avisa |
| **Diagnóstico** | Sí / No | Muestra datos de la SD y del mando |
| **Colores** | Clásico, Azul, Verde, Ámbar | Colores del menú |
| **Último juego: encender** | Sí / No | Al encender, el menú abre la carpeta del último juego con el cursor sobre él. Con No, abre la raíz |
| **Último juego: RESET** | Sí / No | Al volver de un juego con RESET, el menú abre su carpeta con el cursor sobre él. Con No, abre la raíz (la partida se guarda igual) |
| **Ocultar carpeta EDFC** | Sí / No | **De fábrica, No.** Con Sí, la carpeta `EDFC` no sale en la lista del menú. La tarjeta no cambia: en el PC se ve igual |
| **Trucos Game Genie** | Sí / No | **De fábrica, No.** Con Sí, Start sobre un juego con archivo en `EDFC/GG` abre su pantalla de trucos y los trucos activados se aplican al lanzar (ver [Trucos Game Genie](#trucos-game-genie)) |
| **RESET reinicia el juego** | Sí / No | **De fábrica, No** (cualquier RESET vuelve al menú). Con Sí, un RESET corto reinicia el juego como el cartucho original; para volver al menú, **mantén RESET 3 s** o púlsalo tres veces seguidas (es lo que hace el reset por mando del kit Lava RGB). Los NSF siempre vuelven al menú |
| **Save states** | página: Activado / Desactivado, botones de guardar, cargar y menú, mensaje Activado / Desactivado | **De fábrica, desactivado.** Pulsa A para abrir la página y activarlos. Con el mensaje desactivado, el juego sigue sin el aviso de «Guardado» o «Cargada»; los errores salen siempre |
| **Volumen expansión de audio** | página: FDS, VRC6, VRC7, 5B, N163, MMC5, cada uno −4 … 0 … +4 | Volumen del sonido del cartucho frente al de la consola, **por chip**. 0 = calibrado (los juegos sin chip no cambian). Solo se oye en la Famicom o en una NES modificada |
| **Controles** | | Resumen de los botones |
| **Acerca de** | | Versión, desarrollador, licencia y enlaces |

## Estado

- **199 mappers**: los 178 del firmware oficial 1.26 (desde la v0.6.0 también el **Famicom Disk System**, 254) y 21
  más (46, 59, 83, 114, 116, 121, 153, 155, 157, 159, 192, 194, 195, 208, 209, 210, 215, 253 y, con cabecera NES 2.0, el 268, el 286 y el 319).
- **ROM de más de 512 KiB** de PRG o de CHR (`111.RBF`–`119.RBF`, `121.RBF` y `122.RBF`): MMC5 de hasta 1 MiB + 1 MiB y multijuegos de
  hasta 32 MiB (mappers 45, 46, 53, 63, 90, 104, 126, 162, 176, 215, 228, 256, 268 y 289), que se cargan de la microSD mientras juegas;
  ver [docs/cache-juegos-grandes.md](docs/cache-juegos-grandes.md).
- Siete RBF (`100.RBF`–`106.RBF`) que el OS carga según `MAPROUT.BIN`; cada uno cabe con holgura en
  el EP2C5 y cumple tiempos a 50 MHz.
- Sonido de expansión: VRC6, Sunsoft 5B, Namco 163, MMC5 y **VRC7 (FM)**, un sintetizador propio que
  da exactamente las mismas muestras que emu2413.
  Su volumen se cambia en el menú (Select+Start, «Opciones», de −4 a +4; ver `docs/sonido-volumen.md`).
- Validación: todos contra Mesen2 con el fuzz de ROMs sintéticas, bancos directos con pruebas de
  mutación y cientos de juegos reales (fotogramas comparados uno a uno). Las diferencias conocidas
  están en `docs/fase4-mappers.md`.
- **Hardware real**: hay un **banco de pruebas automático con una NES NTSC real** (mando emulado con un
  Arduino Nano, reset por cable, capturadora de vídeo y películas TAS de TASVideos comparadas escena a
  escena con Mesen2; ver `tools/consola/README.md`). Películas completas sin perder la
  sincronización: Super Mario Bros. y Nuts & Milk (0), Rainbow Islands (2), Fire 'n Ice (4),
  Wizards & Warriors III (7) y Metal Force (156); además, tramos de los mappers 3, 11, 30, 79 y 87 y la
  IRQ del 65 medida con una ROM de prueba. **Los RBF 103 a 106** también se han probado en la consola: 39
  juegos NTSC elegidos por cobertura, 20 segundos cada uno (MMC5, VRC7 y los mappers 35, 56, 59, 83, 90, 91,
  105, 111, 114, 116, 117, 121, 176, 194, 209, 211, 215, 219, 222 y 234). Más a fondo (jugando y con sus
  partidas): seis juegos MMC5 (`docs/mmc5-validacion.md`) y Kart Fighter y Somari (116), que en la consola van
  bien aunque Kart Fighter difiere en Mesen2. El resto de mappers solo se ha validado en el emulador.
- **RBF limpios**: cada RBF recibe el número de mapper tal cual está en la cabecera de la ROM. El OS v13 de
  fábrica cambia el 219 por 0 y el 220 por 4; hasta noviembre de 2026 el RTL deshacía ese cambio, y ya no.
  Con el OS de fábrica, el 219 (Toy Story) vuelve a no funcionar; con el OS propio sí debería, aunque no se ha
  probado en la consola.
- **OS propio** (`os/`): estable desde la v1.0.0, probado en una NES y una Famicom reales. Ver
  [OS propio](#os-propio).

## OS propio

`os/` es un `OS.BIN` escrito desde cero en ensamblador 6502 (ca65), con licencia GPL-3.0-or-later.
Ocupa el lugar del `EDFC/OS.BIN` de fábrica. La BIOS del cartucho se sigue usando y no se toca. El `255.RBF`
(el RBF que la BIOS carga al encender) puede ser el de fábrica o **el nuestro** (`hdl/out/255.RBF`, solo el
modo OS, probado en la NES): con el nuestro no queda en la SD ningún archivo de Krikzz, pero el OS de fábrica
deja de arrancar.

Qué hace hoy:
- Arranca desde la BIOS y distingue el encendido, un reset en el menú y la vuelta desde un juego. Aguanta el
  botón RESET y el reset por mando del kit Lava RGB.
- Lee la microSD con un controlador propio: FAT16 y FAT32, SDHC y SDSC, con o sin MBR. Solo escribe las partidas.
- Recorre las carpetas de la tarjeta (21 entradas por página; A entra, B vuelve; ver [Controles](#controles)) y muestra los nombres largos con una
  fuente propia, pensada para televisores CRT y con los caracteres de los siete idiomas del menú.
- **Lanza juegos**: lee la cabecera iNES o NES 2.0 (el mapper hasta el 767 y el submapper llegan a la FPGA), busca el RBF en `EDFC/MAPROUT.BIN` (1 KiB; con 512 bytes vale hasta el mapper 255), carga el RBF en el FPGA, copia la
  PRG y la CHR y salta al juego con el número de mapper de la cabecera, sin traducirlo.

- **Partidas con pila** (desde la v0.5.0-beta): `EDFC/SAVE/<nombre de la ROM>.srm`, el mismo formato
  que el `.sav` de los emuladores. Se cargan al lanzar el juego y se guardan al volver al menú con RESET (o en el
  siguiente encendido).

Carga rápida: SMB3 (384 KiB) se carga en unos 3,8 s (antes 9,5 s).

- **Menú ordenado** (desde la v0.5.1-beta): orden alfabético con las carpetas primero, información del
  juego bajo el cursor (mapper, tamaños, pila), la entrada seleccionada en rojo, ◀▶ cambia de página, Select+◀▶
  salta de letra en letra y, al encender, vuelve al último juego.

- **Idiomas** (inglés, español, portugués de Brasil, alemán, francés, polaco y ruso): el menú sale **en inglés de fábrica** y la primera opción de
  Select+Start («Language/Idioma») cambia el idioma, que se guarda. El inglés va dentro de `OS.BIN`; los
  demás, en `EDFC/LANG.BIN` (`make -C os` lo deja en `os/build/LANG.BIN`; el zip de la release ya lo incluye). Si
  falta `EDFC/LANG.BIN` el OS sigue en inglés y avisa. Todos los textos salen de `os/textos.json`.

Qué falta: CRC del juego. **Es experimental**: pruébalo en una microSD de pruebas.

Para probarlo:
1. `make -C os` (necesita cc65 y Python 3).
2. En la microSD, renombra el `EDFC/OS.BIN` de fábrica a `EDFC/OS_V13.BIN` y copia `os/build/OS.BIN` en su
   lugar. Para volver al OS de fábrica, deshaz el cambio. Para tener los demás idiomas, copia también
   `os/build/LANG.BIN` en `EDFC/`.
3. Los archivos tienen que quedar **contiguos** en la tarjeta: lo más seguro es copiarlos en una tarjeta recién
   formateada.

Detalles en `os/LEEME.md`. La BIOS y el arranque están estudiados en `docs/bios-n8-clon.md` y
`docs/os-propio-viabilidad.md`. `tools/bios/` es un emulador propio del cartucho que ejecuta la BIOS real (a
partir de un volcado de la BIOS, que no está en el repositorio) para probar el OS en el PC antes de llevarlo a
la consola.

## Cómo se ha hecho (clean room)

- Los registros y el comportamiento de cada mapper salen de la descripción pública (NESdev Wiki) y se
  contrastan con Mesen2, que hace de oráculo del banco de pruebas. Las fuentes de Mesen2 se leen para
  conocer hechos (direcciones, bits, orden de eventos), nunca se traducen línea a línea.
- El hardware del N8 (pines de la FPGA, protocolo de configuración del OS, formato de la SD) se ha
  obtenido por ingeniería inversa; está documentado en `docs/hardware-fpga.md`, `docs/sd-analisis.md`
  y `docs/mappers-n8-oficial.md`.
- La referencia pública con licencia MIT del N8 PRO de Krikzz se ha consultado para entender algunas
  placas; no se ha copiado código.
- Para el OS propio, la BIOS del cartucho y el OS v13 se han estudiado en local (ejecutándolos en un emulador y
  leyendo su comportamiento) solo para conocer la interfaz con el hardware. El OS propio está escrito desde
  cero: no lleva código, tablas ni la fuente de Krikzz.

**Este repositorio no contiene** ningún firmware, BIOS, OS, RBF ni código de Krikzz, ni ROMs. Para usar los
RBF hace falta un N8 con su BIOS y su tarjeta SD; el OS y el `255.RBF` pueden ser los de fábrica o los
nuestros.

## Estructura

| Carpeta | Contenido |
|---|---|
| `hdl/rtl/` | Diseño: `n8_top.v` (selección de mapper por RBF), mappers, chips de sonido, filtro de A12, DAC. |
| `hdl/sim/` | Bancos de simulación con iverilog (`make sim`). |
| `hdl/tools/` | Generador de proyectos Quartus, `MAPROUT.BIN`, inventarios, pruebas de mutación. |
| `hdl/quartus/` | Plantilla del proyecto Quartus II 13.0sp1 (pines y tiempos). |
| `os/` | OS propio: `src/` (arranque, SD, FAT, lanzador, menú), fuente y pruebas (`make -C os`). |
| `tools/bios/` | Emulador del cartucho (CPU, CPLD, FPGA en modo OS y SD) que ejecuta la BIOS real para probar el OS. |
| `tools/n8sim/` | Banco Mesen2 + Verilator: el RTL corre dentro de Mesen2 y se compara con su mapper (`difftest.py`, `fuzz/`). |
| `tools/fm/` | Oráculo y prueba muestra a muestra del FM del VRC7. |
| `tools/consola/` | Pruebas automáticas en la consola real: mando emulado con Arduino, captura de vídeo y comparación. |
| `tools/pruebas-n8/`, `tools/pagina-pruebas/` | Plan de pruebas en consola y su página de resultados. |
| `release/` | Empaquetador de los releases e instrucciones para la SD. |

## Uso

Esta sección es para compilar y probar el proyecto. Para usarlo en tu cartucho basta con la
versión compilada de [Releases](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/releases). El paquete de la release se genera con `make -C hdl build`, `make -C os` y
`python3 -I release/make_release.py vX.Y.Z`.

Requisitos: Icarus Verilog, Python 3, Quartus II 13.0sp1 (para los RBF), Verilator y .NET (para
el banco Mesen2), cc65 (para el OS) y mtools, mkfs.fat y sfdisk (para las pruebas del OS).

```sh
make -C hdl sim                  # todos los bancos de simulación
make -C hdl build                # hdl/out/100.RBF ... 106.RBF (Quartus II 13.0sp1)

tools/mesen2-setup.sh            # clona Mesen2 en la versión fijada y aplica tools/mesen2-n8.patch
make -C tools/n8sim mesen        # Mesen2 con el mapper puente
python3 -I tools/n8sim/difftest.py --instancias --clk-auto GAME.nes   # juego real, N8 frente a Mesen2
python3 -I tools/n8sim/fuzz/fuzz.py 4 85 --semilla 1                  # fuzz de los mappers 4 y 85

make -C os                       # os/build/OS.BIN y os/build/LANG.BIN (cc65)
python3 -I os/herramientas/probar_os.py --bios BIOS.bin --rbf 255.RBF --trabajo /tmp/carpeta-nueva
                                 # el OS con la BIOS real en el emulador (volcado no incluido)
```

Para usar los RBF en el N8: copiar `hdl/out/1xx.RBF` a `EDFC/MAPS/` de la SD y generar el
`MAPROUT.BIN` con `hdl/tools/gen_maprout.py` (o editar uno existente con `hdl/tools/maprout.py`).

## Agradecimientos

- A [Edwin Lagos](https://www.facebook.com/edwinlagos78), por sus apreciaciones sobre el centrado de la fuente del menú.

**Aportes de código**

- [SCano92](https://github.com/SCano92): el reproductor de música NSF con los chips de sonido de expansión ([#10](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/pull/10)), los archivos NSFe y los seis
  chips a la vez ([#50](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/pull/50)), y los juegos y multijuegos de más de
  512 KiB ([#48](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/pull/48)).
- [Cappuccin0PT](https://github.com/Cappuccin0PT): el mapper 208, Street Fighter IV de Gouder ([#6](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/pull/6)).

**Reportes de cartuchos que funcionan** (con fotos, ver [Cartuchos probados](#cartuchos-probados))

- [KRLP1](https://github.com/KRLP1): EverDrive-N8 Plus KY ([#1](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/1)).
- orbitaretro: EverDrive-N8 Pro clon ([foro de Emu-Land](https://www.emu-land.net/forum/index.php?topic=70437)).
- [Kert](https://github.com/Kert): EverGenesis N8 azul ([#3](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/3)).
- Angel Maya Marcelo: el EverDrive N8 original de Krikzz ([grupo de Facebook](https://www.facebook.com/groups/592467477571536/posts/3829041603914091/?comment_id=3829180850566833&reply_comment_id=3829234110561507)).
- [SantiagoAcevedo](https://github.com/SantiagoAcevedo): SuperGame N8 PRO ([#8](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/8)).
- [chipset-tech](https://github.com/chipset-tech): EverDive FC-N8 ([#15](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/15)).
- [protoman](https://github.com/protoman): EverDrive N8 China Version V1.2N ([#4](https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues/4)).

## Licencia

Copyright © 2026 Luis Carlos Aycardi Salgado.

Este proyecto es software libre: puedes redistribuirlo y/o modificarlo bajo los términos de la
**GNU General Public License** publicada por la Free Software Foundation, ya sea la **versión 3** de la
licencia o (a tu elección) **cualquier versión posterior** (`SPDX-License-Identifier: GPL-3.0-or-later`).
Se distribuye con la esperanza de que sea útil, pero **sin ninguna garantía**; ni siquiera la garantía
implícita de comerciabilidad o idoneidad para un fin determinado. El texto completo está en `LICENSE`.

**Terceros**

- `tools/mesen2-n8.patch` modifica [Mesen2](https://github.com/SourMesen/Mesen2) (GPL-3.0); Mesen2 no
  se incluye, `tools/mesen2-setup.sh` lo descarga.
- `tools/fm/fmref.cpp` enlaza en tiempo de compilación con emu2413 (MIT, Mitsutaka Okazaki), tomado
  del árbol de Mesen2; solo es una herramienta de prueba y no forma parte del diseño.
- `hdl/rtl/vrc7_tables.v` se genera con `tools/fm/gen_vrc7_tables.py` a partir de las fórmulas
  públicas del YM2413 y del juego de instrumentos del VRC7 medido por Nuke.YKT.
