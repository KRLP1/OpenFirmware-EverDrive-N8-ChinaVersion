#!/usr/bin/env python3
# gen_pantalla.py — genera pantalla.inc para el reproductor NSF: los tiles de más (texto rojo, texto en los
# recuadros negros y los dibujos: barras, botones, banda roja) y los textos fijos ya codificados. GPL-3.0-or-later.
#
# Patrón de fondo (256 tiles): $20-$7A la fuente del OS en el color 1 (ASCII) y $80-$9F los glifos «altos» que usan los
# textos (▶ ◀ y letras con acento, que en la fuente del OS tienen su código de Windows-1252, $81-$FF: aquí van en el tile
# $80 + su posición en `altas`, no en el tile = código, que chocaría con los de más); los tiles de más van desde
# $A0 seguidos ($A0-$FF y luego $10-$1F; el $00 acaba los textos y $02-$0F son repeticiones). Cada uno se arma al arrancar desde un glifo de la fuente o un dibujo propio
# de 1 plano, con un estilo:
#   0 color 1            1 color 2            4 color 3 (los dos planos)
#   2 color 1 sobre 3    3 color 2 sobre 3    (texto en los recuadros blancos)
#   5 color 2 sobre 1    (los iconos de los botones)
#   6 dos dibujos seguidos: el primero es el plano 0 y el segundo el plano 1 (la banda: tres colores)
# Paletas: 0 negro/rojo oscuro/blanco (textos y ayuda), 1 negro/rojo/azul oscuro (barras), 2 verde/gris/blanco
# («Auto»), 3 azul oscuro/blanco/negro (botones). Fondo común: gris claro.
import importlib.util
import pathlib
import sys

SALIDA = sys.argv[1] if len(sys.argv) > 1 else 'pantalla.inc'
IDIOMA = sys.argv[2] if len(sys.argv) > 2 else 'es'       # en, es, pt, de, fr, pl o ru: un banco del reproductor por idioma (Makefile)

# Los textos de cada idioma (el OS copia el banco del idioma del menú: nsf_ovl.s). «no» = el avance automático apagado
# (3 casillas como mucho). Las mayúsculas van sin tilde (el espacio de tiles de más es justo).
TXT = {
    'en': dict(titulo='TITLE:', autor='AUTHOR:', derechos='COPYRIGHT:', pista='TRACK', auto='Auto',
               a_pista='track', a_avance='advance', a_pausa='pause', a_nuevo='restart', a_menu='back to menu', no='off',
               reloj_pausa='PAUSE'),
    'es': dict(titulo='TITULO:', autor='AUTOR:', derechos='DERECHOS:', pista='PISTA', auto='Auto',
               a_pista='pista', a_avance='avance', a_pausa='pausa', a_nuevo='de nuevo', a_menu='volver al menú', no='no',
               reloj_pausa='PAUSA'),
    'pt': dict(titulo='TITULO:', autor='AUTOR:', derechos='DIREITOS:', pista='FAIXA', auto='Auto',
               a_pista='faixa', a_avance='avanço', a_pausa='pausa', a_nuevo='de novo', a_menu='voltar ao menu', no='não', reloj_pausa='PAUSA'),
    'de': dict(titulo='TITEL:', autor='AUTOR:', derechos='RECHTE:', pista='TRACK', auto='Auto',
               a_pista='Track', a_avance='Dauer', a_pausa='Pause', a_nuevo='neu', a_menu='zum Menü', no='aus', reloj_pausa='PAUSE'),
    'fr': dict(titulo='TITRE:', autor='AUTEUR:', derechos='DROITS:', pista='PISTE', auto='Auto',
               a_pista='piste', a_avance='durée', a_pausa='pause', a_nuevo='début', a_menu='retour au menu', no='non', reloj_pausa='PAUSE'),
    'pl': dict(titulo='TYTUŁ:', autor='AUTOR:', derechos='PRAWA:', pista='UTWÓR', auto='Auto',
               a_pista='utwór', a_avance='czas', a_pausa='pauza', a_nuevo='od nowa', a_menu='powrót do menu', no='nie', reloj_pausa='PAUZA'),
    'ru': dict(titulo='ТРЕК:', autor='АВТОР:', derechos='ПРАВА:', pista='НОМЕР', auto='Авто',
               a_pista='трек', a_avance='время', a_pausa='пауза', a_nuevo='заново', a_menu='выход в меню', no='нет', reloj_pausa='ПАУЗА'),
}[IDIOMA]
# las letras rusas con el mismo dibujo que una latina usan la latina: ahorran tiles de más
if IDIOMA == 'ru':
    TXT = {k: t.translate(str.maketrans('АВЕКМНОРСТХаеорсух', 'ABEKMHOPCTXaeopcyx')) for k, t in TXT.items()}

