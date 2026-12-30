# Multijuego: ROMs de más de 512 KiB de PRG (Action 52)

> Números de ahora: Action 52 (228) va en el **112.RBF** (hasta la 1.3.0.62, el 110) y el MMC5 grande en el **117.RBF** (antes, el
> 112). Los apartados de abajo guardan los números de cuando se escribieron. Los save states de estos RBF:
> [save-states-diseno.md](save-states-diseno.md), «ROM grandes».

La SRAM PRG del N8 clon mide 512 KiB (la FPGA solo maneja A10-A18). Action 52 (mapper 228) trae 1,5 MiB de PRG en tres
chips de 512 KiB y 512 KiB de CHR. El 110.RBF y el OS la juegan **por trozos**: en la SRAM PRG está un trozo (un chip);
cuando el juego lee de otro, la FPGA devuelve el control al OS, que carga ese trozo desde la SD y sigue el juego donde
iba. La CHR (512 KiB) cabe entera y se carga una vez.

## Cómo va

1. **Abrir la ROM.** `leer_cabecera` acepta PRG de más de 512 KiB solo con el mapper 228 (8 bits, sin «trainer»):
   `l_grande` = 1. `lanzar` usa el **110.RBF** (no está en MAPROUT: el 228 normal sigue en el 101) y, en lugar de la
   copia normal, `mj_inicial` (overlay, `os/src/mj_ovl.s`) guarda en ESTADO el primer clúster y los tamaños, copia la CHR
   y el trozo 0, y escribe el **reg 144** = 0. El reg 132 queda en 31 (512 KiB).
2. **En el juego.** El mapper da en `prg_hi` el trozo de cada lectura de `$8000-$FFFF` (228: el chip, con el 3 = 2).
   Si no es el del reg 144, esa lectura y las dos siguientes las contesta la FPGA con `JMP ($FFFC)` (`$6C $FC $FF`),
   como la vuelta suave de la prueba F0, y se pasa al modo OS con lo pendiente anotado: el trozo pedido, la última
   escritura en `$8000-$FFFF` (la que eligió el banco) y la dirección de esa lectura (por donde seguía el juego).
3. **En el OS.** `principal` mira `$5FF8` antes de nada (sin subir la fuente a la CHR, que pisaría la del juego). Con
   `$4D` monta la tarjeta y llama a `mj_recargar`: lee `$5FF9-$5FFF`, copia el trozo, escribe el reg 144 (borra lo
   pendiente) y, desde la RAM, reg 131 = 228, repite la escritura y salta a la dirección guardada. Si algo falla, sigue
   el menú del OS como en cualquier vuelta.
4. **RESET** en el juego vuelve al menú del OS (no queda nada pendiente).

Ventana de la FPGA (modo OS, solo el 110.RBF): `$5FF8` = `$4D` si hay trozo pendiente; `$5FF9` = trozo pedido;
`$5FFA/B` = dirección de la última escritura (bit 15 = 1); `$5FFC` = su dato; `$5FFD/E` = dirección por la que seguía
el juego; `$5FFF` = trozo cargado.

## Límites

- La RAM de la CPU se conserva (desde el 111.RBF, también en el 110): arranque.s la guarda en el banco 9 de la PRG-RAM
  antes de borrarla y mj_ovl.s la devuelve con A, X, Y, P y S del juego. Se pierde lo que haya por debajo de la pila del
  juego (32 bytes: ahí va el último trozo del salto) y el estado de la PPU (PPUCTRL queda a 0).
- Se cuenta con que la lectura de otro trozo es la del opcode que sigue al cambio de banco. Si una NMI o IRQ cae justo
  ahí, la secuencia no es esa (muy poco probable; las de Action 52 no coinciden en el simulador).
- Un trozo tarda lo que 512 KiB de la tarjeta (unos 3 s). Al encender Action 52 hay tres cambios (chip 1, el 0 de la
  presentación y otra vez el 1) además de la carga inicial de la CHR y del chip 0.

## Otros multijuegos

Para otro mapper: su módulo da `prg_hi` (bits de la PRG por encima de 512 KiB), se instancia en el bloque
`N8_RBF_110` de `n8_top.v` con `N8_MAPPER_MJ`, se añade a `mj_on` y al case del selector, y `leer_cabecera` lo acepta.
Vale para los multijuegos en los que el cambio de trozo va seguido de un salto (lo normal al elegir un juego).

## 111.RBF: COOLBOY (NES 2.0 268, hasta 32 MiB)

- `mapper_coolboy #(.MJ(1))` calcula el banco de 12 bits (Mesen2) y da `prg_hi` (trozo de cada lectura) y `prg_hi8000`
  (el de $8000). Sus registros se congelan en el modo OS y solo RESET los borra: el OS no repite ninguna escritura.
- Trozos de 6 bits (reg 144 y `$5FF9`/`$5FFF`).
- Petición desde la RAM: el lanzador del menú de la ROM lee los gráficos con lecturas de datos desde la RAM, que no pueden
  volver al OS. `tools/multijuego/unif_a_nes.py` convierte el UNIF a NES 2.0 y parchea el lanzador: antes de leer escribe
  la vuelta en `$5FF2/$5FF3` y `$5FF1`; la FPGA pasa al modo OS en esa escritura (bit 7 de `$5FF9`, `$5FFD/$5FFE` = la
  dirección en la RAM) y el lanzador sigue por `JMP ($FFFC)`. El salto al juego es una falta normal.
