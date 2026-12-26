#!/usr/bin/env python3
"""ovl_textos.py SALIDA/ — los textos de los overlays que no caben en el bloque de idioma del OS (127 textos como mucho): los de
la pantalla de trucos (gg.s: gg_textos.inc) y los de Opciones (opciones.s: opc_textos.inc), con los códigos de la fuente de
cada idioma (fuente.py). GPL-3.0-or-later.

En cada overlay va un hueco de tamaño fijo con el inglés; los demás idiomas están en EDFC/LANG.BIN (textos.py: un sector por
idioma y overlay) y se copian encima al abrir la pantalla. Un hueco es una tabla de desplazamientos (2 bytes por texto, desde su
principio) y las cadenas de 0 terminado; un texto repetido se guarda una sola vez.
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
    'ru': ('Коды: ', 'применён', 'не найден', 'неверный', 'Вверх/вниз  A: вкл/выкл', 'Start: играть  B: назад',
           'Включено кодов: #', 'Неверных: #', 'В файле нет кодов'),
}
GG_TAM = 256
# 0 y 1 etiqueta y descripción de «RESET reinicia el juego», 2 y 3 las de «Save states»; la página de save states: 4-7 Abajo,
# Arriba, Izquierda, Derecha, 8-10 guardar, cargar y menú, 11 y 12 la nota, 13 desactivada (una combinación), 14 y 15 activado o desactivado, 16 y 17 los
# mensajes de guardar y cargar (etiqueta y nota), 18 y 19 etiqueta y descripción de «Ocultar carpeta EDFC»
OPC_MAX = (20, 28, 20, 28, 9, 9, 9, 9, 8, 8, 8, 28, 28, 14, 11, 11, 12, 28, 20, 28)
OPC = {
    'en': ('RESET restarts game', 'Hold RESET 3 s: to the menu', 'Save states', 'Press A: turn on, buttons',
           'Down', 'Up', 'Left', 'Right', 'Save', 'Load', 'Menu', 'Menu: in-game menu', '(slots 1-4)', 'Off', 'On', 'Off', 'Messages', 'Messages: on save and load', 'Hide EDFC folder',
           'Only in this menu'),
    'es': ('RESET reinicia juego', 'Mantén RESET 3 s: al menú', 'Save states', 'Pulsa A: activar y botones',
           'Abajo', 'Arriba', 'Izquierda', 'Derecha', 'Guardar', 'Cargar', 'Menú', 'Menú: menú en el juego', '(ranuras 1-4)', 'Desactivada', 'Activado', 'Desactivado', 'Mensaje', 'Mensaje: al guardar y cargar', 'Ocultar carpeta EDFC',
           'Solo en este menú'),
    'pt': ('RESET reinicia jogo', 'Segure RESET 3 s: ao menu', 'Save states', 'Aperte A: ativar e teclas',
           'Baixo', 'Cima', 'Esquerda', 'Direita', 'Salvar', 'Carregar', 'Menu', 'Menu: menu no jogo', '(slots 1-4)', 'Desativada', 'Ativado', 'Desativado', 'Aviso', 'Aviso: ao salvar e carregar', 'Ocultar pasta EDFC',
           'Só neste menu'),
    'de': ('RESET startet neu', 'RESET 3 s halten: zum Menü', 'Save states', 'A: einschalten und Tasten',
           'Runter', 'Hoch', 'Links', 'Rechts', 'Sichern', 'Laden', 'Menü', 'Menü: Menü im Spiel', '(Slots 1-4)', 'Aus', 'An', 'Aus', 'Meldung', 'Meldung: beim Sichern, Laden', 'EDFC ausblenden',
           'Nur in diesem Menü'),
    'fr': ('RESET relance le jeu', 'Tenir RESET 3 s : au menu', 'Save states', 'A : activer et boutons',
           'Bas', 'Haut', 'Gauche', 'Droite', 'Sauver', 'Charger', 'Menu', 'Menu : menu en jeu', '(slots 1-4)', 'Désactivé', 'Activé', 'Désactivé', 'Message', 'Message : sauver et charger', 'Masquer dossier EDFC',
           'Seulement dans ce menu'),
    'pl': ('RESET restartuje grę', 'Trzymaj RESET 3 s: do menu', 'Save states', 'A: włącz i wybierz klawisze',
           'Dół', 'Góra', 'Lewo', 'Prawo', 'Zapisz', 'Wczytaj', 'Menu', 'Menu: menu w grze', '(sloty 1-4)', 'Wyłączone', 'Włączone', 'Wyłączone', 'Komunikaty', 'Komunikaty: zapis, wczytanie', 'Ukryj folder EDFC',
           'Tylko w tym menu'),
    'ru': ('RESET: игра заново', 'Держать RESET 3 с: в меню', 'Save states', 'A: включить и кнопки',
           'Вниз', 'Вверх', 'Влево', 'Вправо', 'Запись', 'Загрузка', 'Меню', 'Меню: меню в игре', '(слоты 1-4)', 'Выключено', 'Включено', 'Выключено', 'Сообщения', 'Сообщения: запись, загрузка', 'Скрыть папку EDFC',
           'Только в этом меню'),
}
OPC_TAM = 512


def bloque(textos, idioma, tam):
    """Tabla de desplazamientos y cadenas, hasta `tam` bytes (relleno con ceros)."""
    tabla, cadenas, vistos = bytearray(), bytearray(), {}
    for t in textos:
        if t not in vistos:
            vistos[t] = 2 * len(textos) + len(cadenas)
            cadenas += bytes(fuente.codigo(c, idioma) for c in t) + b'\0'
        tabla += vistos[t].to_bytes(2, 'little')
    b = bytes(tabla + cadenas)
    assert len(b) <= tam, (idioma, len(b), tam)
    return b.ljust(tam, b'\0')


def revisar(textos, maximos):
    for i in IDIOMAS:
        assert len(textos[i]) == len(maximos), i
        for t, m in zip(textos[i], maximos):
            assert len(t) <= m, (i, t, len(t), m)


def gg(idioma):
    revisar(GG, GG_MAX)
    return bloque(GG[idioma], idioma, GG_TAM)


def opc(idioma):
    """Los textos de Opciones y, el último (PROP_NOM), el nombre del idioma."""
    revisar(OPC, OPC_MAX)
    return bloque(OPC[idioma] + (NOMBRES[IDIOMAS.index(idioma)],), idioma, OPC_TAM)


def inc(datos):
    return ['; generado por herramientas/ovl_textos.py: no editar'] + [
        '        .byte   ' + ', '.join(f'${x:02X}' for x in datos[k:k + 16]) for k in range(0, len(datos), 16)]


def main():
    for nombre, lineas in (('gg_textos.inc', inc(gg('en'))), ('opc_textos.inc', [f'PROP_NOM = {len(OPC_MAX)}'] + inc(opc('en')))):
        with open(os.path.join(sys.argv[1], nombre), 'w') as f:
            f.write('\n'.join(lineas) + '\n')


if __name__ == '__main__':
    main()