# códigos de la fuente del OS (fuente.glf: $20-$FF, Windows-1252; herramientas/fuente.py)
_ruta = pathlib.Path(__file__).resolve().parent.parent / 'herramientas' / 'fuente.py'
_esp = importlib.util.spec_from_file_location('fuente', _ruta)
FUENTE = importlib.util.module_from_spec(_esp)
_esp.loader.exec_module(FUENTE)

ALTAS = []          # códigos de la fuente $80-$FF que usa el reproductor, en orden de primer uso: el tile $80 + índice
def alta(cod):
    if cod not in ALTAS: ALTAS.append(cod)
    assert len(ALTAS) <= 32, 'demasiados glifos altos ($80-$9F)'
    return cod

# dibujos propios (8 filas, bit 7 = izquierda)
GRAF = {
    # la banda (estilo 6): plano 0 = la raya del centro, plano 1 = las tres rayas -> rojo oscuro, blanco, rojo oscuro
    'banda':   [0x00, 0x00, 0x00, 0xFF, 0xFF, 0x00, 0x00, 0x00],
    'banda2':  [0xFF, 0xFF, 0x00, 0xFF, 0xFF, 0x00, 0xFF, 0xFF],
    'lleno':   [0xFF] * 7 + [0x00],
    'llenod':  [0xFC] * 7 + [0x00],
    'vacioi':  [0xFF, 0x80, 0x80, 0x80, 0x80, 0x80, 0xFF, 0x00],
    'vaciom':  [0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x00],
    'vaciod':  [0xFC, 0x04, 0x04, 0x04, 0x04, 0x04, 0xFC, 0x00],
    'vacio1':  [0xFC, 0x84, 0x84, 0x84, 0x84, 0x84, 0xFC, 0x00],     # barra de un tile (más de 15 canales)
    'bloque':  [0x00, 0x7E, 0x7E, 0x7E, 0x7E, 0x7E, 0x7E, 0x00],
    'arriba':  [0x10, 0x38, 0x38, 0x7C, 0x7C, 0xFE, 0x00, 0x00],
    'abajo':   [0x00, 0xFE, 0x7C, 0x7C, 0x38, 0x38, 0x10, 0x00],
    # botones (4x4 tiles) rellenos: esquinas redondeadas y el resto del marco lleno
    'm_si': [0x3F, 0x7F] + [0xFF] * 6, 'm_sd': [0xFC, 0xFE] + [0xFF] * 6,
    'm_ii': [0xFF] * 6 + [0x7F, 0x3F], 'm_id': [0xFF] * 6 + [0xFE, 0xFC],
    'pleno': [0xFF] * 8,
}
# iconos de 16x16 (filas de 16 bits) -> 4 tiles: arriba-izq, arriba-der, abajo-izq, abajo-der
ICONOS = {
    'play':  [0x0000, 0x0C00, 0x0F00, 0x0FC0, 0x0FF0, 0x0FFC, 0x0FFE, 0x0FFE, 0x0FFC, 0x0FF0, 0x0FC0, 0x0F00, 0x0C00, 0, 0, 0],
    'pausa': [0x0000] + [0x1E78] * 12 + [0, 0, 0],
    'izq':   [0x0000, 0x0202, 0x0606, 0x0E0E, 0x1E1E, 0x3E3E, 0x7E7E, 0x7E7E, 0x3E3E, 0x1E1E, 0x0E0E, 0x0606, 0x0202, 0, 0, 0],
    'der':   [0x0000, 0x4040, 0x6060, 0x7070, 0x7878, 0x7C7C, 0x7E7E, 0x7E7E, 0x7C7C, 0x7878, 0x7070, 0x6060, 0x4040, 0, 0, 0],
}
for nom, f in ICONOS.items():
    for q in range(4):
        y0, sh = (q >> 1) * 8, 8 if (q & 1) == 0 else 0
        GRAF[f'{nom}{q}'] = [(f[y0 + k] >> sh) & 0xFF for k in range(8)]

tiles = []          # (clave, es_grafico, fuente, estilo)
cod = {}
def tile(clave, graf, src, est):
    if clave in cod: return cod[clave]
    i = len(tiles)
    c = 0xA0 + i if i < 96 else 0x10 + i - 96       # luego $10-$1F ($00 acaba los textos, $02-$0F son repeticiones)
    tiles.append((clave, graf, src, est)); cod[clave] = c
    return c
