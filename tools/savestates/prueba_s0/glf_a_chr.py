#!/usr/bin/env python3
"""fuente.glf del OS (224 glifos de 8 bytes, 1 bit por píxel, desde $20) -> CHR de 8 KiB: tile = código del carácter."""
import sys
glf = open(sys.argv[1], "rb").read()
chr_ = bytearray(0x2000)
for i in range(len(glf) // 8):
    c = 0x20 + i
    chr_[c * 16:c * 16 + 8] = glf[i * 8:i * 8 + 8]
open(sys.argv[2], "wb").write(chr_)
