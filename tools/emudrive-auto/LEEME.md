# emudrive-auto: registros de bancos jugando solo

Juega un juego de peleas en EmuDrive (el código de `src/` de https://github.com/SCano92/EmuDrive-N8, rama con `src/medir.js`)
sin ventana y guarda un `.bancos.gz` por combate. Después `tools/multijuego/bancos_a_sc5.py` los junta en el perfil `.sc5`
del 117.RBF con grupos por luchador y páginas fijas.

    export EMUDRIVE_SRC=/ruta/a/EmuDrive-N8/src/
    node autojuego.js mk4.json LUCHADOR SALIDA [--cuadros 45000] [--semilla 1]     # LUCHADOR = casilla (0-27)
    python3 ../multijuego/bancos_a_sc5.py SALIDA/*.bancos.gz perfil.sc5

- `lib.js`: mando, RAM, capturas (PNG) y registro por tramos.
- `autojuego.js`: genérico. Navega por la selección con las transiciones medidas (`seleccion_*.json`), pone la vida propia
  a cero de daño, mata al rival a los `ronda_max` cuadros, mueve el mando con los `movimientos` del perfil y corta un
  registro cada vez que cambia el rival (el nombre se lee de la pantalla: sirve igual a izquierda y derecha).
- `mk4.json`: lo propio de cada juego (arranque, casilla de la selección en la RAM, direcciones de la vida y del
  temporizador, barra de vida en pantalla, zonas de los nombres, lista de movimientos).
