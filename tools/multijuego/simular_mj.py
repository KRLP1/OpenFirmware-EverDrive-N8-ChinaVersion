#!/usr/bin/env python3
"""simular_mj.py --rom ACTION52.nes --trabajo DIR [--os OS.BIN] — El multijuego (112.RBF + mj_ovl.s) en el PC.

Arranca el OS (sin la BIOS: la imagen se pone en la PRG-RAM como la deja ella), abre la ROM desde el menú y sigue a la CPU
con un modelo del 112.RBF: mapper 228 (registro = dirección de la escritura) y el multijuego de hdl/rtl/n8_os_iface.v
(trozo cargado en el reg 144; una lectura de otro trozo = JMP ($FFFC) servido por la FPGA y vuelta al OS con lo
pendiente en $5FF8-$5FFF). Comprueba:
  1. el lanzamiento: el 112.RBF, la CHR entera y el trozo 0 en la SRAM, reg 144 = 0;
  2. el reset de Action 52 (STA $8800, chip 1): vuelta, el OS carga el chip 1 y el menú sigue en $FFDD;
  3. un juego de cada chip lanzado con su entrada de la tabla del menú: el OS carga el trozo y el juego corre;
  4. RESET en un juego: el menú del OS, sin nada pendiente.
La ROM no va en el repositorio: se pasa como archivo.
"""
import argparse, os, pathlib, shutil, subprocess, sys

RAIZ = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / 'tools/bios'))
from maquina import Maquina, SD   # noqa: E402

p = argparse.ArgumentParser()
p.add_argument('--rom', required=True)
p.add_argument('--trabajo', required=True)
p.add_argument('--os', default=str(RAIZ / 'os/build/OS.BIN'))
a = p.parse_args()
t = pathlib.Path(a.trabajo)
t.mkdir(parents=True, exist_ok=True)
rom = pathlib.Path(a.rom).read_bytes()
PRG = rom[16:16 + rom[4] * 16384]
CHR = rom[16 + len(PRG):16 + len(PRG) + rom[5] * 8192]
osbin = pathlib.Path(a.os).read_bytes()
RBF112 = b'RBF112' + bytes(range(256)) * 8          # el contenido no importa: el modelo lo reconoce por el principio
NOMBRE = 'Action 52 (USA) (Unl).nes'

# ------------------------------------------------------------------ la SD
edfc = t / 'edfc'
edfc.mkdir(exist_ok=True)
shutil.copy(a.os, edfc / 'OS.BIN')
if (pathlib.Path(a.os).parent / 'OSX.BIN').exists():   # las ranuras $80 y $81 (1.3.0.59)
    shutil.copy(pathlib.Path(a.os).parent / 'OSX.BIN', edfc / 'OSX.BIN')
(edfc / '255.RBF').write_bytes(b'RBF255' + bytes(2048))
shutil.copy(pathlib.Path(a.os).parent / 'LANG.BIN', edfc / 'LANG.BIN')
subprocess.run([sys.executable, '-I', str(RAIZ / 'hdl/tools/gen_maprout.py'), str(edfc / 'MAPROUT.BIN')], check=True,
               stdout=subprocess.DEVNULL)
img = t / 'mj.img'
subprocess.run(['sh', str(RAIZ / 'tools/bios/hacer_sd.sh'), str(img), '32', 'si', str(edfc)], check=True,
               stdout=subprocess.DEVNULL)
os.environ['MTOOLS_SKIP_CHECK'] = '1'
dest = f'{img}@@{8192 * 512}'
for n, datos in (('EDFC/MAPS/112.RBF', RBF112), ('EDFC/NSFPLAY.BIN', (pathlib.Path(a.os).parent / 'NSFPLAY.BIN').read_bytes()),
                 (NOMBRE, rom)):
    f = t / 'tmp.bin'
    f.write_bytes(datos)
    subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)


