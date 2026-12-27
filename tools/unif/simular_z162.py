#!/usr/bin/env python3
"""simular_z162.py --rom ZELDA.unif --trabajo DIR [--os OS.BIN] [--cuadros 3000] — El 162 grande (116.RBF + mj_ovl.s: la
caché de bancos) en el PC, con la ROM UNIF tal cual (UNL-FS304, 2 MiB de PRG, CHR-RAM, pila).

Arranca el OS (sin la BIOS), abre la ROM desde el menú y sigue a la CPU con un modelo del 116.RBF: los registros del FS304
de hdl/rtl/mapper_fs304_cache.v (congelados en el modo OS, a cero con RESET), la CHR automática, su tabla de páginas
(regs 145-147) y la parada de hdl/rtl/n8_os_iface.v (una lectura de la ROM con una ventana sin su página = JMP ($FFFC)).
Al mismo tiempo corre el juego en un modelo «directo» (el 162 leyendo la ROM del archivo, sin caché ni paradas) con las
mismas pulsaciones del mando y la NMI en las mismas instrucciones del juego (cada 9000; las del OS no cuentan).
Comprueba:
  1. el OS manda la ROM al 116.RBF (mapper 162, CHR-RAM, pila) y carga las páginas 0-31 tal cual están en el archivo;
  2. el juego corre los cuadros pedidos con la caché: cada lectura de la ROM da el byte del archivo, ninguna cae en una
     ventana sin su página, y cada 60 cuadros la CPU, la RAM, la PRG-RAM, la CHR-RAM, las tablas de nombres y la paleta
     son las del modelo directo;
  3. RESET y otra vez el juego: la partida (PRG-RAM) se ha guardado en EDFC/SAVE y vuelve a la PRG-RAM igual.
La ROM no va en el repositorio: se pasa como archivo.
"""
import argparse, os, pathlib, struct, subprocess, sys, time

RAIZ = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / 'tools/bios'))
from maquina import Maquina, SD   # noqa: E402

p = argparse.ArgumentParser()
p.add_argument('--rom', required=True)
p.add_argument('--trabajo', required=True)
p.add_argument('--os', default=str(RAIZ / 'os/build/OS.BIN'))
p.add_argument('--cuadros', type=int, default=3000)
p.add_argument('--paso', action='store_true', help='compara la CPU en cada instrucción (depuración)')
p.add_argument('--vigilar', default='', help='DIR,CUADRO: compara ese byte de la RAM en cada instrucción desde CUADRO')
a = p.parse_args()
t = pathlib.Path(a.trabajo)
t.mkdir(parents=True, exist_ok=True)
rom = pathlib.Path(a.rom).read_bytes()
assert rom[:4] == b'UNIF'
B = {}
i = 32
while i + 8 <= len(rom):
    cc, n = rom[i:i + 4].decode('latin-1'), struct.unpack_from('<I', rom, i + 4)[0]
    B[cc] = rom[i + 8:i + 8 + n]
    i += 8 + n
PRG = B['PRG0']
assert B['MAPR'].rstrip(b'\0') == b'UNL-FS304' and len(PRG) == 0x200000 and 'CHR0' not in B, 'no es el FS304 de 2 MiB'
NOMBRE = 'Zelda III.unif'
NMI = 9000
# el mando por cuadros del juego: (cuadro, botones) — bit 7 A, 6 B, 5 Select, 4 Start, 3 Arriba, 2 Abajo, 1 Izq., 0 Der.
GUION = []
for k in range(40):
    GUION += [(400 + 90 * k, 0x10 if k % 2 == 0 else 0x80), (408 + 90 * k, 0)]
