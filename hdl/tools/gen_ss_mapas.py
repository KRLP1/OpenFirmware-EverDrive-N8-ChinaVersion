#!/usr/bin/env python3
"""gen_ss_mapas.py — genera los vectores de hdl/sim/tb_ss_mapas.v (save states, fase 3) desde tools/bios/ss_mapas.py.

Para cada mapper admitido (y cada variante de configuración que cambia su comportamiento):
  1. lanza el juego, hace escrituras al azar en las direcciones de sus registros y comprueba que la exportación del HDL
     ($43E8-$43EF y $43D8-$43DF, leída dentro del gancho) es la del modelo;
  2. escribe más cosas al azar (el estado que tendría el juego al cargar) y repite las escrituras de reposición
     (ss_mapas.reponer: la tabla del OS y el código especial del MMC1/MMC3): la exportación vuelve a ser la guardada.
Uso: gen_ss_mapas.py salida.vh      GPL-3.0-or-later.
"""
import os
import random
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools', 'bios'))
import ss_mapas  # noqa: E402

# direcciones donde escribir (dirección, máscara del dato) por mapper; None = cualquier dato
P_ROM = [(0x8000, None), (0xC123, None), (0xFFF0, None)]
P_MMC3 = [(0x8000, 0xC7), (0x8001, None), (0xA000, 0x01), (0xA001, 0xC0), (0xC000, None), (0xC001, None),
          (0xE000, None), (0xE001, None)]
DIRS = {
    2: P_ROM, 180: P_ROM, 3: P_ROM, 185: P_ROM, 7: P_ROM,
    1: [(0x8000, 0x01), (0xA000, 0x01), (0xC000, 0x01), (0xE000, 0x01), (0x8000, 0x80), (0x9FFF, 0x01)],
    4: P_MMC3, 118: P_MMC3,
    37: P_MMC3 + [(0x6000, None), (0x7FFF, None)], 47: P_MMC3 + [(0x6000, None)],
    115: P_MMC3 + [(0x6000, None), (0x6001, None), (0x4100, None)],
    189: P_MMC3 + [(0x4120, None), (0x6000, None), (0x7123, None)],
    11: [(0x8000, None), (0x8001, None), (0xFFFF, None)],
    66: [(0x8000, None), (0x9234, None)],
    79: [(0x4100, None), (0x5100, None), (0x5F00, None), (0x4F00, None)],
    113: [(0x4100, None), (0x5100, None), (0x5F00, None)],
    87: [(0x6000, None), (0x7FFF, None)], 184: [(0x6000, None), (0x7FFF, None)], 140: [(0x6000, None), (0x7FFF, None)],
    86: [(0x6000, None), (0x6FFF, None), (0x7000, None)],
    70: [(0x8000, None), (0xC000, None)], 152: [(0x8000, None), (0xC000, None)], 148: [(0x8000, None), (0xC000, None)],
    71: [(0xC000, None), (0xFFFF, None), (0x9000, None), (0x9FFF, None), (0x8000, None), (0xA000, None)],
    232: [(0x8000, None), (0xBFFF, None), (0xC000, None), (0xFFFF, None)],
    34: [(0x8000, None), (0x7FFD, None), (0x7FFE, None), (0x7FFF, None)],
    206: [(0x8000, None), (0x8001, None), (0x9FFE, None), (0xE001, None)],
    33: [(0x8000 | i, None) for i in range(4)] + [(0xA000 | i, None) for i in range(4)] + [(0xC000, None), (0xE000, None)],
    48: [(0x8000 | i, None) for i in range(4)] + [(0xA000 | i, None) for i in range(4)] +
        [(0xC000 | i, None) for i in range(4)] + [(0xE000, None)],
}
# fase 3b ('P', dirección) = una lectura de la PPU (los latches del MMC2/MMC4)
_VRC = [((p << 12) | lo, None) for p in range(8, 16) for lo in (0, 1, 2, 4, 8, 0x40, 0x80, 3, 5, 0x0A, 0x42, 0x84, 0xC6, 0x0F)]
DIRS.update({
    9: [(0xA000 + 0x1000 * i, None) for i in range(6)] + [('P', 0x0FD8), ('P', 0x0FE8), ('P', 0x1FD8), ('P', 0x1FE8),
                                                          ('P', 0x0FDC), ('P', 0x1FEB), ('P', 0x0123)],
    21: _VRC, 22: _VRC, 23: _VRC, 25: _VRC,
    18: [((p << 12) | i, None) for p in range(8, 16) for i in range(4)],
    69: [(0x8000, 0x0F), (0x9FFF, None), (0xA000, None), (0xBFFF, None)],
    210: [(0x8000 + 0x800 * i, None) for i in range(8)] + [(0xC000, None), (0xE000, None), (0xE800, None), (0xF000, None)],
    16: [(0x8000 + i, None) for i in range(13)] + [(0x6000 + i, None) for i in range(13)] + [(0xFFF8, None)],
    153: [(0x8000 + i, None) for i in range(14)],
    157: [(0x8000 + i, None) for i in range(14)] + [(0x6008, None), (0x6009, None), (0x600A, None)],   # ($6000: nada)
    159: [(0x8000 + i, None) for i in range(14)] + [(0x6008, None), (0x6009, None), (0x600A, None)],
    64: [(0x8000, None), (0x8001, None), (0xA000, None), (0xC000, None), (0xC001, None), (0xE000, None), (0xE001, None)],
})
# fase 4a: VRC6 ($8000-$FFFF con las dos líneas bajas: PRG, sonido, modo, CHR, IRQ) y VRC7 (los puertos del sonido $9010/$9030,
# $E000 casi siempre sin silencio, las líneas A3/A4/A5 de los registros)
_VRC6 = [((p << 12) | lo, None) for p in range(8, 16) for lo in (0, 1, 2, 3)]
_VRC7 = [((p << 12) | lo, None) for p in range(8, 16) for lo in (0, 8, 0x10, 0x18, 0x20, 0x28)]
_VRC7 += [(0x9010, 0x7F)] * 8 + [(0x9030, None)] * 8 + [(0xE000, 0x83)] * 3 + [(0xE000, 0xC3), (0x9010, 0x3F), (0x9038, None)]
DIRS.update({24: _VRC6, 26: _VRC6, 85: _VRC7})
# fase 4b. Un tercer elemento: bits que siempre van a 1 (lo que el modelo no simula se deja quieto: las envolventes del FDS
# fijas o tan lentas que no dan un paso, su modulador parado, los pulsos del MMC5 sin contador de longitud y su PCM sin leer de la ROM)
DIRS[19] = ([(0x4800, None)] * 12 + [(0x5000, None), (0x5800, None), (0xF800, None), (0xF800, None, 0x80)] +
            [(0x8000 + 0x800 * i, None) for i in range(15)])
