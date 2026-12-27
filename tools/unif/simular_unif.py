#!/usr/bin/env python3
"""simular_unif.py --trabajo DIR [--os OS.BIN] — ROMs UNIF (os/src/unif.s) en el PC, con el modelo de tools/bios/maquina.py.

Hace una tarjeta con el OS y unas ROM de prueba hechas aquí (datos al azar, con los bloques en sitios que obligan a
partir los bloques de 512 bytes por donde no cae un .nes), arranca el OS, las lanza desde el menú y comprueba:
  1. que el FPGA recibe el mapper, el mapper alto (reg 141), el byte 6 (reg 134), los tamaños (regs 132/133);
  2. que la SRAM PRG y la SRAM CHR tienen la PRG y la CHR del archivo, byte a byte;
  3. que la misma ROM en .nes (con y sin «trainer») se sigue copiando igual;
  4. que una placa desconocida da «No es una ROM válida» y un mapper sin RBF, «Mapper no soportado».
"""
import argparse, os, pathlib, random, shutil, struct, subprocess, sys

RAIZ = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / 'tools/bios'))
from maquina import Maquina, SD   # noqa: E402

p = argparse.ArgumentParser()
p.add_argument('--trabajo', required=True)
p.add_argument('--os', default=str(RAIZ / 'os/build/OS.BIN'))
a = p.parse_args()
t = pathlib.Path(a.trabajo)
t.mkdir(parents=True, exist_ok=True)
osbin = pathlib.Path(a.os).read_bytes()
rnd = random.Random(1234)


def azar(n):
    return bytes(rnd.getrandbits(8) for _ in range(n))


def bloque(cc, datos):
    return cc.encode() + struct.pack('<I', len(datos)) + datos


def unif(bloques):
    return b'UNIF' + struct.pack('<I', 7) + bytes(24) + b''.join(bloque(c, d) for c, d in bloques)


def nes(prg, chr_, mapper, b6=0, trainer=None):
    cab = bytearray(b'NES\x1a' + bytes(12))
    cab[4] = len(prg) // 16384
    cab[5] = len(chr_) // 8192
    cab[6] = (mapper & 15) << 4 | b6 | (4 if trainer else 0)
    cab[7] = mapper & 0xF0
    return bytes(cab) + (trainer or b'') + prg + chr_


# ---- las ROM de prueba: (archivo, contenido, esperado)
# esperado: (mapper, reg 141, byte 6, PRG, CHR) o un texto del mensaje
P1, C1 = azar(32768), azar(8192)
P2, C2 = azar(131072), azar(131072)
P3 = azar(65536)
P4, C4 = azar(16384), azar(8192)
ROMS = [
    # NROM-256, vertical; los datos de la PRG empiezan en el byte 77 (no múltiplo de 4) y la CHR en otro sitio
    ('a_nrom.unf', unif([('MAPR', b'NES-NROM-256\0'), ('NAME', b'Prueba1\0'), ('PRG0', P1), ('PCK0', azar(4)),
                         ('MIRR', b'\x01'), ('CHR0', C1)]), (0, 0, 0x01, P1, C1)),
    # MMC3 (TLROM) con pila: la CHR antes que la PRG, un DINF de 300 bytes (la PRG empieza pasado el byte 256 del sector)
    ('b_tlrom.unif', unif([('MAPR', b'nes-tlrom\0'), ('DINF', azar(300)), ('CHR0', C2), ('BATR', b'\x01'),
                           ('READ', b'hola\0'), ('PRG0', P2)]), (4, 0, 0x02, P2, C2)),
    # COOLBOY (268: NES 2.0) con CHR-RAM; la PRG empieza justo en el byte 512 (sector 1, desplazamiento 0)
    ('c_coolboy.unf', unif([('MAPR', b'UNL-COOLBOY\0'), ('NAME', azar(512 - 32 - 8 - 12 - 8 - 8))[:0] or
                            ('NAME', b'X' * (512 - 32 - 20 - 8 - 8)), ('PRG0', P3)]), (268 & 255, 1, 0x00, P3, b'')),
    # UNROM... no: NROM-128, cuatro pantallas, la PRG en el byte 256 justo
    ('d_nrom128.unf', unif([('MAPR', b'NES-NROM-128\0'), ('NAME', b'Y' * (256 - 32 - 21 - 8 - 8)), ('PRG0', P4),
                            ('MIRR', b'\x04'), ('CHR0', C4)]), (0, 0, 0x08, P4, C4)),
    ('e_nada.unf', unif([('MAPR', b'UNL-NOEXISTE\0'), ('PRG0', P4)]), 'Not a valid ROM'),
    ('f_sl1632.unf', unif([('MAPR', b'UNL-SL1632\0'), ('PRG0', P4), ('CHR0', C4)]), 'Unsupported mapper: 14'),
    ('g_nes.nes', nes(P1, C1, 0, 1), (0, 0, 0x01, P1, C1)),
    ('h_trainer.nes', nes(P4, C4, 0, 0, azar(512)), (0, 0, 0x00, P4, C4)),   # (reg 134 sin el bit del «trainer»)
]
# comprobaciones de los sitios
for n, d, e in ROMS:
    if n == 'c_coolboy.unf':
        assert d.index(P3) == 512, d.index(P3)
    if n == 'd_nrom128.unf':
        assert d.index(P4) == 256, d.index(P4)
    if n == 'a_nrom.unf':
        assert d.index(P1) == 77, d.index(P1)
    if n == 'b_tlrom.unif':
        assert d.index(P2) % 512 > 256, d.index(P2) % 512

