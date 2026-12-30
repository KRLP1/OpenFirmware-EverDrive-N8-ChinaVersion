#!/usr/bin/env python3
"""probar_ss.py --bios BIOS.bin --rbf 255.RBF --trabajo DIR — Prueba los save states del OS (ss.s y ss_res.s, fases 1 y 2) en el modelo de
tools/bios (maquina.py lleva un modelo del motor de la FPGA, hdl/rtl/ss_motor.v). GPL-3.0-or-later, código propio.

Con la BIOS real y una SD de prueba: la opción «Save states» en Sí, un juego NROM con CHR-RAM y PRG-RAM (un programa propio
que cuenta fotogramas en la NMI y lee el mando) y otros mappers. Comprueba que al lanzar se crea EDFC/STATES y el .sst
(contiguo, 96 KiB), que el gancho corre en cada NMI sin cambiar el juego, que Abajo+Start guarda en la SD (y en la PRG-RAM) y
el juego sigue igual, que Arriba+Start lo carga (RAM, nametables, CHR-RAM, PRG-RAM, paleta, OAM, registros de la PPU y de la
APU, A/X/Y/S, el registro del mapper) y que sin archivo usa la copia de la PRG-RAM; sin nada que cargar, el juego sigue.
Fase 2: los mensajes de texto, el menú dentro del juego (Arriba+Select: ranuras 1-4, volver al juego, volver al menú del OS),
las combinaciones de Opciones (N8OP +19..+22), MMC1 (con el registro serie a medias) y MMC3, y un .sst de la versión 1."""
import argparse, os, pathlib, re, shutil, subprocess, sys

RAIZ = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / 'tools/bios'))
from maquina import Maquina, SD, solo_es   # noqa: E402
import ss_mapas                    # noqa: E402
sys.path.insert(0, str(RAIZ / 'hdl/tools'))
import gen_ss_mapas               # noqa: E402  (las direcciones de los registros de cada mapper)
import random                     # noqa: E402
Maquina.ROJO = True                 # la fila elegida (registro 142) sale con ▶ en m.pantalla()

p = argparse.ArgumentParser()
p.add_argument('--bios', required=True)
p.add_argument('--rbf', required=True)
p.add_argument('--trabajo', required=True)
p.add_argument('--os', default=str(RAIZ / 'os/build/OS.BIN'))
p.add_argument('--volcar', help='carpeta donde dejar la PRG-RAM (prgram.bin) y la M4K (m4k.bin) tras lanzar un juego NROM con los '
               'save states, para el banco de Mesen2 (tools/n8sim: N8_SS_PRGRAM, N8_SS_M4K)')
a = p.parse_args()
t = pathlib.Path(a.trabajo)
t.mkdir(parents=True, exist_ok=True)
(t / 'edfc').mkdir(exist_ok=True)
shutil.copy(a.os, t / 'edfc/OS.BIN')
if (pathlib.Path(a.os).parent / 'OSX.BIN').exists():   # las ranuras $80 y $81 (1.3.0.59)
    shutil.copy(pathlib.Path(a.os).parent / 'OSX.BIN', t / 'edfc/OSX.BIN')
shutil.copy(a.rbf, t / 'edfc/255.RBF')
shutil.copy(pathlib.Path(a.os).parent / 'LANG.BIN', t / 'edfc/LANG.BIN')
os.environ.setdefault('MTOOLS_SKIP_CHECK', '1')
bios = pathlib.Path(a.bios).read_bytes()
DESP = 8192 * 512

etiquetas = {}
for linea in (pathlib.Path(a.os).parent / 'os.lbl').read_text().split('\n'):
    if linea.startswith('al '):
        _, dire, nombre = linea.split()
        etiquetas[nombre.lstrip('.')] = int(dire, 16)

fallos = []
def comprobar(cond, texto):
    print(('ok    ' if cond else 'FALLO ') + texto)
    if not cond:
        fallos.append(texto)


# ------------------------------------------------------------------ el juego de prueba
def ensamblar(prog, org):
    """prog: lista de bytes, etiquetas ('nombre:') y referencias ('<nombre', '>nombre', ('rel', nombre))."""
    dirs, pc = {}, org
    for x in prog:
        if isinstance(x, str) and x.endswith(':'):
            dirs[x[:-1]] = pc
        else:
            pc += 1
    out = bytearray()
    for x in prog:
        if isinstance(x, str) and x.endswith(':'):
            continue
        if isinstance(x, int):
            out.append(x)
        elif isinstance(x, tuple):
            out.append((dirs[x[1]] - (org + len(out) + 1)) & 0xFF)
        else:
            v = dirs[x[1:]]
            out.append(v & 0xFF if x[0] == '<' else v >> 8)
    return out, dirs

# Reset: PRG-RAM $6000 = $11, CHR-RAM $0000 = $22, nametables $2000 = $33 y $2400 = $44, paleta $3F01 = $16, OAM 0 = $55,
# APU $4003 = $5A, scroll, pantalla y NMI, y un $2005 suelto (w = 1 en cada NMI). Bucle: inc $10. NMI: lee el mando en $11 (strobe y 8 lecturas), inc $12 y $6001 = $12.
PROG = [
    'reset:', 0x78, 0xD8, 0xA2, 0xFF, 0x9A, 0xA9, 0x00, 0x8D, 0x00, 0x20, 0x8D, 0x01, 0x20,
    0xA9, 0x11, 0x8D, 0x00, 0x60,
    0xA9, 0x00, 0x8D, 0x06, 0x20, 0x8D, 0x06, 0x20, 0xA9, 0x22, 0x8D, 0x07, 0x20,
    0xA9, 0x20, 0x8D, 0x06, 0x20, 0xA9, 0x00, 0x8D, 0x06, 0x20, 0xA9, 0x33, 0x8D, 0x07, 0x20,
    0xA9, 0x24, 0x8D, 0x06, 0x20, 0xA9, 0x00, 0x8D, 0x06, 0x20, 0xA9, 0x44, 0x8D, 0x07, 0x20,
    0xA9, 0x3F, 0x8D, 0x06, 0x20, 0xA9, 0x01, 0x8D, 0x06, 0x20, 0xA9, 0x16, 0x8D, 0x07, 0x20,
    0xA9, 0x00, 0x8D, 0x03, 0x20, 0xA9, 0x55, 0x8D, 0x04, 0x20,
    0xA9, 0x5A, 0x8D, 0x03, 0x40, 0xA9, 0x40, 0x8D, 0x17, 0x40,
    0xA9, 0x00, 0x8D, 0x05, 0x20, 0xA9, 0x08, 0x8D, 0x05, 0x20,
    0xA9, 0x1E, 0x8D, 0x01, 0x20, 0xA9, 0x81, 0x8D, 0x00, 0x20,
    0xA9, 0x00, 0x8D, 0x05, 0x20,            # una escritura de $2005 suelta: el NMI llega con w = 1 (como Battletoads)
    'bucle:', 0xE6, 0x10, 0x4C, '<bucle', '>bucle',
    'nmi:', 0x48, 0x8A, 0x48,
    0xA9, 0x01, 0x8D, 0x16, 0x40, 0xA9, 0x00, 0x8D, 0x16, 0x40, 0xA2, 0x08,
    'pad:', 0xAD, 0x16, 0x40, 0x4A, 0x26, 0x11, 0xCA, 0xD0, ('rel', 'pad'),
    0xE6, 0x12, 0xA5, 0x12, 0x8D, 0x01, 0x60,
    0x68, 0xAA, 0x68, 0x40,
    'irq:', 0x40,
]
cod, DIRS = ensamblar(PROG, 0xC000)

def rom_juego(mapper=0, semilla=0):
    prg = bytearray(16384)
    prg[:len(cod)] = cod
    prg[0x3FFA:] = bytes([DIRS['nmi'] & 0xFF, DIRS['nmi'] >> 8, 0x00, 0xC0, DIRS['irq'] & 0xFF, DIRS['irq'] >> 8])
    prg[0x2000] = semilla
    cab = bytes([0x4E, 0x45, 0x53, 0x1A, 1, 0, (mapper & 15) << 4 | 0x01, mapper & 0xF0]) + bytes(8)   # CHR-RAM, vertical
    if mapper > 255 or mapper == 176:          # NES 2.0: los bits 11-8, 8 KiB de PRG-RAM y 8 de CHR-RAM (sin declararla, el 176 no se admite)
        cab = cab[:7] + bytes([cab[7] | 8, mapper >> 8, 0, 7, 7]) + bytes(4)
    return cab + bytes(prg)

# ------------------------------------------------------------------ la SD
maprout = bytearray([0xFF]) * 1024               # (el sector 1: los de 256 en adelante)
for mp in ss_mapas.ADMITIDOS:                  # (en la consola el FCG va al 103: aquí da igual, el RBF es de mentira)
    maprout[mp if mp < 256 else mp + 256] = 100
for mp in (285, 542):                          # (10j: con RBF, pero sin save states)
    maprout[mp + 256] = 100
(t / 'edfc/MAPROUT.BIN').write_bytes(maprout)
rbf100 = bytes((i * 7 + 1) & 0xFF for i in range(51200))
Maquina.RBF_EEPROM = staticmethod(lambda cfg: bytes(cfg[:64]) == rbf100[:64])   # la ventana de las EEPROM (16, 157 y 159)

def imagen(nombre, juegos, states=False):
    img = t / nombre
    subprocess.run(['sh', str(RAIZ / 'tools/bios/hacer_sd.sh'), str(img), '32', 'si', str(t / 'edfc')], check=True,
                   stdout=subprocess.DEVNULL)
    dest = f'{img}@@{DESP}'
    if states:
        subprocess.run(['mmd', '-i', dest, '::EDFC/STATES'], check=True)
    for n, datos in (('EDFC/MAPS/100.RBF', rbf100),) + tuple(juegos.items()):
        f = t / 'tmp.bin'
        f.write_bytes(datos)
        subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)
    return img

def particion(m):
    f = t / 'part.img'
    f.write_bytes(bytes(m.sd.img[DESP:]))
    return f

def leer_archivo(m, ruta):
    f = t / 'sacado.bin'
    f.unlink(missing_ok=True)
    r = subprocess.run(['mcopy', '-n', '-i', str(particion(m)), f'::{ruta}', str(f)], capture_output=True)
    return f.read_bytes() if r.returncode == 0 else None

def fsck(m):
    r = subprocess.run(['fsck.fat', '-n', str(particion(m))], capture_output=True, text=True)
    avisos = [l for l in r.stdout.split('\n') if l and not l.startswith('fsck.fat ') and 'files,' not in l
              and 'Free cluster summary uninitialized' not in l]
    return avisos + ([f'salida {r.returncode}'] if r.returncode else [])

def n8op(m, ss=1, suma=None):
    """N8OP en el banco 8 (principal.s: opc_cargar): opciones de fábrica, español, y +17/+18 save states."""
    bits = 1 << 4
    d = bytearray(b'N8OP') + bytes([4, 4 + 0x5A, bits, (bits + 0xA5) & 0xFF])
    d += bytes([4] * 6) + bytes([(0x5A + 24) & 0xFF]) + bytes([0, 0xA5])
    d += bytes([ss, (ss + 0xA5) & 0xFF if suma is None else suma])
    m.prgram[0x10120:0x10120 + len(d)] = d

def arrancar(img, ss=1):
    m = Maquina(bios, SD(pathlib.Path(img).read_bytes(), sdhc=True))
    ok = m.arrancar_bios() == 'parada' and m.cpu.pc == 0x8000
    n8op(m, ss)
    m.correr(2_500_000, nmi_cada=9000)
    return m, ok

def toca(m, mascara):
    m.pad = mascara; m.correr(30_000, nmi_cada=9000); m.pad = 0; m.correr(30_000, nmi_cada=9000)

def lanzar(m, nombre):
    for _ in range(25):                              # el cursor hasta la fila del juego (la lista va ordenada)
        if any(l[2] == '▶' and nombre in l for l in m.pantalla().split('\n')):
            break
        toca(m, 0x04)
    m.pad = 0x80
    r = m.correr(8_000_000, solo_es(lambda m: m.mapper != 0xFF), nmi_cada=9000)
    m.pad = 0
    return r == 'parada'

NMI_CADA = 3000                                      # instrucciones del juego por fotograma (el bucle es corto)
# (fotogramas(m, n) deja el último NMI entrado pero sin correr: tras pulsar() —que acaba con el NMI del juego terminado—, n
# fotogramas suben el contador del juego en n - 1)
def fotogramas(m, n, pad=0):
    m.pad = pad
    for _ in range(n):
        m.correr(NMI_CADA, nmi_cada=NMI_CADA)
    m.pad = 0

def pulsar(m, combo):
    """La combinación tres fotogramas (dispara el segundo) y suelta; el guardado o la carga corren entera (con el NMI apagado
    el bucle sigue hasta que vuelve el NMI del juego)."""
    antes = m.ganchos
    fotogramas(m, 3, combo)
    m.correr(4_000_000, solo_es(lambda m: m.ppu_ctrl & 0x80 and m.cpu.pc >= 0xC000 and not m.ss_os), nmi_cada=NMI_CADA)
    m.correr(100)                                    # el NMI del juego, hasta su RTI
    return m.ganchos - antes

def ss_reg(m):
    return bytes(m.prgram[0x10160:0x10172])

def bloque_sd(m, ruta='EDFC/STATES/JUEGO.sst'):
    d = leer_archivo(m, ruta)
    return d

def bloque_ram(m):
    """La zona A (bancos 9-11): el estado capturado al entrar."""
    return bytes(m.prgram[0x12000:0x18000])

def bloque_b(m):
    """La zona B (bancos 5-7): lo cargado, o la copia sin archivo."""
    return bytes(m.prgram[0x0A000:0x10000])

def pantalla_ss(m, condicion=lambda m: m.ss_ctl & 1, mas=2000):
    """Corre hasta que el modo SS enciende la vista de la fuente (mensaje o menú) y devuelve la pantalla como texto."""
    m.correr(4_000_000, solo_es(lambda m: m.ss_os and condicion(m)), nmi_cada=NMI_CADA)
    m.correr(mas)
    return m.pantalla()

