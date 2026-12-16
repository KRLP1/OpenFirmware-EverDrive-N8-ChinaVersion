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
import argparse, os, pathlib, shutil, subprocess, sys

RAIZ = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / 'tools/bios'))
from maquina import Maquina, SD   # noqa: E402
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
    return cab + bytes(prg)

# ------------------------------------------------------------------ la SD
maprout = bytearray([0xFF]) * 512
for mp in ss_mapas.ADMITIDOS:                  # (en la consola el FCG va al 103: aquí da igual, el RBF es de mentira)
    maprout[mp] = 100
(t / 'edfc/MAPROUT.BIN').write_bytes(maprout)
rbf100 = bytes((i * 7 + 1) & 0xFF for i in range(51200))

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
    r = m.correr(8_000_000, lambda m: m.mapper != 0xFF, nmi_cada=9000)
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
    m.correr(4_000_000, lambda m: m.ppu_ctrl & 0x80 and m.cpu.pc >= 0xC000 and not m.ss_os, nmi_cada=NMI_CADA)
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
    m.correr(4_000_000, lambda m: m.ss_os and condicion(m), nmi_cada=NMI_CADA)
    m.correr(mas)
    return m.pantalla()

def acabar(m):
    m.correr(4_000_000, lambda m: m.ppu_ctrl & 0x80 and m.cpu.pc >= 0xC000 and not m.ss_os, nmi_cada=NMI_CADA)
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
comprobar(m.fpga.get(144) == 1, 'reg 144 = 1: el gancho activo (sin el modo espía)')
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
comprobar(m.prgram[0x18000 | res] == 0xA9, 'el residente está en la zona de trabajo ($D580)')
comprobar(r[16] == 0 and r[17] == 4, f'SS_REG: ranura actual 1, el archivo tiene 4 ranuras ({r[16]}, {r[17]})')
comprobar(m.ss_combos == [0x14, 0x18, 0x28], f'las combinaciones de fábrica en el motor ({m.ss_combos})')
if a.volcar:
    v = pathlib.Path(a.volcar)
    v.mkdir(parents=True, exist_ok=True)
    (v / 'prgram.bin').write_bytes(bytes(m.prgram))
    (v / 'm4k.bin').write_bytes(bytes(m.m4k))

# ================================================================== 2. el juego corre con el gancho en cada NMI
m.correr(3000)
fotogramas(m, 10)
g0, k0, c0 = m.ganchos, m.sondeos_cortos, m.ram[0x12]
fotogramas(m, 20)
comprobar(m.ganchos - g0 == 20 and m.sondeos_cortos - k0 == 20 and (m.ram[0x12] - c0) & 0xFF == 20 and m.ram[0x11] == 0,
          f'20 fotogramas: 20 ganchos con el sondeo corto (4 lecturas: issue #34), el NMI del juego 20 veces, mando a 0 '
          f'({m.ganchos - g0}, {m.sondeos_cortos - k0}, {(m.ram[0x12] - c0) & 0xFF})')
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
m.correr(4_000_000, lambda m: m.ppu_ctrl & 0x80 and m.cpu.pc >= 0xC000 and not m.ss_os, nmi_cada=NMI_CADA)
g = m.ganchos
fotogramas(m, 5, 0x18)
comprobar(m.entradas - e == 1 and m.ganchos - g == 5, f'Arriba+Start mantenido 15 fotogramas: una sola carga ({m.entradas - e})')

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
FASE3 = [n for n in sorted(ss_mapas.ADMITIDOS) if n not in (0, 1, 2, 3, 4, 7, 155)]
def rom_sin_prgram(n):
    # el juego de prueba escribe $6000 y $6001 (PRG-RAM): con los mappers que tienen ahí sus registros (86, 87, 140, 184,
    # 37, 47, 115, 189) cambiaría el mapper en cada NMI. Aquí esas dos escrituras van a la RAM ($0700, $0701).
    r = bytearray(rom_juego(n))
    for x in (b'\x8D\x00\x60', b'\x8D\x01\x60'):
        i = r.find(x, 16)
        assert i > 0
        r[i + 2] = 0x07
    return bytes(r)
imgs10b = {}                                    # (pocos juegos por SD: lanzar() solo baja el cursor por una página)
for k in range(0, len(FASE3), 8):
    img_ = imagen(f'ss10b{k}.img', {f'M{n}.NES': rom_sin_prgram(n) for n in FASE3[k:k + 8]}, states=True)
    for n in FASE3[k:k + 8]:
        imgs10b[n] = img_
