#!/usr/bin/env python3
"""silenciar.py — un botón para silenciar o activar el sonido de la ventana «NES en vivo» (ffplay). GPL-3.0-or-later.

ffplay no tiene botones (en su ventana, la tecla M silencia); esto abre una ventanita con un botón que silencia en
PipeWire/PulseAudio (pactl) los flujos de reproducción cuyo programa se llama ffplay. Busca los flujos en cada clic, así
que sigue valiendo si la ventana en vivo se vuelve a abrir.

Uso: python3 -I tools/consola/silenciar.py
"""
import re
import subprocess
import tkinter as tk

PROGRAMA = 'ffplay'


def flujos():
    """[(id, silenciado)] de los flujos de PROGRAMA."""
    salida = subprocess.run(['pactl', 'list', 'sink-inputs'], capture_output=True, text=True).stdout
    res = []
    for bloque in salida.split('Sink Input #')[1:]:
        ident = bloque.split('\n', 1)[0].strip()
        if re.search(r'application\.name = "%s"' % PROGRAMA, bloque):
            m = re.search(r'Mute: (yes|no)', bloque)
            res.append((ident, bool(m and m.group(1) == 'yes')))
    return res


def estado():
    f = flujos()
    if not f:
        return None
    return all(s for _, s in f)


def pintar():
    e = estado()
    if e is None:
        boton.config(text='Sin la ventana en vivo', state='disabled', bg='grey70')
    else:
        boton.config(text='🔇 Activar sonido' if e else '🔊 Silenciar', state='normal',
                     bg='indian red' if e else 'pale green')


def pulsar():
    e = estado()
    if e is not None:
        for ident, _ in flujos():
            subprocess.run(['pactl', 'set-sink-input-mute', ident, '0' if e else '1'])
    pintar()


def refrescar():
    pintar()
    raiz.after(2000, refrescar)


raiz = tk.Tk()
raiz.title('NES en vivo: sonido')
raiz.attributes('-topmost', True)
boton = tk.Button(raiz, width=22, height=2, font=('sans', 12, 'bold'), command=pulsar)
boton.pack(padx=8, pady=8)
refrescar()
raiz.mainloop()