def glifo(ch):                      # el código de la fuente del OS (los de $80 o más quedan registrados en `altas`)
    c = FUENTE.codigo(ch, IDIOMA)
    return alta(c) if c >= 0x80 else c
def visible(ch):                    # el tile con el que se ve en el texto: el mismo código en ASCII; $80 + índice en `altas` si no
    c = glifo(ch)
    return c if c < 0x80 else 0x80 + ALTAS.index(c)
def rojo(ch):   return tile(('R', ch), False, glifo(ch), 1)
def cblanco(ch):
    if ch in ('▲', '▼'): return tile(('BW', ch), True, 'arriba' if ch == '▲' else 'abajo', 2)
    return tile(('BW', ch), False, glifo(ch), 2)
def crojo(ch):  return tile(('BR', ch), False, glifo(ch), 3)

# orden fijo para lo que el código usa con un número: LLENO en un código múltiplo de 8, LLENOD = LLENO + 1 y las dos
# rojas (la fila de arriba de una barra al máximo) en LLENO + 4 y + 5; cifras seguidas, iconos seguidos
for g in ('lleno', 'llenod'): tile(('G', g), True, g, 4)
for g in ('vacioi', 'vaciom'): tile(('G', g), True, g, 0)
for g in ('lleno', 'llenod'): tile(('GR', g), True, g, 1)
tile(('G', 'vaciod'), True, 'vaciod', 0)
tile(('G', 'banda'), True, 'banda', 6)
tile(('G', 'vacio1'), True, 'vacio1', 0)
assert cod[('G', 'lleno')] % 8 == 0 and cod[('GR', 'lleno')] == cod[('G', 'lleno')] + 4 and cod[('GR', 'llenod')] == cod[('G', 'lleno')] + 5
for d in '0123456789': cblanco(d)
for nom in ('play', 'pausa', 'izq', 'der'):
    for q in range(4): tile(('G', f'{nom}{q}'), True, f'{nom}{q}', 5)
for g in ('m_si', 'm_sd', 'm_ii', 'm_id', 'pleno'): tile(('G', g), True, g, 0)
tile(('BW', 'bloque'), True, 'bloque', 2)
tile(('BR', 'bloque'), True, 'bloque', 3)
NEGRO = cblanco(' ')
cblanco(':')                        # la duración de la pista (NSFe) en «Auto»

# ---- textos: lista de trozos (estilo, texto): 'b' blanco, 'r' rojo, 'cb' / 'cr' en recuadro
def cod_texto(trozos):
    out = []
    for est, t in trozos:
        for ch in t:
            if est == 'b': out.append(visible(ch))
            elif est == 'r': out.append(rojo(ch))
            elif est == 'cb': out.append(cblanco(ch))
            elif est == 'cr': out.append(crojo(ch))
            elif est == 'g': out.append(cod[('G', ch)])
    return out
def fila(f, c): return 0x2000 + f * 32 + c

textos = []         # (dirección, bytes)
def T(f, c, *trozos): textos.append((fila(f, c), cod_texto(trozos)))
def TB(f, c, bytes_): textos.append((fila(f, c), bytes_))

T(1, 1, ('b', 'OPENFIRMWARE - NSF PLAYER'))
T(1, 27, ('r', 'NSF5'))
# (la banda de la fila 2 la dibuja el código: 32 tiles iguales)
T(4, 1, ('r', TXT['titulo']))
T(6, 1, ('r', TXT['autor']))
T(8, 1, ('r', TXT['derechos']))
T(11, 1, ('r', TXT['pista']))
# recuadro de «Auto» (fila 18, columnas 2-29): lo que cambia lo escribe `vivo`
TB(18, 2, [NEGRO] + cod_texto([('cr', TXT['auto'])]) + [NEGRO] * (27 - len(TXT['auto'])))
# botones (filas 20-23) y sus letras (fila 24)
marco = [['m_si', 'pleno', 'pleno', 'm_sd'], ['pleno', None, None, 'pleno'], ['pleno', None, None, 'pleno'], ['m_ii', 'pleno', 'pleno', 'm_id']]
for x, ic in ((7, 'izq'), (14, 'play'), (21, 'der')):
    for y in range(4):
        fila_b = []
        for k, m in enumerate(marco[y]):
            if m: fila_b.append(cod[('G', m)])
            else: fila_b.append(cod[('G', f'{ic}{(y - 1) * 2 + (k - 1)}')])
        TB(20 + y, x, fila_b)
