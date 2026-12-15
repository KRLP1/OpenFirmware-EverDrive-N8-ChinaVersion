# Save states en el N8 China: viabilidad y diseño (issue #9)

Estado: **fase 1 hecha y probada en la NES y en la Famicom** (2026-12-14; ver «Fase 1: lo implementado»). Fase 0 hecha
(2026-12-14).

**Decisión del usuario (2026-12-11):**
- Motor **en todos los RBF** (opción A2). Si un RBF pasa del **85 %** del EP2C5, se reparten sus mappers en otro RBF
  nuevo.
- Partidas **en la SD**, un archivo por juego con ranuras (C1).
- **Teclas + menú dentro del juego** (D2).
- Empezar por la **fase 0** (prueba de hardware en la NES); después mappers 0/2/3/7, luego MMC1 y MMC3.

## Lo que hace el oficial (solo referencia, sin copiar)
- El N8 original tiene save states desde el OS v8 (2013): al principio solo en ~31 mappers (segunda tabla del
  MAPROUT, offset 0x100); desde la v1.20, en todos. Teclas de fábrica: **Abajo+Start = guardar**, **Arriba+Start =
  cargar** (configurables). La propia lista de cambios avisa de que algunos juegos se cuelgan al guardar o cargar.
- El mecanismo (leído en el código público del N8 PRO, `sst.sv`, para entenderlo):
  1. La FPGA **espía las lecturas del mando** en `$4016` (bit 0 | bit 1) y reconoce la combinación.
  2. Con la petición armada, en la siguiente **lectura del vector NMI (`$FFFA`)** cambia el mapa al del OS: la CPU
     entra en código propio en lugar del NMI del juego.
  3. Un **espía** guarda lo que la CPU no puede releer: `$2000`, `$2001`, scroll, registros de la APU
     (`$4000-$401F`), paleta y OAM.
  4. Cada mapper **expone sus registros** por un bus interno (128 B) para leerlos y escribirlos.
  5. El código del OS copia RAM de la consola (2 KiB), VRAM (por `$2006/$2007`), CHR-RAM (8 KiB), PRG-RAM del
     juego y todo lo anterior. Para volver, salta otra vez por `$FFFA`: la FPGA devuelve el mapa del juego y la CPU
     entra en el NMI de verdad del juego, que acaba en el RTI al punto guardado.
- Estructura de su bloque: 2 KiB WRAM, 4 KiB VRAM, 128 B mapper, 32 B APU, 32 B paleta, 4 B PPU, 4 B CPU (A, X, Y,
  S), 256 B OAM, 1,5 KiB memoria interna del mapper, 8 KiB CHR, y aparte hasta 32 KiB de ExRAM o RAM del FDS.

## Qué nos falta saber del hardware del clon (fase 0, antes de nada)
Es el mismo hardware que el N8 original (que tiene save states), pero el CPLD y la placa del clon ya nos dieron
sorpresas (`$4000-$41FF` no llega a la CPU). Prueba pequeña, como la F0 del FDS (RBF y ROM de prueba propios):
1. ¿La FPGA **ve el bit 0 del mando** al leer `$4016`? (Si el transceptor apunta hacia el cartucho en esas
   lecturas, sí; lo indica que ahí lo que conduce la FPGA no llega a la CPU.)
2. ¿Puede la FPGA **sustituir el vector `$FFFA`** (conducir el bus en `$FFFA/$FFFB`, o mapear ahí una página de la
   PRG-RAM) en modo juego?
3. ¿Se puede pasar el CPLD de `01` a `11` **en mitad del juego**, leer y escribir la SD y volver a `01` sin que se
   pierda nada? Si no, la SD solo se toca al volver al menú.

Si falla el 1, el disparo sería por el botón RESET (corto = guardar…) o solo desde un menú propio al volver con
RESET; si falla el 2 o el 3, cambia dónde se guarda. Ninguno lo impide del todo.