- Desde la 1.3.0.52 no hace falta convertir nada: al copiar el trozo 0, `cb_parche` (`os/src/cb_ovl.s`, en la ranura de
  las opciones; `mj_trozo` la llama por `mj_cb` de overlay.s, que luego vuelve a cargar la del multijuego) arregla en la
  SRAM, no en el archivo, los dos lanzadores que se conocen, reconocidos por sus bytes:
  - el de la Pocket Games 150 in 1 (UNIF COOLBOY, `$0200`): lo mismo que `unif_a_nes.py`. El UNIF original de 32 MiB
    se abre tal cual (`unif.s` cuenta ahora los sectores con 24 bits: sus bloques MIRR/DINF, detrás de la PRG, pasaban
    del sector 65535 y daban «SD read error: 00»);
  - el de los multijuegos de armar de clusterrr.com (3-in-1 Mario, submapper 1 MINDKIDS o 0): copia `$C600-$C7FF` a
    `$0600`; antes de cada bloque de 8 KiB de la CHR (`JSR $071F`) una ayuda en `$0780` (el hueco a `$FF` de la copia)
    pide el trozo si X0/X1 cambiaron (la rutina deja X0/X1 en `$0779/$077A` y la ayuda los escribe en los registros), y
    antes de saltar al juego (`JMP $07E0`: borra la RAM y `JMP ($FFFC)`, lectura de datos del vector) pide el del juego.
    Desde la 1.3.0.53, al acabar la copia (`$0710`: X0-X3 a 0 y `RTS` al menú, en el trozo 0) también pide el trozo
    del menú desde la RAM en lugar de volver por una falta: en la consola, con el 111.RBF, una falta que sigue a una
    petición desde la RAM llega al OS con la dirección y el trozo de la petición anterior (pruebas PruebaCB 1-3 en el
    hardware: la petición y la vuelta funcionan; la falta, no). Pendiente: que el 111.RBF apunte la falta de forma
    segura (ver «Pendiente» más abajo).
  Si los bytes no coinciden (otro menú, o una ROM ya convertida) no se toca nada. `mj_recargar` ya no copia el trozo que
  está en la SRAM si se pide desde la RAM (antes, solo el 45). Probado en EmuDrive con el OS: el 3-in-1 Mario lanza sus
  tres juegos; la Pocket Games original y la convertida lanzan sus juegos de otros trozos.
- `leer_cabecera` acepta PRG de NES 2.0 de más de 8 bits (byte 9) solo para el 228 (110.RBF) y el 268 (111.RBF).
- Límite: `tramo_sig` (fat.s) cuenta hasta 65535 clústeres por tramo; con clústeres de 512 bytes una ROM de 32 MiB
  seguida pasaría de eso (las tarjetas usan 4 KiB o más).

## 112.RBF: MMC5 grande (caché de bancos)

No va por trozos de 512 KiB sino por páginas (PRG 16 KiB, CHR 8 KiB) con una tabla en la FPGA: ver
[cache-bancos.md](cache-bancos.md). Usa la misma vuelta al OS; el stub ocupa ahora ST_LEN + 4 bytes bajo S
(restaura también el PPUCTRL del juego).

## 113.RBF: mapper 63 (Powerful 250-in-1, hasta 4 MiB)

La misma caché que el 112, solo PRG (páginas de 16 KiB), y la parada para los lanzadores que corren en la RAM: ver
[cache-bancos.md](cache-bancos.md). La ROM va tal cual, sin convertir.

## 115.RBF: mapper 176 (FK23C, Super Mario 160-in-1, 4 MiB)

La caché del 113 con el FK23C y un arreglo en memoria del lanzador del 160-in-1 que hace el OS al cargar la página: ver
[cache-bancos.md](cache-bancos.md). La ROM va tal cual, sin convertir. `mj_validar` manda al 115 el 176 con CHR-RAM,
sin «trainer» y con más de 512 KiB y hasta 4 MiB de PRG.

## 116.RBF: mapper 162 (FS304, Zelda III en UNIF, 2 MiB)

La caché del 113 con el FS304: ver [cache-bancos.md](cache-bancos.md). `mj_validar` manda al 116 el 162 con CHR-RAM,
sin «trainer» y con más de 512 KiB y hasta 4 MiB de PRG (los 162 pequeños no van).

## ROMs UNIF (1.3.0.42)

El OS abre también archivos `.unif`: `unif.s` (en el overlay de la EEPROM) recorre los bloques (MAPR, PRG0-n, CHR0-n,
MIRR, BATR), busca la placa en la tabla de Mesen2 (`tools/unif/placas.py` genera `unif_placas.inc`, con los prefijos
UNL-/BMC-/NES- quitados) y deja en `sector` una cabecera iNES/NES 2.0 como la de un `.nes`. Después se lanza como un
`.nes`: el lanzador y el multijuego leen la PRG y la CHR desde su sitio en el archivo (`mj_upd`/`mj_ups`, `u_pd`...).
Pruebas: `tools/unif/simular_unif.py`.

## La caché del 117: listas que no se quedan sin sitio y saltos desde la RAM (1.3.0.74)

**Mega Man 7 se quedaba cargando sin fin** (Shade Man, el ascensor: pantalla negra y la luz de la tarjeta). Dos fallos:

- Un hueco vacío de CHR era `$FF` en `c5_pag`, lo mismo que la página de CHR 127. Con ella en una lista, los huecos vacíos
  parecían ocupados por una página protegida y no se usaban (22 de 64 en el perfil de la consola). Ahora, `$7F` (`c5_vacio`).
- `aprender` no tenía tope: con 63 páginas de PRG en la lista quedaba un hueco libre, y dos páginas de fuera se echaban la una
  a la otra. Ahora se aprende hasta 56 por lado (`CN_APR`); una de cada cuatro paradas el reloj no mira las listas
  (`cn_vez`), y con 59 o más (`CN_JUSTO`) las listas solo se cargan enteras al cambiar de lista.
- Al cambiar de lista (otro nivel, otro personaje) los bits de uso de antes no cuentan: entra entera en una parada.

**Las listas llevan las páginas apuntadas, no solo las leídas.** El 117.RBF para cuando un registro de banco apunta a una
página que no está. Las listas de Mega Man 7 salían de lo leído: faltaban 20 páginas de CHR en Cloud Man y unas 10 de PRG en
cada nivel, y por eso paraba con cada enemigo nuevo.

