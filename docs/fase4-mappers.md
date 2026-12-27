# Fase 4: los mappers de la v1.26 que faltaban (desde el 2026-11-08)

Objetivo: los 177 mappers de la lista oficial v1.26 (`docs/mappers-n8-oficial.md`). Al empezar teníamos 87
(84 de la lista, más 46, 155 y 210). **Faltaban 93**; solo 28 tienen juegos en la colección (71 ROMs, 30 MMC5).

## Método
1. **Hechos** de la descripción pública de NESdev (vía WebFetch: la web bloquea las descargas directas) y, para
   los mappers piratas poco documentados, de la implementación de Mesen2 (`tools/mesen2`, GPL-3), con la misma
   regla que el código de Krikzz: **se lee para entender direcciones y bits, nunca se copia ni se traduce línea a
   línea**. El Verilog es propio. Donde NESdev (descripción del hardware) y Mesen2 no coinciden, se sigue NESdev y
   se anota aquí.
2. **Prueba de ROM sintética** (`tools/n8sim/fuzz/`, ver docs/banco-pruebas.md): una ROM generada que escribe
   valores pseudoaleatorios en los registros y anota, tras cada escritura, qué KB de PRG y de CHR se ve en cada
   ventana y el mirroring. Se ejecuta con el mapper de Mesen2 y con nuestro Verilog y se compara paso a paso. Así se
   prueban también los mappers **sin juegos** en la colección.
3. **Banco con juegos** de la colección (difftest.py, 1500 fotogramas con mando) cuando los hay.
4. Testbenches y mutaciones de siempre para no romper lo anterior.

## Organización en los RBF
- **RBF 102** (antes solo Namco 163): `mapper_latch.v` (mappers de un solo registro, lote 1) y `mapper_mmc3b.v`
  (segunda instancia del MMC3 con `GRUPO = 1`: variantes del lote 2). El parámetro `GRUPO` de `mapper_mmc3.v` hace
  que cada RBF sintetice solo sus variantes: el MMC3 del RBF 100 queda como estaba (comprobado con la ROM sintética
  del mapper 4: idéntico).
- 144 en la instancia del Color Dreams (RBF 100) y 151 en la del VRC1 (RBF 101).
- **Tono de prueba movido del 250 al 247** (el 250 es oficial: Time Diver Avenger). ROM de la SD regenerada.

## Lote 1: mappers de un solo registro (`mapper_latch.v`, RBF 102)
13, 15, 38, 57, 58, 61, 94, 97, 101, 107, 145, 149, 177, 200, 201, 202, 203, 212, 213, 214, 216, 227, 229, 231,
240, 242, 244, 246 (+ 144 y 151 en otras instancias).
- ROM sintética: 23 de 30 idénticos a Mesen2 a la primera. Diferencias aceptadas:
  - **15**: NESdev dice que D7 (PRG A13) solo cuenta en el modo 2 y que en los modos 0 y 3 A14/A13 vienen de la
    CPU; Mesen2 suma o hace XOR con ese bit en los otros modos (bancos desalineados). Se sigue NESdev.
  - **97** (TAM-S1): NESdev: registro solo en $8000-$BFFF, PRG de 5 bits, D7 = mirroring (0 H, 1 V); Mesen2:
    $8000-$FFFF, 4 bits y cuatro modos con D7-D6. **Kaiketsu Yancha Maru sale idéntico** con la versión de NESdev.
  - **242**: NESdev describe modos NROM/UNROM (bits O, S, L) de los multicarts; con ellos Wai Xing Zhan Shi se
    quedaba en verde. La variante Waixing (la de los juegos) solo tiene el NROM-256 (A6-A3) y PRG-RAM: ahora es
    esa, y el juego y la ROM sintética salen idénticos.
  - **213**: Mesen2 lo trata como un 58 reducido (sin 16 KB ni mirroring); NESdev lo da como duplicado del 58.
  - **144** (Death Race): en la placa D0 lo pone la ROM (conflicto de bus); el N8 no ve la ROM durante una escritura.
    Se ignoran las escrituras en $8000 (lo que hace FCEUX). **Death Race sale idéntico.**
  - **13, 200**: solo estado al encender (indefinido en el hardware).
- Banco con juegos (`tools/n8sim/reports/fase4-lote1`, 12 ROMs): **idénticos** Videomation, Crime Busters,
  Senjou no Ookami, Kaiketsu Yancha Maru, Death Race, Sidewinder, Magic Jewelry 2, Decathlon y Wai Xing Zhan Shi
  (tras el cambio del 242); Feng Shen Bang y Taiwan Mahjong solo en el arranque; Sheng Huo Lie Zhuan 6 px.
- 177 (4 ROMs) y 15 (1 ROM) son de 1 MB de PRG: no caben en el N8 (máximo 512 KB).

## Lote 2: variantes del MMC3 (`mapper_mmc3.v` GRUPO 1, RBF 102)
12, 44, 45, 49, 52, 74, 134, 182, 187, 191, 196, 197, 198, 199, 205, 238, 245, 249, 250.
- ROM sintética: 16 de 19 idénticas tras dos correcciones:
  - 49 y 52: el registro exterior solo se carga con la PRG-RAM del MMC3 habilitada ($A001 = 10xxxxxx), como en la
    placa (lo usan sus salidas de RAM).
  - 196: A0 del MMC3 = A1|A2|A3 (|A1 solo por debajo de $C000), sustituyendo a A0.
- Diferencias aceptadas: **198** y **199**: Mesen2 solo atiende sus registros extra en la dirección exacta $8001;
  en un MMC3 se repiten en todas las impares de $8000-$9FFF. **197**: 16 de 500 pasos distintos en un caso de R0
  que Mesen2 no parece aplicar; sin juegos para decidir.
- No implementado: la IRQ "revisión A" del MMC3 que piden 12 (y 114); usan la nuestra (Sharp).
- Banco con juegos: Ying Xiong Yuan Yi Jing Chuan Qi (245) idéntico; Time Diver Avenger (250) un solo fotograma
  con 40 px en las dos últimas líneas (momento de la IRQ o del latch).

## Estado al cerrar los lotes 1 y 2
- **136 mappers** (49 nuevos). Cobertura de la colección: **2903 de 2993 ROMs (97,0 %)**; antes 2889 (96,5 %).
  Muchos de los nuevos no tienen juegos en la colección; 177 y 15 sí, pero son ROMs de 1 MB que el N8 no admite.
- RBF: 100.RBF 2804 LE (61 %), 101.RBF 3055 LE (66 %), **102.RBF 2508 LE (54 %)**, holgura de clk positiva en los
  tres (10,1 / 4,6 / 6,2 ns). md5: 100 051b7553…, 101 d8315abf…, 102 f802e6ca….
- 216/216 mutaciones; los 9 testbenches pasan.
- ~/SD_Pruebas: los tres RBF, MAPROUT con 137 entradas (136 mappers + el tono en el 247), PRUEBAS/11 Fase 4 (14
  juegos) y la ROM del tono regenerada con mapper 247.

## Otras correcciones encontradas con la ROM sintética (mappers antiguos)
- **Namco 108 (206, 76, 88, 95, 154):** el chip solo decodifica A15 y A0, así que los registros se repiten en todo
  $8000-$FFFF (Mesen2 y la referencia de Krikzz coinciden); el nuestro solo los atendía en $8000-$9FFF.
- Revisados y bien (las diferencias son de Mesen2 o del estado al encender): 71 (Krikzz y nosotros: banco solo en
  $C000-$FFFF), 11 (Mesen2 emula el conflicto de bus), 9/10/16/18/33/34/64/69 (bancos sin mapear al encender).

## Lote 3: más mappers sencillos (`mapper_latch.v`, RBF 102)
28, 30, 31, 51, 60, 77, 96, 103, 108, 164, 168, 171, 175, 178, 188, 190, 221.
- ROM sintética: idénticos a Mesen2 30, 31, 60, 103, 108, 164, 171, 175, 178, 190, 221 (y 168 salvo la marca inicial de la
  CHR-RAM). Diferencias aceptadas: **28** solo hasta que el juego escribe el banco exterior (al encender $FF, como dice
  NESdev: «at power on, the last 16 KiB of the ROM is mapped into $C000-$FFFF»; Mesen2 pone 0); **51, 188** estado al
  encender; **77** conflictos de bus; **96** Mesen2 no aplica el banco fijo de $1000 hasta el primer acceso a nametable.
- Errores encontrados y corregidos:
  - **96**: CHR-RAM de 32 KB (la recortábamos a 8 KB; la ROM sintética la probaba con CHR-ROM). Con eso los dos Oeka Kids
    salen idénticos.
  - **168**: el registro de bancos solo está en $8000-$BFFF; antes cada reconocimiento de IRQ ($C000-$FFFF) cambiaba los
    bancos y el Racermate daba «CARTRIDGE MEMORY BAD». Su IRQ contaba un ciclo tarde (ahora el ciclo de la escritura
    cuenta, como en FME-7/VRC y Mesen2).
  - **188** (Karaoke Studio): $6000-$7FFF devuelve los botones del micrófono, activos a nivel bajo; con bus abierto ($60)
    el juego los veía pulsados y avanzaba solo. Ahora: sin pulsar y sin sonido. Sin casete (PRG < 256 KB) los bancos
    externos dan bus abierto (como Mesen2); antes la ROM interna repetida parecía un casete. Los dos casetes, idénticos.
  - **190** (Magic Kid Googoo): PRG-RAM de 8 KB en $6000 y CHR lineal al encender (el logo se dibuja antes de
    escribirla).
- Banco con juegos: **los 10 de la colección idénticos** tras las correcciones: Napoleon Senki (77), San Guo Zhong Lie
  Zhuan (178), Oeka Kids ×2 (96), Karaoke Studio y sus casetes Vol. 1 y 2 (188), Magic Kid Googoo (190) y Racermate
  Challenge II ×2 (168). Salamander (73, lote 4) también idéntico.