## Resultado de la fase 0 (14-12-2026, Famicom y NES, sonda 239 / 110.RBF / PRUEBA_S0)
| Prueba | Famicom | NES |
|---|---|---|
| Gancho del vector NMI («conducir» y «página») | sí | sí |
| Modo 11 en mitad del juego: ROM legible, FPGA en `$5Fxx`, SD (sector 0, firma 55AA), vuelta al 01 | sí | sí |
| Espía de `$2000` y de la APU | sí | sí |
| La FPGA ve el mando (lecturas de `$4016`) | **sí** | **no** (bus abierto `$40`: el transceptor no deja pasar `$4000-$41FF`) |
| Modo 00 del CPLD («espía de bus») dentro del juego | — | **no sirve**: corrompe lo que escribe la CPU y la CHR |

Consecuencia: en la NES el disparo no puede salir de espiar el mando. Diseño: el gancho del NMI se usa **en cada
fotograma**; una rutina mínima nuestra (~100 ciclos) lee el mando, mira la combinación y salta al NMI del juego. Vale para
las dos consolas (un solo diseño). Riesgo: juegos con el NMI justo de tiempo (efectos de raster) pueden notar el retraso.

## Lo que hay que guardar y cómo
| Parte | Tamaño | Cómo se lee | Cómo se restaura |
|---|---|---|---|
| RAM de la consola + pila (PC y P del NMI) | 2 KiB | directa | directa |
| A, X, Y, S | 4 B | en el gancho | antes de volver |
| Nametables (CIRAM) | 2 KiB | `$2007` con la pantalla apagada | `$2007` |
| Paleta | 32 B | `$2007` en `$3F00` (el 2C02 la devuelve sin búfer) | `$2007` |
| OAM | 256 B | `$2004` (o la rehace el juego con su DMA) | `$2004` / DMA |
| `$2000`, `$2001`, scroll | 4 B | **espía en la FPGA** (solo escritura) | escribirlos al final, en VBlank |
| APU `$4000-$4017` | 24 B | **espía en la FPGA** (M4K) | reescribirlos |
| CHR-RAM (si la hay) | 8 KiB | `$2007` | `$2007` |
| PRG-RAM del juego | 8-32 KiB | ventana `$6000` | ventana `$6000` |
| Registros del mapper | ≤128 B | **exportación propia de cada mapper** (solo lectura) | el OS **repite las escrituras** normales del mapper (tabla por mapper) |

Restaurar escribiendo los registros por el bus normal evita añadir puertos de escritura a cada mapper: solo hace
falta leerlos. Contadores de IRQ (MMC3, VRC, FME-7) se restauran con sus escrituras de carga: como mucho un
fotograma raro. Bloque por partida: ~13 KiB sin CHR-RAM, ~21 KiB con CHR-RAM, más la PRG-RAM del juego.

Duración: guardar o cargar ~0,3-0,6 s con la pantalla en negro (la VRAM y la CHR-RAM no caben en un VBlank).

## Coste en la FPGA
- Motor común (espía del mando, gancho NMI, espía PPU/APU, registro de dirección/dato del bloque): **~300-400 LE**
  y una M4K.
- Exportación por mapper: de ~10 LE (latch simple) a ~60 LE (MMC3, FME-7).
- Ocupación actual: 100.RBF 77 %, 101 63 %, **102 (N163) 96 %: sin sitio**, 103 (MMC5) 23 %, 104 33 %, 105 67 %,
  106 (VRC7) 68 %. Meter el motor en el 100 (25 mappers) es posible pero justo y arriesga sus tiempos.

## Opciones para decidir
**A. Dónde va el motor**
- **A1 (recomendada): RBF propios con save states**, separados de los normales, con la segunda tabla del MAPROUT
  (offset 0x100, como el v13 de fábrica): con la opción «Save states: Sí» el OS carga el RBF «SS» del mapper si lo
  hay; si no, el normal. Los RBF actuales no se tocan (nada se rompe en la compatibilidad ganada).
- A2: meter el motor en todos los RBF. Más cómodo para el usuario final, pero toca 12 RBF y el 102 no cabe.

