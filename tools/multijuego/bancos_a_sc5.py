#!/usr/bin/env python3
"""bancos_a_sc5.py MEDICION.bancos.gz [MÁS.bancos.gz ...] SALIDA.sc5 [--buscar] [--sin-grupos] — Perfil inicial de la caché del 117.RBF (MMC5 grande) a partir
de una medición de bancos de EmuDrive (Herramientas → Medir los bancos de una ROM grande). GPL-3.0-or-later.

La medición: una línea JSON (rom, mapper, prg, chr, fotogramas) y luego una línea por tramo de fotogramas iguales:
«n PRG CHR1 CHR2», n = fotogramas, PRG = 128 bits en hexadecimal (bancos de 8 KiB usados; byte i, bit j = banco 8i + j),
CHR1 y CHR2 = 1024 bits cada uno (bancos de 1 KiB).

El perfil es el mismo sector que escribe el OS (mj_ovl.s: c5_perfil_grabar): +0 "N8C5", +4 prg16, +5 chr8, +16 la página
de cada hueco (0-63 PRG; 64-127 CHR con el bit 7; $FF = ninguna), el resto a cero. La última página de PRG va siempre en el
hueco 63 (los vectores no paran). Los otros 63 huecos de PRG: las páginas de la medición en el orden en que el juego las usa
por primera vez (con --buscar, además, cambios de una en una mientras bajen las cargas). La CHR: las páginas usadas y, en
los huecos que sobran, las demás desde la 0.

Las cargas se cuentan con un modelo del reloj de c5_meter (mj_ovl.s): la manecilla avanza y se salta los huecos con el bit
de uso; los bits de uso se borran en cada carga. Es una cuenta por fotogramas (no por instrucciones): sirve para comparar
perfiles, no para predecir las paradas exactas en la consola.

Grupos (1.3.0.45): en +144, un byte por página (0-127 PRG, 128-255 CHR, como $5FF9 del 117): bits 6-0 = grupo (0 =
ninguno), bit 7 = fija. Cuando falta una página con grupo, el OS (c5_grupo en mj_ovl.s) carga en la misma parada las demás
de su grupo; el reloj nunca saca una página fija. Los grupos salen de la medición así:
  1. episodios: cortes donde las páginas de los 3 s anteriores y de los 3 siguientes se parecen poco (Jaccard < 0,45);
  2. fases: episodios parecidos juntos (Jaccard >= 0,7; p. ej. las rondas contra el mismo rival); las fases de menos de
     10 s (transiciones) se unen a la fase larga más cercana en el tiempo;
  3. grupo = las páginas que salen en las mismas fases largas (en un juego de peleas: lo propio de cada rival, lo del
     luchador del jugador y lo común de las peleas, el menú...), troceado en grupos de 32 páginas como mucho;
  4. fijas = las páginas que se usan en al menos el 40 % de los fotogramas (hasta 24 de PRG y 24 de CHR);
  5. si en alguna fase larga las fijas y los grupos que toca pasan de 48 huecos de un lado (PRG o CHR), ese lado va sin
     grupos ni fijas: cargar un grupo podría echar otro que hace falta a la vez y el juego no saldría de las paradas.
Con varias mediciones de la misma ROM (por ejemplo, una por luchador), se ponen una detrás de otra.

Grupos por entidad (1.3.0.45, mediciones hechas solos por tools/emudrive-auto/autojuego.js): si cada medición lleva en su
cabecera un campo "combate" con {"p1": nombre, "rival": nombre} (el nombre de cada luchador como imagen recortada: es el
mismo a la izquierda y a la derecha), cada archivo es un combate. Las páginas que salen en al menos el 20 % de los
combates (el motor, la pantalla de combate, el sonido) son las fijas (como mucho 40 por lado). Cada una de las demás es de
un luchador, el que la usa en mayor proporción de los combates en que sale (sus golpes, su escenario, lo que comparte con
su familia de colores); el grupo de un luchador son sus páginas. Si los grupos de un combate (los dos luchadores y las fijas) pasan de 48 huecos por lado, se
quitan de los grupos las páginas menos usadas hasta que quepan (esas se cargan de una en una, como antes).

Se copia a la SD como EDFC/CACHE/<nombre de la ROM sin la extensión>.sc5 (el mismo nombre que la ROM en la tarjeta).
"""
import argparse
import gzip
import json
import pathlib
import sys

