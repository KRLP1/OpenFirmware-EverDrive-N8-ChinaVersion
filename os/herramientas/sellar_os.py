#!/usr/bin/env python3
"""sellar_os.py OS.BIN os.lbl — Escribe el id de compilación en OS.BIN (GPL-3.0-or-later, código propio).

El id es el CRC32 de todo el archivo con los campos del id a cero. Se escribe (4 bytes, byte bajo primero) en la
constante `id_compilacion` de la imagen de 32 KiB (overlay.s; su dirección sale del archivo de etiquetas de ld65, -Ln) y
en la cabecera "N8OV" de cada ranura de overlay de la cola (offset de archivo id x 4096 + 5). ovl_cargar compara los dos:
un OS.BIN en la tarjeta de otra compilación no se ejecuta. Reproducible: la misma compilación da el mismo id.

Con un tercer argumento, EDFC/OSX.BIN (1.3.0.59: las ranuras 6, 7 y, desde la 1.3.0.73, 8, y 9: 16 KiB): el CRC32 es el de los dos archivos seguidos
(con los campos a cero) y se escribe también en la cabecera de sus ranuras."""
import re
import sys
import zlib

TAM = 0xE000                    # 56 KiB: [24 KiB de overlays][32 KiB de imagen]
RANURAS = 6
RANURA = 0x1000
TAM_X = 0x4000                  # OSX.BIN: cuatro ranuras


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
    x = bytearray(open(sys.argv[3], 'rb').read()) if len(sys.argv) > 3 else bytearray()
    if x and len(x) != TAM_X:
        sys.exit(f'sellar_os: OSX.BIN mide {len(x)} bytes y tendría que medir {TAM_X}')
    desp_x = [TAM + i * RANURA + 5 for i in range(len(x) // RANURA) if x[i * RANURA:i * RANURA + 4] == b'N8OV']
    t = d + x
    crc = id_compilacion(t, desp + desp_x)
    for o in desp + desp_x:
        t[o:o + 4] = crc.to_bytes(4, 'little')
    open(sys.argv[1], 'wb').write(t[:TAM])
    if x:
        open(sys.argv[3], 'wb').write(t[TAM:])
    print(f'{sys.argv[1]}: id de compilación {crc:08X} ({len(desp) - 1 + len(desp_x)} overlays)')