**B. Qué mappers y en qué orden**
- Fase 1: 0, 2, 3, 7 (latch simples) → probar el motor entero.
- Fase 2: **1 (MMC1) y 4 (MMC3)**. Con la fase 1, ~77 % de la colección de la SD (2302 de 2993 ROMs).
- Fase 3: el resto del 100.RBF (VRC2/4, FME-7, Namco 108, Bandai…) según sitio. MMC5, N163, VRC7 y FDS al final o
  nunca (memoria interna grande o sin sitio).

**C. Dónde se guardan las partidas**
- **C1 (recomendada si la fase 0 lo permite): en la SD**, un archivo por juego `EDFC/STATES/<juego>.SST`
  (p. ej. 4 ranuras de 32 KiB), creado y contiguo **al lanzar el juego**; durante el juego solo se escriben sectores
  sueltos en una dirección ya conocida. Duradero y sin límite de ranuras.
- C2: en memoria (SRAM PRG libre por encima de la ROM, o los bancos 9-11 de la PRG-RAM, que el menú recalcula) y se
  pasa a la SD al volver al menú con RESET (como el disco del FDS). Más rápido; si se apaga sin volver al menú, se
  pierde lo de la SRAM PRG.

**D. Cómo se dispara**
- **D1 (recomendada): teclas como el oficial** (Abajo+Start guardar, Arriba+Start cargar; elegibles en Opciones y
  sin chocar con el kit Lava, que usa Select).
- D2: además, un **menú pequeño dentro del juego** (ranura 1-4, guardar, cargar, volver al menú). Más trabajo; se
  puede añadir después sobre el mismo motor.

## Límites que hay que asumir
- Solo se guarda en el siguiente NMI: un juego con el NMI apagado mucho rato no guarda hasta que lo encienda.
- El sonido puede dar un chasquido (contadores internos de la APU y de los chips de expansión no se leen).
- Juegos que hacen trucos raros con la PPU en el NMI pueden quedar mal un fotograma; algunos colgarse (el oficial
  avisa de lo mismo).
- Un estado solo vale para la misma ROM y el mismo RBF (cabecera con CRC de la ROM y versión del formato).

## Plan de la fase 1 (14-12-2026, aprobado por el usuario)
Objetivo: guardar y cargar un estado (ranura 1) con los mappers **0, 2, 3 y 7**, en la NES y en la Famicom, con las
teclas (Abajo+Start guardar, Arriba+Start cargar). El menú dentro del juego y las ranuras 1-4 van en la fase 2; MMC1 y
MMC3, en la 3.

### 1. Motor en la FPGA (`ss_motor.v`, común a todos los RBF; opción «Save states» en el reg 143+)
- **Gancho del NMI en cada fotograma** (en la NES la FPGA no ve el mando): con la opción activa, la lectura de
  `$FFFA/$FFFB` devuelve la dirección de un **sondeo** que sirve la propia FPGA desde una M4K en `$4200-$43FF`, solo
  mientras dura el gancho (`ss_act`). Al acabar, el sondeo salta a `($FFFA)` y la FPGA devuelve el vector del juego
  (el mismo esquema de «ida y vuelta» que el N8 PRO).
- **No romper la lectura del mando del juego:** la FPGA ve el strobe (`$4016` escrito) y cuenta las lecturas; si el
  juego está a mitad de sus 8 lecturas, ese fotograma no hay gancho. El sondeo lee el mando (strobe + 8) y lo compara con
  las dos combinaciones; dispara solo al pulsar (flanco), no mientras se mantiene (lo visto en la fase 0).
- **Espías** (ya probados): `$2000`, `$2001`, `$2005/$2006` (scroll y latch) y la APU `$4000-$4017` en una M4K.
- **Exportación de registros del mapper** (solo lectura, bus `sst` de 8 bits): 2 (banco), 3 (CHR), 7 (banco y espejo);
  el 0 no tiene. Se restauran repitiendo las escrituras normales (tabla por mapper en el OS).
- **Coste estimado:** 300-400 LE + 2 M4K. Hoy el RBF más lleno es el 108 (82 %): comprobar que nada pase del 85 %.