**Los saltos desde la RAM** (`n8_os_iface.v`, `r_*`; solo el 117). Super Mario Bros. Crossover cambia de banco en una rutina
en la página de la pila y entra en el banco con `JSR`: ninguna lectura de la ROM seguía a una escritura, la parada llegaba
tarde y el juego se colgaba. La FPGA sigue `JMP`, `JSR` y `RTS` por los datos de la RAM que ve en el bus, y su destino es otro
opcode seguro. `tb_parada117`: los tres, con una NMI, el DMC y la falta de un tile en cada ciclo.

**En la NES, por las direcciones (28-12-2026).** Eso solo valía en la Famicom: en el N8 de NES el transceptor no deja ver a la
FPGA los datos que la CPU lee de su RAM (como los del mando), así que no reconocía ningún salto. Crossover se congelaba siempre al
entrar en el nivel con Mario. Ahora `JSR`, `RTS` y `RTI` se reconocen por la
secuencia de direcciones y de lecturas y escrituras, con el puntero de la pila seguido aparte (`r_sp`), igual en las dos
consolas. El `JMP` no se distingue así de una lectura de datos y en la NES sigue sin verse. Lo comprueban `tb_parada117_nes` y
`simular_c5.py` con `C5_NES=1` (`C5_NES=viejo`: como antes).

**El puntero de la pila (29-12-2026).** La 1.3.0.113 llevaba lo anterior y Crossover se congelaba igual en la NES. El registro del
bus sacado de la consola confirmó que la FPGA no ve los datos de la RAM y enseñó el fallo que quedaba: la rutina hace `STA $0145`,
una variable en la página de la pila, justo antes del `JSR $A01B`, y `r_sp` se iba a `$44`; el `JSR` no se reconocía y la CPU
ejecutaba lo que hubiera en el hueco. Ahora el `JSR` se reconoce sin el puntero (lee en S y escribe en S y S-1) y a `r_sp` solo lo
mueven las escrituras que son de la pila. El simulador no lo veía porque reconoce los saltos por su opcode, no con el RTL: los
casos de `STA $0145` están en `tb_parada117`.

**Código en la ExRAM (29-12-2026).** Super Mario All-Stars se quedaba en negro al empezar una partida, en la NES y en el simulador:
pasa de un juego a otro con una rutina copiada a la ExRAM del MMC5 (`$5C00`), que cambia los bancos y salta. La parada solo miraba los
opcodes de `$6000-$FFFF`, y la CPU saltaba a una página sin cargar. Ahora mira también `$5C00-$5FFF`
(`simular_c5.py --guion smas`; `C5_ZONA=6000`: como antes).

**Listas, lo nuevo:** variables en la WRAM (`$6000-$7FFF`); `exclusiva` (la primera clave que da una lista es la única) y
`fija` (la caché del principio no se guarda). `perfiles/smb-crossover.json`: `$771` = 0 (título y elección) y `$6002` (héroe).

| EmuDrive, OS de verdad, microSD «real» | antes | 1.3.0.74 |
| --- | --- | --- |
| Mega Man 7, entrar en Shade Man, con el perfil lleno de la consola | 177 paradas | 5 (2 con el perfil nuevo) |
| Crossover, título y los 32 héroes de la elección | se cuelga | 1 |
| Crossover, al elegir héroe | | una de 1,2 a 1,6 s |
| Mortal Kombat 4, 10 combates, en mitad | 13 | 1 |
| Super Street Fighter 3, 6 combates, en mitad | | 2 |

**Mega Man 7, las compilaciones de diciembre de 2026** (español e inglés; las páginas están en otro sitio y cada una lleva
su perfil, `perfiles/mm7-dic2026-es.json` y `-en.json`). La clave es `$6429`, el número de nivel: 0-7 los jefes y 8-11 el
castillo de Wily (`$CC` es solo el cursor de la elección, y en el castillo vale siempre 4). En los cuatro niveles del
castillo, durante el recorrido, de 0-4 paradas a 0-1.

**`NSFPLAY.BIN` va siempre con su `OS.BIN`:** su primer KiB (`nsf_ovl.s`) se enlaza con las direcciones del OS. Los zips de
actualización de la 1.3.0.66 a la 1.3.0.74 (beta) no lo llevaban y los `.nsf` daban «SD read error: 00».

Confirmado en la consola (24-12-2026): Mega Man 7, Crossover y Mortal Kombat 4 con la 1.3.0.74.

- La ranura `$82` lleva además `u_copiar` (las UNIF pequeñas) y `m45_ayuda` (114), que solo corren al lanzar.

## 122.RBF: Jim Power - The Lost Dimension (268, 1.3.0.73)

No es un multijuego: un MINDKIDS de 2 MiB que en el 111.RBF se quedaba en negro. Copia sus gráficos (0x1C0000-0x1FFFFF) a la
CHR-RAM con una rutina en la RAM de la CPU, y en esas lecturas de datos la FPGA no puede parar para cargar otro trozo.

- **La ROM está casi vacía:** solo usa las páginas de 8 KiB `$00-$1F`, `$3C-$3F` y `$E0-$FF` (lo demás, ceros). `$00-$1F` y
  `$E0-$FF` van a la SRAM PRG (hueco = 6 bits bajos) y `$3C-$3F`, a los bancos 4-7 de la PRG-RAM (solo lectura). El resto lee el
  banco 5 (la `$3D`, ceros). `mapper_coolboy.v` con `MJ = 2`. Sin trozos, paradas ni save states.
- **El OS:** `mjo_validar` lo reconoce por el 268 y los ocho primeros bytes de la ROM; carga `jp_ovl.s`, la ranura `$82` de
  `EDFC/OSX.BIN` (que pasa a 12 KiB). El submapper 9 (reg 141 = `$91`) dice a EmuDrive que es el 122.
- **Pruebas:** `tb_jimpower` (las 256 páginas, solo lectura, RESET); en EmuDrive con el OS de verdad, título, nivel 1, pausa,
  continuar y vuelta al menú.

## Volcados sin cabecera y cabeceras malas sueltas (1.3.0.72)

