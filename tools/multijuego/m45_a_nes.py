#!/usr/bin/env python3
"""m45_a_nes.py ENTRADA.nes SALIDA.nes — Prepara un multijuego del mapper 45 (GA23C) de más de 512 KiB de PRG para el
multijuego del 114.RBF (docs/multijuego.md): parchea el lanzador de su menú, ajusta la tabla de juegos al tamaño de la
PRG y deja la CHR en 512 KiB. Hecho para «Mario Party Unl» (2 MiB: 1 MiB de PRG y 1 MiB de CHR, de la que ningún
juego del menú usa la mitad alta).

Por qué el parche. El menú copia un lanzador a la RAM ($0600) y lo ejecuta: escribe los registros del MMC3, $A000 y
R0-R3 del 45 en $6000 (R3 los bloquea) y salta al juego con JMP ($FFFC) desde la RAM. La lectura de ese vector es de
datos: si el juego está en un trozo de 512 KiB que no está en la SRAM, la FPGA no puede volver al OS (solo lo hace con
un opcode). El parche hace que el lanzador pida antes el trozo del juego: escribe la dirección de vuelta (en la RAM) en
$5FF2/$5FF3, escribe $5FF1 y salta por JMP ($FFFC) al OS, que carga el trozo de $8000 (si no es el que ya está) y sigue
en esa dirección con la RAM y los registros como estaban; desde ahí el lanzador termina como siempre.

Cómo:
  - se busca en la PRG el bucle que copia el lanzador (LDA lanzador,X / STA $0600,X / INX / BNE), seguido del que lee
    la tabla de juegos (LDA $0E / ASL x3 / TAX / LDY #0 / LDA tabla,X / STA $0016,Y);
  - se comprueba que el lanzador es el esperado, byte a byte;
  - la copia parcheada va a 256 bytes a cero del mismo banco de 8 KiB (con otros 256 a cero antes y 512 después) y el
    LDA del bucle pasa a leerla;
  - en la tabla (8 bytes por juego: $A000, R0, R1, R2, R3 y el salto), R1 pierde los bits de página que no caben en
    la PRG (en la ROM de 1 MiB, $C0 -> $40: la consola real tampoco tiene esa línea de dirección);
  - la CHR se corta a 512 KiB si ningún juego de la tabla usa lo de encima (R2 D5-D7 dentro de la CHR).
La ROM resultante solo funciona en el N8 con el 114.RBF (en un emulador, $5FF1 no hace nada y el JMP ($FFFC) reinicia).
"""
import argparse, pathlib, sys

LANZ_RAM = 0x0600
# El lanzador de «Mario Party Unl» (63 bytes; $DCF1 en el banco fijo del menú)
LANZADOR = bytes.fromhex(
    'a2008e0080b51e8d0180e8e008d0f3a200b5168d00a0a064a201b5168d0060e8e005d0f688d0f1'
    'b5168502e8b5168501e8b516d0036c0100a96c85004c0000')
FINAL = 0x31                      # desde aquí se cambia: LDA $16,X / BNE / JMP ($0001) / LDA #$6C...
PETICION = 0x38                   # la petición, en la copia
VUELTA = PETICION + 16            # y por dónde sigue el lanzador al volver del OS


