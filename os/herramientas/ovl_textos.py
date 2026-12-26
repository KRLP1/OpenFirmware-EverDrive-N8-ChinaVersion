#!/usr/bin/env python3
"""ovl_textos.py SALIDA/ — los textos de los overlays que no caben en el bloque de idioma del OS (127 textos como mucho): los de
la pantalla de trucos (gg.s: gg_textos.inc) y los de Opciones (opciones.s: opc_textos.inc), en los seis idiomas, con los
códigos de la fuente (fuente.py). GPL-3.0-or-later.

El orden de los idiomas es el de textos.py (IDIOMAS). Un texto repetido se guarda una sola vez.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fuente  # noqa: E402
from textos import IDIOMAS, NOMBRES  # noqa: E402

# 0 título, 1 aplicado, 2 no encontrado, 3 no válido (hasta 10 letras), 4 y 5 ayuda de las filas 26 y 27 (hasta 30),
# 6 y 7 el aviso («#» = un número), 8 sin trucos (hasta 28)
GG_MAX = (12, 10, 10, 10, 30, 30, 28, 28, 28)
GG = {
    'en': ('Cheats: ', 'applied', 'not found', 'invalid', 'Up/Down  A: on/off', 'Start: launch  B: back',
           'Cheats on: #', 'Invalid: #', 'No cheats in the file'),
    'es': ('Trucos: ', 'aplicado', 'no hallado', 'no válido', 'Arriba/abajo  A: sí/no', 'Start: lanzar  B: volver',
           'Trucos activos: #', 'No válidos: #', 'El archivo no tiene trucos'),
    'pt': ('Truques: ', 'aplicado', 'não achado', 'inválido', 'Cima/baixo  A: sim/não', 'Start: iniciar  B: voltar',
           'Truques ativos: #', 'Inválidos: #', 'O arquivo não tem truques'),
    'de': ('Cheats: ', 'aktiv', 'fehlt', 'ungültig', 'Hoch/runter  A: ein/aus', 'Start: Spiel  B: zurück',
           'Cheats aktiv: #', 'Ungültig: #', 'Datei ohne Cheats'),
    'fr': ('Codes : ', 'appliqué', 'introuvé', 'non valide', 'Haut/bas  A : oui/non', 'Start : lancer  B : retour',
           'Codes actifs : #', 'Non valides : #', 'Fichier sans codes'),
    'pl': ('Kody: ', 'aktywny', 'brak', 'błędny', 'Góra/dół  A: wł./wył.', 'Start: graj  B: wróć',
           'Aktywne kody: #', 'Błędne: #', 'Brak kodów w pliku'),
}
# 0 y 1 etiqueta y descripción de «RESET reinicia el juego», 2 y 3 las de «Save states»; la página de save states: 4-7 Abajo,
# Arriba, Izquierda, Derecha, 8-10 guardar, cargar y menú, 11 y 12 la nota, 13 desactivada (una combinación), 14 y 15 activado o desactivado, 16 y 17 los
# mensajes de guardar y cargar (etiqueta y nota)
OPC_MAX = (20, 28, 20, 28, 9, 9, 9, 9, 8, 8, 8, 28, 28, 14, 11, 11, 12, 28)
OPC = {
    'en': ('RESET restarts game', 'Hold RESET 3 s: to the menu', 'Save states', 'Press A: turn on, buttons',
           'Down', 'Up', 'Left', 'Right', 'Save', 'Load', 'Menu', 'Menu: in-game menu', '(slots 1-4)', 'Off', 'On', 'Off', 'Messages', 'Messages: on save and load'),
    'es': ('RESET reinicia juego', 'Mantén RESET 3 s: al menú', 'Save states', 'Pulsa A: activar y botones',
           'Abajo', 'Arriba', 'Izquierda', 'Derecha', 'Guardar', 'Cargar', 'Menú', 'Menú: menú en el juego', '(ranuras 1-4)', 'Desactivada', 'Activado', 'Desactivado', 'Mensaje', 'Mensaje: al guardar y cargar'),
    'pt': ('RESET reinicia jogo', 'Segure RESET 3 s: ao menu', 'Save states', 'Aperte A: ativar e teclas',
           'Baixo', 'Cima', 'Esquerda', 'Direita', 'Salvar', 'Carregar', 'Menu', 'Menu: menu no jogo', '(slots 1-4)', 'Desativada', 'Ativado', 'Desativado', 'Aviso', 'Aviso: ao salvar e carregar'),
    'de': ('RESET startet neu', 'RESET 3 s halten: zum Menü', 'Save states', 'A: einschalten und Tasten',
           'Runter', 'Hoch', 'Links', 'Rechts', 'Sichern', 'Laden', 'Menü', 'Menü: Menü im Spiel', '(Slots 1-4)', 'Aus', 'An', 'Aus', 'Meldung', 'Meldung: beim Sichern, Laden'),
    'fr': ('RESET relance le jeu', 'Tenir RESET 3 s : au menu', 'Save states', 'A : activer et boutons',
           'Bas', 'Haut', 'Gauche', 'Droite', 'Sauver', 'Charger', 'Menu', 'Menu : menu en jeu', '(slots 1-4)', 'Désactivé', 'Activé', 'Désactivé', 'Message', 'Message : sauver et charger'),
    'pl': ('RESET restartuje grę', 'Trzymaj RESET 3 s: do menu', 'Save states', 'A: włącz i wybierz klawisze',
           'Dół', 'Góra', 'Lewo', 'Prawo', 'Zapisz', 'Wczytaj', 'Menu', 'Menu: menu w grze', '(sloty 1-4)', 'Wyłączone', 'Włączone', 'Wyłączone', 'Komunikaty', 'Komunikaty: zapis, wczytanie'),
}


def cod(t):
    b = bytes(fuente.codigo(c) for c in t) + b'\0'
    assert b.find(0) == len(t), t
    return b


def db(b):
    return '        .byte   ' + ', '.join(f'${x:02X}' for x in b)


def revisar(textos, maximos):
    for i in IDIOMAS:
        assert len(textos[i]) == len(maximos), i
        for t, m in zip(textos[i], maximos):
            assert len(t) <= m, (i, t, len(t), m)


def gg():
    revisar(GG, GG_MAX)
    n = len(GG_MAX)
    out = ['; generado por herramientas/ovl_textos.py: no editar',
           '; el texto k del idioma i: base (gb_lo/hi,i) + goff[gx,i + k]', f'GG_TXT_N = {n}',
           'gx:     .byte   ' + ', '.join(str(n * k) for k in range(len(IDIOMAS))),
           'gb_lo:  .byte   ' + ', '.join(f'<gt_{i}' for i in IDIOMAS),
           'gb_hi:  .byte   ' + ', '.join(f'>gt_{i}' for i in IDIOMAS), 'goff:']
    datos = []
    for i in IDIOMAS:
        off, b = [], bytearray()
        for t in GG[i]:
            off.append(len(b))
            b += cod(t)
        assert len(b) <= 256, i
        out.append('        .byte   ' + ', '.join(map(str, off)))
        datos.append((i, b))
    for i, b in datos:
        out += [f'gt_{i}:', db(b)]
    return out


def opc():
    revisar(OPC, OPC_MAX)
    n = len(OPC_MAX)
    vistos = {}
    for t in [t for i in IDIOMAS for t in OPC[i]] + list(NOMBRES):
        vistos.setdefault(t, f'ot_{len(vistos)}')
    todos = [vistos[t] for i in IDIOMAS for t in OPC[i]] + [vistos[t] for t in NOMBRES]
    out = ['; generado por herramientas/ovl_textos.py: no editar',
           '; el texto k del idioma i: prop_lo/hi[prop_x,i + k]; detrás, desde PROP_NOM, los nombres de los idiomas',
           f'PROP_NOM = {n * len(IDIOMAS)}',
           'prop_x: .byte   ' + ', '.join(str(n * k) for k in range(len(IDIOMAS)))]
    for s, nombre in (('<', 'prop_lo:'), ('>', 'prop_hi:')):
        out.append(nombre)
        out += ['        .byte   ' + ', '.join(s + e for e in todos[k:k + n]) for k in range(0, len(todos), n)]
    for t, e in vistos.items():
        out += [f'{e}:', db(cod(t))]
    return out


def main():
    for nombre, lineas in (('gg_textos.inc', gg()), ('opc_textos.inc', opc())):
        with open(os.path.join(sys.argv[1], nombre), 'w') as f:
            f.write('\n'.join(lineas) + '\n')


if __name__ == '__main__':
    main()