## Lote 4: IRQ por ciclos de CPU (`mapper_irqcpu.v`, RBF 104; en el 102 hasta el 2026-11-24)
40, 42, 50, 73, 106, 142. Un módulo con registros de banco compartidos y un contador de 16 bits.
- Convención de todos los contadores por ciclos: en la bajada de M2 se aplica primero la escritura y luego se cuenta.
  Así la IRQ cae en la misma instrucción que en Mesen2 (comprobado con la ROM sintética, que ahora registra la IRQ).
- ROM sintética: **142** idéntico. Diferencias por seguir a NESdev: **40/50** la línea es el bit 12 de un contador de 13 bits
  (CD4020): baja sola 4096 ciclos después si nadie la reconoce, y $A000 no reinicia la cuenta; **42** $E002 activa con D1
  (Mesen2 exige el valor 2); **73** el modo de 8 bits sí dispara (en Mesen2 nunca); **106** registro de mirroring
  ($800C, Mesen2 no lo tiene) y la IRQ con el contador parado en $FFFF (Mesen2: un ciclo después, al pasar a 0).
- Salamander (73) es el único juego de la colección.

## Lote 5: clones del VRC4 (`mapper_vrc24.v`, RBF 100)
27, 183, 252.
- **27**: A0 = A0, A1 = A1, con modo PRG. Idéntico a Mesen2.
- **183**: VRC4 conectado como el VRC4e (A0 = A2, A1 = A3) y ROM de 8 KB en $6000 elegida con A3-A0 de cualquier
  escritura en $6000-$7FFF (NESdev). Mesen2 sigue la implementación antigua que NESdev da por errónea: no se compara.
- **252**: VRC4 con A0 = A2, A1 = A3; los bancos de CHR 6 y 7 son CHR-RAM (zona libre de la SRAM CHR, como el TQROM);
  PRG-RAM 8 KB. Difiere de Mesen2 en eso y en el mirroring de $9000 (Mesen2 no lo tiene).

## Otras mejoras del banco
- ROM sintética: registro de la IRQ (manejador en el arranque de cada banco: si hubo IRQ en el paso, dirección de la
  instrucción interrumpida y X/Y), cabecera NES 2.0 con tamaños de CHR-RAM/PRG-RAM y tabla de zonas que no se comparan
  por mapper (`IGNORAR`). Con la IRQ, MMC3, FME-7, VRC4, Bandai, Jaleco y Sunsoft-4 salen idénticos también en el
  instante de la IRQ. Diferencias de Mesen2 vistas de paso: 65 (decodifica solo la dirección exacta), 64 y 19 (no aplica
  el cambio de modo hasta la siguiente escritura de banco).
- `hdl/sim/tb_fase4.v`: testbench de la fase 4; las mutaciones pasan a 265, todas detectadas.

## Estado (2026-11-08, tras los lotes 3-5)
- **162 mappers.** RBF: 100.RBF 2926 LE (63 %), 101.RBF 3068 LE (67 %), **102.RBF 4185 LE (91 %)**; holgura de clk
  10,8 / 5,2 / 7,0 ns. Los mappers siguientes no caben en el 102.

## Pendiente (18 mappers)
5 (MMC5, RBF propio), 35, 56, 90, 91, 99, 105, 111, 117, 165, 176, 186, 211, 219, 220, 222, 234, 248.

## Cierre de divergencias del grupo final (2026-11-09)

Revisión contra Mesen2 con ROM sintética (`fuzz.py`, 500 pasos). Hechos (NESdev +
clases Mesen2 leídas solo como referencia, sin copiar código):

- **35** (`hdl/rtl/mapper35.v`, nuevo): mapper propio simple (4×8K PRG $8000-$8003,
  8×1K CHR $9000-$9007, espejo $D001, IRQ MMC3 por A12). Se sacó del JY (que lo
  trataba como el ASIC completo). **Idéntico a Mesen2.** $6000 sin PRG-RAM (la placa
  no la lleva; Mesen2 la añade por el bit de batería → en `IGNORAR`).
- **90 / 211** (`mapper_jy.v`): corregidos (1) el decode de registros a `addr&0xF007`
  (A11 era significativo; $DBF9→D001, $BA02 etc. ahora llegan), (2) NT avanzado
  siempre activo en 211 y nunca en 90, (3) banca PRG a los 4 modos reales de Mesen2
  (defaults 0x3C/0x3E/0x3F, InvertPrgBits en modo 3, ventana alta del modo 1 sin
  desplazar), (4) IRQ del JY: el contador/prescaler avanzan aunque el IRQ esté
  deshabilitado (solo el disparo depende de enable) y el prescaler descendente
  dispara con el valor enmascarado ==1, (5) **banca CHR reescrita fiel a Mesen2**:
  `chrBlockMode` arranca en *false* (no-bloque) —antes se derivaba mal de un
  `outer` reseteado a 0 y daba bloque—, con `chrBlock` y `mirrorChr` de $D003,
  máscara/shift por modo y el latch de 4 KiB fijo en {0,4} (90/211 no tienen el
  latch estilo 209), (6) el latch CHR estilo-209 (ppuread) se quitó: solo aplica
  al mapper 209, que no implementamos.
  - **90: idéntico a Mesen2** en casi todas las semillas. Residual: exactitud de
    ciclo del IRQ de *fuente CpuClock* (contador libre que acumula la deriva del
    conteo de ciclos; aparece con algunas semillas, p. ej. 0x5a). No cerrable sin
    igualar el modelo de ciclo de CPU de Mesen2; los juegos usan sobre todo IRQ por
    scanline (A12).
  - **211: idéntico a Mesen2 ignorando nametables** (`--ignorar nt` → igual). El
    único residual es NT-vía-CHR con página fuera del CHR físico: Mesen2 la lee 0;
    este hardware envuelve `chr_a` a 9 bits (el ancho real del bus de la SRAM CHR).
    Igualarlo exigiría que el JY condujera el bus de datos PPU (como MMC5); los
    juegos nunca fijan esas páginas, así que es un artefacto solo de la ROM sintética.
- **91** (`mapper_scan4.v`): IRQ reimplementado al estilo MMC3 de Mesen2 (latch 7,
  A12 filtrada, cuenta descendente, dispara tras 8 subidas) en vez de "64 subidas
  crudas". **Idéntico a Mesen2.**
- **99** (`mapper_misc4.v`): el N8 sigue correctamente el bit2 de $4016 (selección
  PRG/CHR documentada de VS). Mesen2, en la ROM sintética, mantiene el banco CHR según
  su `ProcessCpuClock` (arbitraje VS, fuera del alcance del módulo): **diferencia del
  lado de Mesen2**, no del N8.
- **111, 117, 165**: ya idénticos a Mesen2 (111/117 sin cambios; 165 pasa salvo un
  borde de fase del latch MMC2 que aparece con algunas semillas).
- **115 / 248** (`mapper_mmc3.v`, GRUPO 2): 248 comparte el camino de 115. Ambos son
  `NO_RAM` (la placa no tiene PRG-RAM); Mesen2 añade WRAM en $6000 por la cabecera
  sintética → los dos van a `IGNORAR` para $6000. **Idénticos a Mesen2.** 248 usa la
  referencia 115 en `REFERENCE_MAPPER`.
- **219 (A9461 / Mesen MMC3_219): reimplementado, idéntico a Mesen2** (todas las
  semillas probadas). Esquema exReg de Mesen: $8000→er0=0,er1=v; $8002→er0=v,er1=0;
  $8001 aplica un banco PRG (er0 0x23-0x26, 4 bits scrambled) y/o CHR (por er1, con er2
  de base), init a los últimos 4 bancos PRG y CHR 0-7; el núcleo MMC3 solo conduce
  espejo/IRQ ($A000+). El RTL anterior (modos A9461 de Codex) no coincidía con Mesen2.
  En `mapper_mmc3.v` (GRUPO 2).
- **176 (Waixing FK23C): módulo propio `hdl/rtl/mapper_fk23c.v`, idéntico a Mesen2.**
  Sustituye al submapper-0 (SFC-12B) que vivía en `mapper_mmc3` (ahí queda anulado con
  `M176 = 0`). Validación: 6 semillas × 600 pasos, CHR-ROM y variante solo-CHR-RAM, todo
  idéntico (12/12), con cobertura de los 8 modos PRG, CHR directo/CNROM, MMC3 extendido
  (12 registros), CHR-RAM en caliente, "RAM en el primer banco CHR", WRAM bancada,
  single-screen y 374 pasos con IRQ. Test directo `tb_fk23c_direct` (101 comprobaciones,
  5/5 mutaciones detectadas). Claves de la implementación:
  - **Registros de config solo en `$5000-$5FFF` con A4=1** (Mesen registra solo
    `$5000-$5FFF` y `$8000-$FFFF`): `$7xxx` y `$4xxx` son RAM, nunca registros. Un primer
    intento los decodificaba y eso producía divergencias falsas de chrBase/prgBase.
  - Modos PRG 5-7 conservan el mapeo anterior: las 4 páginas PRG se latchean y solo siguen
    a los registros con modo 0-4.
  - WRAM de 32 KiB en 4 bancos de PRG-RAM: `$6000` = banco sel, `$4020-$5FFF` = sel+1 con
    la config de WRAM; sin ella `$6000` = banco 0 con protección. `$5xxx` es registro (no
    RAM) mientras los registros FK están activos. `$A001` con bit5=0 solo toma los bits 7:6.
  - CHR-RAM de 256 KiB en la mitad alta de la SRAM CHR (`chr_raw`): sirve para cartuchos
    solo-CHR-RAM y para CHR-ROM ≤256 KiB + CHR-RAM. Las páginas $F8-$FF de esa RAM solapan
    la zona que el OS usa para 4 pantallas/menú.
  - IRQ MMC3 por A12 que se activa 2 ciclos de CPU después de llegar a 0; solo `$E000`
    reconoce (un IRQ en retardo se activa aunque llegue `$E000` en medio).
  - Configuración de prueba: CHR-ROM de 256 KiB y sin batería (con batería Mesen2 usa 8 KiB
    de save RAM para la WRAM bancada y 32 KiB de work RAM en el resto).
  - Fuera de alcance: subtipos con PRG de 1/16 MiB (el N8 tiene 512 KiB).
