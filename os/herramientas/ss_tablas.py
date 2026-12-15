#!/usr/bin/env python3
"""ss_tablas.py — las tablas de reposición de los save states para el overlay 4 (os/src/ss.s), desde
tools/bios/ss_mapas.py (la misma fuente que el modelo del motor y los vectores del banco HDL).

Salida (ca65): SS_MAPAS_N; ss_mapas_num (los mappers admitidos), ss_mapas_lo/_hi (su tabla) y las tablas: especial,
número de entradas y 3 bytes por entrada (ver ss_mapas.py). Tablas iguales se comparten.
Uso: ss_tablas.py salida.inc      GPL-3.0-or-later.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools', 'bios'))
import ss_mapas  # noqa: E402

MAX_ESCRITURAS = 35        # SS_LISTA..SS_LISTA_FIN (ss.inc): 5 bytes cada una
MAX_ENTRADAS = 35          # ss_tabla (ss_res.s): 2 + 3 x 35 bytes


def main():
    nums = sorted(ss_mapas.ADMITIDOS)
    tablas, idx = [], {}
    for m in nums:
        t = tuple(ss_mapas.codificar(m))
        assert t[1] <= MAX_ENTRADAS, m
        # lo más que escribe: todas las entradas de escritura y lo especial (con el serie del MMC1 a medias: 4 bits)
        n = sum(1 for e in ss_mapas.tabla(m) if e[0] == 'w')
        n += {ss_mapas.ESP_NADA: 0, ss_mapas.ESP_MMC1: 25, ss_mapas.ESP_MMC3: 22, ss_mapas.ESP_MMC2: 0}[t[0]]
        assert n <= MAX_ESCRITURAS, 'el mapper %d escribe %d veces' % (m, n)
        if t not in tablas:
            tablas.append(t)
        idx[m] = tablas.index(t)
    out = ['; Generado por os/herramientas/ss_tablas.py desde tools/bios/ss_mapas.py: no editar.',
           'SS_MAPAS_N = %d' % len(nums),
           'ss_mapas_num: .byte ' + ', '.join(str(m) for m in nums),
           'ss_mapas_lo:  .byte ' + ', '.join('<ss_t%d' % idx[m] for m in nums),
           'ss_mapas_hi:  .byte ' + ', '.join('>ss_t%d' % idx[m] for m in nums)]
    for i, t in enumerate(tablas):
        out.append('ss_t%d: .byte %s' % (i, ', '.join('$%02X' % x for x in t)))
    open(sys.argv[1], 'w').write('\n'.join(out) + '\n')


if __name__ == '__main__':
    main()