- **Sin cabecera** (`crudos`, `unif.s`): un .nes que es solo la ROM se reconoce por el tamaño justo y ocho bytes de su primer
  sector, y se carga por el camino del UNIF (PRG en el byte 0): *AV Super Real Pachinko* (79: 64 + 64 KiB) y *Wild Ball* (NROM-128
  con CHR-RAM; los 8 KiB finales del archivo son $55, relleno). Otro volcado: una línea más en la tabla.
- **Mapper 255 con 128 KiB de PRG:** es el 156 (*Buzz & Waldog*, Daou); el 255 de verdad es un multijuego de 1 MiB
  (`leer_cabecera`, `lanzar.s`).

## 114.RBF: mapper 45 (GA23C, multijuegos MMC3 como el Mario Party de 2 MiB)

- `mapper_45mj` (núcleo MMC3 del COOLBOY y los registros R0-R3 del 45 de `mapper_mmc3.v`): página de PRG de 8 bits
  (hasta 2 MiB), `prg_hi` = sus bits 7-6 y `prg_hi8000`, el de $8000. Registros congelados en el modo OS y vueltos al
  encendido (R2 = $0F) solo con RESET, como el 111. La máscara de CHR sigue a FCEUX: R2 = 0 es sin máscara (el Mario 3
  del Mario Party la usa así; el 45 normal del 102 la deja en 0). CHR de 512 KiB como mucho (bit 8 de la página = R2 D4).
  Con R3 D6 (bloqueo), `$6000-$7FFF` es PRG-RAM (se lee siempre, como FCEUX).
- El menú copia un lanzador a la RAM ($0600) que salta al juego por `JMP ($FFFC)`: la lectura del vector es de datos.
  `tools/multijuego/m45_a_nes.py` parchea la copia para que antes pida el trozo de $8000 desde la RAM (`$5FF2/$5FF3` =
  $0648 y `$5FF1`), ajusta R1 de la tabla de juegos al tamaño de la PRG (1 MiB: $C0 -> $40) y corta la CHR a 512 KiB si
  ningún juego usa lo de encima. `mj_recargar` no copia otra vez el trozo pedido si ya es el cargado (solo con el 45).
- Desde la 1.3.0.39 no hace falta convertir el Mario Party: al copiar el trozo 0, `m45_parche` (mj_ovl.s) hace en la SRAM
  lo mismo que `m45_a_nes.py` si el menú es el del Mario Party sin convertir (el bucle en 0x7DCC5, el lanzador en
  0x7DCF1, 0x7D800 a cero): la copia parcheada, el bucle que la lee y R1 de la tabla (0x7DF10). La CHR se copia hasta 512
  KiB y la máscara de CHR es la de 512 KiB; si la cabecera trae más y el menú no es ese, o algún juego usa la CHR de
  encima (R2 D5), «ROM demasiado grande». El archivo no cambia y la ROM convertida sigue igual (la SRAM queda idéntica).
- Desde la 1.3.0.40, si el menú no es el del Mario Party, `m45_gen` busca en los últimos 16 KiB del trozo 0 (sin
  pila) un lanzador genérico: el bucle `LDA $hhll,X / STA $pp00,X / INX / CPX #n / BCC (o BNE) -11` que copia a la RAM
  (página 2-7) una rutina que escribe R0-R3 en $6000 (`LDA $zz,Y` o `LDA $zz,X` y `STA $6000`) y salta con
  `JMP ($FFFC)` (el Super New Year Cart 15-in-1 de Hummer Team). Cambia en la SRAM ese `JMP ($FFFC)` por `JMP $7F80`,
  y `m45_ayuda` deja en $7F80 del banco 0 de la PRG-RAM (el que lee el juego) una ayuda de 33 bytes que escribe en
  $pp00 `STA $5FF1 / JMP ($FFFC)` y salta allí con la vuelta en $pp06: el lanzador pide desde la RAM el trozo de $8000.
  Como la CHR solo cabe hasta 512 KiB, `m45_chr` mira en la vuelta R2 D5 en la RAM guardada (banco 9, la dirección
  $zz+2) y, si el juego usa la otra mitad de la CHR, copia esa mitad (`m45_mitad`) antes de volver; la copia de la CHR
  es `mj_chr`. Sin ese lanzador, o con pila, se queda en «ROM demasiado grande», pero desde la 1.3.0.40 el OS sube otra
  vez su fuente antes del aviso (la CHR del juego ya la había pisado y el menú salía deformado).
- `mj_validar` manda al 114 el 45 de iNES (o NES 2.0 sin mapper alto) con más de 512 KiB de PRG y 1 MiB de CHR como
  mucho.

## Pruebas

- `hdl/sim/tb_multijuego.v` (`make -C hdl sim`).
- `tools/multijuego/simular_mj.py --rom ACTION52.nes --trabajo DIR`: el OS de verdad (sin la BIOS), la SD con FAT32 y un
  modelo del 110.RBF; abre la ROM desde el menú, sigue el arranque de Action 52 y lanza un juego de cada chip.
- Prueba F0 (vuelta suave sin RESET): `tools/multijuego/f0/LEEME.md`.
- `hdl/sim/tb_coolboy_mj.v` (111.RBF) y `tools/multijuego/simular_cb.py --rom POCKET.nes --trabajo DIR` (la ROM ya
  convertida): lanza juegos del menú de Pocket Games y comprueba la petición desde la RAM, la RAM y los registros
  devueltos, el salto al juego y que después no hay más vueltas.
- `hdl/sim/tb_m45_mj.v` (114.RBF) y `tools/multijuego/simular_m45.py --rom MARIO_PARTY_114.nes --trabajo DIR` (la ROM
  convertida con `m45_a_nes.py`; o `--rom` la original y `--convertida` la convertida: la SRAM debe quedar igual): lanza los seis juegos del menú y comprueba la petición desde la RAM, la RAM y los
  registros devueltos, el trozo en la SRAM (sin copiarlo otra vez si ya estaba) y que el juego corre sin más vueltas.
  Con `--general` y `--rom` el Super New Year Cart 15-in-1 (1.3.0.40): el lanzador genérico, la ayuda en $7F80 y la
  mitad de la CHR que pide cada juego.