- Pendiente aparte (previo a estos cambios): 165 en variante *solo CHR-RAM* difiere de
  Mesen2; no es una placa real (165 lleva CHR-ROM) y la prueba normal de 165 coincide.

Resumen fuzz (500 pasos): idénticos **35, 90, 91, 111, 115, 117, 165, 248** (90 salvo
el IRQ CpuClock de algunas semillas); **211** idéntico ignorando nametables (solo el
NT-oob); **99** correcto en el N8 (diferencia del arbitraje VS de Mesen2). Reportes en
`tools/n8sim/reports/` (retomar-final2, jy-chr2, jy-211-nont, jyfin-*).

## MMC5 (mapper 5, RBF 103) — en curso
Reimplementación propia (clean room), empezando por el mapper de más valor de los 18 pendientes. Primera versión
en `hdl/rtl/mapper_mmc5.v` (núcleo integrado en RBF 103; ver validación dirigida al final):
- Hecho: registros $5100-$5107, $5113-$5117 (banca PRG, 4 modos), $5120-$512B + $5130 (banca CHR, juegos
  sprite/fondo y tamaños 8/4/2/1 KB), protección de PRG-RAM ($5102/$5103), multiplicador ($5205/$5206, lectura),
  mapeo de nametables a CIRAM ($5105), IRQ por scanline ($5203/$5204) con detección por strobes de nametable.
- Pendiente (exige **conducir el bus de datos de la PPU** y alojar la ExRAM de 1 KB en la SRAM CHR — amplía la
  interfaz del mapper y n8_top): modo fill, ExRAM como nametable, atributos extendidos, split vertical
  ($5200-$5202) y el audio ($5000-$5015, dos pulsos + PCM). Los puertos `ppu_dout`/`ppu_doe`/`snd` ya están.
- Falta: wiring en n8_top (RBF 103), ROM sintética + comparación con Mesen2, testbench, mutaciones, Quartus.

Nota de alcance: completar MMC5 (verificación + ExRAM/fill/split/audio + integración) y los otros 17 pendientes
(35, 56, 90, 91, 99, 105, 111, 117, 165, 176, 186, 211, 219, 220, 222, 234, 248) es un trabajo de varias
iteraciones. Se hace por lotes, como las fases anteriores.


## MMC5: validación dirigida del núcleo (2026-11-09, Codex)

El generador de ROM sintética `tools/n8sim/fuzz/romgen.py` selecciona para mapper 5 un perfil que recorre
$5100/$5101, $5113-$5117, $5120-$5127 y $5130, con datos pseudoaleatorios reproducibles. Durante esta prueba
los bancos PRG $8000+ se fuerzan a ROM: la conmutación RAM/ROM y las escrituras de RAM no están cubiertas
por esta comparación. Se comparan las lecturas CPU/PPU sin renderizado; nametables e IRQ se excluyen explícitamente.

- `reports/mmc5-core-review`: 120 pasos del generador genérico antiguo; solo tocó $5202 y $5203. No valida bancos.
- `reports/mmc5-directed-v1`: también usa el generador genérico antiguo (la primera edición falló por ruta).
  No debe contarse como evidencia dirigida pese al nombre del directorio.
- `reports/mmc5-directed-v2`: 512 pasos dirigidos idénticos a Mesen2.
- `reports/mmc5-directed-seed1257`: 1.024 pasos dirigidos, semilla 0x1257, idénticos a Mesen2.
  La primera tanda ejercitó los cuatro modos PRG y los cuatro tamaños CHR.
- `reports/mmc5-simtop-regression`: mapper 0, 64 pasos idénticos; se corrigió `simtop.py` para declarar también
  las salidas DO/DOE/SND de una instancia N8_MAPPER_M5 eliminada al reducir el modelo de otro mapper.

`hdl/sim/tb_mmc5.v` amplía las comprobaciones directas: modo PRG 1, las ocho ventanas PPU en los cuatro tamaños
CHR, todas las 16 combinaciones de protección y las 65.536 multiplicaciones de 8 bits, con ambos bytes y
habilitación de lectura. El test termina con código de error si hay fallos. Pasó el testbench ampliado.
`hdl/tools/mutate_mmc5.py` introduce errores de producto, clave RAM, alineamiento PRG y selección de mitades CHR
para verificar que esas pruebas los detectan.

Reproducción desde tools/n8sim:

```
python3 -I fuzz/fuzz.py 5 --pasos 1024 --semilla 0x1257 --jobs 2 --slot-base 182 --ignorar nt,irq --out reports/mmc5-directed-recheck
```

Desde la raíz:

```
make -C hdl out/tb_mmc5.vvp
vvp -n hdl/out/tb_mmc5.vvp
python3 -B hdl/tools/mutate_mmc5.py
```

El MMC5 completo sigue pendiente: ExRAM, fill, atributos extendidos, sprites 8x16 con selección A/B,
split vertical, IRQ exacta, audio y validación de Quartus/hardware. Estas pruebas no certifican esos recursos.


## Ampliación MMC5 implementada (2026-11-09, Codex)

El núcleo ya incluye ExRAM interna, fill, atributos extendidos, CHR A/B, IRQ
y audio de pulsos/PCM, con bus PPU integrado en hardware y en el banco API v4.
El split es parcial por el cableado de los bits bajos de la SRAM CHR.
El estado vigente, pruebas y límites se detallan en `docs/mmc5-validacion.md`;
las listas anteriores de funciones futuras corresponden a etapas históricas.

## EEPROM serie del Bandai (16) y mapper 159 (2026-11-10)

Pista sacada de la revisión del core NES de MiSTer (`docs/mister-nes-revision.md`); implementación propia.
- `hdl/rtl/eeprom_24c0x.v`: EEPROM I2C con los dos protocolos, 24C02 (256 bytes, dirección de chip,
  MSB primero, escritura y lectura secuenciales) y 24C01 (128 bytes, 7 bits de dirección + R/W, LSB
  primero, un byte por operación). Memoria en un M4K, a cero al encender. Conducta paso a paso alineada con
  Mesen2 (salida a 0 hasta el primer START/STOP, sin vuelta de página en la 24C02).
- `mapper_bandaifcg.v`: `$xxxD` (D5 = SCL, D6 = SDA) alimenta la EEPROM y `$6000-$7FFF` devuelve D4 =
  EEPROM y D3 = 0 (macro `N8_MAPPER_D`). **El 159 se añade** al mismo módulo (24C01; registros solo en
  `$8000-$FFFF`). Total: 181 mappers.
- **Semántica por rango**: el OS no da el submapper, pero cada placa decodifica un solo rango. En
  `$6000-$7FFF` (FCG-1/2) `B/C` escriben el contador del IRQ y `A` no recarga; en `$8000-$FFFF` (LZ93D50)
  `B/C` son un latch que `A` copia y `D` es la EEPROM.
- Persistencia: el contenido dura la sesión de juego. Se pierde al apagar y también al lanzar otro juego,
  porque el OS recarga el RBF. **Desde el 2026-11-24 el OS lo guarda en la SD** (ver abajo, «Partidas de las EEPROM
  en la SD»).

Validación:
- `tb_eeprom_direct` (476 comprobaciones, en `make sim`): escrituras y lecturas aleatorias y secuenciales,
  lectura de la dirección actual, chip no seleccionado, la 24C01 y sus límites, rangos de registros e IRQ
  FCG/LZ. Mutaciones detectadas: 6 de 7; la que no se detecta es equivalente, porque el reset fuerza la
  salida a 0.
- Fuzz frente a Mesen2: el 16 se prueba como dos placas reales (NES 2.0: `16_lz` = submapper 5 + EEPROM de
  256 bytes con escrituras en `$8000+`, `16_fcg` = submapper 4 con escrituras en `$6000-$7FFF`; opciones
  nuevas `submapper/nvram_bytes/wr_only` de `romgen.build`). Resultado: 8/8 idénticos con 4 semillas, con
  más de 500 pasos con IRQ en cada placa. El 159, 8/8.
- **Juegos reales (22 ROMs del 16 y el 159, 900 fotogramas, `difftest`):**
  - Sin EEPROM coincidían 9 de 22; con EEPROM coinciden **16 de 22**. Por ejemplo, Magical Taruruuto-kun 2
    se colgaba con la pantalla verde y ahora es idéntico.
  - 3 tienen diferencias menores (2–8 píxeles), las mismas que antes.
  - En los 3 que divergen el fallo es de la referencia: Mesen2 se congela en Famicom Jump y en Nishimura
    Kyoutarou Mystery (su base de datos los marca como FCG sin EEPROM) y pinta basura en SD Gundam Gaiden
    (original), mientras que el N8 muestra los juegos correctamente.
- RBF 100: 3316 LE (72 %), 2816 bits de M4K, timing cerrado.

## Mappers 192 y 153 (2026-11-10)

Segunda pista de la revisión de MiSTer. Implementación propia; 183 mappers en total.
- **192 (Waixing, MMC3 + 4 KiB de CHR-RAM):** en `mapper_mmc3.v`, GRUPO 2 (`mapper_mmc3c`, RBF 105). Los
  bancos CHR de 1 KiB `$08-$0B` van a la CHR-RAM, en la misma región aparte (`chr_raw`, `0x7C000`) que usan
  el 74 y el 191.
- **153 (Bandai LZ93D50 con SRAM, Famicom Jump II):** en `mapper_bandaifcg.v` (RBF 100).
  - 8 KiB de SRAM en `$6000`, activa al encender y controlada después por `$800D` D5. Como es PRG-RAM
    normal, el OS la guarda en la SD.
  - Bit de PRG exterior (512 KiB): el OR del bit 0 de los 8 registros de CHR.
  - Registros solo en `$8000+`, CHR-RAM sin banca y sin EEPROM.
  - La CHR-RAM de esta familia (16/153/159) ahora es lineal, igual que en Mesen2.