DIRS[5] = ([(0x5100 + i, None) for i in list(range(8)) + list(range(0x13, 0x18))] + [(0x5120 + i, None) for i in range(12)] * 2 +
           [(0x5130, None)] * 5 + [(0x5200 + i, None) for i in range(7)] +
           [(0x5000, None, 0x20), (0x5004, None, 0x20), (0x5002, None), (0x5006, None), (0x5003, None), (0x5007, None),
            (0x5010, 0x80), (0x5011, None, 1), (0x5011, None), (0x5015, None)])
DIRS[254] = ([(0x4040 + i, None) for i in range(0, 64, 3)] + [(0x4089, None), (0x4089, None, 0x80), (0x4089, None, 0x80)] +
             [(0x4088, None)] * 10 + [(0x4080, 0x40, 0x3F), (0x4084, 0x40, 0x3F), (0x4080, None, 0x80), (0x4082, None), (0x4083, None), (0x4084, None, 0x80), (0x4085, None),
             (0x4086, None), (0x4087, None, 0x80), (0x4087, None, 0x80), (0x408A, None, 0x80), (0x4020, None), (0x4021, None),
             (0x4022, None), (0x4023, None, 2), (0x4023, None, 3), (0x4025, None), (0x4210, None), (0x4212, None),
             (0x4213, None), (0x4214, None), (0x4215, None), (0x4216, None), (0x4219, None)])
# fase 5a
_PAG = [(0x8000 + 0x1000 * i, None) for i in range(8)]
DIRS.update({
    75: _PAG, 68: _PAG, 67: [(d + 0x800, k) for d, k in _PAG] + [(0xC800, None)] * 3 + [(0x8000, None), (0xC000, None)],
    32: [(0x8000, None), (0x9000, None), (0xA000, None)] + [(0xB000 + i, None) for i in range(8)],
    65: [(0x8000, None), (0xA000, None), (0xC000, None), (0x9000, None), (0x8001, None)] +
        [(0x9000 + i, None) for i in (1, 3, 4, 5, 6)] * 2 + [(0xB000 + i, None) for i in range(8)],
    80: [(0x7EF0 + i, None) for i in range(16)], 82: [(0x7EF0 + i, None) for i in range(16)],
    89: P_ROM, 72: P_ROM, 78: P_ROM,
})
DIRS[207], DIRS[93], DIRS[92] = DIRS[80], DIRS[89], DIRS[72]
# fase 5c
DIRS.update({119: P_MMC3, 94: P_ROM, 97: P_ROM + [(0xBFFF, None), (0x9000, None)], 188: P_ROM, 154: DIRS[206], 73: _PAG + [(0xC000, None), (0xD000, None)]})
# fase 5d
DIRS.update({77: P_ROM, 30: P_ROM + [(0xBFFF, None), (0xC000, None)]})
# fase 5e (en el 96, además, por dónde pasa la PPU)
DIRS.update({13: P_ROM, 28: [(0x5000, None), (0x5FFF, None), (0x4FFF, None), (0x6000, None)] + 2 * P_ROM,
             96: P_ROM + [('P', x) for x in (0x2000, 0x2123, 0x22C0, 0x2FFF, 0x0123, 0x1FFF, 0x3F00, 0x3100, 0x0000)]})