rnd = random.Random(0x3A)
for n in FASE3 + ['79n']:
    nes = n == '79n'
    n = 79 if nes else n
    Maquina.NES_APU_CIEGA = nes
    m, _ = arrancar(imgs10b[n])
    lanzar(m, f'M{n}')
    comprobar(m.mapper == n, f'M{n}.NES: lanzado (mapper {m.mapper})')
    nom = f'M{n}.NES' + (' en la NES' if nes else '')
    if not m.fpga.get(144, 0) & 1:
        comprobar(False, f'{nom}: gancho activo')
        continue
    m.correr(3000)
    def azar(k):
        for _ in range(k):
            a_, msk = rnd.choice(gen_ss_mapas.DIRS[n])
            if a_ == 'P':                       # una lectura de la PPU (los latches del MMC2/MMC4)
                m.mapa.ppu_leer(msk)
                continue
            v_ = rnd.randrange(256) & (0xFF if msk is None else msk)
            m.mapper_escribir(a_, v_)
    azar(60)
    guardado = m.mapa.exportar()
    fotogramas(m, 5)
    pulsar(m, 0x14)
    igual = lambda: ss_mapas.comparables(n, m.mapa.exportar()) == ss_mapas.comparables(n, guardado)
    ok1 = igual()
    azar(40)
    fotogramas(m, 5)
    n0 = len(m.map_escrituras)
    pulsar(m, 0x18)
    esperadas = ss_mapas.reponer(n, guardado)
    hechas = [e for e in m.map_escrituras[n0:] if e[0] >= 0x8000 or e[0] < 0x6000 or e in esperadas]
    comprobar(ok1 and igual() and hechas[:len(esperadas)] == esperadas,
              f'{nom}: guardar no toca el mapper y cargar lo repone con su tabla ({len(esperadas)} escrituras)'
              + ('' if ok1 and igual() and hechas[:len(esperadas)] == esperadas else
                 f' {ok1} {igual()} {guardado} {m.mapa.exportar()} {hechas[:6]} {esperadas[:6]}'))
Maquina.NES_APU_CIEGA = False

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
comprobar('SAVE STATES' in p_ and 'Guardar en la ranura 1' in p_ and 'Cargar la ranura 1' in p_ and 'Volver al juego' in p_
          and 'Volver al menú del OS' in p_, 'menú: título y las cuatro opciones')
comprobar(list(m.pal[0:12:4]) == [0x0F, 0x0F, 0x0F] and m.pal[1] == 0x30 and m.pal[5] == 0x16 and m.pal[9] == 0x28,
          f'menú: los colores del tema del OS (clásico: fondo, texto, fila elegida, línea de información) ({bytes(m.pal[:12]).hex()})')
comprobar('Ranura 1: ocupada' in p_ and 'Ranura 2: vacía' in p_ and 'Ranura 4: vacía' in p_, 'menú: el estado de las ranuras')
tecla_menu(m, 0x01); tecla_menu(m, 0x01)         # derecha dos veces: la ranura 3
p_ = m.pantalla()
comprobar('Guardar en la ranura 3' in p_ and 'Cargar la ranura 3' in p_, 'menú: ▶ cambia la ranura (3)')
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

# ================================================================== 8b. una NES que la prueba de la APU toma por Famicom
# (la prueba se hace en el modo OS; en el juego el dato de $4016 no llega): el motor no ve un strobe a 0, no usa el espía y
# el sondeo lee el mando en cada NMI. Es lo que pasó en la NES del usuario con la primera versión del motor 3.
Maquina.FPGA_VE_MANDO = False
m, _ = arrancar(img7)
lanzar(m, 'JUEGO')
m.correr(3000)
fotogramas(m, 5)
g0, k0 = m.ganchos, m.sondeos_cortos
fotogramas(m, 10)
comprobar(m.fpga.get(144) == 1 and m.ganchos - g0 == 10 and m.sondeos_cortos - k0 == 10,
          f'NES tomada por Famicom: sin espía, gancho y sondeo corto en cada NMI ({m.ganchos - g0})')
fotogramas(m, 3, 0x28)
comprobar('SAVE STATES' in pantalla_ss(m), 'NES tomada por Famicom: Arriba+Select abre el menú')
Maquina.FPGA_VE_MANDO = None

# ================================================================== 9. N8 de NES: el dato de la APU no llega a la FPGA
Maquina.NES_APU_CIEGA = True
m, _ = arrancar(img7)
lanzar(m, 'JUEGO')
comprobar(ss_reg(m)[15] == 0 and m.fpga.get(144) == 1, 'NES (sin el dato de la APU): SS_REG +15 = 0 y reg 144 = 1 (sin espía)')
m.correr(3000)
fotogramas(m, 5)
g0, k0, c0 = m.ganchos, m.sondeos_cortos, m.ram[0x12]
fotogramas(m, 20)
comprobar(m.ganchos - g0 == 20 and m.sondeos_cortos - k0 == 20 and (m.ram[0x12] - c0) & 0xFF == 20,
          f'NES: 20 fotogramas, 20 ganchos con el sondeo corto (4 lecturas: issue #34) y el NMI del juego 20 veces '
          f'({m.ganchos - g0}, {m.sondeos_cortos - k0}, {(m.ram[0x12] - c0) & 0xFF})')
g0 = m.ganchos
fotogramas(m, 5, 0x18)
comprobar(m.entradas >= 1, f'NES: Arriba+Start con el sondeo entero (8 lecturas) carga ({m.entradas})')
m.correr(4_000_000, lambda m: m.ppu_ctrl & 0x80 and m.cpu.pc >= 0xC000 and not m.ss_os, nmi_cada=NMI_CADA)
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