- Validación:
  - Fuzz frente a Mesen2: 8/8 idénticos con 4 semillas. En el 153 se ejercitaron el bit exterior y la SRAM
    activa e inactiva; en el 192, 341 lecturas de ventana cayeron en la CHR-RAM.
  - Tests directos: `tb_mmc3c_direct` (357, con el 192) y `tb_eeprom_direct` (488, con el 153).
  - Juegos reales:
    - Ying Lie Qun Xia Zhuan y You Ling Xing Dong (192): idénticos durante 1500 fotogramas, con la
      pantalla de nombre en caracteres chinos dibujada en la CHR-RAM.
    - Famicom Jump II (153): idéntico durante 1500 fotogramas y ya dentro del juego.
- **Famicom Jump II se cuelga si su SRAM empieza a cero.** Esto le pasa también en Mesen2 y no es cosa
  del mapper: con la SRAM a `$FF` o aleatoria arranca bien. Para probarlo, el banco tiene ahora
  `difftest.py --prgram-fill 0xFF`, que rellena igual la PRG-RAM del N8 (`N8_PRGRAM_FILL` en
  `N8FpgaMapper.cpp`) y la `.sav` de la referencia. **En la consola:** si el OS crea la `.SRM` llena de
  ceros, el juego se colgará con cualquier RBF. Habría que rellenarla con `$FF` antes de la primera
  partida.
- RBF 100: 3349 LE (73 %). RBF 105: 1690 LE (37 %). Timing cerrado en los dos.

## Sonido VRC7 (mapper 85, FM) — RBF 106 (Claude, 2026-11-10)

- **Qué es:** el VRC7 lleva un derivado del YM2413 con 6 canales FM de 2 operadores y 15 instrumentos
  fijos + 1 definible. Solo lo usa Lagrange Point (Japón). Hasta ahora el 85 tenía mapeo e IRQ pero no
  sonido.
- **Diseño propio** (`hdl/rtl/vrc7_fm.v`, ~400 líneas): un motor secuencial que procesa los 12 operadores
  uno tras otro con una copia de trabajo del operador (cargar → aplicar cambios pendientes → envolvente →
  fase → guardar) y una ruta de salida con las dos ROM (seno logarítmico de cuarto de onda y exponencial)
  en M4K. Una muestra por cada 36 ciclos de M2 (49 716 Hz, como el chip real a 3,58 MHz / 72) y ~130
  ciclos de 50 MHz por muestra. Las escrituras de registro entran en una cola de 8 y se aplican entre
  muestras.
- **Tablas** (`hdl/rtl/vrc7_tables.v`) generadas por `tools/fm/gen_vrc7_tables.py` a partir de sus
  fórmulas públicas (seno y exponencial), los instrumentos del VRC7 medidos por Nuke.YKT, el patrón del
  LFO de AM y la escala por tecla. El generador comprueba cada tabla contra el oráculo antes de escribir.
- **Oráculo:** emu2413 (MIT, el que trae Mesen2), configurado igual que `Vrc7Audio` de Mesen2, en
  `tools/fm/fmref.cpp` (solo herramienta de prueba; nada de emu2413 entra en el diseño).
- **Mapper** (`mapper_vrc7.v`): `$9010` (A4=1, A5=0) elige registro y `$9030` (A5=1) escribe; con `$E000`
  D6 = 1 se ignoran las escrituras y la salida queda en silencio (como Mesen2). Paso de dominio M2 → clk
  con conmutadores sincronizados. Nivel para `audio_dac.v`: 512 + muestra / 16, saturado a 0-1023.
- **RBF 106 solo para el 85** (`N8_MAPPER_S`, `snd_085`). El 85 sale del RBF 101. Al desplegar: copiar
  `106.RBF` a `EDFC/MAPS` y `maprout.py set MAPROUT.BIN 85 106`.
- Validación:
  - **Muestra a muestra:** `tools/fm/fmcheck.py` genera guiones aleatorios de escrituras (instrumentos,
    volumen, fnum/bloque, teclas, sustain, instrumento propio, registro de prueba, espejos y registros
    ignorados) y compara RTL con emu2413: **20/20 semillas idénticas, 800 000 muestras**.
  - `tb_vrc7_golden` en `make sim`: 27 301 muestras guardadas del oráculo (5 semillas + barrido de los 16
    multiplicadores), sin necesitar emu2413. Detecta 10/10 mutaciones del motor (realimentación, ML,
    patrones de envolvente, umbral DAMP, saturación de atenuación, LFO de AM, vibrato, tasa de sustain,
    forma de onda, reinicio de fase).
  - **Lagrange Point** frente a Mesen2 (registro de nivel `N8_AUDIO=1`, Mesen2 parcheado en
    `Vrc7Audio.h` con la misma escala): **equivalente por fotograma, 0 de 3599 fotogramas distintos**, ~1,96
    millones de cambios de nivel en cada lado. Ciclo a ciclo difieren en un 14 % de los ciclos porque la
    muestra del N8 cae en otra fase del divisor de 36 (Mesen2 usa un divisor de coma flotante).
    La música empieza pasada la pantalla de nombre; en el título el juego solo inicializa el chip.
- RBF 106: 3132 LE (68 %), 5632 bits de M4K, holgura de 0,50 ns a 50 MHz. RBF 101 sin el 85: 2834 LE (62 %), holgura 4,8 ns.

## Mapper 157 (Bandai Datach Joint ROM System) — RBF 100 (Claude, 2026-11-10)

- **Qué es:** la base Datach (LZ93D50 con lector de códigos de barras y una EEPROM 24C02 compartida por
  todos los juegos) y sus cartuchos de 256 KiB con 8 KiB de CHR-RAM. 7 juegos licenciados en No-Intro:
  eran los únicos licenciados del romset sin mapper en el N8.
- **Diseño** (en `mapper_bandaifcg.v`, reutiliza el LZ93D50 y `eeprom_24c0x.v`):
  - registros solo en `$8000-$FFFF`, como el 159; PRG de 16 KiB + último fijo; CHR-RAM sin banca;
  - 24C02 de la base en `$800D` (D5 = SCL, D6 = SDA), igual que el 16;
  - **24C01 del cartucho** (solo Battle Rush): SCL = bit 3 de las escrituras en `$8000-$8003`, SDA = bit 6
    de `$800D`. Se activa con el bit de pila de la cabecera (`cfg[1]`): Battle Rush es el único Datach con
    pila y 128 bytes de PRG-NVRAM, que es lo que usa Mesen2 para decidir si existe;
  - lectura en `$6000-$7FFF`: D4 = AND de las dos EEPROM, D3 = 0 (el N8 no tiene lector de códigos;
    los juegos se juegan sin tarjetas). Como en Mesen2, la 24C01 da 0 hasta su primer START/STOP.
- Validación:
  - `tb_eeprom_direct`: 728 comprobaciones (antes 488), 6/6 mutaciones del 157 detectadas (AND, bit de
    SCL, rango $8000-$8003, activación por pila, rango de registros, bit de SDA).
  - Fuzz frente a Mesen2: 8/8 idénticos (4 semillas × placa con 24C01 `_br` y sin ella `_base`).
    `fuzz.py` admite ahora `battery` en `BOARD_VARIANTS`.
  - Los 7 juegos, 1500 fotogramas con pulsaciones: **6 idénticos** (Battle Rush incluido) y J.League
    Super Top Players con una diferencia menor: el último tile (8 píxeles) de la línea 187 en 5
    fotogramas de una transición; después vuelve a ser idéntico. Es un cambio de paleta a mitad de
    pantalla que cae un ciclo de CPU a un lado u otro del borde del tile (IRQ por ciclos de CPU).
- RBF 100: 3501 LE (76 %), holgura 9,3 ns.
- Herramienta nueva: `hdl/tools/romset_mappers.py CARPETA` cuenta las ROMs por mapper y las cruza con
  `n8_top.v` (separa las de más de 512 KiB y las de mapper > 255).

## Lote pirata: 59, 83, 114, 116, 121, 194, 195, 209, 215, 253 — RBF 105 (Claude, 2026-11-10)

Los diez mappers con más ROMs del romset No-Intro que faltaban (todas piratas o aftermarket; ver
`hdl/tools/romset_mappers.py`). Datos de registro de NESdev y, para el detalle fino, de Mesen2 (leído
como referencia de hechos, sin copiar código).

- **209** (`mapper_jy.v`): el 90 con un latch de CHR tipo MMC2 en el modo de 4 KiB: lecturas de la PPU
  en `$0FD8`/`$0FE8` (y `$1FD8`/`$1FE8`) eligen el registro 0/2 (4/6); al encender {0, 4}.
- **194 / 195** (grupo 2 de `mapper_mmc3.v`): MMC3 de Waixing cuyos bancos de 1 KiB `$00-$01` (2 KiB) o
  `$00-$03` (4 KiB) son CHR-RAM, en la misma zona fuera de la máscara que el 192.
- **114** (grupo 2): registro de PRG en `$5000-$7FFF` (D7 = modo 16 KiB) y puertos del MMC3 cruzados
  (`$8001` = mirroring, `$A000` = selección con D2-D0 barajados, `$A001` = latch de IRQ, `$C000` = dato
  una vez por selección); IRQ del MMC3A (no dispara al recargar con 0 salvo recarga de `$C001`).
- **121** (grupo 2): protección en `$5000-$5FFF` (tabla de escritura y lectura), bit exterior por `$5180`
  y una tabla de comandos en `$8003`/`$8001` que carga tres bancos de PRG extra. El «hack» de Mesen2 para
  ROMs con PRG = CHR solo cambia el bit de CHR por encima de 256 KiB, que esos juegos no tienen.
- **215** (grupo 2, UNL-8237): `$5000`/`$5001` bancos exteriores de PRG/CHR y modo NROM, `$5007` elige la
  tabla que baraja el puerto y el valor de selección del MMC3.