p = argparse.ArgumentParser()
p.add_argument('medicion', nargs='+', help='una o más mediciones de la misma ROM y, al final, el .sc5 de salida')
p.add_argument('--buscar', action='store_true', help='mejorar el orden de primer uso con cambios de una página')
p.add_argument('--fijar', default='', help='páginas PRG (coma; 0x..) siempre cargadas y fijas: las que el juego lee desde código de la WRAM (una parada ahí no vuelve bien)')
p.add_argument('--sin-grupos', action='store_true', help='sin grupos ni páginas fijas (como la 1.3.0.44)')
a = p.parse_args()
if len(a.medicion) < 2:
    p.error('faltan la medición y la salida')
a.salida = a.medicion.pop()

lineas = []
cab = None
cabs = []
largos = []                                # líneas de cada archivo
for m in a.medicion:
    datos = pathlib.Path(m).read_bytes()
    if datos[:2] == b'\x1f\x8b':
        datos = gzip.decompress(datos)
    ls = datos.decode().split('\n')
    c = json.loads(ls[0])
    if cab and (c.get('prg'), c.get('chr')) != (cab.get('prg'), cab.get('chr')):
        sys.exit(f'{m}: es de otra ROM')
    cab = cab or c
    cabs.append(c)
    largos.append(len([l for l in ls[1:] if l.strip()]))
    lineas += ls[1:]
lineas.insert(0, '')
ENTIDADES = all('combate' in c for c in cabs) and not a.sin_grupos
if cab.get('mapper') != 5:
    sys.exit(f'la medición es del mapper {cab.get("mapper")}: el perfil es para el MMC5 (117.RBF)')
PRG16 = cab['prg'] // 16384
CHR8 = cab['chr'] // 8192
PRG8 = PRG16 * 2
if PRG16 <= 32 and CHR8 <= 64:
    sys.exit('la ROM cabe entera en la SRAM: no necesita perfil')
ULTIMA = PRG8 - 1


def bits(h, desp=0):
    s = set()
    for i, x in enumerate(bytes.fromhex(h)):
        for j in range(8):
            if x >> j & 1:
                s.add((i * 8 + j) >> desp)
    return s


tramos = []
for l in lineas[1:]:
    if l.strip():
        n, pr, c1, c2 = l.split()
        tramos.append((int(n), bits(pr), bits(c1, 3) | bits(c2, 3)))
# el primer tramo de cada archivo (por si hay que repartir los tramos por combate)
inicios = []
_k = 0
for _n in largos:
    inicios.append(_k)
    _k += _n


def cargas(inicial, cual, fijo=None):
    """Cargas con el reloj, empezando con `inicial` (64 huecos). cual = 1 PRG, 2 CHR."""
    huecos = list(inicial)
    mano, uso, n = 0, set(), 0
    for _, *usadas in tramos:
        for pg in sorted(usadas[cual - 1]):
            if pg in huecos:
                uso.add(huecos.index(pg))
                continue
            for _ in range(128):
                h, mano = mano, (mano + 1) & 63
                if h != fijo and h not in uso:
                    break
            huecos[h] = pg
            uso = {h}
            n += 1
    return n


def codigos(t):
    """Las páginas de un tramo como en $5FF9 del 117: PRG 0-127, CHR 128 + página."""
    return set(t[1]) | {0x80 | pg for pg in t[2]}