# ------------------------------------------------------------------ el modelo del 112.RBF
class N8(Maquina):
    ROJO = True
    def __init__(self, *k, **kw):
        super().__init__(*k, **kw)
        self.ra = 0
        self.trozo = 0
        self.vs = 0
        self.pend = 0
        self.vuelta = 0
        self.wa = self.wd = self.pc_ret = self.pedido = 0
        self.vueltas = []          # (trozo pedido, dirección de la escritura, dato, pc)

    def rbf112(self):
        return bool(self.fpga_cfgs) and bytes(self.fpga_cfgs[-1][:6]) == b'RBF112' and not self.configurando

    def chip(self):
        c = self.ra >> 6
        return 2 if c == 3 else c

    def rd(self, a):
        if a >= 0x8000 and self.mapper == 228 and self.bios_off() and not self.configurando:
            if self.vs:
                v = (0x6C, 0xFC, 0xFF)[self.vs - 1]
                if self.vs == 3:
                    self.vs = 0
                    self.mapper = 0xFF
                    self.fpga[142] = self.fpga[143] = 0xFF
                    self.pend, self.vuelta = self.vuelta, 0
                    self.ra = 0
                else:
                    self.vs += 1
                return v
            if self.chip() != self.trozo:
                self.pc_ret, self.pedido, self.vuelta, self.vs = a, self.chip(), 1, 2
                self.vueltas.append((self.pedido, self.wa, self.wd, a))
                return 0x6C
            p = (self.ra >> 1) & 0x1F
            b16 = p if self.ra & 1 else (p & 0x1E) | ((a >> 14) & 1)
            return self.prgrom[((b16 << 14) | (a & 0x3FFF)) & ((((self.fpga.get(132, 0) & 0x1F) + 1) << 14) - 1)]
        if 0x5FF8 <= a <= 0x5FFF and self.mapper == 0xFF and self.rbf112():
            return [0x4D if self.pend else 0, self.pedido, self.wa & 0xFF, 0x80 | (self.wa >> 8) & 0x7F, self.wd,
                    self.pc_ret & 0xFF, 0x80 | (self.pc_ret >> 8) & 0x7F, self.trozo][a - 0x5FF8]
        return super().rd(a)

    def wr(self, a, v):
        if a >= 0x8000 and self.mapper == 228:
            self.ra = (a >> 5) & 0xFF
            self.wa, self.wd = a, v
            return
        if a == 0x4401 and self.sel == 144 and self.mapper == 0xFF and self.rbf112():
            self.trozo = v & 7
            self.pend = 0
        super().wr(a, v)

    def reset_consola(self):
        self.pend = self.vuelta = self.vs = 0
        self.ra = 0
        super().reset_consola()


fallos = 0
def comprobar(c, texto):
    global fallos
    fallos += not c
    print(('bien ' if c else 'FALLO') + '  ' + texto)

m = N8(bytes(0x4000), SD(img.read_bytes()))
m.prgram[0x20000 - len(osbin):0x20000] = osbin                 # como la deja la BIOS (el archivo acaba en 0x1FFFF)
m.cpld[9] = 1
m.cpu.reset()
m.correr(2_500_000, nmi_cada=9000)
pan = m.pantalla()
comprobar('Action 52' in pan, 'el menú del OS enseña la ROM')

def toca(b):
    m.pad = b; m.correr(30_000, nmi_cada=9000); m.pad = 0; m.correr(30_000, nmi_cada=9000)

def en_rom():
    return any(len(l) > 3 and l[2] == '▶' and 'Action 52' in l for l in m.pantalla().split('\n'))
for _ in range(6):
    if en_rom():
        break
    toca(0x04)
comprobar(en_rom(), 'el cursor llega a la ROM')
if not en_rom(): print(m.pantalla())
m.pad = 0x80
r = m.correr(40_000_000, lambda m: m.mapper != 0xFF, nmi_cada=9000)
m.pad = 0
comprobar(r == 'parada' and m.mapper == 228, f'lanzado: reg 131 = 228 ({r}; pantalla: {[l for l in m.pantalla().splitlines() if l.strip()][-3:]})')
comprobar(m.rbf112(), 'el FPGA recibe el 112.RBF')
comprobar(bytes(m.chr) == CHR, 'la CHR entera (512 KiB) en la SRAM CHR')
comprobar(bytes(m.prgrom) == PRG[:0x80000], 'el trozo 0 (chip 0) en la SRAM PRG')
comprobar(m.trozo == 0 and m.fpga.get(132) == 31 and m.fpga.get(133) == 63, 'reg 144 = 0, regs 132/133 = 31/63')

def hasta_juego(pasos=60_000_000):
    """Corre hasta que la CPU vuelva a estar en el juego después de una vuelta (o se acabe)."""
    n = len(m.vueltas)
    r = m.correr(pasos, lambda m: len(m.vueltas) > n and m.mapper == 228 and m.cpu.pc >= 0x8000, nmi_cada=9000)
    return r

