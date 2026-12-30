# Save states en el N8 China: viabilidad y diseño (issue #9)

Estado: **fases 4b y 5a probadas en la NES y en la Famicom** (24-12-2026; ver «Fase 5a: lo implementado»). Fase 4a hecha y probada en la
Famicom (23-12-2026). Fase 3 publicada en la v1.3.0-beta3 (16-12-2026). Fase 2 hecha y
probada en la NES y en la Famicom (2026-12-15; ver «Fase 2: lo implementado»). Fase 1 hecha y
probada (2026-12-14). Fase 0 hecha (2026-12-14).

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
consola el efecto de los 95 ciclos en juegos con el NMI justo. Plan: «Plan de la fase 2», abajo.

## Plan de la fase 2 (14-12-2026, aprobado por el usuario: menú con Arriba+Select, mensajes de ~0,7 s)
Objetivo: menú dentro del juego con las ranuras 1-4, combinaciones elegibles en Opciones, mensajes de texto en lugar de
colores, y los mappers **1 (MMC1)** y **4 (MMC3)** además de 0/2/3/7. En la NES y en la Famicom.

### 1. Uso (lo que ve el jugador)
- **Tres combinaciones** (de fábrica): **Abajo+Start** guarda en la ranura actual, **Arriba+Start** carga de la ranura
  actual, **Arriba+Select** abre el menú. Todas se cambian en Opciones (abajo). Disparan igual que en la fase 1 (segundo
  fotograma seguido con la combinación exacta; mantenerla no repite).
- **Menú dentro del juego** (pantalla negra con texto, en el idioma del OS):
  ```
  SAVE STATES                 (nombre del juego)
  > Guardar en la ranura 1    ◀▶ cambia la ranura (1-4)
    Cargar la ranura 1
    Volver al juego
    Volver al menú del OS
  Ranura 1: ocupada  2: vacía  3: vacía  4: ocupada
  ```
  ▲▼ eligen, ◀▶ cambian la ranura, A hace, B o Start vuelven al juego. La ranura elegida pasa a ser la «actual» de las
  teclas rápidas (hasta apagar; empieza en la 1). «Volver al menú del OS» hace lo mismo que el RESET largo (la partida de
  la PRG-RAM se guarda al llegar al menú), sin tocar el botón.
- (Desde el 26-12 los de «Guardado» y «Cargada» se pueden quitar en Opciones > Save states: `N8OP +25`, `sin_msj` en `ss_res.s`; ver `os/LEEME.md`.)
- **Mensajes en vez de colores**: tras guardar o cargar con las teclas, la pantalla negra enseña una línea ~0,7 s
  («Guardado en la ranura 2», «Ranura 3 vacía», «Error de la SD», «Guardado solo en memoria: sin archivo») y vuelve el
  juego. Los colores de la fase 1 desaparecen.

### 2. FPGA
**`ss_motor.v`**
- **Combinaciones en registros**: tres bytes que el OS escribe al lanzar en `$43F9` (guardar), `$43FA` (cargar) y `$43FB`
  (menú) (también en el modo OS; valen `$14`/`$18`/`$28` al configurar). Acción en `$43F8`: 1 guardar, 2 cargar, 3 menú.
- **Registro de control `$43F7`** (solo en el modo SS): bit 0 = **vista de la fuente** (la PPU lee los patrones del banco
  127 de la CHR, donde el menú del OS deja su fuente de color 1, en `$0000` y en `$1000`, sin escribir); bit 7 = **al menú
  del OS** (pide a `n8_os_iface` el mismo reset del mapper que el RESET largo: modo OS sin parar M2; el OS entra luego por
  su vector de RESET como en una VUELTA). Se pone a 0 al salir del modo SS.
- **Exportación de 16 bytes**: `$43E8-$43EF` como ahora y `$43D8-$43DF` (APU espiada que no se usa: `$4018-$401F`) para
  los bytes 8-15. `map_exp` pasa a 128 bits. Versión del motor: **2** (`$43E6`); el OS de la fase 2 exige la 2 y uno de la
  fase 1 deja de activar el gancho con un RBF nuevo (no se mezclan).

**`n8_top.v`** (para todos los RBF con `N8_SS`)
- **Los mappers no ven las escrituras de la CPU en el modo SS** (`cpu_rw | ss_os` en sus macros). Hoy las ven: la zona
  de trabajo del OS (`$D580`, código automodificable y variables) cae en `$8000-$FFFF`, así que el MMC1 desplazaría su
  registro serie y el MMC3 cambiaría su latch de IRQ y sus bancos antes de leerlos. Con esto, **guardar no toca el
  mapper** (la salida ya no escribe nada al guardar) y solo cargar repite sus escrituras.
- **CHR lineal en el modo SS** (como las nametables): `$0000-$1FFF` = los 8 KiB de CHR-RAM del juego tal cual, sea cual
  sea el banco que tenga el mapper (el MMC1 SNROM y el MMC3 TGROM ponen en bancos su CHR-RAM: leerla por el mapa del juego
  la daría desordenada o incompleta). Escritura solo si la CHR es RAM (`cfg[7]`).
- **El filtro de A12 del MMC3 se para en el modo SS** (entrada nueva `pausa` en `mapper_mmc3`): las lecturas de la
  VRAM del OS mueven A12 y el contador de IRQ contaría scanlines falsas (y podría dejar la IRQ pendiente).

**Mappers**
- **MMC1** (`mapper_mmc1.v`, salida `sst`): control, CHR 0, CHR 1, PRG (5 bits cada uno), el registro serie y su cuenta.
- **MMC3** (`mapper_mmc3.v`, salida `sst`, solo el mapper 4 del grupo 0; los wrappers 3b/3c la dejan sin usar): R0-R7,
  `$8000` (`sel`, modo PRG, inversión CHR, MMC6), `$A000` (espejo), `$A001`, latch de IRQ, IRQ activa y el contador
  (este último solo informativo).
- Coste estimado: motor +50-70 LE, MMC1 +5, MMC3 +40 (el mux de 16 bytes). 100.RBF ~80 % (límite 85 %).

### 3. OS (`os/src/ss.s` y `opciones.s`)
- **Programa de salida general**: una lista de escrituras `lda #v / sta $dir` (5 bytes cada una) que el residente monta en
  la M4K (`$4300-$43BF`, hasta 35) antes de salir: ninguna al guardar o al volver al juego; al cargar, la tabla del mapper:
  - 2/3/7: `$8000` = el registro (como ahora).
  - **MMC1**: `$80` a `$8000` (reinicia el serie), 5 escrituras de un bit a `$8000`, `$A000`, `$C000` y `$E000`, y luego los
    bits que tuviera ya el registro serie (si el juego estaba a mitad de una escritura de 5). 25 como mucho.
  - **MMC3**: para cada R0-R7, `$8000` = modo | i y `$8001` = Ri; `$8000` como estaba; `$A000`; `$A001`; `$C000` = latch,
    `$C001` (recarga) y `$E000`/`$E001`. 22. El contador de IRQ no se puede escribir: arranca con el latch en la primera
    scanline (el NMI del juego casi siempre lo programa otra vez; como mucho un fotograma con la barra corrida).
- **Dos zonas en la PRG-RAM** (bloques de 24 KiB como en la fase 1):
  - **A, bancos 9-11: el estado de ahora**, que se captura **al entrar siempre** (guardar, cargar o menú);
  - **B, bancos 5-7: lo que se carga** (la ranura leída de la SD, o la copia sin archivo de esta sesión). Los juegos
    admitidos solo usan el banco 0 de PRG-RAM (8 KiB).
  Guardar = escribir A en la ranura; cargar = leer la ranura en B, comprobarla y restaurar B; si falla o está vacía, se
  restaura A (el juego sigue como estaba). Cada salida restaura **entero** (nametables, paleta, CHR-RAM, PRG-RAM, OAM,
  RAM...), porque el mensaje o el menú pisan las nametables y la paleta.
- **Menú y mensajes**: residente en la zona de trabajo (`$D580`: hoy 1,9 KiB de 3,9; el menú y la lista caben). Textos en
  inglés dentro del overlay 5 (el bloque de idioma del OS está lleno) y los demás idiomas en `EDFC/LANG.BIN` (desde el 26-12): al lanzar se
  copia al residente solo el del idioma del OS; si no se puede leer, el inglés. El menú lee el mando por `$4016` (la CPU lo lee directo en las dos consolas), espera el VBlank
  leyendo `$2002` y lee las cabeceras de las 4 ranuras al abrirse para decir cuáles están ocupadas.
- **Opciones**: la fila «Save states» abre con A (o ▶) una página como la de Volumen: **Save states Sí/No**, **Guardar**,
  **Cargar** y **Menú**, cada combinación elegida de una lista (◀▶): Abajo+Start, Arriba+Start, Izquierda+Start,
  Derecha+Start, Abajo+Select, Arriba+Select, Izquierda+Select, Derecha+Select, Select+A, Select+B (sin Select sola ni
  Select+Start, para no chocar con el kit Lava ni con los resets de los juegos). Dos iguales no se permiten (◀▶ se salta
  las que ya usan las otras). Se guardan en N8OP (`+19..+22`: los tres índices y su suma + `$A5`; sin ellos, de fábrica).
  La página de Controles explica las tres teclas y el menú.
- **Admite**: mappers 0, 1, 2, 3, 4 y 7 (sin 4 pantallas, sin CHR de 512 KiB, que pisaría la fuente del banco 127);
  el 4 sin el MMC6 de StarTropics (su RAM interna de 1 KiB va en `$7000`: se guarda con la PRG-RAM igual, pero no lo
  probaremos) y sin las variantes 37/47/115/118/119/189.
- **Formato**: versión del bloque **2** (cabecera +96: 16 bytes del mapper en vez de 8). Un `.sst` de la versión 1 se ve
  como «vacío» (no se carga). El archivo sigue siendo de 96 KiB.

### 4. Pruebas
- `tb_ss_motor.v`: combinaciones elegibles y la acción 3, `$43F7` (vista y al menú), exportación de 16 bytes, mapper sin
  escrituras en el modo SS; bancos de MMC1 y MMC3 con su exportación y la restauración por la lista (el serie a medias).
- `probar_ss.py` (+ el modelo del motor de `tools/bios/maquina.py`): las cuatro ranuras, la ranura actual, el menú
  (guardar en 3, cargar de 3, volver al juego, volver al menú del OS), los mensajes, combinaciones cambiadas, MMC1 y MMC3
  (bancos, serie a medias, IRQ) y un `.sst` de la versión 1.
- `probar_os.py`: la página de Save states en Opciones (y N8OP).
- `make -C hdl sim` entero y los 13 RBF con Quartus: **≤ 85 %** y tiempos.
- Consola (NES y Famicom; SD respaldada antes y `contig_sd.py`): un MMC1 (Mega Man 2, Zelda o
  Metroid) y un MMC3 (Super Mario Bros. 3 o Kirby: barra de estado por IRQ), más uno de la fase 1 para ver que sigue
  igual; el menú con las cuatro ranuras y «Volver al menú del OS».

### 5. Orden de trabajo
1. HDL: motor (combinaciones, `$43F7`, 16 bytes), `n8_top` (sin escrituras en el modo SS, CHR lineal, vista), MMC1 y MMC3;
   bancos de pruebas.
2. OS: salida por lista, zonas A/B, MMC1/MMC3; luego mensajes y menú; luego la página de Opciones. `probar_ss`/`probar_os`.
3. RBF con Quartus (ocupación y tiempos); SD; consola con el usuario.

### 6. Riesgos
- El contador de IRQ del MMC3 al cargar (ver arriba): un fotograma raro en juegos que lo programan fuera del NMI.
- Si un juego cambia el banco 127 de la CHR (solo con CHR de 512 KiB: excluidos hasta el motor v7, ver el final) el menú saldría sin letras.
- La zona de trabajo y la ranura de overlay 4 (4 KiB): si no caben el menú y la preparación, la preparación pasa a la
  ranura 5 (libre).

## Fase 2: lo implementado (15-12-2026)

### FPGA
- `ss_motor.v` (versión **2**): combinaciones en registros (`$43F9`-`$43FB`, de fábrica `$14`/`$18`/`$28`; no vuelven a
  fábrica con el reset, sí al configurar la FPGA), acción 3 = menú, control `$43F7` (bit 0 vista de la fuente, bit 7 al menú
  del OS; a 0 al salir del modo SS) y 16 bytes del mapper (`$43E8-$43EF` y `$43D8-$43DF`).
- `n8_top.v`: `map_rw = cpu_rw | ss_os` en todos los mappers (no ven las escrituras del modo SS); CHR lineal de 8 KiB en el
  modo SS (escribible solo con CHR-RAM) y el banco 127 con la vista; sin máscara CHR en el modo SS; MMC1 y MMC3 instanciados
  a mano con su `sst`; el MMC3 con `pausa = ss_os` (su filtro de A12 no ve nada en el modo SS).
- `n8_os_iface.v`: `ss_al_os` hace lo mismo que `map_reset` en los registros (modo OS, gancho a 0) sin parar M2.
- MMC1: control, CHR 0, CHR 1, PRG, serie, cuenta. MMC3 (mapper 4): R0-R7, `$8000`, `$A000`, `$A001`, latch, IRQ activa,
  contador.
- **DMA del DMC** (encontrado en la consola con SMB3, que se colgaba de vez en cuando en la NES): con muestras DPCM la DMA
  puede caer en la lectura del vector del NMI; la CPU repite la lectura de `$FFFA`/`$FFFB` y en medio lee la muestra. VECTOR
  ya no exige la secuencia exacta: sirve el vector cuantas veces se lea y pasa a SONDEO con el primer acceso a la M4K (una
  escritura u 8 lecturas de otra cosa: no era el NMI).
- Ocupación (Quartus, 15-12, con todo): 100 **80 %**, 101 65 %, 102 68 %, 103 35 %, 104 56 %, 105 72 %, 106 **80 %**,
  254 73 %; tiempos bien (el 106, +1,19 ns de setup).

### OS
- `ss.s` (overlay 4) prepara al lanzar (mappers 0, 1, 2, 3, 4, 7 y 155; sin 4 pantallas ni CHR de 512 KiB): el `.sst`, el
  número de ranuras que caben (`SS_REG` +17: 4, o 2 con clústeres de 64 KiB), la ranura actual (+16, la 1 en cada
  lanzamiento) y las combinaciones de N8OP +19..+22; encadena el overlay 5.
- `ss_res.s` (overlay 5, nuevo; la ranura 5 estaba libre): `instalar` copia el residente y los textos del idioma del menú
  (`herramientas/ss_textos.py`: el bloque de idioma del OS está lleno) a `$D580`, el sondeo a la M4K y activa el gancho.
  El residente captura siempre en la zona A (bancos 9-11), guarda A en la ranura, carga la ranura en la zona B (bancos 5-7)
  y restaura entero A o B; el programa de salida es una lista de escrituras `lda #v / sta $dir` que monta en la M4K solo
  al restaurar B (MMC1: 1 + 20 + los bits del serie; MMC3: 22; 2/3/7: 1).
- Mensajes (~0,7 s, pantalla negra): «Guardado en la ranura N», «Cargada la ranura N», «Nada en la ranura N», «Error de la
  SD», «Guardado solo en memoria», «Cargado de memoria», «Nada guardado».
- Menú (Arriba+Select): título, «Guardar en la ranura ◀N▶», «Cargar la ranura ◀N▶» (sin flechas si solo hay una ranura), «Volver al juego», «Volver al menú del OS»,
  el estado de cada ranura (lee su sector 0) y la ayuda; ▲▼ eligen, ◀▶ cambian la ranura, A hace, B o Start vuelven.
- Bloque versión 2 (un `.sst` de la versión 1 se ve vacío).
- **Silencio** mientras dura el modo SS (`$4015 = 0` al entrar; al salir, el `$4015` espiado en la Famicom o `$0F` en la NES):
  sin él, la última nota del juego se quedaba sonando con el menú o el mensaje (lo notó el usuario).
- **Colores del tema del OS** (opc_bits bits 2-3, `temas` de principal.s): fondo y texto del tema, la opción elegida con el
  color de la fila elegida y el título con el de la línea de información (paletas 1 y 2 por atributos). Lo pidió el usuario.
- **Opciones**: A sobre «Save states» abre una página (como la de Volumen) con Guardar, Cargar y Menú; ◀▶ recorren
  `ss_combos_tabla` (9 combinaciones; sin Select sola, Select+A ni Select+Start) saltándose las de las otras filas. N8OP
  +19..+22.

### Pruebas
- `tb_ss_motor` (fase 2: MMC1 con el serie a medias, CHR lineal y vista, MMC3 de 16 bytes y su pausa, volver al menú del OS,
  combinaciones), `make -C hdl sim` entero.
- `probar_ss.py` (73): lo de la fase 1 más MMC1, MMC3, mensajes, menú (ranura 3, vacía, B, volver al menú del OS), un
  bloque de la versión 1, las combinaciones de N8OP, el silencio de la APU y los colores del tema. `probar_os.py` (798): la
  página de Save states de Opciones.
- **Consola (15-12-2026)**, con el Nano y la capturadora:
  - Famicom: Mega Man 2 (MMC1) guarda y carga con las teclas y con el menú (ranura 3) y «Volver al menú del OS»; Mega Man 3
    (MMC3) guarda en las ranuras 2 y 4 y carga la 2; el menú también sirve para salir de SMB3, que no lee el puerto de
    expansión (donde va el Nano).
  - NES: SMB3 (MMC3 con la barra de estado por IRQ y DPCM): guardar, cargar y menú, 20 seguidos sin colgarse tras el arreglo
    de la DMA; Mega Man 2 (MMC1) carga en la NES una ranura guardada en la Famicom; silencio en el menú y la música vuelve;
    tema azul en el menú; la página de Opciones con Select+B, Izquierda+Start e Izquierda+Select, que funcionan en el juego
    (y la combinación vieja ya no). Las teclas se dejaron otra vez de fábrica.