def acabar(m):
    m.correr(4_000_000, solo_es(lambda m: m.ppu_ctrl & 0x80 and m.cpu.pc >= 0xC000 and not m.ss_os), nmi_cada=NMI_CADA)
    m.correr(100)

def tecla_menu(m, mascara):
    """Una pulsación dentro del menú (lee el mando él mismo, sin NMI)."""
    m.pad = mascara
    m.correr(3000)
    m.pad = 0
    m.correr(3000)


# ================================================================== 1. lanzar con la opción: carpeta y archivo nuevos
img = imagen('ss1.img', {'JUEGO.NES': rom_juego(0), 'UX.NES': rom_juego(2), 'AX.NES': rom_juego(7),
                         'MMC1.NES': rom_juego(1)})
m, ok = arrancar(img)
comprobar(ok, 'la BIOS salta al OS')
ok = lanzar(m, 'JUEGO')
comprobar(ok and m.mapper == 0, f'JUEGO.NES se lanza (mapper {m.mapper})')
r = ss_reg(m)
comprobar(r[:4] == b'N8SS' and r[4] == 1 and r[9] == 0 and r[12] == 0 and r[13] == 1,
          f'SS_REG en el banco 8: firma, archivo usable, mapper 0, CHR-RAM, PRG 16 KiB ({r.hex()})')
comprobar(m.fpga.get(144) == 1 and m.cpld[9] & 8, 'reg 144 = 1 y el bit 3 del reg 9 del CPLD (motor v5)')
comprobar(r[15] == 1, 'SS_REG +15 = 1: la FPGA ve el dato de la APU (como en la Famicom)')
comprobar(m.m4k[:3] == bytes([0x8D, 0xF0, 0x43]) and m.m4k[0x100:0x103] == bytes([0x8D, 0xF6, 0x43]),
          'la M4K tiene el sondeo ($4200) y la salida ($4300)')
sst = bloque_sd(m)
comprobar(sst is not None and len(sst) == 96 * 1024 and set(sst) == {0xFF},
          f'EDFC/STATES/JUEGO.sst creado: 96 KiB de $FF ({len(sst) if sst else None})')
comprobar(not fsck(m), f'fsck.fat sin avisos tras crear la carpeta y el archivo ({fsck(m)})')
lba = int.from_bytes(r[5:9], 'little')
comprobar(bytes(m.sd.img[lba * 512:(lba + 192) * 512]) == sst, f'el sector apuntado ({lba}) es el principio del .sst, contiguo')
res = etiquetas['__SSRES_RUN__'] & 0x7FFF
comprobar(m.prgram[0x18000 | res] == 0xA9, 'el residente está en la zona de trabajo ($D600)')
comprobar(r[16] == 0 and r[17] == 4, f'SS_REG: ranura actual 1, el archivo tiene 4 ranuras ({r[16]}, {r[17]})')
comprobar(m.ss_combos == [0x14, 0x18, 0x28], f'las combinaciones de fábrica en el motor ({m.ss_combos})')
if a.volcar:
    v = pathlib.Path(a.volcar)
    v.mkdir(parents=True, exist_ok=True)
    (v / 'prgram.bin').write_bytes(bytes(m.prgram))
    (v / 'm4k.bin').write_bytes(bytes(m.m4k))

# ================================================================== 2. el juego corre sin gancho (sin acción, ningún NMI tocado)
m.correr(3000)
fotogramas(m, 10)
g0, c0 = m.ganchos, m.ram[0x12]
fotogramas(m, 20)
comprobar(m.ganchos == g0 and (m.ram[0x12] - c0) & 0xFF == 20 and m.ram[0x11] == 0,
          f'20 fotogramas sin acción: ningún gancho (sin retraso: issues #32, #34, #36), el NMI del juego 20 veces, mando a 0 '
          f'({m.ganchos - g0}, {(m.ram[0x12] - c0) & 0xFF})')
fotogramas(m, 2, 0x81)
comprobar(m.ram[0x11] == 0x81 and m.ss_accion == 0, 'el juego lee su mando (A+Derecha) igual que sin gancho; sin acción')

# ================================================================== 3. guardar (Abajo+Start)
ram_antes = bytes(m.ram)
pila = m.cpu.s
m.pal[0x10] = 0x22                             # una PPU que no refleja $3F10 en $3F00 al leer (issue #32): otro color ahí
n = pulsar(m, 0x14)
comprobar(m.pal[0] == 0x0F and m.pal[0x10] == 0x0F,
          f'guardar: $3F10 se repone con el color de $3F00, no con lo leído (issue #32) ({m.pal[0]:02X} {m.pal[0x10]:02X})')
sst = bloque_sd(m)
cab = sst[:512]
comprobar(cab[:4] == b'N8ST' and cab[4] == 2 and cab[5] == 0 and cab[8] == 0 and cab[9] == 1,
          f'guardar: la cabecera del .sst («N8ST», versión 2, mapper 0, CHR-RAM, PRG 1) ({cab[:16].hex()})')
s_ = cab[19]
comprobar(sst[0x200 + 0x100 + ((s_ + 3) & 0xFF)] == 0xC0 and sst[0x200 + 0x300] == ram_antes[0x300],
          f'guardar: la RAM de la consola en el bloque, con el NMI en la pila (S = {s_:02X}, vuelta a $C0xx)')
g12 = sst[0x200 + 0x12]
comprobar(sst[0x200 + 0x11] == 0x14 and sst[0x4000 + 1] == g12,
          f'guardar: en el bloque, el mando del juego (Abajo+Start) y el contador del NMI ({g12:02X}) con su copia en la PRG-RAM')
comprobar(sst[0xA00] == 0x33 and sst[0xA00 + 0x400] == 0x44 and sst[0x2000] == 0x22 and sst[0x4000] == 0x11,
          'guardar: nametables (las dos páginas), CHR-RAM y PRG-RAM en el bloque')
comprobar(cab[32 + 1] == 0x16 and sst[0x100] == 0x55 and cab[64 + 3] == 0x5A and cab[64 + 0x17] == 0x40,
          'guardar: paleta, OAM y APU espiada ($4003, $4017) en el bloque')
comprobar(cab[23] == 0x81 and cab[24] == 0x1E and cab[20] == 0x20 and cab[21] == 0x04 and cab[22] == 0x80,
          f'guardar: $2000, $2001 y el scroll espiados (t = $0420, x = 0, w = 1) ({cab[16:26].hex()})')
comprobar(bloque_ram(m)[:0x6000] == sst[:0x6000], 'guardar: la copia de la PRG-RAM (bancos 9-11) es la del archivo')
comprobar(m.ss_os is False and m.ss_est == 0 and m.ppu_ctrl == 0x81 and m.ppu_mask == 0x1E and m.cpu.pc >= 0xC000,
          f'guardar: de vuelta en el juego, con $2000/$2001 como estaban (pc {m.cpu.pc:04X})')
comprobar(m.nt[0] == 0x33 and m.nt[0x400] == 0x44 and m.chr[0] == 0x22 and m.prgram[0] == 0x11 and m.pal[1] == 0x16
          and m.oam[0] == 0x55, 'guardar: nametables, CHR-RAM, PRG-RAM, paleta y OAM siguen igual')
fotogramas(m, 5)
comprobar(m.ram[0x12] == (g12 + 5) & 0xFF and m.ram[0x11] == 0, f'guardar: el juego sigue desde donde estaba ({m.ram[0x12]:02X})')
comprobar(not fsck(m), 'guardar: fsck.fat sin avisos')

# ================================================================== 4. cambiar todo y cargar (Arriba+Start)
fotogramas(m, 30)
m.nt[0] = 0x99; m.nt[0x400] = 0x98; m.chr[0] = 0x97; m.prgram[0] = 0x96; m.pal[1] = 0x01; m.oam[0] = 0x02
m.ram[0x300] = 0xEE
n = pulsar(m, 0x18)
comprobar(m.nt[0] == 0x33 and m.nt[0x400] == 0x44 and m.chr[0] == 0x22 and m.prgram[0] == 0x11,
          f'cargar: nametables, CHR-RAM y PRG-RAM como al guardar ({m.nt[0]:02X} {m.nt[0x400]:02X} {m.chr[0]:02X} {m.prgram[0]:02X})')
comprobar(m.pal[1] == 0x16 and m.oam[0] == 0x55 and m.ram[0x300] == ram_antes[0x300],
          'cargar: paleta, OAM y RAM de la consola como al guardar')
comprobar(m.ram[0x12] == (g12 + 1) & 0xFF,
          f'cargar: el NMI del juego sigue desde el punto guardado (contador {m.ram[0x12]:02X} = el guardado + 1)')
comprobar(m.ppu_ctrl == 0x81 and m.ppu_mask == 0x1E and not m.ss_os and m.cpu.pc >= 0xC000 and m.ppu_latch == 1,
          'cargar: de vuelta en el juego con $2000/$2001 del bloque y w = 1 como estaba')
fotogramas(m, 3)
comprobar(m.ram[0x12] == (g12 + 3) & 0xFF and m.ram[0x11] == 0, f'cargar: el juego sigue corriendo ({m.ram[0x12]:02X})')

# ================================================================== 5. mantener la combinación no repite; cargar otra vez
e = m.entradas
fotogramas(m, 10, 0x18)
m.correr(4_000_000, solo_es(lambda m: m.ppu_ctrl & 0x80 and m.cpu.pc >= 0xC000 and not m.ss_os), nmi_cada=NMI_CADA)
g = m.ganchos
fotogramas(m, 5, 0x18)
comprobar(m.entradas - e == 1 and m.ganchos == g, f'Arriba+Start mantenido 15 fotogramas: una sola carga ({m.entradas - e})')

# ================================================================== 6. otro arranque: el archivo vale tras apagar (sesión nueva)
ram = bytearray(m.prgram)
m2 = Maquina(bios, SD(bytes(m.sd.img), sdhc=True), prgram=bytes(ram))
m2.arrancar_bios()
n8op(m2)
m2.correr(2_500_000, nmi_cada=9000)
lanzar(m2, 'JUEGO')
m2.correr(3000)
fotogramas(m2, 10)
comprobar(ss_reg(m2)[14] == (ss_reg(m)[14] + 1) & 0xFF, 'otro lanzamiento: sesión nueva en SS_REG')
pulsar(m2, 0x18)
comprobar(m2.ram[0x12] == (g12 + 1) & 0xFF and m2.prgram[0] == 0x11, 'tras apagar y volver a lanzar: Arriba+Start carga el .sst')

# ================================================================== 7. nada guardado; sin archivo, la copia de la PRG-RAM
img7 = imagen('ss7.img', {'JUEGO.NES': rom_juego(0)}, states=True)
m, _ = arrancar(img7)
lanzar(m, 'JUEGO')
m.correr(3000)
fotogramas(m, 5)
c = m.ram[0x12]
pulsar(m, 0x18)
comprobar(not m.ss_os and m.ram[0x12] in ((c + 2) & 0xFF, (c + 3) & 0xFF) and m.prgram[0] == 0x11,   # (espía: un NMI más tarde)
          f'cargar sin nada guardado (el .sst lleno de $FF): el juego sigue como estaba ({m.ram[0x12]:02X})')
m.prgram[0x10164] = 0                          # SS_REG+4 = 0: sin archivo (no se pudo crear o no está contiguo)
sd_antes = bytes(m.sd.img)
fotogramas(m, 5)
pulsar(m, 0x14)
g = m.ram[0x12]
comprobar(bytes(m.sd.img) == sd_antes and bloque_b(m)[:4] == b'N8ST',
          'guardar sin archivo: la SD no se toca y el bloque queda en la PRG-RAM (zona B, «solo en memoria»)')
fotogramas(m, 20)
m.prgram[0] = 0x77; m.nt[0] = 0x78
pulsar(m, 0x18)
comprobar(m.ram[0x12] == g and m.prgram[0] == 0x11 and m.nt[0] == 0x33,
          f'cargar sin archivo: la copia de la PRG-RAM de esta sesión ({m.ram[0x12]:02X} {g:02X})')

# ================================================================== 8. otros mappers: el registro del mapper vuelve
img8 = imagen('ss8.img', {'UX.NES': rom_juego(2), 'AX.NES': rom_juego(7), 'MMC1.NES': rom_juego(1)}, states=True)
for nombre, mapper, valor in (('UX', 2, 0x05), ('AX', 7, 0x13)):
    m, _ = arrancar(img8)
    lanzar(m, nombre)
    comprobar(m.fpga.get(144, 0) & 1, f'{nombre}.NES (mapper {mapper}): gancho activo')
    m.correr(3000)
    m.mapper_escribir(0x8000, valor)           # (el juego de prueba no escribe el registro: se pone a mano)
    fotogramas(m, 5)
    pulsar(m, 0x14)
    m.mapper_escribir(0x8000, 0)
    fotogramas(m, 5)
    pulsar(m, 0x18)
    comprobar(m.mapper_exportar()[0] == valor, f'{nombre}.NES: al cargar, la salida escribe el registro del mapper (${m.mapper_exportar()[0]:02X})')

# ================================================================== 10. MMC1 y MMC3: sus registros vuelven al cargar
img10 = imagen('ss10.img', {'MMC1.NES': rom_juego(1), 'MMC3.NES': rom_juego(4)}, states=True)
m, _ = arrancar(img10)
lanzar(m, 'MMC1')
comprobar(m.fpga.get(144, 0) & 1, 'MMC1.NES (mapper 1): gancho activo')
m.correr(3000)
for reg, val in ((0x8000, 0x12), (0xA000, 0x03), (0xC000, 0x05), (0xE000, 0x07)):   # (el juego de prueba no los escribe)
    for i in range(5):
        m.mapper_escribir(reg, (val >> i) & 1)