## Registro de diagnóstico del 111.RBF (1.3.0.54)

`hdl/rtl/mj_log.v` (solo en el 111.RBF) guarda los últimos 64 ciclos de la CPU del juego (dirección de 16 bits y si fue
escritura) y se queda quieto al pasar al modo OS por una falta o una petición; el OS lo lee en `$5FE0-$5FE2`. Antes de
cada `mj_recargar`, `mjl_anotar` (`os/src/cb_ovl.s`, ranura de las opciones) escribe un sector en el primer hueco libre
de `EDFC/MJLOG.TXT` (archivo de tamaño fijo relleno de espacios, que trae el paquete; si falta, no se hace nada):
`#kkkk FALTA|PETICION pedido=tt cargado=tt pc=hhhh` y las 64 direcciones (`aaaaL`/`aaaaE`) de la más antigua a la más
nueva. Solo direcciones: el bus de datos de la RAM interna no llega a la FPGA (medido con las versiones del RBF que
miraban el $60 del RTS). Sirve para ver en la consola cómo saltan a otro trozo los menús de cada multijuego (el RTS de la
PruebaCB3 hace una lectura de relleno del ROM; el lanzador de la Pocket Games salta con `JMP $FF40` desde `$0100`).

## La vuelta del 111.RBF por JMP ($6C6C) (1.3.0.57)

El registro MJLOG.TXT de la consola mostró que un RTS de la RAM al ROM de otro trozo lee de relleno la vuelta - 1
antes del opcode (`C0F3 C0F4 01FD 01FE 01FF C0A9 C0AA`): el `$6C` del antiguo `JMP ($FFFC)` caía en esa lectura y la CPU
entraba al OS a destiempo. Ahora (`mj_6c`, solo el 111): la FPGA da `$6C` en la lectura del trozo que falta y en cada
lectura siguiente de la dirección + 1 (hasta cuatro), la CPU acaba en `JMP ($6C6C)` sea la primera lectura un opcode
(tres `$6C`) o un relleno (cuatro), y en `$6C6C/$6C6D` la FPGA da `$8000` (el `reset` del OS, comprobado con un `.assert`)
y pasa al modo OS. La vuelta al juego es la primera dirección, más 1 si hubo cuatro. Una lectura de datos de otro trozo
recibe `$6C` y la parada se anula en el ciclo siguiente.

## Los save states del autor y EDFC/OSX.BIN (1.3.0.59)

Al traer el `main` del autor (save states, fase 3: overlays 4 y 5) las ranuras de `OS.BIN` ya no alcanzaban: el
multijuego usaba la 5 y el arreglo del COOLBOY y el registro iban en la 1 (opciones), que con las opciones nuevas del
autor se pasaba de 4 KiB. Crecer `OS.BIN` a 64 KiB no vale: la BIOS lo carga para que acabe en `0x1FFFF` y pisaría el
banco 8 al encender (las opciones guardadas, `N8OP`).

- **`EDFC/OSX.BIN`** (8 KiB, contiguo, sale de `make -C os` junto a `OS.BIN`): ranura `$80` = multijuego (`mj_ovl.s`),
  ranura `$81` = COOLBOY y registro (`cb_ovl.s`: `cb_parche`, `mjl_anotar`). La BIOS no lo toca. `ovl_localizar` busca los
  dos archivos al arrancar; `ovl_cargar` lee las ranuras con el bit 7 de `OSX.BIN`. El id de compilación es el CRC32 de
  los dos archivos seguidos (`sellar_os.py`): un `OSX.BIN` de otra compilación, o que falte, da «SD read error: F2» solo al
  usar el multijuego; lo demás funciona.
- Las ranuras 0-5 quedan como en el `main` del autor: 4 y 5 son de los save states, la 1 son solo sus opciones.
- La ROM del OS crece otros `$40` (`$5600`) y la zona de trabajo empieza en `$D600` (`$F00`): el orden alfabético pasa de
  1952 a 1920 entradas por carpeta, y el residente de los save states (3758 bytes) cabe con 82 libres.
- Libres en la ranura `$81`: unos 2,8 KiB (ahí irá la carga por niveles de Mega Man 7).

## La caché del MMC5 por niveles (1.3.0.60-63, «tipo CD»; sustituida por las listas de la 1.3.0.64)

Con los grupos de la 1.3.0.45 cada página que faltaba traía las de su grupo, pero en Mega Man 7 las páginas de un nivel
se pedían a lo largo de todo el nivel y las paradas caían en mitad del juego (el agua de Burst Man). Ahora el perfil puede
ir **por niveles**:

- `+8` = `'N'`, `+9/+10` = la dirección de una variable de la RAM del juego que dice el nivel (Mega Man 7: `$00CC`; 0-8 =
  la casilla del menú de jefes, la misma que el nivel elegido).
- En cada página que falta, `c5_nivel` (`cb_ovl.s`, ranura `$81`; la llama `c5_gleer` por `mj_cb` con `mj_cbf = 1`) lee
  esa variable de la RAM guardada (banco 9) y el grupo pasa a ser `valor + 1`: `c5_grupo` carga en la misma parada todas
  las páginas del nivel y el reloj no las saca. Es una parada larga al entrar en el nivel (como la carga de un CD) en vez
  de muchas cortas dentro.
- **Aprende**: la página que faltaba, si no tenía grupo, pasa al del nivel (hasta 40 por lado); si era de otro nivel, pasa
  a fija (hasta 24 por lado). `c5_falta` graba el perfil en cada parada, así que la vez siguiente ya entra en la carga.
  Un nivel sin medir para la primera vez como antes y luego no.
- `tools/multijuego/niveles_a_sc5.py` hace el perfil a partir de mediciones de EmuDrive (una o más por nivel): lo de un
  solo nivel, a su grupo; lo compartido, fijo (las 40 PRG y 16 CHR más usadas). Con `--modelo` cuenta las paradas.
  Mega Man 7 con las mediciones de Burst, Cloud, Shade, Slash y Turbo: de 211 paradas a 19 en una partida seguida por
  los cinco niveles (modelo por fotogramas).
