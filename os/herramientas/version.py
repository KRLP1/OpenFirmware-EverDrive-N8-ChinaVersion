#!/usr/bin/env python3
"""version.py SALIDA — escribe la versión del OS (título del menú y «Acerca de») a partir de git. GPL-3.0-or-later.

La versión sale de la última etiqueta v<x.y.z>[-algo] y del número de compilación = commits desde esa etiqueta (las de
las versiones alternas, v...-altN, no cuentan: la ALT1 es la v1.3.0.45-alt1 y daba «1.3.0.3»):
  - justo en la etiqueta y sin cambios:   0.6.6        (lo que lleva una release)
  - 4 commits después:                     0.6.6.4
  - con cambios sin confirmar:             0.6.6.4*
En una serie de betas la cuenta no vuelve a cero con cada etiqueta (ORIGEN): la beta 5 es la 1.3.0.69, contada desde la beta 4, y 20 commits
después va la 1.3.0.89. Al publicar la versión final (v1.3.0, sin sufijo) se vuelve a la regla de arriba.
Sin git (o sin etiquetas) sale «0.0.0». El archivo solo se reescribe si cambia, para que make no recompile de más.
Con N8_VERSION_OS=x.y.z[.n] se fija a mano (las betas llevan el número de la compilación probada: v1.3.0-beta3 = 1.3.0.9).
Cabe en el título: «OpenFirmware N8 v» + 13 letras como mucho = 30 columnas.
Con N8_BETA=1 (make BETA=1) define BETA_OS 1: el menú y «Acerca de» llevan
«(BETA TEST)» encima del título. Sin eso, no.
"""
import os
import pathlib
import re
import subprocess
import sys

RAIZ = pathlib.Path(__file__).resolve().parents[2]
ORIGEN = {'1.3.0': 'v1.3.0-beta4'}      # serie de betas -> etiqueta desde la que se cuentan sus commits


def git(*a):
    return subprocess.run(['git', '-C', str(RAIZ), *a], capture_output=True, text=True, check=True).stdout.strip()


def version():
    fija = os.environ.get('N8_VERSION_OS', '')
    if fija:
        if not re.fullmatch(r'\d+\.\d+\.\d+(\.\d+)?', fija) or len(fija) > 13:
            sys.exit(f'N8_VERSION_OS no vale: {fija}')
        return fija
    try:
        d = git('describe', '--tags', '--long', '--match', 'v[0-9]*', '--exclude', '*-alt*', '--exclude', '*-fork', '--dirty=*')
    except (OSError, subprocess.CalledProcessError):
        return '0.0.0'
    m = re.match(r'v(\d+\.\d+\.\d+)(\S*?)-(\d+)-g[0-9a-f]+(\*?)$', d)
    if not m:
        return '0.0.0'
    base, sufijo, n, sucio = m.group(1), m.group(2), int(m.group(3)), m.group(4)
    if sufijo and base in ORIGEN:
        try:
            n = int(git('rev-list', '--count', f'{ORIGEN[base]}..HEAD'))
        except subprocess.CalledProcessError:
            sys.exit(f'falta la etiqueta {ORIGEN[base]} para contar la compilación: git fetch --tags')
    v = base if n == 0 and not sucio else f'{base}.{n}{sucio}'
    if len(v) > 13:
        sys.exit(f'versión demasiado larga para el título: {v}')
    return v


def main():
    salida = pathlib.Path(sys.argv[1])
    v = version()
    beta = os.environ.get('N8_BETA', '0') == '1'
    texto = ('; version.inc — generado por herramientas/version.py desde git (no editar).\n'
             f'.define VERSION_OS "{v}"\n'
             f'BETA_OS = {1 if beta else 0}\n')
    if not salida.exists() or salida.read_text() != texto:
        salida.write_text(texto)
    print(f'versión del OS: {v}' + (' (BETA TEST)' if beta else ''))


if __name__ == '__main__':
    main()