# el reset de Action 52 escribe $8800 (chip 1) y sigue en $FFDD
r = hasta_juego()
comprobar(r == 'parada' and m.vueltas[0][:3] == (1, 0x8800, 0) and m.trozo == 1, f'reset de Action 52: vuelta por el chip 1 ({m.vueltas[:1]})')
comprobar(bytes(m.prgrom) == PRG[0x80000:0x100000], 'el OS carga el chip 1 en la SRAM PRG')
comprobar(m.cpu.pc == m.vueltas[0][3], f'el juego sigue donde iba (${m.cpu.pc:04X})')
# el arranque de Action 52 sigue solo (pantalla de título, menú): se deja correr y se anotan las vueltas
def estable(pasos, tramo=500_000):
    """Corre `pasos` instrucciones en tramos; devuelve las vueltas nuevas. Acaba en el juego (no a medias de una vuelta)."""
    n = len(m.vueltas)
    for _ in range(pasos // tramo):
        m.correr(tramo, nmi_cada=9000)
    while m.mapper != 228:
        m.correr(100_000, nmi_cada=9000)
    return m.vueltas[n:]
nuevas = estable(20_000_000)
print('   vueltas al arrancar Action 52:', [(c, f'${w:04X}', f'${pc:04X}') for c, w, d, pc in m.vueltas])
n = len(m.vueltas)
r = m.correr(5_000_000, lambda m: m.mapper != 228, nmi_cada=9000)
comprobar(r == 'limite' and m.mapper == 228, f'después, el menú de Action 52 corre sin más vueltas (PC ${m.cpu.pc:04X}, trozo {m.trozo})')

# un juego de cada chip: las entradas de la tabla del menú (chip 1, banco 0: $8591 + 18 x n)
import re
tabla = [(i, d) for i, d in ((mm.start(), mm.group(1)[0] | mm.group(2)[0] << 8)
          for mm in re.finditer(rb'\xa9(.)\x85\xfe\xa9(.)\x85\xff', PRG[0x80000:0x81000], re.S))]
def chip_de(d):
    c = (d >> 11) & 3
    return 2 if c == 3 else c
elegidos = {}
for i, d in tabla:
    elegidos.setdefault(chip_de(d), (i, d))
for chip, (i, d) in sorted(elegidos.items(), key=lambda x: (x[0] == 1, x[0])):
    estado_antes = len(m.vueltas)
    m.cpu.pc = 0x8000 + i                                  # como si el menú hubiera elegido esa entrada
    m.ppu_ctrl = 0
    if chip == m.trozo:
        r = m.correr(400_000, lambda m: m.mapper != 228, nmi_cada=9000)
        comprobar(r == 'limite' and len(m.vueltas) == estado_antes and m.mapper == 228,
                  f'entrada ${d:04X} (chip {chip}, el cargado): el juego corre sin vuelta (PC ${m.cpu.pc:04X})')
    else:
        r = hasta_juego()
        v = m.vueltas[-1]
        comprobar(r == 'parada' and v[0] == chip and v[1] == d and m.trozo == chip,
                  f'entrada ${d:04X} (chip {chip}): vuelta, el OS carga el chip {chip} y repite la escritura ({v})')
        ini = (0x80000 * (1 if chip == 1 else (0 if chip == 0 else 2)))
        comprobar(bytes(m.prgrom[:len(PRG[ini:ini + 0x80000])]) == PRG[ini:ini + 0x80000], f'chip {chip} en la SRAM PRG')
        n = len(m.vueltas)
        r = m.correr(3_000_000, lambda m: m.mapper != 228, nmi_cada=9000)
        comprobar(r == 'limite' and len(m.vueltas) == n, f'chip {chip}: el juego corre sin más vueltas (PC ${m.cpu.pc:04X})')
    # vuelta al menú de Action 52 como al encender: RESET no (iría al OS); se pide el chip 1 escribiendo $8800
    if chip != 1:
        m.cpu.pc = 0xFFD8
        r = hasta_juego()
        comprobar(r == 'parada' and m.trozo == 1, f'de vuelta al menú de Action 52 (chip 1)')

m.reset_consola()
m.correr(2_500_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(m.mapper == 0xFF and 'Action 52' in pan and m.pend == 0, 'RESET en el juego: el menú del OS, sin nada pendiente')
print(f'vueltas: {len(m.vueltas)}; fallos: {fallos}')
sys.exit(1 if fallos else 0)