# fase 6a. ('L', dirección) = una lectura de la CPU
_r = random.Random(0x6A)
_AL = [(0x8000 | _r.randrange(0x8000), None) for _ in range(120)]        # los que guardan la dirección
DIRS.update({m_: _AL for m_ in (15, 58, 61, 200, 201, 202, 212, 213, 214, 216, 227, 229, 231, 242, 221)})
DIRS.update({m_: P_ROM for m_ in (107, 149, 177, 203, 60)})
DIRS.update({
    38: [(0x7000, None), (0x7FFF, None), (0x6FFF, None), (0x8000, None)], 101: [(0x6000, None), (0x7FFF, None), (0x5FFF, None), (0x8000, None)],
    145: [(0x4100, None), (0x5100, None), (0x7F00, None), (0x6100, None), (0x6000, None), (0x8100, None)],
    240: [(0x4020, None), (0x5000, None), (0x5FFF, None), (0x6000, None), (0x8000, None)],
    57: [(0x8000, None), (0x8800, None), (0xF7FF, None), (0xFFFF, None)],
    31: [(0x5000 + i, None) for i in range(8)] + [(0x5FF8 + i, None) for i in range(8)] + [(0x4FFF, None), (0x8000, None)],
    246: [(0x6000 + i, None) for i in range(8)] + [(0x67F8 + i, None) for i in range(8)] + [(0x6800, None), (0x7001, None), (0x8000, None)],
    51: [(0x6000, None), (0x7FFF, None), (0x8000, None), (0xA000, None), (0xC000, None), (0xDFFF, None), (0xE000, None)],
    108: [(0x8000 + 0x1000 * i, None) for i in range(8)] + [(0x9000, None), (0xB000, None)],
    164: [(0x5000, None), (0x5100, None), (0x5200, None), (0x5300, None), (0x5C00, None), (0x4F00, None), (0x8000, None)],
    171: [(0xF000, None), (0xF080, None), (0xFF7F, None), (0xFFFF, None), (0xE080, None)],
    175: [(0x8000, None), (0xA000, None), (0xA001, None), (0x8001, None), ('L', 0xFFFC), ('L', 0xFFFD)],
    190: [(0x8000, None), (0x9FFF, None), (0xC000, None), (0xDFFF, None)] + [(0xA000 + i, None) for i in range(4)] +
         [(0xE000 + i, None) for i in range(4)],
    244: P_ROM,
})
_SACHEN = [(0x4100, None), (0x4101, None), (0x5D00, None), (0x7F01, None), (0x6101, None), (0x4000 | 0x20, None), (0x8101, None)]
_TXC = [(0x4100, None)] * 4 + [(0x4101, None), (0x4102, None), (0x4102, None), (0x4103, None), (0x5D00, None), (0x4F02, None), (0x4220, None),
        (0x4300, None), (0x8000, None), (0xFFFF, None), (0x5000, None), ('L', 0x4100), ('L', 0x5D00), ('L', 0x4101), (0x6100, None)]
DIRS.update({m_: _SACHEN for m_ in (137, 138, 139, 141, 150, 243)})
DIRS.update({m_: _TXC for m_ in (36, 132, 136, 143, 147, 172, 173)})
DIRS.update({
    151: _PAG, 241: P_ROM, 228: _AL, 59: [(a_ & ~0x100, k_) for a_, k_ in _AL],
    133: [(0x4100, None), (0x5F00, None), (0xC100, None), (0xDFFF, None), (0x6100, None), (0x8100, None), (0x4020, None)],
    41: [(0x6000 | _r.randrange(0x800), None) for _ in range(30)] + [(0x8000, None)] * 20 + [(0x6800, None), (0x7007, None)],
    46: [(0x6000, None), (0x7FFF, None), (0x8000, None), (0xFFFF, None), (0x5FFF, None)],
    112: [(0x8000, None), (0xA000, None), (0x9FFE, None), (0xBFFE, None), (0xC000, None), (0xE000, None), (0xA001, None), (0x8001, None)],
    156: [(0xC000 + i, None) for i in range(21)] + [(0xC020, None), (0xC01F, None), (0x8000, None)],
    193: [(0x6000 + i, None) for i in range(4)] + [(0x7FFC + i, None) for i in range(4)] + [(0x8000, None)],
    234: [(0xFF80, 0xC0), (0xFF9F, None), (0xFFE8, None), (0xFFF7, None), (0xFFA0, None), (0xFFF8, None), (0xFFE7, None)],
    286: [(x + 0x400 * _r.randrange(4) + _r.randrange(0x400), None) for x in (0x8000, 0xA000) * 12] + [(0x9000, None), (0xB010, None), (0xC010, None)],
    319: [(0x6000, None), (0x6004, None), (0x7FFF, None), (0xE000, None), (0xFFF4, None), (0x8000, None), (0xC004, None)],
})
# fase 6b: los puertos del MMC3 y los de cada placa. ('S', escrituras) = varias seguidas (la selección de un registro y su dato);
# máscara 'D': el dato va en A7-A0 (250)
def _sel(a, b, extra=0):
    return [('S', [(a, 0xC0, i_ | extra), (b, None)]) for i_ in range(8)] * 2


