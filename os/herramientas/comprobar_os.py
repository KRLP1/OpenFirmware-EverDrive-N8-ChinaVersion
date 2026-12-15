#!/usr/bin/env python3
"""comprobar_os.py OS.BIN [os.map] — Comprueba los requisitos de la BIOS (docs/bios-n8-clon.md §3) y la estructura de
overlays (cola de 24 KiB + imagen de 32 KiB, cabeceras e id de compilación, sellar_os.py). Con el mapa de ld65 enseña los
bytes libres por zona."""
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from sellar_os import RANURA, RANURAS, TAM, campos, id_compilacion   # noqa: E402

d = open(sys.argv[1], 'rb').read()
errores = []
if len(d) % 0x2000 or not 0x2000 <= len(d) <= 0x10000:
    errores.append(f'tamaño {len(d)}: tiene que ser múltiplo de 8 KiB, entre 8 y 64 KiB')
if len(d) != TAM:
    errores.append(f'tamaño {len(d)}: el OS propio mide {TAM} (24 KiB de overlays y 32 KiB de imagen)')
inicio = 0x10000 - len(d)                 # dirección de CPU del primer byte (el archivo acaba en $FFFF)
if inicio > 0x8000:
    errores.append('el archivo no cubre $8000: la BIOS salta ahí')
else:
    if d[0x8000 - inicio] == 0xEA:
        errores.append('el primer byte de $8000 es $EA: el 255.RBF de fábrica activaría su cargador')
if any(d[0xFC00 - inicio:0xFFFA - inicio]):
    errores.append('hay datos en $FC00-$FFF9: la BIOS los pisa')

mapa = None
if len(sys.argv) > 2:
    mapa = open(sys.argv[2]).read()
if len(d) == TAM:
    # la zona de trabajo (TRABAJO, $D580-$E4FF) va a cero en el archivo
    img = len(d) - 0x8000
    if any(d[img + 0xD580 - 0x8000:img + 0xE500 - 0x8000]):
        errores.append('hay datos en $D580-$E4FF (zona de trabajo): tiene que ir a cero en el archivo')
    # cabeceras de las ranuras e id de compilación
    lbl = pathlib.Path(sys.argv[1]).with_name('os.lbl')
    if lbl.exists():
        desp = campos(d, lbl.read_text())
        crc = id_compilacion(d, desp)
        for o in desp:
            if d[o:o + 4] != crc.to_bytes(4, 'little'):
                errores.append(f'el id de compilación de 0x{o:04X} no es el CRC32 {crc:08X} (falta sellar_os.py)')
        for i in range(RANURAS):
            ini = i * RANURA
            if d[ini:ini + 4] == b'N8OV':
                if d[ini + 4] != i:
                    errores.append(f'la ranura {i} dice ser la {d[ini + 4]}')
                if any(d[ini + 9:ini + 16]):
                    errores.append(f'la ranura {i}: el relleno de la cabecera no es cero')
            elif any(d[ini:ini + RANURA]):
                errores.append(f'la ranura {i} tiene datos pero no la cabecera N8OV')
    else:
        errores.append('no está os.lbl junto a OS.BIN: no se comprueba el id de compilación')
if errores:
    sys.exit('OS.BIN no válido:\n  ' + '\n  '.join(errores))
print(f'{sys.argv[1]}: {len(d)} bytes, requisitos de la BIOS y de los overlays cumplidos')

if mapa:
    seg = {}
    for m in re.finditer(r'^(\w+)\s+([0-9A-F]{6})\s+([0-9A-F]{6})\s+([0-9A-F]{6})\s+[0-9A-F]{5}\s*$', mapa, re.M):
        seg[m.group(1)] = int(m.group(4), 16)
    def tam(*nombres):
        return sum(seg.get(n, 0) for n in nombres)
    zonas = [
        ('ROM $8000-$D57F', tam('ARRANQUE', 'CODE', 'RODATA', 'IDIOMA', 'RAMCOD'), 0x5580),
        ('overlay 0 FDS (4 KiB)', tam('FDSOVL'), RANURA),
        ('overlay 1 opciones (4 KiB)', tam('OPCOVL'), RANURA),
        ('overlay 2 EEPROM (4 KiB)', tam('EEPOVL', 'FUENTEOVL'), RANURA),
        ('overlay 3 Game Genie (4 KiB)', tam('GGOVL'), RANURA),
        ('overlay 4 save states (4 KiB)', tam('SSOVL'), RANURA),
        ('overlay 5 save states, residente', tam('SSOVL2', 'SSRES'), RANURA),
        ('save states residente (en TRABAJO)', tam('SSRES', 'SSBSS'), 0x0F80),
        ('GRANDE $E500-$FB3F', tam('GRANDE'), 0x1640),
        ('TRABAJO $D580-$E4FF', tam('TRABAJO'), 0x0F80),
        ('ESTADO $FB40-$FBFF', tam('ESTADO'), 0xC0),
        ('RAM (BSS) $0300-$07FF', tam('BSS'), 0x500),
        ('variables overlays $6800-$6DFF', tam('FDSBSS'), 0x600),
        ('RAMCOD $0200-$02FF', tam('RAMCOD'), 0x100),
        ('página cero $00-$FF', tam('ZEROPAGE'), 0x100),
    ]
    print('bytes libres por zona:')
    for nombre, usado, total in zonas:
        print(f'  {nombre:34s} {total - usado:5d} libres de {total:5d}')
