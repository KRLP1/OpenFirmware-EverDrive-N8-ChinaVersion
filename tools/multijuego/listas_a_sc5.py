#!/usr/bin/env python3
"""listas_a_sc5.py — Perfil con listas de la caché del 117.RBF (MMC5 grande), OpenFirmware 1.3.0.64. GPL-3.0-or-later.

  listas_a_sc5.py DATOS.json ROM.nes SALIDA.sc5

En cada parada el OS (mj_ovl.s: c5_listas) lee unas variables de la RAM del juego (las claves: el luchador de cada jugador,
el escenario, el nivel) y carga de una vez todas las páginas de la lista de cada una, más las de la lista común; el reloj
no las saca mientras toquen. Una página puede estar en varias listas.

DATOS.json (páginas de 8 KiB; "prg" 0-127, "chr" 0-127):
  {"cuando": {"dir": "0x46", "valores": [32, 11]},          solo con esa variable en uno de esos valores (opcional)
   "aprender": false,                                       lo que falte se apunta en la lista de la última clave
   "fija": false,                                           la caché del principio es siempre "inicial" (no se guarda)
   "exclusiva": false,                                      la primera clave que da una lista es la única que cuenta
   "comun": {"prg": [...], "chr": [...]},
   "claves": [{"dir": "0x59", "mascara": "0x1F", "listas": {"0": {"prg": [...], "chr": [...]}, ...}},
              {"dir": "0x5A", "mascara": "0x1F", "como": 0}, ...],     las mismas listas que otra clave
   "inicial": {"prg": [...], "chr": [...]}}                 la caché al lanzar, por orden (hasta 63 y 64)

Archivo: el sector 0 como siempre (N8C5, +16 la página de cada hueco) con +8 = 'T' y, en +400, la descripción; las
listas (32 bytes cada una, un bit por página; PRG y luego CHR) desde el sector 1, 16 por sector. Tiene que caber en el
primer clúster (hasta 7 sectores: 112 listas).

Las variables son de la RAM de la consola ($0001-$07FF) o, desde la 1.3.0.74, de los primeros 8 KiB de la WRAM ($6000-$7FFF).
El 117.RBF para cuando un registro de banco apunta a una página que no está, aunque no se lea: las listas tienen que llevar
las páginas apuntadas, no solo las leídas. Con 59 páginas o más por lado (común + claves), las listas solo se cargan al
cambiar de lista; se aprende hasta 56.
"""
import json
import pathlib
import sys


def ent(x):
    return int(x, 0) if isinstance(x, str) else int(x)


def lista(d):
    b = bytearray(32)
    for lado, des in (('prg', 0), ('chr', 16)):
        for p in d.get(lado, []):
            if not 0 <= p < 128:
                sys.exit(f'página {lado} {p} fuera de 0-127')
            b[des + (p >> 3)] |= 1 << (p & 7)
    return bytes(b)


def hacer(datos, rom):
    if rom[:4] != b'NES\x1a' or (rom[6] >> 4 | rom[7] & 0xF0) != 5:
        sys.exit('la ROM no es iNES con el mapper 5')
    prg16, chr8 = rom[4], rom[5]
    listas = [lista(datos.get('comun', {}))]
    pl = bytearray(32)
    claves = datos['claves']
    if not 1 <= len(claves) <= 4:
        sys.exit('de 1 a 4 claves')
    pl[0], pl[1], pl[2] = len(claves), 0, (0x80 if datos.get('aprender') else 0) | (0x40 if datos.get('fija') else 0)
    pl[7] = 0x80 if datos.get('exclusiva') else 0
    if 'cuando' in datos:
        d = ent(datos['cuando']['dir'])
        v = [ent(x) for x in datos['cuando']['valores']]
        pl[3], pl[4], pl[5], pl[6] = d & 255, d >> 8, v[0], v[-1]
    primeras = []
    for i, c in enumerate(claves):
        if 'como' in c:
            primera, n = primeras[c['como']]
        else:
            n = max(map(int, c['listas'])) + 1
            primera = len(listas)
            listas += [lista(c['listas'].get(str(k), {})) for k in range(n)]
        primeras.append((primera, n))
        d = ent(c['dir'])
        if not (0 < d < 0x800 or 0x6000 <= d < 0x8000):
            sys.exit('las claves están en la RAM de la consola ($0001-$07FF) o en la WRAM ($6000-$7FFF)')
        pl[8 + 5 * i:13 + 5 * i] = bytes((d & 255, d >> 8, ent(c.get('mascara', 255)), primera, n))
    sect = (len(listas) + 15) // 16
    if sect > 7:
        sys.exit(f'{len(listas)} listas: caben 112')
    s0 = bytearray(512)
    s0[:6] = b'N8C5' + bytes((prg16, chr8))
    s0[8] = ord('T')
    s0[16:144] = b'\xff' * 128
    ini = datos.get('inicial', {})
    ult = prg16 * 2 - 1
    for h, p in enumerate([p for p in ini.get('prg', []) if p != ult][:63]):
        s0[16 + h] = p
    s0[16 + 63] = ult
    for h, p in enumerate(ini.get('chr', [])[:64]):
        s0[80 + h] = 0x80 | p
    s0[400:432] = pl
    return bytes(s0) + b''.join(listas).ljust(sect * 512, b'\0'), listas


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    b, listas = hacer(json.loads(pathlib.Path(sys.argv[1]).read_text()), pathlib.Path(sys.argv[2]).read_bytes())
    pathlib.Path(sys.argv[3]).write_bytes(b)
    print(f'{sys.argv[3]}: {len(b)} bytes, {len(listas)} listas')


if __name__ == '__main__':
    main()
