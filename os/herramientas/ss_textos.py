#!/usr/bin/env python3
"""ss_textos.py — los textos del menú y de los mensajes de los save states dentro del juego (os/src/ss_res.s), en los tres
idiomas del OS, con los códigos de la fuente (fuente.py). GPL-3.0-or-later.

El bloque de idioma del OS (textos.json) está lleno, así que estos van aparte: un bloque por idioma con una tabla de
desplazamientos (2 bytes por texto, desde el principio del bloque) y las cadenas terminadas en 0. ss_res.s copia al lanzar
el del idioma del menú a su zona residente (SS_TXT_MAX bytes como mucho).

Uso: ss_textos.py salida.inc [glifos.inc]
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fuente  # noqa: E402

# (id, inglés, español, portugués). Las que acaban en espacio llevan detrás el número de la ranura.
TEXTOS = [
    ('TITULO',   'SAVE STATES', 'SAVE STATES', 'SAVE STATES'),
    ('GUARDAR',  'Save to slot ', 'Guardar en la ranura ', 'Salvar no slot '),
    ('CARGAR',   'Load slot ', 'Cargar la ranura ', 'Carregar o slot '),
    ('JUEGO',    'Back to the game', 'Volver al juego', 'Voltar ao jogo'),
    ('MENU_OS',  'Back to the OS menu', 'Volver al menú del OS', 'Voltar ao menu do OS'),
    ('RANURA',   'Slot ', 'Ranura ', 'Slot '),
    ('OCUPADA',  ': saved', ': ocupada', ': ocupado'),
    ('VACIA',    ': empty', ': vacía', ': vazio'),
    ('GUARDADO', 'Saved to slot ', 'Guardado en la ranura ', 'Salvo no slot '),
    ('CARGADO',  'Loaded slot ', 'Cargada la ranura ', 'Carregado o slot '),
    ('NADA',     'Nothing in slot ', 'Nada en la ranura ', 'Nada no slot '),
    ('ERROR_SD', 'SD card error', 'Error de la SD', 'Erro no cartão SD'),
    ('SOLO_RAM', 'Saved in memory only', 'Guardado solo en memoria', 'Salvo só na memória'),
    ('DE_RAM',   'Loaded from memory', 'Cargado de memoria', 'Carregado da memória'),
    ('NADA_RAM', 'Nothing saved', 'Nada guardado', 'Nada salvo'),
    ('AYUDA',    'A OK  B back  ◀▶ slot', 'A elige  B vuelve  ◀▶ ranura', 'A OK  B voltar  ◀▶ slot'),
    ('SIN_SD',   'No file: memory only', 'Sin archivo: solo memoria', 'Sem arquivo: só memória'),
]
MAX_COL = 28


def bloque(i):
    cadenas = [bytes(fuente.codigo(c) for c in t[i]) + b'\0' for t in TEXTOS]
    for t, c in zip(TEXTOS, cadenas):
        assert len(c) - 1 + (1 if t[i].endswith(' ') else 0) <= MAX_COL, (t[0], t[i])
    tabla = 2 * len(TEXTOS)
    desp, salida = [], bytearray()
    for c in cadenas:
        desp.append(tabla + len(salida))
        salida += c
    return bytes(b for d in desp for b in (d & 0xFF, d >> 8)) + bytes(salida)


def glifos():
    """Los caracteres de la mitad alta de la fuente que usan los textos: con la CHR prestada (juegos con 512 KiB de CHR-ROM)
    los pone ss_prog.s; los de $20-$7F están en la ROM del OS."""
    usados = sorted({fuente.codigo(c) for t in TEXTOS for s in t[1:] for c in s if fuente.codigo(c) >= 0x80})
    datos = fuente.glifos()
    return [(c, datos[(c - 0x20) * 8:(c - 0x20) * 8 + 8]) for c in usados]


def main():
    bloques = [bloque(i) for i in (1, 2, 3)]
    lineas = ['; generado por herramientas/ss_textos.py: no editar', f'SS_TXT_N = {len(TEXTOS)}']
    lineas += [f'ST_{t[0]} = {2 * k}' for k, t in enumerate(TEXTOS)]
    lineas.append(f'SS_TXT_MAX = {max(len(b) for b in bloques)}')
    for nombre, b in zip(('en', 'es', 'pt'), bloques):
        lineas.append(f'ss_txt_{nombre}:')
        for k in range(0, len(b), 16):
            lineas.append('        .byte   ' + ', '.join(f'${x:02X}' for x in b[k:k + 16]))
    lineas.append('ss_txt_fin:')
    with open(sys.argv[1], 'w') as f:
        f.write('\n'.join(lineas) + '\n')
    if len(sys.argv) > 2:
        with open(sys.argv[2], 'w') as f:
            f.write('; generado por herramientas/ss_textos.py: no editar. Código (alto y bajo de su sitio en la PPU: código x 16) y glifo\n')
            for c, g in glifos():
                f.write(f'        .byte   ${c >> 4:02X}, ${(c << 4) & 0xF0:02X}, ' + ', '.join(f'${x:02X}' for x in g) + '\n')


if __name__ == '__main__':
    main()
