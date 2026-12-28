#!/usr/bin/env python3
"""probar_ss_grandes.py --bios BIOS.bin --rbf 255.RBF --trabajo DIR — los save states de las ROM grandes (RBF con paradas) en el
modelo de tools/bios/parada.py. GPL-3.0-or-later, código propio.

ROM propias de 2 MiB: en cada banco, una rutina que devuelve su número; el juego salta sin parar al banco de $14 y apunta en $13
el que contesta. Hay que compilar el OS con los mappers en espera (N8_SS_TODOS: ver ss_mapas.py), y correr esto igual, mientras no se hayan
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
p.add_argument('--solo', help='solo estos casos (162,63...)')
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
def codigo(banco, primero=2, wram=True, nmi_otra_vez=False):
    """En $C000 de cada banco. `banco`: el código que pone el banco de A; `wram`: la NMI escribe en $6001;
    `nmi_otra_vez`: tras cambiar de banco enciende la NMI (una parada de los trozos vuelve con PPUCTRL y PPUMASK a 0)."""
    ini = bytes([0x78, 0xD8, 0xA2, 0xFF, 0x9A, 0xA9, 0, 0x8D, 0, 0x20, 0x8D, 1, 0x20, 0x85, 0x15, 0xA9, primero, 0x85, 0x14,
                 0xA9, 0x5A, 0x8D, 3, 0x40, 0xA9, 0x1F, 0x8D, 0x15, 0x40,
                 0xA9, 0x1E, 0x8D, 1, 0x20, 0xA9, 0x80, 0x8D, 0, 0x20])
    b = 0xC000 + len(ini)
    otra = [0xA9, 0x1E, 0x8D, 1, 0x20, 0xA9, 0x80, 0x8D, 0, 0x20] if nmi_otra_vez else []
    bucle = bytes([0xA5, 0x14]) + banco + bytes([0x20, 0, 0x80, 0x48, *otra, 0x68, 0x85, 0x13, 0xE6, 0x10, 0x4C, b & 255, b >> 8])
    cuenta = [0x8D, 1, 0x60] if wram else [0xEA] * 3
    nmi = bytes([0x48, 0x8A, 0x48, 0xA9, 1, 0x8D, 0x16, 0x40, 0xA9, 0, 0x8D, 0x16, 0x40, 0xA2, 8,
                 0xAD, 0x16, 0x40, 0x4A, 0x26, 0x11, 0xCA, 0xD0, 0xF7, 0xE6, 0x12, 0xA5, 0x12, *cuenta, 0x68, 0xAA, 0x68, 0x40])
    return ini + bucle + nmi, b + len(bucle)


def rom(mapper, n, banco, chr8=0, primero=2, n2=None):
    """n bancos de 32 KiB. `n2`: los bytes 8-11 de una cabecera NES 2.0."""
    c, nmi = codigo(bytes(banco), primero, mapper not in (45, 53, 268), mapper in (45, 228, 268))     # (en esos, $6000-$7FFF son registros)
    prg = b''
    for k in range(n):
        b = bytearray(0x8000)
        b[:3] = bytes([0xA9, k, 0x60])
        b[0x4000:0x4000 + len(c)] = c
        b[0x7FFA:] = bytes([nmi & 255, nmi >> 8, 0, 0xC0, 0, 0xC0])
        prg += b
    gfx = b''.join(bytes([k, k ^ 0xFF, 0x5A, k * 7 & 255]) * 2048 for k in range(chr8))
    return (bytes([0x4E, 0x45, 0x53, 0x1A, n * 2 & 255, chr8 & 255, (mapper & 15) << 4 | 2, mapper & 0xF0 | (8 if n2 else 0)])
            + bytes(n2 or bytes(4)) + bytes(4) + prg + gfx)


def rom53():
    """32 KiB de menú y 8 juegos de 128 KiB: el banco n = 8 x juego + el de dentro; el 0, el menú (espera a que $14 cambie)."""
    r = rom(53, 1, [0xF0, 15, 0x48, 0x4A, 0x4A, 0x4A, 9, 16, 0x8D, 0, 0x60, 0x68, 0x29, 7, 0x8D, 0, 0x80], primero=0)
    prg = r[16:]
    for k in range(64):
        prg += bytes([0xA9, k, 0x60]) + r[16 + 3:16 + 0x4000] if k & 7 != 7 else r[16 + 0x4000:]
    return r[:4] + bytes([66]) + r[5:16] + prg


def rom63():
    """Al encender, $C000 es la primera mitad del banco 0: desde ahí, al modo de 32 KiB."""
    r = bytearray(rom(63, 64, PHA + [0x0A] * 3 + [9, 2, 0x85, 0x20] + PLA + [0x4A] * 5 + [9, 0x80, 0x85, 0x21, 0xA0, 0, 0x91, 0x20]))
    for o in (0x3F00, 0x7F00):
        r[16 + o:22 + o] = bytes([0x8D, 2, 0x80, 0x4C, 0, 0xC0])
    r[16 + 0x3FFA:16 + 0x4000] = bytes([0, 0xFF] * 3)
    return bytes(r)


def rom5():
    """MMC5: al encender solo está el último banco de 8 KiB; desde $FF00, al modo de 32 KiB. Con el banco va también su CHR."""
    r = bytearray(rom(5, 32, [0x0A, 0x0A, 0x8D, 0x27, 0x51, 9, 0x80, 0x8D, 0x17, 0x51], 128))
    for k in range(32):
        o = 16 + k * 0x8000
        r[o + 0x7F00:o + 0x7F08] = bytes([0xA9, 0, 0x8D, 0, 0x51, 0x4C, 0, 0xC0])
        r[o + 0x7FFC:o + 0x7FFE] = bytes([0, 0xFF])
    return bytes(r)


SHL2, PHA, PLA = [0x0A, 0x0A], [0x48], [0x68]
B45 = SHL2 + [0xAA, 0xA9, 0, 0x8D, 0, 0x60, 0x8E, 0, 0x60, 0x8D, 0, 0x60, 0xA9, 0x3C, 0x8D, 0, 0x60]
# nombre: RBF, número interno, ROM, bancos de la prueba. En el 53 el juego no se puede cambiar: se lanza otra vez.
CASOS = {
    '162': (116, 162, lambda: rom(162, 64, [0x8D, 0, 0x50, 0x4A, 0x4A, 0x4A, 0x4A, 0x8D, 0, 0x52, 0xA9, 7, 0x8D, 0, 0x53]), 64),
    '63': (113, 63, rom63, 64),
    '53': (113, 53, rom53, 64),
    '228': (112, 228, lambda: rom(228, 48, [0x4A, 9, 0x80, 0x85, 0x21, 0xA9, 0, 0x6A, 0x85, 0x20, 0xA0, 0, 0x91, 0x20], 64), 48),
    '268': (111, 268, lambda: rom(268, 64, PHA + [0x4A, 0x4A] + PHA + [0x29, 7, 9, 0x40, 0x8D, 0, 0x60] + PLA + [0x29, 8, 0x0A, 9, 0x80, 0x8D, 1, 0x60,
                                  0xA9, 6, 0x8D, 0, 0x80] + PLA + [0x29, 3] + SHL2 + [0x8D, 1, 0x80], n2=[1, 0, 0x70, 7]), 64),
    '45': (114, 100, lambda: rom(45, 64, B45, 16), 64),
    '176': (115, 102, lambda: rom(176, 64, PHA + [0xA9, 0x44, 0x8D, 0x10, 0x50] + PLA + [0x0A, 0x8D, 0x11, 0x50], n2=[0, 0, 0x90, 7]), 64),
    '5': (117, 5, rom5, 32),
    '256': (118, 109, lambda: rom(256, 32, PHA + [0xA9, 4, 0x8D, 0x0B, 0x41] + PLA + SHL2 + [0x8D, 0x0A, 0x41], n2=[1, 0, 0, 0]), 32),
    '90': (119, 110, lambda: rom(90, 32, PHA + [0x4A] * 3 + [0x29, 6, 0x8D, 3, 0xD0, 0xA9, 4, 0x8D, 0, 0xD0] + PLA + [0x8D, 3, 0x80], 64), 32),
    '90n': (119, 110, lambda: rom(90, 32, PHA + [0x4A] * 3 + [0x29, 6, 0x8D, 3, 0xD0, 0xA9, 4, 0x8D, 0, 0xD0] + PLA + [0x8D, 3, 0x80], 256,
                                  n2=[0, 0x10, 0, 0]), 32),            # NES 2.0 con 2 MiB de CHR (el 45-in-1 JY-120A)
    '121': (121, 120, lambda: rom(45, 32, B45, 128), 32),
}
NMI = 3000


def sram_ok(m, prg, gfx):
    """Cada página que la tabla de la FPGA da por cargada es la del archivo (PRG y CHR)."""
    c, mal = (m.mapa or m.mapa_j).cache, []
    if c == 512:
        return bytes(m.prgrom) == prg[m.trozo << 19:][:0x80000]
    if c == 5:
        return all(not v & 0x80 or (bytes(m.prgrom[(v & 63) << 13:][:0x2000]) == prg[i << 13:][:0x2000] if i < 128 else
                                    bytes(m.chr[(v & 63) << 13:][:0x2000]) == gfx[i - 128 << 13:][:0x2000]) for i, v in enumerate(m.tabla))
    if c == 53:
        g = m.tabla[0] & 15
        return bytes(m.prgrom[0x20000:0x28000]) == prg[:0x8000] and (not m.tabla[0] & 0x80 or bytes(m.prgrom[:0x20000]) == prg[0x8000 + (g << 17):][:0x20000])
    for lado, t, mem, rom_ in ((0, m.tabla, m.prgrom, prg), (1, m.tabla_chr, m.chr, prg if c == 118 else gfx)):
        for i, v in enumerate(t):
            if v & 0x80 and (c == 16) <= (not lado):
                if c == 16:
                    ok = bytes(mem[(v & 31) << 14:][:0x4000]) == rom_[i << 14:][:0x4000]
                elif c == 118:
                    ok = bytes(mem[(v & 31) << 13:][:0x2000]) == rom_[((v & 0x60) << 3 | i) % (len(rom_) >> 13) << 13:][:0x2000]
                else:
                    ok = i > 63 or bytes(mem[i << 13:][:0x2000]) == rom_[((v & 3) << 6 | i) % (len(rom_) >> 13) << 13:][:0x2000]
                if not ok:
                    mal.append((lado, i, v))
    if mal:
        print(mal[:6])
    return not mal


def imagen(juegos, rbfs):
    fat = '16' if 117 in rbfs else '32'         # (el 117 carga hueco a hueco: con los clústeres de 512 bytes de la FAT32 tarda mucho)
    img = t / 'g.img'
    subprocess.run(['sh', str(RAIZ / 'tools/bios/hacer_sd.sh'), str(img), fat, 'si', str(t / 'edfc')], check=True, stdout=subprocess.DEVNULL)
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


for mp, (rbf, interno, hacer, nb) in CASOS.items():
    if a.solo and mp not in a.solo.split(','):
        continue
    if interno not in ss_mapas.en_el_os() or rbf != 113 and ss_mapas.grande_en_el_os(rbf) is None:
        print(f'(el {mp} está en espera: compilar y correr con N8_SS_TODOS=1)')
        continue
    ROM = hacer()
    PRG = ROM[16:16 + len(ROM) - 16 - (ROM[5] | (ROM[9] >> 4 << 8 if ROM[7] & 12 == 8 else 0)) * 8192]
    GFX = ROM[16 + len(PRG):]
    m = arrancar(imagen({'GRANDE.NES': ROM}, [rbf]))
    comprobar(lanzar(m) and m.rbf() == rbf, f'{mp}: se lanza con el {rbf}.RBF')
    if m.rbf() != rbf or m.mapper == 0xFF:
        print(m.pantalla())
        continue
    if mp == '268':                             # el OS no se fía de la CHR-RAM que declaran: puede pasar de los 8 KiB de la ranura
        comprobar(not m.ss_on() and asentar(m), '268: se juega, sin save states')
        for b in (nb // 2, nb - 3, 2):
            m.ram[0x14] = b
            comprobar(asentar(m) and sram_ok(m, PRG, GFX), f'268: el banco {b}')
        comprobar(len(m.paradas) >= 3 and not m.cpu.ilegal and not m.basura, '268: con sus paradas')
        continue
    comprobar(m.fpga.get(149, 0) == 1 and m.ss_on(), f'{mp}: save states activos (reg 149)')
    comprobar(bytes(m.prgram[0x8100:0xA000]) == bytes(m.prgram[0x10100:0x12000]), f'{mp}: el banco 8, copiado al 4')
    comprobar(asentar(m), f'{mp}: el juego corre')
    comprobar(sram_ok(m, PRG, GFX), f'{mp}: la SRAM, como el archivo')
    # sin paradas de por medio: guardar y cargar
    b1 = 21 if mp == '176' else 1               # (el 176: las primeras páginas se quedan en los huecos del menú)
    m.ram[0x14] = b1
    asentar(m)
    fotogramas(m, 5)
    if mp in ('5', '176'):                      # 32 KiB de PRG-RAM: los bancos 1-3 también van en el estado
        extra = bytes((i * 7 ^ i >> 8) & 255 for i in range(0x6000))
        m.prgram[0x2000:0x8000] = extra
    comprobar(pulsar(m, 0x14) and m.ram[0x13] == b1, f'{mp}: guardar en el banco {b1}')
    guardado = m.ram[0x12]
    comprobar(sram_ok(m, PRG, GFX), f'{mp}: guardar no estropea la SRAM')
    if mp == '53':                              # otro juego: solo tras un RESET
        m.reset_consola()
        m.correr(4_000_000, nmi_cada=9000)
        lanzar(m)
        seguir(m, lambda m: m.ram[0x10] > 3)
        m.ram[0x14] = 3 * 8 + 1
        asentar(m)
    # por todos los bancos: el 1 sale de la SRAM
    residente = bytes(m.prgram[0x1D600:0x1E200])
    n0 = len(m.paradas)
    mal = []
    trozos = rbf in (111, 112, 114)             # (512 KiB por parada: menos)
    for b in range(25, 31) if mp == '53' else (2, nb // 2, nb - 3) if trozos else list(range(2, nb, 3)) + list(range(3, nb, 5)):
        m.ram[0x14] = b
        if not asentar(m):
            mal.append(b)
    comprobar(not mal and (len(m.paradas) > n0 or mp == '53') and sram_ok(m, PRG, GFX), f'{mp}: por los bancos, {len(m.paradas) - n0} paradas ({mal})')
    comprobar(bytes(m.prgram[0x1D600:0x1E200]) == residente, f'{mp}: las paradas no tocan el residente')
    comprobar(m.ss_on() and m.cpld[9] == 9, f'{mp}: y siguen los save states y el bit 3 del reg 9 (${m.cpld[9]:02X})')
    comprobar(m.m4k[0x1C3] == 0x5A and m.m4k[0x1D5] == 0x1F, f'{mp}: la copia de la APU es la del juego')
    fotogramas(m, 3)
    n0 = len(m.paradas)
    if mp in ('5', '176'):
        comprobar(bytes(m.prgram[0x2000:0x8000]) == extra, f'{mp}: las paradas no tocan la PRG-RAM')
        m.prgram[0x2000:0x8000] = bytes(0x6000)
    comprobar(pulsar(m, 0x18), f'{mp}: cargar')
    if mp in ('5', '176'):
        comprobar(bytes(m.prgram[0x2000:0x8000]) == extra, f'{mp}: vuelven los 32 KiB de PRG-RAM')
    salida = [x for x in m.paradas[n0:] if x[1] == 0x5FF8]
    comprobar(bool(salida), f'{mp}: con el banco fuera de la SRAM, la parada es en la salida ({m.paradas[n0:]})')
    comprobar(not m.x_on and not m.pend, f'{mp}: y no queda nada pendiente')
    comprobar(m.ram[0x14] == b1 and abs((m.ram[0x12] - guardado) & 0xFF) <= 2, f'{mp}: vuelve el estado guardado (cuenta {m.ram[0x12]}, era {guardado})')
    fotogramas(m, 6)
    comprobar(m.ram[0x13] == b1 and m.ppu_ctrl == 0x80 and m.ppu_mask == 0x1E, f'{mp}: el juego sigue en el banco {b1}')
    comprobar(not m.cpu.ilegal and not m.basura, f'{mp}: ninguna lectura sin su página ({m.basura[:3]})')
    comprobar(sram_ok(m, PRG, GFX), f'{mp}: cargar no estropea la SRAM')
    # otra vez, con estado de otro banco y sin que falte nada al salir
    if mp == '53':
        nb = 7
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
    comprobar(m.ram[0x13] == nb - 1 and sram_ok(m, PRG, GFX) and m.ram[0x14] == nb - 1 and not m.basura, f'{mp}: el estado de antes de apagar (banco {m.ram[0x13]})')
    # con la opción en No
    m = arrancar(t / 'g.img', 0)
    comprobar(lanzar(m) and asentar(m) and not m.ss_on(), f'{mp}: con la opción en No, sin save states')
print(f'fallos: {fallos}')
sys.exit(1 if fallos else 0)