_P = [(d_, None) for d_, _ in P_MMC3]
_M = _P + _sel(0x8000, 0x8001)
DIRS.update({m_: _M for m_ in (74, 191, 197, 198, 245, 192, 194, 195, 220)})
DIRS[182] = _P + _sel(0xA000, 0xC000)
DIRS.update({
    12: _M + [(0x4020, None), (0x5FFF, None), (0x4100, None), (0x401F, None), (0x6000, None)], 44: _M + [(0xA001, None)] * 4,
    45: _M + [(0x6000, 0xBF)] * 4 + [(0x7FFF, 0xBF), (0x6123, None), (0x5FFF, None)],
    49: _M + [(0xA001, 0x3F, 0x80)] * 3 + [(0x6000, None)] * 2 + [(0x7FFF, None), (0x5FFF, None)],
    52: _M + [(0xA001, 0x3F, 0x80)] * 3 + [(0x6000, 0x7F)] * 3 + [(0x7FFF, 0x7F), (0x7ABC, None), (0x5FFF, None)],
    134: _M + [(0x6001, None), (0x7FFF, None), (0x6001, None), (0x6000, None)],
    187: _M + [(0x5000, None), (0x6000, None), (0x5001, None), (0x6001, None)],
    196: [(a_ | b_, None) for a_ in (0x8000, 0xA000, 0xC000, 0xE000) for b_ in (0, 1, 2, 4, 8)] + _sel(0x8000, 0x8004) + [(0x6000, None), (0x6FFF, None), (0x7000, None)],
    199: _M + _sel(0x8000, 0x8001, 8), 205: _M + [(0x6000, None), (0x7FFF, None), (0x5FFF, None)],
    238: _M + [(0x4020, None), (0x401F, None), (0x4016, None), (0x7FFF, None), (0x5000, None)], 249: _M + [(0x5000, None), (0x5000, None), (0x5001, None)],
    250: [(0x8000 | _r.randrange(0x8000), None) for _ in range(60)] + 3 * [('S', [(0x8000 | i_, None), (0x8400, 'D')]) for i_ in range(8)],
    114: _P + _sel(0xA000, 0xC000) + [(0xC000, None), (0xA000, None)] * 2 + [(0x5000, None), (0x7FFF, None), (0x4FFF, None)],
    121: _M + [(0x8001, None)] * 2 + [(0x8003, v_ & 0xC0, v_ & 0x3F) for v_ in (0xE0, 0xE9, 0xEB, 0xFC, 0xFF, 0xE6, 0xEC, 0xE8, 0xE8, 0xEA, 0xEA, 0xEF)] +
         [(0x8003, None), (0x5000, None), (0x5180, None), (0x5FFF, None), (0x6180, None)],
    165: _M + [('P', x) for x in (0x0FD0, 0x0FE8, 0x1FD7, 0x1FEF, 0x0FD8, 0x0FE0, 0x0FD3, 0x1FEB, 0x2FD0, 0x1000)],
    208: _M + [(0x4800, None), (0x6FFF, None), (0x5000, None), (0x57FF, None), (0x7000, None)] + [(0x5800 + i_, None) for i_ in range(4)] * 2,
    215: _M * 3 + [(0x5000, None), (0x5001, None), (0x5007, None), (0x5007, 0xF8), (0x5002, None)],
    219: _M + [(0x8000, 0x17, 8)] * 5 + [(0x8002, 0x02, 0x24), (0x8002, 0x01, 0x22), (0x8002, 0x20, 0x03), (0x8002, None)] * 2 + [(0x8003, None)] + [('S', [(0x8000, None, 0), (0x8001, None)])] * 2 +
         [('S', [(0x8000, 0, x_), (0x8001, None)]) for x_ in (0x08, 0x09, 0x0B, 0x0D, 0x0F, 0x11, 0x15, 0x19, 0x1D)] * 2 +
         [('S', [(0x8002, 0, 0x23 + i_), (0x8001, None)]) for i_ in range(4)] * 2,
    248: _M + [(0x6000, None), (0x6001, None), (0x4100, None), (0x5080, None), (0x5080, None), (0x4000, None)],
})
_P16 = [('S', [(d_, 0x7F)] * 5) for d_ in (0x8000, 0xA000, 0xC000, 0xE000)]
DIRS.update({
    116: _M + _P16 + [(0x4100, None), (0x4100, 0xFC, 1), (0x5F00, 0xFC, 1), (0x4100, 0xFC), (0x4100, 0xFC, 2), (0x4101, None), (0x5FFF, 0xFC, 2), (0x4000, None), (0x6000, None)] * 2 +
         [(0x9000, None), (0xA001, None), (0xE004, None)] + [(p_ | i_, None) for p_ in (0xB000, 0xC000, 0xD000, 0xE000) for i_ in range(4)] +
         [('S', [(0x4100, 0xFC, 1), (0x8000, 0xC0, i_), (0x8001, None)]) for i_ in range(8)],
    176: _M + _sel(0x8000, 0x8001, 8) + [(0x5010 + i_, None) for i_ in range(4)] * 4 + [(0x5FFF, None), (0x5000, None), (0xA001, None), (0xA001, 0xDF), (0xA001, 0xDF)] * 2,
    268: _M + [(0x6000, None), (0x6001, None), (0x6002, None), (0x6003, 0x7F), (0x6003, 0x7F), (0x7FFF, 0x7F), (0x6003, None, 0x10), (0x7ABF, None), (0x5FFF, None)],
})
DIRS[10] = DIRS[9]
DIRS[158] = DIRS[64]
for _a, _b in ((146, 79), (144, 11), (155, 1), (76, 206), (88, 206), (95, 206)):
    DIRS[_a] = DIRS[_b]

