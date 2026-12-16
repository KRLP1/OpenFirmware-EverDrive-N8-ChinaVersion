#!/usr/bin/env python3
"""version.py SALIDA — escribe la versión del OS (título del menú y «Acerca de») a partir de git. GPL-3.0-or-later.

La versión sale de la última etiqueta v<x.y.z>[-algo] y del número de compilación = commits desde esa etiqueta:
  - justo en la etiqueta y sin cambios:   0.6.6        (lo que lleva una release)
  - 4 commits después:                     0.6.6.4
  - con cambios sin confirmar:             0.6.6.4*
Sin git (o sin etiquetas) sale «0.0.0». El archivo solo se reescribe si cambia, para que make no recompile de más.
Con N8_VERSION_OS=x.y.z[.n] se fija a mano (las betas llevan el número de la compilación probada: v1.3.0-beta3 = 1.3.0.9).
Cabe en el título: «OpenFirmware N8 v» + 13 letras como mucho = 30 columnas.
"""
import os
import pathlib
import re
import subprocess
import sys

RAIZ = pathlib.Path(__file__).resolve().parents[2]


def version():
    fija = os.environ.get('N8_VERSION_OS', '')
    if fija:
        if not re.fullmatch(r'\d+\.\d+\.\d+(\.\d+)?', fija) or len(fija) > 13:
            sys.exit(f'N8_VERSION_OS no vale: {fija}')
        return fija
    try:
        d = subprocess.run(['git', '-C', str(RAIZ), 'describe', '--tags', '--long', '--match', 'v[0-9]*', '--dirty=*'],
                           capture_output=True, text=True, check=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return '0.0.0'
    m = re.match(r'v(\d+\.\d+\.\d+)\S*?-(\d+)-g[0-9a-f]+(\*?)$', d)
    if not m:
        return '0.0.0'
    base, n, sucio = m.group(1), int(m.group(2)), m.group(3)
    v = base if n == 0 and not sucio else f'{base}.{n}{sucio}'
    if len(v) > 13:
        sys.exit(f'versión demasiado larga para el título: {v}')
    return v


def main():
    salida = pathlib.Path(sys.argv[1])
    v = version()
    texto = ('; version.inc — generado por herramientas/version.py desde git (no editar).\n'
             f'.define VERSION_OS "{v}"\n')
    if not salida.exists() or salida.read_text() != texto:
        salida.write_text(texto)
    print(f'versión del OS: {v}')


if __name__ == '__main__':
    main()