- **59, 83, 253** (`mapper_pirate.v`, nuevo):
  - 59 (multicarts D1038): la dirección escrita es el registro; con A8 las lecturas de ROM devuelven los
    DIP (0).
  - 83 (Cony/Yoko): decodificación por dirección completa como el oráculo; PRG 8/16 KiB, CHR 1/2 KiB,
    4 bytes de RAM en `$5100`, IRQ por ciclos de CPU que se desactiva al llegar a 0.
  - 253 (Dragon Ball de Waixing): registros de CHR por nibbles, bancos 4/5 de **CHR-RAM de 2 KiB**,
    IRQ cada 114 ciclos de CPU. Como su CHR-ROM ocupa los 512 KiB enteros (y dos juegos usan los
    últimos bancos), la CHR-RAM es un **M4K de la FPGA que conduce el bus de datos de la PPU**, como la
    ExRAM del MMC5 (nueva macro `N8_MAPPER_XDP` y selector de conducción PPU por mapper en `n8_top.v`).
- **116** (`mapper116.v`, nuevo): placa con clones de VRC2, MMC3 y MMC1; `$4100` elige el chip activo
  (y con A0 reinicia el MMC1), cada uno conserva sus registros; IRQ del MMC3 solo con el MMC3 activo.
- Validación:
  - Fuzz frente a Mesen2: 194, 195, 114, 121, 215 idénticos (2 semillas); 59, 83, 253 idénticos (4
    semillas, tras corregir el rango `$8310-$8317` del 83); 116 idéntico (3 semillas). 209: diverge en las
    mismas semillas y pasos que el 90 (el residual ya conocido de la IRQ por ciclos del J.Y.); sin comparar
    nametables, nada más (las páginas de nametable más allá de la CHR son el residual del 211).
  - `tb_pirate_direct` (nuevo, 45 comprobaciones): CHR-RAM interna y forzado de ROM del 253, mirroring de
    arranque del 253, IRQ del 253 y del 83, RAM y DIP del 83, 59, cambio de chip del 116 y latch del 209;
    10/10 mutaciones detectadas.
  - **Juegos reales: los 68 del romset que caben (≤ 512 KiB), 1500 fotogramas con pulsaciones.**
    51 idénticos, 16 con diferencias menores y 1 distinto:
    - menores: de 1 a 12 píxeles (104 en Garou Densetsu Special) en una o dos líneas de un corte de
      pantalla por IRQ, en fotogramas sueltos: la misma temporización de un ciclo que en otros MMC3. Power
      Rangers III (209): 8 píxeles en la línea 0 durante la intro.
    - **Kart Fighter (116), distinto:** Mesen2 dispara una IRQ al volver al modo MMC3 porque congela su
      detector de A12 fuera de ese modo y además reacciona a un aviso de dirección de la PPU que no cambia
      la dirección (línea 240). Nada de eso es visible en el bus del cartucho; aquí esa IRQ no salta y el
      juego sigue otro camino desde el título. Hay que verlo en la consola.
      **Comprobado en la NES (2026-11-26, 105.RBF de la v0.6.3-beta):** Kart Fighter (116) funciona igual que la
      versión K-F1 (mapper 4, MMC3 normal): título, selección de personaje, pelea con el marcador partido por la
      IRQ, pausa y vuelta al menú con RESET. Somari v1.1 (116) también: título, Green Hill Zone, enemigos, muerte y
      reaparición. La diferencia es solo de Mesen2; el HDL no se cambia. (Una primera tanda con el cartucho movido
      dio motas de sprites en el título, a Bowser roto y letras cambiadas en el menú: era el contacto.)
  - Correcciones que salieron de los juegos: el 253 arranca con el mirroring de la cabecera (Mesen2 no lo
    cambia hasta `$9400`); su CHR-RAM se escribe una vez por pulso de /WR; el 116 deja leer la PRG-RAM en
    `$6000-$7FFF` (nunca escrita: allí todo son registros), como el oráculo.
- Banco de pruebas: `simtop.py`/`difftest.py` conocen la macro `N8_MAPPER_XDP`. El puente
  (`N8FpgaMapper.cpp`) deja correr `clk` antes de leer la PPU con cualquier mapper con RAM interna en el bus
  de la PPU (antes solo el MMC5) y, para el 253, da 3 flancos de `clk` extra en cada acceso a la PPU (sin
  mover el tiempo del banco): con `RdLimit()` recortando el avance, la RAM síncrona devolvía el dato de la
  dirección anterior y el texto chino del 253 salía corrupto. En la consola `clk` corre siempre.
- RBF 105: 3075 LE (67 %), 16 Kbit de M4K más, holgura 10,9 ns.
- **Total: 194 mappers.** Romset No-Intro: 170 de sus 275 mappers y 5998 ROMs que caben; faltan 185 ROMs
  que cabrían (105 mappers, casi todos con 1-3 ROMs piratas) además de las de más de 512 KiB y mapper > 255.


## Mapper 4: protección de PRG-RAM de `$A001` (2026-11-15)
- El MMC3 del mapper 4 respeta ya `$A001` como Mesen2 en el submapper 0: al arrancar la PRG-RAM está
  deshabilitada, D7 la habilita y D6 la deja en solo lectura. Antes se ignoraba.
- El núcleo no recibe el submapper de la cabecera, así que el MMC6 (StarTropics I y II) se reconoce por su
  propia señal: escribir `$8000` con D5 = 1 (habilita su RAM; un MMC3 ignora ese bit). Desde ese momento, y
  hasta volver al menú, la PRG-RAM queda libre como antes.
- Fuzz del 4 (`--semilla 1`, 2 y 3, 600 pasos): idéntico a Mesen2 con la detección del MMC6 apagada; con ella
  encendida difiere solo porque el fuzz escribe `$8000` con D5 = 1 al azar. StarTropics I y II, Crystalis,
  Super Mario Bros. 3: idénticos en el banco; Kirby's Adventure (7 px) y The Adventures of Lex and Grim
  (diverge en el fotograma 91) dan exactamente lo mismo que antes del cambio.

## Fallos de la tanda de consola de los RBF 103-106 (2026-11-15)

Primera tanda en la NES real de los RBF 103 a 106 (39 juegos NTSC elegidos por cobertura, modo `ejecutar` de
`tools/consola/prueba.py`). Dos juegos fallaban solo en la consola; los dos se reproducen también en `difftest.py`.

- **35 (Wario Land 2, JY039): sin PRG-RAM.** El mapper 35 no daba RAM en `$6000` (se suponía que la placa no la
  lleva), pero la cabecera NES 2.0 declara 8 KiB de PRG-NVRAM con pila y el juego se cuelga sin ella (gris en la
  NES, verde en el banco). Ahora `mapper35.v` da 8 KiB en `$6000-$7FFF` si la cabecera tiene el bit de pila
  (`cfg[1]`), como Mesen2. Difftest: de «diverge desde el fotograma 1» a «menor» (97 píxeles). El fuzz ya no
  ignora `$6000` en el 35 (4 semillas iguales).
- **176 (Super 9999999-in-1): CHR-RAM inexistente.** Al entrar en Track & Field el multicart escribe
  `$5FF0=$64`, con el bit 5 («CHR-RAM») a 1. El modelo pasaba entonces la CHR a la RAM, vacía; la placa no tiene
  CHR-RAM y Mesen2 solo la usa si el cartucho la tiene. El OS no pasa el tamaño de la CHR-RAM (solo `Byte6 & 0x1B`
  y el bit «solo CHR-RAM»), así que con CHR-ROM se toma la pila como indicio: en No-Intro los 28 juegos 176 con
  CHR-ROM y CHR-RAM llevan pila y los 5 sin pila no tienen CHR-RAM. `$5xx0.5` y la «RAM en el primer banco de CHR»
  de `$A001` solo valen con `cfg[7] || cfg[1]`. Difftest de los 5 sin pila: Super 9999999-in-1 y Xiao Boshi
  pasan a idénticos; 20-in-1 sigue idéntico, Spider-Man (1 píxel) y Dream Master (40 píxeles desde el 752)
  quedan como estaban.
- Fuzz del 176: la ROM sintética pasa a NES 2.0 con 32 KiB de PRG-RAM (`PRG_RAM_KB`) y sin CHR-RAM, como las
  reales; la variante `_ram` declara 256 KiB de CHR-RAM. En iNES 1.0 Mesen2 pone 256 KiB de CHR-RAM aunque haya
  CHR-ROM, caso que no existe en No-Intro. Quedan diferencias en algunas semillas (2 de 6) por un artefacto de
  Mesen2: la «RAM en el primer banco de CHR» no comprueba si hay CHR-RAM y, sin ella, `SetPpuMemoryMapping`
  deja el mapeo anterior; el modelo lee la CHR-ROM.

Otros resultados de esa tanda que no son fallos del mapper: las peleas de los juegos de lucha (90, 121, 209)
siguen otro camino por unos fotogramas de diferencia; Super Mario & Sonic 2 (90) y AV Kyuukyoku Mahjong 2 (116)
tampoco arrancan en Mesen2. El OS v13 lista los archivos en el orden de la FAT, no alfabético, en páginas de 21
entradas que se cambian con Derecha/Izquierda: hay que copiarlos a la SD en orden, y `menu.py` pasa de página.

Con el 105.RBF corregido, Wario Land 2 y Super 9999999-in-1 dan «ok» en la NES. **Toy Story (219), resuelto:**
se queda en gris en la consola tras «loading...» y no vuelve al menú con RESET ni con Select+B, pero en
`difftest.py` sale idéntico a Mesen2, también con la PRG-RAM inicial a `0xFF` o `0x55`: el fallo es solo del
hardware y hay que acotarlo en la consola.
  Descartado (2026-11-15): RAM de la CPU (Mesen2 arranca con RAM a 0, a 1 y aleatoria), PRG-RAM, configuración del
  OS («Rom Info»: mapper 219, PRG 8, CHR 16, «EX RAM», igual que Pocahontas 2, que va bien), síntesis (sin latches;
  bits constantes coherentes), `n8_top` completo del RBF 105 en Verilator (idéntico) y el estado que deja el OS: dos
  variantes de la ROM con prólogo en `$FFEC` (B: `SEI` + `$4017=$40` + leer `$4015`; C: `SEI` + dos VBlank) también
  se quedan en negro/gris en la NES. El juego no llega a pintar el copyright (Mesen2 lo pinta en el fotograma 0) y
  su reset no empieza con `SEI`. El firmware oficial pone el 219 en su RBF de mappers sencillos, no con el MMC3.

