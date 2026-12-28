#!/usr/bin/env python3
"""hacer.py FUENTE.CHR FIJO5.BIN FIJO53.BIN — monta PRUEBA_117_MMC5.nes y PRUEBA_113_M53.nes (pg.s). GPL-3.0-or-later."""
import sys
chr_, f5, f53 = (open(n, 'rb').read() for n in sys.argv[1:4])
assert len(chr_) == 8192 and len(f5) == len(f53) == 16384


def datos(b):
    return bytes((b + 7 * p + i) & 255 for p in range(64) for i in range(256))


def cab(prg16, chr8, mapper, n2=bytes(4)):
    return (b'NES\x1a' + bytes([prg16, chr8, (mapper & 15) << 4 | 2 * (mapper == 5), mapper & 0xF0 | 8]) + n2 + bytes(4))


gfx = b''
for k in range(128):                            # los tiles 1 y 2: el número del banco
    c = bytearray(chr_)
    for t, n in ((1, k >> 4), (2, k & 15)):
        o = ord('0123456789ABCDEF'[n]) * 16
        c[t * 16:t * 16 + 16] = chr_[o:o + 16]
    gfx += c
open('PRUEBA_117_MMC5.nes', 'wb').write(cab(64, 128, 5, bytes([0, 0, 0x90, 0])) + b''.join(datos(k) + f5 for k in range(32)) + gfx)
prg = datos(0) + f53 + b''.join(f53 if k & 7 == 7 else datos(k) for k in range(64))
open('PRUEBA_113_M53.nes', 'wb').write(cab(66, 0, 53, bytes([0, 0, 0, 7])) + prg)