# configuraciones (cfg, reg 133, submapper) por mapper: cfg[0] = espejo de la cabecera, reg 133 bit 7 = CHR-RAM
CONFIG = {13: [(0x01, 0x80, 0)], 28: [(0x00, 0x80, 0), (0x01, 0x80, 0)], 96: [(0x00, 0x80, 0), (0x01, 0x80, 0)], 77: [(0x08, 0, 0)], 30: [(0x01, 0x80, 0), (0x02, 0x80, 0), (0x08, 0x80, 0), (0x0B, 0x80, 0)], 157: [(0x01, 0x80, 0), (0x02, 0x80, 0)], 159: [(0x00, 0, 0), (0x03, 0, 0)], 34: [(0x00, 0x00, 0), (0x00, 0x80, 0)], 113: [(0x00, 0, 0), (0x01, 0, 0)], 33: [(0x01, 0, 0)],
          48: [(0x00, 0, 0), (0x01, 0, 0)], 1: [(0x01, 0x80, 0)], 155: [(0x01, 0x80, 0)],
          9: [(0x00, 0, 0), (0x01, 0, 0)], 24: [(0x00, 0, 0), (0x01, 0, 0)], 26: [(0x00, 0, 0), (0x01, 0, 0)], 21: [(0x01, 0, s) for s in (0, 1, 2)], 23: [(0x01, 0, s) for s in (0, 1, 2, 3)],
          **{m_: [(0x00, 0, 0), (0x01, 0, 0)] for m_ in (75, 32, 65, 80, 82, 68, 67)}, 78: [(0x01, 0, 0), (0x09, 0, 0)],
          25: [(0x00, 0, s) for s in (0, 1, 2, 3)], 18: [(0x00, 0, 0), (0x01, 0, 0)], 64: [(0x00, 0, 0), (0x01, 0, 0)]}

# rondas de guardar y cargar: más en los que tienen bits sueltos (IRQ activa, envolventes...) que al azar pueden estar a 0
VUELTAS = {157: 3, 159: 3, **{m_: 4 for m_ in (75, 32, 65, 80, 207, 82, 68, 67, 78)}, 89: 8, 93: 8, 72: 8, 92: 8, 73: 8, 154: 6, 97: 4, 94: 3, 188: 3, 77: 3, 30: 2, 13: 3, 28: 8, 96: 4, 254: 5}


