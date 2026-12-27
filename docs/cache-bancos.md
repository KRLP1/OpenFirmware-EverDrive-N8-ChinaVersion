> Desde la 1.3.0.63 solo existe el 117.RBF: donde aquí dice 112.RBF es la versión anterior de esta caché, ya retirada.

# 112.RBF: MMC5 con caché de bancos

Para ROM MMC5 (mapper 5) de más de 512 KiB de PRG o de CHR, hasta 1 MiB + 1 MiB (p. ej. el hack
*Zelda: Legend of Link*). La SRAM del N8 tiene 512 KiB de PRG y 512 KiB de CHR: hace de caché de
páginas de la ROM, que el OS carga desde la SD cuando el juego pide una que no está.

## Cómo va

- Páginas: PRG de 16 KiB (32 huecos en la SRAM PRG), CHR de 8 KiB (64 huecos en la SRAM CHR).
- Tabla en una M4K de 256 × 8: índices 0-63 = páginas PRG, 128-255 = páginas CHR; bit 7 = cargada,
  bits bajos = hueco.
- Cada registro de banco del MMC5 ($5114-$5117, $5120-$512B) lleva su valor físico, traducido por la
  tabla (búsqueda prioritaria del registro recién escrito, ~120 ns, más un barrido continuo de los 16).
- Un registro *en uso* (según los modos PRG/CHR y el sprite 8×16) cuya página no está levanta
  `c_miss`; la siguiente lectura de ROM (salvo los vectores $FFFA-$FFFF) hace la vuelta al OS como el
  110/111: `JMP ($FFFC)`, se guarda la RAM en el banco 9 y el OS carga la página.
- Ventana del OS: $5FF9 = página pedida (bit 7 = CHR), $5FFA = último PPUCTRL del juego, $5FFB = último PPUMASK,
  $5FFD/$5FFE = PC, $5FE0-$5FEB = bits de uso (4 bytes PRG, 8 CHR).
- Registros del OS: 145 = índice de la tabla, 146 = valor (escribe y avanza), 147 = borra los bits de uso.
- En modo OS los registros del MMC5 quedan congelados.
- Con sprites de 8x8, como el MMC5 real, se usa el último juego de registros CHR escrito (A o B), y la caché mira
  ese juego (Super Street Fighter 3 cambia el B a mitad de pantalla). El 103.RBF sigue usando siempre A.

## El OS (os/src/mj_ovl.s)

- Carga inicial: los primeros 512 KiB de CHR (huecos 0-63) y las páginas PRG 0-30 más la última (63)
  en el hueco 31. Una ROM que cabe entera se refleja con máscara.
- Página que falta: víctima por reloj sobre los bits de uso, se saca de la tabla, se carga la nueva,
  se actualiza la tabla, se borran los bits de uso y el juego sigue con su RAM, sus registros y su
  PPUCTRL (el stub, ST_LEN + 4 bytes por debajo de S; espera al comienzo del VBlank para que una carga dentro de la NMI no reciba otra NMI encima).

## Límites

- Cada carga es una pausa de ~0,5 s con la pantalla en negro; al volver, el OS repone el PPUCTRL y el PPUMASK del juego.
- No hay PRG modo 0 (32 KiB) en el 112 ni split de CHR por la caché.

## ExRAM en modo 1 (atributos extendidos)

Con `$5104 = 1` cada tile del fondo elige su banco de 4 KiB de CHR: los bits 5-0 de su byte de la ExRAM y los bits 1-0
de `$5130` (hasta 1 MiB). Mega Man 7 (hack, 1 MiB + 1 MiB) dibuja así casi todo el fondo, y la mayoría de sus páginas
están en la mitad alta de la CHR. Hasta ahora esa ruta iba directa a la SRAM (`{$5130 bit 0, ExRAM, A11-A10}`), sin
pasar por la tabla: el fondo salía con trozos cualquiera de la caché.

En el 112 y el 117 (`mapper_mmc5.v`, bloque `cache`):

