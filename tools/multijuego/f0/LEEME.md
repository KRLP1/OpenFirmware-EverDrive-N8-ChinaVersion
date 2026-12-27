# Prueba F0 del multijuego: vuelta suave al OS

**Resultado en la consola (2026-12-11): bien.** Con A y con B vuelve el menú del OS con la lista de archivos y luego un
juego normal arranca. El multijuego (F1) usa esta vuelta: [docs/multijuego.md](../../../docs/multijuego.md).

Objetivo del multijuego (Action 52 y otros de más de 512 KiB de PRG): que arranque el menú original y que, al elegir
un juego de otro chip, el OS cargue ese trozo desde la SD. Para eso el RBF tiene que poder **devolver el control al
OS sin que se pulse RESET** (M2 sigue en marcha) y el OS, al volver, tiene que poder **leer la SD**. Esta prueba lo
comprueba en la consola antes de hacer el mapper de verdad.

| Pieza | Qué hace |
|---|---|
| `hdl/rtl/n8_os_iface.v` (vuelta suave) | con `vs_on`, escribir en `$5FF0` vuelve al modo OS: `$5A` al acabar la escritura; `$A5` después de contestar las tres lecturas siguientes de `$8000-$FFFF` con `JMP ($FFFC)` (`$6C $FC $FF`) |
| `hdl/rtl/n8_top.v` | `N8_RBF_112`: el 112.RBF, solo el NROM y la vuelta suave, activa con el mapper 766 (NES 2.0, sin juegos) |
| `hdl/sim/tb_vuelta.v` | testbench (`make -C hdl sim`) |
| `os/src/lanzar.s` | el mapper 766 va al 112.RBF (no está en MAPROUT) |
| `rom_f0.s`, `rom_f0.cfg` | la ROM de la prueba, `F0-VUELTA.nes` (`ca65` + `ld65`) |
| `simular_f0.py` | la ROM con un modelo del 112.RBF y la imagen del OS: con A y con B la CPU entra en `reset` del OS |

## En la consola

1. Abre `F0-VUELTA.nes`. Pantalla **azul**.
2. Pulsa **A** (prueba 1: la escritura está en la ROM y la FPGA pone el salto en el bus).
3. Bien: vuelve el menú del OS con la lista de archivos y el cursor en `F0-VUELTA.nes` (el OS ha releído la SD).
   Mal: pantalla **roja** (la FPGA no hizo el salto), o se cuelga (negra, gris o basura).
4. Vuelve a abrirla y pulsa **B** (prueba 2: la escritura está en la RAM y el código hace el salto).
   Mal: pantalla **naranja** (no se volvió al modo OS).
5. Después de cada vuelta, abre un juego normal: tiene que arrancar (el OS lee la SD y configura la FPGA).

Si el menú aparece pero sin archivos o con un error de la SD, la vuelta funciona pero el CPLD no deja leer la SD sin
el RESET: entonces el multijuego tendrá que pedir RESET al elegir un juego (plan B).
