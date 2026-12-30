#!/usr/bin/env python3
"""simular_c5.py --rom SMBC.nes --trabajo DIR [--os OS.BIN] [--cuadros 2400] — El MMC5 grande (117.RBF + mj_ovl.s: la caché
de bancos con la PRG en páginas de 8 KiB, y el perfil de la caché en EDFC/CACHE/<juego>.sc5) en el PC, con la ROM tal cual
(Super Mario Bros. Crossover: MMC5, 1 MiB de PRG, 1 MiB de CHR, 32 KiB de PRG-RAM, sin pila).

Arranca el OS (sin la BIOS), abre la ROM desde el menú y sigue a la CPU con un modelo del 117.RBF: los registros del MMC5 de
hdl/rtl/mapper_mmc5.v por el lado de la CPU (bancos PRG en los cuatro modos, PRG-RAM en $6000 y en las ventanas, CHR A/B,
$5105, ExRAM, multiplicador, IRQ), congelados en el modo OS y a cero con RESET; su tabla de páginas (regs 145-147; PRG de
8 KiB en los índices 0-127, CHR de 8 KiB en 128-255), los bits de uso ($5FE0-$5FEF) y la parada de hdl/rtl/n8_os_iface.v
(una lectura de la ROM con un registro en uso sin su página = JMP ($FFFC)). Al mismo tiempo corre el juego en un modelo
«directo» (el MMC5 leyendo la ROM del archivo, sin caché ni paradas) con las mismas pulsaciones del mando, la NMI en las
mismas instrucciones del juego (cada 9000; las del OS no cuentan) y la IRQ de línea en la instrucción 30 x línea del cuadro.
Comprueba:
  1. el OS manda la ROM al 117.RBF (mapper 5) y carga la PRG 0-62 y la última (127) en el hueco 63, y la CHR 0-63;
  2. el juego corre los cuadros pedidos con la caché: cada lectura de la ROM da el byte del archivo, ninguna cae en una
     ventana sin su página, y cada 60 cuadros la CPU, la RAM, la PRG-RAM, la ExRAM, las tablas de nombres y la paleta son
     las del modelo directo;
  3. EDFC/CACHE/<juego>.sc5 existe y tiene la caché de ahora (firma, tamaños y la página de cada hueco), y en EDFC/SAVE no
     hay nada (ni perfil ni partida);
  4. RESET y otra vez el juego: la caché empieza con lo del perfil (la última página en el hueco 63) y el juego vuelve a
     correr igual que sin caché, con menos paradas que la primera vez.
Desde la 1.3.0.44 también: en las paradas el OS no toca el sonido del juego. Las únicas escrituras en la APU ($4000-$4013,
$4015, $4017) desde el modo OS o desde el trozo de la pila son $4015 = $0F (el DMC parado), una por parada.
Con --perfil ARCHIVO.sc5 (bancos_a_sc5.py) la tarjeta ya lleva ese perfil en EDFC/CACHE: la primera vez la caché empieza
con él.
Desde la 1.3.0.45, con un perfil con grupos (+144): tras cada parada, todas las páginas del grupo de la que faltaba están
en la caché; las páginas fijas que se cargaron no salen nunca; el perfil que reescribe el OS conserva los grupos.
--nombre NOMBRE.nes pone la ROM con otro nombre en la tarjeta y --guion mk4 usa un mando para el Mortal Kombat 4 (Start,
elegir luchador y golpes al azar con semilla fija).
La ROM no va en el repositorio: se pasa como archivo.
"""
import argparse, os, pathlib, subprocess, sys, time

RAIZ = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / 'tools/bios'))
from maquina import Maquina, SD   # noqa: E402

p = argparse.ArgumentParser()
p.add_argument('--rom', required=True)
p.add_argument('--trabajo', required=True)
p.add_argument('--os', default=str(RAIZ / 'os/build/OS.BIN'))
p.add_argument('--cuadros', type=int, default=2400)
p.add_argument('--cuadros2', type=int, default=900, help='cuadros de la segunda vez (con el perfil)')
p.add_argument('--perfil', help='un perfil inicial (.sc5) en EDFC/CACHE antes de la primera vez')
p.add_argument('--nombre', default='Super Mario Bros. - Crossover Unl.nes', help='nombre de la ROM en la tarjeta')
p.add_argument('--guion', choices=('smbc', 'smbc1', 'smbc2', 'mk4', 'mm7', 'ssf3', 'smas'), default='smbc', help='smbc1: el primer héroe, cuanto antes')
a = p.parse_args()
t = pathlib.Path(a.trabajo)
t.mkdir(parents=True, exist_ok=True)
rom = pathlib.Path(a.rom).read_bytes()
assert rom[:4] == b'NES\x1a' and (rom[6] >> 4 | rom[7] & 0xF0) == 5, 'no es un MMC5'
PRG16, CHR8 = rom[4], rom[5]
PRG = rom[16:16 + PRG16 * 16384]
CHR = rom[16 + len(PRG):16 + len(PRG) + CHR8 * 8192]
PRG8 = PRG16 * 2
assert PRG16 > 32 or CHR8 > 64, 'la ROM tiene que pasar de 512 KiB de PRG o de CHR'
NOMBRE = a.nombre
CORTO = NOMBRE[:11]                                      # lo que se ve en el menú del OS
NMI = int(os.environ.get('C5_NMI', 9000))
# Los saltos que la FPGA sigue cuando corren en la RAM de la consola. En la Famicom ve sus datos; en la NES, no (el transceptor), y el
# JMP ($4C) no se reconoce. C5_NES=1: como en la NES; C5_NES=viejo: la NES con el 117.RBF de antes del 28-12-2026 (ninguno).
# Ojo: aquí el salto se reconoce por su opcode, no con las reglas del RTL (el fallo de r_sp de la 1.3.0.113 no se veía): eso, en tb_parada117.
# C5_ZONA=6000: sin parar en el código de la ExRAM, como el 117.RBF hasta la 1.3.0.114 (Super Mario All-Stars, guion smas).
# C5_LISTA=1 escribe cada parada (cuadro, página, vuelta, S, PPU, IRQ).
SALTOS_RAM = {'': (0x4C, 0x20, 0x60, 0x40), 'viejo': ()}.get(os.environ.get('C5_NES', ''), (0x20, 0x60, 0x40))
BAJO = int(os.environ.get('C5_ZONA', '5C00'), 16)
# el mando por cuadros del juego: (cuadro, botones) — bit 7 A, 6 B, 5 Select, 4 Start, 3 Arriba, 2 Abajo, 1 Izq., 0 Der.
GUION = [(300, 0x10), (306, 0)]
for k in range(4):                                       # en la elección del héroe: derecha k veces y A
    GUION += [(420 + 20 * k, 0x01), (426 + 20 * k, 0)]
