# Save states en el N8 China: viabilidad y diseño (issue #9)

Estado: **fase 3 en curso: plan aprobado por el usuario** (2026-12-15; ver «Plan de la fase 3»). Fase 2 hecha y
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
  inglés, español y portugués dentro de `ss.s` (el bloque de idioma del OS está lleno): al lanzar se copia al residente
  solo el del idioma del OS. El menú lee el mando por `$4016` (la CPU lo lee directo en las dos consolas), espera el VBlank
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
- Si un juego cambia el banco 127 de la CHR (solo con CHR de 512 KiB: excluidos) el menú saldría sin letras.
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
- Menú (Arriba+Select): título, «Guardar en la ranura N», «Cargar la ranura N», «Volver al juego», «Volver al menú del OS»,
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
- **EEPROM** (157/159; también algún 16 con 24C02): fuera; su contenido no volvería atrás con el estado.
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