- **1.3.0.61** (en la consola, la 1.3.0.60 se quedaba parada con el fondo roto en Burst Man): con 40 páginas de PRG fijas
  y las de un nivel, cargar el grupo dejaba el reloj sin huecos y acababa sacando una página en uso (la que faltaba o una
  fija), y el juego volvía a parar sin fin. Ahora (c5_meter) las páginas de un grupo o nivel se quedan sin cargar si no
  hay hueco libre (solo la que faltaba puede sacar una en uso); las fijas y las de un nivel no pasan de 40 por lado
  (CN_TOPE: ni al aprender ni en el perfil; un perfil que pasa no usa los niveles), y niveles_a_sc5.py deja 16 de PRG
  fijas (las de antes primero, las que se leen desde la WRAM).
- **1.3.0.62**: `c5_nivel` vuelve a la ranura `$80` (cada parada ya no carga la `$81` y vuelve a cargar la `$80`: 16
  sectores menos) y `c5_perfil_abrir` (solo al lanzar) pasa a la `$81`, por `mj_cb` con `mj_cbf = 2`. En EmuDrive 1.18.5,
  con clústeres de 32 KiB y la microSD «real», una parada de una página de Mega Man 7 dura unos 0,4 s.

## La parada del 117.RBF, solo al empezar una instrucción; Action 52 en el 112.RBF (1.3.0.63)

**El fallo.** En la consola Mega Man 7 se quedaba parado (Cloud, Junk, Freeze), a veces con la fuente del OS en lugar del
fondo. Con la ExRAM en modo 1 la falta la da un tile del fondo mientras la PPU dibuja, en cualquier ciclo de la CPU; la
FPGA daba `$6C`, `$FC`, `$FF` en las tres lecturas siguientes de la ROM, y si la primera era un operando o un dato, la CPU
se perdía con la FPGA ya en el modo OS. Los simuladores no lo veían: allí la falta siempre aparece entre instrucciones.

**El arreglo** (`n8_os_iface.v`, `c_op`, solo el 117): la parada empieza en un opcode seguro de la ROM o de la WRAM (tras
una escritura que no es de la pila, tras leer un vector, o la primera lectura al volver del OS) y es el `JMP ($6C6C)` del
111. Aguanta las lecturas repetidas del DMC y las de relleno de una interrupción. `c_miss` se mira una vez por ciclo.
`$5FFE` bit 7 = 0 si el opcode era de la WRAM.

**La prueba** `hdl/sim/tb_parada117.v`: una CPU por ciclos corre un programa y la falta cae en cada ciclo (cuatro momentos
de cada uno), con una NMI o el DMC alrededor: 2252 casos. Tarda unos 5 minutos.

**Los números.** El 112.RBF viejo (MMC5 con páginas de 16 KiB) no se usaba desde la 1.3.0.43 y se quita. El multijuego del
228 (Action 52) y la prueba 766 pasan del 110 al 112: el mismo circuito, otro nombre. El 110 queda libre (el autor lo usa en
una prueba suya). Ojo: con este OS y un 112.RBF de antes, Action 52 no funciona. `simular_c5.py` todavía modela la parada
vieja del 117; el modelo nuevo está en EmuDrive (`src/multijuego.js`, `busLee`).

## Las listas de la caché del 117 y la NMI al volver al OS (1.3.0.64)

**Listas.** Un grupo por página no sirve cuando una página es de varios (los luchadores de Mortal Kombat 4 comparten
muchas). El perfil con `+8` = `'T'` lleva **listas de páginas** (un bit por página) para cada valor de hasta cuatro
variables de la RAM del juego: en cada parada `c5_listas` (`mj_ovl.s`) lee las variables de la RAM guardada, junta la
lista de cada una y la común, y `c5_grupo` carga de una vez todo lo que falte; el reloj no saca nada de eso mientras
toque. Una variable más (`cuando`) dice en qué momentos del juego valen. El formato, en `c5_listas` y en
`tools/multijuego/listas_a_sc5.py`, que hace el archivo desde un `.json`; el sector 0 sigue llevando la caché de la última
parada. Los huecos se gastan desde el 0: en `inicial`, lo menos necesario va primero (lo hace quien escribe el `.json`).
El archivo tiene que caber en el primer clúster (4 KiB o más).

- `tools/multijuego/perfiles/mk4.json`: jugador 1 (`$59`), rival (`$5A`) y escenario (`$465`), con `$46` = `$20` («VS») o
  `$0B` (pelea). Sale de 132 combates de la CPU contra la CPU en EmuDrive (sin los remates). Con el OS de verdad y la
  microSD «real» de EmuDrive, partidas de 5 combates: sin perfil, unas 3 o 4 paradas en mitad de cada combate; con las
  listas, una carga de 0,5 a 1 s en el «VS» y 3 paradas sueltas en mitad de 35 combates.
- `tools/multijuego/perfiles/mm7.json`: Mega Man 7, el nivel (`$CC`), con `aprender`: la página que falta y no está en la
  lista del nivel se apunta en ella. Sustituye al modo `'N'` (un perfil `'N'` de antes sigue valiendo, sin aprender).

**La NMI al volver al OS.** En una parada el cartucho pasa al OS con el PPUCTRL del juego. Si la NMI caía entre el `txs` de
la entrada (`arranque.s`) y la copia de la RAM del juego, sus tres bytes y los registros iban a `$01FB-$01FF`, el final de
la pila del juego, y el manejador del OS escribía en la página cero: el juego seguía un rato y se perdía (Mortal Kombat 4,
en la elección de luchador). Ahora lo primero es apagar la NMI, y al salir hacia un juego el vector del OS apunta a un `RTI`.
Vale para todas las paradas (111 a 117).

## Super Street Fighter 3 (1.3.0.65)