- **Causa de Toy Story (2026-11-16): el OS v13 cambia el mapper 219 por 0 (y el 220 por 4)** antes de escribirlo en
  el registro 131 (`OS.BIN` `$B182`; elige el RBF con el número original, así que carga el 105). El FPGA recibía un
  NROM y mostraba los primeros 32 KiB: en `$E000` quedaba el banco 3 (medido en la NES con una ROM de prueba de un
  color por banco). Ni el difftest ni el netlist de Quartus lo veían porque el puente no hacía esa traducción.
  Arreglo: `n8_top.v` trata un mapper 0 con PRG > 32 KiB (ningún NROM lo tiene) como 219, y
  `tools/n8sim/N8FpgaMapper.cpp` imita la traducción del OS. Toy Story: 6 de 7 escenas «ok» en la NES (la 120 es
  la pantalla de copyright, casi negra). El 220 (alias del 4 en el OS) sigue siendo un MMC3 normal.
- **Apaño retirado el mismo día (RTL limpio):** `n8_top.v` ya no trata «0 con PRG > 32 KiB» como 219, y el puente
  de Mesen2 pasa el mapper de la cabecera tal cual. El OS propio (`os/`) escribe en el reg 131 el número de la
  cabecera, sin traducir. Consecuencias:
  - Solo cambia la lógica del `105.RBF` (el que lleva el 219). Los otros seis salen idénticos byte a byte a los
    compilados antes de añadir el apaño (los de la tanda de consola del 15-11), porque el mapper 0 es el caso por
    defecto del selector. Respecto a los de v0.1.3, que se compilaron con el apaño, cambian los siete archivos.
  - **Con el OS v13 de fábrica, el 219 (Toy Story) vuelve a no funcionar**: el v13 lo sigue cambiando por 0. Con el
    OS propio funciona (probado en la NES el 2026-11-17, después de corregir la lectura de cabeceras NES 2.0 del
    lanzador: la de Toy Story tiene datos en los bytes 12 y 15, y el OS la tomaba por una cabecera con basura y
    lanzaba el mapper 11). Quien necesite el v13 con el 219 tiene el RBF anterior en el historial de git.
  - El alias 220 → MMC3 se queda: no es un apaño para el v13, es una entrada de la tabla de mappers.
- Herramientas que quedaron de esta búsqueda: `N8_MACROS="N8_DEPURAR_219" make -C hdl out/105.RBF` compila un RBF que
  guarda las 16 primeras escrituras del 219 y las devuelve en `$5000-$503F`; Quartus exporta el netlist con
  `quartus_eda --simulation --tool=modelsim --format=verilog` y se puede simular con iverilog quitando el PLL de
  `cycloneii_atoms.v`.

## Reparto de los RBF: ninguno por encima del 85 % (2026-11-24)

Con la etapa de volumen del sonido de expansión, el 102.RBF llegaba a 4341 LE (94 %): N163 703, `mapper_latch` 1143,
`mapper_mmc3b` 626, `mapper_irqcpu` 669 y ~1025 de selector y pegamento. **`mapper_irqcpu` (40, 42, 50, 73, 106 y
142) pasa al 104.RBF**; MAPROUT.BIN sale de `n8_top.v` (`gen_maprout.py`), así que el OS no cambia: basta con poner
en la SD los RBF y el MAPROUT nuevos (los dos a la vez).

| RBF | Contenido | LE | Uso | Holgura de *setup* |
|---|---|---|---|---|
| 100 | fases 1-3b (MMC1, MMC3, VRC2/4, FME-7 con 5B…) | 3570 | 77 % | 10,1 ns |
| 101 | fase 3c (VRC6, RAMBO-1, Sachen, TXC…) | 2903 | 63 % | 5,4 ns |
| 102 | Namco 163, `mapper_latch`, `mapper_mmc3b` | 3579 | **78 %** (antes 94 %) | 6,4 ns |
| 103 | MMC5 | 1116 | 24 % | 6,1 ns |
| 104 | **`mapper_irqcpu`**, Kaiser 56, 91/117/222, NWC 105, misc4 | 2104 | **46 %** (antes 32 %) | 12,5 ns |
| 105 | JY, MMC3c, 35, FK23C, piratas, 116 | 3083 | 67 % | 10,2 ns |
| 106 | VRC7 | 3185 | 69 % | 2,1 ns |
| 254 | FDS | 2788 | 61 % | 13,5 ns |
| 255 | menú (solo el modo OS) | 131 | 3 % | 13,2 ns |

La holgura de *hold* es positiva en todos (+0,215 ns, la misma en el 255, sin sonido).

**Probado en la NES (2026-11-24, modo banco, OS y RBF de esta rama):** los cinco mappers movidos con juego en la
colección van con el 104: Super Mario Bros. 2 Whirlwind (40) y N-32 (50), Ai Senshi Nicol de Kaiser (42), Salamander
(73) y Final Command de Whirlwind (142): título y partida, con las barras de estado fijas (IRQ por ciclos). Del 106
no hay ROM. Regresión del 102: Battle Fleet (19), Senjou no Ookami (94) y Time Diver Avenger (250) bien; el FDS
(Zelda, 254.RBF con la etapa de volumen) carga con su partida.

## Partidas de las EEPROM en la SD (2026-11-24)

- `eeprom_24c0x.v` tiene un puerto para el OS (`h_a`, `h_we`, `h_d`, `h_q`) que manda en el M4K mientras `rst` = 1
  (modo OS: el protocolo está parado). `mapper_bandaifcg.v` abre con él una **ventana en el modo OS**, solo con el
  mapper en reset: `$5400-$54FF` la EEPROM principal (24C02, o la 24C01 del 159 en `$5400-$547F`), `$5500-$557F` la
  24C01 del cartucho del Datach y `$5580-$55FF` = `$A5` (firma: con otro RBF, o tras encender, hay bus abierto).
  Escrituras capturadas en la bajada de M2 y pasadas a `clk` con un conmutador sincronizado; lecturas por el camino
  de la fase 3d (`n8_top.v` deja conducir en el modo OS solo al caso `mapper_id` = `$FF` → `do_016`). El dato de la
  lectura depende solo de la dirección, no de M2: así no cambia en el instante en que se suelta el bus (el banco
  lo vio como un pico al bajar M2). `$6000` ya no conduce en el modo OS (es la PRG-RAM).
- El OS (`os/src/eeprom.s`, `os/LEEME.md` §«EEPROM serie del Bandai») escribe la partida en la ventana antes de saltar
  al juego, la relee, y la recoge al volver con RESET (el RBF sigue cargado y el M4K intacto).
- Banco: `tb_eeprom_direct` 1648 comprobaciones (antes 728): lectura de lo que escribieron los juegos, firma, nada
  conduce fuera de la ventana ni en el juego, escritura y lectura de los 384 bytes, accesos seguidos, el juego ve lo
  que escribió el OS (24C02, 24C01 del cartucho y 159). `tb_fase3d`: la ventana por el top, con la vigilancia del bus.

- RBF 100: 3639 LE (79 %), holgura 7,57 ns. Los demás RBF no cambian de contenido (102: 77 %, 106: 69 % con 0,81 ns);
  ninguno pasa del 85 %. OS: `probar_os.py` 268/268 (23 nuevas de la EEPROM).

## Mapper 208 (Gouder 37017, Street Fighter IV) (2026-12-02)

- En el `105.RBF`, como variante del grupo 2 de `mapper_mmc3.v` (`M208`). Datos públicos: NESdev Wiki
  «INES Mapper 208» y FCEUmm (`208.c`, tabla de protección comparada byte a byte).
- $4800-$4FFF y $6800-$6FFF: D0 y D4 = banco de 32 KiB (`{D4, D0}`), D5 = mirroring (0 vertical, 1 horizontal).
  Al encender vale $11 (último banco). El MMC3 solo hace CHR e IRQ; $A000 no cambia el mirroring.
- **Diferencia con Mesen2 (mirroring):** Mesen2 (`MMC3_208`) deja el mirroring en el $A000 del MMC3 e ignora D5.
  Aquí se sigue NESdev, como en el resto del proyecto: la página «INES Mapper 208» describe el registro como «PRG
  Bank and Mirroring ($4800-$4FFF, $6800-$6FFF)» con el bit «M» en D5 (0 vertical, 1 horizontal) y solo menciona el
  mirroring del MMC3 para el submapper 1 (la versión sin protección). FCEUmm (`src/boards/208.c`) hace lo mismo:
  toma el mirroring de D5 y no del $A000. En la ROM tampoco hay escrituras a $A000/$A001; en cambio, cada cambio de
  banco escribe en $4823 el valor con `AND #$DF` y `ORA $042D`, es decir, el juego guarda D5 aparte en $042D y lo
  vuelve a poner cada vez. En la consola, título, selección y lucha se ven bien con D5.
- $5000-$57FF: índice; $5800-$5FFF: cuatro bytes (A1-A0) = D XOR tabla[índice], que se leen en $5800-$5FFF
  (`cpu_doe`; `n8_top.v` deja conducir al `do_504` con el 208). El juego escribe ahí código y salta a $5800.
- Sin PRG-RAM.
- IRQ: el contador del 208 solo avanza si A13 cambió hace menos de ~2,4 µs (la PPU está dibujando) y como mucho una
  vez cada 50 bajadas de M2 (una línea son ~114). Las demás variantes no cambian.
