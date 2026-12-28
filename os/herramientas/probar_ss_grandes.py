#!/usr/bin/env python3
"""probar_ss_grandes.py --bios BIOS.bin --rbf 255.RBF --trabajo DIR — los save states de las ROM grandes (RBF con paradas) en el
modelo de tools/bios/parada.py. GPL-3.0-or-later, código propio.

ROM propias de 2 MiB: en cada banco, una rutina que devuelve su número; el juego salta sin parar al banco de $14 y apunta en $13
el que contesta. Hay que compilar el OS con los mappers en espera (N8_SS_TODOS=1), y correr esto igual, mientras no se hayan
visto en la consola."""
import argparse, os, pathlib, shutil, subprocess, sys

RAIZ = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / 'tools/bios'))
from maquina import SD, solo_es             # noqa: E402
from parada import Parada          # noqa: E402
import ss_mapas                    # noqa: E402

p = argparse.ArgumentParser()
p.add_argument('--bios', required=True)
p.add_argument('--rbf', required=True)
p.add_argument('--trabajo', required=True)
p.add_argument('--os', default=str(RAIZ / 'os/build/OS.BIN'))
a = p.parse_args()
t = pathlib.Path(a.trabajo)
(t / 'edfc').mkdir(parents=True, exist_ok=True)
for n in ('OS.BIN', 'OSX.BIN', 'LANG.BIN'):
    shutil.copy(pathlib.Path(a.os).parent / n, t / 'edfc' / n)
shutil.copy(a.rbf, t / 'edfc/255.RBF')
(t / 'edfc/MAPROUT.BIN').write_bytes(bytes([0xFF]) * 1024)
os.environ.setdefault('MTOOLS_SKIP_CHECK', '1')
bios = pathlib.Path(a.bios).read_bytes()
fallos = 0


def comprobar(c, texto):
    global fallos
    fallos += not c
    print(('ok    ' if c else 'FALLO ') + texto, flush=True)


# ------------------------------------------------------------------ las ROM
def codigo(banco):
    """En $C000 de cada banco. `banco`: el código que pone el banco de A."""
    ini = bytes([0x78, 0xD8, 0xA2, 0xFF, 0x9A, 0xA9, 0, 0x8D, 0, 0x20, 0x8D, 1, 0x20, 0x85, 0x15, 0xA9, 2, 0x85, 0x14,
                 0xA9, 0x5A, 0x8D, 3, 0x40, 0xA9, 0x1F, 0x8D, 0x15, 0x40,
                 0xA9, 0x1E, 0x8D, 1, 0x20, 0xA9, 0x80, 0x8D, 0, 0x20])
    b = 0xC000 + len(ini)
    bucle = bytes([0xA5, 0x14]) + banco + bytes([0x20, 0, 0x80, 0x85, 0x13, 0xE6, 0x10, 0x4C, b & 255, b >> 8])
    nmi = bytes([0x48, 0x8A, 0x48, 0xA9, 1, 0x8D, 0x16, 0x40, 0xA9, 0, 0x8D, 0x16, 0x40, 0xA2, 8,
                 0xAD, 0x16, 0x40, 0x4A, 0x26, 0x11, 0xCA, 0xD0, 0xF7, 0xE6, 0x12, 0xA5, 0x12, 0x8D, 1, 0x60, 0x68, 0xAA, 0x68, 0x40])
    return ini + bucle + nmi, b + len(bucle)


def rom162():
    c, nmi = codigo(bytes([0x8D, 0, 0x50, 0x4A, 0x4A, 0x4A, 0x4A, 0x8D, 0, 0x52, 0xA9, 7, 0x8D, 0, 0x53]))
    prg = b''
    for n in range(64):
        b = bytearray(0x8000)
        b[:3] = bytes([0xA9, n, 0x60])
        b[0x4000:0x4000 + len(c)] = c
        b[0x7FFA:] = bytes([nmi & 255, nmi >> 8, 0, 0xC0, 0, 0xC0])
        prg += b
    return bytes([0x4E, 0x45, 0x53, 0x1A, 128, 0, 0x22, 0xA0]) + bytes(8) + prg


