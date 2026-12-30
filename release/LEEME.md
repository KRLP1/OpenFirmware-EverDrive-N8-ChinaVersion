# OpenFirmware-EverDrive-N8-ChinaVersion — compilación completa propia / complete own build {VERSION}

> ☕ ¿Te resulta útil? Apoya el proyecto en **[Ko-fi](https://ko-fi.com/luiskaycardi)** / Find it useful? Support the
> project on **[Ko-fi](https://ko-fi.com/luiskaycardi)**.

**ES** — Firmware libre (GPL-3.0-or-later) para la microSD del **EverDrive N8 China Version** (clon chino con
FPGA EP2C5, versión NO-PRO; también funciona en el N8 original de Krikzz) de **Famicom y NES**. Es una **compilación completa y propia**: todo lo que el
cartucho lee de la tarjeta sale de nuestro repositorio, **sin ningún archivo de Krikzz ni de fábrica**:

- nuestro **OS** (`EDFC/OS.BIN`): el menú, escrito desde cero;
- nuestro **255.RBF** (`EDFC/MAPS/255.RBF`): lo que el FPGA carga al encender para que funcione el menú;
- nuestros **mappers** (`EDFC/MAPS/100.RBF` … `106.RBF`, 195 mappers), el del **Famicom Disk System**
  (`EDFC/MAPS/254.RBF`) y su tabla (`EDFC/MAPROUT.BIN`).

Del cartucho solo se usa su **BIOS** (en la memoria flash del propio cartucho), que no se toca. **Es la primera
versión estable.** Novedades de la v1.2.1 (revisión menor): el **reproductor NSF** suena a la velocidad de la
cabecera, con **VRC7** (`EDFC/MAPS/108.RBF`) y **FDS** (`EDFC/MAPS/109.RBF`), pantalla nueva en gris y sin basura
en pantalla (aporte de SCano92); opción **«RESET reinicia el juego»**; retoques del menú. **Cambian todos los RBF**:
se recomienda formatear la SD y copiarlo todo de nuevo (guarda antes `EDFC/SAVE`, `DISKSYS.ROM` y `EDFC/GG`).
Novedades de la v1.2.0: cabeceras **NES 2.0** (mappers 256-767 y submappers; mappers nuevos
268, 286 y 319; 199 mappers), **reproductor de música NSF** (`EDFC/NSFPLAY.BIN` y `EDFC/MAPS/107.RBF`, aporte de
SCano92), **fuente de 224 caracteres** (Windows-1252) con la fila elegida en rojo por la FPGA, la línea de
información del juego en su color, trucos **Game Genie** activables por juego desde el menú (opción global en
Opciones, **apagada de fábrica**) y ▲▼ que pasan de página. **Cambian todos los RBF**: copia la carpeta `EDFC` entera.
Novedades de la v1.1.1 (revisión menor): **mapper 208** (Street Fighter IV de Gouder, aporte de
Cappuccin0PT) y arreglo del **mapper 51** (el multijuego 11-in-1 Ball Games / Side Pocket no arrancaba); 196 mappers.
Novedades de la v1.1.0:

- **Nombres largos que se desplazan:** con el cursor quieto sobre un nombre de más de 30 letras, la fila se desplaza
  para leerlo entero. Además se ven las extensiones (`.nes`, `.fds`).
- **Volumen por chip de sonido de expansión** (FDS, VRC6, VRC7, 5B, N163, MMC5): Select + Start → «Volumen…» abre su
  página; cada juego recibe el volumen de su chip. Si vienes de la v1.0.0, tu volumen se copia a los seis.
- **Dos opciones de último juego:** «al encender» y «tras RESET» (con «No», al volver de un juego el menú abre la raíz).
- **Un reset en el menú conserva la carpeta, la página y el cursor** (la ráfaga de resets del kit Lava ya no lo manda
  arriba).
- **Arreglado:** al mantener arriba/abajo podía repetir sin la espera inicial después de leer la SD (issue #3).
- De la v1.0.0: menú en inglés, español y portugués de Brasil (`EDFC/LANG.BIN`), errores con ayuda, colores,
  «Controles», «Acerca de» y la versión en el título. Los mappers (RBF) son los mismos de la v0.6.6. Historial
  completo: `CHANGELOG.md` del repositorio.

**EN** — Free (GPL-3.0-or-later) firmware for the microSD card of the **EverDrive N8 China Version** (Chinese
clone with an EP2C5 FPGA, NON-PRO version; it also works on Krikzz's original N8), **Famicom and NES** cartridges. It is a **complete own build**:
everything the cartridge reads from the card comes from our repository, **with no file from Krikzz or from
the factory**:

- our **OS** (`EDFC/OS.BIN`): the menu, written from scratch;
- our **255.RBF** (`EDFC/MAPS/255.RBF`): what the FPGA loads at power-on so that the menu works;
- our **mappers** (`EDFC/MAPS/100.RBF` … `106.RBF`, 195 mappers), the **Famicom Disk System** one
  (`EDFC/MAPS/254.RBF`) and their table (`EDFC/MAPROUT.BIN`).

Only the cartridge's **BIOS** (in the cartridge's own flash memory) is used, and it is left untouched. **This is the
first stable version.** New in v1.2.1 (minor revision): the **NSF player** plays at the header's speed, with the
**VRC7** (`EDFC/MAPS/108.RBF`) and the **FDS** (`EDFC/MAPS/109.RBF`), a new grey screen and no screen garbage
(contributed by SCano92); a **"RESET restarts game"** option; menu polish. **All RBF files change**: we recommend
formatting the SD card and copying everything again (back up `EDFC/SAVE`, `DISKSYS.ROM` and `EDFC/GG` first).
New in v1.2.0: **NES 2.0** headers (mappers 256-767 and submappers; new mappers 268, 286
and 319; 199 mappers), an **NSF music player** (`EDFC/NSFPLAY.BIN` and `EDFC/MAPS/107.RBF`, contributed by SCano92),
a **224-character font** (Windows-1252) with the selected row painted red by the FPGA, the game information line in
its own colour, **Game Genie** cheats switchable per game from the menu (global option in Options, **off by
default**) and ▲▼ that move between pages. **All RBF files change**: copy the whole `EDFC` folder.
New in v1.1.1 (minor revision): **mapper 208** (Gouder's Street Fighter IV, contributed by
Cappuccin0PT) and a fix for **mapper 51** (the 11-in-1 Ball Games / Side Pocket multicart did not start); 196 mappers.
New in v1.1.0:

- **Long names scroll:** with the cursor resting on a name longer than 30 letters, the row scrolls so you can read it
  whole. File extensions (`.nes`, `.fds`) are shown too.
- **Volume per expansion sound chip** (FDS, VRC6, VRC7, 5B, N163, MMC5): Select + Start → "Expansion audio volume"
  opens its page; each game gets its chip's volume. Coming from v1.0.0, your volume is copied to all six.
- **Two last-game options:** "at power-on" and "after RESET" (with "No", coming back from a game opens the root).
- **A reset in the menu keeps the folder, page and cursor** (the Lava kit's burst of resets no longer sends it to the
  top).
- **Fixed:** holding up/down could repeat with no initial delay after an SD card read (issue #3).
- From v1.0.0: menu in English, Spanish and Brazilian Portuguese (`EDFC/LANG.BIN`), errors with help, colours,
  "Controls", "About" and the version in the title. The mappers (RBF files) are the same as in v0.6.6. Full history:
  `CHANGELOG.md` in the repository.

## Qué contiene / Contents

| Archivo / File | Para qué / Purpose |
|---|---|
| `SD/` | **ES** Lo que va en la raíz de la microSD: la carpeta `EDFC` completa. **EN** What goes in the root of the microSD card: the whole `EDFC` folder. |
| `SD/EDFC/OS.BIN` | **ES** Nuestro OS (el menú). **EN** Our OS (the menu). |
| `SD/EDFC/OSX.BIN` | **ES** El resto del menú: los juegos de más de 512 KiB y las ROM UNIF. Va con el `OS.BIN` de la misma versión: cópialos juntos. **EN** The rest of the menu: games over 512 KiB and UNIF ROMs. It belongs with the `OS.BIN` of the same version: copy them together. |
| `SD/EDFC/LANG.BIN` | **ES** Los idiomas del menú (inglés, español, portugués de Brasil, alemán, francés, polaco y ruso). El menú sale en inglés de fábrica; se cambia en Select+Start, primera opción («Language / Idioma»). Sin este archivo el menú sigue en inglés y avisa. **EN** The menu languages (English, Spanish, Brazilian Portuguese, German, French, Polish and Russian). The menu starts in English; change it with Select+Start, first option ("Language / Idioma"). Without this file the menu stays in English and says so. |
| `SD/EDFC/MAPS/255.RBF` | **ES** Nuestro RBF del modo OS: la BIOS lo carga al encender. **EN** Our OS-mode RBF: the BIOS loads it at power-on. |
| `SD/EDFC/MAPS/100.RBF` … `106.RBF` | **ES** Los mappers (cada archivo lleva un grupo). **EN** The mappers (each file holds a group). |
| `SD/EDFC/MAPS/107.RBF` | **ES** El reproductor NSF: mapper 31 con los chips de sonido (VRC6, MMC5, Namco 163, Sunsoft 5B) y el nivel de cada canal. **EN** The NSF player: mapper 31 with the sound chips (VRC6, MMC5, Namco 163, Sunsoft 5B) and each channel's level. |
| `SD/EDFC/MAPS/108.RBF` | **ES** El reproductor NSF con el chip VRC7 (Lagrange Point), para los NSF que solo declaran ese chip. **EN** The NSF player with the VRC7 chip (Lagrange Point), for NSFs that only declare that chip. |
| `SD/EDFC/MAPS/109.RBF` | **ES** El reproductor NSF con el chip del FDS, para los NSF que declaran ese chip. **EN** The NSF player with the FDS chip, for NSFs that declare that chip. |
| `SD/EDFC/MAPS/111.RBF` … `122.RBF` | **ES** Los juegos y multijuegos de más de 512 KiB (no hay 120). **EN** Games and multicarts over 512 KiB (there is no 120). |
| `SD/EDFC/MAPS/124.RBF` | **ES** El reproductor NSF con los seis chips a la vez, para los NSF que combinan varios. **EN** The NSF player with all six chips at once, for NSFs that combine several. |
| `SD/EDFC/NSFPLAY.BIN` | **ES** El reproductor NSF que el menú usa al abrir un `.nsf`. **EN** The NSF player the menu uses when you open an `.nsf` file. |
| `SD/EDFC/MAPS/254.RBF` | **ES** El Famicom Disk System (con tu BIOS FDS en `EDFC/DISKSYS.ROM`). **EN** The Famicom Disk System (with your FDS BIOS in `EDFC/DISKSYS.ROM`). |
| `SD/EDFC/MAPROUT.BIN` | **ES** Qué RBF usa cada mapper. **EN** Which RBF each mapper uses. |
| `SD/EDFC/SAVE/` | **ES** Carpeta (vacía) para las partidas; el OS la crea si falta. **EN** (Empty) folder for saved games; the OS creates it if missing. |
| `MAPPERS.txt` | **ES** Lista de mappers por RBF. **EN** List of mappers per RBF. |
| `SHA256SUMS.txt` | **ES** Sumas para comprobar que los archivos llegaron bien. **EN** Checksums to verify the files. |
| `LICENSE` | **ES** Licencia GPL-3.0 (código fuente: commit `{COMMIT}` del repositorio). **EN** GPL-3.0 license (source code: repository commit `{COMMIT}`). |

## Requisitos / Requirements

**ES**
- Un **EverDrive N8** de NES o de Famicom: un clon chino o el N8 original de Krikzz. Probado y funcionando en: **EverDrive-N8 China
  Version** de NES (placa `V2.0 2025-1`, `WB211982`), **EverGenesis-N8** de Famicom (placa `V3.1 2024.07`),
  **EverDrive-N8 Plus Low Power Consumption**, **EverDrive-N8 Plus KY**, **EverDrive-N8 Pro** (clon), **EverGenesis N8** azul de Famicom, el **SuperGame N8 PRO** (clon), el **EverDive FC-N8** de Famicom y el **EverDrive N8 original de Krikzz** (placa `V1.1 14.12.12`). Fotos en el
  README del repositorio. **No sirve para el EverDrive N8 PRO de Krikzz.**
- Una **microSD SDHC de 4 a 32 GB** (también vale una SDSC de 2 GB o menos). Las de 64 GB o más vienen en exFAT:
  sirven si se formatean en FAT32 (ver abajo), pero no hacen falta.
- Un PC con lector de tarjetas.
- Probado en una **NES NTSC** y en una **Famicom**.

**EN**
- An **EverDrive N8**, NES or Famicom: a Chinese clone or Krikzz's original N8. Tested and working on: the NES **EverDrive-N8
  China Version** (board `V2.0 2025-1`, `WB211982`), the Famicom **EverGenesis-N8** (board `V3.1 2024.07`), the
  **EverDrive-N8 Plus Low Power Consumption**, the **EverDrive-N8 Plus KY**, the **EverDrive-N8 Pro** (clone), the blue Famicom **EverGenesis N8**, the **SuperGame N8 PRO** (clone), the Famicom **EverDive FC-N8** and **Krikzz's original EverDrive N8** (board `V1.1 14.12.12`).
  Photos in the repository README. **It does not work on Krikzz's EverDrive N8 PRO.**
- An **SDHC microSD card from 4 to 32 GB** (an SDSC card of 2 GB or less also works). Cards of 64 GB or more
  come formatted as exFAT: they work if formatted as FAT32 (see below), but they are not needed.
- A PC with a card reader.
- Tested on an **NTSC NES** and on a **Famicom**.

## Instalación / Installation

### 1. Copia de seguridad completa de tu SD de fábrica / Full backup of your factory SD card

**ES** — **Antes de nada, guarda todo lo que hay en tu microSD.** Ahí están el OS y el 255.RBF de fábrica (los
necesitarás para volver atrás) y tus partidas guardadas del OS de fábrica (`EDFC/SAVE`), que este firmware no lee
(usa su propio formato, ver «Partidas»).

- **Lo mínimo:** copia **todo** el contenido de la tarjeta (todas las carpetas y archivos, incluida `EDFC`
  entera) a una carpeta de tu PC, por ejemplo `N8-SD-original`. Comprueba que la copia ocupa lo mismo que la
  tarjeta.
- **Lo mejor:** además, haz una **imagen** de la tarjeta entera, que la deja exactamente como estaba:
  - Windows: con un programa de imágenes de disco (por ejemplo Win32 Disk Imager, «Read»).
  - Linux: `sudo dd if=/dev/sdX of=N8-SD-original.img bs=4M status=progress` (cambia `sdX` por tu tarjeta:
    míralo con `lsblk`).
  - macOS: `diskutil list` para ver el disco y `sudo dd if=/dev/rdiskN of=N8-SD-original.img bs=4m`.
- Guarda la copia en un sitio seguro. Mejor aún: usa **otra microSD** para este firmware y deja la de fábrica
  intacta.

**EN** — **Before anything else, save everything on your microSD card.** It holds the factory OS and 255.RBF
(you will need them to go back) and the factory OS's saved games (`EDFC/SAVE`), which this firmware does not read
(it uses its own format, see "Saved games").

- **The minimum:** copy **all** the contents of the card (every folder and file, including the whole `EDFC`
  folder) to a folder on your PC, for example `N8-SD-original`. Check that the copy is the same size as the
  card's contents.
- **Best:** also make an **image** of the whole card, which restores it exactly as it was:
  - Windows: with a disk imaging program (for example Win32 Disk Imager, "Read").
  - Linux: `sudo dd if=/dev/sdX of=N8-SD-original.img bs=4M status=progress` (replace `sdX` with your card:
    check it with `lsblk`).
  - macOS: `diskutil list` to find the disk and `sudo dd if=/dev/rdiskN of=N8-SD-original.img bs=4m`.
- Keep the backup somewhere safe. Even better: use **another microSD card** for this firmware and leave the
  factory one untouched.

### 2. Formatear la SD / Format the SD card

**ES** — Formatea la tarjeta en **FAT32** con **unidad de asignación (tamaño de clúster) de 32 KB** (32768
bytes, 64 sectores), con la tabla de particiones normal de las tarjetas (MBR, una sola partición). ⚠️
**Formatear borra todo lo que hay en la tarjeta**: haz antes la copia del paso 1 y asegúrate de elegir la
tarjeta correcta.

- **Windows** (tarjetas de hasta 32 GB): Explorador → clic derecho en la tarjeta → Formatear → Sistema de
  archivos **FAT32**, Tamaño de la unidad de asignación **32 kilobytes**, Formato rápido. O en una consola:
  `format X: /FS:FAT32 /A:32K /Q /V:N8` (cambia `X` por la letra de tu tarjeta).
- **Linux:** `sudo mkfs.fat -F 32 -s 64 -n N8 /dev/sdX1` (la partición de la tarjeta: compruébalo con `lsblk`).
- **macOS:** `diskutil list`, `diskutil unmountDisk /dev/diskN` y `sudo newfs_msdos -F 32 -c 64 -v N8
  /dev/rdiskNs1`.
- También vale el formateador oficial de la SD Association («SD Memory Card Formatter»): en tarjetas de 4 a 32 GB
  usa FAT32 con 32 KB.

Por qué así: la BIOS del cartucho solo lee **FAT16 y FAT32** (no exFAT ni NTFS), y los archivos del sistema
(`OS.BIN` y los `.RBF`) tienen que quedar **contiguos** en la tarjeta, que es lo que pasa en una tarjeta recién
formateada. 32 KB es el tamaño estándar para tarjetas SDHC. También funcionan otros tamaños: en la NES se probó
una tarjeta de 4 GB con clúster de 4 KB, y en nuestro emulador del cartucho (con su BIOS real) FAT32 con 32 KB y
512 bytes y FAT16.

**EN** — Format the card as **FAT32** with a **32 KB allocation unit (cluster size)** (32768 bytes, 64 sectors),
with the usual partition table of SD cards (MBR, a single partition). ⚠️ **Formatting erases everything on the
card**: make the backup in step 1 first and make sure you pick the right card.

- **Windows** (cards up to 32 GB): File Explorer → right-click the card → Format → File system **FAT32**,
  Allocation unit size **32 kilobytes**, Quick format. Or in a console: `format X: /FS:FAT32 /A:32K /Q /V:N8`
  (replace `X` with your card's drive letter).
- **Linux:** `sudo mkfs.fat -F 32 -s 64 -n N8 /dev/sdX1` (the card's partition: check it with `lsblk`).
- **macOS:** `diskutil list`, `diskutil unmountDisk /dev/diskN` and `sudo newfs_msdos -F 32 -c 64 -v N8
  /dev/rdiskNs1`.
- The SD Association's official formatter ("SD Memory Card Formatter") also works: on 4 to 32 GB cards it uses
  FAT32 with 32 KB.

Why: the cartridge's BIOS only reads **FAT16 and FAT32** (not exFAT or NTFS), and the system files (`OS.BIN`
and the `.RBF` files) must be **contiguous** on the card, which is what happens on a freshly formatted card.
32 KB is the standard size for SDHC cards. Other sizes work too: a 4 GB card with 4 KB clusters was tested on the
NES, and FAT32 with 32 KB and 512 bytes and FAT16 in our emulator of the cartridge (with its real BIOS).

### 3. Copiar la compilación / Copy the build

**ES**
1. Descomprime el zip.
2. Con la tarjeta **recién formateada y vacía**, copia **primero** la carpeta `EDFC` que está dentro de `SD/`
   a la **raíz** de la tarjeta (tiene que quedar `EDFC/OS.BIN`, `EDFC/MAPROUT.BIN` y `EDFC/MAPS/…` en la raíz).
   Copiarla la primera es lo que garantiza que sus archivos queden contiguos.
3. **Después**, copia tus juegos (`.nes`), en la raíz o en las carpetas que quieras. Con los nombres de siempre:
   el menú muestra los nombres largos, con acentos.
4. **No copies nada de la copia de seguridad** (ni el `OS.BIN`, ni los `.RBF`, ni `EDFC/SAVE` de fábrica).
5. Expulsa la tarjeta de forma segura, ponla en el cartucho y enciende la consola. Debe salir el menú
   **«OpenFirmware N8»** con la lista de la tarjeta, en inglés (el idioma se cambia con Select + Start).

**EN**
1. Unzip the file.
2. With the card **freshly formatted and empty**, copy the `EDFC` folder inside `SD/` **first**, to the **root**
   of the card (you must end up with `EDFC/OS.BIN`, `EDFC/MAPROUT.BIN` and `EDFC/MAPS/…` in the root). Copying
   it first is what keeps its files contiguous.
3. **Then** copy your games (`.nes`), in the root or in any folders you like, with their usual names: the menu
   shows long file names, with accents.
4. **Do not copy anything from the backup** (not the factory `OS.BIN`, the `.RBF` files or `EDFC/SAVE`).
5. Eject the card safely, put it in the cartridge and switch the console on. The **"OpenFirmware N8"** menu should
   appear with the card's list, in English (change the language with Select + Start).

### Actualizar desde una versión anterior / Updating from an earlier version

**ES** — Desde la **v1.1.0**: copia encima `SD/EDFC/OS.BIN`, `SD/EDFC/MAPROUT.BIN`, `SD/EDFC/MAPS/102.RBF` y
`SD/EDFC/MAPS/105.RBF` (con clúster de 32 KB siguen ocupando los mismos clústeres; si al lanzar un juego el menú
dice «RBF fragmentado en la SD», formatea y copia `EDFC` la primera). Desde la **v1.0.0**: además, `SD/EDFC/LANG.BIN`. Desde la **v0.6.0 a
la v0.6.6**: además, `LANG.BIN` es nuevo y el menú saldrá en inglés (cámbialo en Select + Start); los RBF y el
`MAPROUT.BIN` no cambian desde la v0.6.6 (desde la v0.6.0–v0.6.5, copia también `SD/EDFC/MAPS/` entera). Desde
versiones más antiguas, o si el menú dice «RBF fragmentado en la SD», formatea y copia `EDFC` la primera. Tus partidas
de `EDFC/SAVE` se conservan.

**EN** — From **v1.1.0**: copy `SD/EDFC/OS.BIN`, `SD/EDFC/MAPROUT.BIN`, `SD/EDFC/MAPS/102.RBF` and
`SD/EDFC/MAPS/105.RBF` over yours (with 32 KB clusters they keep the same number of clusters; if launching a
game says "RBF fragmented on the SD", format and copy `EDFC` first). From **v1.0.0**: also
`SD/EDFC/LANG.BIN`. From **v0.6.0 to
v0.6.6**: also, `LANG.BIN` is new and the menu will come up in English (change it in Select + Start); the RBF files and
`MAPROUT.BIN` have not changed since v0.6.6 (from v0.6.0–v0.6.5, also copy the whole `SD/EDFC/MAPS/`). From older
versions, or if the menu says "RBF fragmented on the SD", format and copy `EDFC` first. Your saves in `EDFC/SAVE` are
kept.

### Si no arranca / If it does not boot

**ES**
- **«ERROR:10», «ERROR:12» o «ERROR:13»** (lo pinta la BIOS): falta `EDFC`, `EDFC/OS.BIN` o
  `EDFC/MAPS/255.RBF`. Revisa que `EDFC` esté en la raíz, no dentro de otra carpeta (por ejemplo `SD/EDFC`).
- **Pantalla negra o gris al encender:** casi siempre es un archivo fragmentado. Vuelve a formatear y copia
  `EDFC` la primera, antes que los juegos.
- **«RBF fragmentado en la SD»** al lanzar un juego: igual, formatea y copia `EDFC` la primera.

**EN**
- **"ERROR:10", "ERROR:12" or "ERROR:13"** (drawn by the BIOS): `EDFC`, `EDFC/OS.BIN` or `EDFC/MAPS/255.RBF` is
  missing. Check that `EDFC` is in the root, not inside another folder (for example `SD/EDFC`).
- **Black or grey screen at power-on:** almost always a fragmented file. Format again and copy `EDFC` first,
  before the games.
- **"RBF fragmented on the SD"** when launching a game: the same, format and copy `EDFC` first.

### Volver al firmware de fábrica / Going back to the factory firmware

**ES** — Restaura la imagen del paso 1 (Win32 Disk Imager «Write», o `dd` al revés), o formatea la tarjeta y
copia de vuelta **todo** lo que guardaste, empezando por la carpeta `EDFC`. El cartucho no se modifica en
ningún momento: con tu SD de fábrica funciona exactamente igual que antes.

**EN** — Restore the image from step 1 (Win32 Disk Imager "Write", or `dd` the other way round), or format the
card and copy back **everything** you saved, starting with the `EDFC` folder. The cartridge is never modified:
with your factory SD card it works exactly as before.

## Uso / Usage

**ES**
- **Arriba/Abajo**: mover el cursor (mantenido, se repite). La entrada elegida va en rojo y abajo salen su mapper,
  sus tamaños y si tiene pila.
- **◀ / ▶**: cambiar de página (21 entradas por página). **Select + ◀ / ▶**: saltar a la letra anterior o siguiente.
- **A o Start**: entrar en una carpeta o lanzar el juego. **B**: volver a la carpeta de arriba.
- **Select + Start**: opciones. Arriba/abajo elige, ◀ ▶ cambia el valor, A (o ▶) abre «Volumen», «Controles» y «Acerca
  de», B guarda y sale. Opciones: idioma, diagnóstico, colores, «Último juego al encender» y «Último juego tras RESET»
  (vuelven a la carpeta del último juego con el cursor sobre él; con No, abren la raíz) y el volumen del sonido de
  expansión, una página con un volumen por chip (FDS, VRC6, VRC7, 5B, N163, MMC5; −4 a +4; 0 = calibrado; solo se oye
  en la Famicom o en una NES modificada). Se guardan en la memoria con pila del cartucho.
- Con el cursor quieto sobre un **nombre largo** (más de 30 letras), al segundo el nombre se desplaza para verse entero.
- **RESET** de la consola dentro de un juego: vuelve al menú, con el cursor sobre el juego, y guarda la partida. Con
  el kit Lava RGB: Select 2,5 s y después Select + A 5 s. Con Select pulsado el menú no lanza nada.
- **Modo banco** (para pruebas automáticas con un PC, `tools/consola` del repositorio): si la tarjeta tiene
  `EDFC/BANCO.TXT` (una ruta por línea), el OS enseña una pantalla con una entrada de la lista en vez del menú; Start
  la lanza, ◀▶ cambian de entrada y B vuelve al menú. Sin ese archivo, nada cambia.

### Partidas

- Los juegos con pila (Zelda, Final Fantasy, Kirby…) guardan en `EDFC/SAVE/<nombre de la ROM>.srm`. El archivo se
  crea solo la primera vez (8 KB, 32 KB con MMC5, o lo que declare una cabecera NES 2.0).
- Se carga al lanzar el juego y **se guarda en la SD al volver al menú con RESET** (o con el kit Lava). En la parte
  de abajo sale «Partida guardada».
- **También si apagas dentro del juego:** la RAM del cartucho tiene pila (probado con 30 minutos apagada) y la
  partida se guarda en la SD la próxima vez que enciendes («Partida guardada» al arrancar).
- Es el mismo formato que el `.sav` de los emuladores (Mesen, FCEUX…): puedes copiar partidas entre el PC y el
  cartucho cambiando la extensión. Las partidas del OS de fábrica no se leen.
- La fecha de los archivos es fija (1-1-2026): el cartucho no tiene reloj.
- **Juegos con EEPROM** (desde la v0.6.3): algunos de Bandai guardan en una EEPROM serie (mapper 159: Dragon Ball Z:
  Kyoushuu! Saiya Jin, SD Gundam Gaiden, Magical Taruruuto-kun; mapper 16 con pila: Dragon Ball Z II/III/Gaiden, SD
  Gundam Gaiden 2/3, Rokudenashi Blues; mapper 157: los Datach). Su `.srm` mide 128, 256 o 384 bytes (Battle Rush:
  256 de la base y 128 del cartucho), lo mismo que el `.eeprom128`/`.eeprom256` de Mesen2. **Esa EEPROM está dentro
  del FPGA y no tiene pila: sal siempre con RESET antes de apagar** (el menú lo recuerda al lanzarlos). Si apagas
  dentro del juego, se pierde lo de esa sesión y al encender sale «EEPROM perdida al apagar».

**EN**
- **Up/Down**: move the cursor (hold to repeat). The selected entry is red and the bottom line shows its mapper, sizes
  and whether it has a battery.
- **◀ / ▶**: change page (21 entries per page). **Select + ◀ / ▶**: jump to the previous or next letter.
- **A or Start**: enter a folder or launch the game. **B**: go back to the folder above.
- **Select + Start**: options. Up/down chooses, ◀ ▶ changes the value, A (or ▶) opens "Volume", "Controls" and "About",
  B saves and leaves. Options: language, diagnostics, colours, "Last game at power-on" and "Last game after RESET"
  (back to the last game's folder with the cursor on it; with No, they open the root) and the expansion audio volume,
  a page with one volume per chip (FDS, VRC6, VRC7, 5B, N163, MMC5; −4 to +4; 0 = calibrated; only heard on a Famicom
  or a modded NES). They are kept in the cartridge's battery-backed memory.
- With the cursor still on a **long name** (over 30 letters), after one second the name scrolls to show it in full.
- Console **RESET** inside a game: back to the menu, with the cursor on the game, and the save is written. With the
  Lava RGB kit: Select for 2.5 s, then Select + A for 5 s. While Select is held the menu launches nothing.
- **Test-bench mode** (for automated tests with a PC, the repository's `tools/consola`): if the card has
  `EDFC/BANCO.TXT` (one path per line), the OS shows a screen with one entry of the list instead of the menu; Start
  launches it, ◀▶ change entry and B goes back to the menu. Without that file, nothing changes.

### Saved games

- Battery-backed games (Zelda, Final Fantasy, Kirby…) save to `EDFC/SAVE/<ROM name>.srm`. The file is created
  automatically the first time (8 KB, 32 KB with MMC5, or whatever an NES 2.0 header declares).
- It is loaded when the game starts and **written to the SD card when you go back to the menu with RESET** (or with
  the Lava kit). "Game saved" appears at the bottom.
- **Also if you switch off inside the game:** the cartridge RAM is battery-backed (tested with 30 minutes off) and
  the save is written to the SD card the next time you switch on ("Game saved" at boot).
- It is the same format as emulator `.sav` files (Mesen, FCEUX…): you can copy saves between the PC and the
  cartridge by changing the extension. The factory OS's saves are not read.
- File dates are fixed (1-1-2026): the cartridge has no clock.
- **Games with an EEPROM** (since v0.6.3): some Bandai games save to a serial EEPROM (mapper 159: Dragon Ball Z:
  Kyoushuu! Saiya Jin, SD Gundam Gaiden, Magical Taruruuto-kun; mapper 16 with battery: Dragon Ball Z II/III/Gaiden,
  SD Gundam Gaiden 2/3, Rokudenashi Blues; mapper 157: the Datach games). Their `.srm` is 128, 256 or 384 bytes
  (Battle Rush: 256 of the base unit and 128 of the cartridge), the same as Mesen2's `.eeprom128`/`.eeprom256`.
  **That EEPROM lives inside the FPGA and has no battery: always leave with RESET before switching off** (the menu
  reminds you when you launch them). If you switch off inside the game, that session is lost and "EEPROM lost at power-off" appears at power-on.

## Famicom Disk System

**ES**
- **La BIOS FDS la pones tú** (es de Nintendo y no se distribuye): copia tu volcado como `EDFC/DISKSYS.ROM` (8 KB).
  Valen la **Rev 1**, la **Rev 0** y la de la **Twin Famicom** (se reconocen por su suma); las de emuladores
  (GameCube, 3DS, Game & Watch) no, porque llevan trucos que cuelgan una consola real. Si falta o no vale, el menú lo
  dice al lanzar un disco.
- Copia los discos (`.fds`, con o sin cabecera fwNES) donde quieras y lánzalos como un `.nes`. Antes de saltar a la
  BIOS, el OS los copia al cartucho (unos 4 s con dos caras).
- **Cambio de cara automático:** cuando el juego pide la otra cara, el OS la «mete» sola.
- **Cambio de cara a mano:** en los pocos discos con el mismo ID en las dos caras (casi todos de Hacker International)
  el cambio automático no sabe cuál quiere el juego: mantén **B + Select** ~1 s para darle la vuelta al disco. En la
  NES funciona en los juegos que leen el mando con la BIOS (todos esos discos menos dos); en la Famicom, en todos.
- **Lo que el juego escribe en el disco** (partidas de Zelda, Metroid…) **se guarda en el `.fds` de la SD al volver al
  menú con RESET** («Disco FDS guardado»). **Si apagas sin RESET, se pierde**: la memoria del disco no tiene pila.
- **17 discos no cargan** (casi todos herramientas de copia, que leen el disco sin la BIOS): el menú dice «FDS: cargador no soportado».
- El sonido del FDS solo se oye en la Famicom.

**EN**
- **You provide the FDS BIOS** (it belongs to Nintendo and is not distributed): copy your dump as `EDFC/DISKSYS.ROM`
  (8 KB). **Rev 1**, **Rev 0** and the **Twin Famicom** one work (they are recognised by their checksum); emulator
  ones (GameCube, 3DS, Game & Watch) do not, because they carry tricks that hang a real console. If it is missing or
  not valid, the menu says so when you launch a disk.
- Copy the disks (`.fds`, with or without an fwNES header) wherever you like and launch them like an `.nes`. Before
  jumping to the BIOS, the OS copies them to the cartridge (about 4 s with two sides).
- **Automatic side switching:** when the game asks for the other side, the OS "inserts" it by itself.
- **Manual side switching:** on the few disks with the same ID on both sides (almost all from Hacker International)
  the automatic switch cannot tell which one the game wants: hold **B + Select** for ~1 s to flip the disk. On the
  NES it works in games that read the controller through the BIOS (all those disks but two); on the Famicom, in all.
- **What the game writes to the disk** (Zelda, Metroid saves…) **is saved to the `.fds` on the SD card when you go
  back to the menu with RESET** ("FDS disk saved"). **If you switch off without RESET, it is lost**: the disk
  memory has no battery.
- **17 disks do not load** (almost all copy tools, which read the disk without the BIOS): the menu says "FDS: unsupported loader".
- The FDS sound is only heard on the Famicom.

## Qué falta / What is missing

**ES**
- Partidas en la RAM interna del Namco 163 (ningún juego conocido guarda ahí; la PRG-RAM del N163 sí se guarda).
- Save states y Game Genie.
- **Sonido de expansión** (VRC6, VRC7, Sunsoft 5B, Namco 163, MMC5, FDS): solo se oye en la **Famicom**; la NES no
  mezcla el audio del cartucho. El volumen se cambia con Select + Start (calibrado en una Famicom AV).
- FDS: probado en una NES y en una Famicom reales. Hasta la v0.6.1, el reset del kit Lava RGB (Select y luego
  Select+A) al salir de un disco podía repetirse sin fin y dejar la SD sin contestar («SD: error 01», solo se
  arreglaba apagando); corregido en la v0.6.2.

**EN**
- Saves in the Namco 163's internal RAM (no known game saves there; the N163's PRG-RAM is saved).
- Save states and Game Genie.
- **Expansion audio** (VRC6, VRC7, Sunsoft 5B, Namco 163, MMC5, FDS): only heard on the **Famicom**; the NES does not
  mix the cartridge audio. The volume is set with Select + Start (calibrated on a Famicom AV).
- FDS: tested on a real NES and a real Famicom. Up to v0.6.1, the Lava RGB kit reset (Select then Select+A) when
  leaving a disk could repeat endlessly and leave the SD card unresponsive ("SD: error 01", only fixed by switching
  off); fixed in v0.6.2.

## Cosas que conviene saber / Good to know

**ES**
- **ROMs PAL** (Europe): en una consola NTSC pueden ir rápidas, con basura o colgarse aunque el mapper esté
  bien. Mejor las versiones USA o Japón.
- **Cabeceras:** el menú lee bien las cabeceras iNES y NES 2.0 (en v0.2.x el OS propio leía mal las NES 2.0 y
  lanzaba esas ROMs con el mapper equivocado; corregido en v0.3.0).
- **Diferencias conocidas** con el emulador Mesen2 (detalle en `docs/fase4-mappers.md` del repositorio): el
  split vertical del MMC5 solo admite el desplazamiento fino que permite el cableado, como los cartuchos de Nintendo (en la consola, Uchuu Keibitai SDF se ve bien); Kart Fighter (116) recibe en Mesen2 una
  IRQ que aquí no llega (en una NES real el juego va bien con nuestro mapper: la diferencia es del emulador); Famicom Jump II (153) se cuelga si su partida empieza a cero (también en el emulador);
  algunos efectos de pantalla partida difieren unos píxeles en la línea del corte.
- **Qué está probado en una NES real:**
  - con este OS y este 255: arranque, carpetas y páginas, RESET y kit Lava, Super Mario Bros. (0), Super Mario
    Bros. 3 (4), Akira (33), Wario Land 2 (35), Toy Story (219), los MMC5 Castlevania III, Just Breed, Uchuu Keibitai SDF, Laser
    Invasion, Bandit Kings y Aoki Ookami (con sus partidas), y Kart Fighter y Somari (116); partidas de Zelda (MMC1):
    crear, guardar con RESET y con el apagado, y la tarjeta revisada después con `fsck.fat`;
  - los mappers, con el OS de fábrica: 71 mappers entre las pruebas a mano, una tanda automática de 39 juegos
    (RBF 103-106) y películas TAS de TASVideos comparadas con Mesen2. El resto, solo en el emulador. Lista en el
    README del repositorio.

**EN**
- **PAL ROMs** (Europe): on an NTSC console they may run fast, show garbage or hang even if the mapper is fine.
  Prefer the USA or Japan versions.
- **Headers:** the menu reads iNES and NES 2.0 headers correctly (in v0.2.x our OS misread NES 2.0 headers and
  launched those ROMs with the wrong mapper; fixed in v0.3.0).
- **Known differences** from the Mesen2 emulator (details in the repository's `docs/fase4-mappers.md`): the MMC5
  vertical split only allows the fine scroll the wiring permits, like Nintendo's own boards (Uchuu Keibitai SDF looks right on the console); Kart Fighter (116) receives an IRQ in Mesen2 that does not arrive
  here (on a real NES the game works with our mapper: the difference is the emulator's); Famicom Jump II (153) hangs if its save starts zeroed (also in the emulator); some split-screen effects
  differ by a few pixels on the split line.
- **What has been tested on a real NES:**
  - with this OS and this 255: boot, folders and pages, RESET and the Lava kit, Super Mario Bros. (0), Super
    Mario Bros. 3 (4), Akira (33), Wario Land 2 (35), Toy Story (219), the MMC5 games Castlevania III, Just Breed, Uchuu Keibitai SDF,
    Laser Invasion, Bandit Kings and Aoki Ookami (with their saves), and Kart Fighter and Somari (116); Zelda (MMC1) saves:
    creating, saving with RESET and at power-off, and the card checked afterwards with `fsck.fat`;
  - the mappers, with the factory OS: 71 mappers across manual tests, an automated run of 39 games (RBF
    103-106) and TASVideos TAS movies compared with Mesen2. The rest only in the emulator. List in the
    repository README.

## Cómo informar / How to report

**ES** — Abre un *issue* en https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues con:
la consola (NES / Famicom, NTSC / PAL) y la placa del cartucho; la tarjeta (tamaño, formato y clúster); el juego
(nombre exacto de la ROM, mejor de No-Intro) y su mapper; qué pasa (arranca bien, pantalla negra o gris, gráficos
rotos, se cuelga, sonido…) y, si puedes, una foto del menú. Los informes de «funciona bien» también sirven mucho.

**EN** — Open an *issue* at https://github.com/LuiskAycardi/OpenFirmware-EverDrive-N8-ChinaVersion/issues with:
the console (NES / Famicom, NTSC / PAL) and the cartridge board; the card (size, format and cluster size); the
game (exact ROM name, preferably No-Intro) and its mapper; what happens (boots fine, black or grey screen, broken
graphics, hang, sound…) and, if you can, a photo of the menu. "It works" reports help a lot too.
