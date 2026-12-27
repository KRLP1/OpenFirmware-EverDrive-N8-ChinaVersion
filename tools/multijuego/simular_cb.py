#!/usr/bin/env python3
"""simular_cb.py --rom POCKET.nes --trabajo DIR [--os OS.BIN] [--juegos 0,1,7] — El multijuego COOLBOY (111.RBF +
mj_ovl.s) en el PC, con la ROM ya convertida por unif_a_nes.py (NES 2.0, mapper 268, hasta 32 MiB).

Arranca el OS (sin la BIOS, como simular_mj.py), abre la ROM desde el menú y sigue a la CPU con un modelo del 111.RBF:
el COOLBOY de hdl/rtl/mapper_coolboy.v con MJ = 1 (el banco de 12 bits de Mesen2; registros congelados en el modo OS y
borrados con RESET) y el multijuego de hdl/rtl/n8_os_iface.v (trozo del reg 144; una lectura de otro trozo = JMP ($FFFC)
y vuelta al OS; la petición desde la RAM: $5FF2/$5FF3 = vuelta, $5FF1 = el trozo de $8000, modo OS en esa escritura).
Para cada juego elegido (el cursor del menú de la ROM está en $074B; Start lo lanza) comprueba:
  1. el lanzador pide el trozo de los gráficos desde la RAM y el OS vuelve a la RAM con la RAM y los registros intactos;
  2. el salto al juego es una falta normal (opcode) y el OS carga el trozo del juego;
  3. el juego corre sin más vueltas, con los trozos que da el modelo de referencia (sin el N8) para ese juego;
  4. RESET: el menú del OS, sin nada pendiente.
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
p.add_argument('--juegos', default='0,1,7')
p.add_argument('--esperado', default='0:63/31,1:36/3,7:43/10',
               help='juego:trozo de los gráficos/trozo del juego (del modelo de referencia, sin el N8)')
a = p.parse_args()
t = pathlib.Path(a.trabajo)
t.mkdir(parents=True, exist_ok=True)
rom = pathlib.Path(a.rom).read_bytes()
n16 = rom[4] | (rom[9] & 0x0F) << 8
PRG = rom[16:16 + n16 * 16384]
NOMBRE = 'Pocket Games.nes'
RBF111 = b'RBF111' + bytes(range(256)) * 8
ESPERADO = {int(j): tuple(int(x) for x in v.split('/')) for j, v in (e.split(':') for e in a.esperado.split(','))}

edfc = t / 'edfc'
edfc.mkdir(exist_ok=True)
shutil.copy(a.os, edfc / 'OS.BIN')
if (pathlib.Path(a.os).parent / 'OSX.BIN').exists():   # las ranuras $80 y $81 (1.3.0.59)
    shutil.copy(pathlib.Path(a.os).parent / 'OSX.BIN', edfc / 'OSX.BIN')
(edfc / '255.RBF').write_bytes(b'RBF255' + bytes(2048))
shutil.copy(pathlib.Path(a.os).parent / 'LANG.BIN', edfc / 'LANG.BIN')
subprocess.run([sys.executable, '-I', str(RAIZ / 'hdl/tools/gen_maprout.py'), str(edfc / 'MAPROUT.BIN')], check=True,
               stdout=subprocess.DEVNULL)
# La tarjeta: como tools/bios/hacer_sd.sh, pero FAT16 con clústeres de 2 KiB (los de 512 bytes de mkfs.fat para 80 MiB en
# FAT32 harían un tramo de 65537 clústeres con la ROM de 32 MiB: más de lo que cuenta tramo_sig; las tarjetas de verdad
# usan clústeres de 4 KiB o más).
img = t / 'cb.img'
img.unlink(missing_ok=True)
subprocess.run(['truncate', '-s', '80M', str(img)], check=True)
subprocess.run(['sfdisk', '-q', str(img)], input=b'8192,,6\n', check=True, stdout=subprocess.DEVNULL)
subprocess.run(['mkfs.fat', '-F', '16', '-s', '4', '--offset', '8192', '-n', 'N8PRUEBA', str(img), str((80 * 2048 - 8192) // 2)],
               check=True, stdout=subprocess.DEVNULL)
os.environ['MTOOLS_SKIP_CHECK'] = '1'
dest = f'{img}@@{8192 * 512}'
subprocess.run(['mmd', '-i', dest, '::EDFC', '::EDFC/MAPS', '::EDFC/SAVE'], check=True)
for n, datos in (('EDFC/OS.BIN', (edfc / 'OS.BIN').read_bytes()), ('EDFC/OSX.BIN', (pathlib.Path(a.os).parent / 'OSX.BIN').read_bytes()), ('EDFC/MAPS/255.RBF', (edfc / '255.RBF').read_bytes()),
                 ('EDFC/MAPROUT.BIN', (edfc / 'MAPROUT.BIN').read_bytes()), ('EDFC/LANG.BIN', (edfc / 'LANG.BIN').read_bytes()),
                 ('EDFC/MAPS/111.RBF', RBF111), ('EDFC/NSFPLAY.BIN', (pathlib.Path(a.os).parent / 'NSFPLAY.BIN').read_bytes()),
                 (NOMBRE, rom)):
    f = t / 'tmp.bin'
    f.write_bytes(datos)
    subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)


class N8(Maquina):
    ROJO = True

    def __init__(self, *k, **kw):
        super().__init__(*k, **kw)
        self.hi = self.hi_pend = 0
        self.trozo = 0
        self.pend = self.pet = self.vuelta = self.vs = 0
        self.pedido = self.pc_ret = 0
        self.vueltas = []          # (trozo pedido, desde la RAM, pc)
        self.antes = None          # RAM y registros al pedir desde la RAM
        self.borrar()

    def borrar(self):
        self.ex = [0] * 4
        self.r = [0, 2, 4, 5, 6, 7, 0, 1]
        self.msel = self.pm = self.a001 = 0

    def rbf111(self):
        return bool(self.fpga_cfgs) and bytes(self.fpga_cfgs[-1][:6]) == b'RBF111' and not self.configurando

    def juego(self):
        return self.mapper == 12 and self.hi == 1 and self.bios_off() and not self.configurando

    def pagina(self, a, p=None):
        slot = (a - 0x8000) >> 13
        ex, pm = self.ex, self.pm
        if p is None:
            p = {0: (0xFE if pm else self.r[6]), 1: self.r[7], 2: (self.r[6] if pm else 0xFE), 3: 0xFF}[slot]
            if (ex[3] & 0x40) and pm and ((slot == 1 and p >= 0xFE) or slot == 3):
                p = 0
        mask = ((0x3F | (ex[1] & 0x40) | ((ex[1] & 0x20) << 2)) ^ ((ex[0] & 0x40) >> 2)) ^ ((ex[1] & 0x80) >> 2)
        base = (ex[0] & 7) | ((ex[1] & 0x10) >> 1) | ((ex[1] & 0x0C) << 2) | ((ex[0] & 0x30) << 2)
        if not ex[3] & 0x10:
            return (((base << 4) & ~mask) | (p & mask)) & 0xFFF
        mask &= 0xF0
        em = ((ex[3] & 0x0C) | ((a & 0x4000) >> 13)) if ex[1] & 2 else ex[3] & 0x0E
        return (((base << 4) & ~mask) | (p & mask) | em | (slot & 1)) & 0xFFF

    def al_os_mj(self):
        self.mapper = 0xFF
        self.hi = self.hi_pend = 0
        self.fpga[142] = self.fpga[143] = 0xFF

    def rd(self, a):
        if a >= 0x8000 and self.juego():
            if self.vs:
                v = (0x6C, 0xFC, 0xFF)[self.vs - 1]
                if self.vs == 3:
                    self.vs = 0
                    self.al_os_mj()
                    self.pend, self.vuelta = self.vuelta, 0
                else:
                    self.vs += 1
                return v
            pg = self.pagina(a)
            if pg >> 6 != self.trozo:
                self.pc_ret, self.pedido, self.vuelta, self.vs, self.pet = a, pg >> 6, 1, 2, 0
                self.vueltas.append((self.pedido, 0, a))
                return 0x6C
            return self.prgrom[((pg & 0x3F) << 13) | (a & 0x1FFF)]
        if 0x6000 <= a < 0x8000 and self.juego():
            return self.prgram[a & 0x1FFF] if self.a001 & 0x80 else 0x60
        if 0x5FF8 <= a <= 0x5FFF and self.mapper == 0xFF and self.rbf111():
            pc = self.pc_ret
            return [0x4D if self.pend else 0, (0x80 if self.pet else 0) | self.pedido, 0, 0x80, 0,
                    pc & 0xFF, (0 if self.pet else 0x80) | (pc >> 8) & 0x7F, self.trozo][a - 0x5FF8]
        return super().rd(a)

    def wr(self, a, v):
        if self.juego():
            if a >= 0x8000:
                r = ((a >> 12) & 6) | (a & 1)
                if r == 0:
                    self.msel, self.pm = v & 7, (v >> 6) & 1
                elif r == 1:
                    self.r[self.msel] = v & 0xFE if self.msel < 2 else v
                elif r == 3:
                    self.a001 = v
                return
            if 0x6000 <= a < 0x8000:
                if (self.a001 & 0xC0) == 0x80:
                    self.prgram[a & 0x1FFF] = v
                if (self.ex[3] & 0x90) != 0x80:
                    self.ex[a & 3] = v
                return
            if a in (0x5FF2, 0x5FF3):
                self.pc_ret = (self.pc_ret & 0x7F00 | v) if a == 0x5FF2 else (self.pc_ret & 0xFF | (v & 0x7F) << 8)
                return
            if a == 0x5FF1:
                self.pedido = self.pagina(0x8000, 0xFE if self.pm else self.r[6]) >> 6
                self.pend, self.pet, self.vuelta = 1, 1, 0
                self.vueltas.append((self.pedido, 1, self.pc_ret))
                self.antes = (bytes(self.ram), self.cpu.a, self.cpu.x, self.cpu.y, self.cpu.s)
                self.al_os_mj()
                return
        if a == 0x4401 and self.mapper == 0xFF and self.rbf111() and not self.configurando:
            if self.sel == 144:
                self.trozo = v & 0x3F
                self.pend = 0
            elif self.sel == 141:
                self.hi_pend = v & 0x0F
            elif self.sel == 131:
                self.hi = self.hi_pend
        super().wr(a, v)

    def reset_consola(self):
        self.pend = self.vuelta = self.vs = self.pet = 0
        self.borrar()
        self.hi = self.hi_pend = 0
        super().reset_consola()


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

def toca(b):
    m.pad = b; m.correr(30_000, nmi_cada=9000); m.pad = 0; m.correr(30_000, nmi_cada=9000)

def en_rom():
    return any(len(l) > 3 and l[2] == '▶' and 'Pocket' in l for l in m.pantalla().split('\n'))

def lanzar():
    for _ in range(8):
        if en_rom():
            break
        toca(0x04)
    m.pad = 0x80
    r = m.correr(80_000_000, lambda m: m.mapper != 0xFF, nmi_cada=9000)
    m.pad = 0
    return r

comprobar('Pocket' in m.pantalla(), 'el menú del OS enseña la ROM')
for k, juego in enumerate(int(x) for x in a.juegos.split(',')):
    if k:
        m.reset_consola()
        m.correr(2_500_000, nmi_cada=9000)
        comprobar(m.mapper == 0xFF and m.pend == 0 and 'Pocket' in m.pantalla(), 'RESET: el menú del OS, sin nada pendiente')
    m.vueltas.clear()
    r = lanzar()
    comprobar(r == 'parada' and m.juego() and m.rbf111(), f'lanzado con el 111.RBF: reg 131 = 12, reg 141 = 1 ({r})')
    comprobar(bytes(m.prgrom) == PRG[:0x80000] and m.trozo == 0 and m.fpga.get(132) == 31, 'el trozo 0 (el menú) en la SRAM PRG')
    m.correr(3_000_000, nmi_cada=9000)                   # el menú de la ROM
    comprobar(m.juego() and not m.vueltas, f'el menú de la ROM corre en el trozo 0 (PC ${m.cpu.pc:04X})')
    m.vueltas.clear()
    m.ram[0x74B] = juego
    m.pad = 0x10
    m.correr(100_000, nmi_cada=9000)
    m.pad = 0
    graf, trozo_juego = ESPERADO.get(juego, (None, None))
    # 1. la petición desde la RAM y la vuelta a la RAM
    r = m.correr(80_000_000, lambda m: m.vueltas and m.juego() and m.cpu.pc == 0x02FF, nmi_cada=9000)
    ok = r == 'parada' and m.vueltas[0][:2] == (graf, 1) and m.trozo == graf
    comprobar(ok, f'juego {juego}: el lanzador pide el trozo {m.vueltas[0][0] if m.vueltas else "?"} de los gráficos desde la RAM ({r})')
    if ok:
        ram0, a0, x0, y0, s0 = m.antes
        # el trozo de la pila está por debajo de S (el stub, ST_LEN + 4 = 50 bytes): no cuenta
        dif = [i for i in range(0x800) if m.ram[i] != ram0[i] and not (0x100 + s0 - 50 <= i <= 0x100 + s0)]
        comprobar(not dif and (m.cpu.a, m.cpu.x, m.cpu.y, m.cpu.s) == (a0, x0, y0, s0),
                  f'juego {juego}: vuelve a $02FF con la RAM y A, X, Y, S como estaban ({len(dif)} bytes distintos)')
        comprobar(bytes(m.prgrom) == PRG[graf * 0x80000:(graf + 1) * 0x80000], f'juego {juego}: el trozo {graf} en la SRAM PRG')
    # 2. el salto al juego
    n = len(m.vueltas)
    r = m.correr(80_000_000, lambda m: len(m.vueltas) > n and m.juego() and m.cpu.pc >= 0x8000, nmi_cada=9000)
    v = m.vueltas[-1] if len(m.vueltas) > n else None
    comprobar(r == 'parada' and v and v[:2] == (trozo_juego, 0) and m.trozo == trozo_juego and m.cpu.pc == v[2],
              f'juego {juego}: el salto al juego (${v[2] if v else 0:04X}) carga el trozo {trozo_juego} y sigue ({v})')
    # 3. el juego corre
    n = len(m.vueltas)
    r = m.correr(5_000_000, lambda m: not m.juego(), nmi_cada=9000)
    comprobar(r == 'limite' and len(m.vueltas) == n, f'juego {juego}: corre sin más vueltas (PC ${m.cpu.pc:04X})')

m.reset_consola()
m.correr(2_500_000, nmi_cada=9000)
comprobar(m.mapper == 0xFF and m.pend == 0 and 'Pocket' in m.pantalla(), 'RESET: el menú del OS, sin nada pendiente')
print(f'fallos: {fallos}')
sys.exit(1 if fallos else 0)