CASOS = {162: (116, rom162, 64)}          # mapper: RBF, ROM, bancos
NMI = 3000


def imagen(juegos, rbfs):
    img = t / 'g.img'
    subprocess.run(['sh', str(RAIZ / 'tools/bios/hacer_sd.sh'), str(img), '32', 'si', str(t / 'edfc')], check=True, stdout=subprocess.DEVNULL)
    for n, d in [(f'EDFC/MAPS/{r}.RBF', b'RBF%d' % r + bytes(2048)) for r in rbfs] + list(juegos.items()):
        (t / 'tmp.bin').write_bytes(d)
        subprocess.run(['mcopy', '-i', f'{img}@@{8192 * 512}', str(t / 'tmp.bin'), f'::{n}'], check=True)
    return img


def arrancar(img, ss=1):
    m = Parada(bios, SD(img.read_bytes(), sdhc=True))
    m.arrancar_bios()
    d = b'N8OP' + bytes([4] * 6) + bytes([(0x5A + 24) & 0xFF, 0, 0xA5, 0, 0, 0, 0])
    d = d[:17] + bytes([ss, (ss + 0xA5) & 0xFF])
    m.prgram[0x10120:0x10120 + len(d)] = d
    m.correr(2_500_000, nmi_cada=9000)
    return m


def lanzar(m):
    for _ in range(25):
        if any(len(l) > 3 and l[2] == '▶' and 'GRANDE' in l for l in m.pantalla().split('\n')):
            break
        for x in (4, 0):
            m.pad = x
            m.correr(30_000, nmi_cada=9000)
    m.pad = 0x80
    r = m.correr(30_000_000, solo_es(lambda m: m.mapper != 0xFF), nmi_cada=9000)
    m.pad = 0
    return r == 'parada'


def fotogramas(m, n, pad=0):
    m.pad = pad
    m.correr(n * NMI, nmi_cada=NMI)
    m.pad = 0


def seguir(m, cond, vueltas=400):
    """Corre el juego hasta que se cumple `cond`; lo que tarda el OS en una parada, por la vía rápida."""
    for _ in range(vueltas):
        if m.mapper == 0xFF or m.ss_os:
            m.correr(8_000_000, solo_es(lambda m: m.mapper != 0xFF and not m.ss_os), nmi_cada=NMI)
        if m.correr(2 * NMI, lambda m: m.mapper == 0xFF or m.ss_os or cond(m), nmi_cada=NMI) == 'parada' and cond(m):
            return True
    return False


def asentar(m):
    """Hasta que el juego corre con el banco de $14 puesto."""
    return seguir(m, lambda m: m.mapper != 0xFF and not m.ss_os and m.ss_est == 0 and not m.vs and m.ppu_ctrl & 0x80
                  and m.cpu.pc >= 0xC000 and m.ram[0x13] == m.ram[0x14])


def pulsar(m, combo):
    e = m.entradas
    m.pad = combo
    m.correr(200_000, solo_es(lambda m: m.entradas > e), nmi_cada=NMI)
    m.pad = 0
    seguir(m, lambda m: m.mapper != 0xFF and not m.ss_os and m.ss_est == 0 and m.cpu.pc >= 0xC000)
    return m.entradas > e