- **Diferencia con Mesen2 y con un MMC3 normal (IRQ):** es un apaño solo para el 208; Mesen2 y un MMC3 real cuentan
  toda subida filtrada de A12, también fuera del dibujo. Motivo: el juego nunca escribe $C001 (cada IRQ escribe $E000,
  $E001 y la latch nueva en $C000) y su NMI escribe la paleta por $2006 = $3F00, que pone A12 alto durante el
  vblank. Esa subida contaba como una línea más, así que toda la cadena de cortes de la imagen siguiente salía
  desplazada. Cómo se vio: en el mismo N8 chino de Famicom, antes de pasarlo a este firmware, con el OS oficial
  1.26 y un 208 propio sobre la plantilla de mappers de Krikzz, con un contador tipo MMC3 (A12 muestreada en cada
  bajada de M2, subida válida tras 3 muestras bajas). El juego arrancaba, pero en el título salían letras del
  alfabeto encima del logotipo, en la selección el retrato grande del centro salía roto y en la lucha los retratos
  del marcador salían con otros gráficos: zonas fijas de la pantalla con el banco de CHR de otro corte. Con «solo
  mientras dibuja» y «una vez por línea» quedó bien. El `105.RBF` de este proyecto ya llevó el apaño desde su
  primera prueba, así que con este firmware no se vio sin él. La comparación con Mesen2 en `difftest.py` (1500
  imágenes) da la misma imagen salvo unos píxeles en las líneas de corte, y la lucha se separa hacia la imagen ~1300
  por la diferencia de IRQ.
- ROM conocida: la de GoodNES/No-Intro lleva mapper 189 en la cabecera; hay que poner 208 (bytes 6 y 7).
- Probado en un N8 chino de Famicom con el OS propio: Street Fighter IV sin fallos gráficos y Super Mario Bros. 3.
  Banco de pruebas: casos nuevos en `tb_mmc3c_direct.v` (PRG, mirroring, protección, sin RAM e IRQ con y sin dibujo).


## Mapper 51 (BMC 11-in-1): encendido y CHR-RAM (2026-12-03)

- Fallo reportado: «11-in-1 Ball Games» (Side Pocket y los demás) no arrancaba bien. Dos causas:
  1. Al encender, el RTL dejaba el modo 0 (16 KB) y Mesen2 el modo 1 (32 KB): el vector de reset salía de otra página.
     Ahora `r[1][0]` guarda D1 invertido, así el reset deja el modo 1.
  2. El volcado «11-in-1 Ball Games [!]» (GoodNES) declara 8 KB de CHR-ROM (casi todo ceros: relleno), pero las placas
     del 51 solo llevan CHR-RAM y el juego dibuja sus gráficos. Con el 51 la CHR se puede escribir siempre.
- Comparación con Mesen2 (`difftest.py`, 900 fotogramas): con la cabecera corregida a CHR-RAM, idéntico. Con la ROM tal
  cual, el N8 da los mismos 900 fotogramas que Mesen2 con la cabecera corregida (Mesen2, con CHR-ROM, dibuja basura).
- Pruebas nuevas en `tb_fase4.v` (encendido en modo 32 KB, modo 0 tras $6000, CHR escribible con CHR-ROM en la
  cabecera); fallan sin el arreglo.


## Mappers NES 2.0 de 256 en adelante (2026-12-09): 319, 286 y 268 — RBF 104

Los tres entran por el número de 12 bits (reg 141, ver `docs/hardware-fpga.md`) y van en el `104.RBF` (el de menos
ocupación; MAPROUT los lleva al índice 104 de su sector 1). El banco de pruebas necesita el puente de Mesen2 con el
reg 141: **al recompilar `MesenCore.so`, el ejecutable `Mesen` lo vuelve a extraer de sus recursos al arrancar si la fecha
de modificación o el tamaño del archivo no coinciden con los de la copia embebida** (`DependencyHelper.cs`); para que
se quede el nuevo hay que dejarle la misma fecha que tenía el anterior (`touch -d`; el tamaño coincidió).

### Mapper 319 (HP-898F / KD-7/9-E, multicart de 4 juegos) — `mapper_hp898f.v`
- Dos registros: $6000-$7FFF y $E000-$FFFF (A14 y A13 a 1), A2 elige R0 (CHR) o R1 (PRG y mirroring).
  R0: CHR de 8 KB = D6-D4 con el bit 2 anulado por D0 y el bit 1 por D1. R1: PRG de 16 KB = D5-D3; D6 pone el bit 2
  a 0 en $8000 y a 1 en $C000 (juego de 32 KB o de 16 KB repetido); D7 = mirroring (1 vertical). Sin PRG-RAM; los dos
  registros valen 0 al encender.
- Difftest contra Mesen2 (`Hp898f.h`, solo leído), 1200 fotogramas: **17 de 17 ROMs idénticas** (todas las de la
  colección: Super Game 4-in-1 KG-410…KG-497, Olympic 2000 y 9999999-in-1; 128 KB de PRG y 64 KB de CHR).
- Banco de pruebas: `tb_nes20.v` (sección 319).

### Mapper 286 (Waixing BS-5, multicart de 4 juegos) — `mapper_bs5.v`
- Cuatro ventanas de PRG de 8 KB y cuatro de CHR de 2 KB; la ventana la elige A11-A10 de la **dirección** de escritura
  (no el dato): $8000-$8FFF = CHR 2 KB = A4-A0; $A000-$AFFF = PRG 8 KB = A3-A0, solo si A(4 + DIP) = 1.
- **DIP:** la placa tiene 2 interruptores y Mesen2 los toma de la configuración del juego; el RTL fija el valor por
  defecto de Mesen2 (0), o sea que la escritura de PRG necesita A4 = 1. Las 10 ROMs de la colección se comportan igual con
  ese valor. Al encender las ocho ventanas apuntan a la última página, como Mesen2. Sin PRG-RAM.
- Difftest contra Mesen2 (`Bs5.h`, solo leído), 1200 fotogramas: **10 de 10 ROMs idénticas** (Super Game 4-in-1
  F-4001…F-4010; 128 KB de PRG y 64 KB de CHR).
- Banco de pruebas: `tb_nes20.v` (sección 286).

### Mapper 268 (Coolboy / MINDKIDS, MMC3 con registros exteriores en $6000) — `mapper_coolboy.v`
- MMC3 completo (mismos registros e IRQ por A12 con `a12_filter` que `mapper_mmc3.v`, pero con registros de banco de 8 bits)
  más cuatro registros exteriores X0-X3 en cualquier escritura de $6000-$7FFF (X[A1-A0] = dato; se bloquean con X3 D7 = 1 y
  D4 = 0). Reducen o sustituyen los bits altos del banco de PRG y CHR (máscara y base de X0/X1, modo X3 D4 con banco fijo
  por X3/X2, X3 D6 con las ventanas de CHR y los últimos bancos); las fórmulas están en la cabecera del módulo. Se calcula
  con 6 bits de PRG (512 KB) y 8 bits de CHR de 1 KB (256 KB): las ROMs de más de 512 KB de PRG no caben en el N8 (31 de las
  86 ROMs de la colección con este mapper sí caben, las demás van de 1 a 32 MB).
- **CHR-RAM de 256 KB** (Mesen2 la da siempre que la ROM no lleva CHR-ROM): se usa tal cual, con la máscara abierta del OS
  (reg 133 = $FF).
- **Submapper (reg 141):** Mesen2 solo lo mira para una cosa: con submapper 0 el $A001 D7 enciende la PRG-RAM; con otro
  la RAM queda siempre mapeada (y D7 solo decide la escritura). El RTL recibe `submapper` (nueva macro `N8_MAPPER_SM`
  en `n8_top.v`). Mesen2 solo tiene PRG-RAM si la cabecera la declara; el N8 siempre tiene el chip y la FPGA no recibe el
  tamaño (solo el bit de batería, `cfg[1]`), así que **con submapper != 0 y sin batería se da por hecho que no hay RAM**
  (bus abierto) y con batería se lee siempre; con submapper 0 la RAM se ve cuando el juego la activa. Es una heurística: un
  submapper != 0 con RAM sin batería (en la colección solo hay de más de 512 KB, que no caben) perdería su RAM. Hizo falta
  por **Kira Kira Star Night DX** (submapper 1, sin RAM en la cabecera): escribe $55 y $AA en $6000 y comprueba que lo
  leído no coincide; con la RAM presente tomaba el otro camino y salía distinto a Mesen2 desde el fotograma 229 (con la
  RAM oculta, idéntico).
- Difftest contra Mesen2 (`MMC3_Coolboy.h` y `MMC3.h`, solo leídos), 1200 fotogramas: **las 31 ROMs de la colección que
  caben**: 27 idénticas y 4 con diferencias menores (**Gardman**, **Fengchen Yixialu**, **Saiwai Qixia Zhuan** y
  **Wulin Waizhuan**: 8-12 fotogramas de 1200 con 6-14 píxeles distintos en una sola línea; la IRQ del MMC3 con el filtro
  de A12 frente a la instantánea de Mesen2, como en los demás MMC3, ver arriba). Submapper 1: Dai-2-ji Chaoji Jiqiren Dazhan,
  Hejin Fengbao y Kira Kira (las tres idénticas); los submapper 3, 6 y 8 de la colección son de más de 512 KB.
- **Submapper 1 (MINDKIDS, 2026-12-18):** los registros exteriores van en `$5000-$5FFF` y `$6000-$7FFF` solo es PRG-RAM
  (en el 111.RBF sin `$5FF0-$5FFF`, la ventana del OS). Hasta ahora se atendían en `$6000` con cualquier submapper: los
  multijuegos de armar de clusterrr.com (3-in-1 Mario, submapper 1, 1 MiB) entraban al menú pero no lanzaban nada (el
  lanzador escribe `$5000-$5003`). En EmuDrive (el mismo arreglo en `mappers_f4.js`) lanzan sus tres juegos, que no usan
  la PRG-RAM. Pruebas en `tb_nes20.v` y `tb_coolboy_mj.v`.
- Banco de pruebas: `tb_nes20.v` (sección 268: MMC3, X0-X3, bloqueo, PRG-RAM por submapper e IRQ).

