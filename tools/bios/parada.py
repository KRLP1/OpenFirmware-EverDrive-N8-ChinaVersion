"""parada.py — maquina.py con un RBF de ROM grandes con caché de bancos (hdl/rtl/n8_os_iface.v): las paradas y los save states.

GPL-3.0-or-later. Ver docs/multijuego.md y docs/save-states-diseno.md («ROM grandes»). El RBF de mentira de la tarjeta empieza
por «RBFnnn». El mapper sale de ss_mapas.py (GRANDES); su modelo da en paginas() la página de cada ventana de 8 KiB y en `cache`,
de qué tipo es: 5 (117: páginas de 8 KiB, la CHR desde la 128), 16 (113, 115 y 116: páginas de 16 KiB), 512 (111, 112 y 114: trozos), 53, 118 (páginas de 8 KiB con huecos, PRG y
CHR), 119 y 121 (igual, con el hueco fijo).
  - una lectura de la ROM con alguna ventana sin su página: JMP ($FFFC) y modo OS, con la página en $5FF9;
  - en el gancho y en el modo SS no hay paradas; en el jmp ($FFFA) de la salida, si falta algo, el vector es $8000 y la vuelta
    es a $5FF8, donde la FPGA sirve JMP ($FFFA);
  - una parada conserva los registros del mapper, los save states (reg 149) y lo espiado; RESET lo borra.
"""
from maquina import Maquina, solo_es
import ss_mapas