### 2. Código del OS (overlay nuevo `ss.s`, en la PRG-RAM; el OS.BIN no tiene sitio en la ROM)
- **Al disparar:** el sondeo pide el modo 11 y el mapa del OS (`$8000` = imagen del OS) y salta a la rutina de guardar.
  Lo primero es copiar `$0000-$07FF` de la consola (con la pila del NMI dentro: PC y P del juego) a un búfer en la
  PRG-RAM sin usar RAM propia; luego A, X, Y y S.
- **Guardar:** pantalla apagada; nametables (2 KiB) y paleta por `$2007`, OAM por `$2004`, CHR-RAM (8 KiB, si la hay),
  la PRG-RAM del juego (8 KiB), los registros espiados y los del mapper. Bloque ~21 KiB con cabecera (firma, versión,
  CRC32 de la ROM, mapper).
- **Archivo:** `EDFC/STATES/<juego>.SST` (4 × 32 KiB), creado y contiguo **al lanzar el juego** (lanzar.s); durante el
  juego solo se escriben sectores sueltos en el modo 11 (`sd_escribir_sector`, probado en la fase 0).
- **Cargar:** lo contrario; al final, esperar el VBlank, escribir `$2000/$2001`, scroll y la APU, volver al modo 01 y al
  mapa del juego y saltar al NMI del juego, que termina en el RTI al punto guardado.

### 3. Pruebas
- `tb_ss_motor.v` (gancho, aplazamiento por el mando, espías, exportación) y los bancos de los mappers.
- **Puente de Mesen2 (n8sim):** pasarle al modelo las escrituras de `$2000-$3FFF` y `$4000-$4017` y las lecturas de
  `$4016` (hoy solo ve `$4020-$FFFF`), para probar el motor entero en el simulador.
- `probar_os`: crear el `.SST` al lanzar, guardar y cargar con el emulador del OS.
- Consola: SMB (0), Mega Man (2), Gradius/CNROM (3), Battletoads o Marble Madness (7); guardar, jugar, cargar y comparar
  la pantalla y la RAM.

### 4. Riesgos
- Juegos con el NMI muy justo de tiempo (efectos de raster): el sondeo añade ~60-100 ciclos por fotograma.
- Juegos que apagan el NMI mucho rato: no se puede guardar hasta que lo enciendan.
- La APU y los chips de expansión no se pueden leer: un chasquido al cargar.
- Si la ROM del juego usa `$42xx` para leer (no hay ninguno conocido en los mappers 0/2/3/7), el sondeo lo taparía un
  instante.

### 5. Orden de trabajo
1. `ss_motor.v` + banco, y el puente de Mesen2.
2. Exportación de los mappers 0/2/3/7 y la opción en el OS.
3. Overlay `ss.s`: guardar en la PRG-RAM (sin SD) y cargar; probar en el simulador.
4. El archivo `.SST` en la SD (crear al lanzar, escribir en el modo 11).
5. Consola NES y Famicom; luego compilar los 13 RBF y comprobar ocupación y tiempos.

## Fase 1: lo implementado (14-12-2026)

### FPGA: `hdl/rtl/ss_motor.v` (macro `N8_SS`: RBF 100-106 y 254; no en 107-109, 110 ni 255)
- **Gancho del NMI en cada fotograma** con el reg 144 bit 0 = 1: la lectura de `$FFFA/$FFFB` devuelve `$4200` y la FPGA
  sirve su M4K en `$4200-$43FF` solo mientras dura el gancho (y en el modo OS y el modo SS). El sondeo lo escribe el OS en
  la M4K al lanzar (`os/src/ss.s`): guarda A en `$43F0`, hace el strobe y escribe cada lectura de `$4016` en `$43F4` (la
  FPGA arma el byte con los bits 0 y 1); lee la acción en `$43F8` y, sin acción, salta a `($FFFA)` (esta vez sin gancho:
  la FPGA vuelve al reposo al leer `$FFFB`). Coste por fotograma: **95 ciclos de CPU** antes del NMI del juego.
