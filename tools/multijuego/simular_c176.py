#!/usr/bin/env python3
"""simular_c176.py --rom SUPER_MARIO_160.nes --trabajo DIR [--os OS.BIN] [--juegos 0,1,19] — El 176 grande (115.RBF +
mj_ovl.s: caché de bancos y el arreglo en memoria del Super Mario 160-in-1) en el PC, con la ROM tal cual (NES 2.0,
mapper 176, 4 MiB de PRG, CHR-RAM).

Arranca el OS (sin la BIOS, como simular_m45.py), abre la ROM desde el menú y sigue a la CPU con un modelo del 115.RBF:
el FK23C de hdl/rtl/mapper_fk23c_cache.v (submapper 3: $5xx5 = bits altos de la PRG, $5xx4 y $5xx6 sin efecto en la PRG,
$5xx7 = $5xx3; en el modo 0, bancos fijos $FE/$FF de la base; registros congelados en el modo OS y vueltos al encendido
con RESET), su tabla de páginas (regs 145-147) y la parada de hdl/rtl/n8_os_iface.v con c_ram y c_ram5 (una lectura de la
ROM con una ventana sin su página = JMP ($FFFC); tras una escritura de banco, en $8000-$FFFF o en $5000-$5FFF, seguida de un
opcode en la RAM, la parada espera a la primera lectura de la ROM tras una escritura que no es de la pila o a una
lectura de una ventana sin su página, y la vuelta es a la RAM).
Comprueba:
  1. el OS manda la ROM al 115.RBF, pone el submapper 3 (el arreglo del 160-in-1 se ha hecho) y carga las páginas 0-30 y
     la $7F con la rutina del lanzador en $E613 y el JMP $E613 en $E11E; la ROM de la tarjeta no cambia;
  2. el menú del 160-in-1 corre;
  3. para cada juego elegido (página del menú con Derecha, fila con Abajo, Start): el lanzador de la RAM copia los
     gráficos y salta al juego; el descriptor ($0200-$0209) y el modo, la base y los bits altos de la PRG al final son
     los del modelo de referencia (sin el N8; --esperado); ninguna lectura de la ROM fuera de las que el lanzador repite
     después de una parada ha leído una ventana sin su página; el juego corre al final sin más paradas;
  4. RESET: el menú del OS, sin nada pendiente.
La ROM no va en el repositorio: se pasa como archivo.
"""
import argparse, os, pathlib, shutil, subprocess, sys

RAIZ = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / 'tools/bios'))
sys.path.insert(0, str(RAIZ / 'tools/multijuego'))
from maquina import Maquina, SD   # noqa: E402

# del modelo de referencia (FK23C submapper 3 sin el N8): juego -> descriptor de $0200 / modo / base / bits altos
REF = {0: '008080110000ff0730ff/1/00/0', 1: '008090121000ff07b7fd/2/10/0', 7: '0080e012d800ff078efa/2/58/1',
       12: '0080b064fa00ff073088/4/7a/1', 19: '0080b8647200ff070081/4/72/0',
       22: '0080bc647800ff070680/4/78/0', 55: '0080d1735500ff0700ca/3/55/0', 64: '00a0d5735e00ff0796c1/3/5e/0',
       159: '0080c6733c00ff0715c0/3/3c/0'}

p = argparse.ArgumentParser()
p.add_argument('--rom', required=True)
p.add_argument('--trabajo', required=True)
p.add_argument('--os', default=str(RAIZ / 'os/build/OS.BIN'))
p.add_argument('--juegos', default='0,1,7,12,19,22,55,64,159')
p.add_argument('--esperado', default='', help='juego:descriptor/modo/base/msb,... (se suma a los de REF)')
a = p.parse_args()
for e in filter(None, a.esperado.split(',')):
    j, v = e.split(':')
    REF[int(j)] = v