class Parada(Maquina):
    ROJO = True
    def __init__(self, *k, **kw):
        self.tabla, self.c_idx, self.refs = bytearray(256), 0, 0
        self.tabla_chr, self.lado, self.trozo, self.info = bytearray(256), 0, 0, 0
        self.ult = (0x8000, 0)                  # la última escritura del juego en $8000-$FFFF
        self.v_b = 0xFA                         # el vector que sirve $5FF8
        self.pend, self.vs, self.pedido, self.pc_ret = 0, 0, 0, 0
        self.x_on = self.x_st = False
        self.ctrl_j = self.mask_j = 0
        self.mapa_j = None                      # los registros del mapper durante una parada
        self.ncfg = self.info_p = 0
        self.paradas = []                       # (página pedida, por dónde seguía el juego)
        self.c_seg = None                       # la dirección que seguiría a la última lectura sin su página
        self.c_rm = None                        # lanzador en la RAM: (dirección de vuelta, página que falta)
        self.ult_w = self.ult_b = False         # el acceso anterior: escritura que no es de la pila; de un banco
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
        return self.mapper != 0xFF and self.rbf() >= 111 and hasattr(self.mapa, 'cache')

    def mapper_reiniciar(self):
        super().mapper_reiniciar()
        r = self.rbf() if self.mapper != 0xFF else 0
        if ss_mapas.GRANDES.get(r):
            n53 = r == 113 and self.fpga.get(141, 0) & 15
            self.mapa = ss_mapas.modelo(53 if n53 else ss_mapas.GRANDES[r], self.mapa.cfg if self.mapa else 0, self.fpga.get(141, 0) >> 4)

    def falta(self, a=0xFFFA):
        """La primera página que falta (en los trozos, el de la dirección `a`), o None. Deja en self.info el $5FEA de la FPGA."""
        m = self.mapa if self.mapper != 0xFF else self.mapa_j
        c = m.cache
        self.info = m.info() if hasattr(m, 'info') else 0
        if c == 53:
            return m.r[0] & 15 if m.r[0] & 16 and self.tabla[0] != 0x80 | m.r[0] & 15 else None
        if c == 512:
            h = m.paginas()[a >> 13 & 3] >> 6
            return h if h != self.trozo else None
        if c == 5:
            return next((p for p in m.paginas() + m.paginas_chr() if p is not None and not self.tabla[p] & 0x80), None)
        for lado in (0, 1) if c > 16 else (0,):
            t = self.tabla_chr if lado else self.tabla
            for p in m.paginas_chr() if lado else m.paginas():
                if p is None:
                    continue
                v = t[p & (63 if c > 118 else 255)]
                if not v & 0x80 or c == 118 and v >> 5 & 3 != p >> 8 or c > 118 and v & 3 != p >> 6:
                    if c > 16:
                        self.info = lado << 7 | (p >> 8 << 5 if c == 118 else 0) | m.tamanos()[lado]
                    return p & 255
        return None

    def fisica(self, a):
        """La dirección en la SRAM PRG de una lectura de $8000-$FFFF, o None si su página no está o no hay ROM."""
        m, w = self.mapa, a >> 13 & 3
        c = m.cache
        if c == 53:
            if not m.r[0] & 16:
                return 0x20000 | a & 0x7FFF
            return (7 if a & 0x4000 else m.r[1]) << 14 | a & 0x3FFF
        p = m.paginas()[w]
        if p is None:
            return None
        if c == 512:
            return (p & 63) << 13 | a & 0x1FFF
        if c > 118:
            return (p & 63) << 13 | a & 0x1FFF
        v = self.tabla[p & 255]
        if not v & 0x80:
            return None
        h = v & (0x3F if c == 5 else 0x1F)
        self.refs |= 1 << h
        if c in (5, 118):
            return h << 13 | a & 0x1FFF
        b = m.bajos()[w] if hasattr(m, 'bajos') else w & 1
        return h << 14 | b << 13 | a & 0x1FFF

    def ss_on(self):
        return self.mapper != 0xFF and bool(self.fpga.get(149 if self.rbf() >= 111 else 144, 0) & 1)

    def al_os_parada(self, pagina, pc):
        self.paradas.append((pagina, pc))
        self.pedido, self.pc_ret, self.pend, self.vs = pagina, pc, 1, 0
        self.info_p, self.c_rm = self.info, None
        self.mapa_j = self.mapa
        if self.rbf() == 112:
            self.mapa_j.reiniciar()                                  # (el 228 pierde sus registros: el OS repite la escritura)
        self.mapper, self.ss_est, self.ss_os = 0xFF, 0, False
        self.fpga[142] = self.fpga[143] = 0xFF

    def ram_mmc5(self, a, w=False):
        """La ventana $6000 del juego en el MMC5 (y el 176): el banco de $5113 (mapper_mmc5.v, bank6). None en los demás."""
        if 0x6000 <= a < 0x8000 and self.en_juego() and not self.ss_os and self.mapa.cache == 5:
            return (self.mapa.reg.get(0x5113, 0) & 7) << 13 | a & 0x1FFF
        if 0x4200 <= a < 0x4400 and self.ss_est:                    # en el gancho, la M4K del motor (ss_m4k_w y cpu_drive)
            return None
        if 0x4020 <= a < 0x8000 and self.rbf() == 115 and self.en_juego() and not self.ss_os:      # el FK23C: los 32 KiB, por $A001
            b = self.mapa.b
            if a >= 0x6000:
                return (b[3] & 3 if b[5] & 0x20 else 0) << 13 | a & 0x1FFF
            if b[5] & 0x20 and not (w and a & 0x1000 and b[5] & 0x40):       # $4020-$5FFF: el banco siguiente
                return (b[3] + 1 & 3) << 13 | a & 0x1FFF

    def rd(self, a):
        if (r := self.ram_mmc5(a)) is not None:
            return self.prgram[r]
        ult_w, ult_b, self.ult_w, self.ult_b = self.ult_w, self.ult_b, False, False
        if self.en_juego() and not self.ss_os:
            if ult_b and a < 0x2000 and self.c_rm is None and self.ss_est == 0 and self.falta() is not None:
                self.c_rm = a, self.falta()                          # c_rm_ini: el opcode siguiente está en la RAM; no para aún
            if self.x_on and 0x5FF8 <= a <= 0x5FFA:
                return (0x6C, self.v_b, 0xFF)[a - 0x5FF8]
            if a >= 0x8000 and self.bios_off():
                if self.vs:
                    self.vs += 1
                    if self.vs == 3:
                        self.al_os_parada(self.pedido, self.pc_ret)
                        return 0xFF
                    return 0xFC
                if a in (0xFFFC, 0xFFFD) and self.mapa.cache in (53, 118, 119, 121) and not self.x_on:     # el RESET del juego
                    f = self.falta()
                    if a == 0xFFFC and f is not None:
                        self.x_st = True
                        return 0x00
                    if a == 0xFFFD and self.x_st:
                        self.x_st, self.x_on, self.v_b = False, True, 0xFC
                        self.al_os_parada(f, 0x5FF8)
                        return 0x80
                if a == 0xFFFC:
                    self.x_on = False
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
                            self.x_on, self.v_b = True, 0xFA
                            self.al_os_parada(f, 0x5FF8)
                            return 0x80
                        else:
                            self.x_on = False
                elif self.ss_est == 0 and self.c_rm:
                    if ult_w or self.fisica(a) is None and a == self.cpu.pc:      # un opcode de la ROM: para y vuelve a la RAM
                        (self.pc_ret, self.pedido), self.vs = self.c_rm, 1
                        return 0x6C
                    if self.fisica(a) is None:
                        # un dato: basura hasta que el lanzador se repita. En dos lecturas seguidas (el JMP ($FFFC) de la RAM), $6C y $FC:
                        # la CPU salta a $FC6C y la parada cae en ese opcode
                        self.c_seg = None if a == self.c_seg else a + 1
                        return 0x6C if self.c_seg else 0xFC
                elif self.ss_est == 0 and self.falta(a) is not None and not (self.mapa.cache == 5 and a >= 0xFFFA):   # (c_op: solo en un opcode)
                    self.pedido, self.pc_ret, self.vs = self.falta(a), a, 1
                    return 0x6C
                p = self.fisica(a)
                if p is None:
                    self.basura.append((self.cpu.pc, a))
                    return 0xFF
                return self.prgrom[p]
        elif self.mapper == 0xFF and self.rbf() >= 111 and 0x5FE0 <= a < 0x6000:
            f = self.falta() if self.mapa_j else None
            if 0x5FE8 <= a < 0x5FF0 and self.mapa_j and self.mapa_j.cache > 16:
                return (0x80 if f is not None else 0, f or 0, self.info, 0)[a & 3]
            if a < 0x5FF0 and self.mapa_j and self.mapa_j.cache == 5:           # 8 bytes de la PRG y 8 de la CHR
                r = self.refs if a < 0x5FE8 else sum(1 << (self.tabla[p] & 63) for p in self.mapa_j.paginas_chr() if self.tabla[p] & 0x80)
                return r >> 8 * (a & 7) & 0xFF
            if a < 0x5FF0:
                return self.refs >> 8 * (a & 3) & 0xFF if a < 0x5FE4 else 0
            if self.mapa_j and self.mapa_j.cache == 512 and 0x5FFA <= a <= 0x5FFC:
                return (self.ult[0] & 0xFF, self.ult[0] >> 8, self.ult[1])[a - 0x5FFA]
            return {0x5FF0: self.ctrl_j, 0x5FF1: self.mask_j, 0x5FF4: 0x80 if f is not None else 0, 0x5FF5: f or 0,
                    0x5FF7: self.x_on << 7 | self.fpga.get(149, 0) & 1, 0x5FF8: 0x4D if self.pend else 0, 0x5FF9: self.pedido,
                    0x5FFA: self.ctrl_j, 0x5FFB: self.mask_j, 0x5FFC: self.info_p, 0x5FFF: self.trozo, 0x5FFD: self.pc_ret & 0xFF, 0x5FFE: self.pc_ret >> 8}.get(a, 0)
        return super().rd(a)

    def wr(self, a, v):
        self.ult_w = not 0x100 <= a < 0x200
        if (r := self.ram_mmc5(a, True)) is not None:
            self.prgram[r] = v
            return
        # (c_ram: solo los de páginas de 16 KiB; c_ram5: en el 115 y el 116, también $5000-$5FFF)
        self.ult_b = self.en_juego() and not self.ss_os and self.mapa.cache == 16 and (a >= 0x8000 or a >> 12 == 5 and self.rbf() != 113)
        if self.mapper != 0xFF and self.c_rm is None and 0x2000 <= a < 0x4000 and a & 7 < 2:
            if a & 7:
                self.mask_j = v
            else:
                self.ctrl_j = v
                if hasattr(self.mapa, 'spr16'):
                    self.mapa.spr16 = v >> 5 & 1                     # (el MMC5 usa los dos juegos de CHR con sprites de 8x16)
        if self.mapper != 0xFF and a >= 0x8000 and not self.ss_os:
            self.ult = (a, v)
        if self.mapper == 0xFF and a == 0x4401 and self.rbf() >= 111:
            if self.sel == 145:
                self.c_idx = v
            elif self.sel == 146:
                (self.tabla_chr if self.lado else self.tabla)[self.c_idx] = v
                self.c_idx = self.c_idx + 1 & 0xFF
            elif self.sel == 147:
                self.refs = 0
            elif self.sel == 148:
                self.lado = v & 1
            elif self.sel == 144:
                self.pend, self.trozo = 0, v & 63
        apu = self.m4k[0x1C0 + (a & 0x1F)] if self.pend and 0x4000 <= a < 0x4018 else None
        antes = self.mapper
        super().wr(a, v)
        if apu is not None:                                          # lo que escribe el OS en una parada no es del juego
            self.m4k[0x1C0 + (a & 0x1F)] = apu
        if antes == 0xFF and self.mapper != 0xFF and self.mapa_j is not None:
            self.mapa, self.mapa_j = self.mapa_j, None
        if len(self.fpga_cfgs) != self.ncfg and not self.configurando:
            self.ncfg = len(self.fpga_cfgs)
            self.tabla, self.tabla_chr, self.lado = bytearray(256), bytearray(256), 0
            self.borrar_parada()

    def borrar_parada(self):
        self.pend = self.vs = self.refs = self.info_p = 0
        self.x_on = self.x_st = False
        self.mapa_j = self.c_rm = None
        self.ult_w = self.ult_b = False

    def reset_consola(self):
        self.borrar_parada()
        self.fpga.pop(149, None)
        super().reset_consola()
