#!/usr/bin/env python3
"""sellar_os.py OS.BIN os.lbl — Escribe el id de compilación en OS.BIN (GPL-3.0-or-later, código propio).

El id es el CRC32 de todo el archivo con los campos del id a cero. Se escribe (4 bytes, byte bajo primero) en la
constante `id_compilacion` de la imagen de 32 KiB (overlay.s; su dirección sale del archivo de etiquetas de ld65, -Ln) y
en la cabecera "N8OV" de cada ranura de overlay de la cola (offset de archivo id x 4096 + 5). ovl_cargar compara los dos:
un OS.BIN en la tarjeta de otra compilación no se ejecuta. Reproducible: la misma compilación da el mismo id."""
import re
import sys
import zlib

TAM = 0xE000                    # 56 KiB: [24 KiB de overlays][32 KiB de imagen]
RANURAS = 6
RANURA = 0x1000


def campos(d, lbl):
    """Los desplazamientos de los campos del id: la constante de la imagen y la cabecera de cada ranura."""
    m = re.search(r'^al\s+([0-9A-Fa-f]+)\s+\.id_compilacion\s*$', lbl, re.M)
    if not m:
        sys.exit('sellar_os: no está id_compilacion en el archivo de etiquetas')
    res = [len(d) - 0x10000 + int(m.group(1), 16)]
    for i in range(RANURAS):
        if d[i * RANURA:i * RANURA + 4] == b'N8OV':
            res.append(i * RANURA + 5)
    return res


def id_compilacion(d, desp):
    z = bytearray(d)
    for o in desp:
        z[o:o + 4] = bytes(4)
    return zlib.crc32(bytes(z)) & 0xFFFFFFFF


if __name__ == '__main__':
    d = bytearray(open(sys.argv[1], 'rb').read())
    if len(d) != TAM:
        sys.exit(f'sellar_os: OS.BIN mide {len(d)} bytes y tendría que medir {TAM}')
    desp = campos(d, open(sys.argv[2]).read())
    crc = id_compilacion(d, desp)
    for o in desp:
        d[o:o + 4] = crc.to_bytes(4, 'little')
    open(sys.argv[1], 'wb').write(d)
    print(f'{sys.argv[1]}: id de compilación {crc:08X} ({len(desp) - 1} overlays)')