- Una copia de la tabla (`tabla_e`, otro M4K con las mismas escrituras) busca sin parar la página de 8 KiB del tile de
  ahora: índice `{1, $5130[1:0], ExRAM[5:1]}` (128-255, como los registros de CHR). La ExRAM ya da el byte del tile
  desde la lectura de su nombre, así que la búsqueda está lista mucho antes de las lecturas del patrón.
- El patrón se lee de `{hueco, ExRAM[0], A11-A10}`: el hueco de la tabla y la mitad de la página.
- Si la página no está (`e_falta`), se apunta como un registro más que falta: `c_miss` y `$5FF9` = la página (el
  registro de banco que falta, si lo hay, va antes). El OS la carga en una parada como cualquier otra; la marca se borra
  cuando el OS escribe esa página en la tabla. Hasta la parada, los tiles de esa página salen con basura.
- Cada lectura de patrón de un tile extendido con su página cargada enciende el bit de uso de su hueco, para que el
  reloj del OS no saque las páginas que solo usa la ExRAM.
- Prueba: `tb_cache5_8k.v` (traducción, A12 de la PPU que no cuenta, página que falta, parada con su número, bits de uso
  y la vuelta ya sin parada).
- Perfil de Mega Man 7 hecho con una medición de EmuDrive de 112 s: 48 páginas de PRG y 21 de CHR; con él, ninguna
  parada en esa parte del juego (el modelo del reloj); sin él, unas 55 la primera vez. Lo que no sale en la medición se
  sigue cargando con paradas.

## 117.RBF: el MMC5 con la PRG en páginas de 8 KiB (1.3.0.43)

Desde la 1.3.0.43 el OS manda los MMC5 de más de 512 KiB al **117.RBF** en lugar del 112 (que sigue en el repositorio).
Es el mismo `mapper_mmc5.v` con `CACHE = 2` (macro `N8_RBF_117`, que además define `N8_RBF_112`):

- **Por qué.** Super Mario Bros. Crossover (1 MiB + 1 MiB, PRG en modo 3) cambia el banco de $A000 decenas de veces por
  cuadro: con cada héroe usa 53-61 bancos de 8 KiB, que en páginas de 16 KiB son 35-41 y no caben en los 32 huecos del 112
  (la caché no paraba de cargar). En páginas de 8 KiB caben en los 64 huecos.
- **Tabla:** índices 0-127 = PRG en páginas de 8 KiB, 128-255 = CHR en páginas de 8 KiB (como el 112); valor = bit 7
  cargada + hueco de 6 bits.
- **Valores físicos por ventana de la CPU** ($8000, $A000, $C000, $E000), no por registro: cada ventana lleva su banco de
  8 KiB según el modo (en las de 16 y 32 KiB, el registro con A13/A14). Valen los cuatro modos PRG, el 0 incluido; las
  cuatro ventanas están siempre en uso (las de RAM no paran).
- **Bits de uso:** $5FE0-$5FE7 los 64 huecos de PRG, $5FE8-$5FEF los 64 de CHR.
- **El OS** (`c5_inicial5`, `c5_cargar` con páginas de 8 KiB, `c5_meter` con `c5_k`): sin perfil, la PRG 0-62 y la última
  (la de $5117 = $FF al encender) en el hueco 63 y la CHR 0-63. Lo que cabe entero (PRG o CHR de 512 KiB o menos) se
  copia de una vez y la tabla lo refleja con máscara; lo que no cabe, hueco a hueco.
- **El perfil** (`EDFC/CACHE/<juego>.sc5` desde la 1.3.0.44; en la 1.3.0.43, `EDFC/SAVE`, que es de las partidas; la
  carpeta se crea si falta; un sector: `N8C5`, prg16, chr8 y en +16 la página de cada hueco): al lanzar, el
  OS lo busca o lo crea (con el nombre de la partida y la extensión `.sc5`; los datos de la partida del juego se guardan
  y se reponen) y apunta su sector en el banco 8 ($6278: $C5 + el sector). Cada página que falta reescribe el perfil con
  lo que hay en la caché. La siguiente vez la caché empieza con eso (la última página siempre en el hueco 63, para los
  vectores): sin las paradas del principio. Si la tarjeta no deja crearlo, se juega igual, sin perfil.
