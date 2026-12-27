#!/usr/bin/env python3
"""ss_textos.py — los textos del menú y de los mensajes de los save states dentro del juego (os/src/ss_res.s), en los siete
idiomas del OS, con los códigos de la fuente de cada uno (fuente.py). GPL-3.0-or-later.

El bloque de idioma del OS (textos.json) está lleno, así que estos van aparte: un bloque por idioma con una tabla de
desplazamientos (2 bytes por texto, desde el principio del bloque) y las cadenas terminadas en 0. El inglés va en el
overlay 5; los demás, en LANG.BIN (textos.py), de donde ss_res.s lee al lanzar el del idioma del menú (SS_TXT_MAX bytes como mucho).

Uso: ss_textos.py salida.inc [glifos.inc]
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fuente  # noqa: E402

# (id, inglés, español, portugués, alemán, francés, polaco, ruso). Las que acaban en espacio llevan detrás el número de la ranura.
TEXTOS = [
    ('TITULO',   'SAVE STATES', 'SAVE STATES', 'SAVE STATES',
                 'SAVE STATES', 'SAVE STATES', 'SAVE STATES', 'SAVE STATES'),
    ('GUARDAR',  'Save to slot ', 'Guardar en la ranura ', 'Salvar no slot ',
                 'Speichern in Slot ', 'Sauvegarder : slot ', 'Zapisz w slocie ', 'Сохранить: слот '),
    ('CARGAR',   'Load slot ', 'Cargar la ranura ', 'Carregar o slot ',
                 'Laden: Slot ', 'Charger : slot ', 'Wczytaj slot ', 'Загрузить: слот '),
    ('JUEGO',    'Back to the game', 'Volver al juego', 'Voltar ao jogo',
                 'Zurück zum Spiel', 'Retour au jeu', 'Powrót do gry', 'Вернуться в игру'),
    ('MENU_OS',  'Back to the OS menu', 'Volver al menú del OS', 'Voltar ao menu do OS',
                 'Zurück zum OS-Menü', "Retour au menu de l'OS", 'Powrót do menu OS', 'Выйти в меню OS'),
    ('RANURA',   'Slot ', 'Ranura ', 'Slot ',
                 'Slot ', 'Slot ', 'Slot ', 'Слот '),
    ('OCUPADA',  ': saved', ': ocupada', ': ocupado',
                 ': belegt', ' : occupé', ': zajęty', ': занят'),
    ('VACIA',    ': empty', ': vacía', ': vazio',
                 ': leer', ' : vide', ': pusty', ': пуст'),
    ('GUARDADO', 'Saved to slot ', 'Guardado en la ranura ', 'Salvo no slot ',
                 'Gespeichert in Slot ', 'Sauvegardé : slot ', 'Zapisano w slocie ', 'Сохранено: слот '),
    ('CARGADO',  'Loaded slot ', 'Cargada la ranura ', 'Carregado o slot ',
                 'Geladen: Slot ', 'Chargé : slot ', 'Wczytano slot ', 'Загружено: слот '),
    ('NADA',     'Nothing in slot ', 'Nada en la ranura ', 'Nada no slot ',
                 'Nichts in Slot ', 'Rien dans le slot ', 'Pusto w slocie ', 'Пусто: слот '),
    ('ERROR_SD', 'SD card error', 'Error de la SD', 'Erro no cartão SD',
                 'Fehler der SD-Karte', 'Erreur de la carte SD', 'Błąd karty SD', 'Ошибка SD-карты'),
    ('SOLO_RAM', 'Saved in memory only', 'Guardado solo en memoria', 'Salvo só na memória',
                 'Nur im Speicher gesichert', 'Gardé en mémoire seulement', 'Zapisano tylko w pamięci', 'Сохранено только в памяти'),
    ('DE_RAM',   'Loaded from memory', 'Cargado de memoria', 'Carregado da memória',
                 'Aus dem Speicher geladen', 'Chargé depuis la mémoire', 'Wczytano z pamięci', 'Загружено из памяти'),
    ('NADA_RAM', 'Nothing saved', 'Nada guardado', 'Nada salvo',
                 'Nichts gespeichert', 'Rien de sauvegardé', 'Nic nie zapisano', 'Ничего не сохранено'),
    ('AYUDA',    'A OK  B back  ◀▶ slot', 'A elige  B vuelve  ◀▶ ranura', 'A OK  B voltar  ◀▶ slot',
                 'A OK  B zurück  ◀▶ Slot', 'A OK  B retour  ◀▶ slot', 'A OK  B wróć  ◀▶ slot', 'A OK  B назад  ◀▶ слот'),
    ('SIN_SD',   'No file: memory only', 'Sin archivo: solo memoria', 'Sem arquivo: só memória',
                 'Keine Datei: nur Speicher', 'Sans fichier : mémoire seule', 'Brak pliku: tylko pamięć', 'Нет файла: только память'),
]
MAX_COL = 28
IDIOMAS = ('en', 'es', 'pt', 'de', 'fr', 'pl', 'ru')                # (el orden de textos.py)


def bloque(idioma):
    i = 1 + IDIOMAS.index(idioma)
    cadenas = [bytes(fuente.codigo(c, idioma) for c in t[i]) + b'\0' for t in TEXTOS]
    for t, c in zip(TEXTOS, cadenas):
        assert len(c) - 1 + (1 if t[i].endswith(' ') else 0) <= MAX_COL, (t[0], t[i])
        assert t[0] not in ('GUARDAR', 'CARGAR') or len(c) - 1 + 3 <= MAX_COL - 3, (t[0], t[i])     # en la columna 5, con ◀N▶ detrás
    tabla = 2 * len(TEXTOS)
    desp, salida = [], bytearray()
    for c in cadenas:
        desp.append(tabla + len(salida))
        salida += c
    return bytes(b for d in desp for b in (d & 0xFF, d >> 8)) + bytes(salida)


def glifos(idioma):
    """Los caracteres de la mitad alta de la fuente que usan los textos del idioma: con la CHR prestada (juegos con 512 KiB de
    CHR-ROM) los pone ss_prog.s; los de $20-$7F están en la ROM del OS. Un byte con cuántos son y, de cada uno, su código y sus 8 bytes."""
    i = 1 + IDIOMAS.index(idioma)
    usados = sorted({c for t in TEXTOS for c in (fuente.codigo(x, idioma) for x in t[i]) if c >= 0x80} | {fuente.codigo(fuente.CURSOR)})
    datos = fuente.glifos(idioma)
    return bytes([len(usados)]) + b''.join(bytes([c]) + datos[(c - 0x20) * 8:(c - 0x20) * 8 + 8] for c in usados)


def main():
    bloques = [bloque(i) for i in IDIOMAS]
    lineas = ['; generado por herramientas/ss_textos.py: no editar', f'SS_TXT_N = {len(TEXTOS)}']
    lineas += [f'ST_{t[0]} = {2 * k}' for k, t in enumerate(TEXTOS)]
    lineas.append(f'SS_TXT_MAX = {max(len(b) for b in bloques)}')
    for nombre, b in (('en', bloques[0]),):         # los demás, en LANG.BIN (textos.py)
        lineas.append(f'ss_txt_{nombre}:')
        for k in range(0, len(b), 16):
            lineas.append('        .byte   ' + ', '.join(f'${x:02X}' for x in b[k:k + 16]))
    lineas.append('ss_txt_fin:')
    with open(sys.argv[1], 'w') as f:
        f.write('\n'.join(lineas) + '\n')
    if len(sys.argv) > 2:
        with open(sys.argv[2], 'w') as f:
            g = glifos('en')
            f.write('; generado por herramientas/ss_textos.py: no editar. Los glifos altos del inglés; los demás idiomas, en LANG.BIN\n')
            f.write(f'SS_GLI_MAX = {max(len(glifos(i)) for i in IDIOMAS)}\n')
            f.write('ss_glifos:\n        .byte   ' + ', '.join(f'${x:02X}' for x in g) + '\n        .res    SS_GLI_MAX - (* - ss_glifos)\n')


if __name__ == '__main__':
    main()