t = pathlib.Path(a.trabajo)
t.mkdir(parents=True, exist_ok=True)
rom = pathlib.Path(a.rom).read_bytes()
n16 = rom[4] | (rom[9] & 0x0F) << 8
PRG = rom[16:16 + n16 * 16384]
assert (rom[6] >> 4 | rom[7] & 0xF0) == 176 and len(PRG) == 0x400000, 'no es el 176 de 4 MiB'
NOMBRE = 'Super Mario 160.nes'
RBF115 = b'RBF115' + bytes(range(256)) * 8
RUTINA = bytes.fromhex('8a48a5c12a2a8df55fa5c10aaaa9068d00808e0180a9078d0080e88e018068aa60')

edfc = t / 'edfc'
edfc.mkdir(exist_ok=True)
shutil.copy(a.os, edfc / 'OS.BIN')
if (pathlib.Path(a.os).parent / 'OSX.BIN').exists():   # las ranuras $80 y $81 (1.3.0.59)
    shutil.copy(pathlib.Path(a.os).parent / 'OSX.BIN', edfc / 'OSX.BIN')
(edfc / '255.RBF').write_bytes(b'RBF255' + bytes(2048))
shutil.copy(pathlib.Path(a.os).parent / 'LANG.BIN', edfc / 'LANG.BIN')
subprocess.run([sys.executable, '-I', str(RAIZ / 'hdl/tools/gen_maprout.py'), str(edfc / 'MAPROUT.BIN')], check=True,
               stdout=subprocess.DEVNULL)
img = t / 'c176.img'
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
                 ('EDFC/MAPS/115.RBF', RBF115), ('EDFC/NSFPLAY.BIN', (pathlib.Path(a.os).parent / 'NSFPLAY.BIN').read_bytes()),
                 (NOMBRE, rom)):
    f = t / 'tmp.bin'
    f.write_bytes(datos)
    subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)