- **Perfil inicial (1.3.0.44).** `tools/multijuego/bancos_a_sc5.py MEDICION.bancos.gz SALIDA.sc5 --buscar` hace el perfil
  a partir de una medición de bancos de EmuDrive: en los 63 huecos, las páginas de PRG en el orden en que el juego las usa
  por primera vez, mejoradas con cambios de una en una contra un modelo del reloj de `c5_meter`; en la CHR, las páginas
  usadas. Se copia a la SD como `EDFC/CACHE/<nombre de la ROM sin la extensión>.sc5`. Con la medición del Crossover
  (4,9 min, 80 páginas de PRG): 26 cargas de PRG en el modelo, frente a 84 sin perfil. El OS lo sigue reescribiendo con
  lo que haya en la caché en cada carga.
- **El sonido en las paradas (1.3.0.44).** Hasta la 1.3.0.43 cada parada entraba por el arranque del OS, que callaba la
  APU ($4015 = 0, $4010 = 0, $4017 = $40), y el trozo de la pila escribía $FF en $4017 al volver: los juegos que encienden
  los canales una sola vez (el Crossover, Zelda LoL) se quedaban mudos tras la primera carga. Ahora, si la FPGA tiene algo
  pendiente ($5FF8 = $4D: paradas de los 110-117), `arranque.s` solo escribe $4015 = $0F (para el DMC, cuya DMA repite
  lecturas de la CPU mientras el OS lee la SD; los otros cuatro canales siguen encendidos) y el trozo de la pila ya no
  toca $4017 (BIT $0000; el 228 sigue con su escritura de banco). Durante la pantalla negra de la carga puede seguir
  sonando la última nota.
- **Grupos y páginas fijas (1.3.0.45), para los juegos de peleas.** En Mortal Kombat 4 (hack, 1 MiB + 1 MiB) una pelea
  usa como mucho 22 páginas de PRG y 22 de CHR (un tercio de la caché): las paradas no salen por falta de sitio sino porque
  las páginas de cada luchador, golpe o escenario se cargaban de una en una la primera vez (13 paradas en los dos primeros
  segundos del primer combate y otras sueltas con cada golpe especial nuevo). El perfil lleva ahora en +144 un byte por
  página (0-127 PRG, 128-255 CHR, el mismo código que $5FF9): bits 6-0 = grupo (0 = ninguno), bit 7 = fija.
  - En cada parada `c5_gleer` lee el perfil a `sector` (si no es de esta ROM, ceros: sin grupos) y deja en `c5_g` el
    grupo de la página que falta. `c5_grupo` carga en la misma parada las demás páginas de ese grupo que no estén.
  - El reloj de `c5_meter` no saca una página fija ni una del grupo que se está cargando, y marca el bit de uso de lo que
    carga (lo siguiente de la misma parada no lo echa). `c5_meter` mira también si una página de CHR ya está.
  - `c5_perfil_grabar` ya no borra el sector: reescribe la cabecera y los huecos y conserva los grupos.
  - Los grupos los hace `bancos_a_sc5.py` con una o más mediciones de EmuDrive (episodios por cambios del juego de
    páginas, fases de episodios parecidos, grupo = páginas de las mismas fases largas; fijas = las que se usan en el 40 %
    de los fotogramas). Con `--sin-grupos`, el perfil de la 1.3.0.44.
  - Modelo con la medición de MK4 (6 min, 5 rondas contra 2 rivales), con la caché de fábrica: de 57 paradas (21 en las
    peleas) a 11 (2 en las peleas: al empezar el primer combate y al llegar el segundo rival), que tardan más (de
    ~0,35 s fijos más ~0,05 s por página: hasta ~1,5 s). Con el perfil de la medición, ninguna. Un luchador que no sale
    en ninguna medición se sigue cargando página a página: hace falta una medición con cada luchador.
  - Límite físico: la ROM entera no cabe (875 KiB de CHR y 992 KiB de PRG distintos frente a 512 + 512): la primera vez
    que llega un rival que no está en la caché hay una parada (su grupo entero).
