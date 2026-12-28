#!/usr/bin/env python3
"""ss_tablas.py — las tablas de reposición de los save states para los overlays 4 y 2 (os/src/ss.s), desde
tools/bios/ss_mapas.py (la misma fuente que el modelo del motor y los vectores del banco HDL).

Las de las clases con grupo = 2 (fase 6a en adelante) van en el overlay 2: ss_admitidos (los del grupo 1 y luego los del 2), sus
punteros y sus tablas, en la macro ss_grupo2. Al lanzar, ss.s copia la del juego al banco 8 (SS_TABLA, SS_TABLA_N bytes).
Salida (ca65): SS_MAPAS_N; ss_mapas_num, ss_mapas_lo/_hi (su tabla) y las tablas: especial, los
previos y la salida, cada lista hasta su $FF (ver ss_mapas.py). Tablas iguales se comparten.
Uso: ss_tablas.py salida.inc      GPL-3.0-or-later.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools', 'bios'))
import ss_mapas  # noqa: E402

MAX_ESCRITURAS = 35        # SS_LISTA..SS_LISTA_FIN (ss.inc): 5 bytes cada una


def main():
    en_os = ss_mapas.en_el_os()          # sin los que esperan su prueba en consola (EN_ESPERA), salvo con N8_SS_TODOS=1
    grupo2 = sorted(m for m in en_os if ss_mapas.ADMITIDOS[m] and ss_mapas.ADMITIDOS[m].grupo == 2)
    nums = sorted(en_os - set(grupo2))
    interno = lambda m: ss_mapas.ALIAS.get(m, m)
    todos = [interno(m) for m in nums + grupo2]
    assert len(nums) <= 128 and len(todos) <= 255 and len(set(todos)) == len(todos) and max(todos) < 256
    tablas, idx = [], {}
    for m in nums + grupo2:
        t = tuple(ss_mapas.codificar(m))
        # la salida va en un solo programa: todas las entradas y lo especial (con el serie del MMC1 a medias: 4 bits)
        n = sum(1 for e in ss_mapas.tabla(m) if e[0] == 'w')
        n += {ss_mapas.ESP_NADA: 0, ss_mapas.ESP_MMC1: 25, ss_mapas.ESP_MMC3: 22, ss_mapas.ESP_MMC2: 0, ss_mapas.ESP_OEKA: 0}[t[0]]
        assert n <= MAX_ESCRITURAS, 'el mapper %d escribe %d veces' % (m, n)
        assert all(e[0] in ('w', 'si') and (e[0] == 'si' or e[2][0] != 'sec') for e in ss_mapas.tabla(m)), m
        if t not in tablas:
            tablas.append(t)
        idx[m] = tablas.index(t)
    out = ['; Generado por os/herramientas/ss_tablas.py desde tools/bios/ss_mapas.py: no editar.',
           'SS_MAPAS_N = %d' % len(nums),
           'SS_TODOS_N = %d' % len(todos),
           'ss_mapas_num: .byte ' + ', '.join(str(m) for m in nums),
           'ss_mapas_lo:  .byte ' + ', '.join('<ss_t%d' % idx[m] for m in nums),
           'ss_mapas_hi:  .byte ' + ', '.join('>ss_t%d' % idx[m] for m in nums)]
    t1, t2 = sorted({idx[m] for m in nums}), sorted({idx[m] for m in grupo2})
    pon = lambda i, p: '%s%d: .byte %s' % (p, i, ', '.join('$%02X' % x for x in tablas[i]))
    out += [pon(i, 'ss_t') for i in t1]
    n = max([len(tablas[i]) for i in t2] + [1])
    assert n <= 128                             # (ss.s la copia contando con el signo de Y)
    # los mappers de 256 en adelante: el byte bajo de cada uno (todos entre 256 y 511) y su número interno
    alias = sorted(ss_mapas.ALIAS.items())
    alias = [(m, x) for m, x in alias if m in en_os]
    grandes = [interno(ss_mapas.grande_en_el_os(r)) or 255 for r in range(111, 123)]      # 255: sin save states
    assert all(256 <= m < 512 and x not in ss_mapas.ADMITIDOS for m, x in alias)
    out += ['SS_TABLA_N = %d' % n, 'SS_ALIAS_N = %d' % len(alias), '.macro ss_grupo2',
            'ss_admitidos: .byte ' + ', '.join(str(x) for x in todos),
            'ss_alias_de: .byte ' + ', '.join(str(m & 255) for m, _ in alias or [(0, 0)]),
            'ss_alias_a: .byte ' + ', '.join(str(x) for _, x in alias or [(0, 0)]),
            'ss_grandes: .byte ' + ', '.join(str(x) for x in grandes),
            'ss_g2_lo: .byte ' + ', '.join('<ss_u%d' % idx[m] for m in grupo2),
            'ss_g2_hi: .byte ' + ', '.join('>ss_u%d' % idx[m] for m in grupo2)]
    out += [pon(i, 'ss_u') for i in t2] + ['.endmacro']
    texto = '\n'.join(out) + '\n'              # (solo si cambia: make la llama siempre, por N8_SS_TODOS)
    if not os.path.exists(sys.argv[1]) or open(sys.argv[1]).read() != texto:
        open(sys.argv[1], 'w').write(texto)


if __name__ == '__main__':
    main()
