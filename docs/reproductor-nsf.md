# Reproductor NSF

Abrir un archivo `.nsf` o `.nsfe` desde el menú lo reproduce en la consola, con los chips de sonido de expansión que declare
(VRC6, MMC5, Namco 163 y Sunsoft 5B en el 107.RBF; el VRC7 en el 108.RBF; el FDS en el 109.RBF; el VRC7 o el FDS junto a otros chips en el 124.RBF, que lleva los seis) y una pantalla con el título, el autor, el reloj, una barra de volumen por canal,
avance automático y pausa. Probado en una Famicom con el cartucho (salida de audio del cartucho) y en el emulador
EmuDrive N8, que reproduce el 107.RBF registro a registro.

Controles en la pantalla del reproductor: ◀ ▶ pista anterior o siguiente, ▲ ▼ minutos del avance automático (1-9 o
«no»), B pausa, A la pista desde el principio, RESET vuelve al menú.

## Piezas

| Pieza | Archivo | Qué hace |
|---|---|---|
| 107.RBF | `hdl/rtl/mapper_nsf.v`, `snd_n163.v`, `nsf_niveles.v` | mapper 31 con los chips de sonido, RAM del reproductor y niveles de canal |
| 108.RBF | `hdl/rtl/mapper_nsf_vrc7.v` (`mapper_nsf.v` con `VRC7 = 1`), `vrc7_fm.v` | lo mismo con el VRC7 en lugar de los otros cuatro chips |
| 109.RBF | `hdl/rtl/mapper_nsf_fds.v` (`mapper_nsf.v` con `FDS = 1`), `snd_fds.v` | lo mismo con el FDS, RAM en `$6000-$DFFF` y bancos en `$5FF6/$5FF7` |
| 124.RBF | `hdl/rtl/mapper_nsf_multi.v` (`mapper_nsf.v` con `MULTI = 1`) | los seis chips a la vez, con la memoria del 107 (`vrc7_fm_m.v`, `snd_fds_m.v`, `ram_sdp.v`) |
| Reproductor | `os/nsf/nsfplay.s` (+ `gen_pantalla.py`) | el programa que corre en la consola mientras suena el NSF |
| Lanzador | `os/src/nsf.s` (ROM del OS) y `os/src/nsf_ovl.s` (en `NSFPLAY.BIN`) | reconoce el NSF, elige el 107.RBF, el 108.RBF o el 109.RBF y lo carga todo |
| Pruebas | `hdl/sim/tb_nsf.v`, `tb_nsf_vrc7.v`, `tb_nsf_fds.v`, `tb_nsf_multi.v`, `tb_nsf_niveles.v` | en `make sim` |

En la SD: `EDFC/MAPS/107.RBF`, `EDFC/MAPS/108.RBF`, `EDFC/MAPS/109.RBF` y `EDFC/NSFPLAY.BIN`. Ninguno de los tres
entra en `MAPROUT.BIN` (`gen_maprout.py`, `SOLO_OS`): los juegos del mapper 31 siguen en el 102.RBF; el 107, el 108 y el
109 solo los carga el OS al abrir un `.nsf` (y el 124): el 109 si
declara solo el FDS, el 108 si declara solo el VRC7, el 124 si declara uno de esos dos junto a otro chip, el 107 en los demás casos.

## Cómo se lanza

El NSF va como un juego del mapper 31 (bancos de 4 KiB en `$5FF8-$5FFF`, como pide el formato), con 512 KiB de PRG,
CHR-RAM y sin partida. En la SRAM PRG:

| Dónde | Qué |
|---|---|
| `0x00000 + (carga & $FFF)` | los datos del NSF (lo que sigue a la cabecera), hasta `0x7E000` (504 KiB; con el FDS, ver abajo) |
| `0x7E100-0x7EFFF` (banco 126) | la fuente del reproductor: la pone en `$E000` al arrancar para subirla a la PPU (`$E000-$E0FF`: `ayuda`, con el FDS) |
| `0x7F000-0x7FFFF` (banco 127) | el reproductor (4 KiB); el mapper lo pone en `$F000` al encender |
| `0x7FE80` | la cabecera del NSF (128 bytes) |
| `0x7FF00` | los chips que suenan (bits de la cabecera, `$7B`) |

