# Juegos más grandes que la memoria del cartucho: la caché y los archivos `.sc5`

Resumen para quien use el firmware y para quien lo revise. El detalle, por RBF, en [cache-bancos.md](cache-bancos.md) y
[multijuego.md](multijuego.md).

## El problema

El N8 clon tiene **512 KiB de SRAM para la PRG** (programa) y **512 KiB para la CHR** (gráficos). Hay ROM que no caben: Mega Man 7,
Mortal Kombat 4 o Super Mario Bros. Crossover (MMC5) tienen 1 MiB de PRG y 1 MiB de CHR, y hay multijuegos de hasta 32 MiB. Antes
salía «ROM demasiado grande».

## La idea

El juego entero se queda en la microSD y en la SRAM está **solo lo que usa ahora**, como un juego de CD. Cuando pide algo que no está:

1. La FPGA lo nota (tiene una tabla: qué página hay en cada hueco de la SRAM) y para el juego al empezar una instrucción.
2. Devuelve el control al OS, que guarda la RAM y los registros de la CPU.
3. El OS elige un hueco que no se esté usando, lee la página de la microSD y la pone ahí.
4. Actualiza la tabla, repone todo y el juego sigue donde estaba, sin saber que paró.

Se nota como una pausa corta con la pantalla en negro. Una página suelta son unos 0,4 s (medido en EmuDrive con la velocidad de una
microSD real). La ROM no se modifica nunca.

| Forma | Qué se carga | RBF |
| --- | --- | --- |
| **Trozos** de 512 KiB | el trozo del juego elegido en el menú | 111 (268 COOLBOY), 112 (228 Action 52), 114 (45) |
| **Caché de páginas** de 8 o 16 KiB | las páginas que hacen falta | 113 (63 y 53), 115 (176), 116 (162), 117 (MMC5), 118 (256), 119 (90), 121 (varios) |

En los multijuegos la espera es al elegir el juego y, en los probados, no hay más. En los juegos largos de un solo cartucho (el 117) las
páginas cambian mientras se juega: ahí entra el archivo `.sc5`.

## El archivo de caché: `EDFC/CACHE/<nombre de la ROM>.sc5`

**Solo lo usa el 117.RBF** (MMC5 con más de 512 KiB de PRG o de CHR). Es una lista de **números de página**: qué tener cargado y cuándo.

- **No lleva nada del juego**: ni código ni gráficos, solo números. Mide de 0,5 a 4 KiB. No sirve sin la ROM.
- **No es una partida.** Las partidas siguen en `EDFC/SAVE`. Borrar un `.sc5` no borra ningún progreso.
- **Es opcional.** Sin él, el OS lo crea al abrir el juego (y la carpeta `EDFC/CACHE`, si falta). Si la tarjeta no deja, se juega igual, con
  más pausas.
- **Tiene que llamarse como la ROM.** `Mega_Man_7.nes` usa `EDFC/CACHE/Mega_Man_7.sc5`. Si se cambia el nombre de la ROM, también el del `.sc5`.
- **Se comprueba antes de usarlo:** la firma `N8C5` y los tamaños de PRG y CHR de la ROM. Si no cuadran, no se usa.
- **Es de una versión del juego.** Otra compilación del mismo hack tiene las páginas en otro sitio: no se rompe, pero carga lo que no toca y hay
  más pausas. Por eso Mega Man 7 tiene tres perfiles.

### Los dos usos

**1. El automático.** En cada pausa el OS apunta en el archivo lo que hay en la caché. La siguiente vez el juego empieza con eso cargado y se
ahorra las pausas del principio.

**2. El perfil con listas.** Hecho a mano, con mediciones del juego. Dice qué páginas usa **cada nivel o cada personaje** y en qué dirección de
la RAM mira el OS para saber cuál toca. Al cambiar de nivel se carga todo de una vez, en un momento en que no molesta, en lugar de parar con cada
enemigo o cada golpe.

| Juego | Qué mira | Resultado (EmuDrive, con el OS de verdad) |
| --- | --- | --- |
| Mega Man 7 | el nivel; además **aprende**: lo que falte se apunta en la lista de ese nivel | entrar en Shade Man: de 177 pausas a 2 |
| Mortal Kombat 4 | los dos luchadores y el escenario | 10 combates: 1 pausa en mitad; la carga, en el «VS» |
| Super Street Fighter 3 | los dos luchadores y el escenario | 6 combates: 2 pausas en mitad |
| Super Mario Bros. Crossover | el héroe | una carga de 1,2 a 1,6 s al elegirlo |

Mega Man 7, Mortal Kombat 4 y Crossover, comprobados también en la consola.

### Qué juegos no lo usan

Los que caben en 512 + 512 KiB se cargan enteros, como siempre, sin caché ni archivo: por ejemplo, los Mega Man y los Castlevania de NES
originales. Los multijuegos usan la caché o los trozos, pero sin `.sc5`.

### Hacer un perfil

En el repositorio no hay archivos `.sc5`, sino los datos para generarlos (`tools/multijuego/perfiles/*.json`):

    python3 tools/multijuego/listas_a_sc5.py tools/multijuego/perfiles/mm7.json Mega_Man_7.nes Mega_Man_7.sc5

y se copia en `EDFC/CACHE/`. El `.json` se escribe a partir de una medición de los bancos que usa el juego en EmuDrive
(`tools/multijuego/bancos_a_sc5.py`, `tools/emudrive-auto`). Las listas tienen que llevar las páginas a las que **apuntan** los registros de banco,
no solo las leídas.

### El formato

| Sector 0 | Qué es |
| --- | --- |
| +0 | `N8C5` |
| +4, +5 | tamaño de la PRG (en 16 KiB) y de la CHR (en 8 KiB) |
| +8 | `T` = perfil con listas |
| +16 | la página de cada hueco: 64 de PRG y 64 de CHR |
| +144 | el grupo de cada página (en los perfiles con listas, lo rehace el OS en cada pausa) |
| +400 | con listas: las variables que se miran, sus máscaras y qué lista toca con cada valor |

Desde el sector 1, las listas: 32 bytes cada una, un bit por página. Un perfil con listas tiene que caber en el primer clúster de la tarjeta (4 KiB
o más).

## Límites

- **Las pausas no desaparecen del todo:** una página que no está en ninguna lista para el juego la primera vez.
- **Save states** en los RBF 112 a 119 y 121 (vistos en la NES; en la Famicom, todavía no), con excepciones: ver
  [save-states-diseno.md](save-states-diseno.md), «ROM grandes». Sin ellos: el 111 y el 122.
- En cada pausa del 117 se escribe un sector en la microSD (salvo en los perfiles con `fija`): no hay que sacar la tarjeta mientras se juega.
- Durante una pausa puede quedar sonando la última nota.
