#!/usr/bin/env python3
"""simular_m45.py --rom MARIO_PARTY_114.nes --trabajo DIR [--os OS.BIN] [--juegos 0,1,2,3,4,5] — El multijuego del
mapper 45 (114.RBF + mj_ovl.s) en el PC, con la ROM convertida por m45_a_nes.py (mapper 45, 1 MiB de PRG) o, desde la
1.3.0.39, la original con --convertida (el OS arregla el menú en la SRAM, que tiene que quedar como con la convertida).
Desde la 1.3.0.40 también un menú con el lanzador general (m45_gen en mj_ovl.s; el Super New Year Cart 15-in-1):
  simular_m45.py --rom NEW_YEAR.nes --general --trabajo DIR --juegos 0,1,2
con --general el cursor es $61, la vuelta $0306 (la página del lanzador + 6) y la SRAM del trozo 0 debe ser la de la ROM
con el JMP ($FFFC) de la rutina que copia el bucle cambiado por JMP $7F80 (parche_general, lo mismo que hace el OS); con
CHR de más de 512 KiB, tras cada petición la SRAM CHR debe tener la mitad que dice R2 D5.

Arranca el OS (sin la BIOS, como simular_cb.py), abre la ROM desde el menú y sigue a la CPU con un modelo del 114.RBF:
el 45 de hdl/rtl/mapper_45mj.v (R0-R3 seguidos en $6000 hasta que R3 D6 los bloquea, página de 8 bits; registros
congelados en el modo OS y vueltos al encendido con RESET) y el multijuego de hdl/rtl/n8_os_iface.v (trozo del reg 144;
una lectura de otro trozo = JMP ($FFFC) y vuelta al OS; la petición desde la RAM: $5FF2/$5FF3 = vuelta, $5FF1 = el trozo
de $8000, modo OS en esa escritura). Para cada juego elegido (el cursor del menú de la ROM está en $0E; Start lo lanza):
  1. el lanzador parcheado pide desde la RAM el trozo del juego y el OS vuelve a la RAM ($0648) con la RAM y los
     registros intactos y con ese trozo en la SRAM PRG (sin copiarlo otra vez si ya estaba);
  2. el JMP ($FFFC) lee el vector del trozo del juego y el juego corre sin más vueltas al OS;
  3. RESET: el menú del OS, sin nada pendiente.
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
p.add_argument('--juegos', default='0,1,2,3,4,5')
p.add_argument('--general', action='store_true', help='lanzador general (1.3.0.40): cursor $61, vuelta $0306')
p.add_argument('--convertida', help='con --rom la original: la convertida por m45_a_nes.py, que la SRAM debe igualar '
               '(el OS arregla el menú en la SRAM; desde la 1.3.0.39)')
a = p.parse_args()
t = pathlib.Path(a.trabajo)
t.mkdir(parents=True, exist_ok=True)
rom = pathlib.Path(a.rom).read_bytes()
PRG = rom[16:16 + rom[4] * 16384]
CHR = rom[16 + len(PRG):16 + len(PRG) + rom[5] * 8192]
CHR_ENTERA = CHR
if a.convertida:                                         # lo que tiene que quedar en la SRAM: lo de la convertida
    conv = pathlib.Path(a.convertida).read_bytes()
    PRG = conv[16:16 + conv[4] * 16384]
    CHR = conv[16 + len(PRG):16 + len(PRG) + conv[5] * 8192]


def parche_general(prg):
    """Lo que hace m45_gen (mj_ovl.s) en el trozo 0: el bucle BD lo hi 9D 00 pp E8 E0 n 90/D0 F5 en 0x7C000-0x7FFFF que
    copia a la RAM una rutina con LDA zz,Y / LDA zz,X y STA $6000 seguida de JMP ($FFFC): ese JMP pasa a JMP $7F80.
    Devuelve (prg cambiada, pp, zz + 2) o None."""
    t = bytearray(prg[:0x80000])
    for u in range(0xF8, 0x100):
        for o in range(0x7F6):
            i = u * 0x800 + o
            b = t[i:i + 11]
            if not (b[0] == 0xBD and b[3] == 0x9D and b[4] == 0 and b[6] == 0xE8 and b[7] == 0xE0 and b[10] == 0xF5
                    and b[9] in (0x90, 0xD0) and 2 <= b[5] < 8 and 6 <= b[8] <= 64 and b[2] >= 0xC0):
                continue
            n, src = b[8], 0x7C000 + ((b[2] << 8 | b[1]) - 0xC000)
            if (src & 0x7FF) + n + 6 > 0x800:
                continue
            r2 = 0
            for y in range(n - 2):
                c = t[src + y:src + y + 6]
                if c[0] == 0xB9 and c[2] == 0 and c[3:6] == b'\x8d\x00\x60':
                    r2 = (c[1] + 2) & 0xFF
                elif c[0] == 0xB5 and c[2:5] == b'\x8d\x00\x60':
                    r2 = (c[1] + 2) & 0xFF
                elif c[:3] == b'\x6c\xfc\xff':
                    if not r2:
                        break
                    t[src + y:src + y + 3] = b'\x4c\x80\x7f'
                    return bytes(t) + prg[0x80000:], b[5], r2
    return None


GEN = None
if a.general:
    GEN = parche_general(PRG)
    assert GEN, 'la ROM no tiene el lanzador general'
    PRG = GEN[0]
    print(f'parche general: lanzador en la página ${GEN[1]:02X} de la RAM, R2 en ${GEN[2]:02X}')
AYUDA = bytes([0xA2, 8, 0xBD, 0x98, 0x7F, 0x9D, 0, GEN[1], 0xCA, 0x10, 0xF7, 0xA9, 6, 0x8D, 0xF2, 0x5F, 0xA9, GEN[1], 0x8D,
               0xF3, 0x5F, 0x4C, 0, GEN[1], 0x8D, 0xF1, 0x5F, 0x6C, 0xFC, 0xFF, 0x6C, 0xFC, 0xFF]) if GEN else None
CURSOR, VUELTA = (0x61, GEN[1] * 256 + 6) if GEN else (0x0E, 0x0648)
ALTA = len(CHR_ENTERA) > 0x80000
NOMBRE = 'Mario Party.nes'
RBF114 = b'RBF114' + bytes(range(256)) * 8

edfc = t / 'edfc'
edfc.mkdir(exist_ok=True)
shutil.copy(a.os, edfc / 'OS.BIN')
if (pathlib.Path(a.os).parent / 'OSX.BIN').exists():   # las ranuras $80 y $81 (1.3.0.59)
    shutil.copy(pathlib.Path(a.os).parent / 'OSX.BIN', edfc / 'OSX.BIN')
(edfc / '255.RBF').write_bytes(b'RBF255' + bytes(2048))
shutil.copy(pathlib.Path(a.os).parent / 'LANG.BIN', edfc / 'LANG.BIN')
subprocess.run([sys.executable, '-I', str(RAIZ / 'hdl/tools/gen_maprout.py'), str(edfc / 'MAPROUT.BIN')], check=True,
               stdout=subprocess.DEVNULL)
img = t / 'm45.img'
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
                 ('EDFC/MAPS/114.RBF', RBF114), ('EDFC/NSFPLAY.BIN', (pathlib.Path(a.os).parent / 'NSFPLAY.BIN').read_bytes()),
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
        self.cargas = 0            # veces que el OS escribe el reg 128 (copias a la SRAM PRG)
        self.antes = None
        self.borrar()

    def borrar(self):
        self.ex = [0, 0, 0x0F, 0]
        self.xi = 0
        self.r = [0, 2, 4, 5, 6, 7, 0, 1]
        self.msel = self.pm = 0

    def rbf114(self):
        return bool(self.fpga_cfgs) and bytes(self.fpga_cfgs[-1][:6]) == b'RBF114' and not self.configurando

    def juego(self):
        return self.mapper == 45 and self.hi == 0 and self.bios_off() and not self.configurando

    def pagina(self, a, p=None):
        slot = (a - 0x8000) >> 13
        if p is None:
            p = {0: (0xFE if self.pm else self.r[6]), 1: self.r[7], 2: (self.r[6] if self.pm else 0xFE), 3: 0xFF}[slot]
        return (p & (0x3F ^ (self.ex[3] & 0x3F))) | self.ex[1]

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
            return self.prgram[a & 0x1FFF]
        if 0x5FF8 <= a <= 0x5FFF and self.mapper == 0xFF and self.rbf114():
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
                return
            if 0x6000 <= a < 0x8000:
                if self.ex[3] & 0x40:
                    self.prgram[a & 0x1FFF] = v
                else:
                    self.ex[self.xi] = v
                    self.xi = (self.xi + 1) & 3
                return
            if a in (0x5FF2, 0x5FF3):
                self.pc_ret = (self.pc_ret & 0x7F00 | v) if a == 0x5FF2 else (self.pc_ret & 0xFF | (v & 0x7F) << 8)
                return
            if a == 0x5FF1:
                self.pedido = self.pagina(0x8000, 0xFE if self.pm else self.r[6]) >> 6
                self.pend, self.pet, self.vuelta = 1, 1, 0
                self.vueltas.append((self.pedido, 1, self.pc_ret))
                self.antes = (bytes(self.ram), self.cpu.a, self.cpu.x, self.cpu.y, self.cpu.s, list(self.ex), list(self.r))
                self.al_os_mj()
                return
        if a == 0x4401 and self.mapper == 0xFF and self.rbf114() and not self.configurando:
            if self.sel == 144:
                self.trozo = v & 0x3F
                self.pend = 0
            elif self.sel == 141:
                self.hi_pend = v & 0x0F
            elif self.sel == 131:
                self.hi = self.hi_pend
            elif self.sel == 128 and v == 0:
                self.cargas += 1
        super().wr(a, v)

    def reset_consola(self):
        self.pend = self.vuelta = self.vs = self.pet = 0
        self.borrar()
        self.hi = self.hi_pend = 0
        super().reset_consola()


def no_oficiales(c):
    """Los opcodes no oficiales estables (cpu6502.py solo trae los oficiales; el juego 3 del Mario Party empieza con un
    SRE $1098). Solo en este simulador."""
    T = c.T
    md = {'zp': c.zp, 'zpx': c.zpx, 'zpy': c.zpy, 'ab': c.ab, 'abx': c.abx, 'aby': c.aby, 'izx': c.izx, 'izy': c.izy,
          'imm': c.imm}
    for o in (0x1A, 0x3A, 0x5A, 0x7A, 0xDA, 0xFA):
        T[o] = lambda: None
    for o, m in ((0x80, 'imm'), (0x82, 'imm'), (0x89, 'imm'), (0xC2, 'imm'), (0xE2, 'imm'), (0x04, 'zp'), (0x44, 'zp'),
                 (0x64, 'zp'), (0x14, 'zpx'), (0x34, 'zpx'), (0x54, 'zpx'), (0x74, 'zpx'), (0xD4, 'zpx'),
                 (0xF4, 'zpx'), (0x0C, 'ab'), (0x1C, 'abx'), (0x3C, 'abx'), (0x5C, 'abx'), (0x7C, 'abx'),
                 (0xDC, 'abx'), (0xFC, 'abx')):
        T[o] = lambda mm=md[m]: c.rd(mm())
    modos = ((0x03, 'izx'), (0x07, 'zp'), (0x0F, 'ab'), (0x13, 'izy'), (0x17, 'zpx'), (0x1B, 'aby'), (0x1F, 'abx'))

    def slo(v): c.c = v >> 7; r = (v << 1) & 0xFF; c.a = c.nz(c.a | r); return r
    def rla(v): r = ((v << 1) | c.c) & 0xFF; c.c = v >> 7; c.a = c.nz(c.a & r); return r
    def sre(v): c.c = v & 1; r = v >> 1; c.a = c.nz(c.a ^ r); return r
    def rra(v): r = (v >> 1) | (c.c << 7); c.c = v & 1; c._adc(r); return r
    def dcp(v): r = (v - 1) & 0xFF; c._cmp(c.a, r); return r
    def isc(v): r = (v + 1) & 0xFF; c._adc(r ^ 0xFF); return r
    for base, f in ((0x00, slo), (0x20, rla), (0x40, sre), (0x60, rra), (0xC0, dcp), (0xE0, isc)):
        for o, m in modos:
            def g(mm=md[m], f=f):
                a = mm(); v = c.rd(a); c.wr(a, v); c.wr(a, f(v))
            T[base + o] = g
    for o, m in ((0xA7, 'zp'), (0xB7, 'zpy'), (0xAF, 'ab'), (0xBF, 'aby'), (0xA3, 'izx'), (0xB3, 'izy')):
        def lax(mm=md[m]):
            v = c.rd(mm()); c.a = c.x = c.nz(v)
        T[o] = lax
    for o, m in ((0x87, 'zp'), (0x97, 'zpy'), (0x8F, 'ab'), (0x83, 'izx')):
        T[o] = lambda mm=md[m]: c.wr(mm(), c.a & c.x)
    T[0xEB] = lambda: c._adc(c.rd(c.imm()) ^ 0xFF)


fallos = 0
def comprobar(c, texto):
    global fallos
    fallos += not c
    print(('bien ' if c else 'FALLO') + '  ' + texto, flush=True)

m = N8(bytes(0x4000), SD(img.read_bytes()))
osbin = pathlib.Path(a.os).read_bytes()
m.prgram[0x20000 - len(osbin):0x20000] = osbin
m.cpld[9] = 1
no_oficiales(m.cpu)
m.cpu.reset()
m.correr(2_500_000, nmi_cada=9000)

def toca(b):
    m.pad = b; m.correr(30_000, nmi_cada=9000); m.pad = 0; m.correr(30_000, nmi_cada=9000)

def en_rom():
    return any(len(l) > 3 and l[2] == '▶' and 'Mario' in l for l in m.pantalla().split('\n'))

def lanzar():
    for _ in range(8):
        if en_rom():
            break
        toca(0x04)
    m.pad = 0x80
    r = m.correr(80_000_000, lambda m: m.mapper != 0xFF, nmi_cada=9000)
    m.pad = 0
    return r

comprobar('Mario' in m.pantalla(), 'el menú del OS enseña la ROM')
for k, juego in enumerate(int(x) for x in a.juegos.split(',')):
    if k:
        m.reset_consola()
        m.correr(2_500_000, nmi_cada=9000)
        comprobar(m.mapper == 0xFF and m.pend == 0 and 'Mario' in m.pantalla(), 'RESET: el menú del OS, sin nada pendiente')
    m.vueltas.clear()
    r = lanzar()
    comprobar(r == 'parada' and m.juego() and m.rbf114(), f'lanzado con el 114.RBF: reg 131 = 45 ({r})')
    comprobar(bytes(m.prgrom) == PRG[:0x80000] and m.trozo == 0 and m.fpga.get(132) == 31, 'el trozo 0 (el menú) en la SRAM PRG')
    comprobar(bytes(m.chr[:len(CHR[:0x80000])]) == CHR[:0x80000], f'la CHR en la SRAM ({len(CHR[:0x80000]) // 1024} KiB)')
    print('       registros de la FPGA:', ' '.join(f'{k}={v:02X}' for k, v in sorted(m.fpga.items())))
    m.correr(3_000_000, nmi_cada=9000)                   # el menú de la ROM
    comprobar(m.juego() and not m.vueltas and m.ex[3] == 0xB0, f'el menú de la ROM corre en el trozo 0 (PC ${m.cpu.pc:04X})')
    m.ram[CURSOR] = juego
    cargas = m.cargas
    m.pad = 0x10                                         # (un juego del trozo cargado vuelve enseguida: sin copia)
    r = m.correr(100_000, lambda m: m.vueltas and m.juego() and m.cpu.pc == VUELTA, nmi_cada=9000)
    m.pad = 0
    # 1. la petición desde la RAM y la vuelta a la RAM
    if r != 'parada':
        r = m.correr(80_000_000, lambda m: m.vueltas and m.juego() and m.cpu.pc == VUELTA, nmi_cada=9000)
    esperado = m.antes[5][1] >> 6 if m.antes else None
    ok = r == 'parada' and m.vueltas[0][:2] == (esperado, 1) and m.trozo == esperado
    comprobar(ok, f'juego {juego}: el lanzador pide el trozo {m.vueltas[0][0] if m.vueltas else "?"} desde la RAM ({r})')
    if ok:
        ram0, a0, x0, y0, s0, ex0, r0 = m.antes
        dif = [i for i in range(0x800) if m.ram[i] != ram0[i] and not (0x100 + s0 - 50 <= i <= 0x100 + s0)]
        comprobar(not dif and (m.cpu.a, m.cpu.x, m.cpu.y, m.cpu.s) == (a0, x0, y0, s0) and m.ex == ex0 and m.r == r0,
                  f'juego {juego}: vuelve a ${VUELTA:04X} con la RAM, A, X, Y, S y el mapper como estaban ({len(dif)} bytes distintos)')
        comprobar(bytes(m.prgrom) == PRG[esperado * 0x80000:(esperado + 1) * 0x80000],
                  f'juego {juego}: el trozo {esperado} en la SRAM PRG')
        if GEN:
            mitad = (m.ex[2] >> 5) & 1 if ALTA else 0
            ch = CHR_ENTERA[mitad * 0x80000:(mitad + 1) * 0x80000]
            comprobar(bytes(m.chr[:len(ch)]) == ch, f'juego {juego}: R0-R3 = {" ".join(f"{x:02X}" for x in m.ex)}, '
                      f'en la SRAM CHR la mitad {"de encima" if mitad else "de abajo"} de la CHR')
            comprobar(bytes(m.prgram[0x1F80:0x1FA1]) == AYUDA, f'juego {juego}: la ayuda en $7F80 de la PRG-RAM')
        comprobar((m.cargas == cargas) == (esperado == 0),
                  f'juego {juego}: {"sin copiar el trozo otra vez" if esperado == 0 else "copiado"} ({m.cargas - cargas} copias)')
    # 2. el salto al juego y el juego
    n = len(m.vueltas)
    r = m.correr(8_000_000, lambda m: not m.juego(), nmi_cada=9000)
    donde = f'PC ${m.cpu.pc:04X}' + (f', página ${m.pagina(m.cpu.pc):02X}' if m.cpu.pc >= 0x8000 else ', en la RAM')
    comprobar(r == 'limite' and len(m.vueltas) == n and m.juego(),
              f'juego {juego}: corre sin más vueltas ({donde}; {r}, vueltas {m.vueltas[n:]})')

m.reset_consola()
m.correr(2_500_000, nmi_cada=9000)
comprobar(m.mapper == 0xFF and m.pend == 0 and 'Mario' in m.pantalla(), 'RESET: el menú del OS, sin nada pendiente')
print(f'fallos: {fallos}')
sys.exit(1 if fallos else 0)