def internos(m, mod, snd):
    """Lo que no se exporta: (expresión del HDL, valor) según el modelo y la copia, para ver que también se repone."""
    s = lambda lo: snd[lo - ss_mapas.COPIA]
    r = []
    if m == 19:
        r = [('m019.nt%d' % i, mod.nt[i]) for i in range(4)]
        # la RAM interna, menos las fases de los canales (las mueve el propio chip) si hay sonido
        fases = {0x40 + 8 * c + k for c in range(8) for k in (1, 3, 5)}
        r += [('m019.aram.ram[%d]' % i, s(0x40 + i)) for i in range(128) if i not in fases]
    elif m == 5:
        g = lambda a, k=0xFF: mod.reg.get(a, 0) & k
        r = [('m005.prg_mode', g(0x5100, 3)), ('m005.chr_mode', g(0x5101, 3)), ('m005.ram_prot1', g(0x5102, 3)),
             ('m005.ram_prot2', g(0x5103, 3)), ('m005.exram_mode', g(0x5104, 3)), ('m005.nt_map', g(0x5105)),
             ('m005.fill_tile', g(0x5106)), ('m005.fill_color', g(0x5107, 3)), ('m005.chr_hi', mod.chr_hi),
             ('m005.split_ctrl', g(0x5200)), ('m005.split_scroll', g(0x5201)), ('m005.split_bank', g(0x5202)),
             ('m005.irq_line', g(0x5203)), ('m005.irq_en', g(0x5204) >> 7), ('m005.mul_a', g(0x5205)), ('m005.mul_b', g(0x5206))]
        r += [('m005.prg_bank[%d]' % i, g(0x5113 + i)) for i in range(5)]
        r += [('m005.chr_%s_set[%d]' % ('ab'[i >> 3], i & 7), mod.hi[i] << 8 | mod.chr[i]) for i in range(12)]
        for i in (0, 1):
            r += [('m005.sound.control[%d]' % i, g(0x5000 + 4 * i))]
            r += [('m005.sound.period[%d][7:0]' % i, g(0x5002 + 4 * i))]
        r += [('m005.sound.enabled', mod.enabled), ('m005.sound.pcm_irq_enable', g(0x5010) >> 7)]
    elif m == 116:                                # R0-R7 y el latch del MMC3
        r = [('m116.mr[%d]' % i, s(0x40 + i + (6 if i > 5 else 0))) for i in range(8)] + [('m116.ilatch', s(0x4E))]
    elif m == 176:
        r = [('m176.r%d' % i, s(0x40 + i)) for i in range(12)] + [('m176.irq_latch', s(0x4E)), ('m176.wramwp', mod.b[5] >> 6 & 1)]
    elif m == 254:
        r = [('m254.sonido.onda[%d]' % i, s(0x40 + i) & 63) for i in range(64)]
        # (la pareja p son los pasos 2p y 2p + 1 si el paso es par: en estos vectores lo es siempre)
        r += [('m254.sonido.tmod[%d]' % i, s(0x80 + (i >> 1)) & 7) for i in range(64)]
        c = lambda a: s(0xA0 + a)
        r += [('m254.sonido.frec', c(2) | (c(3) & 15) << 8), ('m254.sonido.onda_parada', c(3) >> 7),
              ('m254.sonido.env_parada', c(3) >> 6 & 1), ('m254.sonido.m_frec', c(6) | (c(7) & 15) << 8),
              ('m254.sonido.m_parado', c(7) >> 7), ('m254.sonido.mvol', c(9) & 3), ('m254.sonido.escribe_onda', c(9) >> 7),
              ('m254.sonido.general', c(10)), ('m254.sonido.v_vel', c(0) & 63), ('m254.sonido.v_off', c(0) >> 7),
              ('m254.sonido.v_sube', c(0) >> 6 & 1), ('m254.sonido.m_vel', c(4) & 63), ('m254.sonido.m_off', c(4) >> 7),
              ('m254.sonido.m_sube', c(4) >> 6 & 1)]
    return r


FASE_6B = ('MMC3x220', 'MMC3b', 'Somari116', 'FK23C', 'Coolboy')


