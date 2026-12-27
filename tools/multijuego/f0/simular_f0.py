#!/usr/bin/env python3
"""simular_f0.py ROM.nes OS.BIN — Prueba en el PC de la ROM de la prueba F0 con un modelo del 112.RBF.

Modelo del bus: CPU 6502 de tools/bios (un acceso por lectura o escritura, sin lecturas fantasma), RAM, PPU mínima,
mando 1, SRAM PRG con la ROM (modo juego, mapper 766) y PRG-RAM con la imagen del OS en 0x18000 (modo OS).
La vuelta suave sigue a hdl/rtl/n8_os_iface.v: $A5 en $5FF0 = las tres lecturas siguientes de $8000-$FFFF valen
$6C $FC $FF y después modo OS; $5A = modo OS al acabar la escritura. Comprueba que, con A y con B, la CPU entra en
`reset` del OS (la dirección de os.lbl) leyendo el vector de la PRG-RAM, y que sin el 112.RBF (un NROM) la ROM
lo detecta (rojo con A, naranja con B).
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / 'bios'))
from cpu6502 import CPU   # noqa: E402

rom = pathlib.Path(sys.argv[1]).read_bytes()
osbin = pathlib.Path(sys.argv[2]).read_bytes()
prg = rom[16:16 + 0x8000]
imagen = osbin[-0x8000:]                         # la imagen del OS que corre en $8000-$FFFF (PRG-RAM 0x18000)
os_reset = imagen[0x7FFC] | imagen[0x7FFD] << 8


class Bus:
    def __init__(self, rbf112, boton):
        self.rbf112, self.boton = rbf112, boton
        self.ram = bytearray(0x800)
        self.os_mode = False
        self.vs = 0
        self.vbl = 0
        self.pal0 = None
        self.sr = 0
        self.lecturas_pulsado = 0
        self.cpu = CPU(self.rd, self.wr)

    def rd(self, a):
        if a < 0x2000:
            return self.ram[a & 0x7FF]
        if a < 0x4000:
            if a & 7 == 2:
                self.vbl ^= 1
                return 0x80 if self.vbl else 0
            return 0
        if a == 0x4016:
            v = (self.sr >> 7) & 1
            self.sr = (self.sr << 1) & 0xFF
            return 0x40 | v
        if a >= 0x8000:
            if self.os_mode:
                return imagen[a & 0x7FFF]
            if self.vs:
                v = (0x6C, 0xFC, 0xFF)[self.vs - 1]
                if self.vs == 3:
                    self.vs = 0
                    self.os_mode = True
                else:
                    self.vs += 1
                return v
            return prg[a & 0x7FFF]
        return 0xFF

    def wr(self, a, v):
        if a < 0x2000:
            self.ram[a & 0x7FF] = v
        elif a < 0x4000:
            if a & 7 == 6:
                self.pa = ((getattr(self, 'pa', 0) << 8) | v) & 0xFFFF
            elif a & 7 == 7 and self.pa == 0x3F00:
                self.pal0 = v
        elif a == 0x4016 and v & 1:
            # el botón queda pulsado a partir de la 3.ª lectura (antes, suelto)
            self.lecturas_pulsado += 1
            self.sr = self.boton if self.lecturas_pulsado > 2 else 0
        elif a == 0x5FF0 and self.rbf112 and not self.os_mode:
            if v == 0xA5:
                self.vs = 1
            elif v == 0x5A:
                self.os_mode = True


fallos = 0
def caso(nombre, rbf112, boton, esperado):
    global fallos
    b = Bus(rbf112, boton)
    b.cpu.reset()
    resultado = None
    for _ in range(200000):
        if b.os_mode and b.cpu.pc == os_reset:
            resultado = 'OS'
            break
        if not b.cpu.paso():
            resultado = 'ilegal'
            break
        if b.pal0 in (0x16, 0x27) and b.cpu.pc >= 0x8000 and not b.os_mode:
            pc0 = b.cpu.pc
            b.cpu.paso()
            if b.cpu.pc == pc0:
                resultado = {0x16: 'ROJO', 0x27: 'NARANJA'}[b.pal0]
                break
    ok = resultado == esperado
    fallos += not ok
    print(('bien ' if ok else 'FALLO') + f'  {nombre}: {resultado} (esperado {esperado})')

caso('112.RBF, A (desde la ROM)', True, 0x80, 'OS')
caso('112.RBF, B (desde la RAM)', True, 0x40, 'OS')
caso('sin 112.RBF, A', False, 0x80, 'ROJO')
caso('sin 112.RBF, B', False, 0x40, 'NARANJA')
print(f'OS reset = ${os_reset:04X}; fallos: {fallos}')
sys.exit(1 if fallos else 0)