- **Aplazamiento:** espía el strobe y cuenta las lecturas de `$4016`/`$4017` del juego; tras una escritura en `$4016`
  (sin mirar el dato) y hasta sus 8 lecturas de `$4016`, o a mitad de las de `$4017`, ese NMI va sin gancho. En el N8 de
  NES el dato de `$4000-$41FF` no llega a la FPGA en ningún sentido: con el dato, el strobe parecía siempre a 1.
- **Combinaciones:** Abajo+Start (`$14`) = guardar, Arriba+Start (`$18`) = cargar. Dispara el **segundo fotograma seguido**
  con la combinación exacta (un fallo de lectura no dispara; mantenerla no repite).
- **Modo SS** (`$43F5` entra, `$43F6` sale): la CPU ve el mapa del OS (imagen en `$8000`, ventanas `$6000`/`$4800`, regs
  128-130), el CPLD pasa al 11 (la SD), el mapper del juego **no** se resetea, su IRQ y su conducción del bus se tapan, y
  la PPU sigue con el mapa del juego salvo las **nametables, lineales** (`$2000-$27FF` = las dos páginas de la CIRAM).
- **Espías** (solo con el juego corriendo): `$2000`, `$2001`, y el `t`, `x` y `w` de la PPU (como la PPU: `$2005`, `$2006`,
  `$2000` y la lectura de `$2002`); la APU `$4000-$4017` en la M4K (`$43C0`, también en el modo OS). En la NES el espía de
  la APU no ve el dato: el OS lo comprueba al lanzar (escribe `$A5` en `$4009`, que no suena, y lo busca en `$43C9`;
  `SS_REG` +15, cabecera +11) y solo restaura la APU si el dato llegó (Famicom). En la NES, al cargar, la música del
  juego reescribe la APU por su cuenta.
- **Exportación** en `$43E8-$43EF` (8 bytes por mapper): 2/180 el banco, 3/185 el último byte escrito, 7 banco y página.
  Se restaura escribiéndolo en `$8000` desde el programa de salida.
- Registros de lectura: `$43E0/$43E1` t, `$43E2` w (bit 7) y x, `$43E3` `$2000`, `$43E4` `$2001`, `$43E5` estado,
  `$43E6` versión (1), `$43E7` `$A5`.
- Puente de Mesen2: con `N8_SS=1` el modelo ve los accesos de la CPU a `$2000-$401F` (gancho en `NesMemoryManager`,
  `tools/mesen2-n8.patch`); `N8_SS_PRGRAM` y `N8_SS_M4K` cargan la PRG-RAM y la M4K como las deja el OS al lanzar.

### OS: overlay 4 (`os/src/ss.s`) y OS.BIN de 56 KiB
- La ROM del OS estaba llena: el OS.BIN pasa de 48 a **56 KiB** (seis ranuras de overlay; la 4 son los save states, la 5
  queda libre para la fase 2), igual que el v13 de fábrica. No hizo falta ni un byte de la ROM: `gg.s`, que se carga al
  lanzar cada `.nes`, encadena el overlay 4 al acabar (`ovl_entrada0`, en `overlay.s`).
- **Opción «Save states»** (Sí/No, No de fábrica) en la fila 21 de Opciones: `N8OP` `+17` y `+18` = suma + `$A5`.
- **Al lanzar** (mappers 0, 2, 3 y 7, sin 4 pantallas): busca o crea `EDFC/STATES/<juego>.sst` (crea la carpeta si
  falta) de **96 KiB = 4 ranuras de 24 KiB** contiguo (128 KiB con clústeres de 64 KiB: `crear` de `partida.s` cuenta los
  sectores con un byte), apunta su primer sector en `SS_REG` (banco 8, `$6160`), copia el código residente a la zona de
  trabajo de la imagen (`$D580`; la rehace el menú al volver) para poder cambiar el banco de `$6000` mientras corre,
  escribe el sondeo y la salida en la M4K, comprueba que llegaron y pone el reg 144 = 1.