Los NSF con bancos usan los bancos de la cabecera; los que no, la ventana de la carga en el banco 0 y las siguientes
seguidas. Los chips que suenan van al registro 134 (`cfg`) del FPGA: bit 2 VRC6, bit 4 MMC5, bit 5 N163 y bit 6 5B.
El volumen del sonido de expansión (registro 137) es el de Opciones para el primero de VRC6, 5B, N163 y MMC5; sin chips,
el calibrado. Con el 108.RBF el VRC7 está siempre encendido (registro 134 sin bits de chips) y el volumen es el del VRC7;
con el 109.RBF, lo mismo con el FDS. `nsf_prep` deja el RBF en `l_nsf` (107, 108 o 109, distinto de 0 = NSF) y
`lanzar.s` lo copia a `l_rbf`.

El lanzador también deja en la copia de la cabecera (bytes que el reproductor no usa): `$7C` = la ventana más baja en
la que PLAY puede tener la pantalla en vivo (`$80`, o `$60` con el FDS) y `$7D` = los bancos del FDS que se reponen en
cada pista (0 sin el FDS); con el FDS, además, `$6E/$6F` = los bancos de `$6000/$7000` (los `$76/$77` de la cabecera,
como manda el formato; 0 sin el FDS) y, si el NSF no tiene bancos y carga por encima de `$6FFF`, la carga pasa a `$60xx`
(ver el 109.RBF).

### El lanzador no cabe en la ROM del OS

La ROM del OS de la 1.1.1 tenía unos 40 bytes libres. En la ROM solo va `nsf.s`: reconocer la firma `NESM` (también
para la fila de información del menú, que enseña el título) y leer el resto del lanzador. Ese resto (`nsf_ovl.s`,
segmento `NSFOVL`) se enlaza con el OS para correr en `$D580`, pero ld65 lo deja en `build/NSFOVL.BIN` (2 KiB) y el
Makefile lo pone **al principio de `EDFC/NSFPLAY.BIN`**, delante del reproductor en los siete idiomas del menú:

```
NSFPLAY.BIN (59392 bytes) = NSFOVL.BIN (4 sectores: el lanzador)
                          + nsf_XX/banco.bin de en, es, pt, de, fr, pl y ru (16 sectores cada uno: los bancos 126,
                            la fuente, y 127, el reproductor)
```