# (las letras L, B, R de la fila 24 van más abajo, ya centradas bajo el icono de cada botón)
# ayuda (filas 25-27, columnas 2-29)
def ayuda(trozos):
    b = cod_texto(trozos)
    assert len(b) <= 27, f'ayuda demasiado larga: {len(b)}'
    return [NEGRO] + b + [NEGRO] * (28 - 1 - len(b))
# la segunda columna de la ayuda empieza siempre en la casilla 16 del recuadro (15 tras el negro inicial)
def dos(a, ta, b, tb):
    iz = cod_texto([('cb', a), ('cb', ' '), ('cr', ta)])
    return ayuda([('cb', a), ('cb', ' '), ('cr', ta), ('cb', ' ' * (15 - len(iz))), ('cb', b), ('cb', ' '), ('cr', tb)])
TB(25, 2, dos('◀▶', TXT['a_pista'], '▲ ▼', TXT['a_avance']))
TB(26, 2, dos('B', TXT['a_pausa'], 'A', TXT['a_nuevo']))
TB(27, 2, ayuda([('cb', 'RESET'), ('cb', ' '), ('cr', TXT['a_menu'])]))

PAUSA = cod_texto([('b', TXT['reloj_pausa'])])

# nombres de los chips en rojo (los que no suenan) y «PAL»
CHIPS = ['VRC6', 'VRC7', 'FDS', 'MMC5', 'N163', '5B']
rojos = [cod_texto([('r', n)]) for n in CHIPS]
pal = cod_texto([('r', 'PAL')])
min_ = cod_texto([('cr', 'min')])
no_ = cod_texto([('cb', (TXT['no'] + '   ')[:3])])

# ---- letras L, B, R (fila 24), centradas bajo el icono de 16 px de su botón: cada letra un PAR de tiles de
# 16 px (el mismo glifo corrido 4 px a la derecha: mitad izquierda | mitad derecha). Antes era un tile suelto en
# la columna izquierda del icono, con la tinta ~4,5 px a la izquierda del centro del símbolo.
# Las mitades van como pseudo-glifos tras `altas` en `fuente` (el `glifo` del reproductor las encuentra por su
# código en la tabla `altas`) y cada una es un tile de más de estilo 0 (color 1, como el texto 'b' normal).
_glifos = FUENTE.glifos(IDIOMA)
propios = {}                                     # pseudo-código $80-$FF -> 8 bytes propios (no los usa ningún texto)
def letra_par(ch):
    c = FUENTE.codigo(ch, IDIOMA)
    assert 0x20 <= c < 0x7B, ch                  # glifo normal del banco, no un «alta»
    g = _glifos[(c - 0x20) * 8:(c - 0x20) * 8 + 8]
    ts = []
    for lado, fila in (('i', [b >> 4 for b in g]), ('d', [(b & 0x0F) << 4 for b in g])):
        p = next(p for p in range(0x80, 0x100) if p not in ALTAS)
        ALTAS.append(p)
        propios[p] = fila
        ts.append(tile(('LETRA', ch, lado), False, p, 0))
    return ts
for col, ch in ((8, 'L'), (15, 'B'), (22, 'R')):   # L = ◀, B = ▶/❚❚ (la pausa), R = ▶
    TB(24, col, letra_par(ch))
assert len(ALTAS) <= 32, 'demasiados glifos altos y propios ($80-$9F)'

assert len(tiles) <= 112, f'demasiados tiles: {len(tiles)}'  # $A0-$FF y $10-$1F

def rle(b):
    # repeticiones: un byte de $02-$0F = el anterior otras tantas veces
    o, i = [], 0
    while i < len(b):
        j = i
        while j < len(b) and b[j] == b[i]: j += 1
        n = j - i
        o.append(b[i]); n -= 1
        while n >= 2:
            k = min(n, 0x0F); o.append(k); n -= k
        o += [b[i]] * n
        i = j
    return o

# glifos de $80-$FF que hacen falta (la fuente sube entera solo hasta $7A): los de ALTAS (textos blancos, tiles de
# más y las mitades propias de L/B/R, que llevan sus bytes en vez de venir de fuente.glf)
altas = ALTAS

L = ['; Generado por gen_pantalla.py: no editar. GPL-3.0-or-later.', f'TILES_N   = {len(tiles)}']
nombres = {('G', g): g for g in GRAF}
for (k, c) in cod.items():
    if k[0] == 'G': L.append(f'T_{k[1].upper():<9} = ${c:02X}')