- Pruebas: `hdl/sim/tb_cache5_8k.v` y `tools/multijuego/simular_c5.py` (el juego con la caché contra el MMC5 leyendo el
  archivo; la primera vez 51 paradas en 2400 cuadros, la segunda, con el perfil, ninguna; desde la 1.3.0.44 comprueba
  también que en las paradas solo se escribe $4015 = $0F en la APU, y con `--perfil` empieza con un perfil inicial).

## 113.RBF: mapper 63 (Powerful 250-in-1)

- `mapper_bmc63.v`: el latch de dirección del 63 (Mesen2 Bmc63) con la misma tabla, solo PRG: 256 páginas de 16 KiB
  (hasta 4 MiB) en 32 huecos de la SRAM PRG; la CHR es 8 KiB de RAM. El OS (`c63_inicial`) carga al abrir las páginas
  0-31; una página más allá de la ROM es la de `página mod prg16` (192 páginas en el 250-in-1).
- **Lanzador en la RAM.** El menú copia sus gráficos y salta a los juegos desde la RAM ($0300, $0740): elige el banco y
  lee la ROM con lecturas de datos, en las que la parada no puede caer. Si a la escritura de banco que deja la falta le
  sigue un opcode en la RAM, `n8_os_iface.v` apunta esa dirección y la página (`c_rm`) y para después:
  - en el primer opcode de la ROM tras una escritura que no es de la pila, o
  - en una lectura de una ventana sin su página (su dato es basura de todos modos). Esa lectura puede ser un dato: el
    $FC y el $FF solo se sirven si los dos ciclos siguientes son las lecturas del JMP ($FFFC) (dirección + 1, + 2); si
    no, se anula y la CPU sigue (`c_esp`, `c_abort`).

  `$5FFD/$5FFE` = la dirección de la RAM (bit 15 = 0); el OS carga la página y vuelve allí, y el lanzador repite lo que
  hizo, ya con la página buena (un instante de basura en pantalla). El PPUCTRL y el PPUMASK que se reponen son los de
  antes de la falta. Vale para código de la RAM que se puede repetir desde ese punto (los lanzadores de los
  multijuegos); una NMI entre medias perdería su vuelta.

## 115.RBF: mapper 176 (FK23C, Super Mario 160-in-1, hasta 4 MiB)

- `mapper_fk23c_cache.v`: el FK23C de `mapper_fk23c.v` con la caché del 113 (solo PRG, 256 páginas de 16 KiB en 32
  huecos; CHR-RAM de 8-256 KiB en la SRAM CHR) y el lanzador en la RAM del 113. Con submapper 3 (JX9003B) los registros
  se decodifican como en Mesen2/FCEUX: `$5xx5` = bits altos de la PRG (A24-A21), `$5xx6` = de la CHR, `$5xx4` no hace
  nada, `$5xx7` es `$5xx3`, y en el modo 0 los bancos fijos son $FE/$FF de la base. Además (`c_ram5` en
  `n8_os_iface.v`) las escrituras en `$5000-$5FFF` cuentan como escrituras de banco para la parada desde la RAM.
- **Arreglo en memoria del 160-in-1.** Su lanzador de la RAM ($0300, copiado de $E11E) cambia A21 ($5FF5) y R6/R7 y
  luego lee los gráficos con lecturas de datos desde la RAM, sin un opcode de ROM entre medias. El OS (`c176_parche`),
  al cargar la página $7F, comprueba que en $E11E están los 33 bytes de esa rutina y que $E613 está libre ($FF); si es
  así pone la rutina en $E613 y un `JMP $E613` en $E11E (en la SRAM, la ROM de la tarjeta no se toca). Con la rutina en
  la ROM, la parada cae en su primer opcode tras el cambio de banco. La página $FF (banco $1FF, el $E000 con A21 = 1)
  lleva la misma copia. Si los bytes son los suyos, el OS pone el submapper 3 (la cabecera dice 1).