- **El fallo.** Con la PRG que cabe en la SRAM (512 KiB) y la CHR que no (1 MiB), `c5_inicial5` miraba los huecos de la
  CHR (64-127) como si fueran páginas de PRG y no los cargaba ni los ponía en la tabla; `c5_meter` los daba por cargados y
  el juego paraba sin fin. Ahora los huecos se miran con `c5_grande_h`.
- **El perfil** `tools/multijuego/perfiles/ssf3.json`: jugador 1 (`$3B`), rival (`$3C`; 12 = Akuma) y escenario (`$27`),
  sin `cuando`. En EmuDrive con la microSD «real»: sin perfil, 13 paradas en mitad de 2 combates; con él, una carga de
  0,5 a 1,5 s antes de cada combate y casi ninguna en mitad. Los finales del juego no están medidos.

## 115.RBF: multijuegos FK23C de hasta 16 MiB (1.3.0.66, «23 plus 222-in-1», UNIF BMC-FK23CA)

- **16 MiB.** La página de 16 KiB tiene 10 bits; la tabla de la caché va por los 8 bajos y cada entrada lleva en los bits
  6-5 el bloque de 4 MiB. En el OS, `c5_pag + 32` es el bloque de cada hueco (`fk_ventana`, `cb_ovl.s`).
- **El gancho de `$5FF4`.** El lanzador elige los bancos y copia los gráficos desde la RAM, sin ejecutar nada de la ROM: no
  había dónde parar. `fk_gancho` cambia en la SRAM su espera del VBlank por `JSR $5FF4`; la FPGA sirve ahí `LDA $2002 / RTS`
  o, si falta una página, la vuelta al OS.
- **La parada** del 115 es la del 111 (`$6C6C`): el lanzador vuelve con `RTS` de la RAM a la ROM, y la lectura de relleno
  descolocaba el `$6C $FC $FF`. Sigue en la dirección de la ROM en la que paró; en la RAM, solo si ya había leído algo malo.
- **La ventana.** `$5FFC` = {1, bloque, 00, modo de PRG}: con el modo se sabe qué trozo ocupa el juego (16 a 256 KiB) y se
  carga de una sola lectura seguida. El menú se queda en la caché.
- **Pruebas.** `tb_cache176`; en EmuDrive con el OS de verdad y la microSD «real», 29 juegos de toda la lista: 28 llegan a su
  pantalla con los gráficos bien, de 2 a 3,5 s al lanzarlos y sin paradas jugando. Contra 2 (el 1) se queda en negro, también
  sin la caché. El 160-in-1 conserva su arreglo (probado solo con una ROM de prueba que imita su lanzador).
- El OS 1.3.0.66 y el 115.RBF nuevo van juntos: con el 115 de antes, `$5FFC` y `$5FF4` no son esto.
- **En la consola** (dic. 2026): el «23 plus 222-in-1» funciona; Contra 2, en negro como en EmuDrive.

## 118.RBF: mapper 256, OneBus (1.3.0.67, «100-in-1 Arcade Action II» y «100-in-1 D-CAT8»)

Son multijuegos de las consolas VT02/VT03 (una NES en un chip): el programa y los gráficos salen de la misma ROM, de 4 y
8 MiB, y caben en la SRAM del N8 solo por partes.

- **Dos cachés** (`mapper_onebus_cache.v`): 32 huecos de 8 KiB para la PRG y otros 32 para la CHR, cada una con su tabla
  por los 8 bits bajos de la página; los bits 6-5 de la entrada son el bloque de 2 MiB. El reg 148 elige la tabla que
  escribe el OS.
- **Una sola parada por juego.** El tamaño del banco interior (`$410B` y `$201A`) dice cuánto ocupa el juego elegido: el OS
  (`onebus_ovl.inc`) carga su ventana entera (hasta 128 KiB de cada) y mira en `$5FE8-$5FEA` si falta algo más antes de
  volver.
- **Los vectores.** El lanzador, en la RAM, escribe los registros con un bucle y salta con `JMP ($FFFC)`. Si la página del
  vector falta, la FPGA lo da como `$8000`, para ahí y la vuelta es a `$5FF8`, donde sirve `JMP` al mismo vector. Vale
  igual para la NMI y la IRQ.
- **ROM que admite:** `.unif` (placas OneBus y DANCE) o NES 2.0 mapper 256, de 1, 2, 4 u 8 MiB justos y sin CHR aparte.
- **Lo que no hay en una NES:** la segunda APU (`$4020-$402F`) y los gráficos de 4 bits del VT03. En el menú del Arcade
  Action II faltan las voces de música que usan esa segunda APU.
- El OS 1.3.0.67 y el 118.RBF van juntos. `mj_copiar`, `mj_tz` y `mj_nada` están en `mj_copia.inc`, que incluyen las dos
  ranuras de overlay.
- **Pruebas.** `tb_onebus`; en EmuDrive con el OS de verdad y la microSD «real», 50 lanzamientos de cada multijuego: todos
  llegan a su pantalla con los gráficos bien, cargan en 0,6 a 4 s y no paran jugando.
- **En la consola** (dic. 2026): los dos 100-in-1 funcionan.

## 119.RBF: mapper 90 grande, J.Y. Company (1.3.0.68, «45-in-1 JY-120A», UNIF UNL-TEK90)

2 MiB de PRG y 2 MiB de CHR. Los juegos normales del 90 siguen en el 105.RBF.

- **Hueco fijo.** `$D003` elige un bloque de 512 KiB de PRG y otro de 256 KiB de CHR, y ningún juego sale del suyo. Un bloque
  cabe entero en la SRAM, así que cada página de 8 KiB va siempre al hueco de sus 6 bits bajos y la tabla
  (`mapper_jy_cache.v`) solo dice de qué bloque es lo que hay: sin reloj ni bits de uso.
- **La carga** (`jy_carga`, `onebus_ovl.inc`): 32 KiB de PRG y 16 KiB de CHR en los juegos pequeños; en los que usan bancos
  de CHR de 1 KiB (los cuatro o cinco grandes), el bloque entero, para que no paren jugando.