class N8(Maquina):
    ROJO = True

    def __init__(self, *k, **kw):
        self.ncfg = 0
        super().__init__(*k, **kw)
        self.hi = self.hi_pend = self.sub = self.sub_pend = 0
        self.tabla = bytearray(256)
        self.c_idx = 0
        self.pend = 0
        self.paradas = []          # (página pedida, desde la RAM, dirección de vuelta)
        self.basura = []           # lecturas de la ROM de una ventana sin su página (pc, dirección, c_rm)
        self.borrar()

    # ---------------------------------------------------------------- el FK23C (mapper_fk23c_cache.v)
    def borrar(self):
        self.prgmode = self.prgbase = self.prgmsb = self.extmode = 0
        self.wramcfg = self.fkregs = 0
        self.invprg = self.curreg = 0
        self.r = [0, 2, 4, 5, 6, 7, 0, 1, 0xFE, 0xFF, 0xFF, 0xFF]
        self.ps = [0, 1, 0xFE, 0xFF]
        self.parada_borrar()

    def parada_borrar(self):
        self.vs = 0                # 0: nada; 2 y 3: la parada sirve $FC y $FF
        self.c_esp = 0
        self.c_ea = 0
        self.vuelta = self.pet = 0
        self.c_rm = 0
        self.ult_rw = self.ult_w = False
        self.refs = 0

    def bancos(self):
        sub3 = self.sub == 3
        pB = ((self.prgmsb << 8) | ((self.prgbase & 0x7F) << 1)) if sub3 else (self.prgbase << 1)
        pim = 0xFF if (sub3 and self.prgmode == 0) else (0x3F >> self.prgmode)
        pout = pB & ~pim
        r6, r7, r8, r9 = self.r[6], self.r[7], self.r[8], self.r[9]
        if self.extmode:
            L = [r6 | pB, r7 | pB, r8 | pB, r9 | pB]
        else:
            L = [(r6 & pim) | pout, (r7 & pim) | pout, (0xFE & pim) | pout, (0xFF & pim) | pout]
        if self.prgmode == 3:
            pc = [pB, pB | 1, pB, pB | 1]
        elif self.prgmode == 4:
            b4 = pB & 0xFFC
            pc = [b4, b4 | 1, b4 | 2, b4 | 3]
        elif self.prgmode < 3:
            pc = [L[2] if self.invprg else L[0], L[1], L[0] if self.invprg else L[2], L[3]]
        else:
            return self.ps                                   # modos 5-7: sin cambio
        self.ps = [x & 0x1FF for x in pc]
        return self.ps

    def falta(self, w):
        return not self.tabla[self.bancos()[w] >> 1] & 0x80

    def c_miss(self):
        return any(self.falta(w) for w in range(4))

    def c_req(self):
        ps = self.bancos()
        for w in range(4):
            if self.falta(w):
                return ps[w] >> 1
        return ps[3] >> 1

    def rbf115(self):
        return bool(self.fpga_cfgs) and bytes(self.fpga_cfgs[-1][:6]) == b'RBF115' and not self.configurando

    def juego(self):
        return self.mapper == 176 and self.hi == 0 and self.bios_off() and self.rbf115()

    def al_os_mj(self):
        self.mapper = 0xFF
        self.hi = self.hi_pend = self.sub = self.sub_pend = 0
        self.fpga[142] = self.fpga[143] = 0xFF
        self.c_rm = 0

    # ---------------------------------------------------------------- bus
    def _tras(self, wr, a):
        """Lo que n8_os_iface.v recuerda del ciclo para el siguiente (c_ult_rw, c_ult_w)."""
        self.ult_rw = wr and self.juego() and (a >= 0x8000 or 0x5000 <= a < 0x6000)
        self.ult_w = wr and not (0x100 <= a < 0x200)

    def _abort(self, rom_rd, a):
        """c_abort: una parada desde la RAM que no era el JMP ($FFFC) (era un dato) se anula."""
        if self.vs and self.c_esp and not (rom_rd and a == self.c_ea + 1):
            self.vs = self.c_esp = self.vuelta = 0
            return True
        return False

    def rd(self, a):
        if self.juego() and not self.configurando:
            if a >= 0x8000:
                self._abort(True, a)
                if self.vs:
                    v = 0xFC if self.vs == 2 else 0xFF
                    self.c_ea = a
                    if self.vs == 3:                         # vs_ret: al modo OS al acabar la tercera
                        self.vs = self.c_esp = 0
                        self.pend, self.vuelta = self.vuelta, 0
                        self.al_os_mj()
                    else:
                        self.vs = 3
                    self._tras(False, a)
                    return v
                w = (a >> 13) & 3
                vector = a >= 0xFFFA
                if self.c_rm:
                    para = self.ult_w or self.falta(w)
                else:
                    para = self.c_miss() and not vector
                if para:
                    self.pc_ret = self.rpc if self.c_rm else a
                    self.pedido = self.rpag if self.c_rm else self.c_req()
                    self.vuelta, self.pet, self.c_esp, self.c_ea, self.vs = 1, self.c_rm, self.c_rm, a, 2
                    self.paradas.append((self.pedido, self.c_rm, self.pc_ret))
                    self._tras(False, a)
                    return 0x6C
                b = self.bancos()[w]
                if self.falta(w):                            # (solo un vector)
                    self.basura.append((self.cpu.pc, a, self.c_rm))
                    self._tras(False, a)
                    return 0xFF
                hueco = self.tabla[b >> 1] & 0x1F
                self.refs |= 1 << hueco
                self._tras(False, a)
                return self.prgrom[(hueco << 14) | ((b & 1) << 13) | (a & 0x1FFF)]
            self._abort(False, a)
            if (not self.c_rm and self.ult_rw and a < 0x2000 and self.c_miss()):    # c_rm_ini
                self.c_rm, self.rpc, self.rpag = 1, a, self.c_req()
            self._tras(False, a)
            if 0x6000 <= a < 0x8000:
                return self.prgram[a & 0x1FFF]
            return super().rd(a)
        if self.mapper == 0xFF and self.rbf115() and 0x5FE0 <= a <= 0x5FFF:
            if a < 0x5FF0:
                return (self.refs >> (8 * (a & 3))) & 0xFF
            if a >= 0x5FF8:
                pc = self.pc_ret
                return [0x4D if self.pend else 0, self.pedido, self.ppu_ctrl_j, self.ppu_mask_j, 0,
                        pc & 0xFF, (0 if self.pet else 0x80) | (pc >> 8) & 0x7F, 0][a - 0x5FF8]
        return super().rd(a)

    def wr(self, a, v):
        if self.juego() and not self.configurando:
            self._abort(False, a)
            if a >= 0x8000:
                r = ((a >> 12) & 6) | (a & 1)
                if r == 0:
                    self.invprg, self.curreg = (v >> 6) & 1, v & 0x0F
                elif r == 1:
                    reg = self.curreg if self.extmode else self.curreg & 7
                    if reg < 12:
                        self.r[reg] = v
                elif r == 3:
                    self.wramcfg, self.fkregs = (v >> 5) & 1, (v >> 6) & 1
                self.bancos()
            elif 0x5000 <= a < 0x6000 and a & 0x10 and (self.fkregs or not self.wramcfg):
                sub3 = self.sub == 3
                if sub3 and a & 7 == 5:
                    self.prgmsb = v & 0x0F
                elif not (sub3 and a & 7 in (4, 6)):
                    if a & 3 == 0:
                        self.prgmode = v & 7
                        if not sub3:
                            self.prgbase = (self.prgbase & ~0x180) | ((v >> 7) & 1) << 8 | ((v >> 3) & 1) << 7
                    elif a & 3 == 1:
                        self.prgbase = (self.prgbase & ~0x7F) | (v & 0x7F)
                    elif a & 3 == 2:
                        if not sub3:
                            self.prgbase = (self.prgbase & ~0x200) | ((v >> 6) & 1) << 9
                    else:
                        self.extmode = (v >> 1) & 1
                self.bancos()
            elif 0x2000 <= a < 0x4000 and not self.c_rm:
                if a & 7 == 0:
                    self.ppu_ctrl_j = v
                elif a & 7 == 1:
                    self.ppu_mask_j = v
            self._tras(True, a)
            if 0x6000 <= a < 0x8000:
                self.prgram[a & 0x1FFF] = v
                return
            super().wr(a, v)
            return
        if a == 0x4401 and self.mapper == 0xFF and self.rbf115() and not self.configurando:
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
                self.hi_pend, self.sub_pend = v & 0x0F, v >> 4
            elif self.sel == 131:
                self.hi, self.sub = self.hi_pend, self.sub_pend
        super().wr(a, v)
        if len(self.fpga_cfgs) != self.ncfg and not self.configurando:   # RBF nuevo: todo como al encender
            self.ncfg = len(self.fpga_cfgs)
            self.tabla = bytearray(256)
            self.pend = 0
            self.borrar()

    def reset_consola(self):
        self.pend = 0
        self.borrar()
        self.hi = self.hi_pend = self.sub = self.sub_pend = 0
        super().reset_consola()

    ppu_ctrl_j = ppu_mask_j = 0
    pc_ret = pedido = rpc = rpag = 0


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