### Quedan / límites conocidos
- Con clústeres de 64 KiB el `.sst` tiene 2 ranuras.
- El contador de IRQ del MMC3 no se puede escribir: al cargar arranca con el latch (como mucho un fotograma raro).
- La ranura elegida en el menú vale hasta el siguiente lanzamiento.
- Las lecturas de `$4016` que repite la DMA del DMC pueden correr el byte del mando en el sondeo: no dispara nada (hacen
  falta dos fotogramas iguales con la combinación exacta), pero puede hacer falta pulsar otra vez.
- Fase 3: el resto de mappers del 100.RBF (VRC2/4, FME-7, Namco 108...) y medir el efecto de los 95 ciclos en juegos con el
  NMI justo.

## Plan de la fase 3 (15-12-2026, aprobado por el usuario: el Bandai FCG pasa al 103.RBF)
Objetivo: llevar los save states al resto de mappers de juegos con registros solo de escritura (RBF 100 y el RAMBO-1 del
101), en la NES y en la Famicom, con el mismo motor, el mismo formato de bloque (versión 2) y el mismo menú.

### 1. Qué mappers (ROMs de la colección de la SD, 2993)
| Tanda | Mappers | ROMs | Acumulado |
|---|---|---|---|
| Hoy (fases 1-2) | 0, 1, 2, 3, 4, 7, 155 | 2302 | 76,9 % |
| **3a**: discretos y sencillos del 100.RBF | 180, 185 (ya exportan); 11/144, 66, 71, 79/146, 87, 34, 70, 86, 140, 152, 184, 232, 113, 148; Namco 108 (206, 76, 88, 95); Taito 33/48; variantes del MMC3 118, 37, 47, 115, 189 | 309 | **87,2 %** |
| **3b**: complejos | MMC2/MMC4 (9, 10), VRC2/VRC4 (21, 22, 23, 25), Bandai FCG (16, 153), SS88006 (18), FME-7 (69), Namco 175/340 (210), RAMBO-1 (64, 158; 101.RBF) | 119 | **91,2 %** |
| Fuera de la fase 3 | 157/159 (EEPROM serie: su contenido no va en el estado), 119 TQROM (CHR-RAM y CHR-ROM mezcladas), 154 (4 pantallas), 27/183/252 (sin ROMs), MMC5, Namco 163, VRC6/VRC7, FDS y el resto del 101-105 | — | — |

Las dos tandas se prueban por separado en la consola (3a primero), pero van en la misma versión.

### 2. FPGA: exportar, pausar y repartir
**Exportación** (puerto `sst` de cada mapper, hasta 16 bytes, al `ss_map` de `n8_top.v` por número de mapper, como los de
la fase 2). Regla: cada byte exportado es, en lo posible, **el valor tal cual hay que volver a escribir** (los discretos
rearman su byte: 87 con los bits cambiados, 70/152 con el bit de pantalla, etc.), para que el OS no tenga que recomponer.
| Mapper | Bytes | Qué |
|---|---|---|
| discretos (11, 66, 79, 87, 70, 86, 140, 148, 152, 184, 113) | 1 | el byte del registro |
| 71 | 2 | banco; pantalla y «se usó $9000» (Fire Hawk) |
| 34 | 3 | PRG, CHR 0, CHR 1 (BNROM o NINA-001) |
| 232 | 2 | bloque y página |
| 206/76/88/95 | 9 | R0-R7 y el registro elegido |
| 33/48 | 11 | PRG 0-1, CHR 0-5, espejo, latch de IRQ, IRQ activa |
| MMC3 37/47/115/189 | +2 | el registro de fuera (bytes 14-15, libres en el `sst` del MMC3) |
| MMC2/MMC4 | 7 | PRG, 4 CHR, espejo, los dos latches |
| VRC2/VRC4 | 15 | PRG 0-1, modo, espejo, 8 CHR de 9 bits (8 bytes + 1 de bits altos), recarga, control |
| SS88006 | 16 | PRG 0-2, 8 CHR, recarga (2), contador (2), control+espejo |
| FME-7 | 16 | 8 CHR, `$6000`, PRG 0-2, espejo+control de IRQ, contador (2), comando |
| Namco 175/340 | 13 | 8 CHR, PRG 0-2, espejo y `$C000`, «es 175/340» |
| Bandai FCG | 15 | 8 CHR, PRG, espejo, control de IRQ, contador (2), recarga (2), SRAM del 153 |
| RAMBO-1 | 16 | R0-R9, R15, `$8000`, espejo, latch de IRQ, modo e IRQ activa |

**Pausa en el modo SS** (como la `pausa` del MMC3): entrada `pausa = ss_os` que congela los contadores que cuentan M2 o
A12 y los latches que mueve la PPU: `vrc_irq` (VRC4), FME-7, SS88006, Bandai FCG, Taito 48 (filtro A12), RAMBO-1 (A12 y
M2) y los latches del MMC2/MMC4 (el OS lee la CHR y la VRAM en el modo SS y los cambiaría). Sin ella, al volver de
guardar la IRQ saltaría a destiempo y el MMC2 tendría la CHR del otro latch.

**Ocupación** (Quartus 15-12: 100.RBF 3677 LE = 80 %; el 85 % son 3916, quedan ~239 LE). Lo medido en la fase 2 sale a
~0,45 LE por bit exportado. Estimación: 3a ~120 LE; 3b en el 100 ~250 LE (FME-7, SS88006, VRC4, Bandai, 210, MMC2) y
pausas ~20 LE: **~390 LE → 88 %**, no cabe. Propuesta, según la decisión de la fase 0 (repartir si un RBF pasa del 85 %):
- **El Bandai FCG (16, 153, 157, 159) pasa del 100 al 103.RBF** (el del MMC5, al 35 %). Es lo más grande del 100 (628 LE
  con sus dos EEPROM): 100.RBF queda en **~74 %** con toda la fase 3 y el 103 en ~50 %. El MAPROUT sale solo del `case` de
  `n8_top.v` (`gen_maprout.py`). Hay que volver a probar en la consola un juego del 16 y uno con EEPROM (159) en su RBF
  nuevo.
- Alternativa: llevar el FME-7 con el 5B (536 LE) al 104.RBF (56 % → ~69 %) y dejar el FCG. Prefiero el FCG porque el
  103 está casi vacío y el 5B es el que tiene la tabla del DAC y los tiempos más delicados.
- 101.RBF (RAMBO-1): 65 % → ~67 %. Los demás RBF no cambian.
- Descartada: un espía genérico de las escrituras de la CPU en una M4K (barato en LE y sin tocar los mappers), porque
  no sabe el estado de ahora (contadores, latches del MMC2) y los discretos con conflictos de bus escriben en direcciones
  distintas cada vez.

### 3. OS: la lista de escrituras sale de una tabla
- `ss.s` (overlay 4, ~3 KiB libres): `admite` pasa a una tabla «mapper → descripción de la reposición». Al lanzar, copia
  la del juego (hasta 35 escrituras) a un hueco del residente (≤ 140 B; hoy quedan ~500 B en la zona de trabajo).
- `ss_res.s` (overlay 5, ~160 B libres): `programa_salida` interpreta esa tabla con una rutina común en lugar de código
  por mapper. Cada entrada: dirección y origen del dato: byte *i* exportado, su nibble alto (VRC2/4 y SS88006 escriben
  nibbles), una constante (el número de comando del FME-7, del Namco 108 o del RAMBO-1), «byte *i* | constante» (comando
  con los bits de modo del RAMBO-1) y «solo si el bit *b* del byte *i*» (71 Fire Hawk, 210 `$C000`, 70 pantalla). El
  MMC1 (serie) se queda con su código; el MMC3 y los 2/3/7 se pasan a la tabla (libera sitio en el overlay 5).
- Direcciones: las del propio mapper, salvo 79/146/113 (`$4100` en el juego): se repone en `$5100` (A8 = 1), porque en
  la NES el dato de `$4000-$41FF` no llega a la FPGA.
- Sin cambios: formato del bloque (versión 2: 16 bytes del mapper en la cabecera +96), archivo `.sst`, menú, teclas.
- Requisitos al lanzar como ahora (sin 4 pantallas, sin CHR de 512 KiB) y además: solo 8 KiB de PRG-RAM (el bloque
  guarda el banco 0; FME-7 con 32 KiB, no).

### 4. Cómo se repone cada uno (lo que el programa de salida escribe al cargar)
- Discretos: su byte en su dirección (`$8000`, `$C000`, `$6000`, `$5100`...). 232: `$8000` y `$C000`. 34: `$8000` o
  `$7FFD-$7FFF`. 71: `$C000` y, si se usó, `$9000`.
- Namco 108: 8 × (`$8000` = i, `$8001` = Ri) y el registro elegido. Taito 33/48: `$8000-$8003`, `$A000-$A003`, y en el
  48 `$C000` (latch), `$C001` (recarga), `$C002/$C003` y `$E000`.
- MMC2/MMC4: `$A000-$F000`. Los latches no se escriben: tras la salida, el OS lee por `$2006/$2007` `$0FD8`/`$0FE8` y
  `$1FD8`/`$1FE8` para dejarlos como estaban (con la PPU en el mapa del juego).
- VRC2/VRC4: PRG, modo, espejo, 16 nibbles de CHR, recarga (2 nibbles), control (`$F002`) y `$F003`, en las direcciones
  de la variante (A0/A1 según 21/22/23/25 y submapper: el OS las sabe por el mapper y el byte 8).
- SS88006: nibbles de PRG y CHR, recarga (4), `$F000` (carga el contador desde la recarga), control y espejo.
- FME-7: 16 × (`$8000` = comando, `$A000` = valor), con el contador (`$E`/`$F`) **exacto**, y el comando al final.
- Bandai FCG: CHR, PRG, espejo; FCG-1/2 (16 en `$6000`): el contador exacto; LZ93D50: recarga y `$A` (carga el contador
  desde la recarga).
- Namco 175/340: CHR, PRG, `$C000` (solo el 175) y `$E000` con el espejo del 340.
- RAMBO-1: como el MMC3 con R8, R9 y R15; latch, `$C001` (modo) y `$E000/$E001`.

### 5. Lo que no se puede restaurar (límites)
- **Contadores de IRQ que solo se cargan desde la recarga** (VRC4, LZ93D50, RAMBO-1, Taito 48, MMC3): al cargar
  arrancan desde la recarga, no desde donde iban: como mucho un fotograma con la barra corrida (como en la fase 2). El
  FME-7, el SS88006 y el FCG-1/2 sí quedan exactos.
- **Una IRQ pendiente** en el momento de guardar no se vuelve a levantar al cargar.
- **El preescalador del VRC4** (341 ciclos) y el del RAMBO-1 arrancan de cero.
- **Sonido del 5B (FME-7)**: sus registros no se guardan; la música sigue cuando el juego los vuelva a escribir (suele
  ser enseguida); puede quedar una nota colgada un momento.
- **EEPROM** (157/159; también algún 16 con 24C02): fuera; su contenido no volvería atrás con el estado. (Resuelto en la fase
  5b: la EEPROM va en el estado.)
- Lo de siempre: 4 pantallas, CHR de 512 KiB, PRG-RAM de más de 8 KiB.

### 6. Pruebas
- `tb_ss_motor.v`: la exportación de cada familia nueva (escribir sus registros, leerlos en `$43E8`/`$43D8`), la pausa en
  el modo SS (contadores y latches quietos) y reponer con la lista (el mapper acaba igual que antes de guardar).
- `probar_ss.py` (modelo del motor en `tools/bios/maquina.py`: `mapper_escribir`/`mapper_exportar` para cada familia):
  guardar y cargar con cada tabla, las condicionales, `$5100` para el 79/113 y lo de siempre.
- `probar_os.py`, `make -C hdl sim` entero; los RBF 100, 101 y 103 con Quartus (≤ 85 %, sin holguras negativas) y los
  demás sin cambios.
- **Consola** (NES y Famicom; SD respaldada antes y `contig_sd.py`): un juego por familia, por ejemplo Color Dreams (11),
  Dragon Power (66), Micro Machines (71), Tiles of Fate o Krazy Kreatures (79), Argus (87), Dragon Spirit (206), Akira
  (33), Don Doko Don 2 (48), Armadillo (118) y un multijuego del 37/47 (variantes del MMC3), Punch-Out!! (9) y
  Fire Emblem (10), Contra Japón o Gradius II (23/25), Gimmick! o Batman: Return of the Joker (69, con el 5B y la IRQ), Dragon
  Ball Z (16) y un 159 en el 103.RBF, Rolling Thunder (64), Splatterhouse o Famista (210), y uno con DPCM (SMB3 o
  Batman RotJ). Guardar, jugar, cargar y comparar.

### 7. Orden de trabajo
1. HDL 3a (exportaciones, `ss_map`, pausa del 48) + bancos; OS: la tabla y el intérprete (pasar 2/3/7 y MMC3 a la tabla
   sin cambiar lo que hacen) + `probar_ss`.
2. HDL 3b (exportaciones y pausas, mover el FCG al 103) + bancos; tablas del OS + `probar_ss`.
3. Quartus (100, 101, 103) y la consola con el usuario: primero 3a, luego 3b y el FCG en su RBF nuevo.

### 8. Riesgos
- Mover el FCG cambia de RBF juegos que ya funcionaban (16/153/157/159): hay que repasarlos (también la ventana de la
  EEPROM del OS).
- Las direcciones de las variantes del VRC4 (submapper 0 = OR de las dos líneas): escribir en la dirección que valga para
  las dos.
- Los juegos de MMC2 con los latches mal un fotograma si la lectura por `$2007` no los deja bien.
- Tiempos del 100.RBF con el `case` de `ss_map` más ancho (hoy holgados).

## Fase 3: lo implementado (15-12-2026; en la consola, solo una primera prueba en la NES)

### Mappers
- **3a** (100.RBF): 180, 185, 11/144, 66, 71, 79/146, 87, 34, 70, 86, 140, 152, 184, 232, 113, 148, Namco 108 (206, 76, 88,
  95), Taito 33/48 y las variantes del MMC3 118, 37, 47, 115, 189. **3b**: MMC2/MMC4 (9, 10), VRC2/VRC4 (21, 22, 23, 25),
  SS88006 (18), FME-7 (69), Namco 175/340 (210) en el 100.RBF; Bandai FCG (16, 153) en el **103.RBF** (pasó del 100 con sus
  EEPROM y la ventana del modo OS); RAMBO-1 (64, 158) en el 101.RBF. Cobertura de la SD: **2730 de 2993 ROMs (91,2 %)**.
- **Fuente única**: `tools/bios/ss_mapas.py` tiene el modelo de cada mapper (lo que exporta su `sst`) y su tabla de
  reposición. De ahí salen las tablas del OS (`os/herramientas/ss_tablas.py` → `build/ss_tablas.inc`), los vectores del banco
  `hdl/sim/tb_ss_mapas.v` (`hdl/tools/gen_ss_mapas.py`: exportar tras escrituras al azar y reponer con la tabla, para cada
  mapper y configuración) y el modelo del motor de `tools/bios/maquina.py`.
- **OS**: `ss.s` copia al lanzar la tabla del juego a `ss_tabla` (residente); `programa_salida` la interpreta (escribir el
  byte *i*, su nibble alto, una constante, byte | dirección baja; condiciones) antes del código del MMC1/MMC3. MMC2/MMC4:
  el residente deja los latches como estaban leyendo `$0FD8/$0FE8` y `$1FD8/$1FE8` por `$2007` antes del scroll.
- **Contadores exactos** en FME-7, SS88006 y Bandai FCG (se escriben como recarga y se cargan); VRC4, LZ93D50 (sin
  contador escribible), RAMBO-1, Taito 48 y MMC3 arrancan desde la recarga. Pausa en el modo SS en VRC4 (`vrc_irq`), FME-7,
  SS88006, FCG, RAMBO-1 y 48.
- Con el gancho, los mappers no ven las escrituras en `$4200-$43FF` (el sondeo tocaba los registros de `$4100/$4120` de 79,
  146, 113, 115 y 189).
- Quartus (15-12): 100.RBF **72 %** (antes 80 %), 101 67 %, 103 51 %; holguras positivas.

### Issues #32 y #34 (motor versión 3)
- **Teclas rápidas desactivables** (#32): «Desactivada» en Guardar y Cargar de la página de Opciones (índice 9, `$FF` en el
  motor); queda el menú (Arriba+Select).
