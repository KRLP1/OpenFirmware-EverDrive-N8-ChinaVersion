#!/usr/bin/env python3
"""unif_a_nes.py ENTRADA SALIDA.nes — Convierte un multijuego COOLBOY en UNIF (MAPR "COOLBOY") a NES 2.0 (mapper 268,
submapper 0) para el multijuego del 111.RBF (docs/multijuego.md), y parchea su lanzador.

Por qué el parche. El menú copia un lanzador a la RAM ($0200) y lo ejecuta: escribe los registros de fuera (X0-X3) del
trozo de los gráficos y copia la CHR-RAM leyendo la ROM en $8000-$9FFF desde la RAM. Esas lecturas son de datos: si van
a un trozo de 512 KiB que no está en la SRAM, la FPGA no puede volver al OS (solo lo hace con un opcode). El parche hace
que el lanzador pida ese trozo antes de leerlo: en la primera vuelta del bucle de la CHR, justo después de elegir el
banco (STA $8001), escribe la dirección de vuelta en $5FF2/$5FF3, escribe $5FF1 y salta por JMP ($FFFC) al OS, que carga
el trozo y sigue en esa dirección con la RAM y los registros como estaban. El salto al juego (en otro trozo) es un opcode
y la FPGA lo resuelve sola.

Cómo:
  - se busca en la PRG el bucle que copia el lanzador (LDX #0 / LDA lanzador,X / STA $0200,X / INX / BNE / JMP $0200);
  - se comprueba que el lanzador es el esperado (los X0-X3 desde $0114-$0117 y el STA $8001 de la CHR en $0229) y que su
    final ($02E7-$02FF, 25 bytes de la copia) no lo usa;
  - en el hueco a cero del final del banco fijo ($E000-$FFFF del trozo 0, antes de los vectores) va `instalar`: copia
    la ayuda a $02E7, cambia el STA $8001 de $0229 por JSR $02E7 y salta a $0200; el JMP $0200 del menú pasa a
    JMP instalar.
La ROM resultante solo funciona en el N8 con el 111.RBF (en un emulador, $5FF1 no hace nada y el JMP ($FFFC) reinicia).
"""
import argparse, pathlib, struct, sys

LANZ_RAM = 0x0200
AYUDA_RAM = 0x02E7               # los 25 últimos bytes de la copia del lanzador (no los usa)
SITIO = 0xFF60                   # `instalar` en el banco fijo del trozo 0 (hueco a cero hasta $FFF9)


def unif(datos):
    if datos[:4] != b'UNIF':
        sys.exit('no es un UNIF')
    i, trozos = 32, {}
    while i + 8 <= len(datos):
        cid = datos[i:i + 4].decode('latin-1')
        n = struct.unpack_from('<I', datos, i + 4)[0]
        trozos[cid] = datos[i + 8:i + 8 + n]
        i += 8 + n
    return trozos