m.mapper_escribir(0x8000, 1); m.mapper_escribir(0x8000, 0)        # dos bits a medias en el serie
guardado = list(m.mmc1)
fotogramas(m, 5)
pulsar(m, 0x14)
comprobar(m.mmc1 == guardado, f'MMC1: guardar no toca el mapper ({m.mmc1})')
m.mapper_escribir(0x8000, 0x80)
for i in range(5):
    m.mapper_escribir(0xE000, (0x0A >> i) & 1)
fotogramas(m, 5)
n0 = len(m.map_escrituras)
pulsar(m, 0x18)
comprobar(m.mmc1 == guardado, f'MMC1: al cargar, control, CHR 0, CHR 1, PRG y el serie a medias como al guardar '
          f'({m.mmc1} {guardado})')
n_ = sum(1 for a_, _ in m.map_escrituras[n0:] if a_ >= 0x8000)
comprobar(n_ == 1 + 20 + 2, f'MMC1: 23 escrituras en la salida ({n_})')

m, _ = arrancar(img10)
lanzar(m, 'MMC3')
comprobar(m.fpga.get(144, 0) & 1, 'MMC3.NES (mapper 4): gancho activo')
m.correr(3000)
for i in range(8):
    m.mapper_escribir(0x8000, 0x40 | i); m.mapper_escribir(0x8001, 0x10 + i)
for a_, v_ in ((0x8000, 0xC3), (0xA000, 0x01), (0xA001, 0x80), (0xC000, 0x37), (0xC001, 0), (0xE001, 0)):
    m.mapper_escribir(a_, v_)
guardado = list(m.mmc3)
fotogramas(m, 5)
pulsar(m, 0x14)
sst = bloque_sd(m, 'EDFC/STATES/MMC3.sst')
comprobar(sst[96:96 + 13] == bytes(guardado), f'MMC3: los 16 bytes del mapper en la cabecera ({sst[96:112].hex()})')
for i in range(8):
    m.mapper_escribir(0x8000, i); m.mapper_escribir(0x8001, 0x30 + i)
for a_, v_ in ((0xA000, 0), (0xA001, 0x40), (0xC000, 0x99), (0xE000, 0)):
    m.mapper_escribir(a_, v_)
fotogramas(m, 5)
pulsar(m, 0x18)
comprobar(m.mmc3 == guardado, f'MMC3: al cargar, R0-R7, $8000, $A000, $A001, latch e IRQ como al guardar ({m.mmc3})')
comprobar((0xC001, 0) in m.map_escrituras[-3:] or any(a_ == 0xC001 for a_, _ in m.map_escrituras[-4:]),
          'MMC3: la salida recarga el contador ($C001)')

# ================================================================== 10b. fase 3: los mappers nuevos (tools/bios/ss_mapas.py)
# Para cada uno: escrituras al azar en sus registros, guardar (el mapper no cambia), más escrituras y cargar: el programa de
# salida (la tabla del OS) lo deja como al guardar. El 79 también en la NES (el dato de $4100 no llega: se repone en $5100).
EN_OS = ss_mapas.en_el_os() - ss_mapas.SOLO_GRANDES   # (esos, en probar_ss_grandes.py)
                                                                   # (con N8_SS_TODOS=1, como al compilar el OS, también los que esperan su prueba en consola)
FASE3 = [n for n in sorted(EN_OS) if n not in (0, 1, 2, 3, 4, 7, 155)]
def rom_sin_prgram(n):
    # el juego de prueba escribe $6000 y $6001 (PRG-RAM): con los mappers que tienen ahí sus registros (86, 87, 140, 184,
    # 37, 47, 115, 189) cambiaría el mapper en cada NMI. Aquí esas dos escrituras van a la RAM ($0700, $0701).
    r = bytearray(rom_juego(n))
    for x in (b'\x8D\x00\x60', b'\x8D\x01\x60'):
        i = r.find(x, 16)
        assert i > 0
        r[i + 2] = 0x07
    if n == 5:                                  # el MMC5, con CHR-ROM (con CHR-RAM no se admite: el banco 4 no cabe en la ranura)
        r[5] = 1
        r += bytes(8192)
    return bytes(r)
imgs10b = {}                                    # (pocos juegos por SD: lanzar() solo baja el cursor por una página)
for k in range(0, len(FASE3), 8):
    img_ = imagen(f'ss10b{k}.img', {f'M{n}.NES': rom_sin_prgram(n) for n in FASE3[k:k + 8]}, states=True)
    for n in FASE3[k:k + 8]:
        imgs10b[n] = img_
TROZOS = 7                                      # probar_par.py reparte los mappers entre 7 procesos (N8_TROZO=k/n)
k_, n_ = (int(x) for x in os.environ.get('N8_TROZO', '0/1').split('/'))
solo_ = os.environ.get('N8_MAPPERS')            # N8_MAPPERS=36,79n: solo esos (al desarrollar)
for n in ([x if x == '79n' else int(x) for x in solo_.split(',')] if solo_ else FASE3 + ['79n'])[k_::n_]:
    rnd = random.Random(f'ss10b {n}')           # (una semilla por mapper: igual en serie que por partes)
    nes = n == '79n'
    n = 79 if nes else n
    Maquina.NES_APU_CIEGA = nes
    m, _ = arrancar(imgs10b[n])
    lanzar(m, f'M{n}')
    comprobar(m.mapper == n & 0xFF, f'M{n}.NES: lanzado (mapper {m.mapper})')
    nom = f'M{n}.NES' + (' en la NES' if nes else '')
    if not m.fpga.get(144, 0) & 1:
        comprobar(False, f'{nom}: gancho activo')
        continue
    if n in (116, 176):                         # la copia del espía sale del OS con los valores de encendido de R0-R11
        comprobar(list(m.m4k[0x30:0xC0]) == ss_mapas.copia_vacia(n), f'{nom}: la copia del espía, con los valores de encendido')
    m.correr(3000)
    def azar(k):
        for _ in range(k):
            a_, msk, *mas = rnd.choice(gen_ss_mapas.DIRS[n])
            if a_ == 'P':                       # una lectura de la PPU (los latches del MMC2/MMC4)
                m.mapa.ppu_leer(msk)
                continue
            if a_ == 'L':                       # una lectura de la CPU (el 175)
                m.mapa.leer(msk)
                continue
            for a_, msk, *mas in (msk if a_ == 'S' else [(a_, msk, *mas)]):       # ('S': varias escrituras seguidas)
                v_ = rnd.randrange(256)
                if msk == 'D':                  # el dato va en la dirección (250)
                    a_ |= v_
                elif msk is not None:
                    v_ &= msk
                m.mapper_escribir(a_, v_ | (mas[0] if mas else 0))
    if n == 19:                                 # (las cuatro nametables, escritas al empezar, como los juegos)
        for i in range(4):
            m.mapper_escribir(0xC000 + 0x800 * i, 0xE0 + i)
    azar(60)
    if n == 73:                                 # (la recarga, distinta del contador: cada una se repone por su lado)
        for i in range(4):
            m.mapper_escribir(0x8000 + 0x1000 * i, (m.mapa.cnt >> 4 * i) + 1 + i)
    guardado = m.mapa.exportar()
    snd_g = list(m.m4k[0x30:0xC0])              # la copia del espía
    ex_g = bytes(m.mapa.exram) if n == 5 else None
    fotogramas(m, 5)
    pulsar(m, 0x14)
    igual = lambda: ss_mapas.comparables(n, m.mapa.exportar()) == ss_mapas.comparables(n, guardado)
    ok1 = igual()
    azar(40)
    fotogramas(m, 5)
    n0 = len(m.map_escrituras)
    ahora = m.mapa.exportar()
    pulsar(m, 0x18)
    if n == 5:
        n0 += 1026                              # la captura al entrar: $5104 = 2, 1 KiB de la ExRAM y $5104 otra vez
    esperadas = [e for e in ss_mapas.reponer(n, guardado, snd_g, ahora=ahora, exram=ex_g) if e[0] >= 0x4000]
    hechas = [e for e in m.map_escrituras[n0:] if (e[0] >= 0x8000 or e[0] < 0x6000 or e in esperadas)
              and not 0x4300 <= e[0] < 0x4400]          # (el 254 también ve las del gancho en la M4K: no hace nada con ellas)
    if n == 254:                                # las de relleno de $4088 (hasta el paso guardado): vale cualquier dato
        k = (guardado[12] - ahora[12] >> 1) & 31
        i4088 = [i for i, e in enumerate(hechas) if e[0] == 0x4088][:k]
        for i in i4088:
            hechas[i] = (0x4088, 0)
    comprobar(ok1 and igual() and hechas[:len(esperadas)] == esperadas,
              f'{nom}: guardar no toca el mapper y cargar lo repone con su tabla ({len(esperadas)} escrituras)'
              + ('' if ok1 and igual() and hechas[:len(esperadas)] == esperadas else
                 f' {ok1} {igual()} {guardado} {m.mapa.exportar()} ' +
                 str(next(((i, x, y) for i, (x, y) in enumerate(zip(hechas, esperadas)) if x != y), (len(hechas), len(esperadas))))))
Maquina.NES_APU_CIEGA = False

# ================================================================== 10c. fase 4a: VRC6 (24, 26) y VRC7 (85) con su sonido
# Guardar: la copia del sonido (la M4K $4240-$427F, la llena el espía de la FPGA) va a la cabecera del bloque (+128..+191) y a la
# SD. Cargar: vuelve a la M4K; los registros del mapper y el contador de IRQ exacto se reponen con la tabla; el sonido, en el
# VRC6 los 10 registros por la tabla (origen 's') y en el VRC7 la tabla FM entera con el bucle del residente (especial 4) y el índice.
def fm_resultante(escrituras):
    """La tabla FM y el índice que dejan estas escrituras en el VRC7 ($E000 con D6 silencia el puerto de sonido)."""
    tab, idx, sil = {}, 0, False
    for a_, v_ in escrituras:
        if (a_ & 0xF000) == 0xE000 and not a_ & 0x38:
            sil = bool(v_ & 0x40)
        elif (a_ & 0xF010) == 0x9010 and not sil:
            if a_ & 0x20:
                if idx < 0x40:
                    tab[idx] = v_                 # (el índice tal cual: así se ve si se escribe un espejo)
            else:
                idx = v_
    return tab, idx
for n in (24, 26, 85):
    m, _ = arrancar(imgs10b[n])
    lanzar(m, f'M{n}')
    nom = f'M{n}.NES'
    m.correr(3000)
    sst_n = f'EDFC/STATES/M{n}.sst'
    d6 = (lambda k: (0, 2, 1, 3)[k] if n == 26 else k)
    if n != 85:
        irq = [(0xF000 | d6(0), 0x30), (0xF000 | d6(1), 0x03), (0xF000 | d6(0), 0x77)]
        son = [(0x9000 | d6(0), 0x9F), (0x9000 | d6(1), 0x21), (0x9000 | d6(2), 0x85), (0x9000 | d6(3), 0x01),
               (0xA000 | d6(0), 0x4A), (0xA000 | d6(1), 0x12), (0xA000 | d6(2), 0x83),
               (0xB000 | d6(0), 0x2D), (0xB000 | d6(1), 0x55), (0xB000 | d6(2), 0x8C), (0xB003, 0x20)]
        cambio = [(0xF000 | d6(1), 0x06), (0x9000 | d6(0), 0x11), (0xA000 | d6(1), 0x22), (0xB000 | d6(2), 0x33)]
    else:
        irq = [(0xE008, 0x30), (0xF000, 0x03), (0xE008, 0x77)]
        son = ([(0xE000, 0x80)] + [x for i in range(0x0D) for x in ((0x9010, i), (0x9030, 0x30 + 7 * i))] +
               [(0x9010, 0x37), (0x9030, 0xA5), (0x9010, 0x5A), (0x9030, 0x66), (0x9010, 0x23), (0xE000, 0xC1)])
        cambio = [(0xE008, 0x05), (0xF000, 0x02), (0xE000, 0x00), (0x9010, 0x04), (0x9030, 0xEE)]
    for a_, v_ in irq + son:
        m.mapper_escribir(a_, v_)
    guardado = m.mapa.exportar()
    snd_g = list(m.m4k[0x40:0x80])
    if n != 85:
        bien = [snd_g[i] for i in (0, 1, 2, 3, 4, 5, 6, 8, 9, 10)] == [0x9F, 0x21, 0x85, 0x01, 0x4A, 0x12, 0x83, 0x2D, 0x55, 0x8C]
        bien = bien and snd_g[7] == 0 and snd_g[11] == 0 and not any(snd_g[12:])
    else:
        bien = (all(snd_g[i] == 0x30 + 7 * i for i in range(0x0D)) and snd_g[0x37] == 0xA5 and snd_g[0x23] == 0 and
                snd_g[0x1A] == 0 and not any(snd_g[0x0D:0x37]) and m.mapa.fm == 0x23)
    comprobar(bien, f'{nom}: el espía llenó la copia del sonido como el modelo ({sum(1 for x in snd_g if x)} bytes)')
    comprobar(m.mapa.cnt == 0x30 and m.mapa.reload == 0x77 and m.mapa.ctl == 3,
              f'{nom}: contador de IRQ {m.mapa.cnt:02X}, recarga {m.mapa.reload:02X}, control {m.mapa.ctl}')
    fotogramas(m, 5)
    pulsar(m, 0x14)
    sst = bloque_sd(m, sst_n)
    comprobar(sst is not None and list(sst[128:192]) == snd_g and sst[4] == 2,
              f'{nom}: guardar: la copia del sonido va a la cabecera del bloque, +128..+191 (versión 2)')
    comprobar(list(bloque_ram(m)[128:192]) == snd_g, f'{nom}: guardar: y a la zona A (la restauración sin cargar)')
    comprobar(m.mapa.exportar() == guardado, f'{nom}: guardar no toca el mapper')
    for a_, v_ in cambio:                         # cambiarlo todo: el mapper y (con el espía) la copia del sonido
        m.mapper_escribir(a_, v_)
    comprobar(list(m.m4k[0x40:0x80]) != snd_g, f'{nom}: antes de cargar, el espía ha cambiado la copia')
    fotogramas(m, 5)
    n0 = len(m.map_escrituras)
    pulsar(m, 0x18)
    hechas = m.map_escrituras[n0:]
    comprobar(ss_mapas.comparables(n, m.mapa.exportar()) == ss_mapas.comparables(n, guardado),
              f'{nom}: cargar repone los registros del mapper ({m.mapa.exportar()})')
    comprobar(m.mapa.cnt == 0x30 and m.mapa.reload == 0x77 and m.mapa.ctl == 3,
              f'{nom}: cargar: el contador de IRQ exacto ({m.mapa.cnt:02X}, recarga {m.mapa.reload:02X}, control {m.mapa.ctl})')
    comprobar(list(m.m4k[0x40:0x80]) == snd_g, f'{nom}: cargar: la copia del sonido vuelve a la M4K (para el siguiente guardado)')
    esp = ss_mapas.reponer(n, guardado, [0] * 16 + snd_g + [0] * 64)
    comprobar(hechas[:len(esp)] == esp, f'{nom}: los programas hacen las {len(esp)} escrituras del modelo')
    if n != 85:
        ult = {}
        for a_, v_ in hechas:
            ult[a_] = v_
        quiere = {e[1]: snd_g[e[2][1] - 0x40] for e in ss_mapas.tabla(n) if e[0] == 'w' and e[2][0] == 's'}
        comprobar(len(quiere) == 10 and all(ult.get(a_) == v_ for a_, v_ in quiere.items()),
                  f'{nom}: los 10 registros de sonido repuestos en sus direcciones ({len(quiere)})')
    else:
        tab, idx = fm_resultante(hechas)
        comprobar(sorted(tab) == ss_mapas.FM_REGS and all(tab[i] == snd_g[i] for i in tab) and idx == 0x23 and m.mapa.fm == 0x23,
                  f'{nom}: los 26 registros FM repuestos (sin los espejos $x9-$xF ni $08-$0F) y el índice $23 al final, aunque '
                  f'$E000 silencie ({len(tab)})')
        comprobar(m.mapa.e000 == 0xC1, f'{nom}: y $E000 (con el silencio) queda como estaba ({m.mapa.e000:02X})')
    fotogramas(m, 3)
    pulsar(m, 0x14)
    comprobar(list(bloque_sd(m, sst_n)[128:192]) == snd_g, f'{nom}: guardar otra vez tras cargar: la copia sigue siendo la misma')