- **Metroid no guardaba** (#32): hace un strobe y lee `$4016`, y otro strobe y lee solo `$4017`; el motor esperaba 8 lecturas
  de `$4016` y no enganchaba nunca. Ahora vale cualquiera de los dos puertos; a mitad de cualquiera, sin gancho. Medido en
  Mesen2: con la regla vieja, 1 NMI con gancho de 1489.
- **Battletoads** (#34, temblores al ritmo de la música, la demo desincronizada): escribe `$4016` al arrancar y no lee el
  mando en ~1160 fotogramas (sin gancho; luego, con gancho en todos), y su NMI sube tiles a la CHR-RAM con el VBlank justo:
  los 95 ciclos del sondeo lo empujaban fuera. Ahora un strobe sin lecturas solo quita el gancho de un NMI y:
  - **Sondeo corto** en las dos consolas: tras A, B, Select y Start la FPGA dice si sigue (`$43F8` = `$80`); sin Select ni
    Start sale en **~70 ciclos** (antes 95). Queda un retraso fijo por fotograma.
  - **Modo espía** (Famicom: el motor lee el mando en las lecturas del juego y solo engancha con acción, sin retraso):
    está en el motor pero el OS **no lo pide**. Medido en la NES del usuario (15-12-2026, con un OS de diagnóstico que
    pintaba la pantalla): la prueba de la APU del OS (hecha en el modo OS) dice «Famicom» también en la NES, y en mitad
    del juego el bit 0 de las escrituras en `$4016` a veces sigue al dato: con «un strobe a 0» y con «tres strobes 1, 0» la
    NES entraba en el espía y no había gancho (el menú no salía). La última regla del motor (botones vistos en las
    lecturas del juego y el mando suelto) pasaba el modelo de la NES pero no se ha probado en la consola: queda para
    otra versión.
- **Cobra Command** acababa en su menú de Select al cargar (#32): el juego veía el Start/Select de la combinación. Antes de
  volver, el OS espera (hasta 2 s) a que se suelten los botones.
- **Colores con la PPU E de la Famicom y las clónicas** (#32, angel3231mx) y quizá **Zelda II** (#32): la FPGA lleva una copia
  de la paleta con las escrituras del juego (`$42E0-$42FF`, siguiendo `v` con `$2006/$2007`) y la página de la última DMA
  de la OAM (`$43FC`); el OS las usa en vez de leer la paleta y `$2004` (que antes de la PPU G no vale).

### Pruebas
- `tb_ss_mapas` (vectores de los 49 mappers y configuraciones), `tb_ss_motor` (versión 3: Metroid, strobe suelto, sondeo
  corto, espía, paleta, OAM), `make -C hdl sim`; `probar_ss` (mappers de la fase 3, NES y Famicom, teclas desactivadas,
  paleta y OAM sin leer la PPU, esperar a soltar), `probar_os` (página de Opciones con «Desactivada»).

### Consola (15-12-2026, NES del usuario, commit 838d450)
- Menú dentro del juego (en esa NES, Izquierda+Start), guardar y cargar: bien (Battletoads, ranura 1).
- Battletoads (#34) sigue raro en la demo (lo vio el usuario): queda el retraso fijo del sondeo (~70 ciclos por NMI).

### Queda
- Decidir cómo quitar el retraso de Battletoads (#34): elegir la consola en Opciones, probar en la consola la detección
  actual del espía, acortar más el sondeo o una lista de juegos sin gancho. Idea a más largo plazo: un CPLD propio
  (JTAG con una Pi Pico) si el transceptor de `$4000-$41FF` en la NES depende de él.
- Probar en la NES y en la Famicom: Metroid, Cobra Command, Zelda II, SMB3 (DPCM) y un juego por familia nueva (`SS3/`).
- Zelda II: sin reproducir; comprobar en la consola si lo arreglan la copia de la paleta y la OAM.
- Repetir `probar_os.py` y `make -C hdl sim` con la versión final; CHANGELOG y README antes de publicar.

## Cómo ve el mando en la NES el 252.RBF del clon (21-12-2026, decompilado y simulado; falta medirlo)
Con el OS v13 de fábrica y su `252.RBF` (mappers 0/2/7) la tecla de save states funciona en la NES del usuario sin
gancho por fotograma. Analizado con el decompilador (`~/n8-firmware/tools/ep2c5-re`, solo para entender):
- **No muestrea distinto**: toma `cpu_d[0] | cpu_d[1]` en la bajada de M2, como nuestro motor.
- **Cambia el modo del CPLD solo durante la lectura**: `cpld_mode0` es combinacional con la pata de M2; en juego el
  modo es 01 y pasa a **00 en la fase alta de M2 de cada lectura de `$4016`** (A0 = 0: `$4017` no; R/W = 1), y vuelve
  a 01 al bajar M2. En las escrituras del strobe no cambia. En el OS (mapper `$FF`), 11.
- Teclas en los regs 139/140 (bit 7 = A … bit 0 = Derecha), reg 138 = 'S'; al coincidir el byte de 8 lecturas se arma
  una petición y solo entonces la FPGA sirve el vector NMI.
- Nuestras pruebas con modo 00 fijo rompían la pantalla porque lo mantenían durante escrituras y accesos de la PPU.

Siguiente paso: en el 110.RBF de prueba, `$5F20` bit 2 = modo 00 solo con `romsel_n && A == $4016 && R/W && M2`
(combinacional, M2 sin sincronizar), medir «MANDO FPGA» con reg 9 = `$01` y con el bit 3 (como el v13), NES y Famicom.
Si se ve, lo mismo en `ss_motor.v`/`n8_top.v` con el juego corriendo, y el espía sin sondeo vale en las dos consolas
(#32, #34, #36). Detalle de la netlist, banco de simulación y propuesta: nota `252rbf-mando-nes.md` en
`~/.config/Claude/side-session-notes/local_a7e1e717-bc3b-4e82-9416-1685a96722e0/`.

### Medido en la NES del usuario (21-12-2026): funciona
110.RBF de prueba (`$5F20` bit 2) + PRUEBA_S0, OS con el bit 3 del reg 9 al lanzar (`make -C os N8_REG9_JUEGO=8`):
«MANDO FPGA» = «CPU» (`81` con A+Derecha, `58` con B+Arriba+Start), y Abajo+Start dispara el gancho armado por el
mando. Repetido tras recolocar el cartucho. **Hacen falta las dos cosas**: con reg 9 = `$01` y el modo 00 en `$4016`,
la FPGA sigue viendo `$40`; con el bit 3 y sin el modo 00, también. Sin daños en la pantalla con el cartucho bien
puesto. Famicom (mismo OS y RBF): con el modo 00 en `$4016` sigue viendo el mando y el gancho por mando dispara: no rompe nada.
Con el bit 3 aparecen a veces caracteres sueltos mal pintados en la parte fija de S0 (en las dos consolas, ya antes de
activar el modo 00). **Aclarado el 23-12-2026: era un fallo de la ROM S0**, no el bit 3 ni el contacto del cartucho. Su
primer NMI repintaba los 27 valores (~2800 ciclos) y el VBlank dura ~2270: los últimos (filas 17-20) se escribían con la
PPU dibujando y caían fuera de sitio (también sin el bit 3: captura del 21-12 con reg 9 = `$01`). Corregido en `s0.s`
(se pintan con la PPU apagada antes de encender el NMI). En la NES, con el bit 3 activo (MANDO FPGA = CPU con el modo
00) y sin tocar el cartucho, alternando: la ROM vieja salió mal 3 de 3 veces («000FIRMA 58AA», filas 18-19 a medias) y
la corregida bien 4 de 4 («00 FIRMA 55AA», «00/00 8000 00», «78»). Falta: juegos que leen el mando durante el render y
llevarlo a `ss_motor.v`/OS.

## Motor v4: el espía también en la NES (21-12-2026, sin probar aún en la consola)
- `ss_motor.v` (versión 4, `$43E6` = 4): salida `espia00` = juego corriendo (ni sondeo ni modo SS, sin `mem_off`) con el
  reg 144 = 3. `n8_top.v` pide al CPLD el modo 00 con `espia00 && /ROMSEL=1 && A=$4016 && R/W && M2`, sin pasar por clk
  (prioridad: 11 > 00 > 01). El motor sigue confirmando el espía él mismo (`ve_dato`); hasta entonces, el sondeo.
- OS (`ss.s`, `MOTOR_VER = 4`): con el motor, reg 144 = 3 en las dos consolas y el bit 3 del reg 9 del CPLD (el reg 9
  vuelve a `$01` al volver al OS, `arranque.s`). Fuera `N8_ESPIA` (ya es lo normal); `N8_REG9_JUEGO` queda como
  diagnóstico.
- Bancos: `tb_ss_motor` (modo 00 solo en las lecturas de `$4016` del juego con reg 144 = 3; 01 en el sondeo y con
  reg 144 = 1; nunca fuera de esas lecturas); `probar_ss.py` con `tools/bios/maquina.py` v4 (en la NES ve el mando con
  el bit 3 y reg 144 = 3): secciones 1-8 por el sondeo, 9b la NES con el espía (sin gancho sin acción, menú, guardar y
  cargar).
- Falta en la consola: Battletoads, Big Nose, Akumajou Special, Circus Charlie, Captain Planet, The Jetsons (#32, #34,
  #36) en la NES, que no tiemblen y que guardar/cargar/menú funcionen; lo mismo en la Famicom; y los caracteres sueltos
  que se vieron con el bit 3 en S0 (aclarado el 23-12-2026: fallo de la ROM S0, ver arriba).

## Motor v5: sin sondeo (22-12-2026)
Con la v4, Battletoads seguía temblando en la NES: el espía solo se activaba después de que el motor «confirmara» botones
en las lecturas del juego (`ve_dato`) y, hasta entonces (o si no llegaba), el gancho seguía en cada NMI con el sondeo
(63-95 ciclos por fotograma). Como ya sabemos que la FPGA lee el mando en las dos consolas, la v5 quita ese camino:
- `ss_motor.v` (versión 5): el byte del mando sale siempre de las 8 lecturas de `$4016` del juego (modo 00 en esas
  lecturas, `espia00` = juego corriendo con el reg 144 bit 0); el gancho del NMI solo con una acción pendiente. Fuera: el
  sondeo del mando (`$43F4`, la salida corta tras 4 lecturas, `$43FE`), la confirmación (`ve_dato`, `n_visto`) y el reg
  144 bit 1. Se quedan: el aplazamiento si el juego está a mitad de leer el mando, el DMA del DMC en el vector, la
  segunda lectura igual para disparar y no repetir mantenida.
- OS (`MOTOR_VER = 5`): reg 144 = 1 y el bit 3 del reg 9 al lanzar; el programa del gancho (`$4200`) solo lee la acción y
  entra en el modo SS (sin acción, por si acaso, salta al NMI del juego).
- Si una consola no dejara pasar el dato (sin el bit 3, otro CPLD), las combinaciones no harían nada y el juego correría
  igual (sin gancho).
- Bancos: `tb_ss_motor` y `tb_ss_mapas` (vectores de `gen_ss_mapas.py`) entran en el gancho con la combinación del menú;
  `tools/bios/maquina.py` v5; `probar_ss.py` sin el camino del sondeo (8b: sin el dato del mando, nada; 9/9b: la NES).

### Motor v5 en la NES (22-12-2026): Battletoads ya no tiembla
OS v1.3.0.12 + RBF del commit 8b945e7: en la partida, Down+Start guarda, Up+Start vuelve a la escena guardada y Up+Select
abre el menú; el usuario confirma que **ya no tiembla** (issue #34). Límite propio del espía: las combinaciones solo se
ven cuando el juego lee el mando, dos lecturas seguidas (en la intro de Battletoads no lo lee; en el título lee Start una
vez y deja de leer al empezar la partida). Falta: Big Nose, Akumajou Special, The Jetsons (#32, #36), NSF y Famicom.
Después, también en la NES con la v5 (22-12-2026): Big Nose Freaks Out, Akumajou Special y The Jetsons guardan, cargan y
**ya no tiemblan** (confirmado por el usuario): los cuatro juegos de #32, #34 y #36.

## Límites conocidos: repaso del 23-12-2026

### Las combinaciones solo se ven cuando el juego lee el mando (se queda, documentado)
El cartucho no puede leer el mando por su cuenta: el mando avanza un bit con cada lectura de `$4016` de la CPU, y en la NES
la FPGA solo ve el dato en esas lecturas (modo 00 + bit 3 del reg 9). **El OS v13 de fábrica tiene la misma limitación**:
simulado con el 252.RBF decompilado (banco `re252-banco/tb_mando.v`, variante con una sola trama), su petición se arma en
las lecturas del juego y sin ellas no hay nada. La diferencia: el 252 dispara con **una** lectura (la petición queda armada
hasta el siguiente NMI) y nosotros pedimos **dos seguidas iguales**. Lo nuestro es a propósito: si la DMA del DMC corre el
byte un bit, Arriba+Izquierda pasa a ser Abajo+Start (guardaría sin querer y pisaría la ranura) y Abajo+Start pasa a ser
Arriba+Select (el menú). Caso que pierde lo nuestro: un juego que lee el mando una sola vez y deja de leerlo (Start en un
título); manteniendo la combinación, dispara en cuanto vuelve a leer.

### Sonido al cargar en la NES: no era un límite
En la fase 1 se dio por hecho que en la NES la FPGA no veía las escrituras de la APU (`$4000-$4017`) y que al cargar podía
sonar un chasquido. Medido el 23-12-2026 en la NES del usuario con el 110.RBF de prueba (`$5F20` bit 3 = modo 00 en las
escrituras de la APU) y PRUEBA_S1 (escribe en `$4003` un valor distinto en cada fotograma y enseña lo espiado, `$5F0D`, y
las escrituras contadas, `$5F0E`):

| OS | bit 3 del reg 9 | modo 00 en las escrituras | la FPGA ve `$4003` |
|---|---|---|---|
| diagnóstico (`N8_REG9_JUEGO=8`) | sí | no / sí | **sí**, el valor exacto del fotograma anterior |
| beta4 | **no** (MANDO FPGA = `00` con el modo 00 en `$4016`) | no / sí | **sí** |

Las escrituras llegan siempre; lo que no llega sin el modo 00 son las **lecturas** de `$4016`. Y el OS ya lo usaba: la
prueba de `$4009` (`ss.s`, `motor`) da 1 en las dos consolas y `ss_res.s` restaura la APU. Comprobado en los `.sst` de la
SD: todos con «APU válida» = 1, también el de Super Mario Bros. guardado ese día en la NES, con datos reales del juego
(`$4014` = `02`, la página de su OAM; `$4015` = `0F`; el `$A5` de la prueba en `$4009`). El modo 00 en las escrituras no hace
falta: se queda solo en el 110.RBF de prueba. Capturas: side-session-notes/local_b045d6c2-…/capturas-apu/.

### Otros
- Ranuras con clústeres de 64 KiB: 2 en vez de 4 (la cuenta de sectores de `crear`, en `partida.s`, es de un byte y la ROM
  está llena). Se queda documentado.

## Plan de la fase 4a: VRC6 (24, 26) y VRC7 (85) (23-12-2026, pendiente de aprobación)
Primera tanda de los mappers con sonido de expansión. Mismo motor (v5), mismo bloque (versión 2) y mismo menú.

### 1. Lo que hay que guardar
| | Mapper (16 bytes de `sst`, como la fase 3) | Sonido |
|---|---|---|
| VRC6 (101.RBF, 69 %) | 0 PRG 16 KiB, 1 PRG 8 KiB, 2 `$B003` modo, 3-10 CHR R0-R7, 11 recarga, 12 control, 13 contador | 10 registros solo de escritura: `$9000-$9003`, `$A000-$A002`, `$B000-$B002` |
| VRC7 (106.RBF, 81 %) | 0-2 PRG, 3-10 CHR, 11 `$E000` (espejo, RAM, silencio), 12 recarga, 13 control, 14 contador, 15 índice FM | la tabla FM indexada: `$00-$07` (instrumento propio), `$10-$15`, `$20-$25`, `$30-$35` |

El sonido no cabe en los 16 bytes y es imprescindible en el VRC7: el instrumento propio (`$00-$07`) se escribe una vez
al empezar la canción; si no se repone, tras cargar la música sonaría con otro timbre hasta el siguiente cambio de
instrumento.

### 2. FPGA
- **Exportación y pausa** en `mapper_vrc6.v` y `mapper_vrc7.v`: puerto `sst` (los bytes de arriba, tal cual hay que
  volver a escribirlos) y `pausa = ss_os` al `vrc_irq` (que ya tiene `ex_reload`, `ex_ctl`, `ex_cnt`); `ss_map` de
  `n8_top.v` para 24, 26 y 85.
- **Espía del sonido** en la M4K del motor: el mapper saca `snd_we`, `snd_i[5:0]` y `snd_d` en cada escritura de sus
  registros de sonido (VRC6: índice = (página − 9) × 4 + registro, sin `$B003` que es el modo; VRC7: el índice FM de la
  última escritura en `$9010`, solo si es < `$40` y el chip no está silenciado) y `ss_motor.v` la guarda en
  **`$4240-$427F`** (64 bytes libres de la M4K; la misma cola de escritura que la APU y la paleta). El OS la llena de ceros
  al lanzar.
- Ocupación estimada: 101 ~70 LE más (~70 %), 106 ~80 LE (~83 %; holgura actual +2,0 ns: hay que vigilar los tiempos).

### 3. OS
- **Bloque**: la copia del sonido (64 bytes) en la cabecera, **+128..+191** (libre: la cabecera usa hasta +111). Se guarda
  en todos los mappers (ceros si no tienen sonido); la versión del bloque no cambia y los estados viejos se siguen cargando.
- **Tablas** (`tools/bios/ss_mapas.py`, fuente única): clases `VRC6` y `VRC7` con su modelo y su tabla. Origen nuevo
  `('s', i)` = byte *i* de la copia del sonido (código `$C0-$FF`).
  - VRC6: PRG, CHR, modo, sonido (10 entradas con las líneas de cada variante: el 26 cambia A0 y A1) e IRQ.
  - VRC7: PRG, CHR, `$E000` e IRQ por la tabla; el sonido con un `especial` nuevo (4): el residente copia los 64 bytes
    a la M4K y añade al programa de salida un bucle de 16 bytes (`stx $9010 / lda $4240,x / sta $9030`, X = 0-$3F).
- **Contador de IRQ exacto** en los dos, con el truco del SS88006: escribir el contador como recarga, el control (con
  D1 = 1 carga el contador desde la recarga) y después la recarga de verdad. (Si el IRQ está apagado, el contador no
  importa: al encenderlo se carga de la recarga.) Solo queda el preescalador (341) desde cero.
- Sitio: overlay 4 (tablas, 1763 B libres), overlay 5 (135 B) y el residente (210 B): el origen `'s'` y el especial 4
  caben en el residente; si no, se mueve código al overlay 4.

### 4. Lo que no se puede reponer
La fase interna del sonido (posición de la onda del VRC6, envolventes y fase del FM del VRC7): al cargar, las notas
siguen con los registros guardados pero la onda arranca desde donde iba; en el VRC7 una nota que sonaba puede volver a
atacar. El preescalador del IRQ. Lo de siempre (4 pantallas, CHR de 512 KiB, PRG-RAM > 8 KiB).

### 5. Pruebas
- `tb_ss_mapas` (vectores de `gen_ss_mapas.py` con 24, 26 y 85: exportar tras escrituras al azar y reponer con la
  tabla), `tb_ss_motor` (el espía del sonido en `$4240` y que no escribe fuera de juego), `make -C hdl sim` entero.
- `probar_ss.py` con el modelo en `maquina.py`: guardar y cargar en VRC6/VRC7, el sonido repuesto y el contador exacto.
- `probar_os.py`; Quartus del 101 y el 106 (≤ 85 %, sin holguras negativas).
- Consola (NES y Famicom; en la Famicom se oye el sonido de expansión): Akumajou Densetsu (24), Esper Dream 2 o Madara
  (26), Lagrange Point (85, FM) y Tiny Toon Adventures 2 (85 sin FM). Guardar con música, cambiar de zona, cargar: que la
  música vuelva bien (en Lagrange Point, con el mismo timbre).

## Fase 4a: lo implementado (OS) (23-12-2026)
Todo según el plan de arriba, con tres detalles que se decidieron al implementar:
- **Tablas** (`tools/bios/ss_mapas.py`): clases `VRC6` (24, 26) y `VRC7` (85) con modelo y tabla. Origen nuevo `('s', i)` (código
  `$C0 + i` en el OS) = byte *i* de la copia del sonido; especial nuevo `ESP_VRC7 = 4`. Cada modelo tiene `espia(a, v)`, que
  dice (antes de aplicar la escritura) qué índice y dato copia el espía de la FPGA; lo usan `maquina.py` (la M4K del modelo del
  motor, solo con el juego corriendo) y `gen_ss_mapas.py` (la copia esperada en `$4240`). El contador de IRQ (byte 13 en VRC6,
  14 en VRC7) va en `sin_comparar` y se repone exacto: recarga = contador, control (con D1 = 1 lo carga) y la recarga de verdad
  (VRC6 `$F000`/`$F001`/`$F000` con las líneas del 26 cambiadas; VRC7 `$E008`/`$F000`/`$E008`).
- **VRC6**: tabla de 24 entradas (PRG, modo, CHR, 10 de sonido con el origen `'s'`, IRQ). **VRC7**: 15 entradas (PRG, CHR,
  `$E000`, IRQ) y el especial 4.
- **Especial 4: va ANTES de la tabla, no después.** Con `$E000` D6 = 1 el chip ignora el puerto FM (índice y dato), así que si
  la tabla repusiera `$E000` primero y el bucle FM después, un estado guardado con el silencio puesto (o cargado con el juego
  silenciado) dejaría la tabla FM sin reponer y el índice FM mal. El residente (`esp_vrc7`, en `ss_res.s`) escribe `$E000 = 0`,
  repone los 64 registros (`ldx #0 / stx $9010 / lda $4240,x / sta $9030 / inx / cpx #$40 / bne`, 16 bytes copiados de una
  plantilla), escribe el índice guardado en `$9010` y la tabla termina con el `$E000` de verdad. `ss_mapas.reponer` lo modela
  (`escrituras_previas`).
- **Bloque**: la copia del sonido (64 bytes de `$4240-$427F`) va a la cabecera, `+128..+191`, en todos los mappers; al cargar
  (y al restaurar la zona A) vuelve a la M4K, para que valga en el siguiente guardado (las escrituras del programa de salida no
  las ve el espía). `ss.s` (`motor`) la llena de ceros al lanzar. Versión del bloque: sigue en 2.
- Sitio (bytes libres antes → después): overlay 4 1763 → 1549, overlay 5 135 → 29, residente 210 → 104, ROM 1 → 1.

### Pruebas
`tb_ss_mapas` (vectores de 24, 26 y 85, en dos configuraciones los VRC6: exportación, la copia del sonido byte a byte en `$4240`
y la reposición con la tabla y el especial 4), `probar_ss.py` (sección 10b genérica para los tres y 10c: guardar y cargar con
sonido, el contador de IRQ exacto, los 10 registros del VRC6 y la tabla FM del VRC7 con el índice, la copia en la cabecera y en
la M4K, guardar otra vez tras cargar).

### Fase 4a: Quartus (23-12-2026)
- 101.RBF (VRC6): 3236 LE (70 %, antes 69 %), holgura de `clk` +4,07 ns, hold +0,50 ns.
- 106.RBF (VRC7): 3841 LE (83 %, antes 81 %), holgura de `clk` +1,40 ns (antes +2,04), hold +0,50 ns.
- Banco de Mesen2 (5 juegos, 1500 fotogramas): con el motor activo y el espía de sonido, imagen y audio idénticos a sin
  él (Esper Dream 2 y Tiny Toon 2 se separan de Mesen2 igual con y sin save states: diferencia anterior, sin investigar).

### Fase 4a en la Famicom (23-12-2026, OS 1.3.0.13): dos fallos y su arreglo
Guardar y cargar con el menú dentro del juego funcionó en Akumajou Densetsu (24), Mouryou Senki Madara (26) y Lagrange
Point (85): la imagen vuelve a la escena guardada y, en el VRC6, la música vuelve en el mismo cuarto de segundo de la carga
(audio de la capturadora medido por tramos). Dos fallos:
1. **Pitido mientras dura el modo SS** (guardar, cargar, el menú o un mensaje): el OS calla la APU de la consola, pero el chip
   del cartucho seguía sonando con la última nota (tono fijo, RMS ~2000-2800, en la grabación). Arreglo en `n8_top.v`: con
   `ss_os` el nivel que llega a `audio_dac` se queda en el último valor del juego (un nivel fijo no suena). Vale para todos
   los chips (5B, VRC6, N163, MMC5, VRC7, FDS): hay que recompilar los RBF 100, 101, 102, 103, 106 y 254 antes de publicar.
   `tb_ss_motor`: el VRC6 sonando no cambia el nivel en el modo SS y vuelve a sonar al salir (una mutación lo detecta).
2. **VRC7: el audio saturaba al cargar** (picos de 32768, ~4 veces más fuerte durante 5-8 s). La copia guardada era buena;
   el bucle de reposición escribía los 64 índices y en el chip `$x9-$xF` son espejos de `$x0-$x6` (emu2413, Mesen2 y
   `vrc7_fm.v`, `r - 9`): los ceros de `$39-$3E` ponían instrumento 0 y volumen 0 (el máximo) en `$30-$35`. Arreglo: el bucle
   del residente solo repone los 26 registros que existen (`$00-$07`, `$10-$15`, `$20-$25`, `$30-$35`; 27 bytes), y el espía
   de `mapper_vrc7.v` guarda las escrituras a los espejos en su registro de verdad. `ss_mapas.FM_REGS`/`fm_real`,
   `probar_ss` (10c) y `tb_ss_motor` (el espejo `$3A` va a `$31`).
- **Repetido en la Famicom tras el arreglo** (23-12-2026, SD formateada con OS 1.3.0.13 y los RBF 100-103, 106 y 254 nuevos,
  save states en Sí y teclas de fábrica comprobadas): Lagrange Point (85) y Akumajou Densetsu (24): durante el menú, el
  guardado y la carga el audio queda en silencio (RMS 30-120 frente al tono de ~2000-2800 de antes) y tras cargar la música
  vuelve con su nivel normal (VRC7: RMS ~3000, picos ~11000, frente a ~12900 y 32768 saturados de antes; la misma música
  desde el punto guardado). RBF: 100 74 % (+10,49 ns), 101 70 % (+3,62), 102 70 % (+8,74), 103 53 % (+5,62), 106 85 %
  (+1,74, el límite), 254 73 % (+9,23); hold +0,50 en todos.

## Plan de la fase 4b: Namco 163 (19), MMC5 (5) y FDS (254) (24-12-2026, aprobado por el usuario)
Los tres chips con sonido de expansión que faltan. Mismo motor (v5), mismo bloque (versión 2), mismo menú y mismas teclas.
Orden: N163, MMC5, FDS; cada uno se puede probar y cerrar por separado.

### 1. Cobertura
Colección con cabecera de `~/Documents` (juegos licenciados: sin contar *Unl*, *Pirate*, *Aftermarket*, betas, muestras ni
pruebas): 2539 ROMs, 2391 con un mapper ya admitido. La 4b suma 31 del N163 y 30 del MMC5 → **2452 (96,6 %)**, y los
discos del FDS (la carpeta tiene 403 archivos). Cuenta por número de mapper: los límites de siempre (4 pantallas, CHR de
512 KiB) quitan alguno.

Quedan fuera después de la 4b, licenciados: 87 ROMs de unos 30 mappers (75 VRC1, 32 Irem G-101, 157 y 159 Bandai con EEPROM,
80 y 82 Taito X1, 68 Sunsoft-4, 119 TQROM, 65 Irem H3001, 72/92 Jaleco, 67, 78, 89, 93, 73, 154, 207...); cuatro de
ellos (446, 470, 547, 555) no los lleva el firmware. Y los piratas y multijuegos de los RBF 101-105. Casi todos los
licenciados son registros solo de escritura, como los de la fase 3: serían una fase 5.

### 2. Lo que hay que guardar
| | Mapper | Sonido | Memoria |
|---|---|---|---|
| **N163** (102.RBF) | 8 CHR, 4 nametables (y cuáles se escribieron), 3 PRG con sus bits, `$F800`, posición del puerto `$4800`, contador de IRQ (16 bits) | la RAM interna, 128 bytes: ondas y registros de los 8 canales | PRG-RAM 8 KiB |
| **MMC5** (103.RBF) | `$5100-$5107`, `$5113-$5117`, `$5120-$512B`, `$5130`, `$5200-$5206`; los 2 bits altos con que se escribió cada CHR; el último juego de CHR escrito; el tamaño de sprite | `$5000-$5007`, `$5010`, `$5011`, `$5015`; si cada pulso sigue sonando | ExRAM de 1 KiB; PRG-RAM de hasta **32 KiB** |
| **FDS** (254.RBF) | temporizador (recarga, contador, 3 bits), `$4023`, espejo, ventana, cara, cabeza, apoyo | onda (64 bytes), modulador (32 escrituras), `$4080-$408A`, las dos ganancias, el contador y la posición del modulador | RAM de **32 KiB** ($6000-$DFFF) y CHR-RAM de 8 KiB |

### 3. Dónde va
- **`sst` (16 bytes)**: lo que cambia solo o no se deduce de las escrituras. N163: PRG, `$F800`, posición, contador,
  «escritas» y los 8 CHR (16 justos). MMC5: los bits altos de CHR, el último juego y los pulsos (~5 bytes). FDS:
  temporizador, cara, cabeza, banderas, ganancias y modulador (~13 bytes).
- **La copia del espía crece de 64 a 144 bytes**: `$4230-$42BF` de la M4K (hoy `$4240-$427F`; el resto está libre) y
  **+112..+255** de la cabecera (libre). Los índices de la 4a no se mueven (`$4240` = +128), así que los estados de VRC6 y
  VRC7 siguen valiendo.
  - N163: los 128 bytes que el juego escribe por `$4800` y, delante, las 4 nametables. No hace falta leer la RAM por `$4800`.
  - MMC5: último valor de cada registro. El OS la rellena al lanzar con los de encendido (`$5117 = $FF`, `$5100 = 3`...).
  - FDS: onda, tabla del modulador (relativa a su posición) y `$4080-$408A`.
- **ExRAM del MMC5**: sectores 9-10 del bloque, hoy sin uso.
- **Los 24 KiB de RAM que faltan (MMC5 y FDS)**: ranuras de **48 KiB** en lugar de 24, solo en estos dos mappers. El
  archivo sigue siendo de 96 KiB (la creación cuenta los sectores con un byte y la ROM está llena), así que tienen
  **2 ranuras en vez de 4** (1 con clústeres de 64 KiB). El N163 conserva las 4.

### 4. FPGA
- `ss_motor.v`: índice del espía de 8 bits. Con el gancho (sin modo SS), la CPU solo escribe en `$4300-$43FF` de la M4K:
  los registros privados del FDS (`$4210-$4219`) caen encima del programa del gancho y reponerlos lo estropearía.
- `n8_top.v`: `ss_map` y espía para 19, 5 y 254. **El FDS tiene que ver sus escrituras en `$42xx`**: hoy el filtro que
  protege a los mappers 79, 113, etc. se las taparía, y con los save states activos el disco no funcionaría.
- **Pausa en el modo SS**: el contador del N163; en el FDS todo (temporizador, disco fuera, B+Select, sonido y las lecturas
  que reconocen la IRQ); en el MMC5 el sonido (su modo PCM lee `$8000-$BFFF`, donde corre el OS) y la **escritura de la
  ExRAM por la PPU**: al limpiar la pantalla para el menú, el OS pisaría la ExRAM si está puesta de nametable.
- Ocupación estimada (Quartus de la 4a → 4b): 102 70 → ~72 %, 103 53 → ~55 %, 254 73 → ~76 %. El 106 (85 %, el límite)
  solo cambia por el índice del espía: si se pasa, ese cambio se deja fuera de él con una macro.

### 5. OS
- **Reponer antes del VBlank.** La N163 pide 128 escrituras (~1700 ciclos) y el MMC5 unas 55. En el programa de salida, que
  corre justo antes del NMI del juego, se comerían el VBlank (2273 ciclos) y el juego escribiría en la VRAM con la
  pantalla encendida. En su lugar, el residente monta un **programa previo** en la M4K que sale del modo SS (`$43F6`),
  escribe en el chip, vuelve a entrar (`$43F5`) y regresa con `rts`, con el NMI apagado. Se llama las veces que haga falta:
  no hay límite de escrituras. El de salida queda solo con los contadores de IRQ. El mismo mecanismo lee y escribe la
  ExRAM (a través de la RAM de la consola, ya copiada). El VRC7 puede pasar también a él.
- **Sitio** (libres: residente 93 B, overlay 5 18 B, overlay 4 1549 B, ROM 1 B): el código de cada chip no cabe en el
  residente. Después de instalar, el overlay 4 se vuelve a leer en su hueco del banco 8 (`$7000`), que nadie usa durante
  el juego, y el residente lo llama desde ahí. Se mudan a él lo especial del MMC1, el MMC3 y el VRC7 (~300 B que se liberan
  en el residente y en el overlay 5) y entra lo nuevo (~600 B). El OS.BIN no crece.
- **FDS**: hoy no pasa por el código de los save states al lanzar. El overlay 0 (1098 B libres) lo encadena al acabar
  `fds_cargar`, con la misma opción «Save states». Sin tocar la ROM.
- **Los 24 KiB de más** no caben en las zonas A y B: al guardar van directos de los bancos 1-3 a la SD; al cargar se leen
  dos veces, la primera solo para ver que la SD responde bien, y la segunda a su sitio. Sin archivo en la SD, estos dos
  mappers no guardan «solo en memoria»: mensaje de error.
- `ss_mapas.py`: clases `N163`, `MMC5` y `FDS`; la copia pasa a 144 bytes y las tablas distinguen previo y salida.

### 6. Lo que no se puede reponer
- **El contenido del disco (FDS)**: si el juego graba en el disco después de guardar el estado, al cargar el disco se queda
  con lo último grabado. Son hasta 448 KiB.
- La fase de las ondas, las envolventes a medias y la longitud exacta de una nota del MMC5: una nota puede volver a atacar.
- Una IRQ ya pendiente al guardar. La línea del MMC5 se rehace sola en cada fotograma.
- MMC5 con CHR de 512 KiB (Metal Slader Glory): excluidos como hasta ahora, porque el menú usa el último banco. (Desde el 26-12 sí los tienen: ver el final.)
- Si la SD falla justo en la segunda lectura de los 24 KiB, la RAM queda a medias y hay que reiniciar el juego.

### 7. Pruebas
- `tb_ss_mapas` y `tb_ss_motor`: exportar, espiar y reponer cada chip; pausas; la ExRAM intacta tras el menú; el FDS con
  sus registros `$42xx` y el gancho. Con `leer_esperar`/`===` y una mutación por cada prueba nueva.
- `probar_ss.py`: guardar y cargar en los tres, 32 KiB de RAM, 2 ranuras, la SD fallando en cada lectura, lanzar un `.fds`.
  `probar_os.py` y `make -C hdl sim` enteros.
- **Mesen2** (`difftest.py`, `N8_SS=1`) antes de la consola: 5 juegos del 19 y 5 del 5, idénticos con y sin motor; el FDS,
  con `tools/fds`.
- Quartus: como el índice del espía es común, los RBF 100-106 y 254 (≤ 85 %, sin holguras negativas).
- Consola (Famicom y NES; SD formateada y copiada entera, ventana en vivo con audio): Megami Tensei II y King of
  Kings (19); Castlevania III, Laser Invasion y Uncharted Waters (5, RAM grande); Zelda,
  Metroid y un juego con cambio de cara (FDS). Medir silencio en el modo SS y el mismo nivel tras cargar.

### 8. Riesgos
- Salir y volver a entrar en el modo SS a mitad de restaurar es nuevo: se prueba primero, con el VRC7 (ya validado).
- El FDS es el más delicado (registros en `$42xx`, BIOS parcheada, guardar en plena carga del disco): va el último y, si
  se complica, el N163 y el MMC5 no dependen de él.

## Fase 4b: lo implementado (24-12-2026)
Según el plan, con estos detalles decididos al implementar. **Motor versión 6** (el OS y los RBF 100-106 y 254 van juntos:
un RBF anterior con este OS lanza el juego sin save states).

### FPGA
- `ss_motor.v`: índice del espía de 8 bits (`$4200 + snd_i`), copia de 144 bytes en `$4230-$42BF` y, en el gancho fuera del
  modo SS, la CPU solo escribe `$4300-$43FF`.
- `mapper_n163.v`, `mapper_mmc5.v`/`snd_mmc5.v` y `mapper_fds.v`/`snd_fds.v`: exportación, espía y pausa. El FDS exporta las
  dos ganancias con D7 = 1, tal como hay que escribirlas para fijarlas.

### OS
- `ss_prog.s` (overlay 4): monta los programas previos y el de salida a partir de las tablas de `ss_mapas.py`. Los especiales
  del MMC1, el MMC3 y el VRC7 se han mudado ahí. El overlay 4 se queda en `$7000` del banco 8 durante el juego; si al
  recargarlo falla la SD, el juego se lanza sin save states (reg 144 = 0).
- Cada programa previo ocupa como mucho 188 bytes en `$4300`: sale del modo SS, escribe, vuelve a entrar y hace `rts`.
- **Sacar la ExRAM borra la acción pendiente** (el programa pasa por `$43F6`): el residente la lee antes de capturar. Sin
  eso, «Cargar» en un MMC5 acababa guardando.
- El modulador del FDS avanza un paso por cada escritura en `$4088`: antes de reponer la tabla se escriben las de relleno
  que faltan para volver a la posición guardada.
- `fds_ovl.s` encadena el overlay de los save states desde un trozo copiado al búfer `$6600`, porque ese overlay pisa al del FDS.
- Bloque: versión 2, sin cambios para los mappers anteriores. ExRAM en los sectores 9-10; el 5 y el 254 usan ranuras de 96
  sectores (48-95 = bancos 1-3 de la PRG-RAM) y tienen la mitad de ranuras.

### Pruebas en el PC
- `make -C hdl sim`: 41 procesos, sin fallos. `tb_ss_mapas` se reparte en 5 partes.
- `probar_ss.py`: secciones 10b y 10c con los tres mappers nuevos y 10d (memorias internas, dos ranuras, sin archivo, sector
  ilegible, overlay 4 ilegible, lanzar un disco).
- Mutaciones: 12 de 12 en el HDL y 8 de 8 en el OS, detectadas.
- `probar_par.py` reparte las secciones de `probar_os.py` y `probar_ss.py` entre varios procesos.
- Con el OS 1.3.0.15: `probar_ss.py` 277 bien; `probar_os.py` 802 bien (627 con una compilación anterior del mismo código y
  175 con la 1.3.0.15). Ningún fallo.
- Mesen2, 1500 fotogramas, con y sin el motor armado (sin guardar ni cargar): **imagen idéntica en los 13 casos**. Namco 163:
  Megami Tensei II, Erika to Satoru, Final Lap, King of Kings y Rolling Thunder; MMC5: Castlevania III, Just Breed, Laser
  Invasion, Uchuu Keibitai SDF y Uncharted Waters; FDS: Akumajou Dracula, Metroid y Zelda.
  También es idéntica a la del HDL anterior a la 4b (`1fd601e`), así que las diferencias con el propio Mesen2 (8 de los 10
  cartuchos) ya estaban antes.

### Quartus

| RBF | LE | Holgura de clk (ns) |
|---|---|---|
| 100 | 74 % | +9,57 |
| 101 | 71 % | +4,61 |
| 102 (Namco 163) | 71 % | +9,21 |
| 103 (MMC5) | 54 % | +6,22 |
| 104 | 58 % | +9,40 |
| 105 | 74 % | +9,55 |
| 106 | 85 % (3900) | +2,30 |
| 254 (FDS) | 78 % | +10,50 |

Hold mínimo +0,215 ns; ninguna holgura negativa. El 106 está en el límite del 85 %.

### Consola: Famicom (24-12-2026, OS 1.3.0.23)
Con «Save states» en Sí: guardar desde el menú (Arriba+Select), dejar seguir o cambiar algo y cargar al menos dos veces. La
música se comparó en la grabación: mismo pasaje tras cargar.

| Juego | Chip | Resultado |
|---|---|---|
| Megami Tensei II | Namco 163 | bien; nivel ×0,98-1,02 |
| Just Breed | MMC5 | bien; nivel ×0,99-1,00 |
| Castlevania III | MMC5 | imagen bien |
| Uncharted Waters | MMC5 (ETROM) | bien tras el arreglo del banco alto |
| Zelda no Densetsu | FDS | bien; nivel ×1,00-1,02 |
| Metroid | FDS | imagen bien jugando; sonido sin comparar |
| Akumajou Densetsu | VRC6 | bien; nivel ×1,00 |
| Lagrange Point | VRC7 | bien; nivel ×1,00-1,02 |

Con el OS 1.3.0.15 también: King of Kings, Laser Invasion y Akumajou Dracula (FDS), con silencio total al guardar y cargar. En
la última tanda la captura metía un zumbido en las líneas con texto (también en el menú del OS, sin juego): entre esas líneas
el nivel era el del silencio.

Lo que salió en la consola:
- **Uncharted Waters: letras azules después de cargar.** Es una ETROM: su segundo chip de PRG-RAM (8 KiB) responde en los bancos
  4-7 y el juego usa el 5 (`$5113 = 5`). El OS no lo guardaba y, además, los bancos 5-7 son la zona B, por la que pasa la ranura
  al cargar. Ahora la captura guarda en los sectores 16-31 (la CHR-RAM, que con el MMC5 no se usa) el primer banco de RAM con el
  bit 2 que haya en `$5113`-`$5116` (si no hay, el 4), y la carga del MMC5 pasa la zona B a la A antes de restaurar. `pon_mapa`
  dice si hay que escribir el mapper (antes se deducía de la zona). Un MMC5 con CHR-RAM se lanza sin save states.
- **Metroid (FDS): lecturas a medias.** Lee solo 4 bits de `$4016` en el título y uno de `$4017` en cada fotograma. El motor deja
  pasar el gancho si hace 255 ciclos o más que nadie toca `$4016`/`$4017`, aunque la lectura quedara a medias (`calma`).

Límites conocidos:
- En el título de Metroid (FDS) no se abre el menú: el juego no lee las direcciones, y las combinaciones las llevan.
- Una ROM de MMC5 con más de 40 KiB de PRG-RAM (caseras) solo guarda los bancos 0-3 y uno de los altos.
- El Select o el Start de la combinación llega también al juego: en Zelda, Select es la pausa, y se guarda en pausa.
- Durante la lectura del disco el FDS tiene el NMI apagado y el menú no se abre hasta que acaba.

Pruebas en el PC con ese OS: `probar_ss.py` 328 bien y `probar_os.py` 802 bien, sin fallos.
Mesen2 repetido con el motor definitivo (con `calma`): los 13 casos siguen idénticos con y sin el motor armado, 1500 fotogramas
cada uno, y también iguales al HDL anterior a la 4b.

**Falta la NES.**

## Plan de la fase 5: los mappers con licencia que faltan (24-12-2026, aprobado por el usuario)
Mismo motor, mismo bloque (versión 2) y mismas teclas. Los cuatro lotes están hechos (ver «Fase 5a» a «Fase 5d»); con el 5d
va también el 30, que este plan dejaba fuera, y con el 5e, el 13, el 28 y el 96.

### Cobertura
Juegos de la colección con cabecera de `~/Documents`, por nombre único y sin contar *Unl*, *Pirate*, *Aftermarket*, betas ni
muestras: 94 ROMs en 27 mappers. La propuesta cubre **87 en 22 mappers**.

| Lote | RBF (LE hoy) | Mappers (ROMs) | Total |
|---|---|---|---|
| **5a** | 101 (71 %) | 75 VRC1 (8), 32 Irem G-101 (9), 65 Irem H3001 (4), 80 y 207 Taito X1-005 (7+1), 82 Taito X1-017 (4), 68 Sunsoft-4 (5), 67 Sunsoft-3 (2), 89 y 93 Sunsoft-2 (1+3), 72 y 92 Jaleco (3+2), 78 (2) | 51 |
| **5b** | 103 (54 %) | 157 Datach (14), 159 Bandai con 24C01 (7) | 21 |
| **5c** | 100 (74 %), 102 (71 %), 104 (58 %) | 119 TQROM (4), 154 (1); 188 Karaoke Studio (5), 97 (2), 94 (1); 73 VRC3 (1) | 14 |
| **5d** | 102 | 77 Napoleon Senki (1) | 1 |

Fuera: 13, 30 y 96 (CHR-RAM de 16 o 32 KiB; el bloque guarda 8), 105 (temporizador de 30 bits que no se puede reponer con
escrituras) y 268 (sus 2 ROMs son de 2 MiB y el OS admite 512 KiB de PRG). Son 7 ROMs.

### Lo que hay que guardar
- **Solo registros de escritura, de 1 a 13 bytes** (caben en los 16 de `sst` y se reponen con una tabla): 75, 32, 80, 207, 82,
  68, 89, 93, 78, 94, 97, 188 y 154.
- **Con contador de IRQ**: 65 (16 bytes justos), 67 (además, qué mitad del contador toca escribir) y 73. Van en el programa de
  salida, como en la fase 3.
- **72 y 92**: el chip carga con el flanco de D7/D6: hay que escribir banco, flanco y último valor. **89/93 y 92** distinguen
  «aún no escrito»: ese bit se exporta y, si vale 0, no se escribe nada.
- **119**: el mapper ya exporta lo del MMC3; tiene CHR-ROM y CHR-RAM a la vez y hoy se guarda una u otra según la cabecera.
- **157 y 159**: el chip es el del 16, ya admitido. Faltan la segunda EEPROM y el lector de códigos del 157.
- **77**: CHR-RAM repartida entre patrones y nametables. Por eso va el último.

### Riesgos, por comprobar antes de escribir código
- **68**: nametables desde CHR-ROM. En el modo SS hay que volver a la CIRAM, como en el Namco 163.
- **Sitio en el OS: resuelto (paso 0).** El overlay 4 tenía 48 bytes libres y las tablas nuevas piden unos 400-600. Lo que solo se
  usa al lanzar (`ss_preparar`: el archivo, las teclas y el programa del gancho) ha pasado al overlay 2, con la EEPROM, y el 4 se
  queda con las tablas y `ss_prog.s`, que son lo que hace falta durante el juego: **1285 bytes libres** (overlay 2: 1606).
- **RBF 101**: 10 módulos nuevos exportando a la vez. Estimación sin medir: de 71 % a 75-78 % (límite, 85 %). El 106 no se toca.

### Pruebas
Las de las fases anteriores: vectores de `tb_ss_mapas` y una mutación por mapper, `probar_ss.py`, `probar_os.py`, Mesen2 con y
sin motor, Quartus de 100-104 y un juego por mapper en la Famicom y en la NES.
Orden recomendado: 5a (más de la mitad de los juegos en un solo RBF), 5b, 5c y 5d.

## Fase 5a: lo implementado (24-12-2026)
Los 13 mappers del lote 5a, todos en el 101.RBF: 75, 32, 65, 80, 207, 82, 68, 67, 89, 93, 72, 92 y 78. Sin cambios en el motor,
el bloque ni las teclas; el OS y el 101 van juntos (con un 101 anterior, el OS nuevo guardaría esos mappers sin sus registros).

- **65**: contador exacto: se escribe como recarga, `$9004` lo carga y después va la recarga de verdad.
- **67**: el contador entra en dos mitades por `$C800`. Si el juego estaba a medias, se repite la primera al final.
- **72 y 92**: se escriben 0, el banco de PRG, el de CHR y el último dato del juego: los dos bancos se cargan y D7/D6 quedan igual.
- **89 y 93**: si el juego aún no había escrito el registro, no se escribe nada (hasta entonces manda la cabecera).
- **78**: el OS rechaza las cabeceras de 4 pantallas, pero en el 78 ese bit es el espejo de Holy Diver: excepción en `ss.s`.

**Arreglo en el FDS (fase 4b).** Al cargar, las envolventes de `$4080` y `$4084` se quedaban paradas hasta la siguiente
escritura del juego: la ganancia se escribía al final, con D7 = 1. Ahora el chip exporta si estaban en marcha (byte 4, D7 y D6)
y su sentido, y la tabla repite la última escritura del juego solo en ese caso. La copia de `$408A` empieza en `$E8`, el valor de
encendido. Los estados anteriores se cargan como antes. El banco no lo veía: sus vectores fijaban siempre las envolventes.

### Pruebas en el PC
- `tb_ss_mapas`: una semilla por mapper y de 4 a 8 rondas en los nuevos. Mutaciones: 15 de 15 detectadas.
- `probar_ss.py`: 356 bien, sin fallos.
- Quartus: 101, 71 → 76 % (3495 LE), clk +6,34 ns; 254, 78 % (3596 LE), +8,35 ns; ninguna holgura negativa.

### Pruebas en la NES (24-12-2026, OS 1.3.0.30)
En cada juego: guardar, seguir jugando y cargar dos veces; se comparan la imagen y el sonido grabado. Todos bien.

- Fase 4b: Megami Tensei II (N163, en el título), Uncharted Waters (MMC5, en su menú) y Metroid (FDS, en la pantalla de
  partidas y jugando, ya con el arreglo de las envolventes).
- Fase 5a, jugando: Image Fight (32), Spartan X 2 (65), Fantasy Zone II (67), After Burner (68), Pinball Quest (72), Ganbare
  Goemon (75), Holy Diver (78), Kyonshiizu 2 (80), Mito Koumon (89), Moero!! Pro Soccer (92), Fantasy Zone (93) y Fudou Myouou
  Den (207). SD Keiji Blader (82), en la escena inicial.
- Metroid no abre el menú en su título: ahí solo lee 4 botones.
- Image Fight a veces deja una nota fija de 391 Hz al cortar la demostración con Start a los 2 s. Es del propio juego: Mesen2, sin
  nada del N8, la reproduce.

### Pruebas en la Famicom (24-12-2026, OS 1.3.0.30)
- Bien, jugando: Metroid (FDS) y los mismos 13 juegos del lote 5a. SD Keiji Blader (82), esta vez manejando al personaje.
- Las partidas guardadas en la NES se cargan en la Famicom con la misma SD (Metroid y 12 de los 13; con Image Fight no se comprobó).
- **Por aclarar**: el primer lanzamiento de Metroid tras encender la consola se quedó en negro; el segundo arrancó bien. Falta
  repetirlo recién encendida para saber si es un fallo del arranque en frío o un mal contacto.

Pruebas del PC con este OS: `make sim` bien, `probar_os` 802 bien y 0 fallos, y en Mesen2 los save states no cambian ningún
fotograma en 20 juegos del lote 5a y 3 discos (1500 fotogramas cada uno).

## Fase 5b: lo implementado (24-12-2026)
Los Bandai con EEPROM serie, en el 103.RBF: **157** (Datach) y **159**. Además, la EEPROM entra en el estado, también en los
juegos del 16 con pila (Dragon Ball Z II y III, Rokudenashi Blues...), que hasta ahora se guardaban sin ella. Sin cambios en el
motor, la versión del bloque ni las teclas. El OS y el 103 van juntos.

- **Registros**: el chip es el del 16 y ya exportaba lo mismo. En el 157 no se reponen los 8 registros de CHR: con CHR-RAM no
  hacen nada y escribir `$8000-$8003` movería el reloj de la 24C01 del cartucho (Battle Rush).
- **Ventana en el modo SS**: la del modo OS (`$5400-$54FF` la principal, `$5500-$557F` la del cartucho, `$5580-$55BF` se lee
  `$A5`) y, solo aquí, el protocolo de cada chip en 5 bytes: `$55C0-$55C4` y `$55C8-$55CC` (modo, bit, líneas, salida, direcciones y
  dato a medias). Así vale guardar a mitad de una transferencia. En el modo SS el protocolo está quieto.
- **Bloque**: esos 512 bytes, en los sectores 9-10, que solo usaba el MMC5 (`ss_prog.s`: `eep_sacar` y `eep_poner`). Los 64 `$A5`
  dicen que la EEPROM está. Un estado anterior del 16 no los lleva: se carga igual y la EEPROM se queda como está.
- **La partida (`.srm`)** sigue el camino de siempre: al volver al menú con RESET se guarda lo que haya en la EEPROM, así que
  después de cargar un estado se guarda la del estado.
- **Lector de códigos del 157**: no hay nada que guardar; el N8 no lo tiene y D3 se lee siempre 0.

**Arreglo de la 4b, sin publicar.** En el 16 con pila, `lanzar.s` leía el overlay de la EEPROM en el banco 8 después de preparar los
save states, y pisaba el overlay 4, que se queda ahí con el código que repone el juego: cargar un estado lo habría colgado. Ahora
la partida pasa a la EEPROM antes. No se había visto porque ninguna prueba lanzaba un 16 con pila; ya la hay.

### Pruebas en el PC
- `tb_eeprom_direct`: una transferencia en cada chip (24C02, 24C01 y los dos del Datach) cortada en cada muestra: guardar,
  estropearlo todo, cargar y seguir; lo que se lee y la memoria final son los mismos.
- `tb_ss_mapas`: el 157 y el 159, y la ventana en el modo SS con el top entero (16, 157 y 159). Mutaciones: 16 de 16 en la FPGA y
  4 de 4 en el OS.
- `probar_ss.py`: 414 bien (54 nuevas, apartado 10f); `probar_os.py`: 802 bien; sin fallos.
- Quartus: 103, 54 → 58 % (2665 LE), clk +5,79 ns, ninguna holgura negativa.
- `make sim` entero, bien.
- Mesen2, 17 juegos (7 del 157, 5 del 159 y 5 del 16 con pila), 1500 fotogramas: los save states no cambian ninguno. Los 12 del 157
  y el 159, idénticos a Mesen2. En tres Dragon Ball Z del 16 hay de 1 a 52 fotogramas con hasta 8 píxeles distintos, también sin
  save states; sin investigar.

### Pruebas en la Famicom (24-12-2026, OS 1.3.0.35)

- 159 (Dragon Ball Z - Kyoushuu! Saiya Jin), 157 (Gekitou Tenkaichi Budoukai y Battle Rush, que usa las dos EEPROM) y 16 con pila
  (Dragon Ball Z II): guardar, seguir y cargar dos veces, bien. El estado del 159 también carga tras apagar la consola.
- La EEPROM vuelve con el estado, en el 159 y en el 16: ranura 1 antes de grabar en el juego y ranura 2 después. Tras cargar la 1
  y relanzar, el juego no ve la partida; tras cargar la 2, sí (el 159 además la continúa). En el 157 no se ha comprobado así: no
  hay forma de grabar sin pasar tarjetas.
- Metroid, lo primero tras encender: arrancó bien. Con el negro anterior son un fallo en dos arranques en frío; no se da por cerrado.

### Pruebas en la NES (24-12-2026, OS 1.3.0.35)

- Los mismos cuatro juegos: guardar, seguir y cargar dos veces, bien. Los estados hechos en la Famicom cargan en la NES.
- La EEPROM vuelve con el estado en los dos sentidos, en el 159 y en el 16, también con una ranura guardada en la NES.

## Fase 5c: lo implementado (24-12-2026)
Los mappers 119 y 154 (100.RBF), 94, 97 y 188 (102.RBF) y 73 (104.RBF). Sin cambios en el motor, el bloque ni las teclas; el OS y
los tres RBF van juntos.

- **119 (TQROM)**: tiene CHR-ROM y 8 KiB de CHR-RAM (0x7C000 de la SRAM CHR). En el modo SS la FPGA enseña esa RAM y la deja
  escribir, y el OS la guarda en el sitio de siempre aunque la cabecera traiga CHR-ROM (`hay_chr_ram`, en `ss_res.s`).
- **154**: la pantalla única (D6 de cualquier escritura) va en el byte 8, con el registro elegido: la última escritura de la tabla
  repone los dos. El bit de 4 pantallas de la cabecera no impide los save states, como en el 78.
- **94, 97 y 188**: el último dato escrito.
- **73 (VRC3)**: el contador no corre en el modo SS y se repone exacto (se escribe como recarga, `$C000` lo carga y luego va la
  recarga de verdad). Excepción: con la IRQ parada y D0 de `$C000` a 1, unos ciclos de adelanto. Como en los demás, una IRQ ya
  pendiente no se vuelve a levantar.

### Pruebas en el PC
- `tb_ss_mapas`: vectores de los seis y pruebas dirigidas del contador del 73 y de la CHR-RAM del 119. Mutaciones: 15 de 15 en la
  FPGA y 4 de 4 en el OS.
- `probar_ss.py`: 433 bien (apartado 10h, nuevo); `probar_os.py`: 802 bien.
- Quartus: 100, 74 % (3424 LE), clk +9,49 ns; 102, 73 % (3342 LE), +8,38 ns; 104, 59 % (2736 LE), +9,07 ns; ninguna holgura negativa.
- `make sim` entero: sin fallos.
- Mesen2, 11 juegos, 1500 fotogramas: con y sin save states, iguales en los 11. Contra Mesen2, 10 idénticos; Devil Man difiere en 32 fotogramas sueltos entre el 577 y
  el 734, igual que con la FPGA de antes del 5c (760 fotogramas comparados): no viene de los save states. Sin investigar.

### Pruebas en consola
**NES, 24-12-2026 (OS 1.3.0.38)**: los seis bien. En cada uno se guarda, se cambia la escena y se carga, dos veces; la música que
sigue se compara con la de después de guardar (nivel y parecido del espectro).

| Mapper | Juego | Resultado en la NES |
|---|---|---|
| 119 | Pin Bot | bien, con la bola en movimiento; gráficos de CHR-ROM y CHR-RAM correctos |
| 154 | Devil Man | bien, jugando; nivel x0,99-1,00, espectro 0,93-0,95; sin parpadeos con la escena quieta |
| 94 | Senjou no Ookami | bien, jugando y en la demostración; nivel x0,99-1,00, espectro 0,96 |
| 97 | Kaiketsu Yanchamaru | bien, jugando y en el título; música medida desde «PLAYER 1 START»: nivel x1,01, espectro 0,93 |
| 188 | Karaoke Studio | bien, en plena canción; nivel x1,01-1,04, espectro 0,95-0,96 |
| 73 | Salamander | bien, jugando; la barra de estado (IRQ) no cambia tras cargar; espectro 0,90-0,97 |

- La pantalla queda en negro 1-1,5 s al cargar (cinco cargas medidas en el 119).
- En Kaiketsu Yanchamaru el menú no se abrió dos veces, mientras moría el personaje y en «GAME OVER». Se atribuye a que el juego no lee ahí
  el mando (el motor v5 lo toma de esas lecturas); no se ha comprobado con una traza.

**Famicom, 24-12-2026 (la misma SD)**: los seis bien, con los mismos juegos y el mismo ciclo, en la ranura 2: nivel x0,98-1,01 y
espectro 0,94-0,98 en los seis (en el 97, comparando dos cargas entre sí). Los seis estados guardados en la NES (ranura 1) cargan en
la Famicom.

- Metroid (FDS), lanzado lo primero con la Famicom recién encendida: bien. Van 3 arranques en frío con 1 en negro; sigue abierto.

El cruce contrario (estados de la Famicom en la NES) no se ha probado en este lote: el usuario lo dejó así.

## Fase 5d: lo implementado (24-12-2026)
Los mappers 77 (Napoleon Senki) y 30 (UNROM 512), los dos del 102.RBF. El usuario pidió el 30, que el plan dejaba fuera. Mismo
bloque (versión 2) y mismas teclas; el OS y el 102.RBF van juntos. Son 78 mappers con save states.

- **Registro**: el último dato escrito, como el 94. En el 30 se repone en `$C000`: con pila en la cabecera (la flash),
  `$8000-$BFFF` no llega al registro.
- **77, la CHR**: tiene CHR-ROM y 6 KiB de CHR-RAM en 0x7C800 de la SRAM CHR. El modo SS enseña esa zona, igual que en el TQROM, y va en el
  sitio de siempre del bloque.
- **30, la CHR-RAM de 32 KiB**: los bits 2-1 de `$43F7` eligen el banco de 8 KiB que se ve en el modo SS. El banco 0 va en el sitio de
  siempre. Los bancos 1-3 van detrás, en los sectores 48-95: la ranura es la grande del MMC5 y el FDS, así que hay **2 ranuras** y
  sin archivo da «Error de la SD». Pasan por los bancos 1-3 de la PRG-RAM, que el 30 no tiene, y solo se escriben en la CHR
  después de leer la ranura entera: una carga fallida no toca nada.
- **Cuatro nametables**: en el modo SS se ven en `$2000-$2FFF`. Las dos de más van en los sectores 32-35, el sitio de la PRG-RAM.
  El bit de 4 pantallas de la cabecera ya no impide los save states en estos dos mappers.
- El 30 no graba la flash del cartucho (ya era así): eso no cambia ni entra en el estado.

### Pruebas en el PC
- `tb_ss_mapas`: vectores de los dos (el 30, con cuatro cabeceras) y pruebas dirigidas de la CHR-RAM, los bancos y las
  nametables. Mutaciones: 8 de 8 en la FPGA y 9 de 9 en el OS.
- `probar_ss.py`: 500 bien (apartado 10i, nuevo); `probar_os.py`: 802 bien.
- Quartus: 102, 72 % (3316 LE); ninguna holgura negativa. Los demás RBF no cambian de función y no se han recompilado.
- `make sim` entero: sin fallos. (`tb_ss_mapas` hay que partirlo en 5, como hace `run_sim.py`: con 4 partes caen dos bloques del 254 en el
  mismo proceso y su RAM de onda, que no se borra entre juegos, da 5 fallos falsos.)
- Mesen2, con y sin save states: iguales entre sí y a Mesen2 en Napoleon Senki (1249 fotogramas), Twin Dragons (953) y, con 400
  fotogramas, Black Box Challenge, The Legends of Owlia, Battle Kid 2, Alex Islands, Project DART y Mega Man 2. Los dos primeros
  iban a 1500 y se cortaron por tiempo.

### Pruebas en consola
**Famicom, 24-12-2026 (OS 1.3.0.44)**: los dos bien. En cada juego se guarda jugando, se cambia la escena y se carga, dos veces. La
música es la que sigue a cada carga, comparada con la de después de guardar.

| Mapper | Juego | Resultado en la Famicom |
|---|---|---|
| 77 | Napoleon Senki | bien, en el mapa de batalla (se desplaza en las cuatro direcciones, también tras cargar); nivel x0,98, espectro 0,90-0,91 |
| 30 | Black Box Challenge (4 pantallas) | bien, jugando; nivel x0,99, espectro 0,98 |
| 30 | Twin Dragons, Demo 3 (pantalla única) | bien, jugando; nivel x1,00, espectro 0,98 (una sola comparación) |
| 30 | Battle Kid 2 | bien, jugando, en la ranura 2; nivel x1,00, espectro 1,00 |

- En el 30, cargar tarda unos 3 s desde que se pulsa hasta volver a ver el juego (tres medidas en Black Box Challenge): lee el doble de sectores.
- En Napoleon Senki el menú tarda 1,4-1,7 s en verse (cuatro medidas).
- Metroid (FDS), lanzado lo primero con la Famicom recién encendida: bien. Van 4 arranques en frío con 1 en negro.

**NES, 24-12-2026 (la misma SD)**: los dos bien, con los mismos juegos y el mismo ciclo, dos cargas en cada uno, en la ranura que
no usó la Famicom.

| Mapper | Juego | Resultado en la NES |
|---|---|---|
| 77 | Napoleon Senki | bien; nivel x0,99-1,00, espectro 0,90-0,91 |
| 30 | Black Box Challenge | bien; nivel x1,00, espectro 0,97-0,98 |
| 30 | Twin Dragons, Demo 3 | bien; nivel x1,00, espectro 0,96-0,97 |
| 30 | Battle Kid 2 | bien; nivel x1,02-1,03, espectro 1,00 |

Los cuatro estados guardados en la Famicom cargan en la NES (cargados desde el título o los logos). El cruce contrario no se ha probado en
estos dos mappers.

## Fase 5e: lo implementado (24-12-2026)
Los mappers 13 (CPROM: Videomation), 28 (Action 53) y 96 (Oeka Kids), los tres del 102.RBF y a petición del usuario. Mismo bloque (versión 2) y
mismas teclas; el OS y el 102.RBF van juntos. Son 81 mappers con save states. Ninguno de los tres tiene PRG-RAM.

- **CHR-RAM**: los bits 2-1 de `$43F7` eligen el banco de 8 KiB que se ve en el modo SS, como en el 30. El **28 y el 96** (32 KiB) usan la
  ranura grande: **2 ranuras**, y sin archivo, «Error de la SD». El **13** (16 KiB) guarda sus otros 8 KiB en los sectores 32-47, el sitio de la
  PRG-RAM: ranura normal, **4 ranuras**, y sin archivo guarda en la PRG-RAM.
- **13**: el último dato escrito, en `$8000`.
- **28**: cinco bytes: el registro elegido en `$5000` (D7 y D0), CHR, PRG interno, modo y PRG externo. El espejo de pantalla única lo cambia
  la última escritura de CHR, PRG interno o modo, así que se exporta en el D4 de CHR y al cargar CHR se escribe el último: 9 escrituras.
- **96**: el último dato y las A9-A8 con que la PPU entró en las nametables, que eligen el banco de `$0000-$0FFF`. No las mueve la CPU: el
  residente las repone (especial 4) leyendo por `$2007` `$2xD8` o `$2xE8`, con la PPU en `$0000` justo antes. El `$2006` con que se
  repone el scroll no las vuelve a mover. También tras guardar o salir del menú: las lecturas del modo SS las cambian.
- **Los Oeka Kids no abren el menú**: los dos juegos escriben en `$4016`, pero nunca lo leen: solo leen la tableta por `$4017`. El motor ve la
  combinación en las lecturas de `$4016` del propio juego, así que con ellos no hay forma de guardar ni de cargar. El estado del 96 está
  hecho y probado en el PC, pero hoy ningún juego de la colección lo puede usar.

### Pruebas en el PC
- `tb_ss_mapas`: vectores de los tres (el 28, 16 rondas; el 96, con la PPU entrando y saliendo de las nametables) y pruebas dirigidas de los
  bancos, de la salida del 96 y de que sus A9-A8 no salen en los demás mappers del módulo. Mutaciones: 14 de 14 en la FPGA y 11 de 11 en
  el OS. `make sim` entero: sin fallos.
- `probar_ss.py`: 543 bien (apartado 10i, ampliado); `probar_os.py`: 802 bien; las dos con el binario preparado para la consola (1.3.0.49).
- Quartus: 102, 73 % (3342 LE); ninguna holgura negativa. Los demás RBF no cambian de función y no se han recompilado.
- **El modelo del PC daba el NMI en mitad de la salida**: lo da cada N instrucciones, y al cambiar la duración del código cayó dentro del
  programa de salida en 5 mappers ajenos a este lote (115, 80, 157, 159...). En la consola no cae ahí: el residente enciende el NMI justo después
  de ver el VBlank y borrar su bandera. Corregido en `maquina.py` solo para ese tramo.
- Mesen2, 400 fotogramas, con y sin save states: iguales entre sí los diez juegos, y a Mesen2 nueve (Videomation, Volshebnaya Palitra, los dos
  Oeka Kids, NESDev '19 Compo Cart, Action 53 Function 16, Double Action 53, Miroh y Minekart Madness). En Filthy Kitchen, Mesen2 se queda
  en una pantalla lisa y nuestro HDL llega al título, igual que con el RTL de antes de este lote. Los Oeka Kids no pasan de una pantalla fija.

### Pruebas en consola
- **NES, 25-12-2026** (OS 1.3.0.49): guardar jugando y cargar dos veces, bien en los dos mappers. **13**: Videomation; el dibujo vuelve exacto
  y desaparece lo pintado después de guardar. **28**: Miroh (piezas, personaje y puntuación) y Streemerz, dentro de Action 53 Function 16
  (posición y scroll; el sonido tras cargar es el de después de guardar, correlación 0,997 o más).
- Videomation abre su barra de herramientas con el Select de la combinación: es del juego, y Select la cierra.
- **Famicom, 25-12-2026** (la misma SD): los mismos tres juegos, bien. Las partidas guardadas en la NES cargan en la Famicom: Videomation sobre
  un lienzo vacío, Miroh sobre otro laberinto y Streemerz desde la pantalla de título del recopilatorio. El cruce contrario no se ha probado.
- El 96 no se puede probar en consola (el menú no se abre).
- Metroid (FDS), primer juego tras encender la Famicom: bien. Van 5 arranques en frío y un solo fallo (pantalla negra), sin explicar.

## Plan de la fase 6: los mappers sin licencia que faltan, en tres tandas (25-12-2026, propuesta)
De los 200 mappers que carga el firmware, 81 tienen save states y 119 no. Uno de ellos, el 239, es nuestra placa de prueba (110.RBF) y no
necesita nada: quedan **118**. El reparto es por el circuito que comparten en el HDL, que es lo que decide el trabajo. ROMs: las de
`~/Documents`, por nombre único.

| Tanda | Qué tienen en común | Mappers | ROMs |
|---|---|---|---|
| **6a** | registros sencillos, sin IRQ y con 8 KiB de PRG-RAM y CHR-RAM como mucho | 60 | 307 |
| **6b** | un MMC3 (o un clon) con registros añadidos | 33 | 308 |
| **6c** | IRQ propia, o memoria que no cabe en el estado de hoy | 25 | 134 |

### Tanda 6a: registros sencillos (60)
- `mapper_latch` (102), 34: 15, 31, 38, 51, 57, 58, 60, 61, 101, 107, 108, 145, 149, 164, 171, 175, 177, 190, 200, 201, 202, 203, 212, 213,
  214, 216, 221, 227, 229, 231, 240, 242, 244 y 246.
- Sachen y TXC (101), 14: 36, 132, 133, 136, 137, 138, 139, 141, 143, 147, 150, 172, 173 y 243.
- Sueltos, 12: 41, 46, 112, 151, 156, 193, 228 y 241 (101); 234, 286 y 319 (104); 59 (105).
- Con truco: el 60 cambia de juego con el reset y el 175 aplica el banco al leer `$FFFC` (no se reponen con escrituras normales); los TXC
  tienen un acumulador que hay que rehacer con una secuencia. El 151 usa el módulo del 75, que ya se exporta.

### Tanda 6b: familia del MMC3 (33)
- `mapper_mmc3b` (104; en el 102 hasta la fase 6b), 19: 12, 44, 45, 49, 52, 74, 134, 182, 187, 191, 196, 197, 198, 199, 205, 238, 245, 249 y 250.
- `mapper_mmc3c` (105), 10: 114, 121, 165, 192, 194, 195, 208, 215, 219 y 248.
- Con módulo propio o alias, 4: 220 (alias del 4, en el 100), 116 (102; en el 105 hasta la fase 6b), 176 (105) y 268 (104).
- El núcleo del MMC3 ya se guarda y se repone (4, 115, 119, 189...): falta lo añadido por cada placa. El 165 cambia de banco con lo que lee la
  PPU, como el MMC2. Los difíciles, al final: 176 y 268, con hasta 256 KiB de CHR-RAM (el 176, además, 32 KiB de PRG-RAM), que no caben
  en la ranura grande. Sin decidir: admitirlos solo cuando el juego use 8 KiB.

### Tanda 6c: IRQ propia o memoria extra (25)
- IRQ por ciclos de CPU, 11: 27, 183 y 252 (módulo del VRC4, que ya se exporta; 100); 40, 42, 50, 106, 142 y 56 (104); 83 y 253 (105).
- IRQ por líneas, 7: 91, 117 y 222 (104); 35, 90, 209 y 211 (105).
- Especiales, 7: 168 (IRQ y 64 KiB de CHR-RAM), 178 (32 KiB de PRG-RAM), 103 (dos páginas de PRG-RAM), 111 (32 KiB de CHR-RAM, con las
  nametables dentro), 99 (4 pantallas, VS System), 186 (BIOS y RAM por bancos) y 105 (temporizador de 30 bits que no se repone con escrituras).

### Antes de empezar
- **Sitio en el OS**: cada mapper gasta 3 bytes de lista y su tabla. Con 118 más, la estimación es de 1,3 a 1,6 KiB, y el overlay 4 tiene 724
  bytes libres: hay que hacer sitio antes de la 6a, o leer las tablas de la SD.
- **Mappers de más de 255** (268, 286 y 319): la lista de admitidos del OS guarda el número en un byte.
- **RBF**: el 101 (76 %) y el 102 (73 %) reciben casi toda la 6a; el límite es el 85 %. Se mide al hacerlo.
- El menú solo se abre si el juego lee `$4016`; con tableta, teclado o pistola puede no abrirse, como en los Oeka Kids.

## Fase 6a: lo implementado (25-12-2026)
Save states en los 60 mappers de la tanda 6a. Con ellos son 141 de los 199 que carga el firmware para jugar.

### En la FPGA
- Cada mapper exporta sus registros por `sst` (hasta 11 bytes, el 112), como en las fases anteriores. `ss_map` (en `n8_top.v`) elige la fuente también
  con los números de más de 255.
- **`repon`** (nueva salida de `ss_motor.v`): vale 1 mientras el programa de la M4K escribe en el mapper. Con ella se repone lo que un juego no
  puede escribir: el contador de resets del 60, el banco que el 175 aplica al leer `$FFFC`, los dos registros del 108 por separado y los
  bancos del 234, que un juego cambia leyendo la ROM.
- **`gancho`**: 1 mientras corre el código de los save states. Con ella, sus lecturas no mueven el bit Y de los TXC ni los bancos del 234.
- Las escrituras en `$4200-$43FF` solo se ocultan al mapper dentro del gancho. Antes se ocultaban siempre que hubiera save states, y el 36
  tiene ahí su registro de CHR.
- El 51 solo lleva CHR-RAM, diga lo que diga la cabecera: se guarda y se repone siempre.

### En el OS
- Las tablas de los mappers nuevos van en el **overlay 2** (macro `ss_grupo2`). Al lanzar, `ss.s` copia la del juego al banco 8
  (`SS_TABLA`, `$6600`), y `ss_prog.s` la usa si el mapper no está entre los de las fases anteriores.
- **Mappers de más de 255**: `ALIAS` les da un número interno de un byte (286 → 29, 319 → 63), que es el que va en la cabecera del estado.
- Origen nuevo en las tablas, `('a', i, j)`: la dirección sale de los bytes guardados. Lo usan los multicarts que se programan con la dirección.
- El 137 se admite con la marca de 4 pantallas (The Great Wall la usa como «espejo del mapper»), igual que ya pasaba con el 78 y el 154.
- Siguen sin save states los juegos con 512 KiB de CHR-ROM, porque el menú necesita el banco 127 para su fuente: Action 52 (228), Maxi 15
  (234), Fengshenbang (246), Rumble Station (46), Fighting Hero III (112) y Janggun-ui Adeul (156).
  (Desde el motor v7 ya no los excluye la CHR: ver el final. Action 52 no se carga por otra cosa: su PRG es de 1,5 MB.)
- El 60 solo cambia de juego con la opción de RESET que se queda en el juego; con la otra, el RESET vuelve al menú.

### Pruebas en el PC
- `tb_ss_mapas`: el generador elige las vueltas de cada mapper nuevo para que cada bit exportado se guarde a 0 y a 1, y las dos veces con el
  valor contrario al cargar. Con una sola vuelta se escapaban cinco mutaciones de un bit (112, 133, 156, 193 y 228). 281 bloques de la 6a
  bien, y pruebas dirigidas del 36, 51, 60, 173 y 234. Mutaciones: 42 de 42 en la FPGA. Los bancos del HDL, sin
  fallos salvo `tb_misc4_direct`, que con el código final de la 6a no compilaba (le faltaban los puertos nuevos) y aquí se dio por
  bueno por error; arreglado en la 6b, pasa.
- OS 1.3.0.50: `probar_ss.py`, 672 bien (apartado 10j nuevo: 51, 137, 286 y números altos sin alias); `probar_os.py`, 802 bien.
  Mutaciones: 10 de 10.
- Quartus: 100, 75 %; 101, 81 %; 102, 84 %; 103, 58 %; 104, 61 %; 105, 75 %; 106, 85 % (3899 LE); 254, 78 %. Ninguna holgura negativa (la
  menor, 0,215 ns). El motor cambió, así que se han recompilado los ocho; los 107-109 y el 255 no lo llevan.
- Mesen2, 54 juegos, 400 fotogramas con los save states: 49 idénticos y 3 con diferencias solo al encender (149, 193 y 246). Divergen
  Tuidaohu Mahjong (171: en Mesen2 tampoco se ve bien) y Bonza (216). Los cinco dan los mismos fotogramas sin save states y con el HDL
  de antes de la 6a.
- Sin ROM local, probados solo con vectores: 51, 61, 101, 151, 175, 200-203, 213, 214, 221 y 231.

### Pruebas en consola
**Famicom (25-12-2026, OS 1.3.0.50).** En cada juego: guardar, cambiar de pantalla y cargar, dos veces, comparando las fotos.
- Bien, 36 mappers: 31, 36, 41, 57-60, 107, 108, 112, 132, 133, 136-139, 141, 143, 145, 147, 150, 156, 164, 172, 173, 177, 190, 193, 212, 216,
  227, 229, 240, 242, 244 y 286. También el 232, de una fase anterior.
- 107 (Magic Dragon): 5 cargas de 6 volvieron al título guardado. La primera enseñó la partida; lo más probable es que fuera la demo, que
  alterna sola con el título, o una pulsación de más del guion de entonces, que no comprobaba el cursor.
- 319, pendiente: en 9999999-in-1 se guardó en la lista, pero no se llegó a cargar. «Olympic 2002» se queda en negro, igual que Road Fighter
  en Super Game 4-in-1, donde además la lista no abre el menú. En Mesen2 sin nuestro HDL casi todos los juegos de esos dos multicarts salen
  en negro (solo se ve bien Galaxian): el fallo es del mapper o de la cabecera de las ROM, no de los save states. Nuestro HDL se contrastó
  con Mesen2, así que los dos pueden compartirlo.
- Sin probar: 38 (Crime Busters es de pistola: el título no lee `$4016` y el menú no se abre), 149 y 171 (en la SD solo hay mahjong), 243
  (Honey Peach, para adultos) y 241 (el juego ocupa 1 MiB y no cabe). El 15 tampoco: su único
  juego local, un editor de texto, lee el teclado por `$4017` y espera la letra que carga la BIOS de Subor (en Mesen2 sale en negro). El
  228 (Cheetahmen II) guardó y cargó sin colgarse, pero estaba en pausa y la pantalla no cambió: se repite en la NES. Quedan fuera los que
  no tienen ROM local y los que solo tienen juegos sin save states (46, 234 y 246).
- Metroid (FDS), lanzado lo primero con la consola fría: bien (1 fallo en 6 arranques en total).

**NES (26-12-2026, OS 1.3.0.16 y 1.3.0.17).** Guardar, cambiar de pantalla y cargar, dos veces. Donde había estado de la Famicom, se cargó primero.
- Bien, los 36 de la Famicom. Los multijuegos, dentro de un juego y no en la lista: Adventure Island (58), Lunar Ball (57 y 212), The Legend of
  Kage (59), Battle City (60), Super Mario Bros. (229), Super Fight I (286) y, en el texto de la misión, Cosmos Cop (41). También en partida, F-15 City War
  (173), Venice Beach Volleyball (172), Strike Wolf (36), Magic Jewelry II (216) y Shenghuo Liezhuan (240).
- Solo en menús, títulos o textos, no en partida: 132, 150, 227, 242 y 244. El 31 es una colección de música.
- F-15, Venice Beach y Strike Wolf necesitan el arreglo de la protección en `$4100` (`gg.s`, `ctab`; ver `docs/hardware-fpga.md`).
- Con el mando emulado, pulsar 200 ms: con 80 ms algunos menús (58 y 212) no se enteraban y parecía un fallo del mapper.

## Fase 6b: lo implementado (25-12-2026)
Save states en los 33 mappers de la tanda 6b. Con ellos son 174 de los 199 que carga el firmware para jugar. Faltan los 25 de la 6c.

### En la FPGA
- **Reposición sin cruces.** En las placas con MMC3 el programa de la M4K escribe con `repon` a 1: los puertos `$8000-$E001` llegan al
  núcleo sin el cruce de direcciones y datos de cada placa, y los registros añadidos se escriben en `$5000-$5005`. Así se reponen también
  los que el juego ya ha bloqueado (45, 52, 219, 268).
- **Exportación.** Los registros añadidos ocupan los bytes 13-15 y los que cada placa deja libres del MMC3.
- **116 y 176.** No caben en 16 bytes: R0-R7 (R0-R11 en el 176) y el latch de la IRQ van por la copia del espía, con sus valores de
  encendido puestos por el motor al lanzar. Se reponen en `$5000-$501E`.
- **176.** Su CHR-RAM está en la mitad alta de la SRAM CHR (`0x40000`), y el modo de los save states enseña ese banco. Ahora respeta el
  tamaño que declara la cabecera: con 8 KiB, los bits de banco que sobran se ignoran.
- **Reparto de los RBF.** `mapper_mmc3b` pasa del 102 al 104 y el 116, del 105 al 102.
- **Dos fallos corregidos de paso.** El 249 no escribía nunca su registro de `$5000`, y el 238 tomaba como suyas las escrituras de
  `$4000-$401F` (mando y APU); ahora solo las de `$4020-$7FFF`, como Mesen2.

### En el OS
- El 176 usa la ranura grande, de 48 KiB, por sus 32 KiB de PRG-RAM: tiene 2 ranuras.
- El 176 y el 268 se admiten con CHR-ROM o con 8 KiB de CHR-RAM declarados en la cabecera NES 2.0. Con más CHR-RAM, o sin declararla, el
  juego se lanza sin save states. El número interno del 268 es el 62.
- Siguen sin save states los juegos con 512 KiB de CHR-ROM: los que hay del 12, 134 y 197, y parte de los del 45, 121, 187 y 215. (Desde el motor v7
  ya no: ver el final; los del 12, 134 y 197 esperan su prueba en consola.)

### Pruebas en el PC
- `tb_ss_mapas`: 338 bloques de la 6b bien. Se comprueban también los valores de encendido de los 33 mappers, los registros del 116 y el 176
  que van por la copia y la protección de la PRG-RAM del 176. Mutaciones en la FPGA: 49 de 50; la otra es equivalente (el programa de
  reposición nunca escribe `$8001` con el bit 3 del selector puesto, 199). Los 37 bancos del HDL, sin fallos.
- OS 1.3.0.51: `probar_ss.py`, 782 bien (apartado 10k nuevo: el 176, y qué juegos del 176 y el 268 se admiten); `probar_os.py`, 802 bien.
  Mutaciones: 11 de 11.
- Quartus: 100, 74 %; 101, 81 %; 102, 83 %; 103, 58 %; 104, 82 %; 105, 80 %; 106, 85 % (3899 LE); 254, 78 %. Ninguna holgura negativa (la
  menor, 0,215 ns).
- Mesen2, 81 juegos, 400 fotogramas, sin guardar ni cargar: 71 idénticos, entre ellos los 7 del 249 y el del 238. Difieren 10: Dragon Ball
  Z 5 (12), Kart Fighter (116), Panda Prince (121), Shenghuo Huizhang II v1.0 (165), Xinghe Zhanshi y Zhi Li Xiao Zhuang Yuan (176),
  Fighter V y dos Mortal Kombat III (197) y Kuai Da Chuanshuo (208). Los 10 dan los mismos fotogramas con el HDL de antes de la 6b. Con el
  motor de save states activo (`N8_SS=1`), un juego de cada uno de 25 mappers: los mismos fotogramas que sin él.
- Sin comparar con Mesen2 por no caber en 512 KiB de PRG: 19 juegos, entre ellos los dos del 198.
- Sin ROM local, probados solo con vectores: 44, 49, 52, 182, 205, 220 y 248.

### Pruebas en consola
**Famicom (25-12-2026, OS 1.3.0.51).** En cada juego: guardar, cambiar de pantalla y cargar, dos veces, comparando las fotos.
- Bien, 20 mappers: 45, 74, 114, 116 (Kart Fighter y Somari), 121, 165, 176 (con CHR-ROM y con CHR-RAM), 187, 191, 192, 194, 196, 208, 215,
  219, 238, 245, 249, 250 y 268 (con CHR-ROM y con CHR-RAM).
- 45: guardado en la lista de 7-in-1 Famicom Yarou Vol. 3 y cargado desde Tennis, con los registros ya bloqueados por la placa.
- 195 y 199, sin probar: Tianshen Zhi Jian (195) se queda en negro y Chengjisi Han (199), en un color liso. Con el mapper propio de Mesen2,
  ninguno de los cuatro juegos de cada uno que hay en la SD enseña nada. Para el 195 valen Luoke Ren X y Gelunbu Zhuan (FS303), que en
  Mesen2 sí arrancan; para el 199 no hay ROM local que arranque.
- Los otros 11 no tienen ROM local (44, 49, 52, 182, 205, 220 y 248) o solo juegos sin save states (12, 134, 197 y 198).

**NES (26-12-2026, OS 1.3.0.17).** Cargar el estado de la Famicom, guardar, cambiar de pantalla y cargar, dos veces.
- Bien, los 20 mappers de la Famicom (23 juegos con las dos variantes del 116, 176 y 268). En partida: 116 (Kart Fighter y Somari), 121, 196, 215 y 250;
  los demás, en menús, títulos o textos. El 45 (7-in-1), además, dentro de Tennis. También SMB3 (4), dentro del nivel 1-1.
- Con los estados de la Famicom del 121, 196 y 250 la primera foto sale negra o en el rótulo del nivel: se guardaron en una transición, y siguen hasta la partida.

## v1.3.0-beta5: qué mappers llevan save states (25-12-2026)
Decisión del usuario: solo los que no han dado ningún error. Se toma como criterio la prueba en consola: 136 de los 174 programados.
- **`EN_ESPERA`** (`tools/bios/ss_mapas.py`), los otros 38: el OS no los admite y se lanzan sin save states, como en la beta 4. Son el 96 (el
  menú no se abre), el 319 (sus multicarts salen en negro) y los que no se han podido comprobar: 23 de la 6a (entre ellos el 228, que cargó
  sin colgarse, pero sin que la pantalla cambiara) y 13 de la 6b.
- Los modelos, los vectores y el HDL no cambian: los RBF 100-106 y 254 son los mismos que se probaron con el OS 1.3.0.51, y el 255, el de la beta 4.
- El 107, el 108 y el 109 (reproductor NSF) se han recompilado, porque comparten fuentes: sin holguras negativas (mínimo 0,215 ns), sin probar en consola.
- Al comprobar un mapper se quita de `EN_ESPERA`. Para probarlos: `N8_SS_TODOS=1 make -C os` (y la misma variable al correr `probar_ss.py`);
  las tablas salen idénticas a las del 1.3.0.51.
- `probar_ss.py`, apartado 10l nuevo: los 38 se lanzan sin gancho y sin crear archivo de estados.

### Tras la beta 5: 143 mappers (26-12-2026, en la NES, OS 1.3.0.19 compilado con `N8_SS_TODOS=1`)
Guardar, cambiar algo, cargar, cambiar otra vez y cargar, comparando las fotos.
- **Los 37 de la fase 3 que ya estaban activos sin prueba registrada, bien:** 9, 10, 11, 18, 21, 22, 25, 33, 34, 37, 47, 64, 66, 70, 76, 79, 86, 87,
  88, 95, 113, 115, 118, 140, 144, 146, 148, 152, 153, 155, 158, 180, 184, 185, 189, 206 y 210. En menús o títulos, no en partida: 22, 25, 47, 70, 113, 153
  y 158; el 34, en su pantalla de estado.
- **Salen de `EN_ESPERA`, siete:** 46 (Free Fall), 195, 197, 228 (Cheetahmen II), 234, 241 y 246. Pasan de 136 a 143. En partida, 46, 228 y 246;
  el 195, el 197, el 234 y el 241, en menús, títulos o diálogos.
- **Siguen sin save states, 31**, y se lanzan como siempre:
  - 12: Dragon Ball Z 5 se queda en negro, también con los save states desactivados: el fallo no es de ellos. Causa sin averiguar.
  - 134: el 7-in-1 llega a su menú (tarda unos 12 s) y luego se congela. No se ha averiguado si es por los save states.
  - 96 y 319: como en la beta 5.
  - 198 (640 KiB de PRG: no cabe), 199 (ninguna ROM arranca) y los demás, sin ROM local o sin un juego que valga para la prueba.

### Issue #44: juegos que miran la bandera de VBlank en su NMI
- **Causa.** El NMI de Mahou no Princess Minky Momo (mapper 1) pone un cerrojo (`$5B` = 1), lee `$2002` y, si el bit 7 no está a 1, sale sin
  quitarlo; desde ahí se salta todos los NMI. La salida del residente esperaba el VBlank leyendo `$2002`, que borra ese bit, y saltaba al NMI
  del juego. Es probable que al OS oficial, que falla igual según el issue, le pase lo mismo.
- **Arreglo** (`ss_res.s`, `restaurar`; solo el OS, los RBF no cambian). Tras ver un VBlank enciende el NMI y espera el siguiente en el modo
  SS, con el vector del mapa del OS (`$FFFA`, RAM que `arranque.s` rehace) en `salir`. Nadie lee `$2002` entre ese NMI y el del juego. Lo
  que apila cae debajo de la pila del juego. La OAM se escribe ahora al final, porque la espera es de un fotograma entero.
- **Pruebas.** `probar_ss.py`, apartado 7c: un juego con el mismo cerrojo se cuelga al guardar, al cargar y al salir del menú con el OS de
  antes, y sigue corriendo con el de ahora. El modelo (`maquina.py`) lleva la bandera como la PPU: a 1 en el NMI hasta la primera lectura.
  `tb_ss_motor`: escribir `$FFFA` y un NMI entero en el modo SS. El juego real no se puede ejecutar en el modelo.
- **En la Famicom (25-12-2026, OS 1.3.0.69, la compilación publicada).** Minky Momo guarda, carga dos veces y vuelve del menú dos veces sin
  colgarse. Siguen bien Super Mario Bros., Mega Man 2, Contra, Gradius, SMB3, Battletoads-Double Dragon, Castlevania III, Just Breed, Megami
  Tensei II, Akumajou Densetsu, Gimmick!, Lagrange Point y SMB2 de FDS; el NSF suena con 107, 108 y 109. En la NES aún no ha corrido.

## Motor v7: juegos con 512 KiB de CHR-ROM (26-12-2026, bien en el PC, en la Famicom y, los probados, en la NES)
Ocupan toda la SRAM CHR, también el banco 127, donde el OS deja la fuente del menú y de los mensajes. Hasta ahora se lanzaban sin save states.
La solución es prestar a la fuente los primeros 8 KiB de su CHR y reponerlos al salir. El motor pasa a la **versión 7**: el OS y los RBF 100-106 y
254 van juntos (con unos RBF anteriores, este OS lanza los juegos sin save states).

### En la FPGA
- **`$43F7`, bit 3 = CHR prestada** (`ss_presta`). En el modo SS deja escribir en `$0000-$1FFF` aunque la CHR sea ROM. Se borra al salir del modo SS.
- **RESET con la fuente puesta.** Con la opción «RESET corto reinicia el juego», el juego volvería a empezar con las letras del menú entre sus gráficos.
  Con el bit 3 a 1, un RESET corto va también al menú del OS (`n8_os_iface.v`, `map_reset`), que carga el juego entero al lanzarlo.

### En el OS
- `capturar` guarda esos 8 KiB en el segundo banco de la zona A, el de la CHR-RAM: `hay_chr_ram` dice que sí también con 512 KiB de CHR-ROM.
- `prog_fuente` (`ss_prog.s`, overlay 4) pone la fuente antes de cada pantalla: los glifos `$20-$7F` de la ROM del OS y los de la mitad alta que
  usan los textos (`ss_glifos.inc`, que saca `ss_textos.py`: el inglés; al lanzar, `prog_glifos` copia encima los del idioma, de `LANG.BIN`).
- El bit 3 sigue a 1 desde que se escribe la fuente hasta que `restaurar` ha repuesto la CHR, también mientras espera a que se suelten los botones.
- `restaurar` repone siempre la copia de la zona A, no la del `.sst`: un estado de otra versión de la ROM no puede estropear los gráficos.
- Los `.sst` no cambian de formato; en estos juegos llevan 8 KiB de su CHR-ROM en el sitio de la CHR-RAM.
- El residente (overlay 5) se queda con **0 bytes libres**; al overlay 4 le quedan 518 con `N8_SS_TODOS=1`. Lo próximo que crezca en el residente
  tendrá que ir al overlay 4 (por ejemplo, `pantalla_limpia`).

### Qué juegos
De los 83 archivos locales con 512 KiB de CHR:
- 18 pasan a tener save states: mappers 23, 45, 112, 115, 116, 121, 156, 176, 187, 215 y 268.
- 16 son de mappers en `EN_ESPERA` (12, 134, 197, 234 y 246): los tendrán cuando se compruebe su mapper en consola.
- 3 del MMC5 (Metal Slader Glory y Street Fighter II Nostalgic): ver el apartado siguiente.
- 19 son de la tanda 6c, 24 de mappers que el firmware no tiene y 3 de Action 52 (228), que no se cargan por su PRG de 1,5 MB, no por la CHR.

### Pruebas en el PC
- FPGA: `make -C hdl sim` entera (59 bancos) sin fallos, con el motor v7 y la «CHR prestada» en los mappers 4, 23, 112 y 187 (`tb_ss_mapas`).
- OS: `probar_ss.py`, 822 comprobaciones, 0 fallos (56 nuevas en el apartado 10m: mappers 5, 23, 45, 176, 187 y 268); `probar_os.py`, 802, 0 fallos.
- Fallos puestos a propósito, todos detectados: tres en la FPGA (4, 8 y 17 comprobaciones en rojo) y dos en el OS, no reponer la CHR y apagar el
  bit 3 antes de tiempo (6 cada uno).
- Quartus: 100-106 y 254 compilados (58-85 % de la FPGA), holgura mínima 0,215 ns, ninguna negativa. 107-109 y 255, sin recompilar: hay que
  hacerlo para la release.

### MMC5 con 512 KiB de CHR-ROM: Metal Slader Glory
- **Por qué se excluía.** En el MMC5 el segundo banco de la zona A es del banco alto (4-7) de la PRG-RAM, el segundo chip de las ETROM; con
  512 KiB de CHR-ROM ahí van los 8 KiB de la CHR prestada.
- **Qué usa el juego.** Medido en Mesen2 (dos partidas de 11 000 fotogramas con botones al azar): `$5113` es siempre `$80` (banco 0) y
  `$5114`-`$5116` seleccionan siempre ROM. No toca los bancos 4-7. Street Fighter II Nostalgic (9000 fotogramas) no pone RAM en ningún sitio.
- **Cambio** (solo el OS; los RBF no cambian). `con_b_alto` (`ss_res.s`): con 512 KiB de CHR-ROM no se guarda ni se repone el banco alto, y
  el sitio es de la CHR prestada, como en los demás mappers. Los bancos 0-3 y la ExRAM se siguen guardando.
- **Límite.** Una ROM casera de MMC5 con 512 KiB de CHR-ROM que use los bancos 4-7 de la PRG-RAM no los recuperaría al cargar.
- **Pruebas en el PC.** `probar_ss.py`, apartado 10m, con el mapper 5 (con el banco alto puesto a propósito, 6 comprobaciones en rojo), y la CHR prestada
  del mapper 5 en `tb_ss_mapas`.
- **En la Famicom (26-12-2026, OS 1.3.0.7), bien.** Guardar y cargar dos veces en el título y en una escena ilustrada; el menú dentro del juego se
  lee y la imagen vuelve limpia; el estado se carga también después de volver al OS y lanzarlo otra vez. Street Fighter II Nostalgic, bien
  en pleno combate (guardar, cargar dos veces y el menú).

### Egger Land (FDS): las teclas no hacían nada (issue 43)
- **Causa.** Jugando (rutina en `$DECA`, dentro del NMI) el juego lee A, B, Select y Start y después las direcciones solo hasta la primera
  pulsada: 6 lecturas de `$4016` con Abajo+Start y 5 con Arriba+Start o Arriba+Select. El motor solo comparaba la combinación con la octava lectura, así
  que ninguna con dirección (salvo Derecha, la octava) llegaba a disparar. La portada lee las 8.
  Medido en Mesen2 en la primera habitación, con los accesos reales a `$4016`: 6, 5, 5 y, sin pulsar nada, 8.
- **Arreglo** (`ss_motor.v`). Si al llegar el strobe siguiente la lectura se quedó en 5-7 y la última dio 1, las que faltan cuentan como sin
  pulsar y se compara igual: hace falta la misma dos veces seguidas y mantenerla no repite. Las lecturas que se quedan en la cuarta (Metroid) o
  que acaban en 0 siguen sin contar: no se sabe qué hay detrás. El OS no cambia y la versión del motor tampoco (7).
- **Primer intento, fallido en la Famicom** (`f6a1fc6`): guardaba en la portada pero no en la partida. Después de la lectura cortada del mando 1 el
  juego lee las 8 de `$4017`, que borran `pend`, y el arreglo exigía `pend`; la prueba no leía el mando 2. Ahora solo cuentan `n16` y el último bit.
- **Prueba.** `tb_ss_motor` imita la lectura del juego, con y sin el mando 2, con las cinco combinaciones posibles (con el primer intento, 4 en rojo).
  Además, la traza de `$4016`/`$4017` y del NMI grabada en Mesen2 en la partida, pasada por el motor: dispara guardar, cargar y menú, una vez cada uno;
  con el primer intento, ninguno, como en la consola.
- En la partida, Start es la pausa: Abajo+Start y Arriba+Start también la ponen o la quitan.
- El motor va en todos los RBF de juegos: recompilados los 12.
- **En la Famicom (26-12-2026, OS 1.3.0.7 y los RBF de `7549c8e`), bien.** Egger Land, en la partida: guardar, dos cargas que devuelven al personaje a
  su sitio y el menú. También Metroid (FDS), Super Mario Bros. 3 (en el mapa) y Akumajou Densetsu, con dos cargas cada uno; nada se disparó solo al jugar.
- **En la NES (26-12-2026, los mismos archivos).** Egger Land, Super Mario Bros. 2 (FDS) y Metroid, bien.
- En la partida, Select es rendirse: abrir el menú con Arriba+Select y volver al juego cuesta una vida. Se evita cargando un estado o eligiendo otra
  combinación para el menú en las opciones.
- La portada pide la cara B: el cambio llega solo, pero tarda; B+Select durante 1 s también lo hace.

### Pruebas en consola
**Famicom (26-12-2026, OS 1.3.0.5).** Guardar y cargar dos veces, bien: Fighting Hero III (112), Street Fighter Zero 2 '97 (121), Janggun-ui
Adeul (156), The King of Fighters '96 (187) y los dos del 215. El RESET corto con el menú abierto, sin comprobar en estos juegos.
Con el 1.3.0.7, bien también SMB3, Super Mario Bros. 2 de FDS y los cuatro NSF de prueba (VRC7, VRC6, FDS y 5B; el reproductor, en inglés, polaco y ruso). Con el
1.3.0.5, un juego de los mappers 0, 1, 2, 3, 24, 26 y 85.

**NES (26-12-2026, OS 1.3.0.7).** Bien Metal Slader Glory, Street Fighter II Nostalgic (en combate; en el K.O. y en la presentación las teclas no
responden), 112, 156 y los cuatro NSF. Lo que el PC no enseña: que la PPU escriba bien la CHR de estos juegos en el modo SS (es el mismo camino que la CHR-RAM, ya
probado) y el RESET corto con el menú abierto. Si la
FPGA no llegara a ver un RESET muy corto (en la NES M2 llega a pararse menos de 0,16 ms), el modo SS seguiría puesto y la CPU arrancaría en el mapa
del OS, no en el del juego: tampoco ahí correría con los gráficos cambiados.

## ROM grandes: save states con paradas (27-12-2026, bien en el PC; sin probar en consola)

Los RBF 111-119 y 121 (docs/multijuego.md, docs/cache-bancos.md) tienen en la SRAM solo una parte de la ROM; cuando falta algo, la FPGA
para el juego y el OS lo carga. Los save states tienen que convivir con esas paradas.

### En la FPGA
- **El motor se activa con el reg 149**: en estos RBF el 144 es el trozo cargado. En los RBF sin paradas valen los dos. Una parada
  conserva el 149, los registros del mapper y lo espiado; RESET lo borra.
- **Ni en el gancho ni en el modo SS hay paradas.** Al cargar, los registros quedan repuestos pero sus páginas pueden no estar: en el
  `jmp ($FFFA)` de la salida, si falta algo, la FPGA da `$8000` como vector, pasa al modo OS y la vuelta es a `$5FF8`, donde sirve
  `JMP ($FFFA)`. El NMI del juego empieza con todo cargado.
- **Ventana `$5FF0-$5FF7`** (modo OS): PPUCTRL y PPUMASK del juego, lo que falta en vivo (`$5FF4-$5FF6`) y, en `$5FF7`, el bit 7 = la
  parada es de la salida y el bit 0 = save states activos.
- **Reposición**: con `repon`, el mapper toma por `$5000-$500F` los mismos 16 bytes que exporta (el 90, además `$5010-$5017`; el 228, una
  escritura en `$8000-$FFFF`; el MMC5, sus registros de siempre). Los contadores de IRQ no cuentan en el gancho ni en el modo SS.
- **Ocupación** (de 4608 LE): 111 1404, 112 972, 113 1395, 114 1217, 115 1785, 116 1215, 117 4010 (87 %), 118 1930, 119 1812, 121 1808.
  El 122 (Jim Power) no lleva motor: usa los bancos 4-7 de la PRG-RAM.

### En el OS
- **El número interno va por el RBF** (`ss_grandes`, desde `ss_mapas.GRANDES`): sus registros no son los del RBF pequeño.
- **El residente trabaja con una copia del banco 8 en el 4**: las paradas usan el 8 para sus overlays. Por eso, al cargar una ranura
  grande (32 KiB de PRG-RAM), que se lee entera se comprueba en el banco 6, antes de cargar lo demás, y ya no en el 4.
- **La vuelta de una parada de la salida repone PPUCTRL y PPUMASK** también en los RBF por trozos (111, 112 y 114), que en las demás
  paradas vuelven con 0. Sin eso, un estado de otro trozo dejaba el juego sin NMI.
- Entrada `$86 i n` en las tablas de reposición: n registros seguidos.

### Sin save states (el juego se lanza igual)
- El **268 grande** (COOLBOY): sus cabeceras no dicen bien la CHR-RAM, que puede pasar de los 8 KiB que guarda la ranura.
- El **176 grande** con CHR-RAM de más de 8 KiB o sin declarar (el Super Mario 160-in-1), o con CHR-ROM (lleva además CHR-RAM, en otra
  página de la SRAM). Los demás guardan sus 32 KiB de PRG-RAM, en ranuras de 96 sectores, como el 176 pequeño.
- **CHR-RAM del 176 grande (28-12):** como en el 105.RBF, está en `0x40000` de la SRAM CHR; el modo SS del 115.RBF enseñaba `0x00000`
  (la fuente del OS), y el estado guardaba y reponía eso. Los estados del 115 guardados con el RBF anterior no valen.
  `tb_ss_grandes` comprueba ahora dónde se ve la CHR-RAM en el modo SS.
- **La salida del 176, dentro del VBlank (28-12):** el texto de Koudai Jingling salía roto al cargar en la NES aun con lo anterior. El
  programa de salida corre dentro de la primera NMI del juego, y el del 176 hacía 28 escrituras (168 ciclos). El juego llena el VBlank
  (2273 ciclos en NTSC: su último `$2007` va a los 2178) y, tras cargar, acababa a los 2384, con la pantalla ya dibujándose. Los bancos
  van ahora en los programas previos, con la pantalla apagada, y en la salida quedan dos escrituras (la IRQ): 2228 ciclos. Medido en el
  modelo con el estado guardado en la NES. Otros mappers tienen salidas largas (69 y 18, 198 ciclos; 64 y 158, 168): el mismo riesgo si
  un juego apura tanto el VBlank.
- El **45** con más de 512 KiB de CHR en el 114.RBF, y el **MMC5 grande** con 64 KiB de PRG-RAM.
- **Límite.** Un MMC5 grande que use los bancos 4-7 de la PRG-RAM sin declararlo pisaría el residente.

### Pruebas en el PC
- `tb_ssg_*` (un banco para los diez mappers), `tb_ss_cache162` y `tb_ss_cache117`.
- `os/herramientas/probar_ss_grandes.py` con `tools/bios/parada.py` (el modelo de las paradas) y una ROM propia por mapper: guardar, pasar
  por los bancos, cargar con el banco fuera de la SRAM, RESET y volver a cargar; en cada paso, cada página de la SRAM es la del archivo.
- **Activos desde la v1.3.0-beta7**, tras verlos en la NES el 28 y el 29-12-2026: guardar y cargar en partida con al menos un juego por RBF
  (112-119 y 121); el 53, con una ROM propia. En la Famicom, todavía no. En espera solo queda el 268 grande (`RBF_EN_ESPERA`, 111.RBF).