residente = None
for mp, (rbf, rom, nb) in CASOS.items():
    if mp not in ss_mapas.en_el_os():
        print(f'(el {mp} está en espera: compilar y correr con N8_SS_TODOS=1)')
        continue
    ROM = rom()
    m = arrancar(imagen({'GRANDE.NES': ROM}, [rbf]))
    comprobar(lanzar(m) and m.rbf() == rbf, f'{mp}: se lanza con el {rbf}.RBF')
    if m.rbf() != rbf or m.mapper == 0xFF:
        print(m.pantalla())
        continue
    comprobar(m.fpga.get(149, 0) == 1 and m.ss_on(), f'{mp}: save states activos (reg 149)')
    comprobar(bytes(m.prgram[0x8100:0xA000]) == bytes(m.prgram[0x10100:0x12000]), f'{mp}: el banco 8, copiado al 4')
    comprobar(asentar(m), f'{mp}: el juego corre')
    # sin paradas de por medio: guardar y cargar
    m.ram[0x14] = 1
    asentar(m)
    fotogramas(m, 5)
    comprobar(pulsar(m, 0x14) and m.ram[0x13] == 1, f'{mp}: guardar en el banco 1')
    guardado = m.ram[0x12]
    # por todos los bancos: el 1 sale de la SRAM
    residente = bytes(m.prgram[0x1D600:0x1E200])
    n0 = len(m.paradas)
    mal = []
    for b in list(range(2, nb, 3)) + list(range(3, nb, 5)):
        m.ram[0x14] = b
        if not asentar(m):
            mal.append(b)
    comprobar(not mal and len(m.paradas) > n0, f'{mp}: por los bancos, {len(m.paradas) - n0} paradas ({mal})')
    comprobar(bytes(m.prgram[0x1D600:0x1E200]) == residente, f'{mp}: las paradas no tocan el residente')
    comprobar(m.ss_on() and m.cpld[9] == 9, f'{mp}: y siguen los save states y el bit 3 del reg 9 (${m.cpld[9]:02X})')
    comprobar(m.m4k[0x1C3] == 0x5A and m.m4k[0x1D5] == 0x1F, f'{mp}: la copia de la APU es la del juego')
    fotogramas(m, 3)
    n0 = len(m.paradas)
    comprobar(pulsar(m, 0x18), f'{mp}: cargar')
    salida = [x for x in m.paradas[n0:] if x[1] == 0x5FF8]
    comprobar(bool(salida), f'{mp}: con el banco fuera de la SRAM, la parada es en la salida ({m.paradas[n0:]})')
    comprobar(not m.x_on and not m.pend, f'{mp}: y no queda nada pendiente')
    comprobar(m.ram[0x14] == 1 and abs((m.ram[0x12] - guardado) & 0xFF) <= 2, f'{mp}: vuelve el estado guardado (cuenta {m.ram[0x12]}, era {guardado})')
    fotogramas(m, 6)
    comprobar(m.ram[0x13] == 1 and m.ppu_ctrl == 0x80 and m.ppu_mask == 0x1E, f'{mp}: el juego sigue en el banco 1')
    comprobar(not m.cpu.ilegal and not m.basura, f'{mp}: ninguna lectura sin su página ({m.basura[:3]})')
    # otra vez, con estado de otro banco y sin que falte nada al salir
    m.ram[0x14] = nb - 1
    asentar(m)
    comprobar(pulsar(m, 0x14), f'{mp}: guardar en el último banco')
    n0 = len(m.paradas)
    comprobar(pulsar(m, 0x18) and m.ram[0x14] == nb - 1 and not [x for x in m.paradas[n0:] if x[1] == 0x5FF8],
              f'{mp}: cargar con todo en la SRAM no para')
    fotogramas(m, 4)
    comprobar(m.ram[0x13] == nb - 1 and not m.basura, f'{mp}: y sigue')
    # RESET y otro lanzamiento: el archivo vale
    m.reset_consola()
    m.correr(4_000_000, nmi_cada=9000)
    comprobar(m.mapper == 0xFF and 'GRANDE' in m.pantalla(), f'{mp}: RESET, el menú')
    comprobar(lanzar(m) and asentar(m) and pulsar(m, 0x18), f'{mp}: otra vez y cargar')
    asentar(m)
    fotogramas(m, 4)
    comprobar(m.ram[0x13] == nb - 1 and m.ram[0x14] == nb - 1 and not m.basura, f'{mp}: el estado de antes de apagar (banco {m.ram[0x13]})')
    # con la opción en No
    m = arrancar(t / 'g.img', 0)
    comprobar(lanzar(m) and asentar(m) and not m.ss_on(), f'{mp}: con la opción en No, sin save states')
print(f'fallos: {fallos}')
sys.exit(1 if fallos else 0)