# ================================================================== 10d. fase 4b: Namco 163, MMC5 y FDS, lo que no se exporta
# La RAM interna del N163, la ExRAM y los registros del MMC5, la onda y la tabla del modulador del FDS y, en el 5 y el 254, los
# bancos 1-3 de la PRG-RAM (ranuras de 96 sectores: el archivo tiene 2).
import copy                          # noqa: E402
def interno(m, n):
    mo = m.mapa
    if n == 19:
        return (mo.nt, mo.pos, mo.wp, m.m4k[0x30:0xC0])
    if n == 5:
        # ($5003/$5007 de un canal callado no se reponen: volverían a disparar la nota)
        return ({k: v for k, v in mo.reg.items() if v and not (k in (0x5003, 0x5007) and not mo.suena[k >> 2 & 1])}, mo.hi, mo.chr, mo.chr_hi, mo.enabled, mo.suena, bytes(mo.exram), m.m4k[0x30:0xC0])
    return (m.m4k[0x30:0xC0], mo.vg, mo.mg, mo.cont, mo.mpos, mo.mir, mo.vent, mo.cara, mo.rec)
img10d = imagen('ss10d.img', {f'M{n}.NES': rom_sin_prgram(n) for n in (5, 19, 254)}, states=True)
for n in (5, 19, 254):
    rnd = random.Random(f'ss10d {n}')
    nom, sst_n = f'M{n}.NES', f'EDFC/STATES/M{n}.sst'
    m, _ = arrancar(img10d)
    lanzar(m, f'M{n}')
    comprobar(m.mapper == n and m.fpga.get(144) == 1 and list(m.m4k[0x30:0xC0]) == ss_mapas.copia_vacia(n),
              f'{nom}: lanzado con el motor y la copia como la deja el encendido del chip')
    grande = n != 19
    comprobar(ss_reg(m)[17] == (2 if grande else 4) and ss_reg(m)[4] == 1, f'{nom}: ranuras del archivo: {ss_reg(m)[17]}')
    m.correr(3000)
    def lio(k):
        for _ in range(k):
            a_, msk, *mas = rnd.choice(gen_ss_mapas.DIRS[n])
            m.mapper_escribir(a_, (rnd.randrange(256) & (0xFF if msk is None else msk)) | (mas[0] if mas else 0))
        if n == 19:
            m.mapper_escribir(0xF800, 0x80)
            for i in range(128):
                m.mapper_escribir(0x4800, rnd.randrange(256))
            m.mapper_escribir(0xF800, 0x80 | rnd.randrange(128))
            for _ in range(rnd.randrange(1, 9)):
                m.mapper_escribir(0x4800, rnd.randrange(256))
            for i in range(4):
                m.mapper_escribir(0xC000 + 0x800 * i, rnd.randrange(256))
        elif n == 5:
            m.mapper_escribir(0x5104, 2)
            for i in range(1024):
                m.mapper_escribir(0x5C00 + i, rnd.randrange(256))
            m.mapper_escribir(0x5104, rnd.randrange(4))
        else:
            m.mapper_escribir(0x4023, 3)
            m.mapper_escribir(0x4087, 0x80)
            for i in range(32 + rnd.randrange(32)):
                m.mapper_escribir(0x4088, rnd.randrange(8))
            m.mapper_escribir(0x4089, 0x80)
            for i in range(64):
                m.mapper_escribir(0x4040 + i, rnd.randrange(64))
            m.mapper_escribir(0x4089, 0x02)
        m.prgram[0x2000:0x8000] = rnd.randbytes(0x6000)
        if n == 5:                              # el segundo chip de las ETROM (Uncharted Waters: $5113 = 5), bancos 4-7
            if alto is not None:
                for a_ in range(0x5113, 0x5117):
                    m.mapper_escribir(a_, 0x80 | rnd.randrange(128) if a_ != 0x5113 else rnd.randrange(4))
                m.mapper_escribir(*alto)
            m.prgram[0x8000:0x10000] = rnd.randbytes(0x8000)
    alto = None
    def b_alto():                               # el que guarda el OS: el primero de $5113-$5116 con RAM y el bit 2; si no, el 4
        r_ = [m.mapa.reg.get(a_, 0) for a_ in range(0x5113, 0x5117)]
        return next((v & 7 for i, v in enumerate(r_) if v & 4 and (i == 0 or v < 128)), 4) * 0x2000
    def al_juego():                             # (lo que cambian los NMI del juego de prueba no cuenta)
        return (copy.deepcopy(interno(m, n)), ss_mapas.comparables(n, m.mapa.exportar()), bytes(m.prgram[0x2000:0x8000]),
                bytes(m.prgram[b_alto():b_alto() + 0x2000]) if n == 5 else None)
    vueltas = [(1, 0, None), (2, 1, None)]
    if n == 5:
        vueltas += [(3 + i, i & 1, x) for i, x in enumerate(((0x5113, 5), (0x5113, 6), (0x5113, 7), (0x5113, 4), (0x5114, 5), (0x5116, 7)))]
    for vuelta, ranura, alto in vueltas:
        m.prgram[0x10170] = ranura              # SS_REG+16
        lio(80)
        g = al_juego()
        fotogramas(m, 5)
        pulsar(m, 0x14)
        comprobar(al_juego() == g, f'{nom} ({vuelta}): guardar en la ranura {ranura + 1} no cambia nada del cartucho')
        sst = bloque_sd(m, sst_n)
        o = ranura * (96 if grande else 48) * 512
        comprobar(sst[o:o + 4] == b'N8ST' and bytes(sst[o + 112:o + 256]) == bytes(m.m4k[0x30:0xC0]),
                  f'{nom} ({vuelta}): el bloque en el sector {o // 512} del .sst, con la copia de 144 bytes')
        if grande:
            comprobar(sst[o + 0x6000:o + 0xC000] == g[2], f'{nom} ({vuelta}): los bancos 1-3 de la PRG-RAM detrás (sectores 48-95)')
        if n == 5:
            comprobar(sst[o + 0x1200:o + 0x1600] == g[0][6], f'{nom} ({vuelta}): la ExRAM en los sectores 9 y 10')
            comprobar(sst[o + 0x2000:o + 0x4000] == g[3], f'{nom} ({vuelta}): el banco alto de la PRG-RAM ({b_alto() // 0x2000}) en los sectores 16-31')
        lio(60)
        if not grande:
            m.prgram[0x2000:0x8000] = g[2]      # (en el 19 esos bancos no se guardan)
        comprobar(al_juego() != g, f'{nom} ({vuelta}): antes de cargar, todo distinto')
        if n == 254:                            # el modulador corriendo: al pararlo ya no está donde al entrar
            m.mapper_escribir(0x4087, 0x00)
            m.mapa.avance = 6
        fotogramas(m, 5)
        ram = m.ram[0x300:0x700]
        pulsar(m, 0x18)
        h = al_juego()
        comprobar(h == g, f'{nom} ({vuelta}): cargar repone los registros, las memorias del chip y la PRG-RAM'
                  + ('' if h == g else f' {[i for i in range(len(g[0])) if g[0][i] != h[0][i]]} {g[1]} {h[1]} {g[2] == h[2]} {g[3] == h[3]}'
                  + (f' {set(g[0][0].items()) ^ set(h[0][0].items())}' if n == 5 else '')))
        comprobar(m.ram[0x300:0x700] == ram, f'{nom} ({vuelta}): y la RAM de la consola queda como estaba')
    if grande:                                  # sin archivo no hay sitio en la PRG-RAM: error, y el juego sigue igual
        m.prgram[0x10164] = 0
        g = al_juego()
        for c_ in (0x14, 0x18):
            fotogramas(m, 5)
            fotogramas(m, 3, c_)
            p_ = pantalla_ss(m)
            acabar(m)
            comprobar('Error de la SD' in p_ and al_juego() == g, f'{nom}: sin archivo, {"guardar" if c_ == 0x14 else "cargar"}: «Error de la SD»')
        m.prgram[0x10164] = 1
        m.prgram[0x10170] = 0                   # un sector ilegible en los bancos 1-3: no se ha tocado nada
        lba = int.from_bytes(m.prgram[0x10165:0x10169], 'little') + 80
        class SDrota(m.sd.__class__):
            def _datos(self, b):
                return [0xFF, 0x08] if b == lba else super()._datos(b)      # testigo de error
        m.sd.__class__ = SDrota
        g = al_juego()
        fotogramas(m, 5)
        fotogramas(m, 3, 0x18)
        p_ = pantalla_ss(m)
        acabar(m)
        comprobar('Error de la SD' in p_ and al_juego() == g, f'{nom}: cargar con un sector ilegible en los bancos 1-3: error y todo como estaba')
# el MMC5 con CHR-RAM (ningún juego comercial): sin save states
rom5 = bytearray(rom_sin_prgram(5)[:-8192])
rom5[5] = 0
m, _ = arrancar(imagen('ss10e.img', {'M5R.NES': bytes(rom5)}, states=True))
comprobar(lanzar(m, 'M5R') and not m.fpga.get(144, 0) & 1, 'MMC5 con CHR-RAM: el juego se lanza sin save states')
# el bit de «4 pantallas» de la cabecera: sin save states, menos en el 78 y el 154 (ahí es la marca de Holy Diver y Devil Man)
roms4 = {}
for n in (2, 78, 154):
    r_ = bytearray(rom_juego(n))
    r_[6] |= 8
    roms4[f'P{n}.NES'] = bytes(r_)
img4 = imagen('ss10g.img', roms4, states=True)
for n, quiere in ((2, 0), (78, 1), (154, 1)):
    m, _ = arrancar(img4)
    comprobar(lanzar(m, f'P{n}') and m.fpga.get(144, 0) & 1 == quiere,
              f'mapper {n} con el bit de 4 pantallas: el juego se lanza {"con" if quiere else "sin"} save states')
# el overlay 4 no se puede leer al final del lanzamiento: el juego se lanza sin save states
m, _ = arrancar(img10d)
class SDmala(m.sd.__class__):
    veces = 0
    def _datos(self, b):
        d = super()._datos(b)
        if bytes(d[3:7]) == b'N8OV' and d[7] == 4:
            SDmala.veces += 1
            d[3] = 0
        return d
m.sd.__class__ = SDmala
ok = lanzar(m, 'M19')
comprobar(ok and SDmala.veces == 1 and not m.fpga.get(144, 0) & 1, 'sin el overlay 4 en el banco 8: el juego se lanza sin save states')

# ================================================================== 10f. fase 5b: las EEPROM del Bandai (16 con pila, 157 y 159)
# La memoria y el protocolo a medias van en los sectores 9-10 del bloque ($A5 en +$180: están). La partida del .srm se pasa a la
# EEPROM antes de preparar los save states: si no, el overlay de la EEPROM pisaría el 4, que se queda durante el juego.
def rom_eep(n, pila):
    r = bytearray(rom_sin_prgram(n))
    r[6] |= 2 if pila else 0
    return bytes(r)