def hacer_grupos(W=3, JC=0.45, JF=0.7, LARGA=10, FIJA=0.4, MAXF=24, MAXG=32, CABE=48):
    """Grupos y páginas fijas (ver arriba). Devuelve {código: byte de +144}."""
    seg = []
    uso = {}
    primera = {}
    f = 0
    for t in tramos:
        u = codigos(t)
        for k in range(f, f + t[0]):
            while len(seg) <= k // 60:
                seg.append(set())
            seg[k // 60] |= u
        for pg in u:
            uso[pg] = uso.get(pg, 0) + t[0]
            primera.setdefault(pg, f)
        f += t[0]
    total = f

    def jac(x, y):
        return len(x & y) / max(1, len(x | y))
    cortes = [0]
    for s in range(W, len(seg) - W + 1):
        if s - cortes[-1] >= W and jac(set().union(*seg[s - W:s]), set().union(*seg[s:s + W])) < JC:
            cortes.append(s)
    cortes.append(len(seg))
    fases = []
    for i in range(len(cortes) - 1):
        x, y = cortes[i], cortes[i + 1]
        pags = set().union(*seg[x:y])
        for fa in fases:
            if jac(fa['p'], pags) >= JF:
                fa['p'] |= pags
                fa['t'] += y - x
                fa['ep'].append(x)
                break
        else:
            fases.append({'p': set(pags), 't': y - x, 'ep': [x]})
    largas = [i for i, fa in enumerate(fases) if fa['t'] >= LARGA] or list(range(len(fases)))
    pags = {i: set(fases[i]['p']) for i in largas}
    for i, fa in enumerate(fases):
        if i in largas:
            continue
        cerca = min(largas, key=lambda j: min(abs(e - fa['ep'][0]) for e in fases[j]['ep']))
        for pg in fa['p']:
            if not any(pg in pags[j] for j in largas):
                pags[cerca].add(pg)
    firmas = {}
    for pg in sorted(uso, key=lambda q: primera[q]):
        if pg == 0xFF:                  # la CHR 127 es $FF en c5_pag (hueco vacío): sin grupo
            continue
        firmas.setdefault(tuple(j for j in largas if pg in pags[j]), []).append(pg)
    grupos = []
    for v in firmas.values():
        for i in range(0, len(v), MAXG):
            grupos.append(v[i:i + MAXG])
    grupos.sort(key=lambda v: primera[v[0]])
    fijas = set()
    for lado in (0, 1):
        cand = sorted((pg for pg in uso if (pg >= 128) == lado and uso[pg] >= FIJA * total), key=lambda q: -uso[q])
        fijas |= set(cand[:MAXF])
    g = {}
    for i, v in enumerate(grupos[:127]):
        for pg in v:
            g[pg] = i + 1
    for pg in fijas:
        g[pg] = g.get(pg, 0) | 0x80
    # Que quepa: en cada fase larga, las fijas y los grupos enteros que toca (por lado) no pueden pasar de CABE huecos; si
    # no, una parada que carga un grupo puede echar a otro que hace falta en el mismo fotograma, y el juego se queda
    # cargando uno y otro sin fin (visto en la simulación con la medición del Crossover: 80 páginas de PRG en uso).
    # Ese lado va sin grupos ni fijas.
    malos = set()
    for j in largas:
        toca = {g[pg] & 0x7F for pg in pags[j] if g.get(pg, 0) & 0x7F}
        for lado in (0, 1):
            n = sum(1 for pg, v in g.items() if (pg >= 128) == lado and (v & 0x80 or v & 0x7F in toca))
            if n > CABE:
                malos.add(lado)
    for pg in list(g):
        if (pg >= 128) in malos:
            del g[pg]
    return g, len(fases), len(largas), len({v & 0x7F for v in g.values()} - {0}), malos


def paradas(inicial, g):
    """Paradas y páginas cargadas con el modelo del reloj de c5_meter y c5_grupo: en cada parada se cargan la página que
    falta y las de su grupo (las que no están); el reloj se salta los huecos con el bit de uso (los de lo que se usa en el
    fotograma y lo cargado en la parada), el 63 de la PRG, los de las páginas fijas y los del grupo que se carga.
    inicial = c5_pag (128 códigos)."""
    huecos = [list(inicial[:64]), list(inicial[64:])]
    mano = [0, 0]
    uso = [set(), set()]
    n = c = 0
    global eventos
    eventos = []
    f = 0

    def meter(pg, gr):
        y = pg >> 7
        hs = huecos[y]
        if pg in hs:
            return 0
        for _ in range(128):
            h = mano[y]
            mano[y] = (h + 1) & 63
            v = g.get(hs[h], 0)
            if h not in uso[y] and not (y == 0 and h == 63) and not v & 0x80 and not (gr and v & 0x7F == gr):
                break
        hs[h] = pg
        uso[y].add(h)
        return 1
    for t in tramos:
        u = codigos(t)
        f += t[0]
        for pg in sorted(u):
            y = pg >> 7
            if pg in huecos[y]:
                uso[y].add(huecos[y].index(pg))
                continue
            n += 1
            eventos.append(f - t[0])
            uso = [set(), set()]
            gr = g.get(pg, 0) & 0x7F
            c += meter(pg, gr)
            if gr:
                for q in sorted(g):
                    if g[q] & 0x7F == gr:
                        c += meter(q, gr)
            for q in u:
                y = q >> 7
                if q in huecos[y]:
                    uso[y].add(huecos[y].index(q))
    return n, c


eventos = []


def hacer_grupos_entidades(COMUN=0.2, MAXF=40, CABE=48):
    """{código: byte} con un grupo por luchador (ver arriba) y las páginas fijas. Devuelve también un resumen."""
    arch = []                                # (entidades, páginas) por archivo
    for i, c in enumerate(cabs):
        ts = tramos[inicios[i]:inicios[i] + largos[i]]
        pags = set()
        for t in ts:
            pags |= codigos(t)
        arch.append(({c['combate']['p1'], c['combate']['rival']}, pags))
    N = len(arch)
    tot = {}                                 # combates en que sale cada luchador
    donde = {}                               # combates en que sale cada página
    uso = {}                                 # fotogramas en que se usa cada página
    for k, (ents, pags) in enumerate(arch):
        for e in ents:
            tot[e] = tot.get(e, 0) + 1
        for pg in pags:
            donde.setdefault(pg, []).append(k)
    for t in tramos:
        for pg in codigos(t):
            uso[pg] = uso.get(pg, 0) + t[0]
    donde.pop(0xFF, None)                    # (la CHR 127 es $FF en c5_pag: hueco vacío)
    # fijas: las de la mayoría de los combates (el motor, la pantalla, el sonido); como mucho MAXF por lado
    fijas = set()
    for lado in (0, 1):
        cand = sorted((pg for pg, ks in donde.items() if (pg >= 128) == lado and len(ks) >= COMUN * N), key=lambda q: -len(donde[q]))
        fijas |= set(cand[:MAXF])
    # dueño de cada una de las demás: el luchador en cuyos combates sale en mayor proporción
    dueno = {}
    for pg, ks in donde.items():
        if pg in fijas:
            continue
        cnt = {}
        for k in ks:
            for e in arch[k][0]:
                cnt[e] = cnt.get(e, 0) + 1
        dueno[pg] = max(cnt, key=lambda e: (cnt[e] / tot[e], cnt[e], e))
    # que quepa: los dos luchadores de cada combate más las fijas, por lado
    def tam(k, lado):
        return len({pg for pg, d in dueno.items() if (pg >= 128) == lado and d in arch[k][0]}) + \
            len({pg for pg in fijas if (pg >= 128) == lado})
    quitadas = 0
    for lado in (0, 1):
        while True:
            mal = [k for k in range(N) if tam(k, lado) > CABE]
            if not mal:
                break
            cand = [pg for pg, d in dueno.items() if (pg >= 128) == lado and d in arch[mal[0]][0]]
            del dueno[min(cand, key=lambda q: uso[q])]
            quitadas += 1
    nombres = sorted(set(dueno.values()))
    if len(nombres) > 127:
        sys.exit('más de 127 luchadores: no caben los grupos en un byte')
    gid = {n: i + 1 for i, n in enumerate(nombres)}
    g = {pg: gid[d] for pg, d in dueno.items()}
    for pg in fijas:
        g[pg] = 0x80
    return g, uso, N, len(nombres), len(fijas), quitadas


orden = []
for _, pr, _ in tramos:
    for pg in sorted(pr):
        if pg not in orden and pg != ULTIMA:
            orden.append(pg)
prg = orden[:63] + [None] * (63 - len(orden[:63]))
if a.buscar:
    mejor = cargas(prg + [ULTIMA], 1, 63)
    otra = True
    while otra:
        otra = False
        for i in range(63):
            for pg in orden:
                if pg in prg:
                    continue
                t = prg[:]
                t[i] = pg
                c = cargas(t + [ULTIMA], 1, 63)
                if c < mejor:
                    mejor, prg, otra = c, t, True
prg = prg + [ULTIMA]
chr_usadas = []
for _, _, ch in tramos:
    for pg in sorted(ch):
        if pg not in chr_usadas:
            chr_usadas.append(pg)
chr_ = (chr_usadas + [pg for pg in range(CHR8) if pg not in chr_usadas])[:64]

g = {} if a.sin_grupos else None
if ENTIDADES:
    g, uso_pag, narch, ngrupos, nfijas, quitadas = hacer_grupos_entidades()
    for t in filter(None, a.fijar.split(',')):
        q = int(t, 0)
        g[q] = 0x80
        uso_pag[q] = uso_pag.get(q, 0) + 10**6
    print(f'{narch} combates, {ngrupos} luchadores con grupo, {nfijas} páginas fijas, {quitadas} páginas fuera de los grupos para que quepan')
    pr_ord = [q for q in sorted((q for q in uso_pag if q < 128 and q != ULTIMA), key=lambda q: (-(g.get(q, 0) >> 7), -uso_pag[q]))][:63]
    ch_ord = [q & 0x7F for q in sorted((q for q in uso_pag if q >= 128), key=lambda q: (-(g.get(q, 0) >> 7), -uso_pag[q]))][:64]
    prg = pr_ord + [None] * (63 - len(pr_ord)) + [ULTIMA]
    chr_ = (ch_ord + [q for q in range(CHR8) if q not in ch_ord])[:64]
elif g is None:
    g, nfases, nlargas, ngrupos, malos = hacer_grupos()
    for lado in sorted(malos):
        print(f'{("PRG", "CHR")[lado]}: sin grupos ni fijas (lo de una fase con sus grupos pasa de 48 huecos)')
    for pg in g:                         # las fijas, siempre en el perfil (en lugar de las últimas que no lo son)
        if not g[pg] & 0x80:
            continue
        lista = prg if pg < 128 else chr_
        q = pg & 0x7F
        if q in lista:
            continue
        for i in range(len(lista) - (2 if pg < 128 else 1), -1, -1):
            v = lista[i]
            if v is None or not g.get(v if pg < 128 else 0x80 | v, 0) & 0x80:
                lista[i] = q
                break

if g:                                    # la página de los vectores (hueco 63) siempre fija: con grupos hay muchas cargas por
    g[ULTIMA] = 0x80                     # parada y el reloj podría echarla (la CPU salta a $6700 al leer el vector de la NMI)

sin = list(range(63)) + [ULTIMA]
print(f'{cab.get("rom")}: {sum(t[0] for t in tramos)} fotogramas, {len(set().union(*[t[1] for t in tramos]))} páginas de '
      f'PRG y {len(chr_usadas)} de CHR usadas')
print(f'cargas de PRG (modelo del reloj): sin perfil {cargas(sin, 1, 63)}, con este perfil {cargas(prg, 1, 63)}')
print(f'cargas de CHR (modelo del reloj): sin perfil {cargas(list(range(64)), 2)}, con este perfil {cargas(chr_, 2)}')
frio = list(range(63)) + [ULTIMA] + [0x80 | pg for pg in range(64)]
perf = [0xFF if pg is None else pg for pg in prg] + [0x80 | pg for pg in chr_]
if ENTIDADES:
    for nom, ini in (('con la caché de fábrica', frio), ('con este perfil', perf)):
        n0, c0 = paradas(ini, {})
        ev0 = eventos[:]
        n1, c1 = paradas(ini, g)
        print(f'paradas {nom}, todos los combates seguidos: sin grupos {n0} ({c0} páginas), con grupos {n1} ({c1} páginas)')
        # dentro del combate: a partir del primer cuadro de la primera ronda de cada archivo
        ini_f = []
        f = 0
        for i, c in enumerate(cabs):
            ini_f.append((f + c['combate'].get('combate_ini', 0), f + c['fotogramas']))
            f += c['fotogramas']
        for etq, ev in (('sin grupos', ev0), ('con grupos', eventos)):
            dentro = sum(1 for e in ev if any(a0 <= e < a1 for a0, a1 in ini_f))
            print(f'   {etq}: {dentro} paradas dentro de los combates (de {len(ev)}), {len(ev) / max(1, len(cabs)):.1f} por combate')
elif g:
    print(f'grupos: {nfases} fases ({nlargas} largas), {ngrupos} grupos, '
          f'{sum(1 for v in g.values() if v & 0x80)} páginas fijas')
    for nom, ini in (('con la caché de fábrica (sin perfil)', frio), ('con este perfil', perf)):
        n0, c0 = paradas(ini, {})
        n1, c1 = paradas(ini, g)
        print(f'paradas {nom}: sin grupos {n0} ({c0} páginas), con grupos {n1} ({c1} páginas)')

s = bytearray(512)
s[0:4] = b'N8C5'
s[4] = PRG16
s[5] = CHR8
for i, pg in enumerate(prg):
    s[16 + i] = 0xFF if pg is None else pg
for i, pg in enumerate(chr_):
    s[80 + i] = 0x80 | pg
for pg, v in g.items():
    s[144 + pg] = v
pathlib.Path(a.salida).write_bytes(bytes(s))
print(f'{a.salida}: 512 bytes')
