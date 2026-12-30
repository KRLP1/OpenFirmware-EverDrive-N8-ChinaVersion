#!/usr/bin/env python3
"""hacer.py SALIDA — ensambla chips.s con ca65 y deja SALIDA/chips.nsfe y SALIDA/chips.nsf (los seis chips de expansión:
124.RBF). GPL-3.0-or-later, código propio."""
import pathlib, re, subprocess, sys

aqui, sal = pathlib.Path(__file__).resolve().parent, pathlib.Path(sys.argv[1])
sal.mkdir(parents=True, exist_ok=True)
subprocess.run(['ca65', aqui / 'chips.s', '-o', sal / 'chips.o'], check=True)
subprocess.run(['ld65', '-C', aqui / 'chips.cfg', '-Ln', sal / 'chips.lbl', '-o', sal / 'chips.bin', sal / 'chips.o'], check=True)
eti = {n: int(d, 16) for d, n in re.findall(r'al (\w+) \.(\w+)', (sal / 'chips.lbl').read_text())}
datos = (sal / 'chips.bin').read_bytes()
PISTAS = [('Los seis por turno', 60), ('VRC6', 5), ('VRC7', 5), ('FDS', 5), ('MMC5', 5), ('Namco 163', 5), ('Sunsoft 5B', 5), ('Los seis a la vez', 10)]
TEXTOS = ('Un la en cada chip', 'OpenFirmware N8', '2026 GPL-3.0-or-later')
w = lambda *v: b''.join(x.to_bytes(2, 'little') for x in v)
dirs = w(0x8000, eti['init'], eti['play'])
(sal / 'chips.nsf').write_bytes(b'NESM\x1a' + bytes([1, len(PISTAS), 1]) + dirs + b''.join(t.encode().ljust(32, b'\0') for t in TEXTOS)
                                + w(16639) + bytes(8) + w(19997) + bytes([0, 0x3F]) + bytes(4) + datos)
trozo = lambda n, d: len(d).to_bytes(4, 'little') + n + d
(sal / 'chips.nsfe').write_bytes(
    b'NSFE' + trozo(b'INFO', dirs + bytes([0, 0x3F, len(PISTAS), 0])) + trozo(b'auth', b'\0'.join(t.encode() for t in TEXTOS) + b'\0hacer.py\0')
    + trozo(b'time', b''.join((s * 1000).to_bytes(4, 'little') for _, s in PISTAS)) + trozo(b'tlbl', b''.join(n.encode() + b'\0' for n, _ in PISTAS))
    + trozo(b'DATA', datos) + trozo(b'NEND', b''))