GUION += [(560, 0x80), (566, 0)]
for k in range(400):                                     # a jugar: derecha y saltos; Start de vez en cuando (pausa)
    f = 700 + 20 * k
    GUION += [(f, 0x01 | (0x80 if k % 2 else 0) | (0x40 if k % 3 == 0 else 0)), (f + 15, 0x01)]
GUION2 = [(300, 0x10), (306, 0), (420, 0x01), (426, 0), (560, 0x80), (566, 0)] + \
         [(700 + 20 * k + d, b) for k in range(200) for d, b in ((0, 0x81), (15, 0x01))]
if a.guion in ('smbc1', 'smbc2'):                        # smbc2: el segundo héroe
    GUION = [(150, 0x10), (156, 0), (240, 0x80), (246, 0)] + ([(200, 0x01), (204, 0)] if a.guion == 'smbc2' else []) + \
            [(420 + 20 * k + d, b) for k in range(200) for d, b in ((0, 0x81), (15, 0x01))]
if a.guion == 'ssf3':                                   # Street Fighter 3: Start hasta el combate, y pelear
    GUION = [(f + q, 0x10 * (q == 0)) for f in range(200, 900, 70) for q in (0, 6)] + \
            [(f + q, (0x01, 0x81, 0x41, 0)[q // 5]) for f in range(900, 4000, 40) for q in (0, 5, 10, 15)]
if a.guion == 'smas':                                   # Super Mario All-Stars: Start hasta entrar en Super Mario Bros., y a la derecha
    GUION = [(f + q, 0x10 * (q == 0)) for f in range(300, 1300, 100) for q in (0, 6)] + \
            [(1300 + 20 * k + d, b) for k in range(200) for d, b in ((0, 0x81), (15, 0x01))]
if a.guion == 'mk4':
    import random
    def guion_mk4(semilla, n):
        r = random.Random(semilla)
        g = []
        for k in range(12):                              # Start y A hasta llegar a la elección y al combate
            g += [(200 + 90 * k, 0x10), (206 + 90 * k, 0), (240 + 90 * k, 0x80), (246 + 90 * k, 0)]
        for k in range(r.randint(0, 6)):                 # otro luchador
            g += [(1300 + 20 * k, 0x01), (1306 + 20 * k, 0)]
        g += [(1500, 0x80), (1506, 0)]
        for k in range(n):                               # a pelear: direcciones y golpes al azar; Start de vez en cuando
            f = 1600 + 12 * k
            b = r.choice((0x80, 0x40, 0xC0, 0x81, 0x41, 0x82, 0x42, 0x84, 0x44, 0x88, 0x48, 0x01, 0x02, 0x04))
            if k % 150 == 149:
                b = 0x90
            g += [(f, b), (f + 6, 0)]
        return g
    s0 = int(os.environ.get('C5_SEMILLA', 1))            # (otra pelea)
    GUION, GUION2 = guion_mk4(s0, 3000), guion_mk4(s0 + 1, 3000)
if a.guion == 'mm7':                                    # Mega Man 7: Start, Start, abajo (Burst Man), Start y a la derecha
    def guion_mm7(abajo, n):
        g = [(300, 0x10), (306, 0), (500, 0x10), (506, 0)]
        for k in range(abajo):
            g += [(700 + 30 * k, 0x04), (706 + 30 * k, 0)]
        g += [(800, 0x10), (806, 0)]
        for k in range(n):
            f = 1500 + 20 * k
            g += [(f, 0x01 | (0x80 if k % 3 == 0 else 0) | (0x40 if k % 2 else 0)), (f + 15, 0x01)]
        return g
    GUION, GUION2 = guion_mm7(1, 400), guion_mm7(1, 200)
PERFIL0 = None

edfc = t / 'edfc'
edfc.mkdir(exist_ok=True)
subprocess.run([sys.executable, '-I', str(RAIZ / 'hdl/tools/gen_maprout.py'), str(edfc / 'MAPROUT.BIN')], check=True,
               stdout=subprocess.DEVNULL)
img = t / 'c5.img'
img.unlink(missing_ok=True)
subprocess.run(['truncate', '-s', '64M', str(img)], check=True)
subprocess.run(['sfdisk', '-q', str(img)], input=b'8192,,6\n', check=True, stdout=subprocess.DEVNULL)
subprocess.run(['mkfs.fat', '-F', '16', '-s', '4', '--offset', '8192', '-n', 'N8PRUEBA', str(img),
                str((64 * 2048 - 8192) // 2)], check=True, stdout=subprocess.DEVNULL)
os.environ['MTOOLS_SKIP_CHECK'] = '1'
dest = f'{img}@@{8192 * 512}'
subprocess.run(['mmd', '-i', dest, '::EDFC', '::EDFC/MAPS'], check=True)       # sin EDFC/SAVE ni CACHE: el OS la crea
if a.perfil:
    subprocess.run(['mmd', '-i', dest, '::EDFC/CACHE'], check=True)
    subprocess.run(['mcopy', '-i', dest, a.perfil, '::EDFC/CACHE/' + NOMBRE.rsplit('.', 1)[0] + '.sc5'], check=True)
    PERFIL0 = pathlib.Path(a.perfil).read_bytes()
GRUPO = {i: PERFIL0[144 + i] for i in range(256) if PERFIL0[144 + i]} if PERFIL0 and len(PERFIL0) >= 400 else {}
NIVELES = PERFIL0[9] | PERFIL0[10] << 8 if PERFIL0 and PERFIL0[8] == ord('N') else None   # niveles_a_sc5.py
osdir = pathlib.Path(a.os).parent
for n, datos in (('EDFC/OS.BIN', pathlib.Path(a.os).read_bytes()), ('EDFC/OSX.BIN', (pathlib.Path(a.os).parent / 'OSX.BIN').read_bytes()), ('EDFC/MAPS/255.RBF', b'RBF255' + bytes(2048)),
                 ('EDFC/MAPROUT.BIN', (edfc / 'MAPROUT.BIN').read_bytes()), ('EDFC/LANG.BIN', (osdir / 'LANG.BIN').read_bytes()),
                 ('EDFC/MAPS/117.RBF', b'RBF117' + bytes(2048)), ('EDFC/NSFPLAY.BIN', (osdir / 'NSFPLAY.BIN').read_bytes()),
                 (NOMBRE, rom)):
    f = t / 'tmp.bin'
    f.write_bytes(datos)
    subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)


class MMC5:
    """La parte del juego, igual en los dos modelos (mapper_mmc5.v por el lado de la CPU)."""

    def m5_borrar(self):
        self.prg_mode, self.chr_mode, self.prot1, self.prot2, self.ex_mode = 3, 0, 1, 2, 3
        self.nt_map = self.fill_tile = self.fill_color = 0
        self.pb = [0, 0, 0, 0, 0xFF]                     # $5113-$5117
        self.ca = [0] * 8
        self.cb = [0] * 4
        self.chr_hi = self.last_bg = 0
        self.irq_line = self.irq_en = self.irq_pend = 0
        self.mul_a = self.mul_b = 0
        self.s816 = 0
        self.gvbl = 0
        if not hasattr(self, 'exram'):
            self.exram = bytearray(1024)
            self.ram5 = bytearray(0x10000)               # la PRG-RAM del juego (8 bancos de 8 KiB)

    def ventanas(self):
        """[(banco lógico de 8 KiB, es RAM)] de $8000, $A000, $C000 y $E000."""
        pb, m = self.pb, self.prg_mode
        if m == 0:
            return [((pb[4] & 0x7C) | w, False) for w in range(4)]
        lo = [((pb[2] & 0x7E) | w, not pb[2] & 0x80) for w in range(2)]
        if m == 1:
            return lo + [((pb[4] & 0x7E) | w, False) for w in range(2)]
        if m == 2:
            return lo + [(pb[3] & 0x7F, not pb[3] & 0x80), (pb[4] & 0x7F, False)]
        return [(pb[w + 1] & 0x7F, w != 3 and not pb[w + 1] & 0x80) for w in range(4)]

    def chr_regs(self):
        """[(índice 4-15, valor)] de los registros CHR en uso (como `usado` de mapper_mmc5.v)."""
        con_a = self.s816 or not self.last_bg
        con_b = self.s816 or self.last_bg
        m = self.chr_mode
        a = {0: [7], 1: [3, 7], 2: [1, 3, 5, 7]}.get(m, list(range(8)))
        b = {0: [3], 1: [3], 2: [1, 3]}.get(m, list(range(4)))
        r = []
        if con_a:
            r += [(4 + i, self.ca[i]) for i in a]
        if con_b:
            r += [(12 + i, self.cb[i]) for i in b]
        return r

    def chr_pag(self, v):
        """Página de 8 KiB de un valor de registro CHR según el modo."""
        return (v >> (0, 1, 2, 3)[self.chr_mode]) & 0x7F

    def chr_log(self, a):
        """Dirección CHR lógica (en la CHR del archivo) de una lectura de la PPU por $2007 ($0000-$1FFF)."""
        regs = self.cb if self.last_bg else self.ca
        m = self.chr_mode
        if self.last_bg:
            if m in (0, 1):
                v = regs[3]
            elif m == 2:
                v = regs[3] if a & 0x800 else regs[1]
            else:
                v = regs[(a >> 10) & 3]
        else:
            v = (regs[7], regs[7] if a & 0x1000 else regs[3], regs[((a >> 11) & 3) * 2 + 1], regs[(a >> 10) & 7])[m]
        sz = (0x2000, 0x1000, 0x800, 0x400)[m]
        return (v * sz + (a & (sz - 1))) % max(len(CHR), 1)

    def ram_rd(self, b, a):
        return self.ram5[((b & 7) << 13) | (a & 0x1FFF)]

    def ram_wr(self, b, a, v):
        if self.prot1 == 2 and self.prot2 == 1:
            self.ram5[((b & 7) << 13) | (a & 0x1FFF)] = v

    def g_rd(self, a):
        """Lectura del juego que no es de la ROM; None = la de Maquina."""
        if 0x5000 <= a < 0x6000:
            if a == 0x5204:
                v = self.irq_pend << 7 | 0x40
                self.irq_pend = 0
                return v
            if a == 0x5205:
                return (self.mul_a * self.mul_b) & 0xFF
            if a == 0x5206:
                return (self.mul_a * self.mul_b) >> 8
            if a >= 0x5C00 and self.ex_mode >= 2:
                return self.exram[a & 0x3FF]
            return a >> 8
        if 0x6000 <= a < 0x8000:
            return self.ram_rd(self.pb[0], a)
        if a >= 0x8000:
            b, ram = self.ventanas()[(a >> 13) & 3]
            if ram:
                return self.ram_rd(b, a)
            return None
        if 0x2000 <= a < 0x4000:
            if a & 7 == 2:
                self.gvbl ^= 1
                self.ppu_latch = 0
                return 0xC0 if self.gvbl else 0x00
            if a & 7 == 7:
                v = self._ppu_rd(self.ppu_addr)
                if self.ppu_addr < 0x3F00:
                    v, self.ppu_buf = self.ppu_buf, v
                self._ppu_inc()
                return v
        return None

    def g_wr(self, a, v):
        """Escritura del juego; True = hecha aquí."""
        if 0x2000 <= a < 0x4000 and a & 7 == 0:
            self.s816 = (v >> 5) & 1
            return False
        if 0x5000 <= a < 0x6000:
            r = a & 0xFFF
            if r == 0x100: self.prg_mode = v & 3
            elif r == 0x101: self.chr_mode = v & 3
            elif r == 0x102: self.prot1 = v & 3
            elif r == 0x103: self.prot2 = v & 3
            elif r == 0x104: self.ex_mode = v & 3
            elif r == 0x105: self.nt_map = v
            elif r == 0x106: self.fill_tile = v
            elif r == 0x107: self.fill_color = v & 3
            elif 0x113 <= r <= 0x117: self.pb[r - 0x113] = v
            elif 0x120 <= r <= 0x127: self.ca[r - 0x120] = self.chr_hi << 8 | v; self.last_bg = 0
            elif 0x128 <= r <= 0x12B: self.cb[r - 0x128] = self.chr_hi << 8 | v; self.last_bg = 1
            elif r == 0x130: self.chr_hi = v & 3
            elif r == 0x203: self.irq_line = v
            elif r == 0x204: self.irq_en = v >> 7
            elif r == 0x205: self.mul_a = v
            elif r == 0x206: self.mul_b = v
            elif r >= 0xC00 and self.ex_mode != 3:
                self.exram[r & 0x3FF] = v if self.ex_mode >= 2 else 0
            return True
        if 0x6000 <= a < 0x8000:
            self.ram_wr(self.pb[0], a, v)
            return True
        if a >= 0x8000:
            b, ram = self.ventanas()[(a >> 13) & 3]
            if ram:
                self.ram_wr(b, a, v)
            return True
        return False

    def nt_dir(self, a):
        """(donde, índice) de una dirección $2000-$2FFF según $5105: 'c' CIRAM, 'e' ExRAM, 'f' fill."""
        f = (self.nt_map >> (2 * ((a >> 10) & 3))) & 3
        if f < 2:
            return 'c', (f << 10) | (a & 0x3FF)
        return ('e' if f == 2 else 'f'), a & 0x3FF

    def nt_rd(self, a):
        d, i = self.nt_dir(a)
        if d == 'c':
            return self.nt[i]
        if d == 'e':
            return self.exram[i] if self.ex_mode < 2 else 0
        return self.fill_tile if (i & 0x3FF) < 0x3C0 else self.fill_color * 0x55

    def nt_wr(self, a, v):
        d, i = self.nt_dir(a)
        if d == 'c':
            self.nt[i] = v
        elif d == 'e' and self.ex_mode < 2:
            self.exram[i] = v

    def irq_linea(self, n):
        """Instrucción n del cuadro: la IRQ de línea (aprox. 30 instrucciones por línea)."""
        if self.irq_line and 0 < self.irq_line < 240 and n == 30 * self.irq_line:
            self.irq_pend = 1
        if self.irq_pend and self.irq_en and not self.cpu.i:
            c = self.cpu
            c.push(c.pc >> 8); c.push(c.pc & 0xFF); c.push(c.p(0)); c.i = 1
            c.pc = c.rd16(0xFFFE)


class N8(Maquina, MMC5):
    ROJO = True

    def __init__(self, *k, **kw):
        self.ncfg = 0
        super().__init__(*k, **kw)
        self.hi = self.hi_pend = 0
        self.tabla = bytearray(256)
        self.c_idx = 0
        self.pend = 0
        self.paradas = []          # (página pedida, dirección de vuelta)
        self.apu_os = []           # escrituras en la APU desde el modo OS o desde el trozo de la pila (dirección, dato)
        self.basura = []           # lecturas de la ROM de una ventana sin su página
        self.malas = []            # lecturas de la ROM con un byte que no es el del archivo
        self.borrar()

    def borrar(self):
        self.m5_borrar()
        self.vs = 0
        self.vuelta = 0
        self.refs = 0

    def uso(self):
        """Los huecos en uso ahora (bits 0-63 PRG, 64-127 CHR)."""
        r = 0
        for b, ram in self.ventanas():
            if not ram and self.tabla[b] & 0x80:
                r |= 1 << (self.tabla[b] & 0x3F)
        for _, v in self.chr_regs():
            t_ = self.tabla[0x80 | self.chr_pag(v)]
            if t_ & 0x80:
                r |= 1 << (64 + (t_ & 0x3F))
        return r

    def faltan(self):
        """Índices (0-3 ventanas PRG, 4-15 registros CHR) en uso sin su página, con la página."""
        f = []
        for w, (b, ram) in enumerate(self.ventanas()):
            if not ram and not self.tabla[b] & 0x80:
                f.append((w, b))
        for i, v in self.chr_regs():
            pg = 0x80 | self.chr_pag(v)
            if not self.tabla[pg] & 0x80:
                f.append((i, pg))
        return sorted(f)

    def rbf117(self):
        return bool(self.fpga_cfgs) and bytes(self.fpga_cfgs[-1][:6]) == b'RBF117' and not self.configurando

    def juego(self):
        return self.mapper == 5 and self.hi == 0 and self.bios_off() and self.rbf117()

    def al_os_mj(self):
        self.mapper = 0xFF
        self.hi = self.hi_pend = 0
        self.fpga[142] = self.fpga[143] = 0xFF

    def _ppu_rd(self, a):
        if self.juego() and 0x2000 <= a < 0x3F00:
            return self.nt_rd(a & 0x2FFF)
        if self.juego() and a < 0x2000:
            lg = self.chr_log(a)
            t_ = self.tabla[0x80 | (lg >> 13)]
            return self.chr[((t_ & 0x3F) << 13) | (lg & 0x1FFF)] if t_ & 0x80 else 0xFF
        return super()._ppu_rd(a)

    def _ppu_wr(self, a, v):
        if self.juego() and 0x2000 <= a < 0x3F00:
            return self.nt_wr(a & 0x2FFF, v)
        if self.juego() and a < 0x2000:
            return                                       # CHR-ROM
        return super()._ppu_wr(a, v)

    # Dónde puede parar el 117.RBF (n8_os_iface.v, c_op): solo en la lectura de un opcode que siga a una escritura que no es de la pila ni de
    # $2004, a un vector, a un JMP/JSR/RTS que corre en la RAM o a la vuelta del OS. En otra lectura el juego sigue, con lo que haya en
    # el hueco: se apunta en `tarde` (instrucción anterior, dirección). Con C5_LIBRE=1, como antes: para en cualquier lectura.
    seg, op_leer, ult_e, ant = True, False, None, 0
    tarde = ()

    def segura(self, a):
        if os.environ.get('C5_LIBRE') or self.op_1 and self.seg:
            return True
        if len(self.tarde) < 40:
            self.tarde += ((self.ant, a, 'opcode' if self.op_1 else 'dato'),)
        return False

    op_1 = False
    camino = __import__('collections').deque(maxlen=48)      # los últimos PC del juego fuera de la RAM

    def paso_c5(self, paso):
        pc, juego = self.cpu.pc, self.juego()
        self.op_leer, self.ult_e = True, None
        op = self.ram[pc & 0x7FF] if pc < 0x2000 else None
        if juego and pc >= 0x2000:
            self.ant = pc
            if not self.camino or self.camino[-1] != pc:
                self.camino.append(pc)
        elif juego:
            self.ant = pc | op << 16
        v = paso()
        e = self.ult_e
        self.seg = not juego or op in SALTOS_RAM or e is not None and e >> 8 != 1 and not (0x2000 <= e < 0x4000 and e & 7 == 4)
        return v

    def rd(self, a):
        self.op_1, self.op_leer = self.op_leer, False
        if a >= 0xFFFA:
            self.seg = True
        return self.rd_c5(a)

    def rd_c5(self, a):
        if self.juego():
            if self.vs and a >= BAJO:
                v = 0xFC if self.vs == 2 else 0xFF
                if self.vs == 3:
                    self.vs = 0
                    self.pend, self.vuelta = self.vuelta, 0
                    self.al_os_mj()
                else:
                    self.vs = 3
                return v
            if BAJO <= a < 0x8000 and self.op_1 and self.seg:       # código en la WRAM o en la ExRAM: también es un opcode seguro
                f = self.faltan()
                if f:
                    self.pc_ret, self.pedido = a, f[0][1]
                    self.vuelta, self.vs = 1, 2
                    self.paradas.append((self.pedido, a))
                    return 0x6C
            if a >= 0x8000:
                b, ram = self.ventanas()[(a >> 13) & 3]
                if ram:
                    return self.ram_rd(b, a)
                f = self.faltan()
                if f and a < 0xFFFA and self.segura(a):
                    self.pc_ret = a
                    self.pedido = f[0][1]
                    self.vuelta, self.vs = 1, 2
                    self.paradas.append((self.pedido, a))
                    return 0x6C
                if not self.tabla[b] & 0x80:
                    if not self.basura:
                        print('       primera lectura sin su página:', f'${a:04X}', 'ventanas', self.ventanas(), 'camino',
                              ' '.join(f'{x:04X}' for x in self.camino), flush=True)
                    self.basura.append((self.cpu.pc, a))
                    return 0xFF
                hueco = self.tabla[b] & 0x3F
                v = self.prgrom[(hueco << 13) | (a & 0x1FFF)]
                if v != PRG[((b % PRG8) << 13) | (a & 0x1FFF)] and len(self.malas) < 20:
                    self.malas.append((self.cpu.pc, a, b, hueco))
                return v
            v = self.g_rd(a)
            return super().rd(a) if v is None else v
        if self.mapper == 0xFF and self.rbf117() and 0x5FE0 <= a <= 0x5FFF:
            if a < 0x5FF0:
                return ((self.refs | self.uso()) >> (8 * (a & 15))) & 0xFF
            if a < 0x5FF8:                                  # (ss_ven: desde los save states de los grandes, aquí PPUCTRL y PPUMASK)
                return {0x5FF0: self.ppu_ctrl_j, 0x5FF1: self.ppu_mask_j, 0x5FF4: 0x80 if self.pend else 0,
                        0x5FF5: self.pedido, 0x5FF7: self.fpga.get(149, 0) & 1}.get(a, 0)
            if a >= 0x5FF8:
                pc = self.pc_ret
                return [0x4D if self.pend else 0, self.pedido, self.ppu_ctrl_j, self.ppu_mask_j, 0,
                        pc & 0xFF, pc >> 8, 0][a - 0x5FF8]
        return super().rd(a)

    def wr(self, a, v):
        self.ult_e = a
        if 0x4000 <= a <= 0x4017 and a not in (0x4014, 0x4016) and (not self.juego() or 0x100 <= self.cpu.pc < 0x200):
            self.apu_os.append((a, v))
        if self.juego():
            if 0x2000 <= a < 0x4000:
                if a & 7 == 0:
                    self.ppu_ctrl_j = v
                elif a & 7 == 1:
                    self.ppu_mask_j = v
            if 0x5000 <= a < 0x6000:
                self.refs |= self.uso()                  # (los bits de uso: lo que estuvo en uso antes del cambio)
            if self.g_wr(a, v):
                return
            super().wr(a, v)
            return
        if a == 0x4401 and self.mapper == 0xFF and self.rbf117() and not self.configurando:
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


class Directo(Maquina, MMC5):
    """El juego sin el N8: el MMC5 lee la ROM del archivo."""

    def __init__(self):
        super().__init__(bytes(0x4000), SD(bytes(512)))
        self.m5_borrar()

    def _ppu_rd(self, a):
        if 0x2000 <= a < 0x3F00:
            return self.nt_rd(a & 0x2FFF)
        if a < 0x2000:
            return CHR[self.chr_log(a)]
        return super()._ppu_rd(a)

    def _ppu_wr(self, a, v):
        if 0x2000 <= a < 0x3F00:
            return self.nt_wr(a & 0x2FFF, v)
        if a < 0x2000:
            return
        return super()._ppu_wr(a, v)

    def rd(self, a):
        if a >= 0x8000:
            b, ram = self.ventanas()[(a >> 13) & 3]
            if not ram:
                return PRG[((b % PRG8) << 13) | (a & 0x1FFF)]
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
m.cpu.paso = lambda p=m.cpu.paso: m.paso_c5(p)
if os.environ.get('C5_TRAZA'):                            # un anillo con los últimos PC (y la pila) para ver dónde se pierde el OS
    import collections
    TRAZA = collections.deque(maxlen=int(os.environ['C5_TRAZA']))
    _paso = m.cpu.paso
    def _paso_traza():
        TRAZA.append((m.cpu.pc, m.cpu.s))
        return _paso()
    m.cpu.paso = _paso_traza
osbin = pathlib.Path(a.os).read_bytes()
m.prgram[0x20000 - len(osbin):0x20000] = osbin
m.cpld[9] = 1
m.cpu.reset()
m.correr(2_500_000, nmi_cada=9000)


def toca(b, antes=20_000, despues=40_000):
    m.pad = b; m.correr(antes, nmi_cada=9000); m.pad = 0; m.correr(despues, nmi_cada=9000)


def en_rom():
    return any(len(l) > 3 and l[2] == '▶' and CORTO in l for l in m.pantalla().split('\n'))


def lanzar():
    for _ in range(8):
        if en_rom():
            break
        toca(0x04)
    m.pad = 0x80
    for _ in range(int(os.environ.get("C5_TROZOS", "80"))):   # (hasta 400 millones de instrucciones, a trozos)
        r = m.correr(5_000_000, lambda m: m.juego(), nmi_cada=9000)
        if r != 'limite':
            break
    m.pad = 0
    if r != 'parada':
        print(m.pantalla(), f'PC ${m.cpu.pc:04X}', m.sd.log[-4:])
    return r


def os_hasta_volver():
    """Tras una parada: el OS carga la página y vuelve al juego (a la dirección de la parada)."""
    previo = list(TRAZA)[-14:] if os.environ.get('C5_TRAZA') else []
    r = m.correr(50_000_000, lambda m: m.juego() and m.cpu.pc == m.pc_ret and not m.vs, nmi_cada=9000)
    if r != 'parada' and previo:
        print('       antes de la parada:', ' '.join(f'{x:04X}/{y:02X}' for x, y in previo))
    if r != 'parada':
        print('       os_hasta_volver:', r, 'PC', hex(m.cpu.pc), 'pc_ret', hex(m.pc_ret), 'vs', m.vs, 'juego', m.juego(), 'ilegal', m.cpu.ilegal, 'S', hex(m.cpu.s), 'mapper', m.mapper, 'hi', m.hi, 'bios_off', m.bios_off(), 'rbf117', m.rbf117())
    return r == 'parada'


def instantanea(x):
    c = x.cpu
    s = c.s
    ram = bytes(x.ram[:0x100]) + bytes(x.ram[0x100 + s + 1:0x200]) + bytes(x.ram[0x200:0x800])
    return ((c.a, c.x, c.y, c.s, c.p(), c.pc), ram, bytes(x.ram5), bytes(x.exram), bytes(x.nt), bytes(x.pal), bytes(x.oam),
            (x.prg_mode, x.chr_mode, tuple(x.pb), tuple(x.ca), tuple(x.cb), x.nt_map, x.ex_mode),
            x.ppu_ctrl & 0xFC, x.ppu_mask, x.ppu_buf)


NOMBRES = ('CPU', 'RAM', 'PRG-RAM', 'ExRAM', 'tablas de nombres', 'paleta', 'OAM', 'registros', 'PPUCTRL', 'PPUMASK',
           'búfer de $2007')


def huecos():
    """La página de cada hueco según la tabla del modelo: (PRG[64], CHR[64]), None = ninguna."""
    pr, ch = [None] * 64, [None] * 64
    for i in range(256):
        if m.tabla[i] & 0x80:
            (ch if i & 0x80 else pr)[m.tabla[i] & 0x3F] = i & 0x7F
    return pr, ch


GR = {'paradas': 0, 'cargadas': 0, 'mal': [], 'fijas_fuera': [], 'fijas': set(), 'niveles': set(), 'saltadas': 0}


def grupos_bien(pg):
    """Tras una parada con grupos: el grupo entero de la página pedida está; ninguna fija cargada ha salido."""
    pr, ch = huecos()
    esta = set(x for x in pr if x is not None) | set(0x80 | x for x in ch if x is not None)
    GR['paradas'] += 1
    gid = GRUPO.get(pg, 0) & 0x7F
    if NIVELES:                                          # 1.3.0.60, perfil por niveles: el grupo es el del nivel
        v = m.ram[NIVELES]
        gid = v + 1 if v < 0x7E else 0
        GR['niveles'].add(v)
    if gid:
        falta = [q for q, v in GRUPO.items() if v & 0x7F == gid and q not in esta]
        if falta and NIVELES:                            # 1.3.0.61: sin hueco libre, las del nivel se quedan sin cargar
            GR['saltadas'] += len(falta)
        elif falta:
            GR['mal'].append((pg, falta))
    fuera = [q for q in GR['fijas'] if q not in esta]
    if fuera:
        GR['fijas_fuera'].append((pg, fuera))
    GR['fijas'] |= {q for q, v in GRUPO.items() if v & 0x80 and q in esta}


HIST = []
DIFS = []


def jugar(cuadros, guion):
    """El juego en los dos modelos. Devuelve (lo distinto o None, paradas)."""
    d = Directo()
    d.cpu.a, d.cpu.x, d.cpu.y, d.cpu.s, d.cpu.pc = m.cpu.a, m.cpu.x, m.cpu.y, m.cpu.s, m.cpu.pc
    d.cpu.setp(m.cpu.p())
    for campo in ('ram', 'nt', 'pal', 'oam', 'ram5', 'exram'):
        setattr(d, campo, bytearray(getattr(m, campo)))
    d.ppu_ctrl, d.ppu_mask, d.ppu_addr, d.ppu_latch = m.ppu_ctrl, m.ppu_mask, m.ppu_addr, m.ppu_latch
    d.ppu_buf = m.ppu_buf
    m.ppu_ctrl_j, m.ppu_mask_j = m.ppu_ctrl, m.ppu_mask
    n0 = len(m.paradas)
    m.apu_os.clear()
    guion = sorted(guion)
    distinto = None
    mal = 0
    for cuadro in range(cuadros):
        while guion and guion[0][0] <= cuadro:
            m.pad = d.pad = guion.pop(0)[1]
        for k in range(NMI):
            n = len(m.paradas)
            vbl = m.gvbl
            if not m.cpu.paso():
                break
            while len(m.paradas) != n:
                if os.environ.get('C5_LISTA'):
                    pg, pc = m.paradas[-1]
                    print(f'       parada {len(m.paradas)}: cuadro {cuadro}.{k}, pagina {pg:02X}, vuelve a ${pc:04X}, anterior {m.ant:X}, S {m.cpu.s:02X}, '
                          f'NMI {m.ppu_ctrl_j >> 7}, PPUMASK {m.ppu_mask_j:02X}, ExRAM {m.ex_mode}, irq {m.irq_line}/{m.irq_en}, RAM $0100 {bytes(m.ram[0x100:0x1A0]).hex()}', flush=True)
                if not os_hasta_volver():
                    mal += 1
                    break
                if GRUPO:
                    grupos_bien(m.paradas[-1][0])
                m.gvbl = vbl
                n = len(m.paradas)
                m.cpu.paso()
            if mal or not d.cpu.paso():
                break
            if os.environ.get('C5_LOCK') and m.cpu.pc != d.cpu.pc:
                print('       PC distinto: m', hex(m.cpu.pc), 'd', hex(d.cpu.pc), 'cuadro', cuadro, 'k', k, 'hist', [(hex(a), hex(b)) for a, b in HIST[-8:]],
                      'paradas', [(hex(x), hex(y)) for x, y in m.paradas[-2:]], 'regs m', m.cpu.a, m.cpu.x, m.cpu.y, m.cpu.s, 'd', d.cpu.a, d.cpu.x, d.cpu.y, d.cpu.s)
                mal = 1
                break
            HIST.append((m.cpu.pc, d.cpu.pc))
            if len(HIST) > 4096:
                del HIST[:2048]
            m.irq_linea(k)
            d.irq_linea(k)
        if mal or m.cpu.ilegal or d.cpu.ilegal:
            distinto = (cuadro, f'la CPU se ha parado ({mal} vueltas mal, {m.cpu.ilegal}, {d.cpu.ilegal})')
            dd = [i for i in range(len(m.ram5)) if m.ram5[i] != d.ram5[i]]
            print('       PRG-RAM distinta en', len(dd), 'bytes:', [hex(i) for i in dd[:16]])
            dr = [i for i in range(0x800) if m.ram[i] != d.ram[i]]
            print('       RAM distinta en', len(dr), 'bytes:', [hex(i) for i in dr[:16]])
            if os.environ.get('C5_TRAZA'):
                print('       traza (PC, S):', ' '.join(f'{x:04X}/{y:02X}' for x, y in list(TRAZA)))
            print('       malas', m.malas[:4], 'basura', m.basura[:4], 'irq', m.irq_pend, m.irq_en, d.irq_pend, d.irq_en)
            print('       últimas paradas (página, PC):', [(hex(x), hex(y)) for x, y in m.paradas[-4:]], f'PC ${m.cpu.pc:04X}')
            break
        if m.ppu_ctrl & 0x80:
            m.cpu.nmi()
        if d.ppu_ctrl & 0x80:
            d.cpu.nmi()
        if cuadro % 60 == 59 or cuadro == cuadros - 1:
            im, idd = instantanea(m), instantanea(d)
            dif = [NOMBRES[k] for k in range(len(im)) if im[k] != idd[k]]
            if dif:
                if os.environ.get('C5_SEGUIR'):
                    DIFS.append((cuadro, ', '.join(dif), len([i for i in range(len(m.nt)) if m.nt[i] != d.nt[i]]), len(m.paradas) - n0))
                    continue
                distinto = (cuadro, ', '.join(dif))
                dn = [i for i in range(len(m.nt)) if m.nt[i] != d.nt[i]]
                print('       NT distinta en', len(dn), [hex(i) for i in dn[:8]], 'paradas', [(hex(x), hex(y)) for x, y in m.paradas[-3:]],
                      'ppu_addr', hex(m.ppu_addr), hex(d.ppu_addr), 'latch', m.ppu_latch, d.ppu_latch, 'ctrl', hex(m.ppu_ctrl), hex(d.ppu_ctrl))
                break
        if cuadro % 300 == 299:
            print(f'       cuadro {cuadro + 1}: {len(m.paradas) - n0} paradas, PC ${m.cpu.pc:04X} '
                  f'({time.time() - t0:.0f} s)', flush=True)
    if GRUPO:
        comprobar(not GR['mal'] and not GR['fijas_fuera'],
                  f'los grupos: tras {GR["paradas"]} paradas, cada grupo entero ({GR["saltadas"]} del nivel sin hueco) y ninguna fija fuera '
                  f'({GR["mal"][:3]} / {GR["fijas_fuera"][:3]})')
    apu = [x for x in m.apu_os if x != (0x4015, 0x0F)]
    comprobar(not apu and len(m.apu_os) == len(m.paradas) - n0,
              f'el sonido en las paradas: {len(m.apu_os) - len(apu)} escrituras $4015 = $0F en {len(m.paradas) - n0} '
              f'paradas; '
              f'otras: {len(apu)} {[(hex(d), hex(v)) for d, v in apu[:6]]}')
    if DIFS:
        print('       diferencias en los puntos de control:', DIFS)
    return distinto, len(m.paradas) - n0


comprobar(CORTO in m.pantalla(), 'el menú del OS enseña la ROM')
t0 = time.time()
r = lanzar()
comprobar(r == 'parada' and m.juego(), f'lanzado con el 117.RBF: mapper {m.mapper} ({r})')
pr, ch = huecos()
if a.perfil:
    esp_pr = [x if x != 0xFF else None for x in PERFIL0[16:80]]
    esp_ch = [x & 0x7F if x != 0xFF else None for x in PERFIL0[80:144]]
    comprobar(pr == esp_pr and ch == esp_ch, f'la tabla: la del perfil inicial ({a.perfil})')
else:
    comprobar(pr == list(range(63)) + [PRG8 - 1] and ch == list(range(64)),
              f'la tabla: la PRG 0-62 y la {PRG8 - 1} en el hueco 63, la CHR 0-63 (sin perfil)')
ok = all(pr[h] is None or bytes(m.prgrom[h << 13:(h + 1) << 13]) == PRG[pr[h] << 13:(pr[h] + 1) << 13] for h in range(64))
ok = ok and all(ch[h] is None or bytes(m.chr[h << 13:(h + 1) << 13]) == CHR[ch[h] << 13:(ch[h] + 1) << 13]
                for h in range(64))
comprobar(ok, 'en la SRAM: cada hueco con su página del archivo')
dist, par1 = jugar(a.cuadros, GUION)
paginas = sorted(set(pg for pg, _ in m.paradas))
comprobar(dist is None, f'{a.cuadros} cuadros: el juego con la caché va igual que sin ella '
          f'({dist or "nada distinto"}; {par1} paradas, {len(paginas)} páginas pedidas)')
comprobar(not m.basura and not m.malas, f'ninguna lectura de la ROM sin su página ni con otro byte '
          f'({len(m.basura)} / {len(m.malas)} {m.malas[:3]})')
print('       falta que la FPGA no puede parar todavía (instrucción anterior, lectura):', len(m.tarde), [(hex(x), hex(y), t) for x, y, t in m.tarde[:12]])
pr1, ch1 = huecos()

# ---- el perfil en la tarjeta
img.write_bytes(bytes(m.sd.img))
r = subprocess.run(['mdir', '-b', '-i', dest, '::EDFC/CACHE'], capture_output=True, text=True)
sc5 = [l for l in r.stdout.split('\n') if l.lower().endswith('.sc5')]
comprobar(len(sc5) == 1 and NOMBRE.rsplit('.', 1)[0][-8:].lower() in sc5[0].lower(), f'EDFC/CACHE: {[l.split("/")[-1] for l in r.stdout.split(chr(10)) if l]}')
r = subprocess.run(['mdir', '-b', '-i', dest, '::EDFC/SAVE'], capture_output=True, text=True)
save = [l for l in r.stdout.split('\n') if l.lower().endswith(('.srm', '.sc5'))]
comprobar(not save, f'EDFC/SAVE sin perfil ni partida (sin pila): {save}')
if sc5:
    f = t / 'perfil.sc5'
    subprocess.run(['mcopy', '-o', '-i', dest, '::' + sc5[0].split('::')[-1].lstrip('/'), str(f)], check=True)
    pf = f.read_bytes()
    esperado = [x if x is not None else 0xFF for x in pr1] + [0x80 | x if x is not None else 0xFF for x in ch1]
    comprobar(pf[:4] == b'N8C5' and pf[4] == PRG16 and pf[5] == CHR8 and list(pf[16:144]) == esperado,
              f'el perfil: firma, tamaños y la página de cada hueco de la caché de ahora ({len(pf)} bytes)')
    if PERFIL0 and NIVELES:
        cambios = [(i, PERFIL0[144 + i], pf[144 + i]) for i in range(256) if pf[144 + i] != PERFIL0[144 + i]]
        aprendidas = [(i, x, y) for i, x, y in cambios if (x == 0 and y & 0x7F == y and y - 1 in GR['niveles'])
                      or (x and not x & 0x80 and y == x | 0x80)]
        comprobar(pf[8:11] == PERFIL0[8:11] and pf[400:512] == PERFIL0[400:512] and cambios == aprendidas,
                  f'el perfil por niveles: la clave se queda y solo cambian las páginas aprendidas '
                  f'({len(aprendidas)}: {[(hex(i), y) for i, _, y in aprendidas[:8]]}; niveles vistos {sorted(GR["niveles"])})')
    elif PERFIL0:
        comprobar(pf[144:512] == PERFIL0[144:512], 'el perfil reescrito conserva los grupos (+144)')
comprobar(pathlib.Path(a.rom).read_bytes() == rom, 'la ROM de la tarjeta no cambia')

# ---- RESET y otra vez: la caché empieza con el perfil (con el mando suelto, como una persona)
m.pad = 0
m.reset_consola()
m.correr(4_000_000, nmi_cada=9000)
comprobar(m.mapper == 0xFF and CORTO in m.pantalla(), 'RESET: el menú del OS')
r = lanzar()
comprobar(r == 'parada' and m.juego(), 'otra vez el juego')
pr2, ch2 = huecos()
comprobar(pr2[:63] == [x if x != PRG8 - 1 else None for x in pr1[:63]] and pr2[63] == PRG8 - 1 and ch2 == ch1,
          'la caché empieza con lo del perfil (la última página en el hueco 63)')
ok = all(pr2[h] is None or bytes(m.prgrom[h << 13:(h + 1) << 13]) == PRG[pr2[h] << 13:(pr2[h] + 1) << 13]
         for h in range(64))
ok = ok and all(ch2[h] is None or bytes(m.chr[h << 13:(h + 1) << 13]) == CHR[ch2[h] << 13:(ch2[h] + 1) << 13]
                for h in range(64))
comprobar(ok, 'en la SRAM: cada hueco con su página del archivo')
m.basura.clear(); m.malas.clear()
dist, par2 = jugar(a.cuadros2, GUION2)
comprobar(dist is None and not m.basura and not m.malas,
          f'{a.cuadros2} cuadros con el perfil: igual que sin caché ({dist or "nada distinto"})')
if a.perfil:
    comprobar(par2 <= par1, f'con el perfil guardado, no más paradas: {par2} (la primera vez, con el inicial, {par1})')
else:
    comprobar(par2 < par1, f'con el perfil, menos paradas: {par2} (la primera vez, {par1})')
print(f'fallos: {fallos} ({time.time() - t0:.0f} s)')
sys.exit(1 if fallos else 0)