def toca(b, antes=20_000, despues=40_000):
    m.pad = b; m.correr(antes, nmi_cada=9000); m.pad = 0; m.correr(despues, nmi_cada=9000)

def en_rom():
    return any(len(l) > 3 and l[2] == '\u25b6' and 'Super Mario' in l for l in m.pantalla().split('\n'))

def lanzar():
    for _ in range(8):
        if en_rom():
            break
        toca(0x04)
    m.pad = 0x80
    r = m.correr(120_000_000, lambda m: m.mapper != 0xFF, nmi_cada=9000)
    m.pad = 0
    return r

def pagina_sram(pag):
    """La página de 16 KiB tal como está en la SRAM PRG (o None si no está en la tabla)."""
    e = m.tabla[pag]
    if not e & 0x80:
        return None
    h = e & 0x1F
    return bytes(m.prgrom[h << 14:(h + 1) << 14])

comprobar('Super Mario' in m.pantalla(), 'el menú del OS enseña la ROM')
for k, juego in enumerate(int(x) for x in a.juegos.split(',')):
    if k:
        m.reset_consola()
        m.correr(2_500_000, nmi_cada=9000)
        comprobar(m.mapper == 0xFF and m.pend == 0 and 'Super Mario' in m.pantalla(), 'RESET: el menú del OS, sin nada pendiente')
    m.paradas.clear()
    m.basura.clear()
    r = lanzar()
    comprobar(r == 'parada' and m.juego() and m.sub == 3, f'lanzado con el 115.RBF: mapper 176, submapper {m.sub} ({r})')
    p7, p0 = pagina_sram(0x7F), pagina_sram(0)
    esperado7 = bytearray(PRG[0x7F << 14:0x80 << 14])
    esperado7[0x211E:0x2121] = b'\x4C\x13\xE6'
    esperado7[0x2613:0x2613 + 33] = RUTINA
    comprobar(p7 == bytes(esperado7) and p0 == PRG[:0x4000] and sum(1 for x in m.tabla if x & 0x80) == 32,
              'en la SRAM: las páginas 0-30 y la $7F con el arreglo ($E11E = JMP $E613, la rutina en $E613)')
    comprobar(pathlib.Path(a.rom).read_bytes() == rom, 'la ROM de la tarjeta no cambia')
    m.correr(4_000_000, nmi_cada=9000)                   # el menú de la ROM
    comprobar(m.juego() and m.cpu.pc >= 0x8000, f'el menú del 160-in-1 corre (PC ${m.cpu.pc:04X}, {len(m.paradas)} paradas)')
    pg, fila = divmod(juego, 20)                         # el menú: página en $1F, fila + 4 en $21
    for _ in range(40):
        if m.ram[0x1F] == pg:
            break
        toca(0x01, 50_000, 100_000)
    for _ in range(60):
        if m.ram[0x21] == 4 + fila:
            break
        toca(0x04, 50_000, 100_000)
    comprobar((m.ram[0x1F], m.ram[0x21] - 4) == (pg, fila), f'juego {juego}: el cursor en la página {pg}, fila {fila}')
    desc = None
    m.pad = 0x10
    m.correr(60_000, nmi_cada=9000)
    m.pad = 0
    r = m.correr(8_000_000, lambda m: m.cpu.pc == 0x0400, nmi_cada=9000)   # (el menú espera más de un segundo)
    m.pad = 0
    if r == 'parada':
        desc = bytes(m.ram[0x200:0x20A]).hex()
    ref = REF.get(juego)
    if ref:
        rd, rmodo, rbase, rmsb = ref.split('/')
        comprobar(desc == rd, f'juego {juego}: el lanzador con el descriptor {desc} (esperado {rd})')
    n0 = len(m.paradas)
    m.correr(40_000_000, nmi_cada=9000)                  # la copia de los gráficos y el juego
    n1 = len(m.paradas)
    r = m.correr(3_000_000, lambda m: len(m.paradas) != n1 or not m.juego(), nmi_cada=9000)
    estado = (m.prgmode, m.prgbase & 0x7F, m.prgmsb)
    if ref:
        comprobar(estado == (int(rmodo), int(rbase, 16), int(rmsb)),
                  f'juego {juego}: modo {estado[0]}, base ${estado[1]:02X}, bits altos {estado[2]} (esperado {rmodo}/{rbase}/{rmsb})')
    desde_ram = sum(1 for x in m.paradas[n0:] if x[1])
    comprobar(not [b for b in m.basura if not b[2]],
              f'juego {juego}: ninguna lectura de una ventana sin su página fuera del lanzador ({len(m.basura)} en total)')
    comprobar(r == 'limite' and m.juego() and m.cpu.pc >= 0x8000 and not m.c_rm,
              f'juego {juego}: corre sin más paradas (PC ${m.cpu.pc:04X}; {n1 - n0} paradas, {desde_ram} desde la RAM)')

m.reset_consola()
m.correr(2_500_000, nmi_cada=9000)
comprobar(m.mapper == 0xFF and m.pend == 0 and 'Super Mario' in m.pantalla(), 'RESET: el menú del OS, sin nada pendiente')
print(f'fallos: {fallos}')
sys.exit(1 if fallos else 0)