# ---- la tarjeta
edfc = t / 'edfc'
edfc.mkdir(exist_ok=True)
subprocess.run([sys.executable, '-I', str(RAIZ / 'hdl/tools/gen_maprout.py'), str(edfc / 'MAPROUT.BIN')], check=True,
               stdout=subprocess.DEVNULL)
mr = (edfc / 'MAPROUT.BIN').read_bytes()
img = t / 'unif.img'
img.unlink(missing_ok=True)
subprocess.run(['truncate', '-s', '64M', str(img)], check=True)
subprocess.run(['sfdisk', '-q', str(img)], input=b'8192,,6\n', check=True, stdout=subprocess.DEVNULL)
subprocess.run(['mkfs.fat', '-F', '16', '-s', '4', '--offset', '8192', '-n', 'N8PRUEBA', str(img),
                str((64 * 2048 - 8192) // 2)], check=True, stdout=subprocess.DEVNULL)
os.environ['MTOOLS_SKIP_CHECK'] = '1'
dest = f'{img}@@{8192 * 512}'
subprocess.run(['mmd', '-i', dest, '::EDFC', '::EDFC/MAPS', '::EDFC/SAVE'], check=True)
archivos = [('EDFC/OS.BIN', osbin), ('EDFC/OSX.BIN', (pathlib.Path(a.os).parent / 'OSX.BIN').read_bytes()), ('EDFC/MAPROUT.BIN', mr),
            ('EDFC/LANG.BIN', (pathlib.Path(a.os).parent / 'LANG.BIN').read_bytes()),
            ('EDFC/NSFPLAY.BIN', (pathlib.Path(a.os).parent / 'NSFPLAY.BIN').read_bytes())]
for r in sorted(set(v for v in mr if v != 0xFF)) + [255]:
    archivos.append((f'EDFC/MAPS/{r:03d}.RBF', b'RBF%03d' % r + bytes(2048)))
archivos += [(n, d) for n, d, e in ROMS]
for n, datos in archivos:
    f = t / 'tmp.bin'
    f.write_bytes(datos)
    subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)


class N8(Maquina):
    ROJO = True


fallos = 0


def comprobar(c, texto):
    global fallos
    fallos += not c
    print(('bien ' if c else 'FALLO') + '  ' + texto)


def arrancar():
    m = N8(bytes(0x4000), SD(img.read_bytes()))
    m.prgram[0x20000 - len(osbin):0x20000] = osbin
    m.cpld[9] = 1
    m.cpu.reset()
    m.correr(2_500_000, nmi_cada=9000)
    return m


def toca(m, b):
    m.pad = b
    m.correr(30_000, nmi_cada=9000)
    m.pad = 0
    m.correr(30_000, nmi_cada=9000)


def en(m, nombre):
    return any(len(l) > 3 and l[2] == '▶' and nombre in l for l in m.pantalla().split('\n'))


for nombre, datos, esp in ROMS:
    m = arrancar()
    base = nombre.rsplit('.', 1)[0]
    for _ in range(12):
        if en(m, base):
            break
        toca(m, 0x04)
    if not en(m, base):
        comprobar(False, f'{nombre}: el cursor no llega ({m.pantalla()})')
        continue
    m.pad = 0x80
    r = m.correr(30_000_000, lambda m: m.mapper != 0xFF, nmi_cada=9000)
    m.pad = 0
    if isinstance(esp, str):
        m.correr(300_000, nmi_cada=9000)
        pan = m.pantalla()
        comprobar(r != 'parada' and esp in pan, f'{nombre}: «{esp}» ({[l for l in pan.splitlines() if l.strip()][-2:]})')
        continue
    mp, hi, b6, prg, chr_ = esp
    if r != 'parada':
        comprobar(False, f'{nombre}: no se lanza ({r}; {[l for l in m.pantalla().splitlines() if l.strip()][-2:]})')
        continue
    comprobar(m.mapper == mp and m.fpga.get(141, 0) & 15 == hi and m.fpga.get(134) == b6,
              f'{nombre}: mapper {m.mapper} / alto {m.fpga.get(141)} / byte 6 ${m.fpga.get(134, 0):02X} '
              f'(esperado {mp}/{hi}/${b6:02X})')
    rbf = bytes(m.fpga_cfgs[-1][:6]) if m.fpga_cfgs else b''
    comprobar(rbf == b'RBF%03d' % (mr[mp] if hi == 0 else mr[512 + mp]), f'{nombre}: el RBF {rbf}')
    comprobar(bytes(m.prgrom[:len(prg)]) == prg, f'{nombre}: la PRG ({len(prg) // 1024} KiB) en la SRAM PRG')
    if chr_:
        comprobar(bytes(m.chr[:len(chr_)]) == chr_, f'{nombre}: la CHR ({len(chr_) // 1024} KiB) en la SRAM CHR')
    n16 = len(prg) // 16384
    comprobar(m.fpga.get(132) == (1 << (n16 - 1).bit_length()) - 1, f'{nombre}: reg 132 = {m.fpga.get(132)}')

print(f'fallos: {fallos}')
sys.exit(1 if fallos else 0)