EEPS = [(16, 1, 256), (157, 0, 256), (157, 1, 384), (159, 1, 128), (16, 0, 0)]
imgE = imagen('ss10f.img', {f'E{n}{p_}.NES': rom_eep(n, p_) for n, p_, _ in EEPS}, states=True)
for n, p_, tam in EEPS:
    rnd = random.Random(f'ss10f {n} {p_}')
    nom, sst_n = f'E{n}{p_}.NES', f'EDFC/STATES/E{n}{p_}.sst'
    m, _ = arrancar(imgE)
    ok = lanzar(m, f'E{n}{p_}')
    comprobar(ok and m.mapper == n and m.fpga.get(144) == 1 and m.prgram[0x11000:0x11005] == b'N8OV\x04',
              f'{nom}: lanzado con los save states y el overlay 4 en su sitio')
    if tam:
        comprobar(bytes(m.eeprom[:tam]) == b'\xFF' * tam, f'{nom}: la EEPROM recibió la partida nueva ({tam} bytes a $FF)')
    m.correr(3000)
    def lio():
        m.eeprom[:] = rnd.randbytes(384)
        for i in range(16):
            m.eep_prot[i] = rnd.randrange(256) & (0x1F if i & 7 == 1 else 0xFF) if i & 7 < 5 else 0
        for _ in range(30):
            a_, msk = rnd.choice(gen_ss_mapas.DIRS[n])
            m.mapper_escribir(a_, rnd.randrange(256) & (0xFF if msk is None else msk))
    todo = lambda: (bytes(m.eeprom), bytes(m.eep_prot), ss_mapas.comparables(n, m.mapa.exportar()))
    for ranura in (0, 1):
        m.prgram[0x10170] = ranura              # SS_REG+16
        lio()
        g = todo()
        fotogramas(m, 5)
        ram = m.ram[0x300:0x700]
        pulsar(m, 0x14)
        comprobar(todo() == g and m.ram[0x300:0x700] == ram, f'{nom}: guardar en la ranura {ranura + 1} no cambia la EEPROM ni la RAM')
        o = ranura * 48 * 512 + 0x1200
        sst = bloque_sd(m, sst_n)
        comprobar(sst[o:o + 0x180] == g[0] and sst[o + 0x180:o + 0x1C0] == b'\xA5' * 64 and sst[o + 0x1C0:o + 0x1D0] == g[1],
                  f'{nom}: la EEPROM y su protocolo en los sectores 9 y 10 de la ranura {ranura + 1}')
        lio()
        comprobar(todo()[0] != g[0] and todo()[1] != g[1], f'{nom}: antes de cargar, otra EEPROM')
        fotogramas(m, 5)
        pulsar(m, 0x18)
        comprobar(todo() == g and m.ram[0x300:0x700] == ram, f'{nom}: cargar la ranura {ranura + 1} repone la EEPROM, su protocolo y el mapper')
    # un estado de antes de la fase 5b: en esos sectores no hay EEPROM (basura): la del cartucho no se toca
    lba = int.from_bytes(m.prgram[0x10165:0x10169], 'little') + 48 + 9
    m.sd.img[lba * 512:(lba + 2) * 512] = rnd.randbytes(1024)
    lio()
    e = todo()[:2]
    fotogramas(m, 5)
    pulsar(m, 0x18)
    comprobar(todo()[:2] == e and ss_mapas.comparables(n, m.mapa.exportar()) == g[2],
              f'{nom}: un estado sin la EEPROM se carga y deja la del cartucho como está')

# ================================================================== 10h. fase 5c: el TQROM (119), con CHR-ROM y CHR-RAM a la vez; y los de la 6b
# La CHR-RAM (0x7C000 de la SRAM CHR, lo que el modo SS enseña en ese mapper) va al sitio de siempre del bloque (+$2000); la
# CHR-ROM no se toca. Un MMC3 con CHR-ROM (4) no guarda ni repone CHR.
def rom_chr(n):
    r = bytearray(rom_sin_prgram(n))
    r[5] = 8
    return bytes(r) + random.Random('chr').randbytes(65536)
imgT = imagen('ss10h.img', {f'T{n}.NES': rom_chr(n) for n in (4, 119, 74, 165)}, states=True)
imgT2 = imagen('ss10h2.img', {f'T{n}.NES': rom_chr(n) for n in (191, 192, 194, 195, 199)}, states=True)
for n in [x for x in (119, 4, 74, 165, 191, 192, 194, 195, 199) if x in EN_OS]:
    m, _ = arrancar(imgT if n < 191 else imgT2)
    comprobar(lanzar(m, f'T{n}') and m.mapper == n and m.fpga.get(144) == 1, f'T{n}.NES: lanzado con los save states')
    m.correr(3000)
    rnd = random.Random(f'ss10h {n}')
    rom_g = bytes(m.chr[:0x10000])
    m.chr[0x7C000:0x7E000] = ram_g = rnd.randbytes(8192)
    fotogramas(m, 5)
    pulsar(m, 0x14)
    chr_sd = bloque_sd(m, f'EDFC/STATES/T{n}.sst')[0x2000:0x4000]
    en_sd = chr_sd == ram_g or chr_sd == rom_g[:0x2000]
    comprobar(bytes(m.chr[0x7C000:0x7E000]) == ram_g and bytes(m.chr[:0x10000]) == rom_g and en_sd == (n != 4),
              f'T{n}.NES: guardar no cambia la CHR' + (' y la CHR-RAM está en la SD' if n != 4 else ''))
    m.chr[0x7C000:0x7E000] = otra = rnd.randbytes(8192)
    fotogramas(m, 5)
    pulsar(m, 0x18)
    comprobar(bytes(m.chr[0x7C000:0x7E000]) == (ram_g if n != 4 else otra) and bytes(m.chr[:0x10000]) == rom_g,
              f'T{n}.NES: cargar ' + ('repone la CHR-RAM y no toca la CHR-ROM' if n != 4 else 'no toca la CHR'))

# ================================================================== 10j. fase 6a: el 51 (CHR-RAM con una cabecera de CHR-ROM), el 137 y los números altos
def rom_cab(n, chr8=0, f6=0):
    r = bytearray(rom_sin_prgram(n))
    r[5], r[6] = chr8, r[6] | f6
    return bytes(r) + random.Random('chr').randbytes(8192 * chr8)
imgJ = imagen('ss10j.img', {'J51.NES': rom_cab(51, 1), 'J137.NES': rom_cab(137, 1, 8), 'J132.NES': rom_cab(132, 1, 8), 'J286.NES': rom_cab(286, 1),
                            'J542.NES': rom_cab(542), 'J285.NES': rom_cab(285)}, states=True)
def lanzado(n):
    m, _ = arrancar(imgJ)
    ok = lanzar(m, f'J{n}.NES'[:-4])
    return m, ok and m.mapper == n & 0xFF, m.fpga.get(144, 0) & 1
m, ok, ss_ = lanzado(51)
comprobar(ok and ss_ == (51 in EN_OS), 'J51.NES: lanzado ' + ('con' if 51 in EN_OS else 'sin') + ' los save states')
if 51 in EN_OS:
    m.correr(3000)
    rnd = random.Random('ss10j')
    m.chr[:0x2000] = ram_g = rnd.randbytes(8192)
    fotogramas(m, 5)
    pulsar(m, 0x14)
    comprobar(bloque_sd(m, 'EDFC/STATES/J51.sst')[0x2000:0x4000] == ram_g and bytes(m.chr[:0x2000]) == ram_g, 'J51.NES: su CHR-RAM se guarda aunque la cabecera diga CHR-ROM')
    m.chr[:0x2000] = rnd.randbytes(8192)
    fotogramas(m, 5)
    pulsar(m, 0x18)
    comprobar(bytes(m.chr[:0x2000]) == ram_g, 'J51.NES: y se repone')
m, ok, ss_ = lanzado(137)
comprobar(ok and ss_, 'J137.NES: con la marca de 4 pantallas (The Great Wall), los save states se admiten')
m, ok, ss_ = lanzado(132)
comprobar(ok and not ss_, 'J132.NES: con 4 pantallas de verdad, no')
m, ok, ss_ = lanzado(286)
comprobar(ok and ss_ and ss_reg(m)[9] == 29 and ss_reg(m)[10] == 1, 'J286.NES: su número interno (29) y el byte 8 de la cabecera, en SS_REG')
m.correr(3000)
fotogramas(m, 5)
pulsar(m, 0x14)
b_ = bloque_sd(m, 'EDFC/STATES/J286.sst')
comprobar(b_[5] == 29 and b_[6] == 1, 'J286.NES: y en la cabecera del estado')
for n in (285, 542):
    m, ok, ss_ = lanzado(n)
    comprobar(ok and not ss_, f'J{n}.NES: no está en la lista (el byte bajo es el del {n & 255}): sin save states')

# ================================================================== 10k. fase 6b: el 176 (32 KiB de PRG-RAM) y qué juegos del 176 y el 268 se admiten
def rom_k(n, cram, chr8=0, nes2=True):
    r = bytearray(rom_cab(n, chr8))
    r[11] = cram
    if not nes2:
        r[7] &= 0xF0
        r[8:12] = bytes(4)
    return bytes(r)
casosK = {'K8': (176, 1, rom_k(176, 7)), 'KROM': (176, 1, rom_k(176, 0, 1)), 'K128': (176, 0, rom_k(176, 11)), 'KINES': (176, 0, rom_k(176, 0, 0, False)),
          'B8': (268, 1, rom_k(268, 7)), 'BROM': (268, 1, rom_k(268, 0, 1)), 'B256': (268, 0, rom_k(268, 12))}
imgK = imagen('ss10k.img', {f'{k}.NES': r for k, (_, _, r) in casosK.items()}, states=True)
for k, (n, si, _) in casosK.items():
    m, _ = arrancar(imgK)
    ok = lanzar(m, k)
    comprobar(ok and m.mapper == n & 0xFF and m.fpga.get(144, 0) & 1 == si, f'{k}.NES: ' + ('con' if si else 'sin') + ' save states')
    if k not in ('K8', 'KROM'):                 # (con CHR-ROM también lleva CHR-RAM)
        continue
    m.correr(3000)
    comprobar(ss_reg(m)[17] == 2, f'{k}.NES: 2 ranuras (las grandes)')
    rnd = random.Random('ss10k')
    chr_, ram_ = slice(0x40000, 0x42000), slice(0x2000, 0x8000)
    for ranura in (0, 1):
        m.prgram[0x10170] = ranura
        m.chr[chr_] = c = rnd.randbytes(0x2000)
        m.prgram[ram_] = q = rnd.randbytes(0x6000)
        fotogramas(m, 5)
        pulsar(m, 0x14)
        o = ranura * 96 * 512
        sst = bloque_sd(m, f'EDFC/STATES/{k}.sst')
        comprobar(sst[o + 0x2000:o + 0x4000] == c and sst[o + 0x6000:o + 0xC000] == q, f'{k}.NES ({ranura + 1}): la CHR-RAM y los bancos 1-3 de la PRG-RAM, en la SD')
        comprobar(bytes(m.chr[chr_]) == c and bytes(m.prgram[ram_]) == q, f'{k}.NES ({ranura + 1}): guardar no los cambia')
        m.chr[chr_], m.prgram[ram_] = rnd.randbytes(0x2000), rnd.randbytes(0x6000)
        fotogramas(m, 5)
        pulsar(m, 0x18)
        comprobar(bytes(m.chr[chr_]) == c and bytes(m.prgram[ram_]) == q, f'{k}.NES ({ranura + 1}): y cargar los repone')

# ================================================================== 10m. juegos con 512 KiB de CHR-ROM: la fuente, prestada en sus primeros 8 KiB
# Ocupan el banco 127, el de la fuente del menú. El OS captura los primeros 8 KiB de su CHR, pone ahí la fuente con el bit 3 de $43F7 (la
# FPGA deja escribir la CHR-ROM y un RESET va al menú del OS) y los repone antes de volver. Con el MMC5 (Metal Slader Glory), ese sitio de
# la zona A deja de ser del banco alto de su PRG-RAM. En el 176 y el 268, por su banco de CHR-RAM, la zona que se ve es otra (0x40000 el 176).
FUENTE = (pathlib.Path(a.os).parent / 'fuente.glf').read_bytes()
def rom_512(n):
    r = bytearray(rom_cab(n, 64))
    if n == 5:                                  # (rom_sin_prgram le pone ya 8 KiB de CHR)
        del r[-0x82000:-0x80000]
    if n > 255 or n == 176:
        r[11] = 0
    return bytes(r)
def glifo(c):
    return FUENTE[(c - 0x20) * 8:(c - 0x20) * 8 + 8] + bytes(8)