El lanzador copia el banco del idioma que muestra el menú (`idioma_cargado`: 0 inglés, 1 español, 2 portugués, 3 alemán, 4 francés, 5 polaco, 6 ruso; si
está a medio copiar, el inglés). `gen_pantalla.py SALIDA idioma` genera los textos de cada banco (tabla `TXT`); el
código es el mismo en los siete y cada banco lleva la fuente de su idioma. Para que quepan: los tiles de más van en `$A0-$FF` y `$10-$1F` (las repeticiones de
los textos, `$02-$0F`), la banda de la fila 2 la dibuja el código y la fuente del banco llega hasta `$7A` (`` ` { | } ~ ``
salen como espacio en el título, el autor y los derechos).

Aspecto: fondo gris claro, textos negros, letreros en rojo oscuro, recuadros de «Auto» y de la ayuda en blanco, banda
de la fila 2 con rayas rojo oscuro y la del centro blanca, barras azul oscuro (la fila de arriba en rojo cuando el
canal está al máximo: los tiles `LLENO + 4` y `LLENOD + 4`) y botones rellenos de azul oscuro con las esquinas
redondeadas y el icono en blanco. `gen_pantalla.py` arma cada tile con un estilo (color de cada plano: `modo0` y
`modo1` en `nsfplay.s`); la banda usa dos dibujos seguidos, uno por plano, porque lleva tres colores.

`nsf_prep` y `nsf_carga` leen esos 4 sectores a la zona de trabajo (`$D580`, la del índice del orden alfabético) y
saltan a ellos. Si el lanzamiento falla, `principal.s` vuelve a recorrer la carpeta (lo hace tras cualquier fallo) y
el índice se rehace. Como `NSFOVL.BIN` sale del mismo enlace que `OS.BIN`, cada OS va con su `NSFPLAY.BIN`.

Además, la macro `copia32` de `fat.s` pasa a ser un bucle (conserva X y el acarreo, como antes; cambia A y los flags N
y Z, que ninguno de sus 50 usos lee después): unos 320 bytes menos de ROM, con lo que cabe todo y quedan unos 70 libres.

## El 107.RBF

`mapper_nsf.v` es el mapper 31 (bancos con la decodificación exacta de `$5FF8-$5FFF`, PRG-RAM de 8 KiB en `$6000`,
CHR-RAM) más los chips que declare el NSF; un chip no declarado no ve ninguna escritura (así el `$F800` del N163 no le
llega al 5B). Mezcla: cada chip con la ganancia base de su juego, sumados y recortados a 0-1023. Para el reproductor:

| Dirección | Qué |
|---|---|
| `$5400-$57FF` | 1 KiB de RAM propia (página `0x2400` de la PRG-RAM): el núcleo del reproductor vive ahí (`$5400-$553F`) y su página de sprites (`$5700-$57FF`), así el NSF tiene para él toda la RAM de la consola, como manda el formato (en la RAM de la consola, el driver de Konami de *Akumajou Densetsu* lo pisaba) |
| `$5800-$5802` | (lectura) canales de los chips encendidos y con volumen |
| `$5804` | (escritura) D0 = 1: silencio de la pausa. La salida de los chips de expansión se queda en su nivel de reposo sin tocar su estado (el `$4015` solo calla la consola), así que al quitar la pausa la música sigue donde estaba. Va en los cuatro RBF (107, 108, 109 y 124); se quita al cambiar de pista y con el reset |
| `$5810-$5814` | (lectura) nivel 0-3 de la consola: pulso 1, pulso 2, triángulo, ruido, DMC |
| `$5820-$5828` | VRC6 (pulso 1, pulso 2, sierra), MMC5 (pulsos y PCM), 5B (A, B, C) |
| `$5830-$5837` | N163, canales 0-7 |

Nivel: 0 si el volumen es 0; 1 hasta 5; 2 hasta 10; 3 hasta 15. El sonido de la consola no se puede leer, pero el
cartucho ve todas las escrituras de la CPU: `nsf_niveles.v` lleva una copia de lo que decide el volumen de cada canal
(envolvente, contador de duración, contador lineal del triángulo, bytes que le quedan al DMC, con el secuenciador de
240 Hz). Es un medidor de volumen, no de la onda.

Compilado con Quartus II 13.0sp1: 2 545 elementos lógicos (55 % del EP2C5), tiempos con margen en todos los relojes.

## El 108.RBF (VRC7)

El VRC7 (`vrc7_fm.v`, el mismo motor FM del mapper 85, en el 106.RBF) no cabe junto a los cuatro chips del 107 en el
EP2C5, así que va en su propio RBF: `mapper_nsf.v` con el parámetro `VRC7 = 1` (envuelto en `mapper_nsf_vrc7.v`, para
el `N8_MAPPER_DS` de `n8_top.v`). Bancos, RAM del reproductor y niveles de la consola son los mismos; VRC6, MMC5, N163 y
5B no existen. El VRC7 escucha en `$9010` (índice) y `$9030` (dato), con el mismo paso de dominio y divisor de muestra
que `mapper_vrc7.v`, y su salida (512 + muestra / 16) va al top con la ganancia del VRC7 (`snd_chip` 5), así que suena
como en Lagrange Point.

| Dirección | Qué |
|---|---|
| `$5803` | (lectura) canales FM 0-5 que suenan: bit k = tecla pulsada y volumen distinto de 15 |
| `$5838-$583D` | (lectura) nivel 0-3 de los canales FM 0-5: 0 sin tecla; si no, 15 menos el volumen (`$30-$35`, D3-D0) con la escala de los otros chips |

Como el resto, es un medidor de registros: al soltar la tecla la barra baja aunque la nota siga sonando en su caída. El
reproductor suelta las 6 teclas al empezar cada pista (como pone a cero los otros chips) y enseña las barras F1-F6.

Para que quepa en los 4 KiB del banco en todos los idiomas, la tabla de barras va por grupos (bit del chip, registro y
letras del primero, cuántos) y la consola es un grupo más (bit `$80`), en lugar de una entrada por canal y un bucle
aparte: las mismas barras que antes con todas las combinaciones de chips (comprobado con un 6502 simulado).

Compilado con Quartus II 13.0sp1 (2026-12-10): 3 566 elementos lógicos (77 % del EP2C5), 1 873 registros, 5 632 bits
de M4K y 6 multiplicadores de 9 bits; holgura de setup de clk de 1,447 ns en el modelo lento (el 106.RBF, con el mismo
VRC7, 0,50 ns) y positiva en todos los relojes y modelos. El `.rbf` mide 77 654 bytes (76 KiB con el relleno a 512).

## El 109.RBF (FDS)

Los NSF del FDS necesitan RAM en `$6000-$DFFF` (el formato: el disco se carga en la RAM del FDS) y dos bancos más,
`$5FF6/$5FF7`, para `$6000/$7000`. `mapper_nsf.v` con el parámetro `FDS = 1` (envuelto en `mapper_nsf_fds.v`):

- `$6000-$FFFF` es la SRAM PRG, en bancos de 4 KiB elegidos en `$5FF6-$5FFF`; se escribe en `$6000-$DFFF` (`n8_top.v`
  deja escribir la SRAM PRG en el 109, como en el 254). La PRG-RAM no se usa en `$6000-$7FFF`.
- El chip del FDS es `snd_fds.v`, el del 254.RBF, siempre encendido (sin `$4023`), en `$4040-$408A`; su salida va al
  top con la ganancia del FDS (`snd_chip` 1), así que suena como en los discos. Sus lecturas (`$4040-$407F`, `$4090`,
  `$4092`) no llegan a la CPU en el N8 de NES (como en el 254).
- `$583E` (lectura): el nivel 0-3 del canal, con la ganancia de la envolvente de volumen (0-32, en la escala de los
  otros chips; 0 con la onda parada). El reproductor lo enseña como la barra «FD».
- VRC6, VRC7, MMC5, N163 y 5B no existen; la RAM del reproductor (`$5400`) y los niveles de la consola, como en el 107.

Como el NSF se escribe a sí mismo, cada pista tiene que empezar con el NSF limpio. El lanzador copia los datos dos
veces, en `0x00000` y en `0x40000` (la copia limpia), con ceros delante y detrás hasta N bancos de 4 KiB (N = fin de
los datos / 4 KiB + 1, al menos 10: las diez ventanas de `$6000-$FFFF`), y deja en el banco 126 (`0x7E000`) una
rutina (`ayuda`, en `nsf_ovl.s`, unos 40 bytes) que el reproductor llama en `$E000` al empezar cada pista: copia los
bancos 0 a N-1 desde la copia limpia (banco + 64), unos 65 000 ciclos por banco (con 10 bancos, un tercio de segundo).
Por eso los datos del FDS llegan hasta `0x3D000` (244 KiB; los discos tienen 64 KiB por cara).

Sin bancos, el lanzador pone los datos desde `0x00000 + (carga - $6000)` y cambia la carga de la copia de la
cabecera a `$60xx`: las ventanas de `$6000` a `$F000` son los bancos 0 a 9, y lo que queda delante de la carga es RAM
a cero. Con bancos, como en el 107 (`0x00000 + (carga & $FFF)`) y los bancos de la cabecera, más `$76/$77` para
`$6000/$7000`.

El reproductor pone los 10 bancos (`$5FF6-$5FFF`; en el 107 y el 108 los dos primeros no los mira nadie) y acepta la
ventana de PLAY desde `$6000` para la pantalla en vivo (el banco del reproductor entra en `$5FF6` o `$5FF7` como en
las demás). Para que el banco siga cabiendo en todos los idiomas, el arranque ya no pone a cero el sonido de la consola
(lo hace el principio de cada pista).

## El 124.RBF (los seis chips)

`mapper_nsf.v` con `MULTI = 1` (`mapper_nsf_multi.v`): VRC6, VRC7, FDS, MMC5, N163 y 5B a la vez, para los NSF que
declaran el VRC7 o el FDS junto a otro chip. La memoria es la del 107:

- `$8000-$FFFF` es de solo lectura. El formato pide RAM en `$6000-$DFFF` con el FDS, pero el VRC6 tiene sus registros en
  `$9000-$B002`: con los dos a la vez cada nota escribiría en la canción. Por lo mismo no hay copia limpia ni
  `$5FF6/$5FF7`, y el NSF puede medir lo mismo que en el 107.
- Cada chip mira solo sus direcciones exactas (`$9000-$9003` el VRC6, `$9010/$9030` el VRC7, `$C000/$E000` el 5B, `$F800`
  y `$4800` el N163) y solo si el NSF lo declara.
- El VRC7 (`vrc7_fm_m.v`) y el FDS (`snd_fds_m.v`) guardan su estado en bloques M4K en vez de registros. Suenan igual que
  los del 108 y el 109: `tb_vrc7_m`, muestra a muestra; `tb_fds_m`, ciclo a ciclo.
- Mezcla: cada chip con la ganancia de su juego, sobre un nivel de reposo de 328, con un solo multiplicador que recorre
  los chips en 8 ciclos de clk.
- Barras: hasta 29. Con más de 15, un tile por barra y las dos letras del nombre una debajo de la otra; con más de dos
  chips, sus nombres van en la fila 12 y el nombre de la pista (NSFe) en la 10.

`tools/ftm2nsf` convierte los `.ftm` en `.nsf`.

Compilado con Quartus II 13.0sp1 (2026-12-28): 4 399 elementos lógicos (95 % del EP2C5), 2 100 registros, 14 616 bits
de M4K y 11 multiplicadores de 9 bits; holgura de setup de clk de 2,798 ns en el modelo lento y positiva en todos los
relojes. Probado en una consola clónica (NES) y en una Famicom.

## NSFe

El lanzador (`nsfe`, en `nsf_ovl.s`) recorre los trozos del archivo y arma con ellos una cabecera NSF: `INFO`, `BANK`,
`RATE`, `auth` y `DATA`. `time` (la duración de cada pista) y `tlbl` (los nombres) van al banco 125 (`0x7D000`: 1 KiB de
duraciones y 3 KiB de nombres); por eso los datos de un NSFe llegan hasta `0x7D000`. El byte de versión de la cabecera
(`$05`) a 0 le dice al reproductor que ese banco existe. Con la duración, el avance automático es el de cada pista. Los
trozos que no conoce se saltan (`plst`, `fade` y `text` no se usan).

## El reproductor

Banco de 4 KiB en `$F000`. Mientras suena, `$8000-$FFFF` es del NSF: el núcleo (en `$5400`) pone los bancos, llama a
INIT y a PLAY al ritmo de la cabecera (el fotograma se mide con el *sprite 0 hit*, o con el vblank), lleva el reloj,
lee el mando y hace la pausa. La pantalla en vivo: tras PLAY, en el vblank, el núcleo pone un momento el banco del reproductor en la
ventana de PLAY (comprueba antes, fuera del vblank, con una suma que sigue el banco de INIT), llama a `vivo` (código
que no depende de dónde está) y vuelve a poner el del NSF. `vivo` va en ciclos de 4 fotogramas: en uno el reloj, el
botón y el avance y en cada uno de los otros tres una fila de barras (y, ya fuera del vblank, prepara la siguiente), así que
cada vblank escribe como mucho unos 32 bytes. Si PLAY acaba ya dentro del vblank (un fotograma pesado), no se sabe
cuánto queda de él: ese fotograma no toca la pantalla (el reloj no se atrasa). Escribir fuera del vblank, con la PPU
dibujando, deja artefactos en la pantalla y en la CHR-RAM (la fuente), que se acumulan: pasaba con las tres filas de
barras a la vez, que casi llenaban el vblank (*Gimmick!* al cambiar de pista), y con un PLAY de unos 26 700 ciclos
(un NSF del N163 hacia el segundo 38). En EmuDrive, la última escritura queda ahora en la línea 250 (el vblank acaba
en la 261). En el fotograma del reloj, antes, `vivo` rehace la OAM con una DMA desde `$5700` (la página de
sprites del reproductor: el sprite 0 y los demás escondidos), porque hay NSF cuyo código escribe en la OAM y dejaban
sprites basura en la pantalla (issue #17).

`vivo` tiene que acabar antes de la línea del sprite 0 del fotograma siguiente (unos 4 200 ciclos desde que empieza el
vblank): si acaba después, el núcleo espera al otro sprite 0 y se pierde un fotograma entero. Antes, el fotograma del
texto preparaba además las tres filas de barras: con 13 barras (la consola y un N163 de 8 canales, *Strange Memories
of Death* de *Gimmick!* en un arreglo para el N163) tardaba unos 4 300 ciclos, y el cálculo de la barra del avance
(una vuelta por tramo lleno y otra por minuto) lo alargaba con el tiempo: hacia el minuto y medio se perdía uno de
cada cinco o seis fotogramas (0,82 llamadas a PLAY por fotograma en EmuDrive) y la música y el reloj iban más lentos.
Ahora cada fotograma de barras prepara una fila (tras la fila 3, con los niveles de ese fotograma, la 1; tras la 1,
la 2; tras la 2, la 3; `empezar` prepara las tres) y el fotograma más largo queda en unos 1 770 ciclos: con ese NSF,
1,00 llamadas por fotograma durante 200 s y `vivo` acaba siempre dentro del vblank (línea 256).

### Velocidad de PLAY

La cabecera dice cuántos µs pasan entre dos llamadas a PLAY (`$6E/$6F`, NTSC). Casi todos los NSF piden 16666 o
16639 (60 Hz), pero no todos: *Hopeless Romantic* (Fearofdark) pide 4464 µs (224 Hz) y, con una llamada por
fotograma, sonaba a una cuarta parte de su tempo. El lanzador (`nsf_ovl.s`) deja la velocidad en `$7E/$7F` de la
copia de la cabecera (`$6E/$6F` los usa para los bancos del FDS), en unidades de 2 µs para que quepa en 16 bits con
signo, y pone 8320 (un fotograma, 16640 µs) si vale 0 o está a ±1,5 % de 60 Hz (16417-16917 µs), así que esos NSF
siguen con exactamente una llamada por fotograma. El núcleo lleva en `n_resto` lo que falta para la siguiente
llamada: cada fotograma resta 8320 y, mientras quede por debajo de 0, llama a PLAY y suma la velocidad. Con 4464 µs
salen 3 o 4 llamadas por fotograma (3,73 de media) seguidas, desde la línea 16; con velocidades más lentas que 60 Hz
se salta algún fotograma (30 Hz: uno sí y otro no). El reloj de la pantalla cuenta fotogramas, no llamadas. Si en un
fotograma las llamadas no acaban antes del vblank, ese fotograma no toca la pantalla, como antes; si no acaban antes
del fotograma siguiente (un PLAY muy pesado, como el del N163 de 8 canales en algún momento), se pierde ese fotograma
y la música va un poco más lenta ahí (en EmuDrive, *Hopeless Romantic* da 3,725 llamadas por fotograma de media en
65 s, un 0,1 % por debajo).

Mientras el banco del reproductor ocupa la ventana de PLAY, las interrupciones están cerradas: hay NSF que usan la IRQ del
DMC para sus voces y su vector está en `$FFFE`, dentro de esa ventana.

## Limitaciones

- FDS junto a otro chip: el NSF no puede escribir en `$8000-$DFFF` (ver el 124.RBF).
- FDS: las lecturas de sus registros no llegan a la CPU en el N8 de NES (los NSF casi nunca las usan).
- NSFe: sin lista de reproducción (`plst`) ni fundidos (`fade`).

## Pruebas

- `tb_nsf`: bancos, cada chip con su ganancia y solo si está declarado, multiplicador y ExRAM del MMC5, RAM en `$5400`
  y registros de canales.
- `tb_nsf_vrc7`: el 108.RBF. El VRC7 suena igual, muestra a muestra, que el del mapper 85 (`mapper_vrc7.v`) con el
  mismo guion de escrituras (instrumentos, volúmenes, teclas, teclas soltadas sin esperas); los otros chips, el
  multiplicador y la ExRAM no existen; niveles de `$5838-$583D` y `$5803`; bancos y RAM del reproductor.
- `tb_nsf_fds`: el 109.RBF. El FDS suena igual, muestra a muestra, que el del 254.RBF (`mapper_fds.v`) con el mismo
  guion (onda, modulador, envolventes, volumen general, onda parada); bancos de `$5FF6/$5FF7`, `$6000-$DFFF` de
  escritura y `$E000-$FFFF` de solo lectura, sin PRG-RAM en `$6000`; los otros chips no existen; nivel de `$583E`.
- Lanzador en un 6502 simulado (con la SD simulada): elige 107/108/109, el volumen y `l_cfg` con varias combinaciones
  de chips; con el FDS, los datos y la copia limpia en su sitio, ceros alrededor, la rutina en el banco 126 y los bytes
  de la cabecera; con *Gimmick!* y un NSF del N163, la SRAM como antes. Y, en EmuDrive (que emula el 109), un NSF de
  prueba del FDS (`$6000` y `$8000` sin bancos, y con bancos) que cuenta fotogramas en su propio código: cada INIT lo
  ve limpio, PLAY en `$6xxx` con la pantalla en vivo.
- Velocidad de PLAY: la cuenta del lanzador en un 6502 simulado para las 65 536 velocidades (igual que la de
  referencia salvo 1 y 16416 µs, que dan 8320); el reproductor en EmuDrive con *Hopeless Romantic* (3 o 4 llamadas
  por fotograma, reloj 1:04 a los 65 s) y la misma canción con la velocidad cambiada: 0, 16417, 16639, 16666 y 16917 µs
  dan exactamente una llamada por fotograma; 16400 y 17000, 60,98 y 58,82 Hz; 33333, una de cada dos; 8333, dos.
- `tb_nsf_multi`: el 124.RBF. Cada chip suena como en su RBF, y varios a la vez, como la suma; la memoria no se escribe en
  `$8000-$FFFF`; barras y pausa. `tb_vrc7_m` y `tb_fds_m`: los dos motores en RAM contra los originales.
- 124 en EmuDrive, con el OS real: dos canciones que declaran cinco y seis chips.
- NSFe: `probar_os.py` (trozos, nombres, duraciones) y EmuDrive con una de 17 pistas.
- `tools/nsf-prueba-chips`: un la en cada uno de los seis chips, por turno, sueltos y a la vez (`.nsfe` y `.nsf`), para
  oír el 124.RBF en la consola; en la simulación del 124 los seis dan entre 440 y 441 Hz.
- NSFe, el 124.RBF y el arreglo de la pausa, en una consola clónica (NES) y en una Famicom, con la compilación del fork de SCano92: bien.
- En una NES, con la compilación 1.3.0.123 (29-12-2026): `chips.nsfe` da la misma nota en los seis chips y a la vez; 83
  pulsaciones de pausa sin perder ninguna y en silencio; dos NSF de una pista con cinco y con seis chips (este, de 452 KiB:
  unos 14 s de carga, con la pantalla en negro), un NSFe de 25 pistas con sus nombres y duraciones, y los de siempre (VRC6,
  VRC7, FDS, 5B, N163 y sin chips): bien.
- `tb_nsf_niveles`: los 22 niveles de `$5810-$5837` en 400 muestras de una secuencia de escrituras (envolventes,
  duración, triángulo, DMC con y sin bucle, chips) contra un modelo de referencia independiente (el de EmuDrive N8).
- En la consola y en EmuDrive: *Akumajou Densetsu* (VRC6), *Gimmick!* (5B), *Super Mario Bros. 3*, `db_mmc5`,
  `db_n163` y `db_vrc7` de nes-audio-tests; un NSF de FDS (rechazado) y sin `NSFPLAY.BIN` (mensaje); después, otro
  NSF y un juego con partida se lanzan bien.