def main():
    p = argparse.ArgumentParser()
    p.add_argument('entrada')
    p.add_argument('salida')
    a = p.parse_args()
    d = pathlib.Path(a.entrada).read_bytes()
    if d[:4] != b'NES\x1a':
        sys.exit('no es una ROM iNES')
    if (d[7] & 0x0C) == 0x08:
        sys.exit('cabecera NES 2.0: no está prevista')
    if d[6] & 0x04:
        sys.exit('con «trainer»: no está previsto')
    mapper = (d[6] >> 4) | (d[7] & 0xF0)
    if mapper != 45:
        sys.exit(f'mapper {mapper}: solo vale el 45')
    n16, n8c = d[4], d[5]
    prg = bytearray(d[16:16 + n16 * 0x4000])
    chr_ = d[16 + len(prg):16 + len(prg) + n8c * 0x2000]
    if len(chr_) != n8c * 0x2000:
        sys.exit('el archivo es más corto de lo que dice la cabecera')
    if not 0x80000 < len(prg) <= 0x200000 or len(prg) & (len(prg) - 1):
        sys.exit(f'PRG de {len(prg) // 1024} KiB: tiene que ser de 1 o 2 MiB')

    # el bucle que copia el lanzador
    sitios = []
    for i in range(len(prg) - 30):
        if (prg[i] == 0xBD and prg[i + 3:i + 9] == bytes([0x9D, 0x00, 0x06, 0xE8, 0xD0, 0xF7])):
            sitios.append(i)
    if len(sitios) != 1:
        sys.exit(f'no encuentro un solo bucle que copie el lanzador a $0600 ({len(sitios)})')
    i = sitios[0]
    banco = i & ~0x1FFF                           # el banco de 8 KiB del bucle (en el menú, en $C000 o $E000)
    cpu = 0xC000 if (i & 0x1FFF) + 0xC000 < 0xE000 else 0xE000   # dónde lo ve la CPU: se deduce del operando
    src = prg[i + 1] | prg[i + 2] << 8
    base = src & 0xE000                           # ventana de 8 KiB del lanzador (la misma que la del bucle)
    if src - base + 256 > 0x2000:
        sys.exit('el lanzador cruza el final del banco')
    lanz = prg[banco + (src - base):banco + (src - base) + len(LANZADOR)]
    if bytes(lanz) != LANZADOR:
        sys.exit(f'el lanzador (${src:04X}) no es el esperado')
    # la tabla de juegos: tras el bucle de $1E, LDA $0E / ASL / ASL / ASL / TAX / LDY #0 / LDA tabla,X / STA $0016,Y
    pat = bytes([0xA5, 0x0E, 0x0A, 0x0A, 0x0A, 0xAA, 0xA0, 0x00, 0xBD])
    j = prg.find(pat, i, i + 64)
    if j < 0 or prg[j + 11:j + 14] != bytes([0x99, 0x16, 0x00]):
        sys.exit('no encuentro la tabla de juegos')
    tabla = prg[j + 9] | prg[j + 10] << 8
    if tabla & 0xE000 != base:
        sys.exit('la tabla de juegos no está en el banco del lanzador')

    # sitio para la copia: 256 bytes a cero, alineados, con 256 a cero antes y 512 después
    hueco = None
    for o in range(0x1F00 - 0x200, 0xFF, -0x100):
        if not any(prg[banco + o - 0x100:banco + o + 0x200]):
            hueco = o
            break
    if hueco is None:
        sys.exit('no hay 256 bytes libres en el banco del lanzador')
    nuevo = base + hueco

    vuelta = LANZ_RAM + VUELTA
    copia = bytearray(LANZADOR[:FINAL])
    copia += bytes([0x4C, (LANZ_RAM + PETICION) & 0xFF, (LANZ_RAM + PETICION) >> 8])   # JMP a la petición
    copia += bytes(PETICION - len(copia))                                             # (relleno)
    copia += bytes([0xA9, vuelta & 0xFF, 0x8D, 0xF2, 0x5F,     # $5FF2/$5FF3 = la vuelta
                    0xA9, vuelta >> 8, 0x8D, 0xF3, 0x5F,
                    0x8D, 0xF1, 0x5F,                          # $5FF1: el OS carga el trozo de $8000
                    0x6C, 0xFC, 0xFF])                         # JMP ($FFFC): ya en el modo OS
    assert len(copia) == VUELTA
    copia += LANZADOR[FINAL:]                                  # lo que hacía: LDA $16,X / BNE / JMP ($0001) / ...
    assert len(copia) <= 256
    prg[banco + hueco:banco + hueco + len(copia)] = copia
    prg[i + 1] = nuevo & 0xFF
    prg[i + 2] = nuevo >> 8

    # la tabla: R1 sin los bits de página que no caben en la PRG
    paginas = len(prg) // 0x2000
    t = banco + (tabla - base)
    juegos = []
    for k in range(32):
        e = prg[t + 8 * k:t + 8 * k + 8]
        if len(e) < 8 or not any(e):
            break
        r1 = e[2] & (paginas - 1)
        juegos.append((k, e[2], r1, r1 >> 6))
        prg[t + 8 * k + 2] = r1
    if not juegos:
        sys.exit('la tabla de juegos está vacía')

    # la CHR: el 114.RBF ve 512 KiB (páginas de 1 KiB de 9 bits; la 8 es R2 D4). Lo de encima solo se puede quitar si
    # ningún juego de la tabla pone R2 D5-D7 dentro de la CHR (las páginas 9 en adelante)
    quitados = 0
    if len(chr_) > 0x80000:
        alto = 0
        for b in range(9, (len(chr_) // 0x400 - 1).bit_length()):
            alto |= 1 << (b - 4)
        usan = [k for k in range(len(juegos)) if prg[t + 8 * k + 3] & alto]
        if usan:
            sys.exit(f'los juegos {usan} usan la CHR por encima de 512 KiB: el 114.RBF no lo admite')
        quitados = sum(1 for x in chr_[0x80000:] if x)
        chr_ = chr_[:0x80000]

    cab = bytearray(d[:16])
    cab[5] = len(chr_) // 0x2000
    pathlib.Path(a.salida).write_bytes(bytes(cab) + bytes(prg) + chr_)
    print(f'{a.salida}: mapper 45, PRG {len(prg) // 1024} KiB, CHR {len(chr_) // 1024} KiB')
    if quitados:
        print(f'  CHR: fuera lo que pasa de 512 KiB ({quitados} bytes distintos de cero que ningún juego de la tabla ve)')
    print(f'  lanzador ${src:04X} -> copia parcheada en ${nuevo:04X} (bucle en ${cpu + (i & 0x1FFF):04X})')
    for k, r0, r1, tr in juegos:
        print(f'  juego {k}: R1 ${r0:02X} -> ${r1:02X} (trozo {tr})')


if __name__ == '__main__':
    main()
