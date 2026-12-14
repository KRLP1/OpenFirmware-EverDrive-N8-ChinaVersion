# Save states en el N8 China: viabilidad y diseño (issue #9)

Estado: **decidido** (2026-12-11). Fase 0 en marcha.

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

## Plan de la fase 1 (borrador del 14-12-2026, pendiente de aprobar)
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