TROZOS = 6                                      # (como en 10b: un proceso por mapper)
k_, n_ = (int(x) for x in os.environ.get('N8_TROZO', '0/1').split('/'))
for n in [x for x in (23, 45, 187, 268, 176, 5) if x in EN_OS][k_::n_]:
    nom = f'G{n}'
    m, _ = arrancar(imagen(f'ss10m{n}.img', {f'{nom}.NES': rom_512(n)}, states=True))
    ok = lanzar(m, nom)
    comprobar(ok and m.mapper == n & 0xFF and m.fpga.get(144, 0) & 1, f'{nom}.NES (512 KiB de CHR-ROM): lanzado con los save states')
    z = m._chr_dir(0)
    m.correr(3000)
    fotogramas(m, 5)
    todo = bytes(m.chr)
    comprobar(len(set(todo[0x7F000:])) > 100, f'{nom}.NES: el banco 127 es del juego')
    mal = []
    def prestada(m):
        """Con la CHR del juego cambiada (se mira la «A»), el bit 3 tiene que estar a 1: si no, un RESET dejaría el juego con la fuente."""
        if m.chr[z + 0x410:z + 0x420] != todo[z + 0x410:z + 0x420] and not m.ss_ctl & 8:
            mal.append(m.cpu.pc)
        return False
    def espera(m, texto):
        m.correr(4_000_000, solo_es(lambda m: prestada(m) or m.ss_os and m.ppu_mask & 8 and texto in m.pantalla() if m.ss_ctl & 8 else prestada(m)), nmi_cada=NMI_CADA)
        m.correr(200)
        p_ = m.pantalla()
        codigos = {c for c in m.nt[:0x3C0]}
        return (texto in p_ and m.ss_ctl == 8 and 0x20 in codigos and
                all(bytes(m.chr[z + c * 16:z + c * 16 + 16]) == glifo(c) for c in codigos))
    def vuelta(m):
        m.correr(4_000_000, solo_es(lambda m: prestada(m) or m.ppu_ctrl & 0x80 and m.cpu.pc >= 0xC000 and not m.ss_os), nmi_cada=NMI_CADA)
        m.correr(100)
        return bytes(m.chr) == todo and m.ss_ctl == 0 and not m.ss_os
    fotogramas(m, 3, 0x18)
    comprobar(espera(m, 'Nada en la ranura 1') and vuelta(m), f'{nom}.NES: cargar sin nada guardado: el mensaje se lee y la CHR vuelve')
    fotogramas(m, 3)
    if n == 5:
        m.prgram[:0x2000] = partida = random.Random('ss10m').randbytes(0x2000)
    fotogramas(m, 3, 0x14)
    comprobar(espera(m, 'Guardado en la ranura 1') and vuelta(m), f'{nom}.NES: guardar: el mensaje se lee y la CHR vuelve')
    g = m.ram[0x12]
    fotogramas(m, 9)
    fotogramas(m, 3, 0x28)
    comprobar(espera(m, 'Volver al menú del OS') and 'Ranura 1: ocupada' in m.pantalla() and '◀▶' in m.pantalla() and 'la ranura ◀1▶' in m.pantalla(), f'{nom}.NES: el menú se lee, con sus acentos y flechas')
    tecla_menu(m, 0x01)                         # la ranura 2, y guardar
    m.pad = 0x80
    m.correr(3000)
    m.pad = 0
    comprobar(espera(m, 'Guardado en la ranura 2') and vuelta(m), f'{nom}.NES: guardar desde el menú: el mensaje se lee y la CHR vuelve')
    fotogramas(m, 3)
    fotogramas(m, 3, 0x28)
    ok = espera(m, 'Volver al menú del OS')
    m.pad = 0x40                                # B mantenida: mientras espera a que se suelte, la CHR sigue prestada
    m.correr(4000, solo_es(prestada))
    ok = ok and m.ss_os and m.ss_ctl == 8 and m.chr[z + 0x410:z + 0x420] != todo[z + 0x410:z + 0x420]
    m.pad = 0
    comprobar(ok and vuelta(m), f'{nom}.NES: volver al juego: la CHR vuelve')
    # un estado con otra CHR en su sitio (de otra versión de la ROM): se repone siempre la del juego lanzado
    lba = int.from_bytes(ss_reg(m)[5:9], 'little')
    m.sd.img[lba * 512 + 0x2000:lba * 512 + 0x4000] = bytes(0x2000)
    m.prgram[0x10170] = 0
    if n == 5:
        m.prgram[:0x2000] = bytes(0x2000)
    fotogramas(m, 9)
    fotogramas(m, 3, 0x18)
    comprobar(espera(m, 'Cargada la ranura 1') and vuelta(m) and m.ram[0x12] == g, f'{nom}.NES: cargar: el estado vuelve, y la CHR es la del juego ({m.ram[0x12]:02X} {g:02X})')
    if n == 5:
        comprobar(bytes(m.prgram[:0x2000]) == partida, f'{nom}.NES: cargar: y los 8 KiB de su PRG-RAM')
    comprobar(not mal and m.chr_perdidas == 0, f'{nom}.NES: con la fuente puesta, siempre el bit 3 ({[hex(x) for x in mal[:3]]}, {m.chr_perdidas})')
    # al menú del OS con la fuente puesta: al volver a lanzarlo, la CHR se carga entera
    fotogramas(m, 3)
    fotogramas(m, 3, 0x28)
    espera(m, 'Volver al menú del OS')
    for _ in range(3):
        tecla_menu(m, 0x04)
    m.pad = 0x80
    m.correr(6000)
    m.pad = 0
    m.correr(3_000_000, nmi_cada=9000)
    comprobar(m.mapper == 0xFF and nom in m.pantalla(), f'{nom}.NES: volver al menú del OS')
    comprobar(lanzar(m, nom) and m.mapper == n & 0xFF and bytes(m.chr) == rom_512(n)[-0x80000:], f'{nom}.NES: lanzado otra vez, su CHR entera')

# ================================================================== 10l. los que esperan su prueba en consola: se lanzan, sin save states
ESPERA = sorted(set(ss_mapas.ADMITIDOS) - EN_OS - ss_mapas.SOLO_GRANDES)
for k in range(0, len(ESPERA), 8):
    imgL = imagen(f'ss10l{k}.img', {f'M{n}.NES': rom_sin_prgram(n) for n in ESPERA[k:k + 8]}, states=True)
    for n in ESPERA[k:k + 8]:
        m, _ = arrancar(imgL)
        ok = lanzar(m, f'M{n}')
        comprobar(ok and m.mapper == n & 0xFF and not m.fpga.get(144, 0) & 1, f'M{n}.NES: lanzado sin save states')
        m.correr(3000)
        fotogramas(m, 5)
        fotogramas(m, 3, 0x14)                  # (Abajo+Start es del juego: no se guarda nada)
        comprobar(bloque_sd(m, f'EDFC/STATES/M{n}.sst') is None, f'M{n}.NES: sin archivo de estados')

# ================================================================== 10i. fases 5d y 5e: 77, 30, 13, 28 y 96 (más CHR-RAM y las cuatro nametables)
# 77: CHR-ROM y 6 KiB de CHR-RAM en 0x7C800. 30: 32 KiB de CHR-RAM, los bancos 1-3 en los sectores 48-95 (ranuras de 96, por los
# bancos 1-3 de la PRG-RAM, que el 30 no tiene). Las nametables 2 y 3 van en los sectores 32-35, el sitio de la PRG-RAM.
# 28 y 96: 32 KiB, como el 30. 13: 16 KiB, con los otros 8 en los sectores 32-47 (ranuras normales).
def con_flags(r, f6):
    r = bytearray(r)
    r[6] = r[6] & 0xF0 | f6
    return bytes(r)
casos = {'S77': (77, con_flags(rom_chr(77), 8)), 'Q30': (30, con_flags(rom_sin_prgram(30), 9)),
         'U30': (30, con_flags(rom_sin_prgram(30), 8)), 'V30': (30, con_flags(rom_sin_prgram(30), 1)),
         'B30': (30, con_flags(rom_sin_prgram(30), 2)), 'C13': (13, rom_sin_prgram(13)), 'A28': (28, rom_sin_prgram(28)),
         'O96': (96, rom_sin_prgram(96))}
casos = {k: v for k, v in casos.items() if v[0] in EN_OS}
GRANDES = (30, 28, 96)
imgD = imagen('ss10i.img', {f'{k}.NES': r for k, (n, r) in casos.items()}, states=True)
for k, (n, r_) in casos.items():
    m, _ = arrancar(imgD)
    comprobar(lanzar(m, k) and m.mapper == n and m.fpga.get(144) == 1, f'{k}.NES: lanzado con los save states')
    comprobar(ss_reg(m)[17] == (2 if n in GRANDES else 4), f'{k}.NES: ranuras: {ss_reg(m)[17]}')
    m.correr(3000)
    rnd = random.Random('ss10i ' + k)
    zona = slice(0x7C000, 0x7E000) if n == 77 else slice(0, 0x4000 if n == 13 else 0x8000)
    nts = 0x1000 if k in ('S77', 'Q30') else 0x800
    def poner():
        m.chr[zona] = rnd.randbytes(zona.stop - zona.start)
        m.nt[:nts] = rnd.randbytes(nts)
        for i in range(4 if n == 28 else 1):
            if n == 28:
                m.mapper_escribir(0x5000, rnd.choice((0, 1, 0x80, 0x81)))
            m.mapper_escribir(0xC000, rnd.randrange(256))
        if n == 96:                             # (la PPU entra en una de las cuatro nametables y sale)
            for x in (0, 0x2000 | rnd.randrange(4) << 8, 0):
                m.mapa.ppu_bus(x)
    def ver():
        return bytes(m.chr[zona]), bytes(m.nt[:nts]), m.mapa.exportar()
    rom_g = bytes(m.chr[:0x10000])
    ests = {}
    for ran in (0, 1):
        m.prgram[0x10170] = ran                 # SS_REG+16
        poner()
        ests[ran] = g = ver()
        fotogramas(m, 5)
        pulsar(m, 0x14)
        comprobar(ver() == g, f'{k}.NES: guardar en la ranura {ran + 1} no cambia la CHR, las nametables ni el mapper')
        o = ran * (96 if n in GRANDES else 48) * 512
        s_ = bloque_sd(m, f'EDFC/STATES/{k}.sst')[o:]
        comprobar(s_[:4] == b'N8ST' and s_[0x2000:0x4000] == g[0][:0x2000] and (n not in GRANDES or s_[0x6000:0xC000] == g[0][0x2000:])
                  and (n != 13 or s_[0x4000:0x6000] == g[0][0x2000:])
                  and s_[0xA00:0x1200] == g[1][:0x800] and (nts == 0x800 or s_[0x4000:0x4800] == g[1][0x800:]),
                  f'{k}.NES: la CHR-RAM y las nametables, en la ranura {ran + 1} de la SD')
    for ran in (0, 1, 0):
        m.prgram[0x10170] = ran
        poner()
        m.prgram[0x2000:0x8000] = rnd.randbytes(0x6000)
        fotogramas(m, 5)
        pulsar(m, 0x18)
        comprobar(ver() == ests[ran], f'{k}.NES: cargar la ranura {ran + 1} repone la CHR-RAM, las nametables y el mapper')
    if n == 77:
        comprobar(bytes(m.chr[:0x10000]) == rom_g, f'{k}.NES: la CHR-ROM, sin tocar')
    poner()                                     # el menú y vuelta al juego: nada cambia (y no se escriben los bancos 1-3)
    g = ver()
    m.prgram[0x2000:0x8000] = rnd.randbytes(0x6000)
    fotogramas(m, 5)
    fotogramas(m, 3, 0x28)
    p_ = pantalla_ss(m)
    tecla_menu(m, 0x40)
    acabar(m)
    comprobar('ranura' in p_ and ver() == g, f'{k}.NES: abrir el menú y volver al juego no cambia nada')
    if n == 13:                                 # sin archivo: en la PRG-RAM (zona B), como los demás de ranura normal
        m.prgram[0x10164] = 0
        fotogramas(m, 5)
        pulsar(m, 0x14)
        poner()
        fotogramas(m, 5)
        pulsar(m, 0x18)
        comprobar(ver() == g, f'{k}.NES: sin archivo, guarda y carga en la PRG-RAM')
    if n in GRANDES:
        m.prgram[0x10164] = 0                   # sin archivo: error y todo igual
        for c_ in (0x14, 0x18):
            fotogramas(m, 5)
            fotogramas(m, 3, c_)
            p_ = pantalla_ss(m)
            acabar(m)
            comprobar('Error de la SD' in p_ and ver() == g, f'{k}.NES: sin archivo, «Error de la SD» y el juego sigue igual')
        m.prgram[0x10164] = 1
        m.prgram[0x10170] = 0
        lba30 = int.from_bytes(m.prgram[0x10165:0x10169], 'little') + 80
        class SDrota30(m.sd.__class__):
            def _datos(self, b):
                return [0xFF, 0x08] if b == lba30 else super()._datos(b)
        m.sd.__class__ = SDrota30
        fotogramas(m, 5)
        fotogramas(m, 3, 0x18)
        p_ = pantalla_ss(m)
        acabar(m)
        comprobar('Error de la SD' in p_ and ver() == g, f'{k}.NES: un sector ilegible en los bancos 1-3: error y la CHR-RAM como estaba')

