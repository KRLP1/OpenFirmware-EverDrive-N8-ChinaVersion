#!/usr/bin/env python3
"""gen_ss_mapas.py — genera los vectores de hdl/sim/tb_ss_mapas.v (save states, fase 3) desde tools/bios/ss_mapas.py.

Para cada mapper admitido (y cada variante de configuración que cambia su comportamiento):
  1. lanza el juego, hace escrituras al azar en las direcciones de sus registros y comprueba que la exportación del HDL
     ($43E8-$43EF y $43D8-$43DF, leída en el sondeo) es la del modelo;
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
    64: [(0x8000, None), (0x8001, None), (0xA000, None), (0xC000, None), (0xC001, None), (0xE000, None), (0xE001, None)],
})
DIRS[10] = DIRS[9]
DIRS[158] = DIRS[64]
for _a, _b in ((146, 79), (144, 11), (155, 1), (76, 206), (88, 206), (95, 206)):
    DIRS[_a] = DIRS[_b]

# configuraciones (cfg, reg 133, submapper) por mapper: cfg[0] = espejo de la cabecera, reg 133 bit 7 = CHR-RAM
CONFIG = {34: [(0x00, 0x00, 0), (0x00, 0x80, 0)], 113: [(0x00, 0, 0), (0x01, 0, 0)], 33: [(0x01, 0, 0)],
          48: [(0x00, 0, 0), (0x01, 0, 0)], 1: [(0x01, 0x80, 0)], 155: [(0x01, 0x80, 0)],
          9: [(0x00, 0, 0), (0x01, 0, 0)], 21: [(0x01, 0, s) for s in (0, 1, 2)], 23: [(0x01, 0, s) for s in (0, 1, 2, 3)],
          25: [(0x00, 0, s) for s in (0, 1, 2, 3)], 18: [(0x00, 0, 0), (0x01, 0, 0)], 64: [(0x00, 0, 0), (0x01, 0, 0)]}


def main():
    rnd = random.Random(0x5353)
    out = ['// Generado por hdl/tools/gen_ss_mapas.py desde tools/bios/ss_mapas.py: no editar.']
    for m in sorted(ss_mapas.ADMITIDOS):
        if m == 0:
            continue
        assert m in DIRS, 'faltan direcciones del mapper %d' % m
        for cfg, r133, sub in CONFIG.get(m, [(0x01, 0x00, 0)]):
            nombre = 'm%d c%02X' % (m, cfg | (r133 & 0x80))
            mod = ss_mapas.modelo(m, cfg | (r133 & 0x80), sub)
            out.append('        arrancar(8\'d%d, 8\'h%02X, 8\'h%02X, 4\'d%d);' % (m, cfg, r133, sub))

            def escribir(n):
                for _ in range(n):
                    a, k = rnd.choice(DIRS[m])
                    if a == 'P':
                        mod.ppu_leer(k)
                        out.append('        ppu_leer(14\'h%04X);' % k)
                        continue
                    v = rnd.randrange(256) if k is None else rnd.randrange(256) & k
                    mod.escribir(a, v)
                    out.append('        cpu_write(16\'h%04X, 8\'h%02X); cpu_read(16\'h0000);' % (a, v))

            def comprobar(esperado, que):
                out.append('        nmi_vector; sondeo(8\'h00);')
                fuera = ss_mapas.ADMITIDOS[m].sin_comparar
                for i, b in enumerate(esperado):
                    if i in fuera:
                        continue
                    a = 0x43E8 + i if i < 8 else 0x43D8 + i - 8
                    out.append('        leer_esperar(16\'h%04X, 8\'h%02X, "%s %s byte %d");' % (a, b, nombre, que, i))
                out.append('        salida;')

            escribir(60)
            guardado = mod.exportar()
            comprobar(guardado, 'exporta')
            escribir(40)                                  # lo que hay al cargar
            for a, v in ss_mapas.reponer(m, guardado):
                mod.escribir(a, v)
                out.append('        cpu_write(16\'h%04X, 8\'h%02X); cpu_read(16\'h0000);' % (a, v))
            for a in ss_mapas.lecturas_ppu(m, guardado):
                mod.ppu_leer(a)
                out.append('        ppu_leer(14\'h%04X);' % a)
            assert ss_mapas.comparables(m, mod.exportar()) == ss_mapas.comparables(m, guardado), \
                'el modelo del mapper %d no se repone con su tabla' % m
            comprobar(guardado, 'repuesto')
            out.append('        back_to_menu;')
    open(sys.argv[1], 'w').write('\n'.join(out) + '\n')


if __name__ == '__main__':
    main()