- **Guardar:** sin usar la RAM de la consola guarda S, apaga NMI y pantalla, lee `$2002` (w = 0: Battletoads llega al NMI
  a mitad de un par `$2005/$2006` y todo se leía corrido), copia la OAM y los 2 KiB de RAM al banco 8;
  luego monta el bloque en los bancos 9-11 y escribe sus 48 sectores en la ranura 1 del `.sst` (modo 11). Restaura lo que
  tocó y vuelve: espera el VBlank, `$2000`, scroll (`t`, `x`, `w`), `$2001`, S y el programa de salida (registro del
  mapper, A, X, Y y `jmp ($FFFA)`: el NMI del juego).
- **Cargar:** lee el sector 0 del `.sst`, comprueba firma `N8ST`, versión y juego (mapper, byte 8, cfg, CHR, PRG) y lee el
  resto; sin archivo usa la copia de la PRG-RAM si es de este lanzamiento (`SS_REG` +14, la sesión). Restaura
  nametables, CHR-RAM, PRG-RAM, paleta, OAM, APU, RAM y lo demás como al guardar.
- Señal: la pantalla se apaga y enseña un color un tercio de segundo: **verde** hecho, **amarillo** guardado solo en la
  PRG-RAM (sin archivo), **rojo** no se pudo (nada que cargar, o error de la SD al guardar).

Bloque (ranura de 24 KiB; en la PRG-RAM, banco 9 + sector / 16): cabecera (sector 0: `N8ST`, versión 1, mapper, byte 8,
cfg, CHR, PRG, sesión; +16 A X Y S, t, w|x, `$2000`, `$2001`; +32 paleta; +64 APU; +96 mapper; +256 OAM), RAM 2 KiB
(sectores 1-4), nametables 2 KiB (5-8), CHR-RAM 8 KiB (16-31) y PRG-RAM 8 KiB del banco 0 (32-47).

### Pruebas
- `hdl/sim/tb_ss_motor.v` (en `make -C hdl sim`): gancho y salida, sin la opción, aplazamiento (strobe, 3 lecturas, `$4017`),
  combinaciones, modo SS (mapa, regs, nametables lineales, CPLD), espías, reset en el modo SS y exportación de 2, 3 y 7.
- `os/herramientas/probar_ss.py` (BIOS real en `tools/bios`, que lleva un modelo del motor): crear carpeta y archivo,
  gancho en cada NMI sin cambiar el juego, guardar en la SD y en la PRG-RAM, cargar (RAM, VRAM, CHR-RAM, PRG-RAM, paleta,
  OAM, PPU, APU, CPU, mapper), tras apagar, sin archivo, sin nada guardado, mantener la combinación, mappers 2 y 7, MMC1 y
  la opción en No.

- **Consola (14-12-2026), NES y Famicom, con el Nano y la capturadora:** Super Mario Bros. (0), Mega Man (2), Gradius (3)
  y Battletoads (7) guardan (negro mientras escribe la SD, verde) y al cargar vuelven al punto guardado (tiempo y escena
  de SMB, posición de Mega Man, nave y enemigos de Gradius, vida y posiciones en Battletoads) y se sigue jugando. Los
  `.sst` se crean solos en `EDFC/STATES`. Cada cartucho (N8 de NES y de Famicom) guarda sus opciones: «Save states» hay
  que activarla en cada uno.
- Ocupación con el motor: 100 77 %, 101 65 %, 102 67 %, 103 33 %, 104 55 %, 105 71 %, 106 78 %, 254 72 % (antes 72, 59,
  62, 29, 50, 67, 74 y 64 %); tiempos bien (lo más justo, el 106: +1,0 ns de setup).
- Mesen2 (puente con `N8_SS`): el juego corre igual con el gancho, pero el guardado no llega a dispararse en el banco
  (pendiente de mirar: probablemente cómo el puente pasa las lecturas de `$4016`).

### Fase 2 (pendiente)
Menú dentro del juego (ranuras 1-4, volver al menú), combinaciones elegibles (regs del motor), MMC1 y MMC3 (exportar sus
registros y repetir sus escrituras: el programa de salida de la M4K admite más), mensajes en vez de colores, y medir en la
consola el efecto de los 95 ciclos en juegos con el NMI justo.