def main():
    p = argparse.ArgumentParser()
    p.add_argument('entrada')
    p.add_argument('salida')
    a = p.parse_args()
    t = unif(pathlib.Path(a.entrada).read_bytes())
    mapr = t.get('MAPR', b'').split(b'\0')[0].decode('latin-1')
    if mapr != 'COOLBOY':
        sys.exit(f'MAPR "{mapr}": solo vale COOLBOY')
    prg = bytearray(b''.join(t[f'PRG{c:X}'] for c in range(16) if f'PRG{c:X}' in t))
    chr_ = b''.join(t[f'CHR{c:X}'] for c in range(16) if f'CHR{c:X}' in t)
    if chr_:
        sys.exit('con CHR-ROM: no está previsto (el COOLBOY usa CHR-RAM)')
    if len(prg) % 0x4000 or not 0x80000 < len(prg) <= 0x2000000:
        sys.exit(f'PRG de {len(prg)} bytes: tiene que ser de más de 512 KiB y hasta 32 MiB, en bancos de 16 KiB')

    # El trozo 0 al encender: $C000-$DFFF = banco 8 KiB $3E y $E000-$FFFF = $3F (registros a cero)
    def ofs(dir_cpu):
        return (0x3E << 13) + (dir_cpu - 0xC000)

    alto = bytes(prg[ofs(0xC000):ofs(0xC000) + 0x4000])
    patron = bytes([0xA2, 0x00, 0xBD])
    copia = None
    for i in range(len(alto) - 14):
        if alto[i:i + 3] == patron and alto[i + 5:i + 14] == bytes([0x9D, 0x00, 0x02, 0xE8, 0xD0, 0xF7, 0x4C, 0x00, 0x02]):
            copia = 0xC000 + i
            lanz = alto[i + 3] | alto[i + 4] << 8
            break
    if copia is None:
        sys.exit('no encuentro el bucle que copia el lanzador a $0200')
    jmp = copia + 11                                # el JMP $0200
    l = prg[ofs(lanz):ofs(lanz) + 0x100]
    esperado = {0x00: bytes([0xAD, 0x14, 0x01, 0x8D, 0x00, 0x60]),
                0x1D: bytes([0xA9, 0x06, 0x8D, 0x00, 0x80, 0xAD, 0x1C, 0x01, 0x18, 0x6D, 0x11, 0x01, 0x8D, 0x01, 0x80]),
                0x77: bytes([0xB1, 0xC3, 0x8D, 0x07, 0x20]),
                0xE3: bytes([0x4C, 0x00, 0x01, 0x60])}
    for o, b in esperado.items():
        if bytes(l[o:o + len(b)]) != b:
            sys.exit(f'el lanzador (${lanz:04X}) no es el esperado en +${o:02X}')
    hueco = prg[ofs(SITIO):ofs(0xFFFA)]
    if any(hueco):
        sys.exit(f'${SITIO:04X}-$FFF9 no está libre en el banco fijo')

    vuelta = AYUDA_RAM + 24                          # el RTS de la ayuda
    ayuda = bytes([0x8D, 0x01, 0x80,                 # STA $8001   (lo que había)
                   0xAD, 0x11, 0x01,                 # LDA $0111   (primera vuelta del bucle de la CHR)
                   0xD0, 0x10,                       # BNE rts
                   0xA9, vuelta & 0xFF, 0x8D, 0xF2, 0x5F,   # $5FF2/$5FF3 = la vuelta (el RTS)
                   0xA9, vuelta >> 8, 0x8D, 0xF3, 0x5F,
                   0x8D, 0xF1, 0x5F,                 # $5FF1: el OS carga el trozo de $8000
                   0x6C, 0xFC, 0xFF,                 # JMP ($FFFC): ya en el modo OS
                   0x60])                            # RTS
    assert len(ayuda) == 25 and AYUDA_RAM + len(ayuda) == 0x0300
    a_dir = SITIO + 30                               # la ayuda, en la ROM, detrás de `instalar`
    instalar = bytes([0xA2, 24,                       # LDX #24
                      0xBD, a_dir & 0xFF, a_dir >> 8,  # LDA ayuda,X
                      0x9D, AYUDA_RAM & 0xFF, AYUDA_RAM >> 8,   # STA $02E7,X
                      0xCA, 0x10, 0xF7,               # DEX / BPL
                      0xA9, 0x20, 0x8D, 0x29, 0x02,   # $0229 = JSR $02E7
                      0xA9, AYUDA_RAM & 0xFF, 0x8D, 0x2A, 0x02,
                      0xA9, AYUDA_RAM >> 8, 0x8D, 0x2B, 0x02,
                      0x4C, 0x00, 0x02,               # JMP $0200
                      0xEA])                          # (relleno hasta +30)
    assert len(instalar) == 30
    bloque = instalar + ayuda
    assert SITIO + len(bloque) <= 0xFFFA
    prg[ofs(SITIO):ofs(SITIO) + len(bloque)] = bloque
    prg[ofs(jmp) + 1] = SITIO & 0xFF
    prg[ofs(jmp) + 2] = SITIO >> 8

    # Cabecera NES 2.0: mapper 268 (= $10C), submapper 0, CHR-RAM de 8 KiB, PRG-RAM de 8 KiB, sin pila
    n16 = len(prg) // 0x4000
    cab = bytearray(16)
    cab[0:4] = b'NES\x1a'
    cab[4] = n16 & 0xFF
    cab[5] = 0
    cab[6] = (268 & 0x0F) << 4                      # mirroring del mapper (MIRR 5)
    cab[7] = (268 & 0xF0) | 0x08                    # NES 2.0
    cab[8] = (0 << 4) | (268 >> 8)                  # submapper 0, mapper 11-8
    cab[9] = n16 >> 8                               # PRG: bits 11-8 del número de bancos
    cab[10] = 0x07                                  # PRG-RAM de 8 KiB (sin pila)
    cab[11] = 0x07                                  # CHR-RAM de 8 KiB
    pathlib.Path(a.salida).write_bytes(bytes(cab) + bytes(prg))
    print(f'{a.salida}: NES 2.0, mapper 268, PRG {len(prg) // 1024} KiB ({n16} bancos), CHR-RAM; lanzador en '
          f'${lanz:04X} (copia en ${copia:04X}), parche en ${SITIO:04X}')


if __name__ == '__main__':
    main()