### Reset en el banco y en la consola (2026-12-09)
- `run_test.lua` acepta `N8_RESET=f1,f2,...` (pulsa RESET al terminar esos fotogramas) y el puente (`N8FpgaMapper::Reset`) deja
  pasar el pulso con M2 parado `N8_RESET_MS` ms (20 de fábrica) antes de que la CPU lea el vector. Antes, Mesen2 ponía a 0 los relojes de la
  CPU y la PPU en el reset y el RTL se quedaba congelado (hasta el NROM salía negro). Con `N8_RESET_MS=0` (M2 sin parar: el juego vuelve a
  arrancar con los registros del mapper) SMB, 9999999-in-1 (319) y Chongwu Baobao (268) salen idénticos a Mesen2. Con 20 ms el banco
  pone el reg 136 a 0 como el OS, así que el reset vuelve al modo OS (en el banco no hay BIOS: diverge, es lo esperado).
- En la consola, con el OS propio (reg 136 = 0), **un solo pulso del kit Lava ya vuelve al menú** (medido con Contra). El negro del 319
  en la consola no era el reset: el juego elegido en 9999999-in-1 (Start, Start, A) se queda en negro y sin leer el mando ya antes del
  reset, igual que en Mesen2 (fotogramas 700-790 negros en los dos lados), y el kit Lava solo actúa si el juego lee el mando. El botón
  RESET sí vuelve al menú. No es un fallo del N8.

### Ocupación y RBF (2026-12-09)
`104.RBF`: 2129 LE (46 %; antes 1843), margen de tiempo en `clk` +11,5 ns (periodo 20 ns), 88 de 89 pines. Los tres
mappers suman 286 LE. MAPROUT (`gen_maprout.py`): 268, 286 y 319 apuntan al 104 en el sector 1 (bytes 524, 542 y 575 = 512 + mapper - 256); el
resto del MAPROUT no cambia.



## Submapper NES 2.0 en los mappers que ya existían (fase A2, 2026-12-09)

Con la fase A el OS pasa el submapper a la FPGA (reg 141, bits 7-4; `submapper` en `n8_top.v`). Esta fase lo usa donde cambia
el comportamiento. **Con submapper 0 o iNES 1.0 cada mapper sigue con su heurística de siempre** (comprobado: copias de las ROMs
con el submapper puesto a 0, hashes de fotograma del N8 idénticos entre el RTL de antes y el de ahora: VRC 13 de 13, 185/78/71/4
9 de 9). Macros nuevas en `n8_top.v`: `N8_MAPPER_XSM` (con `chr_raw`) y `N8_MAPPER_XDSM` (con lectura de registros y `chr_raw`);
`N8_MAPPER_SM` ya existía.

**Método:** `difftest.py --instancias --clk-auto --rtl`, 1200 fotogramas, contra Mesen2 (que sí respeta el submapper), con las
ROMs NES 2.0 de la colección con submapper != 0 que caben en el N8. «Antes» con el RTL del último commit; «después» con el
nuevo. Si salían idénticas, el mapper no se toca.

| Mapper / submapper | ROMs | Antes | Después | Cambio |
|---|---|---|---|---|
| 21.1/2, 23.1/2/3, 25.1/2/3 (+ 22) | 43 | 27 ok, 12 menor, 4 diverge | 27 ok, 13 menor, 3 diverge (Guardian 5, 25.1: diverge → menor) | sí: líneas de dirección exactas |
| 185.4-7 | 11 | 10 ok, 1 diverge (Seicross) | 11 ok | sí: diodos de la protección |
| 78.1/78.3 | 2 | Holy Diver diverge, Cosmo Carrier menor | Holy Diver ok, Cosmo Carrier menor (igual) | sí: placa por submapper |
| 4.3 (MC-ACC) | 15 | 11 ok, 2 menor, 2 diverge | 13 ok, 2 menor (Mickey's Safari de diverge a menor) | sí: IRQ cada 8 bajadas de A12 |
| 4.1 (MMC6), 4.2, 4.4, 4.5 | 9 | 9 ok | (no se toca) | no: ya idénticas |
| 16.4/16.5 | 17 | 10 ok, 7 menor, 0 diverge | (no se toca) | no: ya decodifica por rango |
| 34.1/34.2 | 11 (+4 sub 0) | 14 ok, 1 diverge (Kart Racer, submapper 0) | (no se toca) | no: `cfg[7]` ya distingue BNROM/NINA |
| 210.1/210.2 | 14 | 14 ok | (no se toca) | no: ya idénticas |
| 1.5 (SEROM) | 12 (+3 sub 0) | 15 ok | (no se toca) | no: ya idénticas |
| 232.1 (Aladdin) | 7 (+1 sub 0) | 8 ok | (no se toca) | no: ya idénticas |
| 71.1 (Fire Hawk) | 2 | 2 menor (8 px) | igual | no: se probó el control de pantalla de Mesen2 desde el principio y el N8 salió idéntico; se quitó |
| 176.x | 14 (6 de sub 0) | 9 ok, 2 menor, 3 diverge | (no se toca) | no: Mesen2 no mira el submapper del FK23C; los que divergen son de otra causa |

No hay ROMs con submapper != 0 en 2/3/7 (conflictos de bus: informativo), 19.x (mezcla de audio) ni 176.1/5 que quepan en el N8
(PRG > 512 KB), y no se implementan.

### VRC2/VRC4 (`mapper_vrc24.v`)
- 21: 1 = VRC4a (A0 = A1, A1 = A2), 2 = VRC4c (A0 = A6, A1 = A7). 23: 1 = VRC4f y 3 = VRC2b (A0 = A0, A1 = A1), 2 = VRC4e (A0 = A2,
  A1 = A3). 25: 1 = VRC4b y 3 = VRC2c (A0 = A1, A1 = A0), 2 = VRC4d (A0 = A3, A1 = A2). Con submapper 0 se mezclan (OR) como antes.
- VRC2 (23.3 y 25.3): sin IRQ, sin modo de PRG y mirroring de 1 bit (D0). 23.1/23.2 y 25.1/25.2 son VRC4 (con modo de PRG e IRQ).
- **Diferencia con Mesen2:** trata el 23.1 como VRC2b (sin IRQ ni modo de PRG); aquí es VRC4f, como dice NESdev. Las tres ROMs de 23.1
  de la colección (Crisis Force muestra, World Hero y su variante) divergen igual que antes: en World Hero se ve que el N8 dibuja bien
  el juego y Mesen2 no. Guardian 5 (25.1) sale con el mapa roto en Mesen2 y bien en el N8; con las líneas exactas baja de diverge a menor.
- El `$6000` de microhilo del VRC2 (un bit de lectura) sigue sin implementar.

### CNROM protegido, 185 (`mapper_cnrom.v`)
- Submapper 4-7: la CHR se activa solo si D1-D0 de la escritura valen (submapper - 4); con 0, la regla de siempre ((D & $0F) != 0 y D != $13).
  Seicross (185.4) escribe $21 y luego $20: con la regla de 0 queda sin CHR (pantalla en blanco), con la del submapper 4 arranca como en Mesen2.
- Mesen2 emula el conflicto de bus (dato AND byte de la ROM); el N8 no ve la ROM durante una escritura, así que depende de que el juego escriba
  valores sin conflicto (los de la colección lo hacen).

### Jaleco JF-16 / Irem IF-12, 78 (`mapper_jaleco78.v`)
- Submapper 3 = Holy Diver (D3: 1 vertical, 0 horizontal); 1 = Cosmo Carrier (D3: pantalla única); con 0 sigue mandando `cfg[3]` (la marca de
  4 pantallas de las cabeceras iNES de Holy Diver). La cabecera NES 2.0 de Holy Diver no lleva esa marca, por eso salía mal.

### MC-ACC, mapper 4 submapper 3 (`mapper_mmc3.v`)
- Basado en la descripción pública (NESdev / investigación de Krikzz citada en Mesen2, solo leída): el contador del IRQ solo cuenta una de
  cada 8 bajadas de A12 (la primera tras reiniciar el preescalador; `$C001` lo reinicia) en lugar de cada subida filtrada. Se usa un filtro de
  3 muestras propio, igual que `a12_filter`. Resto como un MMC3 (puerto `submapper` nuevo; las instancias de los grupos 1 y 2 lo reciben a 0).
- Resultado en la colección (15 ROMs): Crash Dummies de diverge a idéntico, Spider-Man de menor a idéntico, Mickey's Safari de diverge a
  menor (1 píxel desde el fotograma 1032), Terminator 2 sigue en menor (6 px en vez de 8).
- El MMC6 (4.1) no se toca: StarTropics I y II salen idénticos con la detección por `$8000` D5.

### Trampa del banco de pruebas (importante)
Cada carpeta `tools/n8sim/homes/wN` lleva **su propia copia de `MesenCore.so`**, que el ejecutable `Mesen` extrajo la primera vez de sus recursos
(la versión vieja, sin el reg 141). Copiar el núcleo nuevo a `run/` no basta: hay que copiarlo también a cada `homes/wN` con `cp -p` (para conservar la
fecha `2026-11-26 22:43:08` que `Mesen` compara). Con el núcleo viejo el submapper no llega a la FPGA y los difftest «después» salen idénticos a los de antes
sin que el RTL esté mal (las primeras pasadas de esta fase salieron así). Comprobación: `cmp homes/w0/MesenCore.so run/MesenCore.so`.

### Ocupación y RBF (2026-12-09)
| RBF | Antes | Después | Uso | Holgura `clk` |
|---|---|---|---|---|
| 100 (VRC2/4, 185 y MMC3 con MC-ACC) | 3042 LE | **3105 LE** | 67 % | +8,5 ns |
| 101 (78) | 2544 LE | **2546 LE** | 55 % | +4,5 ns |

Los dos quedan por debajo del 85 % (3917 LE) y con 88 de 89 pines. `mapper_mmc3b` y `mapper_mmc3c` solo reciben `submapper` a 0 (sin cambio de
lógica), así que sus RBF (102 y el que lleve el 3c) no se recompilaron. MAPROUT no cambia. Banco de pruebas: `hdl/sim/tb_nes20_sub.v`.