- **El número 256.** El OS lo lanza en la FPGA como el 256 y comparte el camino del 118 (vectores, `$5FF8`, `$5FE8-$5FEA`,
  reg 148). `mj_p176` = 1 dice que es el 90.
- **UNIF:** la CHR va en su propio bloque del archivo; `c5_pag` 0-7 guarda dónde empieza cada una. Con más de 512 KiB de PRG
  y CHR solo se admite el 90; 255 bancos de CHR quiere decir 2 MiB.
- En el menú se lanza con A o B; Derecha e Izquierda cambian de columna.
- **Pruebas.** `tb_jy_cache`; en EmuDrive con el OS de verdad y la microSD «real», los 45 juegos: arrancan con los gráficos bien,
  0,5 a 0,8 s los pequeños y 3 a 8 s los grandes, sin paradas jugando.
- **En la consola** (dic. 2026): funciona.

## 115.RBF con CHR-ROM (1.3.0.69, «6-in-1 Rockman», UNIF BMC-FK23CA, 2 MiB + 512 KiB)

- **CHR-ROM y CHR-RAM a la vez.** Rockman III y V usan la CHR-ROM (512 KiB, copiada entera al lanzar: `fk_gancho`); I, II, IV y
  VI, 8 KiB de CHR-RAM que encienden con `$5010` bit 5. La SRAM CHR es de 512 KiB, así que la RAM va en la última página de
  8 KiB si la ROM no llega ahí y, si la llena, en la 12, que en esta ROM está vacía.
- **Modo 0 (512 KiB).** Con CHR-ROM, `fk_ventana` carga el juego entero en los 32 huecos (IV y VI).
- **Los vectores por `$5FF8`, como el 118.** El lanzador lee sus datos por `($30),Y` y borra la RAM antes de `JMP ($FFFC)`:
  repetirlo tras la parada (lo que hacía el 115) leía basura. Ahora la vuelta es el `JMP` al vector, sin repetir nada.
- **Pruebas.** `tb_cache176`; en EmuDrive con el OS de verdad y la microSD «real», los seis juegos: 9,6 s al lanzar la ROM y de
  0 a 5 s al elegir cada uno, sin paradas jugando. El 23 plus 222-in-1 sigue igual (8 juegos).
- El OS 1.3.0.69 y este 115.RBF van juntos.
- **En la consola** (dic. 2026): los seis juegos funcionan.

## 113.RBF: mapper 53, Supervision (1.3.0.70, los «Super 8-in-1» V8 y V9)

32 KiB de menú al principio del archivo y 8 juegos de 128 KiB (la placa admite 16), todos con CHR-RAM.

- **`mapper_sv53.v`**, junto al 63 en el 113.RBF. El menú va al `0x20000` de la SRAM PRG al lanzar y se queda; el juego elegido
  va entero al `0x00000` en la única parada. La «tabla» es un solo dato: qué juego hay.
- Comparte el camino del 118 (número 256, vectores por `$5FF8`, `$5FE8-$5FEA`); `s53_inicial` y `s53_carga` en
  `onebus_ovl.inc`, `mj_p176` = `$80`. El submapper 1 solo sirve para que EmuDrive lo distinga.
- **ROM que admite:** `.nes` del mapper 53 de 1056 o 2080 KiB con el menú delante. Los volcados con el menú detrás, no.
- **Pruebas.** `tb_sv53`; en EmuDrive con el OS de verdad y la microSD «real», los 16 juegos: menos de 1 s al abrir la ROM y
  1,5 s al elegir cada uno, sin paradas jugando.

## 121.RBF: los medianos con cabecera de MMC3 y parecidos (1.3.0.71)

Hasta 2 MiB de PRG y 2 MiB de CHR, con las dos cachés de hueco fijo del 119 (`mapper_varios_cache.v`). El OS lo lanza con el
número 256 y dice la placa en el submapper (reg 141, bits 7-4):

| Submapper | Placa | Probado con |
| --- | --- | --- |
| 2 | 45 (GA23C) con más de 512 KiB de CHR | Famicom Yarou 54, Super HIK 8-in-1 [b2] |
| 3 | 126 | PowerJoy 84-in-1 |
| 4 y 5 | 215 (UNL-8237 y 8237A) | Golden Card 6-in-1 |
| 6 | 46 | Rumble Station 15-in-1 |
| 7 | 104 | Pegasus 5-in-1 |
| 8 | 289 (BMC-60311C) | 17-in-1 |

- **La carga.** `c_info` = {1 = CHR, 0000, n}: el OS carga 2^n páginas alineadas; n sale del tamaño del juego según los
  registros de fuera. Con el 45 a medio escribir (sus cuatro escrituras seguidas), lo mínimo: si no, el menú del Super HIK
  cargaba 512 KiB de más.
- **Cabeceras equivocadas** (`v121_busca`, `mjo_validar`), solo con más de 512 KiB: 217 -> 215, 7 y 71 -> 104, 0 con 1 MiB de PRG
  y sin CHR -> 45 con 2 MiB de CHR, y 220 con 2 MiB -> OneBus (118.RBF: «Street Dance + Hit Mouse»).
- **El recorte del 114** (CHR del 45 a 512 KiB) no se aplica aquí: con él, los juegos de la mitad de arriba salían con los
  gráficos de otro (Famicom Yarou 54, juego 20).
- El Super HIK [b1] es un volcado malo (los bloques de CHR desordenados): usar el [b2].
- **TMNT Return to New York (117.RBF)** se quedaba en negro con la PRG-RAM a $FF: `c5_ram_cero` la pone a cero al lanzarlo, si
  toda ella está a $FF.
- **Save states:** desde la v1.3.0-beta7 (ver [save-states-diseno.md](save-states-diseno.md), «ROM grandes»).
- **Pruebas.** `tb_varios`; en EmuDrive con el OS de verdad y la microSD «real»: arrancan las diez, los 54 juegos del Yarou y
  una muestra de las otras; 0,4 a 4,6 s al lanzar y sin paradas jugando.
- **En la consola** (dic. 2026): funcionan.