def vuelta(m, cfg, r133, sub, rnd):
    """Un bloque del banco: (líneas, los registros guardados, los que había al cargar)."""
    out = []
    nombre = 'm%d c%02X' % (m, cfg | (r133 & 0x80))
    mod = ss_mapas.modelo(m, cfg | (r133 & 0x80), sub)
    con_copia = type(mod).espia is not ss_mapas.Mapa.espia
    snd = ss_mapas.copia_vacia(m)                 # la copia del espía, que el OS prepara al lanzar

    def poner_copia(c):
        for i, b in enumerate(c):
            out.append('        cpu_write(16\'h%04X, 8\'h%02X);' % (0x4200 + ss_mapas.COPIA + i, b))
    # (cada bloque es independiente: +partes=N +parte=K corre 1 de cada N, para repartirlo entre procesos)
    out.append('        if (partes < 2 || @BLOQUE@ % partes == parte) begin')
    if con_copia:
        poner_copia(snd)                          # (en el modo OS)
    if m == 96:                                   # (la PPU fuera de las nametables, donde la dejó el bloque anterior o no)
        out.append('        ppu_leer(14\'h0000);')
    out.append('        arrancar(12\'d%d, 8\'h%02X, 8\'h%02X, 4\'d%d);' % (m, cfg, r133, sub))

    def esc(a, v):                                # una escritura del juego: el espía de sonido y el mapper
        r = mod.espia(a, v)
        if r is not None:
            snd[r[0] - ss_mapas.COPIA] = r[1]
        mod.escribir(a, v)
        out.append('        cpu_write(16\'h%04X, 8\'h%02X); cpu_read(16\'h0000);' % (a, v))

    def escribir(n):
        for _ in range(n):
            a, k, *mas = rnd.choice(DIRS[m])
            if a == 'P':
                mod.ppu_leer(k)
                out.append('        ppu_leer(14\'h%04X);' % k)
                continue
            if a == 'L':
                mod.leer(k)
                out.append('        cpu_read(16\'h%04X);' % k)
                continue
            for a, k, *mas in (k if a == 'S' else [(a, k, *mas)]):
                v = rnd.randrange(256)
                if k == 'D':
                    a |= v
                elif k is not None:
                    v &= k
                esc(a, v | (mas[0] if mas else 0))
        if m == 60:                               # (al juego solo lo mueve el reset: se pone a mano)
            mod.r[0] = rnd.randrange(4)
            out.append('        dut.m400.p60 = 2\'d%d; dut.m400.t60 = !dut.m400.t60; cpu_read(16\'h0000); cpu_read(16\'h0000);' % mod.r[0])

    def comprobar(esperado, que):
        out.append('        gancho;')
        fuera = ss_mapas.ADMITIDOS[m].sin_comparar
        for i, b in enumerate(esperado):
            if i in fuera:
                continue
            a = 0x43E8 + i if i < 8 else 0x43D8 + i - 8
            out.append('        leer_esperar(16\'h%04X, 8\'h%02X, "%s %s byte %d");' % (a, b, nombre, que, i))
        if con_copia:                                  # la copia del espía, $4230-$42BF
            for i, b in enumerate(snd):
                out.append('        leer_esperar(16\'h%04X, 8\'h%02X, "%s %s copia %d");' % (0x4230 + i, b, nombre, que, i))
        for x, b in internos(m, mod, snd):
            out.append('        check(dut.%s === %d, "%s %s %s");' % (x, b, nombre, que, x.split('.', 1)[1]))
        out.append('        fuera;')

    if m == 19:                                   # (los juegos escriben las cuatro al empezar: una vez escrita, el chip
        for i in range(4):                        # no vuelve a seguir la cabecera)
            esc(0xC000 + 0x800 * i, rnd.randrange(256))
    if type(mod).__name__ in FASE_6B:             # los valores de encendido
        comprobar(mod.exportar(), 'al lanzar')
    escribir(60)
    guardado = mod.exportar()
    snd_guardado = list(snd)
    comprobar(guardado, 'exporta')
    if m in (45, 52, 219, 268) and rnd.randrange(2):        # (el bloqueo, y los bits altos del 219, solo vuelven con un reinicio: cargar en un juego recién lanzado)
        out.append('        back_to_menu;')
        out.append('        arrancar(12\'d%d, 8\'h%02X, 8\'h%02X, 4\'d%d);' % (m, cfg, r133, sub))
        mod.reiniciar()
    escribir(40)                                  # lo que hay al cargar
    al_cargar = mod.exportar()
    # como el OS: en el gancho, la copia a la M4K en el modo SS; los programas previos salen de él ($43F6), escriben y
    # vuelven a entrar ($43F5); al final, el programa de salida. El espía no ve nada de esto.
    snd[:] = snd_guardado
    out.append('        gancho; cpu_write(16\'h43F5, 8\'h00); check(dut.ss_os === 1\'b1, "%s: entra en el modo SS");' % nombre)
    if con_copia:
        poner_copia(snd)
    if m in (16, 157, 159):                       # las EEPROM del Bandai: su ventana en el modo SS, como ss_prog.s
        eep = [(0x5400 + rnd.randrange(128), rnd.randrange(256)), (0x5500 + rnd.randrange(128), rnd.randrange(256))]
        # el protocolo de las dos a punto de grabar un byte: un flanco de más en las líneas al reponer lo estropearía
        eep += [(0x55C0, 0xB2), (0x55C1, 0x18), (0x55C2, 0xA0), (0x55C3, 0x35), (0x55C4, rnd.randrange(256)),
                (0x55C8, 0xB2), (0x55C9, 0x08), (0x55CA, 0x00), (0x55CB, 0x47), (0x55CC, rnd.randrange(256))]
        for a, v in eep:
            out.append('        cpu_write(16\'h%04X, 8\'h%02X);' % (a, v))
    else:
        eep = []

    def ver_eep(que):
        for a, v in eep + ([(0x5580, 0xA5)] if eep else []):
            out.append('        leer_esperar(16\'h%04X, 8\'h%02X, "%s %s EEPROM %04X");' % (a, v, nombre, que, a))
    ver_eep('modo SS')

    def repone(lista):
        mod.repon = True
        for a, v in lista:
            if v is None:
                mod.leer(a)
                out.append('        cpu_read(16\'h%04X);' % a)
            else:
                mod.escribir(a, v)
                out.append('        cpu_write(16\'h%04X, 8\'h%02X); cpu_read(16\'h0000);' % (a, v))   # (el lda # de en medio)
        mod.repon = False
    pv = ss_mapas.escrituras_previas(m, guardado, snd, ahora=mod.exportar())
    for i in range(0, len(pv), 30):               # (en trozos, como los programas de la M4K)
        out.append('        cpu_write(16\'h43F6, 8\'h00); check(dut.ss_os === 1\'b0, "%s: previo, fuera del modo SS");' % nombre)
        repone(pv[i:i + 30])
        out.append('        cpu_write(16\'h43F5, 8\'h00); check(dut.ss_os === 1\'b1, "%s: previo, otra vez dentro");' % nombre)
        out.append('        cpu_write(16\'h8000, 8\'h5A); cpu_write(16\'h5104, 8\'h5A); cpu_write(16\'h4089, 8\'h5A);'
                   '   // en el modo SS el mapper no ve nada')
    out.append('        cpu_write(16\'h43F6, 8\'h00);')
    repone(ss_mapas.escrituras(m, guardado, snd) + ss_mapas.escrituras_especial(m, guardado))
    out.append('        salida;')
    for a in ss_mapas.lecturas_ppu(m, guardado):
        mod.ppu_leer(a)
        out.append('        ppu_leer(14\'h%04X);' % a)
    assert ss_mapas.comparables(m, mod.exportar()) == ss_mapas.comparables(m, guardado), \
        'el modelo del mapper %d no se repone con su tabla' % m
    comprobar(guardado, 'repuesto')
    if eep:
        out.append('        gancho; cpu_write(16\'h43F5, 8\'h00);')
        ver_eep('repuesto')
        out.append('        cpu_write(16\'h43F6, 8\'h00); salida;')
    out.append('        back_to_menu;')
    out.append('        end')
    return out, guardado, al_cargar