L += [f'T_CIFRA   = ${cod[("BW", "0")]:02X}             ; cifras 0-9 en el recuadro (seguidas)',
      f'T_NEGRO   = ${NEGRO:02X}', f'T_DOSP    = ${cod[("BW", ":")]:02X}', f'T_BLQ_V   = ${cod[("BW", "bloque")]:02X}', f'T_BLQ_G   = ${cod[("BR", "bloque")]:02X}',
      f'T_PLAY    = ${cod[("G", "play0")]:02X}             ; 4 tiles: ▶ (y luego los 4 de ❚❚)', f'T_PAUSA   = ${cod[("G", "pausa0")]:02X}',
      f'T_MIN_M   = ${min_[0]:02X}', f'T_MIN_I   = ${min_[1]:02X}', f'T_MIN_N   = ${min_[2]:02X}',
      f'T_NO_1    = ${no_[0]:02X}', f'T_NO_2    = ${no_[1]:02X}', f'T_NO_3    = ${no_[2]:02X}']
# la palabra del reloj en pausa (5 letras, códigos de la fuente: como las cifras del reloj), por idioma
assert len(TXT['reloj_pausa']) == 5
L += [f'PAUSA_{i + 1}   = ${c:02X}' for i, c in enumerate(PAUSA)]
L.append('.segment "FUENTE"')
L.append('fuente: .incbin "fuente.glf", 0, 728          ; $20-$7A (` { | } ~ no: sitio)')
for a in altas:
    if a in propios:                       # las mitades de L/B/R: bytes propios, no un glifo de fuente.glf
        L.append('        .byte ' + ', '.join(f'${b:02X}' for b in propios[a]) + f'   ; ${a:02X}')
    else:
        L.append(f'        .incbin "fuente.glf", ${(a - 0x20) * 8:03X}, 8  ; ${a:02X}')
L.append(f'ALTAS_N   = {len(altas)}')
L.append('.segment "RODATA"')
L.append('altas:  .byte ' + ', '.join(f'${a:02X}' for a in altas))
# tabla de tiles: estilo (bit 7 = dibujo propio) y fuente (código de la fuente o posición del dibujo: índice x 8)
gl = list(GRAF.keys())
assert gl.index('banda2') == gl.index('banda') + 1
assert len(gl) * 8 <= 256, f'demasiados dibujos: {len(gl)} (la posición va en un byte)'
L.append('tiles_est: .byte ' + ', '.join(f'${(0x80 if g else 0) | e:02X}' for _, g, s, e in tiles))
L.append('tiles_src: .byte ' + ', '.join(f'${(gl.index(s) * 8 if g else s):02X}' for _, g, s, e in tiles))
L.append('graficos:')
for g in gl: L.append(f'        .byte ' + ', '.join(f'${b:02X}' for b in GRAF[g]) + f'   ; {g}')
# junta los textos cercanos (el hueco va en espacios: la pantalla ya está borrada) si sale más corto que otra entrada
textos.sort()
juntos = [list(textos[0])]
for d, b in textos[1:]:
    d0, b0 = juntos[-1]; g = d - (d0 + len(b0))
    assert g >= 0, f'textos solapados en ${d:04X}'
    if g <= 2 or (g <= 32 and b0[-1] != 0x20):
        juntos[-1][1] = b0 + [0x20] * g + b
    else:
        juntos.append([d, b])
textos = juntos
L.append('.segment "TEXTOS"')
L.append('textos:')
for d, b in textos:
    L.append(f'        .byte ${d >> 8:02X}, ${d & 0xFF:02X}, ' + ', '.join(f'${x:02X}' for x in rle(b)) + ', 0')
L.append('        .byte 0')
L.append('.segment "RODATA"')
L.append('ch_rojo:')
ini, o = [], 0
for n, b in zip(CHIPS, rojos):
    L.append('        .byte ' + ', '.join(f'${x:02X}' for x in b) + f', 0   ; {n}'); ini.append(o); o += len(b) + 1
L.append('ch_rojo_ini: .byte ' + ', '.join(str(x) for x in ini))
L.append('txt_pal: .byte ' + ', '.join(f'${x:02X}' for x in pal) + ', 0')
open(SALIDA, 'w').write('\n'.join(L) + '\n')
print(f'{SALIDA}: {len(tiles)} tiles de más, {sum(len(rle(b)) + 3 for _, b in textos) + 1} bytes de textos, {len(altas)} glifos altos')
