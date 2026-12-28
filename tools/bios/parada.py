"""parada.py — maquina.py con un RBF de ROM grandes con caché de bancos (hdl/rtl/n8_os_iface.v): las paradas y los save states.

GPL-3.0-or-later. Ver docs/multijuego.md y docs/save-states-diseno.md («ROM grandes»). El RBF de mentira de la tarjeta empieza
por «RBFnnn». El mapper sale de ss_mapas.py: su modelo da en paginas() la página de 16 KiB de cada ventana de 8 KiB.
  - una lectura de la ROM con alguna ventana sin su página: JMP ($FFFC) y modo OS, con la página en $5FF9;
  - en el gancho y en el modo SS no hay paradas; en el jmp ($FFFA) de la salida, si falta algo, el vector es $8000 y la vuelta
    es a $5FF8, donde la FPGA sirve JMP ($FFFA);
  - una parada conserva los registros del mapper, los save states (reg 149) y lo espiado; RESET lo borra.
"""
from maquina import Maquina, solo_es


class Parada(Maquina):
    ROJO = True
    def __init__(self, *k, **kw):
        self.tabla, self.c_idx, self.refs = bytearray(256), 0, 0
        self.pend, self.vs, self.pedido, self.pc_ret = 0, 0, 0, 0
        self.x_on = self.x_st = False
        self.ctrl_j = self.mask_j = 0
        self.mapa_j = None                      # los registros del mapper durante una parada
        self.ncfg = 0
        self.paradas = []                       # (página pedida, por dónde seguía el juego)
        self.basura = []                        # lecturas de la ROM en una ventana sin su página
        super().__init__(*k, **kw)
        nmi = self.cpu.nmi

        def nmi_c():                            # una NMI entre el cambio de banco y la lectura siguiente: la FPGA para antes
            n, juego = 0, self.mapper != 0xFF
            while n < 5_000_000 and not self.ss_armado() and (juego and self.mapper == 0xFF or self.vs or self.en_juego() and self.ss_est == 0
                                                              and not self.ss_os and self.falta() is not None):
                if self.mapper == 0xFF:
                    self.correr(5_000_000, solo_es(lambda m: m.mapper != 0xFF))     # el OS, sin NMI
                self.cpu.paso()
                n += 1
            nmi()
        self.cpu.nmi = nmi_c

    def rbf(self):
        c = bytes(self.fpga_cfgs[-1][:6]) if self.fpga_cfgs and not self.configurando else b''
        return int(c[3:]) if c[:3] == b'RBF' and c[3:].isdigit() else 0

    def lote_ok(self):
        return self.mapper == 0xFF or self.ss_os            # corre el OS

    def en_juego(self):
        return self.mapper != 0xFF and self.rbf() >= 111 and hasattr(self.mapa, 'paginas')

    def falta(self):
        for p in self.mapa.paginas():
            if not self.tabla[p] & 0x80:
                return p
        return None

    def ss_on(self):
        return self.mapper != 0xFF and bool(self.fpga.get(149 if self.rbf() >= 111 else 144, 0) & 1)

    def al_os_parada(self, pagina, pc):
        self.paradas.append((pagina, pc))
        self.pedido, self.pc_ret, self.pend, self.vs = pagina, pc, 1, 0
        self.mapa_j = self.mapa
        self.mapper, self.ss_est, self.ss_os = 0xFF, 0, False
        self.fpga[142] = self.fpga[143] = 0xFF

    def rd(self, a):
        if self.en_juego() and not self.ss_os:
            if self.x_on and 0x5FF8 <= a <= 0x5FFA:
                return (0x6C, 0xFA, 0xFF)[a - 0x5FF8]
            if a >= 0x8000 and self.bios_off():
                if self.vs:
                    self.vs += 1
                    if self.vs == 3:
                        self.al_os_parada(self.pedido, self.pc_ret)
                        return 0xFF
                    return 0xFC
                if a >= 0xFFFA and a < 0xFFFC:
                    est = self.ss_est
                    v = super().rd(a)
                    if self.ss_est == 1 or est == 1 and self.ss_est == 2:
                        return v                                     # el gancho
                    if est == 2 or self.x_on:                        # la salida
                        f = self.falta()
                        if a == 0xFFFA:
                            self.x_st = f is not None
                            if self.x_st:
                                return 0x00
                        elif self.x_st:
                            self.x_on = True
                            self.al_os_parada(f, 0x5FF8)
                            return 0x80
                        else:
                            self.x_on = False
                elif self.ss_est == 0 and self.falta() is not None:
                    self.pedido, self.pc_ret, self.vs = self.falta(), a, 1
                    return 0x6C
                p = self.mapa.paginas()[a >> 13 & 3]
                if not self.tabla[p] & 0x80:
                    self.basura.append((self.cpu.pc, a))
                    return 0xFF
                h = self.tabla[p] & 0x1F
                self.refs |= 1 << h
                return self.prgrom[h << 14 | a & 0x3FFF]
        elif self.mapper == 0xFF and self.rbf() >= 111 and 0x5FE0 <= a < 0x6000:
            if a < 0x5FF0:
                return self.refs >> 8 * (a & 3) & 0xFF
            f = self.mapa_j and self.falta_j()
            return {0x5FF0: self.ctrl_j, 0x5FF1: self.mask_j, 0x5FF4: 0x80 if f is not None else 0, 0x5FF5: f or 0,
                    0x5FF7: self.x_on << 7 | self.fpga.get(149, 0) & 1, 0x5FF8: 0x4D if self.pend else 0, 0x5FF9: self.pedido,
                    0x5FFA: self.ctrl_j, 0x5FFB: self.mask_j, 0x5FFD: self.pc_ret & 0xFF, 0x5FFE: self.pc_ret >> 8}.get(a, 0)
        return super().rd(a)

    def falta_j(self):
        return next((p for p in self.mapa_j.paginas() if not self.tabla[p] & 0x80), None)

    def wr(self, a, v):
        if self.mapper != 0xFF and 0x2000 <= a < 0x4000 and a & 7 < 2:
            if a & 7:
                self.mask_j = v
            else:
                self.ctrl_j = v
        if self.mapper == 0xFF and a == 0x4401 and self.rbf() >= 111:
            if self.sel == 145:
                self.c_idx = v
            elif self.sel == 146:
                self.tabla[self.c_idx] = v
                self.c_idx = self.c_idx + 1 & 0xFF
            elif self.sel == 147:
                self.refs = 0
            elif self.sel == 144:
                self.pend = 0
        apu = self.m4k[0x1C0 + (a & 0x1F)] if self.pend and 0x4000 <= a < 0x4018 else None
        antes = self.mapper
        super().wr(a, v)
        if apu is not None:                                          # lo que escribe el OS en una parada no es del juego
            self.m4k[0x1C0 + (a & 0x1F)] = apu
        if antes == 0xFF and self.mapper != 0xFF and self.mapa_j is not None:
            self.mapa, self.mapa_j = self.mapa_j, None
        if len(self.fpga_cfgs) != self.ncfg and not self.configurando:
            self.ncfg = len(self.fpga_cfgs)
            self.tabla = bytearray(256)
            self.borrar_parada()

    def borrar_parada(self):
        self.pend = self.vs = self.refs = 0
        self.x_on = self.x_st = False
        self.mapa_j = None

    def reset_consola(self):
        self.borrar_parada()
        self.fpga.pop(149, None)
        super().reset_consola()