- El OS carga al abrir las páginas 0-30 y la $7F (los bancos del encendido) en el hueco 31.
- **La ventana del juego elegido (1.3.0.41).** Al copiar los gráficos, el lanzador del 160-in-1 pide las páginas de
  CHR de la ROM ($80-$87 en el Mario 3) y el reloj sacaba páginas del propio juego, que luego paraba a cargarlas al
  entrar en cada nivel. En la primera parada desde la rutina de $E613 (`c176_ventana`), el OS lee el descriptor del
  juego en la RAM guardada ($0200: +3 modo, +4 página de 16 KiB; +6 = $FF y +7 = $07) y saca la ventana: modo 1 = 16
  páginas, 2 = 8, 3 = 1, 4 = 2, desde la página & ~(n - 1). Carga las que falten y el reloj (`c5_meter`) ya no saca
  esas páginas hasta el siguiente lanzamiento. La espera queda al elegir el juego.

## 116.RBF: mapper 162 (FS304, Zelda III en UNIF, hasta 4 MiB)

- `mapper_fs304_cache.v`: el FS304 como en Mesen2 (`$5000-$5FFF`, registro = A9-A8; banco de 32 KiB =
  `{r2[1:0], r0[3:2], a16, a15}`, con a16/a15 según r3[2] y r3[0]; al encender, todo a 0 = banco 2) con la caché del
  113 (solo PRG, 256 páginas de 16 KiB en 32 huecos) y su lanzador en la RAM (`c_ram`/`c_ram5`).
- 8 KiB de PRG-RAM con pila (la partida va a EDFC/SAVE), 8 KiB de CHR-RAM. Con `$5000` bit 7 la CHR va en
  automático: A12 de la CHR = A9 de la PPU guardado en cada lectura de la tabla de nombres (no de atributos), en el
  flanco de bajada de /RD. Espejado del archivo (MIRR).
- El OS lo trata como el 63: carga las páginas 0-31 al lanzar (el encendido usa las 4 y 5) y en cada parada una
  página de PRG.
- El Zelda de este mapper viene en UNIF (UNL-FS304): desde la 1.3.0.42 el OS lee el `.unif` (ver multijuego.md).

## Pruebas

- `make sim` (hdl): `tb_cache5` (tabla, fallos PRG/CHR, vectores, registros sin uso, bits de uso, RESET).
- EmuDrive (rama claude/project-thread-439z4v): el OS real con el modelo del 112; Zelda arranca y la
  posición de Link cada 1000 cuadros coincide con la ejecución directa.
- `tools/multijuego/simular_mj.py` y `simular_cb.py` (110/111): 0 fallos con el OS nuevo.
- `tb_cache63` (113): bancos del 63, falta, bus abierto, bits de uso, RESET y el lanzador en la RAM (datos que no
  paran, parada tras una escritura y JMP ($FFFC) a una página que falta). EmuDrive: el menú del 250-in-1 y siete juegos
  lanzados desde él con el OS real.
- `tb_cache176` (115): mapeo del encendido, parada al cambiar A21, registros del submapper 3, lanzador en la RAM con
  escrituras en $5FFx, modo 1 y bancos altos, RESET y el submapper 0.
- `tb_cache162` (116): encendido en el banco 2, PRG-RAM, paradas al cambiar de banco, registros quietos en el modo OS,
  una secuencia como la del Zelda, CHR automática, espejado y RESET. `tools/unif/simular_z162.py`: el OS real con el
  modelo del 116 frente al juego sin caché, 6500 cuadros con el mando del guion, y la partida guardada y recuperada.
- `tb_onebus` (118): el vector del encendido sin nada cargado, un lanzador en la RAM con los registros de $4100 y $2010, los
  registros del MMC3, la falta de dentro de un juego, la NMI con su página fuera, bits de uso, IRQ, espejado y RESET.

Desde la 1.3.0.74 cambian el hueco vacío de CHR, el tope de lo que se aprende y las paradas tras un salto desde la RAM: ver «La caché del 117» en `docs/multijuego.md`.
