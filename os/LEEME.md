# OS propio del EverDrive N8 clon — etapa 6: menú ordenado, información del juego y último juego

> ☕ ¿Te resulta útil? Apoya el proyecto en **[Ko-fi](https://ko-fi.com/luiskaycardi)** / Find it useful? Support the
> project on **[Ko-fi](https://ko-fi.com/luiskaycardi)**.

`OS.BIN` propio (GPL-3.0-or-later): arranca desde la BIOS del cartucho, lee la microSD, recorre sus carpetas con
nombres largos, lanza los juegos con nuestros RBF y guarda las partidas con pila en `EDFC/SAVE` (ver
[docs/os-propio-viabilidad.md](../docs/os-propio-viabilidad.md) y [docs/bios-n8-clon.md](../docs/bios-n8-clon.md)).
Funciona con el `255.RBF` de fábrica y con el nuestro (`hdl/out/255.RBF`, solo el modo OS: con él no queda en la SD
ningún archivo de Krikzz; probado en la NES el 2026-11-17).

**Qué no hace**, a propósito: no toca la flash de la BIOS. En la SD solo escribe las partidas (`EDFC/SAVE`) y lo que
la FAT necesita para crearlas (ver la etapa 5); nunca borra ni cambia de tamaño un archivo. Escribe en la RAM de la
CPU, en su propia imagen (`$8000-$FFFF`), en la PRG-RAM de las partidas y en la marca de partida pendiente
(`0x10000`), en la PPU, en los regs 129 (ventana `$6000`) y 130 (banco de la CHR) del FPGA y, al arrancar, reg 9 =
01 en el CPLD (el valor que deja la BIOS).

## Compilar y probar en el PC

```bash
make -C os
```

Sale `os/build/OS.BIN`: 56 KiB (24 KiB de overlays y la imagen de 32 KiB, ver «Overlays bajo demanda»), primer byte
`SEI` y la página `$FC00` vacía. `sellar_os.py` escribe el id de compilación y `comprobar_os.py` comprueba estos
requisitos y la estructura de overlays en cada compilación, y enseña los bytes libres de cada zona. También sale `os/build/LANG.BIN`, que va en `EDFC/` de la SD junto a `OS.BIN`
(los idiomas; ver «Idiomas»).

Prueba con la BIOS real en el modelo de `tools/bios` (la BIOS no está en el repo, ver
[tools/bios/README.md](../tools/bios/README.md)):

```bash
python3 -I os/herramientas/probar_os.py --bios /ruta/bios.bin --rbf ~/SD_Pruebas/EDFC/MAPS/255.RBF --trabajo /tmp/carpeta-nueva
```

Comprueba (19 casos) que:
- la BIOS salta a `$8000` y aparece la pantalla, con el mando en vivo;
- el encendido sale como FRIO, un reset como RESET y una vuelta de juego como VUELTA DE JUEGO, con sus contadores;
- una ráfaga de resets como la del kit Lava no rompe nada;
- del CPLD solo se escribe reg 9 = 01, y no se toca la flash, la SD ni la PRG-RAM de las partidas.

## Instalar en la SD de pruebas

1. **Antes de nada, arranca una vez el OS de fábrica** después de la última partida con pila. El v13 guarda las
   partidas pendientes al arrancar, y las del v13 (`EDFC/SAVE/<rom>.nes`, 32 KiB) no son las nuestras.
2. En la SD, copia `EDFC/OS.BIN` (el v13, md5 `f5ac5490…`) como `EDFC/OS_V13.BIN`. Guarda también una copia en
   el PC.
3. Borra `EDFC/OS.BIN` y copia `os/build/OS.BIN` en su lugar. Deja el `255.RBF` de fábrica.
4. **El archivo tiene que quedar contiguo** (docs/bios-n8-clon.md §3): la BIOS lo exige y el OS también (lee de él los
   overlays: si no lo está, las opciones, los discos FDS y las partidas de EEPROM dan «SD read error: F1»). Con los
   clústeres de 32 KiB o más y la SD recién formateada lo es. Para ver el tamaño del clúster:
   ```bash
   stat -f -c %S /run/media/tester/SD_N8
   ```
   Si sale menos de 32768 y la pantalla no aparece, prueba en una SD recién formateada.

Para volver: borra `EDFC/OS.BIN` y copia `EDFC/OS_V13.BIN` como `EDFC/OS.BIN`. Nada más cambia.

## Arranque y reset (`src/arranque.s`)

La CPU entra siempre por `$8000`, en modo OS. El OS distingue tres casos con una firma (`N8OS`) en su zona de
estado, que está dentro del propio OS.BIN en la PRG-RAM: sobrevive a los resets y la BIOS la deja a cero en cada
encendido.

| Tipo | Cuándo | Cómo se reconoce |
|---|---|---|
| **FRIO (BIOS)** | encendido: la BIOS acaba de cargar el OS.BIN | no hay firma |
| **RESET** | botón RESET o kit Lava (Select ~2 s y luego Select+A) estando en el OS | hay firma y `en_juego` = 0 |
| **VUELTA DE JUEGO** | reset estando en un juego: el RBF vuelve al modo OS | hay firma y `en_juego` = 1 |

- El reset no pasa por la BIOS: la CPU usa el vector RESET que el OS deja en la RAM (`$FFFC`).
- Con el Lava llegan varios resets seguidos (cada 1,4 s mientras se mantiene Select+A), así que la entrada es
  rápida y repetible.
- En los tres casos deja igual el hardware: PPU y APU apagadas y sin interrupciones, reg 9 = 01, vectores propios,
  RAM de la CPU a cero y espera de dos VBlank.
- **Contrato con el lanzador de juegos (etapa 3):** antes de escribir el reg 131, poner `en_juego` = 1 y guardar
  en `ultimo_juego` (2 bytes) lo necesario para volver a poner el cursor sobre el juego. El arranque borra la marca.
- El mando se lee una vez por fotograma en la NMI, como el v13 (`$4017 | $4016`, bits 0 y 1).

## La pantalla

Todo en las columnas 1-30 de la nametable (30 letras por fila). La fila elegida va en rojo en las 30 columnas (no hay
cursor ▶: el rojo lo hace la FPGA con el registro 142, ver «La fuente»).

| Fila | Diagnóstico oculto (de fábrica) | Diagnóstico a la vista |
|---|---|---|
| 2 | título `OpenFirmware N8 v0.6.6.5` (versión generada desde git, ver debajo de la tabla) | igual |
| 3 | vacía | `Boot:` / `Inicio:` / `Início:` tipo del último arranque (`power-on`, `reset` o `back from game`, en el idioma activo) y, en las columnas 25-30, los contadores desde el último encendido (arranques, resets y vueltas, 2 cifras hexadecimales cada uno, seguidas) |
| 4 | carpeta actual («Root»/«Raíz»/«Raiz» o su nombre) y, a la derecha, página/páginas | igual |
| 5 | vacía (solo sale si la tarjeta falla: `SD: error nn R1=xx`) | `SD:` SDHC o SDSC, FAT16 o FAT32 y sectores por clúster (o `error nn R1=xx`; «cluster», «error» en el idioma activo) |
| 6-25 | la lista: 20 entradas por página, el nombre en las 30 columnas | igual |
| 26 | información del juego (mapper, tamaños, pila) y mensajes (por qué no se puede lanzar algo) | igual |
| 27 | ayuda: `A open  B back  ◀ ▶ page` (en inglés; o, con un error en la fila 26, la ayuda de ese error) | `Pad:` / `Mando:` / `Controle:` botones en vivo, desde la columna siguiente al rótulo: A B S(elect) T (Start) U (arriba) D (abajo) L (izquierda) R (derecha) (o la ayuda del error) |

**Versión del título:** la genera `herramientas/version.py` en cada `make` (en `build/version.inc`) desde git: la
última etiqueta `vX.Y.Z…` y el número de compilación = commits desde ella. En el commit de una etiqueta sale `0.6.6`
(lo que lleva una release); 5 commits después, `0.6.6.5`; con cambios sin confirmar, `0.6.6.5*`. Sin git, `0.0.0`.
La misma versión sale en «Acerca de». `release/make_release.py` exige que coincida con la etiqueta.

**Mensajes y ayuda (filas 26 y 27).** Un **error** sale en la fila 26 y, a la vez, una línea de ayuda en la 27 (en
lugar de la ayuda fija o del `Mando:`; mientras se ve, el mando en vivo no escribe en esa fila). Se queda hasta que el
cursor se mueve (o cambia la carpeta): entonces la fila 26 vuelve a la información del juego y la 27, a su contenido
de siempre. Un **aviso** (`Partida guardada`, `Disco FDS guardado`) no lleva ayuda y se borra solo a los 4 s (240
fotogramas), o antes si el cursor se mueve; después la fila 26 muestra la información del juego del cursor. Todo sube
por la cola del VBlank (`filas_txt`, fila 22 = la 27 de la pantalla), sin apagar la pantalla.

| Mensaje (fila 26; inglés / español / portugués) | Ayuda (fila 27; inglés / español / portugués) |
|---|---|
| Not a valid ROM / No es una ROM válida / Não é uma ROM válida | Use .nes or .fds files / Usa archivos .nes o .fds / Use arquivos .nes ou .fds |
| ROM too large / ROM demasiado grande / ROM grande demais | Max 512 KiB PRG and CHR / Máximo 512 KiB de PRG y CHR / Máx. 512 KiB de PRG e CHR |
| Missing EDFC/MAPROUT.BIN / Falta EDFC/MAPROUT.BIN / Falta EDFC/MAPROUT.BIN | Copy EDFC from the zip / Copia EDFC desde el zip / Copie EDFC do zip |
| Unsupported mapper: xx / Mapper no soportado: xx / Mapper não suportado: xx | This game can't run yet / Este juego aún no funciona / Este jogo ainda não roda |
| Missing RBF nnn / Falta el RBF nnn / Falta o RBF nnn | Copy EDFC/MAPS from the zip / Copia EDFC/MAPS desde el zip / Copie EDFC/MAPS do zip |
| RBF fragmented on the SD / RBF fragmentado en la SD / RBF fragmentado no SD | Delete it and copy it again / Bórralo y vuelve a copiarlo / Exclua e copie de novo |
| SD read error: xx / Error al leer la SD: xx / Erro ao ler o SD: xx | Reinsert the SD card / Saca la SD y vuelve a ponerla / Reinsira o cartão SD |
| FPGA failed to start / La FPGA no arranca / A FPGA não iniciou | Turn the console off and on / Apaga y enciende la consola / Desligue e ligue o console |
| Too many subfolders / Demasiadas subcarpetas / Subpastas demais | Max 8 folder levels / Máximo 8 niveles de carpetas / Máximo 8 níveis de pastas |
| Missing EDFC/SAVE folder / Falta la carpeta EDFC/SAVE / Falta a pasta EDFC/SAVE | Create it to keep saves / Créala para guardar partidas / Crie-a para salvar jogos |
| SD full: game not saved / SD llena: no se guardó / SD cheio: jogo não salvo | Free up space on the SD / Libera espacio en la SD / Libere espaço no SD |
| SD write error: xx / Error al escribir la SD: xx / Erro ao gravar no SD: xx | SD locked or damaged? / ¿SD protegida o dañada? / SD travado ou danificado? |
| Empty save in EDFC/SAVE / Partida vacía en EDFC/SAVE / Save vazio em EDFC/SAVE | Delete it or copy it again / Bórrala o cópiala de nuevo / Exclua ou copie de novo |
| Last save not stored: xx / No se guardó la anterior: xx / Save anterior falhou: xx | Check the SD and try again / Revisa la SD y prueba otra vez / Verifique o SD e tente de novo |
| Game saved / Partida guardada / Jogo salvo | (aviso, 4 s) |
| Game not saved: xx / Partida no guardada: xx / Jogo não salvo: xx | It will retry later / Se reintentará más tarde / Vai tentar de novo depois |
| Save file not found / Partida no encontrada / Save não encontrado | Starting without a save / Se empieza sin partida / Começando sem save |
| File not found / No encuentro el archivo / Arquivo não encontrado | Was the SD card changed? / ¿Has cambiado la SD? / O cartão SD foi trocado? |
| Invalid FDS image / Imagen FDS no válida / Imagem FDS inválida | Use a proper .fds image / Usa una imagen .fds correcta / Use uma imagem .fds válida |
| FDS: unsupported loader / FDS: cargador no soportado / FDS: carga não suportada | This disk can't load yet / Este disco aún no carga / Este disco ainda não carrega |
| Missing EDFC/DISKSYS.ROM / Falta EDFC/DISKSYS.ROM / Falta EDFC/DISKSYS.ROM | Put the FDS BIOS there / Copia ahí la BIOS del FDS / Coloque a BIOS do FDS lá |
| Emulator FDS BIOS / BIOS FDS de emulador / BIOS FDS de emulador | Use a real console dump / Usa un volcado de la consola / Use um dump do console real |
| Unknown FDS BIOS / BIOS FDS desconocida / BIOS FDS desconhecida | Use the original FDS BIOS / Usa la BIOS FDS original / Use a BIOS FDS original |
| FDS disk saved / Disco FDS guardado / Disco FDS salvo | (aviso, 4 s) |
| EEPROM not responding / La EEPROM no responde / A EEPROM não responde | Copy EDFC/MAPS from the zip / Copia EDFC/MAPS desde el zip / Copie EDFC/MAPS do zip |
| EEPROM lost at power-off / EEPROM perdida al apagar / EEPROM perdida ao desligar | Press RESET before power-off / Pulsa RESET antes de apagar / Aperte RESET antes de desligar |
| Missing EDFC/LANG.BIN / Falta EDFC/LANG.BIN / Falta EDFC/LANG.BIN | Copy EDFC from the zip / Copia EDFC desde el zip / Copie EDFC do zip |

(En alemán, francés, polaco y ruso: `textos.json`. `xx` = código en hexadecimal, `nnn` = número del RBF. El mensaje 27 es el de los idiomas.)

`probar_os.py` comprueba que los textos de los siete idiomas (LANG.BIN y el inglés de OS.BIN) son exactamente los de `textos.json` y caben en sus columnas.

La información de diagnóstico se enciende y se apaga en la pantalla de opciones (Select+Start, «Diagnóstico»; ver
más abajo).

**Sin parpadeo:** con la pantalla encendida, el OS solo escribe en la PPU en el VBlank (justo tras esperar la NMI): dos
filas de texto por fotograma como mucho (`subir_filas`), o las dos filas del cursor, y el mando en vivo con el
diagnóstico. Cambiar de carpeta y los mensajes no apagan la pantalla: el texto se compone en `filas_txt` y sube por esa
cola. Solo se apaga para lanzar un juego, en el arranque y en la pantalla de opciones.

**Páginas de 20:** la caché `pag_pos` sigue guardando la posición del recorrido de la carpeta cada 16 entradas (un
«bloque»); una página de 20 empieza a mitad de un bloque (`puesto = página x 20 + fila`, y `div20` para la inversa).

Los registros de la CPU y del CPLD al entrar se siguen guardando en el estado (`e_*` de `arranque.s`), pero ya no se
ven en pantalla. Las primeras etapas también mostraban la partición, la zona de datos y una medida de lectura de
32 KiB; se quitaron para dejar sitio a la lista (y el arranque es unos 0,3 s más rápido).

## Resultados en la NES (2026-11-16, con la capturadora y el Nano)

| Paso | ARRANQUE | Entradas / resets / vueltas |
|---|---|---|
| Encendido | FRIO (BIOS) | 01 / 00 / 00 |
| `mando.py reset-boton` | RESET | 02 / 01 / 00 |
| `mando.py reset-mando` (Lava, Select 2,5 s y Select+A 5 s) | RESET | 06 / 05 / 00 (4 resets seguidos) |
| `mando.py reset-boton` | RESET | 07 / 06 / 00 |

- Registros al entrar en frío: CPU `01 FF 00 FB 35`; reg 2 = `09`, reg 9 = `01`, reg 10 = `01`; regs 138-140 =
  `44` (bus abierto); `$4403` = `01`. Los 8 botones se leen bien.
- La VUELTA DE JUEGO solo está probada en el emulador: hace falta el lanzador de la etapa 3.
- El Nano cuenta los mismos resets que la pantalla: `reset-mando` devuelve `reset=4 sil=87` y RESETS sube 4. Este
  OS está 87 ms sin leer el mando en cada reset (el v13, unos 700 ms); el Nano cuenta como reset 60 ms de silencio, el punto medio
  entre un fotograma sin lectura (33 ms) y esos 87 ms.
- Historia de las pruebas del reset (Select+B no resetea, ni con el v13; el Lava usa Select y luego Select+A; cuatro
  formas de leer el mando y el bit 2 del reg 9 no cambian nada): [docs/bios-n8-clon.md](../docs/bios-n8-clon.md) §7.

## Etapa 2: lectura de la SD (`src/sd.s`, `src/fat.s`)

- **Solo lectura:** el código no tiene ninguna orden de escritura en la tarjeta.
- `sd.s`: SPI por el CPLD (reg 0 dato, reg 2 control, `$4403` bit 0 libre). Al arrancar corta con CMD12 la lectura
  múltiple que deja la BIOS y vuelve a inicializar la tarjeta (CMD0, CMD8, ACMD41, CMD58), con el reg 2 como lo
  usa la BIOS: bits 0 y 3 a cero mientras inicializa; después bit 0 (rápido) y bit 3 si es SDHC. Lee sectores con
  CMD17 y el modo ráfaga.
- `fat.s`: MBR o tarjeta sin particiones, FAT16 y FAT32, y el directorio raíz siguiendo la cadena de clústeres
  (salta nombres largos, borrados y la etiqueta). Por ahora muestra solo los nombres cortos 8.3.
- La pantalla (`src/principal.s`) muestra la tarjeta, la FAT, el número de entradas de la raíz, las 13 primeras y
  el tiempo de leer 32 KiB. Si algo falla, `SD: ERROR nn R1=xx` (01 CMD0, 02 ACMD41, 03 CMD58, 04 CMD17, 05 datos,
  06 firma del sector 0, 07 sector de arranque, 08 clúster).
- El mando no se lee hasta que termina el arranque: cada reset deja un silencio largo sin LATCH, que el Nano del
  banco cuenta como reset.

### Resultados en la NES (2026-11-16)

- Tarjeta de 4 GB: `SDHC FAT32 CLUSTER 08`, partición en `0x800`, datos en `0x4320`; raíz con 5 entradas, todas
  correctas (EDFC, PRUEBAS, IRQ65.NES y los dos Super Mario con su tamaño).
- 32 KiB en 18 fotogramas (`0012`): unos 109 KiB/s leyendo sector a sector.
- Con el bit 0 del reg 2 a 0, la lectura de datos falla: es el SPI rápido (la prueba se quitó del arranque).
- Botón RESET y ráfaga de 4 resets del Lava (algunos en mitad de la lectura): después lee la tarjeta sin errores.
- Con la NMI leyendo el mando desde el principio, el Nano veía solo 54 ms de silencio por reset y no los contaba;
  por eso ahora el mando no se lee durante el arranque. Probado en la NES: el silencio por reset pasa a 419 ms y
  el Nano cuenta igual que la pantalla (`reset-mando` con 5 s: `reset=4`, contadores 02/01 → 06/05; con 2 s:
  `reset=2`, 06/05 → 08/07). La tarjeta se lee bien después de cada reset.

## La fuente (`herramientas/fuente.py`)

Dibujada desde cero para verse bien en un CRT: trazos de 2 píxeles, formas redondeadas, mayúsculas y minúsculas.
Son **224 glifos (`$20-$FF`, 1792 bytes, un plano)** con los códigos de **Windows-1252** (`fuente.codigo(car)`): ASCII en
`$20-$7E`; en `$80-$9F` los 27 de CP-1252 (€ ‚ ƒ „ … † ‡ ˆ ‰ Š ‹ Œ Ž ‘ ’ “ ” • – — ˜ ™ š › œ ž Ÿ); en `$A0-$FF` Latin-1. En
tres huecos sin definir de CP-1252 van los del OS: ▶ `$81` (cursor), ◀ `$8D`, █ `$8F` (código del modo banco); `$7F`
está vacío y los tiles `$00-$1F` también (reservados). Las constantes de `src/os.inc` (`C_a`, `C_CURSOR`...) llevan
esos códigos.

- **Tres fuentes** (`fuente.FUENTES`), iguales en `$20-$7F`: la **normal**, la **polaca** y la **rusa**. El menú pone la del idioma. La
  polaca lleva sus 16 letras (`fuente.POLACO`) en `$90`, `$9D` y el sitio de ƒ † ‡ ˆ ‰ ˜ ¤ ¦ ¨ ¬ ¯ ¶ ¸ y del guion opcional; la rusa, А-я en
  `$C0-$FF` y Ё y ё en `$A8` y `$B8`, como Windows-1251. Las tres mitades altas están en `EDFC/LANG.BIN`, tres sectores cada una: los glifos
  `$80-$BF`, los `$C0-$FF` y la **tabla de nombres** (`fuente.tabla_nombres`, 137 bytes), con la que se leen los nombres de archivo.
- **Dónde está:** los glifos `$20-$7F` (768 bytes, `build/fuente_asc.glf`) van en la ROM del OS (siempre están, también
  para los errores de la tarjeta); los `$80-$FF` (1024 bytes, `build/fuente_alta.glf`) van como datos al final de la ranura
  de overlay 2 (EEPROM, `OVL_FUENTE = $7C00`, segmento `FUENTEOVL`). El Makefile parte `build/fuente.glf` en los dos.
- **Cómo se sube:** `subir_fuente` (`principal.s`, al arrancar, pantalla apagada) deja las dos tablas de patrones con los
  tiles `$00-$1F` y `$80-$FF` vacíos y los `$20-$7F` de la ROM; `fuente_alta` (overlay 2, tras `idioma_arranque`) sube los `$80-$FF` de su
  ranura y, en polaco o en ruso, encima los de `LANG.BIN` (`fuente_idi.inc`). Si el overlay no se puede leer, esos tiles quedan vacíos y el OS
  sigue (sin mensaje nuevo). Al cambiar de idioma, la pone el overlay de Opciones con la misma rutina.
- **Dos tablas:** la `$0000` lleva el carácter en el color 1 (plano 0) para todo el texto; la `$1000` el mismo en el color 2
  (plano 1, el rojo). `fuente.chr_completo()` devuelve las dos (512 tiles) y `probar_os.py` comprueba que la PPU las recibe
  idénticas.
- **Fila roja:** el registro 142 de la FPGA (`REG_ROJA`, solo modo OS; `$4400` = 142, `$4401` = valor) dice la fila de tiles
  del fondo (bits 4-0, 0-29; el bit 6 añade la siguiente; el bit 7 = apagado, `$FF` al arrancar y al volver al OS) en la que
  la FPGA sirve los patrones de la tabla `$1000`. El menú escribe la fila del cursor (`cursor`, `principal.s`); las opciones,
  la etiqueta y el valor (bit 6) o solo la fila del chip en la página de volumen (`opc_roja`, `roja_reg`). Ya no se
  reescriben las filas para cambiar el color y no hay XOR `$80`.

Para ver una muestra:

```bash
python3 -I os/herramientas/fuente.py /tmp/fuente.glf /tmp/fuente.png
```

## Etapa 3: lanzar un juego (`src/lanzar.s`)

En la lista, **A o Start** sobre un juego lo lanzan (las carpetas: etapa 4; con los trucos Game Genie en Sí, Start abre antes
la pantalla de trucos del juego si tiene archivo). Con Select pulsado no se
lanza nada: Select y luego Select+A es el reset del kit Lava.

1. **Cabecera iNES:** PRG (hasta 512 KiB), CHR (hasta 512 KiB), mapper y byte 6. Si hay «trainer», se salta.
2. **`EDFC/MAPROUT.BIN`:** el byte número *mapper* da el RBF (`$FF` = no hay). Con NES 2.0 el mapper es de 12 bits: los
   256-767 se buscan en el sector 1 de un MAPROUT de 1 KiB (índice mapper − 256); con uno de 512 bytes, o con un mapper
   de 768 en adelante, «Mapper no soportado: N» (en decimal).
3. **`EDFC/MAPS/NNN.RBF`:** tiene que estar contiguo en la tarjeta (se comprueba en la FAT); se pasa al FPGA con una
   lectura múltiple.
4. **Carga del FPGA**, desde la RAM de la CPU (`$0200`), porque mientras tanto no hay nada en `$8000-$FFFF`: reg 9 a 0,
   pulso de nCONFIG (reg 6), `$4402` = 5, cada byte de `$4401` a `$4403`, 512 bytes `$FF` de relojes de sobra,
   `$4402` = 3 y reg 9 de vuelta a 1. Son los pasos de la BIOS.
5. **PRG** por la ventana `$4800` (reg 128) y **CHR** por la PPU (reg 130). **Carga rápida:** la ROM se lee con una
   lectura múltiple (CMD18) por cada tramo de clústeres seguidos, y cada bloque de 512 bytes va directo del SPI a
   `$4800` o a `PPUDATA`, sin búfer. Como la cabecera iNES ocupa 16 bytes (528 con trainer), todos los cortes (bancos
   de 2 KiB de PRG, paso de PRG a CHR, bancos de 8 KiB de CHR) caen en el byte 16 de un bloque: cada bloque se copia
   en trozos de 16, 256 y 240 bytes con bucles desenrollados. Los sectores de la FAT se guardan en caché.
6. **Registros:** 132 = bancos de 16 KiB − 1; 133 = bancos de 8 KiB − 1, o `$FF` con CHR-RAM; 134 = byte 6 de la
   cabecera `& $1B`; 136 = 0. Marca `en_juego` y, desde la RAM, **reg 131 = mapper de la cabecera, sin traducir**, y
   salto al vector de reset del juego (S = `$FD`, A = X = Y = 0, `$4017` = `$FF` como el v13).

Al resetear dentro del juego (botón RESET, o el Lava mantenido), el OS arranca como «vuelta de juego» y deja el
cursor sobre el juego.

Si algo falla, lo dice en pantalla y el menú sigue: «No es una ROM iNES», «Tamaño de ROM no admitido», «Falta
EDFC/MAPROUT.BIN», «Mapper sin RBF: nn», «No encuentro el RBF nnn», «RBF fragmentado en la SD», «Error de lectura
nn», «El FPGA no se configura».

Límites: no hay partidas guardadas (un juego con pila arranca con lo que haya en la PRG-RAM).

### Resultados en la NES (2026-11-17, con la capturadora y el Nano)

- **Super Mario Bros.** (mapper 0, 40 KiB): se lanza con A, juega con el 100.RBF; carga en 1,7 s.
- **Super Mario Bros. 3** (mapper 4/MMC3, 384 KiB): título y menú correctos; carga en unos 9,5 s (unos 40 KiB/s).
- **Carga rápida** (2026-11-17, de pulsar A a ver el juego, medido con la capturadora): SMB3 en **3,8 s** (antes
  9,5 s) y SMB en **1,5 s** (antes 1,7 s). Descontando lo fijo (RBF y arranque, ~1,2 s), unos 145 KiB/s.
- **Botón RESET dentro de un juego:** vuelve al menú como «vuelta de juego», con el cursor sobre el juego.
- **Reset por el mando (Lava) en el menú:** 4 resets, los mismos en el Nano y en la pantalla.
- A sobre una carpeta: «Carpetas: en otra etapa» (hasta la etapa 4).
- Una vez se vio SMB3 con los gráficos revueltos tras un reset; lo más probable es un reset corto del Lava dentro
  del juego (el juego vuelve a arrancar sin pasar por el menú, igual que con el v13). No se ha reproducido.
- Al enchufar el Nano con la consola encendida, la consola quedó colgada y el botón RESET no la recuperó: hubo que
  apagar. Probablemente los pulsos de la línea de datos lanzaron algo a medias.

## Etapa 4: carpetas y nombres largos (`src/principal.s`, `src/fat.s`)

**Mando:** arriba y abajo mueven el cursor (al pasar del borde, a la página siguiente o anterior, dando la vuelta; ver «Etapa 6»);
derecha e izquierda cambian de página; **A o Start** abren la entrada: una carpeta se recorre y un juego se lanza;
**B** vuelve a la carpeta de arriba con el cursor donde estaba. Con Select pulsado no se hace nada (Select y luego
Select+A es el reset del kit Lava).

**Nombres:**
- El nombre largo (LFN) si lo hay y es válido: sus trozos se juntan en `dir_siguiente` y valen si la suma de
  comprobación coincide con la del nombre 8.3 que los sigue. Se guardan los primeros 64 caracteres.
- Los caracteres UCS-2 pasan a la fuente que hay puesta (`ucs_a_fuente`, con `cp_tabla`). Con la normal: `U+0020-U+007E` y `U+00A0-U+00FF` son el mismo
  byte; `U+007F-U+009F`, «?»; los 27 de CP-1252 de `$80-$9F` (€ … “ ” ™...) por su tabla; lo demás, «?». Con la polaca
  se leen también sus letras, y los signos cuyo sitio ocupan son «?»; con la rusa, el cirílico (U+0410-U+044F, Ё y ё), y las letras latinas con
  acento salen sin él. Los nombres 8.3 con
  bytes `>= $7F` (página OEM) salen como «?».
- Sin nombre largo, el 8.3, con las minúsculas que marca Windows en el byte 12 (`zelda.nes`).
- Con su extensión (`.nes`, `.fds` y cualquier otra: el nombre tal cual está en la tarjeta); las carpetas acaban en «/»; si no cabe en 30 columnas, «…» al final (29 letras y «…»).
- **Nombre largo que se desplaza:** con el cursor quieto sobre una entrada cuyo nombre (con extensión, y «/» si es
  carpeta) pasa de 30 letras, la fila roja se desplaza para verse entero: 1 s quieto con el principio, una letra cada
  8 fotogramas hasta ver el final, 1,5 s quieto y vuelta al principio (la fila tal como está, con su «…»), y vuelta a
  empezar mientras el cursor siga ahí. Lo arma `mostrar_info` (`esc_preparar`: a los 12 fotogramas quieto relee la
  entrada para la información del juego, y de ahí sale el nombre entero, hasta 64 letras, que se copia a `esc_buf`;
  en una carpeta también se relee la entrada, que antes no hacía falta) y lo pinta `esc_pinta` en el bucle, por la
  cola del VBlank: una sola fila de 30 letras, solo en un fotograma sin filas pendientes ni cambio del cursor y antes
  de `cursor`. No hay lecturas de la tarjeta por paso. Mover el cursor, cambiar de página (`leer_pagina`) o abrir las
  opciones lo para, y la fila vieja se repinta desde `filas_txt` como siempre; las filas 26 y 27 (mensajes, ayudas)
  no se tocan. Al volver de las opciones no se reanuda hasta que el cursor se mueva.
- No se listan «.», «..», lo oculto ni lo que empieza por punto (como los `._juego.nes` que deja macOS).

**Cómo:** al entrar en una carpeta, el OS la recorre una vez con la pantalla apagada: cuenta las entradas y guarda
dónde empieza cada página (12 bytes por página: sector, clúster, sectores que quedan, entrada y estado; `dir_guardar`
de `fat.s`). Cambiar de página es volver a esa posición (`dir_restaurar`) y leer 16 entradas, con la pantalla
encendida: el texto se prepara en la RAM y se sube a la PPU a dos filas por fotograma. Caben 255 páginas (4080
entradas por carpeta) y 8 carpetas de profundidad («Demasiadas carpetas»).

**Memoria:** la caché de páginas, el texto de la lista y la ruta (clúster, página y fila del cursor y nombre de cada
carpeta) están en el segmento `GRANDE` (`$E500-$FB3F`), dentro de la imagen del OS en la PRG-RAM: la BIOS lo deja a
cero al encender y sobrevive a los resets y a la vuelta de un juego. Por eso, al volver de un juego con RESET, el menú
abre su carpeta con el cursor sobre él; un reset estando en el menú se queda en la carpeta.

**Pruebas** (`herramientas/probar_os.py`): raíz de 62 entradas en 4 páginas (FAT16 y FAT32) con izquierda y derecha
dando la vuelta; entrar en EDFC y volver con B; una carpeta con 40 juegos de nombre largo con acentos (3 páginas,
cambio de página por el borde), una carpeta vacía, un archivo borrado con nombre largo, un `._` de macOS, un archivo
oculto, un nombre cortado, un 8.3 en minúsculas, otros acentos; lanzar un juego MMC3 a dos carpetas de profundidad y
volver a él con RESET; volver a la raíz con B.

### Resultados en la NES (2026-11-17, con la capturadora y el Nano, SD de pruebas de 4 GB)

- Raíz y `PRUEBAS` (26 entradas, 2 páginas): nombres largos, «/» en las carpetas, «…» en los que no caben; Derecha
  pasa a la página 2/2.
- Entrar en `PRUEBAS/5 Fase 3a` y lanzar Akira (mapper 33): arranca. **RESET** vuelve a `5 Fase 3a` («vuelta de
  juego») con el cursor sobre Akira; **B** sube a `PRUEBAS` con el cursor sobre `5 Fase 3a`, y otro B a la raíz con
  el cursor sobre `PRUEBAS`.
- `PRUEBAS/14 RBF 105` (45 entradas, 3 páginas): Arriba en la primera fila lleva a la 3/3 con el cursor en la última.
- **Reset por el mando (Lava) dentro de una carpeta:** 4 resets en el Nano y en la pantalla (`Ent/res/vue: 06 04
  01`); el menú se queda en la carpeta.
- **Toy Story (mapper 219)** se quedaba en negro: su cabecera es NES 2.0 (byte 7 = `$D8`) con datos en los bytes
  12 y 15 (región y mando), y el lanzador la tomaba por una cabecera antigua con basura y usaba solo el nibble bajo:
  mapper 11. Corregido (ver «Cabecera» abajo): Toy Story y Wario Land 2 (35) arrancan. De las 255 ROMs de la
  colección de pruebas, 93 tienen esa cabecera y salían con el mapper equivocado.

**Cabecera** (`lanzar.s`, paso 1), según la regla de nesdev.org: si los bits 3-2 del byte 7 valen `10` es NES 2.0 y
el nibble alto del byte 7 vale siempre; el byte 8 (bits 8-11 del mapper y submapper) se guarda entero y va al reg 141
del FPGA antes del 131 (siempre, 0 incluido; en iNES vale 0); si el 9 pide más tamaño: «Tamaño de ROM no admitido»). Si valen `00` y los bytes 12-15 son cero, iNES: también vale. En
otro caso (como «DiskDude!»), solo el nibble bajo del byte 6.

## Etapa 5: partidas con pila (`src/partida.s`, escritura en `src/sd.s` y `src/fat.s`)

**Formato:** `EDFC/SAVE/<nombre de la ROM sin extensión>.srm`, con el contenido de la PRG-RAM desde `0x00000` tal
cual. Es lo mismo que el `.sav` de un emulador (Mesen, FCEUX…): se puede copiar en los dos sentidos cambiando la
extensión. Tamaño de una partida nueva: 8 KiB; 32 KiB con el MMC5 (mapper 5); con una cabecera NES 2.0 que declara
PRG-NVRAM, ese tamaño (entre 8 y 64 KiB). Una partida que ya existe se lee y se escribe con su tamaño (si mide menos
de 8 KiB, el resto de los 8 KiB queda a `$FF`). Las partidas nuevas empiezan llenas de `$FF` (Famicom Jump II se
cuelga con la RAM a cero).

**Nombre:** con nombre largo, la partida lleva el mismo nombre largo con `.srm` (y un 8.3 inventado: 8 cifras
hexadecimales de un resumen del nombre). Sin nombre largo, `ZELDA.NES` da `ZELDA.SRM`. La búsqueda no distingue
mayúsculas de ASCII. Varias ROMs con el mismo nombre en carpetas distintas comparten la partida, como en el v13.

**Cuándo:**
1. **Al lanzar** un juego con pila (bit 1 del byte 6): se busca la partida y, si no está, se crea; se copia a la
   PRG-RAM por la ventana `$6000` (reg 129), y justo antes de saltar al juego se deja la **marca de partida
   pendiente** en la PRG-RAM `0x10000` (banco 8): firma `N8SV`, sector e índice de la entrada del archivo, primer
   clúster, tamaño y una suma de comprobación.
2. **Al arrancar el OS** (vuelta de un juego con RESET, reset, o encendido), si la marca vale, se comprueba que la
   entrada sigue siendo ese archivo (clúster y tamaño), se vuelca la PRG-RAM encima y se borra la marca: «Partida
   guardada». Si la RAM tiene pila, la marca sobrevive al apagado y la partida se guarda en el siguiente encendido.
3. **Antes de lanzar cualquier juego** se repite el paso 2: si una partida no se pudo guardar, no se lanza nada
   («Sin guardar la anterior: nn»), porque el juego nuevo podría pisar la PRG-RAM.

La marca está fuera de los 64 KiB de las partidas (todos los mappers ponen su RAM ahí, casi todos en el banco 0),
fuera de lo que carga la BIOS (la imagen de nuestro OS.BIN ocupa `0x18000-0x1FFFF` y su cola de overlays `0x14000-0x17FFF`; el v13, `0x12000-0x1FFFF`) y ningún mapper
la ve.

**Escritura segura:**
- `sd.s` escribe sectores sueltos (CMD24): 512 bytes seguidos por `$4401` sin esperar, como la BIOS, la respuesta
  de datos y la espera de «ocupada» (hasta ~1,5 s).
- Una partida que ya existe solo se sobrescribe, sector a sector siguiendo su cadena de clústeres: la FAT no cambia.
- Para crear una (o la carpeta `EDFC/SAVE`, si falta: la SD de la v0.4.0-beta no la trae), el orden es: huecos en la
  carpeta (si no caben, se le añade un clúster puesto a cero antes de enlazarlo), clústeres libres seguidos
  (desde la pista de la FSInfo), los datos, la cadena en **todas las copias de la FAT**, la FSInfo («libres:
  desconocido», pista = el siguiente) y, al final, las entradas (nombre largo y 8.3). Un corte a mitad deja como
  mucho clústeres perdidos, nunca una entrada que apunte a basura.
- Fecha fija (1-1-2026): el cartucho no tiene reloj.

**Mensajes** (fila 25): «Partida guardada», «Partida no guardada: nn» (la marca se queda para otro intento),
«Partida no encontrada» (la marca no coincide con ningún archivo: se borra sin escribir), «SD llena: no cabe la
partida», «Error al escribir la SD nn» (`0B`: la tarjeta rechaza el bloque, por ejemplo protegida contra
escritura), «Partida vacía en EDFC/SAVE» (un `.srm` de 0 bytes) y «Sin guardar la anterior: nn».

**Límites:** no hay copia de seguridad del `.srm` anterior; la RAM interna de 128 bytes del Namco 163 (la del
sonido, dentro del FPGA) no se guarda: ningún juego de la colección guarda ahí, todos usan la PRG-RAM, que sí se
guarda (igual que la del 153, Famicom Jump II); las partidas del v13 (`EDFC/SAVE/<rom>.nes`) no se leen. Las EEPROM
serie del Bandai sí se guardan desde el 2026-11-24 (abajo).

**Pruebas** (`herramientas/probar_os.py`, con fsck.fat y mtools sobre la imagen después de cada paso): crear la
partida a `$FF`, marca en el banco 8, guardar al volver con RESET, cargarla al lanzar otra vez sin escribir nada,
apagado dentro del juego con la RAM con pila (se guarda al encender) y sin pila (no escribe), marca con la suma mal
o que no coincide, partida copiada del PC con otras mayúsculas, NES 2.0 de 32 KiB (4 bancos), ROM 8.3, `EDFC/SAVE`
sin sitio (el nombre largo queda partido entre dos clústeres), sin `EDFC/SAVE`, FAT16, SDSC, tarjeta llena y
tarjeta que rechaza las escrituras.

### EEPROM serie del Bandai (`src/eeprom.s`, 2026-11-24)

Algunos juegos de Bandai no guardan en una PRG-RAM sino en una **EEPROM serie** que el N8 lleva dentro del FPGA
(`hdl/rtl/eeprom_24c0x.v`, en el 100.RBF): la 24C01 de 128 bytes del **159** (Dragon Ball Z: Kyoushuu! Saiya Jin,
SD Gundam Gaiden, Magical Taruruuto-kun), la 24C02 de 256 bytes del **16** con pila (Dragon Ball Z II/III/Gaiden,
SD Gundam Gaiden 2/3, Rokudenashi Blues) y las del **157** (Datach: la 24C02 de la base, que llevan todos sus juegos,
y en Battle Rush, el único con pila, otra 24C01 en el cartucho). El 16 sin pila es la placa FCG-1/2, sin EEPROM.

- **Formato:** `EDFC/SAVE/<nombre>.srm` con los bytes de la EEPROM tal cual: 128 (159), 256 (16 y 157) o 384 (Battle
  Rush: los 256 de la base y después los 128 del cartucho). Es el contenido que guarda Mesen2 (comprobado en su
  código) en `<rom>.eeprom128` / `<rom>.eeprom256`: basta con cambiar el nombre (Battle Rush va en los dos archivos:
  se separa con `head -c 256` / `tail -c 128` y se une con `cat`). Una partida nueva empieza a `$FF`, como una EEPROM borrada. Un `.srm` de 8 KiB que
  hubiera dejado una versión anterior vale también: se usan y se guardan sus primeros bytes.
- **Cómo:** en el modo OS el mapper está en reset y la memoria de las EEPROM se ve en una ventana de la FPGA
  (`$5400-$54FF` la principal, `$5500-$557F` la del cartucho del Datach, `$5580-$55FF` = `$A5`). Al lanzar, la
  partida se lee a un sector del banco 8 de la PRG-RAM (`$6E00`, no a los bancos 0-7), y con el RBF del juego ya
  cargado se copia a la ventana y se relee (si no coincide: «La EEPROM no responde» y no se lanza). La marca de
  partida pendiente lleva el bit 4 del byte del índice. Al volver con **RESET** el RBF sigue en el FPGA y su memoria
  intacta: el OS la recoge de la ventana al banco 8 (bit 5 de la marca: recogida) y la escribe en el `.srm`.
- **Save states:** el estado lleva la EEPROM entera (`docs/save-states-diseno.md`, «Fase 5b»). La partida se copia a la ventana
  antes de preparar los save states, que dejan su overlay en el banco 8.
- **Apagar:** la EEPROM está dentro del FPGA, que se recarga al encender. **Hay que salir del juego con RESET antes de
  apagar**; al lanzar estos juegos el OS lo recuerda 1,5 s en la fila de mensajes («Pulsa RESET antes de apagar»).
  Si se apaga dentro del juego, al encender sale «EEPROM perdida al apagar» (la partida de esa sesión se pierde; el
  `.srm` se queda como estaba). Si se recogió pero no se pudo escribir (tarjeta protegida), la copia del banco 8 tiene
  pila y se guarda en el encendido siguiente.
- El código va en su propio overlay (`EEPOVL`, overlay 2: ver «Overlays bajo demanda»): la ROM del OS está casi llena.
- **Pruebas** (`herramientas/probar_os.py`; el modelo de `tools/bios/maquina.py` tiene la ventana en el 100.RBF):
  crear, pasar a la EEPROM, recoger y guardar al volver, volver a cargar los cuatro tamaños (159, 16, 157 y 157 con
  pila), el 16 sin pila, un `.srm` antiguo de 8 KiB, apagado sin RESET, recogida con la tarjeta protegida y guardado al
  encender, y un RBF sin la ventana.
- **En la Famicom (2026-11-25, N8 de Famicom, kit Lava, capturadora):** SD Gundam Gaiden (159), Battle Rush (157 con
  pila) y Dragon Ball Z II (16) se lanzan con el aviso, así que la ventana se escribe y se relee bien desde el modo OS
  (lo que conduce la FPGA en `$5400` llega a la CPU con el CPLD en modo OS). Al volver con el Lava: «Vuelta de juego»
  y «Partida guardada». En la SD, los `.srm` miden 128, 256 y 384 bytes; el de Battle Rush lleva la 24C02 de la base
  tal como la dejó el juego (la vio vacía y la inicializó: «BA» y ceros en los 256 bytes) y la 24C01 del cartucho a
  `$FF`; los otros dos no escribieron en la EEPROM en esos segundos (en Mesen2 tampoco). Antes de la prueba, con el
  menú quieto, la Famicom se colgó una vez (pantalla de basura y la copia del OS en la RAM dañada; hubo que apagar);
  no se repitió en el resto de la sesión ni se sabe la causa.
- **En la NES (2026-11-25, N8 de NES con pila, botón RESET por D2):** Battle Rush se lanza (la ventana también pasa
  por los transceptores del N8 de NES), RESET → «Vuelta de juego» y «Partida guardada»; lanzado otra vez y apagada
  la consola dentro del juego, al encender: «Frío (BIOS)» y «EEPROM perdida al apagar». El caso «recogida pero sin
  escribir y guardada al encender» solo está probado en el simulador.

### Resultados en la NES (2026-11-18, con la capturadora y el Nano, SD de 4 GB con clúster de 32 KiB)

- La SD venía de la v0.4.0-beta, **sin `EDFC/SAVE`**: el OS creó la carpeta y la partida al lanzar Zelda (MMC1), que
  arrancó con las tres ranuras vacías (partida nueva a `$FF`).
- Registrar «ABC» y pulsar **RESET**: «vuelta de juego», cursor sobre Zelda y **«Partida guardada»**.
- Volver a lanzarlo, registrar «DEF» (solo en la RAM) y **apagar la NES 10 s sin RESET**: al encender, «frío (BIOS)»
  y **«Partida guardada»**; Zelda muestra ABC y DEF. **La PRG-RAM del clon tiene pila**: la marca del banco 8
  sobrevive al apagado, así que apagar dentro del juego tampoco pierde la partida.
- **Apagado largo (30 minutos):** registrar «GHI» (solo en la RAM) y apagar a las 13:00; al encender a las 13:32,
  «frío (BIOS)» y «Partida guardada», y Zelda muestra ABC, DEF y GHI. Antes ya había aguantado unos 10 minutos
  (apagado con Zelda en marcha para sacar la SD). La pila se confirma: no hace falta guardar solo con RESET.
- **Reset del kit Lava** (Select 2,5 s + Select+A 5 s) dentro de Zelda: vuelve como «vuelta de juego» (mismo camino
  que el botón RESET, que guarda); los resets siguientes, ya en el menú, borran el mensaje de la fila 25.
- La SD en el PC: `EDFC/SAVE/Legend of Zelda, The (USA).srm` (8192 bytes, con ABC y DEF) y `fsck.fat -n` sin
  errores (solo «Free cluster summary uninitialized», que es lo que deja el OS a propósito). El dispositivo se lee
  sin sudo con UDisks (`org.freedesktop.UDisks2.Block.OpenForBackup`).

## Etapa 6: menú ordenado, información del juego y último juego (`src/orden.s`, `src/principal.s`)

**Mando** (cambió el 2026-11-18 y otra vez el 2026-12-09, a petición del usuario): desde el 18-11 **arriba y abajo se quedaban en la página**; desde el 09-12
**abajo en la última fila pasa a la página siguiente con el cursor en la primera fila y arriba en la primera fila, a la anterior
con el cursor en su última fila** (`abajo`/`arriba` de `principal.s`: llaman a `pag_mas`/`pag_menos`; con `fila_c` = 19 antes de `leer_pagina`,
que la deja en la última si la página tiene menos filas, así que nunca se lee una página con el cursor fuera de rango). Dan la vuelta como derecha e izquierda; con una sola
página, abajo en la última fila va a la primera y arriba en la primera, a la última (sin leer nada). Vale también mantenido (se repite cada 4 fotogramas: cada
cambio de página lee la tarjeta) y deja el desplazamiento del nombre largo, la fila roja y la información como en cualquier cambio de página (`leer_pagina`). Derecha e izquierda
cambian de página solas. Mantener una
dirección la repite (a los 20 fotogramas, cada 4);
**Select+Derecha** salta a la primera entrada con otra inicial (desde la última, al principio) y **Select+Izquierda**
al principio de la inicial actual o, si ya está ahí, al de la anterior. No choca con el reset del kit Lava (Select y
luego Select+A).

**Fila seleccionada en rojo:** el ▶ y el texto de la entrada del cursor van en rojo (`$16`). Los atributos de color
de la NES van por bloques de 16x16 píxeles (dos filas de texto), así que no sirven para una sola fila: la fuente lleva
una segunda copia dibujada en el color 2 de la paleta (solo el plano 1) en los tiles libres, el carácter c en rojo es
el tile c XOR $80 (`herramientas/fuente.py`, que ahora genera los 256 tiles del patrón 0). Al moverse el cursor, la
fila de antes se reescribe en normal y la nueva en rojo (58 bytes, en un VBlank sin otras filas pendientes); después
de leer una página, la fila del cursor se vuelve a poner en rojo.

**Orden alfabético:** carpetas primero; sin distinguir mayúsculas; los acentos cuentan como la letra sin acento y la
ñ va entre la n y la o; un nombre que es el principio de otro va antes («Final Fantasy» < «Final Fantasy II»). Se
compara el nombre largo sin `.nes` ni `.fds` (la lista los enseña, pero el orden no los cuenta), hasta 31 caracteres; los números van en orden natural («Juego 2» antes que «Juego 10»; los ceros de la izquierda no cuentan); con claves iguales manda el orden de la FAT.
- Al recorrer la carpeta, cada entrada deja su **clave** (32 bytes) en la PRG-RAM de las partidas, bancos 0-7, y la
  **posición del recorrido** antes de ella (12 bytes) en los bancos 9-11. Esa RAM está libre en el menú: la partida
  del último juego se guarda al arrancar y la del siguiente se vuelve a cargar desde la SD al lanzarlo (si el
  lanzamiento falla, la carpeta se vuelve a recorrer para rehacer las claves).
- El índice (2 bytes por entrada) va en la imagen del OS (`$D580-$E4FF`) y se ordena con *heapsort*. Cada fila se lee
  directamente desde su posición guardada: una o dos lecturas de la SD.
- Sin orden (orden de la FAT, como antes): si queda una partida sin guardar en la RAM o la carpeta tiene más de
  **1984** entradas.

**Información del juego** (fila 25): con el cursor quieto 12 fotogramas se lee la cabecera del archivo (la misma
rutina que el lanzador, `leer_cabecera`): «Mapper 4  256K+128K  pila» (PRG + CHR, o `+RAM` con CHR-RAM). Si no se
puede lanzar, el mismo texto que daría el lanzador («No es una ROM iNES»…). En una carpeta, nada. Al mover el
cursor la fila se vacía enseguida (no queda la del juego anterior). Un error se queda hasta
que se mueve el cursor; un aviso («Partida guardada», «Disco FDS guardado») se borra solo a los 4 s.

**Último juego:** al lanzar, la ruta (carpetas y cursor de cada una) y el número del juego en su carpeta se guardan
en el banco 8 (PRG-RAM con pila, en `$6040`, con firma `N8UL` y suma). Al encender, el menú abre esa carpeta con el
cursor sobre el juego, si su primera entrada sigue siendo «.» (si no, la raíz). Al volver de un juego, el cursor se
pone por el número de la entrada en la FAT, no por la página y la fila, así que cae sobre el juego aunque cambie el
orden. Son dos ajustes independientes de las opciones: «Último juego al encender» (bit 1 de `N8OP` +6) y «Último juego
tras RESET» (bit 6): con el segundo en No, la vuelta de un juego abre la raíz con el cursor arriba (como el encendido
con el primero en No); la partida se guarda igual. Un reset estando en el menú no cambia.

**Pruebas** (`herramientas/probar_os.py`, 184 casos en total; el modelo lee los tiles rojos como texto y
`Maquina.rojas()` dice qué filas van en rojo): orden con carpetas, acentos, ñ y nombres que empiezan
igual, en dos páginas; información de un MMC1 con pila, CHR-RAM, un MMC3 grande, un archivo que no es ROM y una
carpeta; repetición; saltos por letra en los dos sentidos y dando la vuelta; último juego al encender con la RAM con
pila y sin ella; orden de la FAT con una partida sin guardar. Las pruebas anteriores buscan las entradas por su
nombre en la pantalla, sin depender del orden.

### Resultados en la NES (2026-11-18, con la capturadora y el Nano)

- Raíz, `PRUEBAS` (26 entradas) y `PRUEBAS/14 RBF 105` (45 entradas con nombres largos, 3 páginas) ordenadas; el
  orden es de texto («10 Repetir» antes que «2 UxROM»).
- **Cambio de página: unos 0,3 s** (a los 0,2 s seguía la página anterior; a los 0,5 s, la nueva entera).
- Información: «Mapper 35  512K+256K  pila» (Wario Land 2), «Mapper 176  512K+256K  pila», «Mapper 209
  128K+256K», «Mapper 219  128K+128K».
- Abajo mantenido 1,2 s: 12 filas y cambio de página. Select+Derecha de «176…» a «209…»; Select+Izquierda desde la
  página 3 al primer «2…» de la página 2.
- Lanzar Tiny Toon Adventures 6 (211), apagar y encender: el menú abre `14 RBF 105`, página 2/3, con el cursor sobre
  el juego.
- Visto en la consola y corregido después (probado en el banco): la fila de información seguía mostrando el juego
  anterior hasta que el cursor se quedaba quieto; ahora se vacía al moverlo.

- **Fila en rojo y páginas solo con derecha/izquierda** (2026-11-18, segunda prueba): al encender vuelve a Tiny Toon
  con su fila y el ▶ en rojo; abajo mantenido 1,5 s se para en la última fila de la página 2/3 (en rojo, la de antes
  en blanco); derecha pasa a la 3/3 con el cursor en la última entrada (página más corta); Select+izquierda vuelve al
  primer «2…» de la página 2.

## Etapa 7: modo banco (`src/banco.s`)

Para las pruebas automáticas en la consola (`tools/consola/`, `prueba.py --modo-banco`): el PC deja de navegar por
el menú leyendo la pantalla.

- **`EDFC/BANCO.TXT`**: una ruta por línea desde la raíz de la SD (`PRUEBAS/1 MMC1/Metroid (USA).nes`), en UTF-8,
  con los nombres largos tal cual (sin distinguir mayúsculas de ASCII) o los 8.3. Las líneas vacías y las que
  empiezan por `#` no cuentan; fin de línea LF o CR LF. La escribe `prueba.py preparar-banco`.
- Si existe, **al arrancar el OS no enseña el menú sino la pantalla de banco**: «Modo banco 12/154», la ruta (hasta 3
  filas), el mapper y los tamaños (o «No encuentro el archivo») y, en las filas 16 y 17, **el número de la entrada
  (desde 0) en bloques**: bloque de marca, 16 bits del más alto al más bajo y bloque de marca; la fila 17 es el
  complemento. El PC lo lee en la captura sin OCR (`tools/consola/banco.py`).
- Mando: **Start** lanza la entrada; **derecha / izquierda**, la siguiente o la anterior (dando la vuelta por «Lista
  terminada»); **B** sale al menú normal hasta el siguiente encendido. Con Select pulsado no hace nada (kit Lava).
- El número se guarda en la PRG-RAM con pila (banco 8, `$6200`: firma `N8BK`, clúster y tamaño de BANCO.TXT, entrada
  y suma). Al lanzar se guarda ya el de la siguiente: tras el juego, el botón RESET (o el kit Lava) vuelve a la
  pantalla con la siguiente. Si BANCO.TXT cambia (otro clúster o tamaño), se empieza por la primera. Si un
  lanzamiento falla, la pantalla vuelve con la siguiente y el motivo en la fila 25.
- **Directiva `!ram=XX`** (una línea que empieza por `!`, no cuenta como entrada; el título dice «RAM=XX»): antes
  de cada lanzamiento, la PRG-RAM de las partidas (`0x00000-0x0FFFF`) se pone a `$XX` y los juegos con pila **no
  cargan ni guardan su partida** (ni se crea el `.srm` ni se deja la marca de pendiente). Así arrancan igual que en
  Mesen2 (`!ram=00`, su `RamPowerOnState` «AllZeros») y las pruebas no tocan las partidas de verdad. La escribe
  `preparar-banco` (`--con-partidas` la quita). Sin ella, el modo banco usa las partidas como el menú: en la primera
  tanda real, Zelda (con la partida de las pruebas de la etapa 5) salió «basura» y Dragon Warrior IV «parecido».
- La lista se lee entera cada vez (es pequeña) y la ruta se busca carpeta por carpeta con el mismo nombre largo que
  usa el menú (así las partidas y la información salen igual que lanzando desde el menú).
- No hay informe en la SD ni `AUTO.TXT` (§4 del estudio de viabilidad): el PC lleva el registro de cada prueba y ve
  el número en pantalla; un solo juego es una lista de una línea.

**Pruebas** (`herramientas/probar_os.py`): entrada 1 sin la línea vacía ni el comentario; código; lanzar; RESET a la
siguiente con nombre largo y ñ en UTF-8 y carpetas; archivo que falta; Start sobre él (no lanza, avanza y dice por
qué); «Lista terminada»; dar la vuelta con derecha e izquierda; 8.3 en minúsculas; puesto tras apagar con la RAM con
pila y sin ella; B al menú, que se mantiene tras un reset; otra BANCO.TXT vuelve a la primera.

### Resultados en la NES (2026-11-18, `prueba.py ejecutar --modo-banco`, capturadora y Nano)

- Pantalla de banco en la consola: «Modo banco 3/7», la ruta en dos filas, «Mapper 1  512K+RAM  pila» y el código,
  que `banco.py` lee bien en la captura real (bloques ~203 de luminancia, huecos 0).
- Tanda de `PRUEBAS/1 MMC1` (6 juegos, 900 fotogramas cada uno, unos 20 s por juego, sin navegar por el menú):
  Castlevania II, Final Fantasy, Mega Man 2 y Metroid **ok**; Dragon Warrior IV **parecido** y Zelda **basura**:
  los dos tienen pila y cargan su partida de la SD (Zelda, la de las pruebas de la etapa 5), y Mesen2 arranca sin
  ella. Una tanda de 3 antes: 3 ok, y el PC volvió solo de la entrada 3 a la 1 con izquierda.
- **Con `!ram=00`** (misma tanda): **5 ok y 1 parecido**. Dragon Warrior IV pasa a ok; Zelda, de basura a parecido:
  solo difiere la primera escena (fotograma 120: en la consola ya está el título y en Mesen2 aún negro); las otras 4,
  iguales. Probablemente la RAM interna de la consola (la de la CPU, que no se controla) arranca distinta de los
  ceros de Mesen2 y Zelda tarda otro poco en arrancar. La partida de Zelda de la SD no se tocó.
- Tras cada juego, el botón RESET por D2 vuelve a la pantalla de banco con la siguiente en unos 2 s.
- La primera tanda se paró tras el primer juego: después del RESET no llegó imagen y el reset del kit Lava no vio
  LATCH (la consola, colgada o sin vídeo); hubo que apagar. No se repitió en tres tandas más (12 resets).

Pendiente: CRC del juego.

## Etapa F: discos del Famicom Disk System (`src/fds.s`), primera parte: reconocerlos

Reconocimiento (diseño en [docs/fds-diseno.md](../docs/fds-diseno.md)):

- En el menú, los `.fds` salen con su extensión, como los `.nes`. Con el cursor quieto, la fila 25 dice
  `Disco FDS  2 caras  ABC r0` (caras, código del juego y revisión del bloque 1; sin código si no son letras o cifras,
  como en los discos sin licencia), `Imagen FDS no válida` (el tamaño no es un múltiplo de 65 500 bytes, más la
  cabecera fwNES si la lleva, o falta el bloque 1) o `Disco FDS con carga propia`.
- «Carga propia» son los 17 discos de la colección que leen el disco sin la BIOS (herramientas de copia y cargadores de
  Hacker International, ver [docs/fds-compatibilidad.md](../docs/fds-compatibilidad.md)). Se reconocen por el CRC32
  de sus primeros 496 bytes (`src/fds_tablas.inc`, que genera `tools/fds/analizar.py --inc`).
- Al lanzar un disco que vale, el OS busca la BIOS del usuario en **`EDFC/DISKSYS.ROM`** (8 KiB, no se distribuye) y
  la reconoce por su CRC32: Rev 1, Rev 0 y Twin Famicom valen; las de emulador (GameCube, 3DS, Game & Watch) llevan
  trampas que cuelgan una consola real. Mensajes: `Falta EDFC/DISKSYS.ROM`, `BIOS FDS de emulador`,
  `BIOS FDS desconocida`. La suma de la BIOS tarda ~1 s (CRC32 de
  4 en 4 bits: en la ROM del OS no cabe la tabla de 1 KiB).
- Para hacer sitio, la ROM del OS crece a `$8000-$D3FF`; TRABAJO pasa a `$D400-$E3FF` y GRANDE a `$E400-$FAFF`
  (y después, para el volumen por chip y el nombre que se desplaza, a `$8000-$D4BF`, `$D4C0-$E4BF` y `$E4C0-$FAFF`; y por último, para recordar el cursor tras un RESET, la repetición de las flechas y las extensiones en la lista, a `$8000-$D4FF`, `$D500-$E4FF` y `$E500-$FB3F`, con ESTADO en `$FB40`).

Banco: `probar_os.py` prueba los nombres, la información y los mensajes con discos y BIOS sintéticos (datos propios
con 4 bytes ajustados para dar el CRC32 que hace falta: ningún byte de Nintendo).

## Etapa F4: lanzar un disco FDS y guardarlo al volver (`src/fds_ovl.s`)

Con una BIOS buena, A sobre un `.fds` lo lanza con el **`254.RBF`** (`MAPROUT.BIN[254] = 254`):

1. Antes de nada se guarda lo pendiente: la partida del juego anterior y su disco FDS (si no se puede, «Sin guardar
   la anterior: nn» y no se lanza nada).
2. La BIOS de `EDFC/DISKSYS.ROM` se copia a la SRAM PRG (`0x7E000`) y se reconoce a la vez por su CRC32 (con una
   tabla de 256 entradas que se hace en el banco 8: antes se sumaba de 4 en 4 bits y se leía dos veces, ~1 s).
3. Se carga el `254.RBF` en el FPGA, como cualquier RBF.
4. **SRAM PRG** (por la ventana `$4800`, reg 128): el bloque del parche (`src/fds_parche.s`, incluido en el OS) en
   `0x7D000` y el número de caras en `0x7DFFF`; los enganches de la tabla del parche en la BIOS; la cara *k* del disco
   en *k* × 64 KiB (sin la cabecera fwNES). Las caras se leen **por tramos de clústeres seguidos** (una lectura
   múltiple por tramo) y cada byte va del SPI a la ventana, sin búfer; los bucles de copia y de búsqueda van en
   trozos de hasta 255 bytes con Y de 256 − n a 0 (sin `CPY`). En el simulador, Nicol (2 caras) pasa de 3,45 a 1,88
   millones de instrucciones.
5. **Lecturas de `$4030`/`$4032`/`$4033`:** en los archivos de programa de cada cara (también los ocultos), cada
   lectura absoluta pasa a `$422E`/`$4230`/`$4231` (byte bajo − 2, byte alto + 2: la suma no cambia), igual que
   `tools/fds/fds.py` (`cambiar_cara`). En el N8 de NES las lecturas de `$4000-$41FF` no llegan a la CPU; las de
   `$42xx` sí. Cada cambio se apunta (cara y posición; hasta 255) para deshacerlo al guardar.
6. **Marca N8FD** en el banco 8 de la PRG-RAM (`$6180`): sector e índice de la entrada del `.fds`, primer clúster,
   tamaño, caras, cabecera, cambios y suma. Registros: 132 = `$1F`, 133 = `$FF` (CHR-RAM), 134 = 0, 136 = 0; salto
   al vector de reset de la BIOS.

**Cambio de cara a mano:** mantener **B + Select** unos 0,75 s (45 fotogramas) pasa a la cara siguiente (dando la
vuelta) y saca el disco 77 fotogramas, como al darle la vuelta en la consola. Hace falta en los 14 discos de la
colección con el mismo ID en varias caras (casi todos de Hacker International, con el ID a cero): el cambio
automático no sabe cuál quiere el juego y se queda con la que está puesta (`buscar_cara` empieza a buscar por ella).
La cuenta la lleva la FPGA (`hdl/rtl/mapper_fds.v`), que ve la combinación de dos maneras: espiando las lecturas del
mando 1 en `$4016` (los juegos que leen el mando ellos mismos: 166 de 396) y por el aviso del parche desde el final de
ReadPads de la BIOS (`$EA09`; los que usan las rutinas de mandos de la BIOS: 181). Las dos suman en el mismo
contador, así que una pulsación da una sola vuelta. No choca con el reset del kit Lava (Select ~2,5 s y luego
Select + A): con B + Select nunca entra la A.

**Medido en la NES (2026-11-24, disco de prueba `tools/fds/prueba_boton`):** con ReadPads de la BIOS, B + Select
cuenta de 1 en 1 hasta `2D` y la cara pasa de 0 a 1; otra pulsación, de 1 a 0; al soltar, la cuenta vuelve a 0. Leyendo
`$4016` el propio programa, la cuenta no se mueve: **en el N8 de NES la FPGA no ve el dato del mando** (el
transceptor no lo deja pasar en `$40xx`), así que en la NES el botón solo vale para los juegos que leen el mando con
la BIOS (los 14 discos con el ID repetido lo hacen, salvo Air Fortress y Card Checker, que lo leen también ellos).
El espía queda para el N8 de Famicom (sin transceptores, sin medir). Carga: Nicol (2 caras) enseña la pantalla de
Nintendo a los 4,1 s de pulsar Start (antes, ~7 s).

**Al volver con RESET**, si la marca vale, el OS comprueba que la entrada sigue siendo ese archivo (clúster y
tamaño) y que la SRAM sigue teniendo el disco (cada cara empieza por `*NINTENDO-HVC*`); deshace el cambio donde
sigue (si el juego reescribió ese archivo, lo suyo se queda: `fds.py`, `deshacer_cara`), compara cada sector del
`.fds` con la SRAM y **escribe solo los que cambiaron**: «Disco FDS guardado». Si la entrada o el disco ya no son
los de la marca, la borra sin escribir («Partida no encontrada»); si falla la tarjeta, la marca se queda («Partida
no guardada: nn») y se reintenta en el siguiente arranque o lanzamiento.

**Apagar sin RESET pierde lo que el juego escribió en el disco:** la SRAM PRG no tiene pila. Al encender, la marca
se borra sin tocar la SD.

**Dónde vive el código:** no cabe en la ROM del OS. Es el overlay 0 (`FDSOVL`, ver «Overlays bajo demanda»): se lee del
OS.BIN de la tarjeta al banco 8 de la PRG-RAM, en `$7000-$7FFF`, justo antes de cada uso, y corre desde ahí con el banco 8
en la ventana `$6000`. Banco 8: `$6000` N8SV, `$6040` último juego, `$6120` N8OP (opciones), `$6180` N8FD, `$6200` N8BK,
`$6300` lista de cambios, `$6600` búfer de un sector, `$6800` variables de los overlays (compartidas), `$6E00` búfer de la
EEPROM y `$7000` el overlay en uso.

Banco: `probar_os.py` lanza un disco sintético de 2 caras con cabecera fwNES (lecturas de `$403x` en un PRG, a
caballo entre bancos de la ventana, en un CHR, que no se toca, y en un PRG oculto) y comprueba la SRAM entera frente
a `fds.montar_sram`, los registros, la marca, que la SD solo se lee; luego cambia bytes como lo haría el juego, vuelve
con RESET y compara el `.fds` guardado con `fds.deshacer_cara` (solo se escriben los sectores que cambian) y, al
final, que encender con la marca la borra sin escribir.

## Opciones (`src/opciones.s`)

En la lista, **Select+Start** abre la pantalla de opciones (filas 3-27; al salir, la lista vuelve igual que estaba,
con el cursor en su sitio). Tiene doce opciones; **▲ ▼** eligen una (dan la vuelta) y **◀ ▶** la cambian (en las de dos valores, cualquiera de las dos pasa al otro;
mantenida no va y viene). La elegida va
en rojo en su etiqueta **y** en su valor (flechas incluidas); las demás, en blanco. Las cinco primeras tienen valor:
etiquetas en las filas 5, 8, 11, 14 y 16 y valores (desde la columna 3) en la fila de debajo (6, 9, 12, 15 y 17), con una
fila en blanco entre las cuatro primeras; **Ocultar carpeta EDFC**, **Trucos Game Genie** y **RESET reinicia el juego** llevan la etiqueta (columna 1)
y el valor «◀ No ▶» (columna 23) en la misma fila (18, 19 y 20); las cuatro últimas son **páginas** (sin valor), una por fila, en las
filas 21-24 (pegadas a la descripción, en la 25). El valor va como «◀ valor ▶» (las
flechas pegadas al valor, un espacio a cada lado) y el resto de la fila, en blanco hasta la columna 30. Las filas 24-25
son la **descripción de la opción elegida** (cambia al moverse): Volumen, sus dos líneas («Un volumen por chip» y «Pulsa A
para ver»); Diagnóstico y los dos Último juego, una; Controles y Acerca de, «Pulsa A para ver»; Idioma y Colores,
ninguna. Las filas 26-27 son la ayuda:

- **«Language / Idioma»** (igual en todos los idiomas): **English**, **Español**, **Português**, **Deutsch**, **Français**, **Polski** o **Русский** (dan la vuelta; de
  fábrica, English). Ver «Idiomas».
- **«Diagnostics» / «Diagnóstico»:** **Sí** o **No** (de fábrica, No). Con Sí, el menú enseña el
  arranque, los contadores, la tarjeta y el mando en vivo (tabla de «La pantalla»).
- **«Colors» / «Colores» / «Cores»:** **Classic**, **Blue**, **Green** o **Amber** (y sus nombres en español y portugués;
  dan la vuelta). Se ve al momento (vista previa): al cambiarlo se escriben en la paleta de la PPU sus tres colores
  (fondo, texto, elegido) justo tras la NMI; al arrancar `paleta` sube el tema guardado. Tabla `temas` en
  `principal.s`: clásico `$0F $30 $16`, azul `$01 $30 $28`, verde `$0F $2A $30`, ámbar `$0F $27 $30`.
- **«Last game at power-on» / «Último juego al encender»:** **Sí** (de fábrica) o **No**. Con No, el arranque en frío
  abre la raíz con el cursor arriba; el último juego se sigue guardando. (Antes, «Recordar último juego»; el mismo bit.)
- **«Last game after RESET» / «Último juego tras RESET»:** **Sí** (de fábrica) o **No**. Con No, al volver de un juego
  con RESET el menú abre la **raíz** con el cursor arriba en vez de la carpeta del juego; la partida se guarda igual.
  Es independiente del anterior (los cuatro casos valen). Un reset estando en el menú no cambia.
- **«Game Genie cheats» / «Trucos Game Genie» / «Truques Game Genie»:** **Sí** o **No** (de fábrica, **No**: bit 7 de `N8OP` +6 a 0). Con Sí,
  Start sobre un juego con archivo en `EDFC/GG` abre su pantalla de trucos y los trucos activados se aplican al lanzar (ver «Trucos Game Genie»). Su nota
  (fila 25): «Start en un juego los abre».
- **«Save states»** (igual en todos los idiomas; fila 21): una **página**, sin valor en Opciones (**A** o **▶** la abren, **B** o **Start** vuelven;
  hasta la beta 5 el Sí/No estaba en Opciones y la gente no llegaba a la página). Sus cinco filas (5, 7, 9, 11 y 13; ▲ ▼ dan la vuelta):
  - **Save states: Activado / Desactivado** (de fábrica, **desactivado**). `N8OP` `+17` (0 o 1) y `+18` = `+17` + `$A5`.
    Activado, al lanzar un juego de un mapper admitido `gg.s` encadena `ss.s` (ver [docs/save-states-diseno.md](../docs/save-states-diseno.md)).
  - **Guardar**, **Cargar** y **Menú**: su combinación de botones (`+19..+21`, `+22` = suma + `$A5`).
  - **Mensaje: Activado / Desactivado** (de fábrica, activado): el aviso «Guardado en la ranura N» o «Cargada la ranura N» en el juego (~0,7 s).
    Desactivado, no sale ni con las teclas ni desde el menú; los errores, «Nada en la ranura N» y los de «solo en memoria» salen siempre. `+25` = 1
    sin mensajes y `+26` = `+25` + `$A5` (si no cuadra, con mensajes).
- **«Hide EDFC folder» / «Ocultar carpeta EDFC» / «Ocultar pasta EDFC»** (issue 39; fila 18, el valor en la misma fila, columna 23):
  **Sí** o **No** (de fábrica, **No**). Con Sí, la carpeta `EDFC` de la raíz no sale en la lista del menú (`ent_sig`, `principal.s`); una
  `EDFC` dentro de otra carpeta sí. No toca la tarjeta: en el PC se ve igual, y el OS la sigue usando. Va en el bit 1 de `+15`. Al
  cambiarla se vuelve a recorrer la carpeta y, si es la raíz, el cursor queda en la primera entrada.
- **«RESET restarts game» / «RESET reinicia juego» / «RESET reinicia jogo»** (v1.2.1; fila 20, el valor en la misma fila,
  columna 23): **Sí** o **No** (de fábrica, **No**). Se guarda en el bit 0 de `N8OP` `+15` con `+16` = `+15` + `$A5` (un
  `N8OP` de antes, sin la suma, deja No) y va en `opc_rst`. El lanzador escribe en el **reg 136** (CART_CFG) ese valor
  (con un NSF, siempre 0: su pantalla dice «RESET: al menú»). Con 1, la FPGA (`n8_os_iface.v`) solo vuelve al menú con
  RESET mantenido **3 s** o con el tercero de **tres resets seguidos** (menos de 2 s entre ellos: la ráfaga del kit Lava
  al mantener Select+A; para la ráfaga solo cuentan las paradas de M2 de 20 ms o más, porque el botón rebota y un toque daba
  varias paradas de microsegundos que se contaban como tres resets); un RESET corto reinicia el juego como el cartucho original. Su nota: «Mantén RESET 3 s: al
  menú». Su etiqueta y su nota no están en `textos.json` (el bloque de idioma llega a 127 textos) sino en el overlay de
  opciones (`prop_lo/hi`, textos `$F0`-`$F1`, `txt_x`). Los textos «Pulsa RESET antes de apagar» (a26) y la línea de
  RESET de Controles (c7) dicen ahora «Mantén RESET…»: valen con la opción y sin ella.
- **«Expansion audio volume» / «Volumen expansión de audio» / «Volume do áudio extra»:** una **página** (A o ▶ la abren;
  B o Start vuelven a las opciones con «Volumen» elegido). Título (el de la opción), seis filas (7, 9, ... 17), una por
  chip: el nombre fijo (**FDS**, **VRC6**, **VRC7**, **5B**, **N163**, **MMC5**, sin traducir) desde la columna 2, el
  paso «◀ -2 ▶» (de **−4 a +4**; **0** = el calibrado de ese chip) en la columna 8 y la barra de 9 en la 16; el chip
  elegido va **entero en rojo**. **▲ ▼** eligen el chip (dan la vuelta), **◀ ▶** cambian su paso (mantenidos, se
  repiten; topes en −4 y +4). Filas 21-22: «0 = volumen calibrado» y «Se oye en Famicom o NES mod»; 26-27: la ayuda de
  las opciones. Se entra con la pantalla apagada; después solo se repinta una fila por fotograma.
- **«Controls» / «Controles»:** **A** o **▶** abren una página con los botones del menú (lista, Select+◀▶,
  Select+Start) y de los juegos (RESET, el kit Lava, B+Select del FDS); **B**, **A** o **Start** vuelven a las opciones.
- **«About» / «Acerca de» / «Sobre»:** **A** o **▶** abren una página con la versión (la misma del título), el
  desarrollador, la licencia, el repositorio y Ko-fi; se cierra igual que Controles.

**B** o **Start** vuelven a la lista (desde «Volumen», a las opciones). No choca con el reset del kit Lava (Select y
luego Select+A).

**VBlank:** con la pantalla encendida solo se repinta lo que cambia, no la pantalla entera: el valor que se toca (en rojo) o, al cambiar de opción, la etiqueta y el valor de la de antes, los de la nueva y cada línea de la
descripción (una línea, la 25; v1.2.1), cada cosa en su fotograma (lo pulsado entretanto se lee después); las páginas enteras (entrar en las opciones, cambiar de
idioma, abrir y cerrar Controles, Acerca de o Volumen) se pintan con la pantalla apagada. La página de volumen es el mismo
bucle que las opciones con otros índices: las filas de los chips son las opciones 10-15 (`opc_sel`), con su fila en lugar
de etiqueta y valor (`vol_fila`).

- Se guarda al salir en el banco 8 (`$6120`: `N8OP`; `+4` paso del FDS 0-8 y `+5` suma `$5A` + paso; **opciones** en `+6`
  (bit 0 = diagnóstico, bit 1 = 1 para no abrir el último juego al encender, bits 2-3 = tema de colores, **bits 4-5 =
  idioma** para un OS de antes: 0 inglés, 1 español, 2 portugués; el que vale es `+23`, ver «Idiomas»; **bit 6 = 1 para no volver al juego tras
  RESET**, **bit 7 = 1 con los trucos Game Genie activados**, de fábrica 0) y `+7` suma de las opciones + `$A5`; **`+8..+13` los pasos (0-8) de FDS, VRC6, VRC7, 5B, N163 y MMC5** y
  `+14` = `$5A` + su suma; **`+15` RESET reinicia el juego (bit 0) y ocultar EDFC (bit 1)** y `+16` = `+15` + `$A5`). `+4`/`+5` se siguen escribiendo (con el paso del FDS) para que un OS de la v1.0.0 los lea.
  `opc_cargar` (`principal.s`) lo lee en cada arranque, antes del modo banco: sin firma o con la suma de `+4` mal, el
  calibrado (4) en los seis y las opciones de fábrica (diagnóstico oculto, último juego sí en los dos, colores clásicos,
  **inglés**); con la suma de `+14` mal (un `N8OP` de la v1.0.0, un solo paso) o algún paso mayor que 8, los seis
  toman el paso de `+4`; con un `N8OP` de antes de las opciones (la suma de las opciones no cuadra) el volumen sigue
  valiendo y las opciones quedan de fábrica.
- El lanzador escribe en el **reg 137** del FPGA, tras los 132-136, el paso del **chip de sonido del mapper del
  juego** (`lanzar.s`, tabla `vol_mapper`: 254 FDS, 24 y 26 VRC6, 85 VRC7, 69 5B, 19 N163, 5 MMC5); un mapper sin
  chip lleva 4 (el calibrado). Vale en todos los juegos, también los FDS y los del modo banco. Solo cambia algo en
  los RBF con sonido y solo se oye en la Famicom. El HDL y las ganancias de cada chip:
  [docs/sonido-volumen.md](../docs/sonido-volumen.md).
- Si la tarjeta o la FAT fallan, la fila de la SD (`SD: error nn R1=xx`) sale aunque el diagnóstico esté oculto: si
  no, no se sabría por qué la lista está vacía.
- **Dónde vive el código:** la pantalla no cabe en la ROM: va en el segmento FDSOVL, detrás del código del FDS, en el
  banco 8 (`$7000`-`$7FFF`) (las listas de textos y tablas, en la RODATA de la ROM). Con las opciones nuevas el overlay
  se llenó: `opc_idioma`, `opc_aviso` y `opc_color` están en la ROM (segmento `CODE` de `opciones.s`; corren con el
  overlay puesto), y la ROM creció hasta `$D4BF` (ver abajo). En la ROM también quedan `opc_cargar`, el salto,
  `pintar_fijos` (las filas 3, 5 y 27 según el diagnóstico) y la escritura del reg 137.
- **Presupuesto de memoria (con el volumen por chip y el nombre que se desplaza):** ROM del OS (`$8000-$D4FF`): véase el mapa de `make`; GRANDE (`$E500-$FB3F`): 5
  libres. La ROM ganó 192 bytes a costa de GRANDE (que sobraba): TRABAJO, el hueco que ocupaba el código del FDS en el
  archivo y GRANDE se movieron 192 bytes más arriba (`n8os.cfg`, `idioma.s: TRAB`). (Con los overlays bajo demanda, esa zona del
  archivo va a ceros y cada overlay tiene su ranura de 4 KiB: `make` enseña los bytes libres de cada una.)

## Cursor tras un RESET y repetición de las flechas

- Un RESET **en el menú** (TIPO_RESET, por ejemplo los resets seguidos del kit Lava) conserva la carpeta, la página y la fila del
  cursor: `principal.s` las guarda cada fotograma en `ult_pagina` / `ult_fila` (ESTADO) y `leer_pagina` las deja dentro de la
  carpeta si ya no caben (otra tarjeta). La vuelta de un juego (TIPO_VUELTA) sigue poniendo el cursor sobre el juego, o en la raíz arriba con
  «Último juego tras RESET: No»; los resets que lleguen después en el menú conservan ese sitio.
- Mantener una dirección repite a los 20 fotogramas y luego cada 4. `repetir` cuenta llamadas, y el OS no llama mientras lee la SD (cambio de
  página, información del juego): para que soltar y volver a pulsar en ese tiempo cuente como pulsación nueva, la NMI hace `dir_min = dir_min AND botones`
  en cada lectura del mando y `repetir` lo mira (y lo pone a `$FF`): si la dirección que se repetía se soltó, es una pulsación nueva.

## Idiomas (`src/idioma.s`, `herramientas/textos.py`, `textos.json`)

El menú tiene siete idiomas (`os.inc: IDIOMAS`), en este orden: 0 **inglés** (de fábrica), 1 **español**, 2 **portugués de
Brasil**, 3 **alemán**, 4 **francés**, 5 **polaco** y 6 **ruso**. Se elige en la primera opción de Select+Start y se guarda en `N8OP`:
`+23` = el idioma y `+24` = su suma con `+7`. Los bits 4-5 de las opciones siguen llevando los tres primeros (los demás, 0) para que un OS
de antes los entienda; y si ese OS cambia las opciones, `+7` cambia, `+24` deja de cuadrar y vuelven a valer los bits 4-5.

- **Una sola fuente:** `os/textos.json` (id, sección, dónde sale, columnas máximas, sufijo que añade el código y el
  texto en `en`, `es`, `pt`, `de`, `fr`, `pl` y `ru`). `herramientas/textos.py` (lo llama el `Makefile`) comprueba que cada texto cabe y que
  cada carácter existe en la fuente de su idioma, y genera `build/textos_ids.inc` (las constantes `T_*`), `build/idioma_en.bin` y
  `build/LANG.BIN`. Los textos que no se traducen (título, versión, nombre del autor, direcciones, `Mapper`, `RAM`,
  `SD:`, `FAT16/32`, `R1=`) siguen en el código; el modo banco sigue en español (sus mensajes de error, no).
- **Bloque de idioma:** una tabla de punteros (un desplazamiento de 16 bits desde el principio del bloque, 2 bytes por
  texto) y las cadenas de 0 terminado con los códigos de la fuente. Es independiente de la dirección: el código pide un
  texto con `ldx #T_RAIZ` y `txt_src` (o `txt_ptr`), que suman la dirección de la ranura. El mensaje *n* es `T_M0 + 2n` y
  su ayuda `T_A0 + 2n` (los avisos 15 y 24 no tienen: salen vacíos).
- **La ranura** es un hueco de `IDIOMA_TAM` bytes (2592 con los textos de hoy) en la imagen de `OS.BIN` (segmento
  `IDIOMA`, detrás de la RODATA). El OS corre en la PRG-RAM, así que se puede reescribir. En `OS.BIN` lleva el bloque
  **inglés**: la SD no hace falta para el inglés de fábrica.
- **`EDFC/LANG.BIN`:** un sector de cabecera (`N8LG`, formato 3, 7 idiomas, huella de la lista de ids, tamaño del bloque,
  sectores por bloque y la suma de 16 bits de cada bloque) y los siete bloques, cada uno
  de `IDIOMA_SEC` sectores (6). El bloque *i* empieza en el sector 1 + *i* x `IDIOMA_SEC`. Detrás (`LG_*` en `textos_ids.inc`), un sector por idioma de cada
  clase: `LG_SS` los textos de los save states, `LG_OPC` los de Opciones que van aparte y el nombre del idioma, `LG_GG` los de los trucos y
  `LG_GLI` los glifos altos que usan los de los save states (para los juegos con 512 KiB de CHR-ROM); y al final, `LG_FTE`, las tres fuentes.
  En total, 80 sectores (40960 bytes). Todo se lee con `lang_sector` (`idioma.s`).
- **Los textos de los overlays** (la pantalla de trucos, «RESET reinicia el juego», «Save states» y su página, el menú dentro del juego): en
  `OS.BIN` va solo el inglés, en un hueco de tamaño fijo, y al abrir la pantalla (o al lanzar) se copian encima los del idioma. Si no se pueden
  leer, salen en inglés. Los generan `herramientas/ovl_textos.py` y `ss_textos.py`.
- **Carga (`idioma_cargar`):** abre `EDFC/LANG.BIN`, comprueba la cabecera (firma, formato, huella de ids y tamaño del
  bloque: un `LANG.BIN` de otra versión del OS se rechaza), lee el bloque a la zona de trabajo (`TRABAJO`, `$D580`),
  comprueba la suma y solo entonces lo copia a la ranura. `idioma_cargado` (zona de estado, a cero al encender) dice qué
  hay en la ranura: 0-6 o `$FF` mientras se copia, así que un reset a mitad de la copia se arregla en el arranque
  siguiente.
- **Al arrancar** (`idioma_arranque`, con la FAT montada y antes de pintar nada traducible): si el idioma guardado no es
  el de la ranura, lo carga. En un reset o al volver de un juego la ranura ya lo tiene y **no se lee la SD**. Si no se
  puede (falta `LANG.BIN`, es de otra versión, la suma no cuadra o la SD falla) queda el idioma de la ranura (inglés al
  encender), el idioma guardado pasa a ser ese y sale el mensaje 27 en la fila 26 (`Missing EDFC/LANG.BIN`) con su ayuda
  (`Copy EDFC from the zip`); cualquier error de la partida pendiente tiene prioridad sobre él.
- **Cambiar de idioma en las opciones:** ◀ ▶ (solo una pulsación nueva: mantenerlo no recarga) cargan el siguiente o el
  anterior; **volver a inglés también lee `LANG.BIN`** (el bloque inglés está también ahí; así OS.BIN no necesita una
  segunda copia del inglés, que no cabría). La pantalla de opciones se repinta entera, con la pantalla apagada. Si no
  se puede cargar, el valor no cambia y las filas 25 y 26 dicen el mensaje 27 y su ayuda. La lectura de `LANG.BIN` usa
  la zona de trabajo, que también guarda el índice del orden alfabético: al salir de las opciones tras haber cambiado de
  idioma, `releer_lista` (`principal.s`) vuelve a recorrer la carpeta (en el idioma nuevo salen la cabecera «Root»/«Raíz»/
  «Raiz» y «(empty folder)»/…), con el cursor donde estaba.
- **Fuente:** `ã õ â ê ô ç à Â` tienen sus códigos de Windows-1252 (`os.inc`: `C_at` ... `C_AC`). Los nombres de archivo con
  letras Latin-1 salen con ellas (las demás, según la fuente: ver «La fuente») y se ordenan como la letra sin acento (`orden.s`: `sin_acento`, `$C0-$FF`; ñ entre n y o). Con la fuente polaca, sus
  letras se ordenan también como la de base (Ł con la L); con la rusa, el cirílico va detrás de la Z, sin distinguir mayúsculas y con la Ё junto a la Е.
- **Presupuesto (con los textos de hoy):** ROM del OS (`$8000-$D4FF`): véase el mapa de `make`; overlays: ver «Overlays bajo demanda»;
  GRANDE (`$E500-$FB3F`): 3 libres; ranura: 2592 bytes (2 sin usar en el bloque más largo; la tabla de punteros llega a
  127 textos y hay 121 más los vacíos).

**Pruebas** (`probar_os.py`): las imágenes de SD llevan `EDFC/LANG.BIN`; las pruebas antiguas corren en español (el
idioma va en `N8OP` como el diagnóstico) con los textos de `textos.json`. Nuevas: inglés de fábrica (pantalla principal,
opciones, Controles, Acerca de, un error con su ayuda, información de un juego y de un disco FDS) y lo mismo en los
otros seis idiomas; recorrer los siete y volver desde las opciones (repintado, N8OP +6 bits 4-5, que sobrevive a un reset
sin releer `LANG.BIN` y la carpeta de 62 entradas sigue paginando bien); arranque en frío con ES/PT guardado; ranura
sucia; `N8OP` +23 y +24 (idioma 3 y 5, fuera de rango y con la suma mal); sin `LANG.BIN`, de otra versión, de otro formato, con la suma mal o truncado: inglés y el mensaje 27; los
glifos en la CHR; las tres fuentes en la PPU, con archivos en polaco y en ruso (nombres, orden, lanzar uno) al arrancar, al cambiar de idioma y tras un reset; que el generador rechaza un texto largo y un carácter que no está en la fuente; y que
todo cae dentro del VBlank.

Banco: `probar_os.py` prueba las opciones (nueve, con Volumen como página) con el idioma (la primera opción) en rojo; la página
de volumen (los seis chips, ▲ ▼, ▶ hasta +4 con tope, ◀ mantenido hasta −4, B vuelve a las opciones con Volumen elegido y B
otra vez a la lista, que guarda los seis pasos con su suma, y la SD solo se lee); el reg 137 de un juego de cada chip
(VRC6 con el mapper 24 y el 26, VRC7, 5B, N163, MMC5), de uno sin chip (4) y de un disco FDS, al encender con la RAM con
pila, con la suma de `+4` mal (todo calibrado), con la de `+14` mal (los seis toman `+4`: un `N8OP` de la v1.0.0) y con la RAM a
cero; los dos «Último juego» (bits 1 y 6, independientes: la vuelta de un juego abre la raíz o su carpeta según el bit 6);
el nombre largo que se desplaza (pausa de 1 s, una letra cada 8 fotogramas, 1,5 s con el final a la vista, vuelta y
repetición; un nombre de 30 letras, uno corto y una carpeta; una carpeta de nombre largo acaba en «/»; mover el cursor,
cambiar de página y abrir las opciones lo paran; sin lecturas de la SD por paso, solo en el VBlank y dentro del presupuesto);
y el bloque «interfaz»: diagnóstico
oculto de fábrica (y el error de la SD a la vista aun así), N8OP viejo o con la suma de las opciones mal, la opción
que lo enseña y sobrevive a un reset, 20 filas por página con los bloques de 16 de la caché (saltos por letra incluidos),
nombres de 30 letras, y que cambiar de carpeta o de página no apaga la pantalla y toda escritura a la PPU cae en el
VBlank (estimando ciclos).

### Resultados en la NES (2026-11-24, capturadora y Nano)

Select+Start abre «Opciones» desde la lista; ▶ tres veces da +3, ◀ mantenido baja hasta −4 y se queda, ▶ dos veces
da −2; B vuelve a la lista igual que estaba. El −2 sigue ahí tras un RESET (y Super Mario Bros. se lanza con él) y
**tras apagar y encender** la consola (PRG-RAM con pila). Se dejó en 0. Que el volumen cambie de verdad solo se puede
oír en la Famicom (pendiente, con la calibración). (Estos resultados son de la pantalla de opciones anterior, con una
sola opción; la nueva y el resto de la interfaz de texto de no se han probado todavía en la consola.)

## Reset del kit Lava al volver de un disco FDS (corregido el 2026-11-24)

**Síntoma (Famicom, dos de dos veces):** el reset del kit Lava desde un disco FDS se repetía unas 20 veces y acababa
en «SD: error 01 R1=82» (o `R1=00`); con otro reset, pantalla negra hasta apagar. **Causa:** el Lava solo ve el mando
cuando el programa lo lee. Al volver del disco, `fds_pendiente` compara el disco entero con la SD durante segundos
sin leer el mando (la NMI no lo leía mientras el OS arrancaba), así que el Lava seguía «viendo» Select+A pulsados y
reseteaba cada 1,4 s; cada reset cortaba la lectura de la SD a medias y volvía a empezar la comparación. La SD no
llegó a escribirse (el disco y la FAT, intactos).

**Arreglo:**
- La NMI lee el mando también mientras el OS arranca, pasados los 6 primeros fotogramas (~100 ms): el Nano sigue
  viendo el silencio del reset (su umbral es de 60 ms) y el Lava ve los botones sueltos.
- `sd_iniciar`, tras el CMD12, vacía la tarjeta (hasta ver 16 `$FF` seguidos) antes del CMD0, por si un reset dejó
  un bloque o una grabación a medias; y en ACMD41 se rinde tras 16 órdenes sin respuesta (antes, 4096 intentos con
  el SPI lento tardaban decenas de segundos: parecía un cuelgue).

**En la Famicom:** tres veces seguidas, disco FDS → reset del Lava → modo banco con la SD bien, y cada vez 1 vuelta +
3 resets, los mismos 4 que cuenta el Nano. Banco: `probar_os.py` (F4) comprueba que tras el reset no hay LATCH del
mando en las 6 primeras NMI y que sí lo hay mientras se compara el disco con la pantalla apagada (`tools/bios`
registra ahora los LATCH en `Maquina.latches`).

**Nota:** el N8 de Famicom de estas pruebas tiene la **pila agotada**. No influye en los resets (la consola sigue
encendida y la PRG-RAM se conserva), pero al apagar pierde lo que guarda el banco 8: volumen, posición del modo banco,
marca del disco FDS y partidas. El OS valida firma y suma, así que arranca con los valores por defecto.

## Trucos Game Genie (`src/gg.s`, overlay 3)

**Opción «Trucos Game Genie» (Sí / No) en las Opciones, de fábrica No** (bit 7 de `N8OP` +6; un `N8OP` viejo o recién hecho lo deja a 0 = No). Con No no
se lee el overlay al lanzar, no se aplica nada, no hay aviso, y Start lanza como A (sin pantalla de trucos). Con Sí:

- **Start** sobre un `.nes` con `EDFC/GG/<nombre de la ROM sin extensión>.txt` abre la **pantalla de trucos** de ese juego
  (`gg_pantalla`, entrada 1 del overlay; `abrir_start` en `principal.s` prepara `dir_ent` y `pt_*` con `partida_nombre`, como
  al lanzar). Sin archivo, con otra cosa que un `.nes`, una carpeta, el overlay ilegible, o con Select pulsado (que no
  llega aquí: con Select solo valen Select+Start y Select+◀▶), Start lanza como siempre. Un archivo sin ningún truco
  abre la pantalla con «El archivo no tiene trucos» (Start lanza, B vuelve).
- **A** sobre el juego lo lanza directo; antes, si hay archivo y algún truco activado, un **aviso de ~2 s** (o hasta pulsar
  A, B o Start) en las filas 26 y 27: «Trucos activos: N» y, si los hay, «No válidos: K» (`gg_aviso`, entrada 2). **No puede
  decir «aplicados / no encontrados»**: eso solo se sabe con la PRG ya copiada, y para entonces el FPGA tiene el RBF del juego
  y ya no sirve la fuente del OS (la copia de la CHR pisó sus bancos), así que no se puede escribir texto en pantalla. Ese
  resultado lo guarda `N8GG` y lo enseña la pantalla de trucos al volver al menú. **El aviso sigue a la vista mientras carga el
  juego** (v1.2.1): `gg_aviso` devuelve acarreo = 0 si lo ha enseñado y `abrir_sel` entra en `lanzar_vista` con PPUMASK
  encendido (`l_vista`). `lanzar.s` solo apaga la pantalla mientras se configura el FPGA (la PPU no tiene CHR), la vuelve a
  encender con `REG_CHR` = 0 (la fuente sigue en los bancos 0-2 de la CHR) mientras copia la PRG, y la apaga del todo al
  llegar el primer trozo de CHR (`tramo_chr` se hace entonces, no al principio: escribe en la PPU) o en `@copiado`, para que el
  juego empiece con ella apagada; también en un fallo y antes del aviso de la EEPROM.
- **La pantalla** (filas 3-27 como las opciones; con la pantalla apagada se pinta mientras se lee el archivo, sin guardar
  los nombres): título «Trucos: <juego>» (fila 4), una fila por truco desde la 6 (como mucho 16: 6-21) «[x] nombre   resultado»
  (nombre cortado a 15 letras con «…»; resultado a la derecha, 10 letras: `aplicado`, `no hallado`, `no válido` en el idioma
  del menú; sin resultado, el nombre ocupa también esa columna: 26 letras), en una línea no válida el nombre es lo que sigue a
  su primer `#` (si no lo tiene, la línea tal cual), la elegida en rojo (`REG_ROJA`), ayuda en las filas 26-27. **▲ ▼** eligen (dan la vuelta; se repiten),
  **A** activa o desactiva (`[x]` / `[ ]`; los no válidos llevan `[-]` y A no hace nada), **Start** lanza (la pantalla vuelve a
  quien llama, `lanzar_sel`), **B** vuelve al menú (no vuelve: repinta como al salir de las opciones y salta a `reencender`).
  Al cambiar una casilla se escribe en la PPU solo ese tile, justo tras la NMI, y después se guarda (N8GT).
- Los textos de la pantalla (9 por idioma) **no están en `textos.json`**: el bloque de idioma llega al límite de 127 textos
  (se indexa con X) y la ROM no tiene sitio; el overlay lleva los ingleses (`ovl_textos.py`) y `gg_idioma` copia encima los del idioma
  del menú, de `EDFC/LANG.BIN`. Solo la opción y su nota (`o_gg`, `o_ggn`) y la línea de Controles (`c11`) están en el JSON.

**El archivo** (hasta 2 KiB; LF o CR LF; la última línea puede no llevar salto). Cada línea, sin distinguir mayúsculas y con
espacios o tabuladores delante, es **un truco** si lleva códigos separados por espacios, tabs, `+` o `,`
(`SXIOPO+SZXLVK`, `GOSSIP, ZEXPYGLA`: las listas de trucos llaman «de 10 letras» a estas combinaciones; no existen como código):
- un **código Game Genie** de 6 u 8 letras de `APZLGITYEOXUKSVN` (se ignoran los guiones: `SXIO-PO`, `AAEA-ULPA`);
- un **código crudo** `HHHH:VV` o `HHHH?CC:VV` (hexadecimal, con comparación `CC`); la dirección tiene que ser `$8000` o más;
- se leen tokens mientras cada uno sea un código válido y **el primero que no lo es empieza el nombre del truco**
  (`SXIOPO  vidas infinitas`; también tras `#`: `SXIOPO # vidas`); sin nombre, la pantalla enseña los códigos. Una línea
  vacía o que empieza por `#` o `;` es un comentario. Cuentan como «no válidos» un token de solo letras Game Genie de otra longitud
  (10 o 12 pegadas, o una palabra como «esto»; acaban la línea), un crudo con dirección menor de `$8000` y una línea cuyo
  **primer** token no es un código (truco no válido, sin contar en el registro); por eso conviene no empezar un nombre con una palabra hecha solo de esas letras.
- Como mucho **16 trucos** (las filas de la pantalla; antes eran 32 líneas) y **32 códigos**; lo que pase se ignora. Cada línea se lee hasta 96 caracteres.

**Reglas de aplicación** (P = tamaño de la PRG; al lanzar, `gg_aplicar` en `@copiado` de `lanzar.s`, solo con `.nes`):
- con comparación (8 letras o `?CC`): en **cada página de 8 KiB**, si el byte de `A & $1FFF` vale `CC`, pasa a `VV`;
  aplicado si cambió en alguna. Puede tocar otros bancos que tengan los mismos bytes;
- sin comparación: con P <= 32 KiB, el byte `(A - $8000) & (P - 1)`; con P > 32 KiB solo si `A >= $C000` (el último
  banco de 16 KiB, fijo en UxROM, MMC1 modo 3, MMC3 modo 0...); con `A < $C000` se **salta** (no se puede saber qué banco hay);
- los trucos desactivados no se leen ni se cuentan. Un fallo (sin overlay legible, sin carpeta, sin archivo) se ignora: el juego se lanza igual.
- Los códigos no se activan ni se desactivan jugando y no valen en `.fds`.

**Banco 8** (PRG-RAM con pila; no pisa nada: usa huecos libres comprobados contra el mapa de abajo):
- **`$6280` N8GG, resultado del último lanzamiento** (ampliado): `"N8GG"`, `+4..+7` códigos leídos, aplicados, saltados (comparación
  que no casó o sin banco que decida) y no válidos, `+8` suma (`$5A` + los cuatro), **`+9..+12` la clave del juego**, **`+13` trucos
  del archivo (0-16)**, **`+14..+17` el resultado de cada truco, 2 bits** (truco i: byte `14 + i/4`, bits `2 x (i mod 4)`; 0 = sin
  resultado o desactivado, 1 aplicado, 2 no encontrado, 3 no válido) y **`+18` suma** (`$5A` + los bytes `+9..+17`). Acaba en `$6292`
  (el mapa seguía libre hasta `$62FF`). `overlay.s` pone a cero la firma antes de cargar el overlay: un registro viejo nunca parece de este lanzamiento. La pantalla solo lo
  enseña si firma, sumas y clave coinciden con el juego.
- **`$6210..$6274` N8GT, trucos desactivados por juego** (los últimos 16): `"N8GT"`, 16 entradas de 6 bytes (clave, 4; máscara, 2: bit i a 1 = el
  truco i desactivado), la más reciente primero, y en `+100` la suma (`$5A` + los 96 bytes de las entradas). Es el hueco entre
  N8BK (`$6200`, 15 bytes) y N8GG (`$6280`); `$6190-$61FF` y `$6130-$617F` siguen libres. Un juego que no está tiene todos activados
  (máscara 0). Cada cambio con A se guarda al momento y sube la entrada al primer puesto (la última se pierde si no está el
  juego); sin firma o con la suma mal, la tabla se rehace vacía.
- La clave es el resumen de 32 bits (`h = h x 33 + c`, `h0 = 5381`) de los 8 primeros caracteres de `pt_corto`: el nombre 8.3 o, con
  nombre largo, las 8 cifras hexadecimales de su resumen (`partida.s`), así que dos ROM con el mismo nombre en carpetas distintas comparten los trucos desactivados.
- Mapa del banco 8: `$6000` N8SV, `$6040` último juego, `$6120` N8OP, `$6180` N8FD, `$6200` N8BK, **`$6210` N8GT**, `$6280` N8GG,
  `$6300` lista de cambios del FDS, `$6600` búfer de un sector, `$6800` variables de los overlays, `$6E00` EEPROM, `$7000` el overlay.

**Buscar el archivo:** `EDFC/GG` y la entrada con el nombre de la ROM (`igual_corto` o `igual_largo` de `partida.s`, con `pt_corto` o
`pt_nom` y la extensión cambiada a `txt`, que se deja otra vez en `srm`); lee el archivo sector a sector al búfer del banco 8 (`$6600`) y procesa cada línea al leerla.
Variables en `$6800` (compartidas con los otros overlays). La tabla de saltos del overlay: `gg_aplicar` (`$7010`), `gg_pantalla` (`$7013`) y `gg_aviso` (`$7016`),
con trampolines en `overlay.s` (el de `gg_aplicar` no carga el overlay si la opción está en No). La regla del banco 8 se cumple: las rutinas residentes que llama
(`ppu_dir`, `subir_filas`, `pintar_fijos`...) no tocan el reg 129.

Banco: `probar_os.py` lanza ROMs sintéticas (16, 32 y 128 KiB) con archivos de 6 y 8 letras (varios por línea con `+`, `,` y espacios, guiones, 10 letras pegadas y comentario; códigos fabricados con la tabla de
bits de Mesen2, solo leída), crudos con y sin comparación, comentarios y basura, CR LF y sin salto final, nombre 8.3 y largo
con otras mayúsculas, más de 16 trucos y de 32 códigos, sin archivo y sin carpeta, y el overlay ilegible; comprueba la PRG byte a byte, el
registro y que la SD solo se lee. La pantalla de trucos: nombres, no válidos, A y la máscara en N8GT (con la tabla llena, un juego que ya estaba, la suma mal),
B (el menú como estaba), Start (los desactivados no se tocan, el resultado por truco), el resultado en la pantalla tras el RESET, el aviso de A, apagar y encender,
archivo vacío, más de 16 trucos, `.fds`, los siete idiomas, la opción en No y su fila en las Opciones, todo dentro del VBlank.

## Overlays bajo demanda (`src/overlay.s`)
La ROM del OS (`$8000-$D4FF`) está casi llena, así que lo que no cabe va en **overlays**: código que corre en el banco 8 de
la PRG-RAM (`$7000-$7FFF`, con el banco 8 en la ventana `$6000`) y se lee de la tarjeta justo antes de usarlo.

- **OS.BIN mide 56 KiB** = `[24 KiB de overlays][32 KiB de imagen]` (`n8os.cfg`; hasta el 14-12-2026, 48 KiB y cuatro
  ranuras; el v13 de fábrica también mide 56 KiB). La BIOS alinea el archivo para que acabe en
  `0x1FFFF` (docs/bios-n8-clon.md §3): la imagen sigue en `0x18000` (`$8000`) y la cola cae en los bancos 9-11 de la
  PRG-RAM, que solo se usan para el orden alfabético (se rehacen en cada carpeta: inofensivo). Esa copia no se ejecuta:
  los overlays se leen siempre del `EDFC/OS.BIN` de la tarjeta. (64 KiB no valdría: pisaría el banco 8.)
- **Seis ranuras de 4 KiB**, todas enlazadas para `$7000`; la ranura *n* está en el offset de archivo *n* x 4096: 0 = FDS
  (`fds_ovl.s`), 1 = opciones (`opciones.s`, con sus listas y tablas), 2 = EEPROM (`eeprom.s`), 3 = Game Genie (`gg.s`),
  4 = save states (`ss.s`: al lanzar lo encadena `gg.s` con `ovl_entrada0`; su código residente se copia a la zona de
  trabajo `$D580`, ver docs/save-states-diseno.md), 5 = libre. Cada una empieza con la cabecera `"N8OV"`, su id, el id de compilación (4 bytes) y relleno hasta `$7010`, y
  desde `$7010` la tabla de saltos de sus entradas. Las variables de los overlays están en `$6800-$6DFF` (compartidas;
  ninguna sobrevive a un reset ni hace falta); `$6E00-$6FFF` es el búfer de la EEPROM.
- **Id de compilación:** `herramientas/sellar_os.py` calcula, tras `ld65`, el CRC32 de todo el OS.BIN con los campos del id a
  cero y lo escribe en la constante `id_compilacion` de la imagen y en la cabecera de cada ranura (compilación
  reproducible). `ovl_cargar` rechaza una ranura de otra compilación (un OS.BIN de la tarjeta distinto del que arrancó).
- **Una vez por arranque** (frío, reset y vuelta), tras montar la FAT, `ovl_localizar` busca `EDFC/OS.BIN`, exige 57344 bytes y
  contiguo y guarda su primer sector. Si falla no pasa nada: el menú funciona, pero los overlays dan error.
- **`ovl_cargar` (A = id):** pone el banco 8 y lee los 8 sectores de la ranura a `$7000` (unos 50 ms; sin caché, así que una
  copia dañada de la PRG-RAM no se usa nunca), con `sd_leer_sector`, sin tocar `sector` ni el estado de `arch_*`/`dir_*`.
  Los trampolines residentes (`fds_carga`, `fds_pend`, `fds_bios`, `eep_cargar`, `eep_volcar`, `eep_aviso` en `overlay.s`
  y `opciones` en `principal.s`) cargan el overlay y saltan a su entrada. `fds_pend` no lee el overlay si no hay marca N8FD.
- **Errores:** el mensaje de siempre, «SD read error: xx» (no hay sitio para textos nuevos), con códigos propios en `xx`:

  | Código | Significa |
  |---|---|
  | `F1` | `EDFC/OS.BIN` no encontrado, no mide 56 KiB o no está contiguo en la tarjeta |
  | `F2` | la ranura no tiene la cabecera `N8OV` / su id, o es de otra compilación: copia el `OS.BIN` de esta versión |
  | `F3` | error de lectura de la tarjeta al leer el overlay |

  Las opciones y los discos FDS enseñan el mensaje y el menú sigue; una partida de EEPROM no se lanza (`eep_cargar`), y si
  falla al guardar (`eep_volcar`) la marca se queda para otro intento.
- **Regla del banco 8:** una rutina residente que llame un overlay y cambie el reg 129 (`releer_lista`: `escanear` y
  `leer_pagina` usan los bancos 0-11) debe dejar el banco 8 al volver.
- **Presupuesto:** `make` imprime los bytes libres de la ROM, de cada ranura y de GRANDE. Estado en esta versión: ROM 153,
  overlay 0 (FDS) 1343, overlay 1 (opciones) 2337, overlay 2 (EEPROM) 2898, overlay 3 (Game Genie) 558 y GRANDE 5.