# ================================================================== 10g. fase 4b: un disco FDS
# un disco FDS (fds_ovl.s encadena el overlay de los save states)
import zlib                          # noqa: E402
sys.path.insert(0, str(RAIZ / 'tools/fds'))
import fds as fdsmod                 # noqa: E402
def con_crc(datos, objetivo):
    """datos con sus 4 primeros bytes cambiados para que el CRC32 sea el objetivo (lineal: eliminación de Gauss)."""
    d = bytearray(datos)
    d[:4] = bytes(4)
    base, filas = zlib.crc32(d), {}
    for b in range(32):
        e = bytearray(d)
        e[b // 8] ^= 1 << b % 8
        v, k = zlib.crc32(e) ^ base, 1 << b
        while v:
            h = v.bit_length()
            if h not in filas:
                filas[h] = (v, k)
                break
            v, k = v ^ filas[h][0], k ^ filas[h][1]
    x, meta = 0, base ^ objetivo
    for h in sorted(filas, reverse=True):
        if meta.bit_length() == h:
            meta, x = meta ^ filas[h][0], x ^ filas[h][1]
    d[:4] = x.to_bytes(4, 'little')
    assert zlib.crc32(d) == objetivo
    return bytes(d)
b1 = bytes([1]) + fdsmod.FIRMA + b'\x01SSP ' + bytes([1, 0, 0, 0, 0, 0x0F]) + bytes([0xFF] * 5)
b1 += bytes(56 - len(b1))
cara = b1 + bytes([2, 1, 3, 0, 0]) + b'PROGRAMA' + bytes([0x00, 0x60, 0x00, 0x04, 0, 4]) + bytes(1024)
cara += bytes(fdsmod.CARA - len(cara))
bios_crc = [c for c, b in fdsmod.BIOS.items() if b[1] == 'si'][0]
bios_f = con_crc(bytes((i * 101 + 3) & 0xFF for i in range(8192)), bios_crc)      # datos propios, no la BIOS
mr = bytearray(maprout)
mr[254] = 254
(t / 'edfc/MAPROUT.BIN').write_bytes(mr)
img10f = imagen('ss10f.img', {'DISCO.fds': cara, 'EDFC/DISKSYS.ROM': bios_f, 'EDFC/MAPS/254.RBF': rbf100}, states=True)
(t / 'edfc/MAPROUT.BIN').write_bytes(maprout)
for ss in (1, 0):
    m, _ = arrancar(img10f, ss)
    ok = lanzar(m, 'DISCO')
    if not ok:
        ok = m.correr(40_000_000, solo_es(lambda m: m.mapper != 0xFF), nmi_cada=9000) == 'parada'
    comprobar(ok and m.mapper == 254 and m.fpga.get(144, 0) & 1 == ss and m.prgram[0x10180:0x10184] == b'N8FD',
              f'disco FDS con «Save states» en {"Sí" if ss else "No"}: se lanza con su marca N8FD (reg 144 = {m.fpga.get(144)})')
    if ss:
        comprobar(ss_reg(m)[:5] == b'N8SS\x01' and ss_reg(m)[9] == 254 and ss_reg(m)[17] == 2
                  and leer_archivo(m, 'EDFC/STATES/DISCO.sst') is not None,
                  f'disco FDS: EDFC/STATES/DISCO.sst con 2 ranuras ({ss_reg(m).hex()})')

# ================================================================== 11. mensajes, ranuras y el menú dentro del juego
img11 = imagen('ss11.img', {'JUEGO.NES': rom_juego(0)}, states=True)
m, _ = arrancar(img11)
lanzar(m, 'JUEGO')
m.correr(3000)
fotogramas(m, 5)
fotogramas(m, 3, 0x14)
p_ = pantalla_ss(m)
comprobar('Guardado en la ranura 1' in p_, 'guardar: el mensaje «Guardado en la ranura 1» (español)')
acabar(m)
comprobar(m.nt[0] == 0x33 and m.chr[0] == 0x22 and m.pal[1] == 0x16 and m.ss_ctl == 0,
          'tras el mensaje: nametables, CHR-RAM y paleta del juego otra vez, sin la vista de la fuente')
# el menú: Arriba+Select
c = m.ram[0x12]
fotogramas(m, 3, 0x28)
p_ = pantalla_ss(m)
comprobar('SAVE STATES' in p_ and 'Guardar en la ranura ◀1▶' in p_ and 'Cargar la ranura ◀1▶' in p_ and 'Volver al juego' in p_
          and 'Volver al menú del OS' in p_, 'menú: título y las cuatro opciones')
comprobar(list(m.pal[0:12:4]) == [0x0F, 0x0F, 0x0F] and m.pal[1] == 0x30 and m.pal[5] == 0x16 and m.pal[9] == 0x28,
          f'menú: los colores del tema del OS (clásico: fondo, texto, fila elegida, línea de información) ({bytes(m.pal[:12]).hex()})')
comprobar('Ranura 1: ocupada' in p_ and 'Ranura 2: vacía' in p_ and 'Ranura 4: vacía' in p_, 'menú: el estado de las ranuras')
tecla_menu(m, 0x01); tecla_menu(m, 0x01)         # derecha dos veces: la ranura 3
p_ = m.pantalla()
comprobar('Guardar en la ranura ◀3▶' in p_ and 'Cargar la ranura ◀3▶' in p_, 'menú: ▶ cambia la ranura (3), entre flechas')
comprobar(any(l.lstrip().startswith('▶ Guardar') or '▶ Guardar' in l for l in p_.split('\n')), 'menú: el cursor en «Guardar»')
m.pad = 0x80                                       # A: guardar en la 3
m.correr(3000)
m.pad = 0
p_ = pantalla_ss(m, lambda m: 'Guardado en la ranura 3' in m.pantalla(), 200)
comprobar('Guardado en la ranura 3' in p_, 'menú: guardar en la ranura 3 y su mensaje')
acabar(m)
sst = bloque_sd(m)
comprobar(sst[2 * 48 * 512:2 * 48 * 512 + 4] == b'N8ST' and sst[48 * 512:48 * 512 + 4] != b'N8ST',
          'la ranura 3 del .sst (sectores 96-143) tiene el bloque; la 2, no')
comprobar(ss_reg(m)[16] == 2, 'la ranura actual pasa a ser la 3 (SS_REG +16)')
g3 = m.ram[0x12]
fotogramas(m, 20)
m.prgram[0] = 0x66
pulsar(m, 0x18)                                    # Arriba+Start: carga la ranura actual (3)
comprobar(m.ram[0x12] == g3 and m.prgram[0] == 0x11, f'cargar con las teclas: la ranura actual (3) ({m.ram[0x12]:02X} {g3:02X})')
# el menú: cargar una ranura vacía (la 2): el juego sigue como estaba (el contador: +1 del primer fotograma y +1 del NMI de vuelta)
c = m.ram[0x12]
fotogramas(m, 3, 0x28)
pantalla_ss(m)
tecla_menu(m, 0x02)                                # izquierda: la 2
tecla_menu(m, 0x04)                                # abajo: «Cargar»
m.pad = 0x80
m.correr(3000)
m.pad = 0
p_ = pantalla_ss(m, lambda m: 'Nada en la ranura 2' in m.pantalla(), 200)
comprobar('Nada en la ranura 2' in p_, 'menú: cargar la ranura 2 (vacía): «Nada en la ranura 2»')
acabar(m)
comprobar(m.ram[0x12] in ((c + 2) & 0xFF, (c + 3) & 0xFF) and m.nt[0] == 0x33, f'... y el juego sigue como estaba ({m.ram[0x12]:02X} {c:02X})')
# con una sola ranura (sin archivo, o con clústeres grandes) no hay nada que cambiar: el número sin flechas
fotogramas(m, 2)
n17, n16 = m.prgram[0x10171], m.prgram[0x10170]
m.prgram[0x10171], m.prgram[0x10170] = 1, 0
fotogramas(m, 3, 0x28)
p_ = pantalla_ss(m)
comprobar('Guardar en la ranura 1' in p_ and 'Cargar la ranura 1' in p_ and '1▶' not in p_, 'menú: con una sola ranura, sin flechas')
tecla_menu(m, 0x40)
acabar(m)
m.prgram[0x10171], m.prgram[0x10170] = n17, n16
# volver al juego (B). (Antes, dos fotogramas sin nada: el motor no repite si no ve soltar la combinación)
fotogramas(m, 2)
c = m.ram[0x12]
fotogramas(m, 3, 0x28)
pantalla_ss(m)
tecla_menu(m, 0x40)
acabar(m)
comprobar(not m.ss_os and m.ram[0x12] in ((c + 2) & 0xFF, (c + 3) & 0xFF) and m.nt[0] == 0x33 and m.chr[0] == 0x22,   # (espía: +1)
          f'menú: B vuelve al juego tal cual ({m.ss_os} {m.ram[0x12]:02X} {c:02X} {m.nt[0]:02X} {m.chr[0]:02X} pc {m.cpu.pc:04X})')
# un .sst de la versión 1 en la ranura 1: se ve vacía
img_ = bytearray(m.sd.img)
lba = int.from_bytes(ss_reg(m)[5:9], 'little')
img_[lba * 512 + 4] = 1
m.sd.img[:] = img_
fotogramas(m, 2)
fotogramas(m, 3, 0x28)
p_ = pantalla_ss(m)
comprobar('Ranura 1: vacía' in p_ and 'Ranura 3: ocupada' in p_, 'menú: un bloque de la versión 1 se ve como vacío')
# volver al menú del OS
for _ in range(3):
    tecla_menu(m, 0x04)                            # abajo, abajo, abajo: «Volver al menú del OS»
m.pad = 0x80
m.correr(6000)
m.pad = 0
comprobar(m.al_os == 1 and m.mapper == 0xFF, f'({m.al_os} {m.mapper} {m.ss_os} pc {m.cpu.pc:04X}) menú: «Volver al menú del OS» pone la FPGA en el modo OS')
m.correr(3_000_000, nmi_cada=9000)
comprobar('JUEGO' in m.pantalla() and m.mapper == 0xFF, 'y el OS vuelve a su lista (entra por su RESET, como una VUELTA)')

# ================================================================== 11a. sin los mensajes de guardar y cargar (N8OP +25 y +26)
def con_mensajes(v, suma=None, archivo=True):
    m = Maquina(bios, SD(pathlib.Path(img11).read_bytes(), sdhc=True))
    m.arrancar_bios()
    n8op(m)
    m.prgram[0x10139:0x1013B] = bytes([v, (v + 0xA5) & 0xFF if suma is None else suma])
    m.correr(2_500_000, nmi_cada=9000)
    lanzar(m, 'JUEGO')
    m.correr(3000)
    fotogramas(m, 5)
    return m
def con_testigo(m, hacer):
    """Hace `hacer()` y dice si el modo SS ha llegado a encender la pantalla (un mensaje o el menú)."""
    visto = []
    vuelta = lambda m: m.ppu_ctrl & 0x80 and m.cpu.pc >= 0xC000 and not m.ss_os
    hacer()
    m.correr(4_000_000, solo_es(lambda m: (m.ss_os and m.ss_ctl & 1 and not visto.append(1)) or vuelta(m)), nmi_cada=NMI_CADA)
    return bool(visto), m.pantalla() if visto else ''
for v_, suma_, sale in ((0, None, True), (1, 0, True), (2, None, True), (1, None, False)):
    m = con_mensajes(v_, suma_)
    que = f'N8OP +25 = {v_}' + (' con la suma mal' if suma_ is not None else '')
    g_ = m.ram[0x12]
    visto_, _ = con_testigo(m, lambda: fotogramas(m, 3, 0x14))
    acabar(m)
    sst = bloque_sd(m)
    comprobar(visto_ == sale and sst[:4] == b'N8ST' and m.nt[0] == 0x33 and m.chr[0] == 0x22 and m.pal[1] == 0x16 and m.ss_ctl == 0,
              f'{que}: guardar {"con" if sale else "sin"} mensaje, el bloque en la SD y el juego como estaba')
    g_ = sst[0x200 + 0x12]                                    # (la RAM $12 del bloque)
    fotogramas(m, 20)
    m.prgram[0] = 0x66
    visto_, _ = con_testigo(m, lambda: fotogramas(m, 3, 0x18))
    acabar(m)
    comprobar(visto_ == sale and m.prgram[0] == 0x11 and (m.ram[0x12] - g_) & 0xFF < 4 and m.nt[0] == 0x33 and m.ss_ctl == 0,
              f'{que}: cargar {"con" if sale else "sin"} mensaje, y el estado vuelve ({m.ram[0x12]:02X} {g_:02X})')
# (m: sin mensajes) el menú sigue saliendo; guardar desde él, tampoco dice nada; los avisos, sí
fotogramas(m, 2)
fotogramas(m, 3, 0x28)
comprobar('SAVE STATES' in pantalla_ss(m), 'sin mensajes: el menú dentro del juego sale igual')
tecla_menu(m, 0x01)
m.pad = 0x80
m.correr(3000)
m.pad = 0
txt_ = []
m.correr(4_000_000, solo_es(lambda m: (m.ppu_ctrl & 0x80 and m.cpu.pc >= 0xC000 and not m.ss_os) or ('Guardado' in m.pantalla() and not txt_.append(1))),
         nmi_cada=NMI_CADA)
acabar(m)
comprobar(not txt_ and bloque_sd(m)[48 * 512:48 * 512 + 4] == b'N8ST' and m.nt[0] == 0x33 and m.chr[0] == 0x22,
          'sin mensajes: guardar en la ranura 2 desde el menú, sin mensaje, y el juego como estaba')
fotogramas(m, 2)
fotogramas(m, 3, 0x28)
pantalla_ss(m)
tecla_menu(m, 0x01)
tecla_menu(m, 0x04)
m.pad = 0x80
m.correr(3000)
m.pad = 0
p_ = pantalla_ss(m, lambda m: 'Nada en la ranura 3' in m.pantalla(), 200)
comprobar('Nada en la ranura 3' in p_, 'sin mensajes: cargar una ranura vacía sí lo dice')
acabar(m)

# ================================================================== 11b. el menú dentro del juego en los siete idiomas (LANG.BIN)
sys.path.insert(0, str(RAIZ / 'os/herramientas'))
import ss_textos as sst  # noqa: E402
IDIS = ('en', 'es', 'pt', 'de', 'fr', 'pl', 'ru')
def en_idioma(img, n, estropea=None, juego='JUEGO'):
    """El juego lanzado con el idioma n en el menú (N8OP +23 y +24). estropea(m): antes de lanzarlo."""
    m = Maquina(bios, SD(pathlib.Path(img).read_bytes(), sdhc=True))
    m.arrancar_bios()
    n8op(m)
    m.prgram[0x10137:0x10139] = bytes([n, (n + m.prgram[0x10127]) & 0xFF])
    m.correr(4_000_000, nmi_cada=9000)
    if estropea:
        estropea(m)
    lanzar(m, juego)
    fotogramas(m, 20)
    return m
def menu_en(m, i):
    """¿El menú dentro del juego tiene los textos del idioma i?"""
    tt = {k[0]: k[1 + i] for k in sst.TEXTOS}
    fotogramas(m, 3, 0x28)                            # Arriba+Select, la de fábrica
    p = pantalla_ss(m)
    esp = ['SAVE STATES', tt['GUARDAR'] + '◀1▶', tt['CARGAR'] + '◀1▶', tt['JUEGO'], tt['MENU_OS'], tt['RANURA'] + '1' + tt['VACIA'], tt['AYUDA']]
    return all(e in p for e in esp), p
img_idi = imagen('idiomas_ss.img', {'JUEGO.NES': rom_juego()})
for i_, idi_ in enumerate(IDIS):
    m = en_idioma(img_idi, i_)
    ok_, p_ = menu_en(m, i_)
    comprobar(ok_, f'({idi_}) el menú dentro del juego en su idioma' + ('' if ok_ else '\n' + p_))
LG_SS = int(re.search(r'LG_SS\s*=\s*(\d+)', (pathlib.Path(a.os).parent / 'textos_ids.inc').read_text()).group(1))
def sin_textos(m):
    lang_ = (t / 'edfc/LANG.BIN').read_bytes()
    k_ = bytes(m.sd.img).find(lang_[:512])
    m.sd.img[k_ + LG_SS * 512:k_ + (LG_SS + 7) * 512] = bytes(7 * 512)
m = en_idioma(img_idi, 5, sin_textos)
ok_, p_ = menu_en(m, 0)
comprobar(ok_, 'LANG.BIN con los sectores de los textos a cero: el menú dentro del juego, en inglés' + ('' if ok_ else '\n' + p_))

# con 512 KiB de CHR-ROM la fuente va prestada en la CHR del juego: los glifos altos de cada idioma, de LANG.BIN
r512 = bytearray(rom_cab(23, 64))
img_i5 = imagen('idiomas_512.img', {'G23.NES': bytes(r512)}, states=True)
for i_ in (0, 1, 5, 6):
    m = en_idioma(img_i5, i_, juego='G23')
    ok_, p_ = menu_en(m, i_)
    comprobar(ok_ and m.ss_ctl == 8, f'({IDIS[i_]}) con 512 KiB de CHR-ROM, el menú dentro del juego en su idioma' + ('' if ok_ else '\n' + p_))

# ================================================================== 12. las combinaciones de Opciones (N8OP +19..+22)
def n8op_teclas(m, g, c, me, suma=None):
    m.prgram[0x10120 + 19:0x10120 + 23] = bytes([g, c, me, (g + c + me + 0xA5) & 0xFF if suma is None else suma])
m = Maquina(bios, SD(pathlib.Path(img11).read_bytes(), sdhc=True))
m.arrancar_bios(); n8op(m); n8op_teclas(m, 8, 2, 7)
m.correr(2_500_000, nmi_cada=9000)
lanzar(m, 'JUEGO')
comprobar(m.ss_combos == [0x60, 0x12, 0x21], f'N8OP +19..+22: Select+B, Izquierda+Start y Derecha+Select al motor ({m.ss_combos})')
m.correr(3000)
fotogramas(m, 5)
e = m.entradas
pulsar(m, 0x14)
comprobar(m.entradas == e, 'con otras teclas, Abajo+Start ya no guarda')
pulsar(m, 0x60)
comprobar(m.entradas == e + 1, 'Select+B guarda')
m = Maquina(bios, SD(pathlib.Path(img11).read_bytes(), sdhc=True))
m.arrancar_bios(); n8op(m); n8op_teclas(m, 1, 1, 5)          # dos iguales: de fábrica
m.correr(2_500_000, nmi_cada=9000)
lanzar(m, 'JUEGO')
comprobar(m.ss_combos == [0x14, 0x18, 0x28], f'N8OP con dos teclas iguales: las de fábrica ({m.ss_combos})')
# issue #32: guardar y cargar desactivadas (índice 9 = $FF, que no se puede pulsar); el menú sigue
m = Maquina(bios, SD(pathlib.Path(img11).read_bytes(), sdhc=True))
m.arrancar_bios(); n8op(m); n8op_teclas(m, 9, 9, 5)
m.correr(2_500_000, nmi_cada=9000)
lanzar(m, 'JUEGO')
comprobar(m.ss_combos == [0xFF, 0xFF, 0x28], f'N8OP con guardar y cargar desactivadas: $FF, $FF y Arriba+Select al motor ({m.ss_combos})')
m.correr(3000)
fotogramas(m, 5)
e = m.entradas
pulsar(m, 0x14)
pulsar(m, 0x18)
comprobar(m.entradas == e, 'teclas rápidas desactivadas: Abajo+Start y Arriba+Start no hacen nada')
fotogramas(m, 3, 0x28)
comprobar('SAVE STATES' in pantalla_ss(m), 'teclas rápidas desactivadas: Arriba+Select abre el menú')
m = Maquina(bios, SD(pathlib.Path(img11).read_bytes(), sdhc=True))
m.arrancar_bios(); n8op(m); n8op_teclas(m, 0, 1, 9)          # el menú desactivado no vale: de fábrica
m.correr(2_500_000, nmi_cada=9000)
lanzar(m, 'JUEGO')
comprobar(m.ss_combos == [0x14, 0x18, 0x28], f'N8OP con el menú desactivado: las de fábrica ({m.ss_combos})')

# ================================================================== 7b. fase 3: paleta y OAM sin leer la PPU, soltar botones
m, _ = arrancar(img7)
lanzar(m, 'JUEGO')
m.correr(3000)
fotogramas(m, 5)
comprobar(m.m4k[0xE1] == 0x16 and m.m4k[0xE0 + 5] == 0xFF,
          f'la copia de la paleta: $3F01 = $16 (lo que escribió el juego) y $FF lo no escrito ({m.m4k[0xE1]:02X} {m.m4k[0xE5]:02X})')
m.pal[1] = 0x30                                # una PPU que devuelve otro color (revisión E, clónicas: issue #32)
m.ram[0x200:0x300] = bytes((i * 3) & 0xFF for i in range(256))
m.oam_pag = 2                                  # la última DMA de la OAM fue de la página 2 ($4014)
m.oam[:] = bytes(256)
pulsar(m, 0x14)
b = bloque_sd(m, 'EDFC/STATES/JUEGO.sst')
comprobar(b[32 + 1] == 0x16, f'guardar: la paleta de la copia de la FPGA, no la leída de la PPU (${b[33]:02X})')
comprobar(b[256:512] == bytes((i * 3) & 0xFF for i in range(256)),
          'guardar: la OAM de la página de la DMA (la RAM), no la de $2004 (PPU anteriores a la G)')
# los botones de la combinación siguen pulsados: antes de volver al juego se espera a soltarlos (hasta 120 fotogramas)
m.pad = 0x18
m.correr(400_000, lambda m: m.ss_os, nmi_cada=NMI_CADA)
comprobar(m.ss_os, 'cargar con Arriba+Start: modo SS')
n0 = len(m.latches)
m.correr(4_000_000, lambda m: not m.ss_os, nmi_cada=NMI_CADA)
lecturas = len(m.latches) - n0
comprobar(not m.ss_os and lecturas >= 120 and m.pal[1] == 0x16,
          f'con Arriba+Start pulsado, lee el mando hasta 2 s antes de volver (Cobra Command abría su menú: issue #32) '
          f'({lecturas} lecturas) y vuelve con lo cargado')
m.pad = 0
fotogramas(m, 3)
m.pad = 0x18
m.correr(400_000, lambda m: m.ss_os, nmi_cada=NMI_CADA)
m.pad = 0
n0 = len(m.latches)
m.correr(4_000_000, lambda m: not m.ss_os, nmi_cada=NMI_CADA)
comprobar(not m.ss_os and len(m.latches) - n0 < 10, f'soltando, vuelve enseguida ({len(m.latches) - n0} lecturas)')

# ================================================================== 7c. un juego cuyo NMI exige la bandera de VBlank (issue #44)
# Mahou no Princess Minky Momo: su NMI echa un cerrojo, lee $2002 y, si la bandera no está, sale sin quitarlo: no vuelve a hacer nada.
# Aquí, igual: tras guardar, cargar y el menú, el juego sigue contando fotogramas.
def rom_vblank():
    r = bytearray(rom_juego())
    i = 16 + DIRS['nmi'] - 0xC000
    n = DIRS['irq'] - DIRS['nmi']
    j = i + n + 16                              # (detrás del rti de la IRQ)
    # nmi: pha / lda $20 / bne sal / inc $20 / lda $2002 / bpl sal / lda #0 / sta $20 / pla / jmp viejo     sal: pla / rti
    r[j:j + 21] = bytes([0x48, 0xA5, 0x20, 0xD0, 0x0F, 0xE6, 0x20, 0xAD, 0x02, 0x20, 0x10, 0x08, 0xA9, 0x00, 0x85, 0x20, 0x68, 0x4C,
                         DIRS['nmi'] & 0xFF, DIRS['nmi'] >> 8, 0x68])
    r[j + 21] = 0x40
    d = j - 16 + 0xC000
    r[j + 22:j + 29] = bytes([0xA9, 0x00, 0x85, 0x20, 0x4C, 0x00, 0xC0])    # reset: el cerrojo a 0 y al de siempre
    r[16 + 0x3FFA:16 + 0x3FFE] = bytes([d & 0xFF, d >> 8, d + 22 & 0xFF, d + 22 >> 8])
    return bytes(r)
imgV = imagen('ss7c.img', {'JUEGOV.NES': rom_vblank()}, states=True)
m, _ = arrancar(imgV)
comprobar(lanzar(m, 'JUEGOV') and m.fpga.get(144) == 1, 'JUEGOV.NES: lanzado con los save states')
m.correr(3000)
def vivo(que):
    a_ = m.ram[0x12]
    fotogramas(m, 6)
    comprobar(m.ram[0x20] == 0 and (m.ram[0x12] - a_) & 0xFF >= 5, f'el NMI que exige la bandera de VBlank (issue #44): {que}')
vivo('antes de nada, el juego corre')
pulsar(m, 0x14)
vivo('tras guardar sigue corriendo')
pulsar(m, 0x18)
vivo('tras cargar sigue corriendo')
fotogramas(m, 3, 0x28)
pantalla_ss(m)
tecla_menu(m, 0x40)
acabar(m)
vivo('tras abrir el menú y volver sigue corriendo')

# ================================================================== 8b. una consola en la que el dato de $4016 no llega nunca
# a la FPGA (como la NES sin el bit 3 del reg 9): sin sondeo (v5), ningún gancho y las combinaciones no hacen nada; el juego
# corre igual.
Maquina.FPGA_VE_MANDO = False
m, _ = arrancar(img7)
lanzar(m, 'JUEGO')
m.correr(3000)
fotogramas(m, 5)
g0, c0 = m.ganchos, m.ram[0x12]
fotogramas(m, 10)
fotogramas(m, 3, 0x28)
fotogramas(m, 3)
comprobar(m.ganchos == g0 and not m.ss_os and (m.ram[0x12] - c0) & 0xFF == 16,
          f'sin el dato del mando: ningún gancho ni menú; el juego sigue ({m.ganchos - g0}, {(m.ram[0x12] - c0) & 0xFF})')
Maquina.FPGA_VE_MANDO = None                   # de aquí en adelante, como el hardware

# ================================================================== 9. N8 de NES: el dato de la APU no llega a la FPGA
Maquina.NES_APU_CIEGA = True
m, _ = arrancar(img7)
lanzar(m, 'JUEGO')
comprobar(ss_reg(m)[15] == 0 and m.fpga.get(144) == 1 and m.cpld[9] & 8,
          'NES (sin el dato de la APU): SS_REG +15 = 0, reg 144 = 1 y el bit 3 del reg 9 (motor v5)')
m.correr(3000)
fotogramas(m, 5)
g0, c0 = m.ganchos, m.ram[0x12]
fotogramas(m, 20)
comprobar(m.ganchos == g0 and (m.ram[0x12] - c0) & 0xFF == 20,
          f'NES: 20 fotogramas sin acción, ningún gancho y el NMI del juego 20 veces ({m.ganchos - g0}, {(m.ram[0x12] - c0) & 0xFF})')
fotogramas(m, 5, 0x18)
comprobar(m.entradas >= 1, f'NES: Arriba+Start (leído en las lecturas del juego) carga ({m.entradas})')
m.correr(4_000_000, solo_es(lambda m: m.ppu_ctrl & 0x80 and m.cpu.pc >= 0xC000 and not m.ss_os), nmi_cada=NMI_CADA)
fotogramas(m, 5)
m.m4k[0x1C0 + 0x15] = 0x77                     # lo que «vería» el espía en la NES: basura
apu_escrito = []
apu_4015 = []
orig = m.wr
def wr_vigilado(a_, v_):
    if 0x4000 <= a_ <= 0x4017 and a_ not in (0x4015, 0x4016) and m.ss_os:
        apu_escrito.append(a_)                 # ($4015 sí: se silencia al entrar y se reactivan los canales al salir; $4016 es el
                                               # mando: el OS lo lee esperando a que se suelten los botones)
    if a_ == 0x4015 and m.ss_os:
        apu_4015.append(v_)
    orig(a_, v_)
m.wr = wr_vigilado
m.cpu.wr = wr_vigilado
pulsar(m, 0x14)
c = m.ram[0x12]
fotogramas(m, 10)
pulsar(m, 0x18)
comprobar(apu_4015 == [0, 0x0F, 0, 0x0F], f'NES: $4015 = 0 al entrar (sin la nota colgada) y $0F al salir ({apu_4015})')
comprobar(m.ram[0x12] == c and not apu_escrito and bloque_sd(m)[11] == 0,
          f'NES: guardar y cargar sin escribir la APU (lo espiado no vale) ({m.ram[0x12]:02X} {c:02X} {apu_escrito[:4]} '
          f'{bloque_sd(m)[11]})')

# ================================================================== 9b. NES con el motor v5: el menú y guardar/cargar leyendo el
# mando en las lecturas del juego (bit 3 del reg 9 + modo 00 en $4016), sin gancho en los fotogramas sin acción.
m, _ = arrancar(img7)
lanzar(m, 'JUEGO')
m.correr(3000)
fotogramas(m, 5)
g0, c0 = m.ganchos, m.ram[0x12]
fotogramas(m, 4, 0x80)
fotogramas(m, 20)
comprobar(m.ganchos == g0 and (m.ram[0x12] - c0) & 0xFF == 24,
          f'NES v5: 24 fotogramas (con A pulsado en 4), ningún gancho y el NMI del juego 24 veces ({m.ganchos - g0})')
fotogramas(m, 3, 0x28)
comprobar('SAVE STATES' in pantalla_ss(m), 'NES v5: Arriba+Select abre el menú')
acabar(m)
tecla_menu(m, 0x40)                                # B: volver al juego
acabar(m)
fotogramas(m, 3)
v0, e0 = m.prgram[0], m.entradas
pulsar(m, 0x14)
m.prgram[0] = v0 ^ 0xFF
fotogramas(m, 5)
pulsar(m, 0x18)
comprobar(m.prgram[0] == v0 and m.entradas - e0 == 2 and not m.ss_os,
          f'NES v5: guardar y cargar (PRG-RAM {m.prgram[0]:02X} = {v0:02X}, {m.entradas - e0} entradas)')
Maquina.NES_APU_CIEGA = False

# ================================================================== 9. la opción en No: nada
m, _ = arrancar(img8, ss=0)
lanzar(m, 'UX')
comprobar(m.fpga.get(144) is None and not any(m.m4k), 'opción en No: ni gancho ni sondeo')

print()
if fallos:
    print(f'{len(fallos)} FALLOS')
    sys.exit(1)
print('todas las pruebas de los save states, bien')