for k in range(60):
    GUION += [(4000 + 40 * k, (0x01, 0x04, 0x02, 0x08)[(k // 6) % 4] | (0x80 if k % 5 == 0 else 0)), (4030 + 40 * k, 0)]

edfc = t / 'edfc'
edfc.mkdir(exist_ok=True)
subprocess.run([sys.executable, '-I', str(RAIZ / 'hdl/tools/gen_maprout.py'), str(edfc / 'MAPROUT.BIN')], check=True,
               stdout=subprocess.DEVNULL)
img = t / 'z162.img'
img.unlink(missing_ok=True)
subprocess.run(['truncate', '-s', '64M', str(img)], check=True)
subprocess.run(['sfdisk', '-q', str(img)], input=b'8192,,6\n', check=True, stdout=subprocess.DEVNULL)
subprocess.run(['mkfs.fat', '-F', '16', '-s', '4', '--offset', '8192', '-n', 'N8PRUEBA', str(img),
                str((64 * 2048 - 8192) // 2)], check=True, stdout=subprocess.DEVNULL)
os.environ['MTOOLS_SKIP_CHECK'] = '1'
dest = f'{img}@@{8192 * 512}'
subprocess.run(['mmd', '-i', dest, '::EDFC', '::EDFC/MAPS', '::EDFC/SAVE'], check=True)
osdir = pathlib.Path(a.os).parent
for n, datos in (('EDFC/OS.BIN', pathlib.Path(a.os).read_bytes()), ('EDFC/OSX.BIN', (pathlib.Path(a.os).parent / 'OSX.BIN').read_bytes()), ('EDFC/MAPS/255.RBF', b'RBF255' + bytes(2048)),
                 ('EDFC/MAPROUT.BIN', (edfc / 'MAPROUT.BIN').read_bytes()), ('EDFC/LANG.BIN', (osdir / 'LANG.BIN').read_bytes()),
                 ('EDFC/MAPS/116.RBF', b'RBF116' + bytes(2048)), ('EDFC/NSFPLAY.BIN', (osdir / 'NSFPLAY.BIN').read_bytes()),
                 (NOMBRE, rom)):
    f = t / 'tmp.bin'
    f.write_bytes(datos)
    subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)


class FS304:
    """La parte del juego, igual en los dos modelos: los registros del FS304, la PRG-RAM, la CHR automática, $2002."""

    def fs_borrar(self):
        self.r = [0, 0, 0, 0]
        self.lat = 0
        self.gvbl = 0

    def b32(self):
        r = self.r
        a16 = (r[0] >> 1) & 1 if r[3] & 4 else 1
        a15 = (((r[0] & 1) if r[3] & 4 else 1) if r[3] & 1 else (r[1] >> 1) & 1)
        return (r[2] & 3) << 4 | (r[0] & 0x0C) | a16 << 1 | a15

    def g_rd(self, a):
        """Lectura del juego que no es de la ROM; None = la de Maquina."""
        if 0x6000 <= a < 0x8000:
            return self.prgram[a & 0x1FFF]
        if 0x2000 <= a < 0x4000:
            if a & 7 == 2:
                self.gvbl ^= 1
                self.ppu_latch = 0
                return 0xC0 if self.gvbl else 0x00
            if a & 7 == 7:                               # $2007 con su búfer de lectura, como en la consola (Maquina
                if 0x2000 <= self.ppu_addr < 0x3F00 and (self.ppu_addr & 0x3FF) < 0x3C0:   # solo lo pone con los
                    self.lat = (self.ppu_addr >> 9) & 1                                   # save states activos)
                v = self._ppu_rd(self.ppu_addr)
                if self.ppu_addr < 0x3F00:
                    v, self.ppu_buf = self.ppu_buf, v
                self._ppu_inc()
                return v
        return None

    def g_wr(self, a, v):
        """Escritura del juego; True = hecha aquí."""
        if 0x5000 <= a < 0x6000:
            self.r[(a >> 8) & 3] = v
            return True
        if 0x6000 <= a < 0x8000:
            self.prgram[a & 0x1FFF] = v
            return True
        return a >= 0x8000

    def g_chr(self, a):
        a12 = self.lat if self.r[0] & 0x80 else (a >> 12) & 1
        return a12 << 12 | (a & 0xFFF)


class N8(Maquina, FS304):
    ROJO = True

    def __init__(self, *k, **kw):
        self.ncfg = 0
        super().__init__(*k, **kw)
        self.hi = self.hi_pend = 0
        self.tabla = bytearray(256)
        self.c_idx = 0
        self.pend = 0
        self.paradas = []          # (página pedida, dirección de vuelta)
        self.basura = []           # lecturas de la ROM de una ventana sin su página
        self.malas = []            # lecturas de la ROM con un byte que no es el del archivo
        self.borrar()

    def borrar(self):
        self.fs_borrar()
        self.vs = 0
        self.vuelta = 0
        self.refs = 0

    def falta(self, w):
        return not self.tabla[(self.b32() << 1) | (w >> 1)] & 0x80

    def c_miss(self):
        return any(self.falta(w) for w in range(4))

    def c_req(self):
        for w in range(4):
            if self.falta(w):
                return (self.b32() << 1) | (w >> 1)
        return (self.b32() << 1) | 1

    def rbf116(self):
        return bool(self.fpga_cfgs) and bytes(self.fpga_cfgs[-1][:6]) == b'RBF116' and not self.configurando

    def juego(self):
        return self.mapper == 162 and self.hi == 0 and self.bios_off() and self.rbf116()

    def al_os_mj(self):
        self.mapper = 0xFF
        self.hi = self.hi_pend = 0
        self.fpga[142] = self.fpga[143] = 0xFF

    def _chr_dir(self, a):
        if self.juego():
            return self.g_chr(a)
        return super()._chr_dir(a)

    def rd(self, a):
        if self.juego():
            if a >= 0x8000:
                if self.vs:
                    v = 0xFC if self.vs == 2 else 0xFF
                    if self.vs == 3:
                        self.vs = 0
                        self.pend, self.vuelta = self.vuelta, 0
                        self.al_os_mj()
                    else:
                        self.vs = 3
                    return v
                w = (a >> 13) & 3
                if self.c_miss() and a < 0xFFFA:
                    self.pc_ret = a
                    self.pedido = self.c_req()
                    self.vuelta, self.vs = 1, 2
                    self.paradas.append((self.pedido, a))
                    return 0x6C
                if self.falta(w):
                    self.basura.append((self.cpu.pc, a))
                    return 0xFF
                pg = (self.b32() << 1) | (w >> 1)
                hueco = self.tabla[pg] & 0x1F
                self.refs |= 1 << hueco
                v = self.prgrom[(hueco << 14) | (a & 0x3FFF)]
                if v != PRG[(self.b32() << 15) | (a & 0x7FFF)] and len(self.malas) < 20:
                    self.malas.append((self.cpu.pc, a, self.b32()))
                return v
            v = self.g_rd(a)
            return super().rd(a) if v is None else v
        if self.mapper == 0xFF and self.rbf116() and 0x5FE0 <= a <= 0x5FFF:
            if a < 0x5FF0:
                return (self.refs >> (8 * (a & 3))) & 0xFF
            if a >= 0x5FF8:
                pc = self.pc_ret
                return [0x4D if self.pend else 0, self.pedido, self.ppu_ctrl_j, self.ppu_mask_j, 0,
                        pc & 0xFF, 0x80 | (pc >> 8) & 0x7F, 0][a - 0x5FF8]
        return super().rd(a)

    def wr(self, a, v):
        if self.juego():
            if 0x2000 <= a < 0x4000:
                if a & 7 == 0:
                    self.ppu_ctrl_j = v
                elif a & 7 == 1:
                    self.ppu_mask_j = v
            if self.g_wr(a, v):
                return
            super().wr(a, v)
            return
        if a == 0x4401 and self.mapper == 0xFF and self.rbf116() and not self.configurando:
            if self.sel == 145:
                self.c_idx = v
            elif self.sel == 146:
                self.tabla[self.c_idx] = v
                self.c_idx = (self.c_idx + 1) & 0xFF
            elif self.sel == 147:
                self.refs = 0
            elif self.sel == 144:
                self.pend = 0
            elif self.sel == 141:
                self.hi_pend = v & 0x0F
            elif self.sel == 131:
                self.hi = self.hi_pend
        super().wr(a, v)
        if len(self.fpga_cfgs) != self.ncfg and not self.configurando:   # RBF nuevo: todo como al encender
            self.ncfg = len(self.fpga_cfgs)
            self.tabla = bytearray(256)
            self.pend = 0
            self.borrar()

    def reset_consola(self):
        self.pend = 0
        self.borrar()
        self.hi = self.hi_pend = 0
        super().reset_consola()

    ppu_ctrl_j = ppu_mask_j = 0
    pc_ret = pedido = 0


class Directo(Maquina, FS304):
    """El juego sin el N8: el 162 lee la ROM del archivo."""

    def __init__(self):
        super().__init__(bytes(0x4000), SD(bytes(512)))
        self.fs_borrar()

    def _chr_dir(self, a):
        return self.g_chr(a)

    def rd(self, a):
        if a >= 0x8000:
            return PRG[(self.b32() << 15) | (a & 0x7FFF)]
        v = self.g_rd(a)
        return super().rd(a) if v is None else v

    def wr(self, a, v):
        if not self.g_wr(a, v):
            super().wr(a, v)


fallos = 0
def comprobar(c, texto):
    global fallos
    fallos += not c
    print(('bien ' if c else 'FALLO') + '  ' + texto, flush=True)

m = N8(bytes(0x4000), SD(img.read_bytes()))
osbin = pathlib.Path(a.os).read_bytes()
m.prgram[0x20000 - len(osbin):0x20000] = osbin
m.cpld[9] = 1
m.cpu.reset()
m.correr(2_500_000, nmi_cada=9000)


def toca(b, antes=20_000, despues=40_000):
    m.pad = b; m.correr(antes, nmi_cada=9000); m.pad = 0; m.correr(despues, nmi_cada=9000)


def en_rom():
    return any(len(l) > 3 and l[2] == '▶' and 'Zelda' in l for l in m.pantalla().split('\n'))


def lanzar():
    for _ in range(8):
        if en_rom():
            break
        toca(0x04)
    m.pad = 0x80
    r = m.correr(200_000_000, lambda m: m.juego(), nmi_cada=9000)
    m.pad = 0
    return r


def os_hasta_volver():
    """Tras una parada: el OS carga la página y vuelve al juego (a la dirección de la parada)."""
    r = m.correr(50_000_000, lambda m: m.juego() and m.cpu.pc == m.pc_ret and not m.vs, nmi_cada=9000)
    return r == 'parada'


def instantanea(x):
    c = x.cpu
    s = c.s
    ram = bytes(x.ram[:0x100]) + bytes(x.ram[0x100 + s + 1:0x200]) + bytes(x.ram[0x200:0x800])
    return ((c.a, c.x, c.y, c.s, c.p(), c.pc), ram, bytes(x.prgram[:0x2000]), bytes(x.chr[:0x2000]), bytes(x.nt),
            bytes(x.pal), bytes(x.oam), tuple(x.r), x.lat, x.ppu_ctrl & 0xFC, x.ppu_mask, x.ppu_buf)


NOMBRES = ('CPU', 'RAM', 'PRG-RAM', 'CHR-RAM', 'tablas de nombres', 'paleta', 'OAM', 'registros', 'CHR automática',
           'PPUCTRL', 'PPUMASK', 'búfer de $2007')

comprobar('Zelda' in m.pantalla(), 'el menú del OS enseña la ROM')
t0 = time.time()
r = lanzar()
comprobar(r == 'parada' and m.juego(), f'lanzado con el 116.RBF: mapper {m.mapper} ({r})')
comprobar(m.fpga.get(133, 0) & 0x80 and m.fpga.get(134, 0) & 0x02 and not m.fpga.get(134, 0) & 1,
          f'CHR-RAM, pila y espejado horizontal (regs 133 = ${m.fpga.get(133, 0):02X}, 134 = ${m.fpga.get(134, 0):02X})')
ok = all(m.tabla[pg] == 0x80 | pg for pg in range(32)) and all(not m.tabla[pg] & 0x80 for pg in range(32, 256))
ok = ok and all(bytes(m.prgrom[h << 14:(h + 1) << 14]) == PRG[h << 14:(h + 1) << 14] for h in range(32))
comprobar(ok, 'en la SRAM: las páginas 0-31 del archivo, en su hueco; las demás fuera de la tabla')
comprobar(pathlib.Path(a.rom).read_bytes() == rom, 'la ROM de la tarjeta no cambia')

# ---- el juego en los dos modelos
d = Directo()
d.cpu.a, d.cpu.x, d.cpu.y, d.cpu.s, d.cpu.pc = m.cpu.a, m.cpu.x, m.cpu.y, m.cpu.s, m.cpu.pc
d.cpu.setp(m.cpu.p())
for campo in ('ram', 'nt', 'pal', 'oam'):
    setattr(d, campo, bytearray(getattr(m, campo)))
d.prgram[:0x2000] = m.prgram[:0x2000]
d.chr[:0x2000] = m.chr[:0x2000]
d.ppu_ctrl, d.ppu_mask, d.ppu_addr, d.ppu_latch = m.ppu_ctrl, m.ppu_mask, m.ppu_addr, m.ppu_latch
d.ppu_buf = m.ppu_buf
m.ppu_ctrl_j, m.ppu_mask_j = m.ppu_ctrl, m.ppu_mask
srm_ini = bytes(m.prgram[:0x2000])
guion = sorted(GUION)
gi = 0
distinto = None
paradas_os_mal = 0
hist = []
vig = [int(x, 0) for x in a.vigilar.split(',')] if a.vigilar else None
for cuadro in range(a.cuadros):
    while guion and guion[0][0] <= cuadro:
        m.pad = d.pad = guion.pop(0)[1]
    for _ in range(NMI):
        n = len(m.paradas)
        vbl = m.gvbl                                     # (el $2002 de aquí cambia en cada lectura: el BIT PPUSTATUS
        if not m.cpu.paso():                             # del trozo de la vuelta no cuenta como una del juego)
            break
        while len(m.paradas) != n:                       # (una página por parada: puede haber dos seguidas)
            if not os_hasta_volver():
                paradas_os_mal += 1
                break
            m.gvbl = vbl
            n = len(m.paradas)
            m.cpu.paso()                                 # la instrucción de la parada, ya con su página
        if paradas_os_mal:
            break
        if not d.cpu.paso():
            break
        if vig and cuadro >= vig[1]:
            hist.append((cuadro, m.cpu.pc, d.cpu.pc, len(m.paradas), m.ram[vig[0]], d.ram[vig[0]], hex(m.ppu_addr), hex(d.ppu_addr), m.lat, d.lat, tuple(m.r), tuple(d.r), m.cpu.x, getattr(m, "ppu_buf", None), getattr(d, "ppu_buf", None)))
            if m.ram[vig[0]] != d.ram[vig[0]]:
                print('vigilado distinto:'); [print('  ', x[0], f'{x[1]:04X} {x[2]:04X}', *x[3:]) for x in hist[-60:]]
                print('paradas', m.paradas[-6:]); sys.exit(3)
        if a.paso:
            hist.append((m.cpu.pc, len(m.paradas), m.b32(), d.b32()))
            mc, dc = m.cpu, d.cpu
            if (mc.pc, mc.a, mc.x, mc.y, mc.s, mc.p()) != (dc.pc, dc.a, dc.x, dc.y, dc.s, dc.p()):
                print('distinta:', [f'{x:04X}' for x in (mc.pc, mc.a, mc.x, mc.y, mc.s, mc.p())],
                      [f'{x:04X}' for x in (dc.pc, dc.a, dc.x, dc.y, dc.s, dc.p())], 'cuadro', cuadro)
                print([(f'{x[0]:04X}',) + x[1:] for x in hist[-30:]])
                print('paradas', m.paradas[-5:])
                sys.exit(2)
    if paradas_os_mal or m.cpu.ilegal or d.cpu.ilegal:
        distinto = (cuadro, 'la CPU se ha parado')
        break
    if m.ppu_ctrl & 0x80:
        m.cpu.nmi()
    if d.ppu_ctrl & 0x80:
        d.cpu.nmi()
    if cuadro % 60 == 59 or cuadro == a.cuadros - 1:
        im, idd = instantanea(m), instantanea(d)
        dif = [NOMBRES[k] for k in range(len(im)) if im[k] != idd[k]]
        if dif:
            distinto = (cuadro, ', '.join(dif))
            if 'RAM' in dif:
                print('       RAM distinta:', [(f'${i:03X}', m.ram[i], d.ram[i]) for i in range(0x800)
                                             if m.ram[i] != d.ram[i] and not 0x100 <= i <= 0x100 + m.cpu.s][:24], f'S=${m.cpu.s:02X}')
            break
        if cuadro % 600 == 599:
            print(f'       cuadro {cuadro + 1}: {len(m.paradas)} paradas, banco {m.b32()}, PC ${m.cpu.pc:04X} '
                  f'({time.time() - t0:.0f} s)', flush=True)
paginas = sorted(set(pg for pg, _ in m.paradas))
comprobar(distinto is None, f'{a.cuadros} cuadros: el juego con la caché va igual que sin ella '
          f'({distinto or "nada distinto"}; {len(m.paradas)} paradas, {len(paginas)} páginas pedidas)')
comprobar(not m.basura and not m.malas, f'ninguna lectura de la ROM sin su página ni con otro byte '
          f'({len(m.basura)} / {len(m.malas)} {m.malas[:3]})')
srm = bytes(m.prgram[:0x2000])
comprobar(srm != srm_ini, 'el juego ha escrito en la PRG-RAM (la partida)')

# ---- RESET y otra vez: la partida guardada vuelve
m.reset_consola()
m.correr(4_000_000, nmi_cada=9000)
comprobar(m.mapper == 0xFF and 'Zelda' in m.pantalla(), 'RESET: el menú del OS')
m.prgram[:0x2000] = bytes(0x2000)                       # (como si se hubiera borrado: tiene que volver del archivo)
r = lanzar()
comprobar(r == 'parada' and m.juego() and bytes(m.prgram[:0x2000]) == srm,
          'otra vez el juego: la PRG-RAM es la partida que había al hacer RESET (guardada en EDFC/SAVE y cargada)')
img.write_bytes(bytes(m.sd.img))
r = subprocess.run(['mdir', '-b', '-i', dest, '::EDFC/SAVE'], capture_output=True, text=True)
comprobar('Zelda III.srm' in r.stdout or 'ZELDA' in r.stdout.upper(), f'EDFC/SAVE: {r.stdout.split()}')
print(f'fallos: {fallos} ({time.time() - t0:.0f} s)')
sys.exit(1 if fallos else 0)