def elegir(m, cfg, r133, sub):
    """Las vueltas de un mapper del grupo 2 (fase 6): las justas para que cada bit que se exporta se guarde a 0 y a 1, y las dos
    veces con el valor contrario al cargar. Lo que no salga en 200 sorteos es que no cambia nunca."""
    candidatas, todo = [], set()
    for semilla in range(200):
        lineas, g, c = vuelta(m, cfg, r133, sub, random.Random(m << 16 | semilla))
        fuera = ss_mapas.ADMITIDOS[m].sin_comparar
        ve = {(i, b, g[i] >> b & 1) for i in range(len(g)) for b in range(8) if (g[i] ^ c[i]) >> b & 1 and i not in fuera}
        candidatas.append((ve, lineas))
        todo |= ve
    # (lo que no ha cambiado nunca, con sus dos valores: o no existe en esa placa o faltan direcciones en DIRS)
    if '-v' in sys.argv:
        print(m, cfg, ['%d.%d' % (i, b) for i in range(16) for b in range(8) if not {(i, b, 0), (i, b, 1)} <= todo])
    while True:
        ve, lineas = max(candidatas, key=lambda x: len(x[0] & todo))
        yield lineas
        todo -= ve
        if not todo:
            return


def main():
    out = ['// Generado por hdl/tools/gen_ss_mapas.py desde tools/bios/ss_mapas.py: no editar.']
    bloque = 0
    for m in sorted(ss_mapas.ADMITIDOS):
        if m == 0 or m in ss_mapas.SOLO_GRANDES:         # (los de las ROM grandes: sim/tb_ss_grandes.v)
            continue
        assert m in DIRS, 'faltan direcciones del mapper %d' % m
        configs = CONFIG.get(m, [(0x01, 0x00, 0)])
        if ss_mapas.ADMITIDOS[m].grupo == 2:
            vueltas = [v for c in configs for v in elegir(m, *c)]
        else:
            rnd = random.Random(0x5353 + m)               # (propia: añadir un mapper no cambia los vectores de los demás)
            vueltas = [vuelta(m, *c, rnd)[0] for c in configs * VUELTAS.get(m, 1)]
        for lineas in vueltas:
            out += [l.replace('@BLOQUE@', str(bloque)) for l in lineas]
            bloque += 1
    open(sys.argv[1], 'w').write('\n'.join(out) + '\n')


if __name__ == '__main__':
    main()
