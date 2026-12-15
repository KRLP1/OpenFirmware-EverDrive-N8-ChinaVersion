#!/usr/bin/env python3
"""probar_ss.py --bios BIOS.bin --rbf 255.RBF --trabajo DIR — Prueba los save states del OS (ss.s, fase 1) en el modelo de
tools/bios (maquina.py lleva un modelo del motor de la FPGA, hdl/rtl/ss_motor.v). GPL-3.0-or-later, código propio.

Con la BIOS real y una SD de prueba: la opción «Save states» en Sí, un juego NROM con CHR-RAM y PRG-RAM (un programa propio
que cuenta fotogramas en la NMI y lee el mando) y otros mappers. Comprueba que al lanzar se crea EDFC/STATES y el .sst
(contiguo, 96 KiB), que el gancho corre en cada NMI sin cambiar el juego, que Abajo+Start guarda en la SD (y en la PRG-RAM) y
el juego sigue igual, que Arriba+Start lo carga (RAM, nametables, CHR-RAM, PRG-RAM, paleta, OAM, registros de la PPU y de la
APU, A/X/Y/S, el registro del mapper) y que sin archivo usa la copia de la PRG-RAM; sin nada que cargar, el juego sigue."""
import argparse, os, pathlib, shutil, subprocess, sys

RAIZ = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / 'tools/bios'))
from maquina import Maquina, SD   # noqa: E402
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
for mp in (0, 1, 2, 3, 7):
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
    return bytes(m.prgram[0x10160:0x10170])

def bloque_sd(m, ruta='EDFC/STATES/JUEGO.sst'):
    d = leer_archivo(m, ruta)
    return d

def bloque_ram(m):
    return bytes(m.prgram[0x12000:0x18000])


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
comprobar(m.fpga.get(144) == 1, 'reg 144 = 1: el gancho activo')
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
if a.volcar:
    v = pathlib.Path(a.volcar)
    v.mkdir(parents=True, exist_ok=True)
    (v / 'prgram.bin').write_bytes(bytes(m.prgram))
    (v / 'm4k.bin').write_bytes(bytes(m.m4k))

# ================================================================== 2. el juego corre con el gancho en cada NMI
m.correr(3000)
fotogramas(m, 10)
g0, c0 = m.ganchos, m.ram[0x12]
fotogramas(m, 20)
comprobar(m.ganchos - g0 == 20 and (m.ram[0x12] - c0) & 0xFF == 20 and m.ram[0x11] == 0,
          f'20 fotogramas: 20 ganchos y el NMI del juego 20 veces, mando a 0 ({m.ganchos - g0}, {(m.ram[0x12] - c0) & 0xFF})')
fotogramas(m, 2, 0x81)
comprobar(m.ram[0x11] == 0x81 and m.ss_accion == 0, 'el juego lee su mando (A+Derecha) igual que sin gancho; sin acción')

# ================================================================== 3. guardar (Abajo+Start)
ram_antes = bytes(m.ram)
pila = m.cpu.s
n = pulsar(m, 0x14)
sst = bloque_sd(m)
cab = sst[:512]
comprobar(cab[:4] == b'N8ST' and cab[4] == 1 and cab[5] == 0 and cab[8] == 0 and cab[9] == 1,
          f'guardar: la cabecera del .sst («N8ST», versión 1, mapper 0, CHR-RAM, PRG 1) ({cab[:16].hex()})')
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
comprobar(not m.ss_os and m.ram[0x12] == (c + 2) & 0xFF and m.prgram[0] == 0x11,
          f'cargar sin nada guardado (el .sst lleno de $FF): el juego sigue como estaba ({m.ram[0x12]:02X})')
m.prgram[0x10164] = 0                          # SS_REG+4 = 0: sin archivo (no se pudo crear o no está contiguo)
sd_antes = bytes(m.sd.img)
fotogramas(m, 5)
pulsar(m, 0x14)
g = m.ram[0x12]
comprobar(bytes(m.sd.img) == sd_antes and bloque_ram(m)[:4] == b'N8ST',
          'guardar sin archivo: la SD no se toca y el bloque queda en la PRG-RAM (fondo amarillo)')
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
    comprobar(m.fpga.get(144) == 1, f'{nombre}.NES (mapper {mapper}): gancho activo')
    m.correr(3000)
    m.map_ultimo = valor                       # (el juego de prueba no escribe el registro: se pone a mano)
    fotogramas(m, 5)
    pulsar(m, 0x14)
    m.map_ultimo = 0
    fotogramas(m, 5)
    pulsar(m, 0x18)
    comprobar(m.map_ultimo == valor, f'{nombre}.NES: al cargar, la salida escribe el registro del mapper (${m.map_ultimo:02X})')
m, _ = arrancar(img8)
lanzar(m, 'MMC1')
comprobar(m.fpga.get(144) is None and m.mapper == 1, 'MMC1.NES (mapper 1): sin gancho (no lo admite la fase 1)')

# ================================================================== 9. N8 de NES: el dato de la APU no llega a la FPGA
Maquina.NES_APU_CIEGA = True
m, _ = arrancar(img7)
lanzar(m, 'JUEGO')
comprobar(ss_reg(m)[15] == 0, 'NES (sin el dato de la APU): SS_REG +15 = 0')
m.correr(3000)
fotogramas(m, 5)
m.m4k[0x1C0 + 0x15] = 0x77                     # lo que «vería» el espía en la NES: basura
apu_escrito = []
orig = m.wr
def wr_vigilado(a_, v_):
    if 0x4000 <= a_ <= 0x4017 and m.ss_os:
        apu_escrito.append(a_)
    orig(a_, v_)
m.wr = wr_vigilado
m.cpu.wr = wr_vigilado
pulsar(m, 0x14)
c = m.ram[0x12]
fotogramas(m, 10)
pulsar(m, 0x18)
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
