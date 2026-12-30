"""ss_mapas.py — los mappers con save states (fase 3): un modelo de cada uno y su tabla de reposición.

GPL-3.0-or-later. Ver docs/save-states-diseno.md («Plan de la fase 3»).

Es la fuente única de tres cosas que tienen que cuadrar:
  - el modelo de cada mapper (lo que exporta su `sst` en hdl/rtl tras unas escrituras de la CPU): lo usa el modelo del
    motor de tools/bios/maquina.py y el generador de vectores del banco hdl/sim/tb_ss_mapas.v (gen_ss_mapas.py), que
    comprueba que el HDL exporta lo mismo que el modelo y que reponer con la tabla deja el mapper igual;
  - la tabla de reposición (las escrituras que el programa de salida hace al cargar), que os/herramientas/ss_tablas.py
    convierte en os/build/ss_tablas.inc para el overlay 4 (os/src/ss.s);
  - qué mappers se admiten.

Al cargar hay dos programas en la M4K (os/src/ss_prog.s los monta desde estas tablas): los PREVIOS (`previa`; fase 4b), tantos
como hagan falta, que salen del modo SS, escriben y vuelven a entrar, con la pantalla apagada y antes de reponer la RAM de la
consola; y el de SALIDA (`tabla` y lo especial), que ya sigue al juego: ahí van los registros con contadores de IRQ.

Una tabla es una lista de entradas:
  ('w', dir, origen)   escribir en dir. origen: ('b', i) el byte i exportado; ('d', i, n) el byte i >> n (los bits de más, el
                       chip no los mira); ('k', c) la constante c; ('o', i) el byte i | (dir & $FF), escrito en dir & $FF00;
                       ('s', lo) el byte $4200 + lo de la copia (lo que guardó el espía de la FPGA: lo = $30-$BF);
                       ('a', i, j) el byte j, escrito en dir | byte i | byte i + 1 << 8 (fase 6a: los mappers que guardan la dirección).
  ('si', i, mascara)   si (byte i & mascara) == 0, se salta la entrada siguiente.
Solo en los previos:
  ('sec', dir, lo, n, paso)    n escrituras de la copia desde lo, en dir, dir + paso...
  ('par', dir, i0, lo, n)      n parejas: i0 + k en dir y la copia lo + k en dir | $20 (el puerto FM del VRC7)
  ('esp', c)                   código propio: 1 N163 (lecturas de $4800 hasta la posición guardada), 2 FDS (la tabla del
                               modulador), 3 MMC5 (la ExRAM) y 4 MMC5 ($2000 sin el NMI: el tamaño de los sprites)
La copia va en la cabecera del bloque, +112..+255 ($4230-$42BF).
Codificación para el OS: dir alta, dir baja, origen: $00-$7F byte (bits 3-0) >> n (bits 6-4); $80 c: constante; $81 lo: copia;
$82 i: byte | dir baja; $83 lo n paso; $84 i0 lo n; $85 i j: el byte j en dir | bytes i, i + 1;
$86 i n: los bytes i, i + 1... (16 o más: de la copia) en dir, dir + 1... (codificar_tabla los junta). Condición: $00, máscara, byte. Especial: $01, código. Fin: $FF.
`especial`: lo que el residente hace además, después de la tabla: 0 nada, 1 MMC1 (el serie), 2 MMC3 (R0-R7 y lo demás);
3 MMC2/MMC4: al restaurar (también tras guardar) lee por $2007 $0FD8/$0FE8 y $1FD8/$1FE8 para dejar los latches como
estaban (los mueven las lecturas de la PPU del modo SS); 4 el 96: igual, con una lectura de $2xD8 desde fuera de las nametables.

Fase 6a: las tablas de las clases con `grupo` = 2 van en el overlay 2, y al lanzar ss.s copia la del juego al banco 8 (SS_TABLA); las
demás siguen en el overlay 4. Los mappers de 256 en adelante llevan en el OS un número interno de un byte (ALIAS). `repon`: el
programa de la M4K está escribiendo (señal del motor, ss_motor.v): algunos registros solo se pueden escribir así.
"""
import os


ESP_NADA, ESP_MMC1, ESP_MMC3, ESP_MMC2, ESP_OEKA = 0, 1, 2, 3, 4
COPIA, COPIA_N = 0x30, 144      # la copia del espía: $4230-$42BF
PV_N163, PV_FDS, PV_EXRAM, PV_PPU = 1, 2, 3, 4
# VRC7: los registros FM que existen. $x9-$xF (x = 1-3) son espejos de $x0-$x6 en el chip (emu2413/Mesen2 y vrc7_fm.v): el
# espía guarda la escritura en el registro de verdad y al cargar solo se reponen estos 26 (escribir los demás pisaba $30-$35).
FM_REGS = [i for i in range(0x40) if (i & 0x0F) < 6 or i < 8]


def fm_real(i):
    """El registro FM que escribe de verdad el índice i (< $40) en el VRC7."""
    return i - 9 if i >= 0x10 and (i & 0x0F) >= 9 else i


def _rom(a):
    return a >= 0x8000


def _w6000(a):
    return 0x6000 <= a < 0x8000


class Mapa:
    """Un mapper: estado, escrituras de la CPU (dirección de 16 bits) y exportación (16 bytes; None = no se compara)."""
    numeros = ()
    especial = ESP_NADA
    sin_comparar = ()
    grupo = 1                       # 2: su tabla va en el overlay 2 (fase 6a en adelante)
    gancho = False                  # el NMI enganchado: las lecturas no son del juego
    repon = False                   # el programa de la M4K está escribiendo (lo ponen maquina.py y gen_ss_mapas.py)

    def __init__(self, mapper, cfg=0, sub=0):
        self.m, self.cfg, self.sub = mapper, cfg, sub
        self.reiniciar()

    def reiniciar(self):
        pass

    def escribir(self, a, v):
        pass

    def bytes(self):
        return []

    def exportar(self):
        b = list(self.bytes())
        return b + [0] * (16 - len(b))

    def ppu_leer(self, a):
        """Una lectura de la PPU (solo la ven los latches del MMC2/MMC4)."""

    def ppu_bus(self, a):
        """La dirección que la PPU tiene en su bus, aunque no lea (solo la mira el 96)."""

    def espia(self, a, v):
        """Si el espía de la FPGA copia esta escritura (se llama ANTES de `escribir`): (lo, dato), a $4200 + lo."""
        return None

    def leer(self, a):
        """Una lectura de la CPU en $4020-$7FFF: el dato si lo conduce el chip (y sus efectos) o None."""
        return None

    @staticmethod
    def copia_inicial(mapper):
        """Los bytes de la copia que no son 0 al lanzar (los valores de encendido del chip): {lo: valor}."""
        return {}

    @staticmethod
    def previa(mapper):
        return []

    @staticmethod
    def tabla(mapper):
        return []


# ----------------------------------------------------------------------------------------------- fases 1 y 2
class UxROM(Mapa):
    numeros = (2, 180)

    def reiniciar(self):
        self.bank = 0

    def escribir(self, a, v):
        if _rom(a):
            self.bank = v & 0x1F

    def bytes(self):
        return [self.bank]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x8000, ('b', 0))]


class CNROM(Mapa):
    numeros = (3, 185)

    def reiniciar(self):
        self.ultimo = 0

    def escribir(self, a, v):
        if _rom(a):
            self.ultimo = v

    def bytes(self):
        return [self.ultimo]

    tabla = UxROM.tabla


class AxROM(Mapa):
    numeros = (7,)

    def reiniciar(self):
        self.bank = self.nt = 0

    def escribir(self, a, v):
        if _rom(a):
            self.bank, self.nt = v & 15, (v >> 4) & 1

    def bytes(self):
        return [self.nt << 4 | self.bank]

    tabla = UxROM.tabla


class MMC1(Mapa):
    """Control, CHR 0, CHR 1, PRG, el serie y su cuenta (el residente lo repone con su código: especial 1)."""
    numeros = (1, 155)
    especial = ESP_MMC1

    def reiniciar(self):
        self.r = [0x0C, 0, 0, 0, 0, 0]

    def escribir(self, a, v):
        if not _rom(a):
            return
        r = self.r
        if v & 0x80:
            r[4] = r[5] = 0
            r[0] |= 0x0C
        elif r[5] == 4:
            r[(a >> 13) & 3] = ((v & 1) << 4) | (r[4] >> 1)
            r[4] = r[5] = 0
        else:
            r[4] = ((v & 1) << 4) | (r[4] >> 1)
            r[5] += 1

    def bytes(self):
        return self.r


class MMC3(Mapa):
    """MMC3 y sus variantes con registro de fuera. 0-7 R0-R7, 8 $8000, 9 $A000, 10 $A001, 11 latch, 12 IRQ activa,
    13 contador (informativo), 14 el registro de fuera (37, 47, 115, 189), 15 CHR A18 del 115."""
    numeros = (4, 118, 119, 37, 47, 115, 189)
    especial = ESP_MMC3
    sin_comparar = (13,)

    def reiniciar(self):
        self.r = [0, 2, 4, 5, 6, 7, 0, 1, 0, 0, 0, 0, 0]
        self.ext = self.ext_chr = 0

    def escribir(self, a, v):
        r, m = self.r, self.m
        if 0x4000 <= a < 0x8000:
            if m in (37, 47) and a >= 0x6000:
                self.ext = v
            elif m == 115 and a >= 0x4100 and (a & 0x3F00) != 0 and (a & 0x3FFF) != 0x1080:
                if a & 1:
                    self.ext_chr = v & 1
                else:
                    self.ext = v
            elif m == 189 and (a & 0x3FFF) >= 0x0120:
                self.ext = v
            return
        if not _rom(a):
            return
        k = ((a >> 12) & 6) | (a & 1)
        if k == 0:
            r[8] = v
        elif k == 1:
            r[r[8] & 7] = v & (0x3F if (r[8] & 7) >= 6 else 0xFF)
        elif k == 2:
            r[9] = v & 3
        elif k == 3:
            r[10] = v & 0xC0
        elif k == 4:
            r[11] = v
        elif k in (6, 7):
            r[12] = k & 1

    def bytes(self):
        return [x & 0xFF for x in self.r] + [0, self.ext, self.ext_chr]

    @staticmethod
    def tabla(mapper):
        if mapper in (37, 47, 189):
            return [('w', 0x6000, ('b', 14))]
        if mapper == 115:
            return [('w', 0x6000, ('b', 14)), ('w', 0x6001, ('b', 15))]
        return []


# ----------------------------------------------------------------------------------------------- fase 3a
class Uno(Mapa):
    """Discretos de un registro: el byte exportado es lo que se escribe (`dir`) y `desde` dice qué escrituras ve."""
    dir = 0x8000

    def reiniciar(self):
        self.b = 0

    def ve(self, a):
        return _rom(a)

    def guardar(self, v):
        return v

    def escribir(self, a, v):
        if self.ve(a):
            self.b = self.guardar(v)

    def bytes(self):
        return [self.b]

    @classmethod
    def tabla(cls, mapper):
        return [('w', cls.dir, ('b', 0))]


class ColorDreams(Uno):
    numeros = (11, 144)
    dir = 0x8001                            # el 144 no ve $8000

    def ve(self, a):
        return _rom(a) and not (self.m == 144 and a == 0x8000)

    def guardar(self, v):
        return v & 0xF3


class GxROM(Uno):
    numeros = (66,)

    def guardar(self, v):
        return v & 0x33


class Nina03(Uno):
    numeros = (79, 146)
    dir = 0x5100                            # $4100 en el juego; en la NES el dato de $4100-$41FF no llega a la FPGA

    def ve(self, a):
        return 0x4000 <= a < 0x6000 and a & 0x100

    def guardar(self, v):
        return v & 0x0F


class HES(Nina03):
    numeros = (113,)

    def reiniciar(self):
        self.b = (self.cfg & 1) << 7

    def guardar(self, v):
        return v


class Jaleco87(Uno):
    numeros = (87,)
    dir = 0x6000

    def ve(self, a):
        return _w6000(a)

    def guardar(self, v):
        return v & 3


class Sachen148(Uno):
    numeros = (148,)

    def guardar(self, v):
        return v & 0x0F


class Bandai152(Uno):
    numeros = (152,)


class Sunsoft1(Jaleco87):
    numeros = (184,)

    def guardar(self, v):
        return v & 0x77


class Jaleco86(Jaleco87):
    numeros = (86,)

    def ve(self, a):
        return 0x6000 <= a < 0x7000

    def guardar(self, v):
        return v & 0x73


class Jaleco140(Jaleco87):
    numeros = (140,)

    def guardar(self, v):
        return v & 0x3F


class Bandai70(Mapa):
    """Byte 0 = el registro; byte 1 = el mismo con D7 = 1 si ya se usó la pantalla única (se escribe antes)."""
    numeros = (70,)

    def reiniciar(self):
        self.b = self.ctl = 0

    def escribir(self, a, v):
        if _rom(a):
            self.b = v
            if v & 0x80:
                self.ctl = 1

    def bytes(self):
        return [self.b, self.b | (self.ctl << 7)]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x8000, ('b', 1)), ('w', 0x8000, ('b', 0))]


class Camerica(Mapa):
    numeros = (71,)

    def reiniciar(self):
        self.prg = self.ctl = self.nt = 0

    def escribir(self, a, v):
        if a >= 0xC000:
            self.prg = v & 15
        elif 0x9000 <= a < 0xA000:
            self.ctl, self.nt = 1, (v >> 4) & 1

    def bytes(self):
        return [self.prg, self.ctl << 7 | self.nt << 4]

    @staticmethod
    def tabla(mapper):
        return [('w', 0xC000, ('b', 0)), ('si', 1, 0x80), ('w', 0x9000, ('b', 1))]


class Quattro(Mapa):
    numeros = (232,)

    def reiniciar(self):
        self.blk = self.page = 0

    def escribir(self, a, v):
        if _rom(a):
            if a < 0xC000:
                self.blk = (v >> 3) & 3
            else:
                self.page = v & 3

    def bytes(self):
        return [self.blk << 3, self.page]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x8000, ('b', 0)), ('w', 0xC000, ('b', 1))]


class BNROM(Mapa):
    """34: BNROM (CHR-RAM: un registro en $8000) o NINA-001 (CHR-ROM: $7FFD-$7FFF). Byte 3 = 1 si es NINA-001."""
    numeros = (34,)

    def reiniciar(self):
        self.prg = self.c0 = self.c1 = 0

    def escribir(self, a, v):
        if self.cfg & 0x80:
            if _rom(a):
                self.prg = v & 15
        elif 0x7FFD <= a <= 0x7FFF:
            if a & 3 == 1:
                self.prg = v & 15
            elif a & 3 == 2:
                self.c0 = v & 31
            else:
                self.c1 = v & 31

    def bytes(self):
        return [self.prg, self.c0, self.c1, 0 if self.cfg & 0x80 else 1]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x8000, ('b', 0)),
                ('si', 3, 1), ('w', 0x7FFD, ('b', 0)),
                ('si', 3, 1), ('w', 0x7FFE, ('b', 1)),
                ('si', 3, 1), ('w', 0x7FFF, ('b', 2))]


class Namco108(Mapa):
    """206 y sus variantes 76, 88, 95 y 154: R0-R7 y el registro elegido, con la pantalla única del 154 en D6."""
    numeros = (206, 76, 88, 95, 154)

    def reiniciar(self):
        self.r = [0, 2, 4, 5, 6, 7, 0, 1]
        self.sel = self.pant = 0

    def escribir(self, a, v):
        if _rom(a):
            if self.m == 154:                       # D6 de cualquier escritura
                self.pant = v & 0x40
            if a & 1 == 0:
                self.sel = v & 7
            else:
                self.r[self.sel] = v & (0x3F if self.sel < 6 else 0x0F)

    def bytes(self):
        return self.r + [self.pant | self.sel, 0]

    @staticmethod
    def tabla(mapper):
        t = []
        for i in range(8):
            t += [('w', 0x8000, ('k', i)), ('w', 0x8001, ('b', i))]
        return t + [('w', 0x8000, ('b', 8))]


class Taito33(Mapa):
    """33 (TC0190) y 48 (TC0690, con IRQ por A12): PRG 0-1, CHR 0-5, espejo, latch (como se escribe) e IRQ activa."""
    numeros = (33, 48)

    def reiniciar(self):
        self.p0 = self.p1 = 0
        self.c = [0] * 6
        self.mir = 0 if self.cfg & 1 else 1
        self.latch = self.en = 0

    def escribir(self, a, v):
        if not _rom(a):
            return
        if self.m == 48 and a >= 0xC000:
            if a & 0x2000:
                self.mir = (v >> 6) & 1
            elif a & 3 == 0:
                self.latch = ~v & 0xFF
            elif a & 3 == 2:
                self.en = 1
            elif a & 3 == 3:
                self.en = 0
        elif a < 0xC000:
            k = ((a >> 11) & 4) | (a & 3)
            if k == 0:
                self.p0 = v & 0x3F
                if self.m != 48:
                    self.mir = (v >> 6) & 1
            elif k == 1:
                self.p1 = v & 0x3F
            else:
                self.c[k - 2] = v

    def bytes(self):
        return [self.mir << 6 | self.p0, self.p1] + self.c + [self.mir << 6, ~self.latch & 0xFF, self.en]

    @staticmethod
    def tabla(mapper):
        t = [('w', 0x8000 + i, ('b', i)) for i in range(4)] + [('w', 0xA000 + i, ('b', 4 + i)) for i in range(4)]
        if mapper == 48:
            t += [('w', 0xE000, ('b', 8)), ('w', 0xC000, ('b', 9)), ('w', 0xC001, ('k', 0)), ('w', 0xC003, ('k', 0)),
                  ('si', 10, 1), ('w', 0xC002, ('k', 0))]
        return t


# ----------------------------------------------------------------------------------------------- fase 3b
class MMC2(Mapa):
    """9 (MMC2) y 10 (MMC4): PRG, CHR FD/FE izquierda y derecha, espejo y los latches (bit 0 izquierdo, bit 1 derecho)."""
    numeros = (9, 10)
    especial = ESP_MMC2

    def reiniciar(self):
        self.r = [0] * 5
        self.mir = 0 if self.cfg & 1 else 1
        self.ll = self.lr = 1

    def escribir(self, a, v):
        if _rom(a):
            p = (a >> 12) & 7
            if p == 2:
                self.r[0] = v & 15
            elif 3 <= p <= 6:
                self.r[p - 2] = v & 31
            elif p == 7:
                self.mir = v & 1

    def ppu_leer(self, a):
        a &= 0x3FFF
        if (a == 0x0FD8) if self.m == 9 else (a >> 3 == 0x1FB):
            self.ll = 0
        if (a == 0x0FE8) if self.m == 9 else (a >> 3 == 0x1FD):
            self.ll = 1
        if a >> 3 == 0x3FB:
            self.lr = 0
        if a >> 3 == 0x3FD:
            self.lr = 1

    def bytes(self):
        return self.r + [self.mir, self.lr << 1 | self.ll]

    @staticmethod
    def tabla(mapper):
        return [('w', 0xA000 + 0x1000 * i, ('b', i)) for i in range(6)]


VRC_LINEAS = {21: (0x42, 0x84), 22: (0x02, 0x01), 23: (0x05, 0x0A), 25: (0x0A, 0x05)}   # (A0, A1) de cada mapper


class VRC24(Mapa):
    """21, 22, 23, 25. 0 PRG 0, 1 PRG 1, 2 modo PRG (D1), 3 espejo, 4-11 CHR (nibble alto | bajo), 12 recarga, 13 control
    ({ciclo, activa, activa tras reconocer}), 14 contador. La tabla escribe en las dos líneas de cada variante a la vez
    (sirve con submapper 0, que mira las dos, y con los otros)."""
    numeros = (21, 22, 23, 25)
    sin_comparar = (14,)

    def reiniciar(self):
        self.p0 = self.p1 = self.mode = 0
        self.mir = 0 if self.cfg & 1 else 1
        self.lo, self.hi = [0] * 8, [0] * 8
        self.reload = self.cnt = self.en = self.en_ack = self.cyc = 0

    def lineas(self, a):
        m, sm = self.m, self.sub
        b = lambda n: (a >> n) & 1
        if m == 21:
            return ((b(1) | b(6)) if sm == 0 else b(6) if sm == 2 else b(1),
                    (b(2) | b(7)) if sm == 0 else b(7) if sm == 2 else b(2))
        if m == 23:
            return ((b(0) | b(2)) if sm == 0 else b(2) if sm == 2 else b(0),
                    (b(1) | b(3)) if sm == 0 else b(3) if sm == 2 else b(1))
        if m == 25:
            return ((b(1) | b(3)) if sm == 0 else b(3) if sm == 2 else b(1),
                    (b(0) | b(2)) if sm == 0 else b(2) if sm == 2 else b(0))
        return b(1), b(0)

    def escribir(self, a, v):
        if not _rom(a):
            return
        m, sm = self.m, self.sub
        vrc2x = sm != 0 and m in (23, 25) and sm == 3
        prg_mode = not vrc2x and ((m in (21, 25)) if sm == 0 else (m in (21, 23, 25)))
        irq = m != 22 and not vrc2x
        a0, a1 = self.lineas(a)
        p = (a >> 12) & 7
        if p == 0:
            self.p0 = v & 31
        elif p == 1:
            if not a1 or not prg_mode:
                self.mir = (v & 1) if (m == 22 or vrc2x) else v & 3
            else:
                self.mode = (v >> 1) & 1
        elif p == 2:
            self.p1 = v & 31
        elif p == 7:
            if irq:
                k = a1 << 1 | a0
                if k == 0:
                    self.reload = (self.reload & 0xF0) | (v & 15)
                elif k == 1:
                    self.reload = (self.reload & 15) | (v & 15) << 4
                elif k == 2:
                    self.en_ack, self.en, self.cyc = v & 1, (v >> 1) & 1, (v >> 2) & 1
                    if v & 2:
                        self.cnt = self.reload
                else:
                    self.en = self.en_ack
        else:
            i = ((p + 1) & 3) << 1 | a1
            if a0:
                self.hi[i] = v & 15
            else:
                self.lo[i] = v & 15

    def bytes(self):
        return ([self.p0, self.p1, self.mode << 1, self.mir] + [self.hi[i] << 4 | self.lo[i] for i in range(8)] +
                [self.reload, self.cyc << 2 | self.en << 1 | self.en_ack, self.cnt])

    @staticmethod
    def tabla(mapper):
        l0, l1 = VRC_LINEAS[mapper]
        t = [('w', 0x8000, ('b', 0)), ('w', 0x9000 | l1, ('b', 2)), ('w', 0x9000, ('b', 3)), ('w', 0xA000, ('b', 1))]
        for i in range(8):
            d = 0xB000 + 0x1000 * (i >> 1) + (l1 if i & 1 else 0)
            t += [('w', d, ('b', 4 + i)), ('w', d | l0, ('d', 4 + i, 4))]
        if mapper != 22:
            t += [('w', 0xF000, ('b', 12)), ('w', 0xF000 | l0, ('d', 12, 4)), ('w', 0xF000 | l1, ('b', 13))]
        return t


class SS88006(Mapa):
    """18. 0-2 PRG, 3-10 CHR, 11-12 recarga, 13-14 contador, 15 {espejo (bits 5-4), tamaño (bits 3-1), IRQ activa}.
    Contador exacto: se escribe como recarga, $F000 lo carga y luego la recarga de verdad."""
    numeros = (18,)
    sin_comparar = (13, 14)

    def reiniciar(self):
        self.prg = [0] * 3
        self.chr = [0] * 8
        self.rl = [0] * 4
        self.cnt = self.size = self.en = 0
        self.mir = 1 if self.cfg & 1 else 0

    def escribir(self, a, v):
        if not _rom(a):
            return
        pg, a10, n = (a >> 12) & 7, a & 3, v & 15
        def nib(x, hi):
            return (x & 0x0F) | n << 4 if hi else (x & 0xF0) | n
        if pg == 0:
            i = a10 >> 1
            self.prg[i] = nib(self.prg[i], a10 & 1)
        elif pg == 1:
            if not a10 & 2:
                self.prg[2] = nib(self.prg[2], a10 & 1)
        elif pg == 6:
            self.rl[a10] = n
        elif pg == 7:
            if a10 == 0:
                self.cnt = self.rl[3] << 12 | self.rl[2] << 8 | self.rl[1] << 4 | self.rl[0]
            elif a10 == 1:
                self.en = v & 1
                self.size = 3 if v & 8 else 2 if v & 4 else 1 if v & 2 else 0
            elif a10 == 2:
                self.mir = v & 3
        else:
            i = ((pg - 2) << 1) | (a10 >> 1)
            self.chr[i] = nib(self.chr[i], a10 & 1)

    def bytes(self):
        ctl = self.mir << 4 | (1 << self.size if self.size else 0) | self.en
        return self.prg + self.chr + [self.rl[1] << 4 | self.rl[0], self.rl[3] << 4 | self.rl[2],
                                      self.cnt & 0xFF, self.cnt >> 8, ctl]

    @staticmethod
    def tabla(mapper):
        t = []
        for i, d in enumerate((0x8000, 0x8002, 0x9000)):
            t += [('w', d, ('b', i)), ('w', d + 1, ('d', i, 4))]
        for i in range(8):
            d = 0xA000 + 0x1000 * (i >> 1) + 2 * (i & 1)
            t += [('w', d, ('b', 3 + i)), ('w', d + 1, ('d', 3 + i, 4))]
        t += [('w', 0xE000, ('b', 13)), ('w', 0xE001, ('d', 13, 4)), ('w', 0xE002, ('b', 14)), ('w', 0xE003, ('d', 14, 4)),
              ('w', 0xF000, ('k', 0)),
              ('w', 0xE000, ('b', 11)), ('w', 0xE001, ('d', 11, 4)), ('w', 0xE002, ('b', 12)), ('w', 0xE003, ('d', 12, 4)),
              ('w', 0xF001, ('b', 15)), ('w', 0xF002, ('d', 15, 4))]
        return t


class FME7(Mapa):
    """69. 0-7 CHR, 8 $6000, 9-11 PRG, 12 {comando, espejo}, 13 {contador activo, IRQ activa}, 14-15 contador (exacto)."""
    numeros = (69,)
    sin_comparar = (14, 15)

    def reiniciar(self):
        self.cmd = 0
        self.r = [0] * 12            # 0-7 CHR, 8 $6000, 9-11 PRG
        self.mir = 0 if self.cfg & 1 else 1
        self.ien = self.cen = self.cnt = 0

    def escribir(self, a, v):
        if 0x8000 <= a < 0xA000:
            self.cmd = v & 15
        elif 0xA000 <= a < 0xC000:
            c = self.cmd
            if c < 9:
                self.r[c] = v
            elif c < 12:
                self.r[c] = v & 0x3F
            elif c == 12:
                self.mir = v & 3
            elif c == 13:
                self.ien, self.cen = v & 1, v >> 7
            elif c == 14:
                self.cnt = (self.cnt & 0xFF00) | v
            else:
                self.cnt = (self.cnt & 0xFF) | v << 8

    def bytes(self):
        return self.r + [self.cmd << 4 | self.mir, self.cen << 7 | self.ien, self.cnt & 0xFF, self.cnt >> 8]

    @staticmethod
    def tabla(mapper):
        t = []
        for c in list(range(13)) + [14, 15, 13]:
            t += [('w', 0x8000, ('k', c)), ('w', 0xA000, ('b', c))]
        return t + [('w', 0x8000, ('d', 12, 4))]


class Namco210(Mapa):
    """210 (175 y 340). 0-7 CHR, 8 {es 175, RAM escribible}, 9 $E000, 10 $E000 con el espejo del 340 si ya se usó, 11-12
    PRG 1-2."""
    numeros = (210,)

    def reiniciar(self):
        self.chr = [0] * 8
        self.p = [0] * 3
        self.is175 = self.is340 = self.we = self.mir = 0

    def escribir(self, a, v):
        if not _rom(a):
            return
        if a < 0xC000:
            self.chr[(a >> 11) & 7] = v
            return
        k = (a >> 11) & 7
        if k == 0:
            self.is175, self.we = 1, v & 1
        elif k == 4:
            self.p[0], self.mir = v & 0x3F, v >> 6
            if self.mir:
                self.is340 = 1
        elif k == 5:
            self.p[1] = v & 0x3F
        elif k == 6:
            self.p[2] = v & 0x3F

    def bytes(self):
        m2 = 1 if self.is340 and self.mir == 0 else self.mir
        return self.chr + [self.is175 << 7 | self.we, self.mir << 6 | self.p[0], m2 << 6 | self.p[0], self.p[1], self.p[2]]

    @staticmethod
    def tabla(mapper):
        return ([('w', 0x8000 + 0x800 * i, ('b', i)) for i in range(8)] +
                [('si', 8, 0x80), ('w', 0xC000, ('b', 8)), ('w', 0xE000, ('b', 10)), ('w', 0xE000, ('b', 9)),
                 ('w', 0xE800, ('b', 11)), ('w', 0xF000, ('b', 12))])


class BandaiFCG(Mapa):
    """16, 153 y 159 (103.RBF). 0-7 CHR, 8 PRG, 9 espejo, 10 IRQ activa, 11-12 contador, 13-14 recarga, 15 SRAM del 153 (D5).
    Todo por $8000 (LZ93D50): el contador se escribe como recarga y $800A lo carga (exacto también en los FCG-1/2)."""
    numeros = (16, 153, 159)
    sin_comparar = (11, 12)

    def reiniciar(self):
        self.chr = [0] * 8
        self.prg = self.en = self.cnt = self.rl = 0
        self.mir = 0 if self.cfg & 1 else 1
        self.sram = 1

    def escribir(self, a, v):
        if not (_rom(a) or (self.m == 16 and _w6000(a))):
            return
        fcg = a < 0x8000
        k = a & 15
        if k < 8:
            self.chr[k] = v
        elif k == 8:
            self.prg = v & 15
        elif k == 9:
            self.mir = v & 3
        elif k == 10:
            self.en = v & 1
            if not fcg:
                self.cnt = self.rl
        elif k == 11:
            if fcg:
                self.cnt = (self.cnt & 0xFF00) | v
            else:
                self.rl = (self.rl & 0xFF00) | v
        elif k == 12:
            if fcg:
                self.cnt = (self.cnt & 0xFF) | v << 8
            else:
                self.rl = (self.rl & 0xFF) | v << 8
        elif k == 13 and self.m == 153:
            self.sram = (v >> 5) & 1

    def bytes(self):
        return self.chr + [self.prg, self.mir, self.en, self.cnt & 0xFF, self.cnt >> 8, self.rl & 0xFF, self.rl >> 8,
                           self.sram << 5]

    @staticmethod
    def tabla(mapper):
        t = [('w', 0x8000 + i, ('b', i)) for i in range(10)]
        t += [('w', 0x800B, ('b', 11)), ('w', 0x800C, ('b', 12)), ('w', 0x800A, ('b', 10)),
              ('w', 0x800B, ('b', 13)), ('w', 0x800C, ('b', 14))]
        if mapper == 153:
            t.append(('w', 0x800D, ('b', 15)))
        return t


class Datach(BandaiFCG):
    """157 (103.RBF). Como el 159, pero los registros de CHR no se reponen: con CHR-RAM no hacen nada, y escribir
    $8000-$8003 movería el reloj de la 24C01 del cartucho (Battle Rush). La EEPROM va aparte (ss_prog.s: eep_poner)."""
    numeros = (157,)
    sin_comparar = tuple(range(8)) + (11, 12)

    @staticmethod
    def tabla(mapper):
        return [e for e in BandaiFCG.tabla(mapper) if not 0x8000 <= e[1] < 0x8008]


class RAMBO1(Mapa):
    """64 y 158 (101.RBF). 0-9 R0-R9, 10 R15, 11 $8000 con los bits de modo (7-5), 12 $8000, 13 espejo, 14 latch,
    15 {IRQ activa, modo ciclo}."""
    numeros = (64, 158)

    def reiniciar(self):
        self.r = [0] * 11
        self.sel = 0
        self.mir = 0 if self.cfg & 1 else 1
        self.latch = self.en = self.cyc = 0

    def escribir(self, a, v):
        if not _rom(a):
            return
        k = ((a >> 12) & 6) | (a & 1)
        if k == 0:
            self.sel = v
        elif k == 1:
            s = self.sel & 15
            if s < 6 or s in (8, 9):
                self.r[s] = v
            elif s in (6, 7):
                self.r[s] = v & 0x3F
            elif s == 15:
                self.r[10] = v & 0x3F
        elif k == 2:
            self.mir = v & 1
        elif k == 4:
            self.latch = v
        elif k == 5:
            self.cyc = v & 1
        elif k == 6:
            self.en = 0
        elif k == 7:
            self.en = 1

    def bytes(self):
        return self.r + [self.sel & 0xE0, self.sel, self.mir, self.latch, self.en << 1 | self.cyc]

    @staticmethod
    def tabla(mapper):
        t = []
        for i, x in [(i, i) for i in range(10)] + [(15, 10)]:
            t += [('w', 0x8000 | i, ('o', 11)), ('w', 0x8001, ('b', x))]
        return t + [('w', 0x8000, ('b', 12)), ('w', 0xA000, ('b', 13)), ('w', 0xC000, ('b', 14)), ('w', 0xC001, ('b', 15)),
                    ('w', 0xE000, ('k', 0)), ('si', 15, 2), ('w', 0xE001, ('k', 0))]


# ----------------------------------------------------------------------------------------------- fase 4a
def _swap26(mapper, k):
    """El 26 (VRC6b) intercambia A0 y A1: el registro k está en la dirección con los dos bits cambiados."""
    return ((k >> 1) | ((k & 1) << 1)) if mapper == 26 else k


class VRC6(Mapa):
    """24 y 26 (101.RBF). 0 PRG 16 KiB, 1 PRG 8 KiB, 2 modo ($B003), 3-10 R0-R7, 11 recarga, 12 control {ciclo, activa, activa
    tras reconocer}, 13 contador. El sonido (10 registros de solo escritura) va en la copia de la M4K."""
    numeros = (24, 26)
    sin_comparar = (13,)

    def reiniciar(self):
        self.p16 = self.p8 = 0
        self.mode = 0xA0 | (0x00 if self.cfg & 1 else 0x04)
        self.r = [0] * 8
        self.reload = self.ctl = self.cnt = 0

    def _reg(self, a):
        return _swap26(self.m, a & 3)

    def escribir(self, a, v):
        if not _rom(a):
            return
        page, k = (a >> 12) & 7, self._reg(a)
        if page == 0:
            self.p16 = v & 15
        elif page == 3:
            if k == 3:
                self.mode = v
        elif page == 4:
            self.p8 = v & 31
        elif page == 5:
            self.r[k] = v
        elif page == 6:
            self.r[4 + k] = v
        elif page == 7:
            if k == 0:
                self.reload = v
            elif k == 1:
                self.ctl = v & 7
                if v & 2:
                    self.cnt = self.reload
            elif k == 2:
                if self.ctl & 1:
                    self.ctl |= 2
                else:
                    self.ctl &= ~2

    def espia(self, a, v):
        if not _rom(a):
            return None
        page, k = (a >> 12) & 7, self._reg(a)
        if page == 1 or (page in (2, 3) and k != 3):
            return (0x40 + (page - 1) * 4 + k, v)
        return None

    def bytes(self):
        return [self.p16, self.p8, self.mode] + self.r + [self.reload, self.ctl, self.cnt]

    @staticmethod
    def tabla(mapper):
        d = lambda k: _swap26(mapper, k)
        t = [('w', 0x8000, ('b', 0)), ('w', 0xC000, ('b', 1)), ('w', 0xB003, ('b', 2))]
        t += [('w', (0xD000 if i < 4 else 0xE000) | d(i & 3), ('b', 3 + i)) for i in range(8)]
        for i in (0, 1, 2, 3, 4, 5, 6, 8, 9, 10):
            t.append(('w', (0x9000 + 0x1000 * (i >> 2)) | d(i & 3), ('s', 0x40 + i)))
        return t + [('w', 0xF000 | d(0), ('b', 13)), ('w', 0xF000 | d(1), ('b', 12)), ('w', 0xF000 | d(0), ('b', 11))]


class VRC7(Mapa):
    """85 (106.RBF). 0-2 PRG, 3-10 CHR, 11 $E000, 12 recarga, 13 control, 14 contador, 15 el índice FM. La tabla FM va en la
    copia de la M4K y la repone el programa previo. El chip junta A3 y A4 como línea de registro (salvo en el puerto de sonido)."""
    numeros = (85,)
    sin_comparar = (14,)

    def reiniciar(self):
        self.p = [0] * 3
        self.c = [0] * 8
        self.e000 = self.reload = self.ctl = self.cnt = self.fm = 0

    def escribir(self, a, v):
        if not _rom(a):
            return
        page, sub, a4, a5 = (a >> 12) & 7, ((a >> 3) | (a >> 4)) & 1, (a >> 4) & 1, (a >> 5) & 1
        if page == 1 and a4:                                # el puerto del sonido ($9010 índice, $9030 dato)
            if not a5 and not self.e000 & 0x40:
                self.fm = v
            return
        if a5:
            return
        if page == 0:
            self.p[sub] = v & 63
        elif page == 1:
            if not sub:
                self.p[2] = v & 63
        elif page <= 5:
            self.c[(page - 2) * 2 + sub] = v
        elif page == 6:
            if sub:
                self.reload = v
            else:
                self.e000 = v
        elif sub:                                           # reconocimiento
            if self.ctl & 1:
                self.ctl |= 2
            else:
                self.ctl &= ~2
        else:
            self.ctl = v & 7
            if v & 2:
                self.cnt = self.reload

    def espia(self, a, v):
        if _rom(a) and (a >> 12) & 7 == 1 and (a >> 4) & 1 and (a >> 5) & 1 and not self.e000 & 0x40 and self.fm < 0x40:
            return (0x40 + fm_real(self.fm), v)
        return None

    def bytes(self):
        return self.p + self.c + [self.e000, self.reload, self.ctl, self.cnt, self.fm]

    @staticmethod
    def previa(mapper):
        # quita el silencio, los 26 registros FM que existen y el índice; la tabla repone después $E000
        return [('w', 0xE000, ('k', 0))] + [('par', 0x9010, i, 0x40 + i, n) for i, n in ((0, 8), (0x10, 6), (0x20, 6), (0x30, 6))] + [
            ('w', 0x9010, ('b', 15))]

    @staticmethod
    def tabla(mapper):
        t = [('w', 0x8000, ('b', 0)), ('w', 0x8008, ('b', 1)), ('w', 0x9000, ('b', 2))]
        t += [('w', 0xA000 + 0x1000 * (i >> 1) + 8 * (i & 1), ('b', 3 + i)) for i in range(8)]
        return t + [('w', 0xE000, ('b', 11)), ('w', 0xE008, ('b', 14)), ('w', 0xF000, ('b', 13)), ('w', 0xE008, ('b', 12))]


# ----------------------------------------------------------------------------------------------- fase 4b
class N163(Mapa):
    """19 (102.RBF). 0 PRG0 y silencio, 1 PRG1 y las dos protecciones de CIRAM, 2 PRG2, 3 $F800, 4 posición de la RAM interna y
    autoincremento, 5-6 contador de IRQ, 7 nametables ya escritas, 8-15 CHR. La RAM interna (128) y las nametables, en la copia."""
    numeros = (19,)
    sin_comparar = (5, 6)

    def reiniciar(self):
        self.c = [0] * 8
        self.p = [0] * 3
        self.wp = self.pos = self.cnt = self.nt_set = 0
        self.nt = [0] * 4

    @property
    def autoinc(self):
        return self.wp >> 7

    def _puerto(self):
        if self.autoinc:
            self.pos = (self.pos + 1) & 0x7F

    def escribir(self, a, v):
        if 0x4800 <= a < 0x5000:
            self._puerto()
        elif 0x5000 <= a < 0x5800:
            self.cnt = (self.cnt & 0xFF00) | v
        elif 0x5800 <= a < 0x6000:
            self.cnt = (self.cnt & 0xFF) | v << 8
        elif _rom(a):
            k = (a >> 11) & 15
            if k < 8:
                self.c[k] = v
            elif k < 12:
                self.nt[k - 8] = v
                self.nt_set |= 1 << (k - 8)
            elif k < 14:
                self.p[k - 12] = v & (0x7F if k == 12 else 0xFF)
            elif k == 14:
                self.p[2] = v & 0x3F
            else:
                self.wp, self.pos = v, v & 0x7F

    def leer(self, a):
        if 0x4800 <= a < 0x5000:
            self._puerto()
            return 0
        return self.cnt >> (8 if a >= 0x5800 else 0) & 0xFF if 0x5000 <= a < 0x6000 else None

    def espia(self, a, v):
        if 0x4800 <= a < 0x5000:
            return (0x40 + self.pos, v)
        if 0xC000 <= a < 0xE000:
            return (0x30 + ((a >> 11) & 3), v)
        return None

    def bytes(self):
        return [self.p[0], self.p[1], self.p[2], self.wp, self.autoinc << 7 | self.pos, self.cnt & 0xFF, self.cnt >> 8,
                self.nt_set] + self.c

    @staticmethod
    def previa(mapper):
        t = [('w', 0x5800, ('k', 0)), ('w', 0xF800, ('k', 0x80)), ('sec', 0x4800, 0x40, 128, 0), ('w', 0xF800, ('b', 3)),
             ('esp', PV_N163)]
        for i in range(4):
            t += [('si', 7, 1 << i), ('w', 0xC000 + 0x800 * i, ('s', 0x30 + i))]
        return t

    @staticmethod
    def tabla(mapper):
        return [('w', 0xE000 + 0x800 * i, ('b', i)) for i in range(3)] + [
            ('w', 0x8000 + 0x800 * i, ('b', 8 + i)) for i in range(8)] + [('w', 0x5000, ('b', 5)), ('w', 0x5800, ('b', 6))]


class MMC5(Mapa):
    """5 (103.RBF). 0-2 los bits 9-8 de los 12 bancos CHR, 3 {pulso 1 suena, pulso 0 suena, el último juego CHR escrito es el B},
    4 el PCM. Los registros ($5000-$501F, $5100-$513F, $5200-$5207) van en la copia; la ExRAM, en los sectores 9-10 del bloque."""
    numeros = (5,)

    def reiniciar(self):
        self.hi = [0] * 12
        self.chr = [0] * 12
        self.chr_hi = self.last_bg = self.pcm = self.pcm_lee = self.enabled = 0
        self.suena = [0, 0]
        self.reg = {0x5100: 3, 0x5102: 1, 0x5103: 2, 0x5104: 3, 0x5117: 0xFF}
        self.exram = bytearray(1024)
        self.spr16 = 0

    def escribir(self, a, v):
        if 0x5C00 <= a < 0x6000:
            m = self.reg.get(0x5104, 0) & 3
            if m != 3:
                self.exram[a & 0x3FF] = v if m == 2 else 0   # (sin pantalla: en los modos 0 y 1 se escribe 0)
            return
        if not 0x5000 <= a < 0x5C00:
            return
        if not (a == 0x5011 and (self.pcm_lee or not v)):
            self.reg[a] = v
        if 0x5120 <= a < 0x512C:
            self.hi[a & 15], self.chr[a & 15] = self.chr_hi, v
            self.last_bg = int(a >= 0x5128)
        elif a == 0x5130:
            self.chr_hi = v & 3
        elif a == 0x5010:
            self.pcm_lee = v & 1
        elif a == 0x5011 and not self.pcm_lee and v:
            self.pcm = v
        elif a == 0x5015:
            self.enabled = v & 3
            self.suena = [x if v >> i & 1 else 0 for i, x in enumerate(self.suena)]
        elif a in (0x5003, 0x5007):
            i = a >> 2 & 1
            if self.enabled >> i & 1:
                self.suena[i] = 1

    def leer(self, a):
        if 0x5C00 <= a < 0x6000 and self.reg.get(0x5104, 0) & 2:
            return self.exram[a & 0x3FF]
        return None

    def espia(self, a, v):
        for ini, n, lo in ((0x5100, 64, 0x40), (0x5000, 32, 0x80), (0x5200, 8, 0xA0)):
            if ini <= a < ini + n:
                return (lo + a - ini, v)
        return None

    cache = 5                       # (el 117.RBF: PRG y CHR en páginas de 8 KiB; las de la CHR, desde la 128)

    def paginas(self):
        r = lambda a: self.reg.get(a, 0)
        modo = r(0x5100) & 3
        v = lambda a, n: [x if a == 0x5117 or r(a) & 0x80 else None for x in range(r(a) & 0x7F & -n, (r(a) & 0x7F & -n) + n)]
        return (v(0x5117, 4) if modo == 0 else v(0x5115, 2) + v(0x5117, 2) if modo == 1 else
                v(0x5115, 2) + v(0x5116, 1) + v(0x5117, 1) if modo == 2 else [v(0x5114 + i, 1)[0] for i in range(4)])

    def paginas_chr(self):
        """Las de los registros en uso, como `usado` en mapper_mmc5.v: A con sprites de 8x16 o si es el último escrito; B igual."""
        modo = self.reg.get(0x5101, 0) & 3
        usa = ((7,), (3, 7), (1, 3, 5, 7), range(8))[modo], ((11,), (11,), (9, 11), range(8, 12))[modo]
        regs = [i for x, si in zip(usa, (self.spr16 or not self.last_bg, self.spr16 or self.last_bg)) if si for i in x]
        return list(dict.fromkeys(128 | (self.hi[i] << 8 | self.chr[i]) >> modo & 0x7F for i in regs))

    def bytes(self):
        return [sum(self.hi[4 * j + k] << (2 * k) for k in range(4)) for j in range(3)] + [
            self.suena[1] << 2 | self.suena[0] << 1 | self.last_bg, self.pcm]

    @staticmethod
    def copia_inicial(mapper):
        return {0x40: 3, 0x42: 1, 0x43: 2, 0x44: 3, 0x57: 0xFF}

    @staticmethod
    def previa(mapper):
        t = [('w', 0x5104, ('k', 2)), ('esp', PV_EXRAM), ('esp', PV_PPU), ('sec', 0x5100, 0x40, 4, 1),
             ('sec', 0x5105, 0x45, 3, 1), ('sec', 0x5113, 0x53, 5, 1)]
        ch = lambda j: [('w', 0x5130, ('d', j >> 2, 2 * (j & 3))), ('w', 0x5120 + j, ('s', 0x60 + j))]
        for j in list(range(8, 12)) + list(range(8)):    # el juego B y el A; si el último escrito era el B, uno del B otra vez
            t += ch(j)
        t += ch(8)[:1] + [('si', 3, 1), ch(8)[1]]
        t += [('w', 0x5130, ('s', 0x70)), ('w', 0x5104, ('s', 0x44)), ('sec', 0x5200, 0xA0, 4, 1), ('sec', 0x5205, 0xA5, 2, 1),
              ('w', 0x5010, ('k', 0)), ('si', 4, 0xFF), ('w', 0x5011, ('b', 4)),
              ('w', 0x5015, ('k', 0)), ('w', 0x5015, ('s', 0x95)),
              ('w', 0x5000, ('s', 0x80)), ('w', 0x5002, ('s', 0x82)), ('si', 3, 2), ('w', 0x5003, ('s', 0x83)),
              ('w', 0x5004, ('s', 0x84)), ('w', 0x5006, ('s', 0x86)), ('si', 3, 4), ('w', 0x5007, ('s', 0x87)),
              ('w', 0x5010, ('s', 0x90)), ('w', 0x5204, ('s', 0xA4))]
        return t


class FDS(Mapa):
    """254 (254.RBF). 0-1 recarga y 2-3 cuenta del temporizador, 4 {envolvente del volumen y
    del modulador en marcha, ventana, espejo, sonido, disco, activo, repetir}, 5-6 cabeza, 7 apoyo del parche, 8 {caras, cara}, 9 y 10 {1, sentido, ganancia}, 11 contador y 12 paso del modulador. La onda, la tabla del
    modulador y $4080-$408A, en la copia. (El modelo no mueve el temporizador, las envolventes ni el modulador.)"""
    numeros = (254,)
    sin_comparar = (2, 3)

    def reiniciar(self):
        self.rec = self.cta = self.cab = self.apoyo = self.cara = 0
        self.rep = self.act = self.mir = self.vent = 0
        self.disco = self.son = self.caras = 1
        self.vg = self.mg = self.cont = self.mpos = self.vs = self.ms = 0
        self.ve = self.me = 1
        self.onda = self.parado = self.avance = 0

    def escribir(self, a, v):
        lo = a & 0xFF
        if a >> 8 == 0x40:
            if lo == 0x20:
                self.rec = (self.rec & 0xFF00) | v
            elif lo == 0x21:
                self.rec = (self.rec & 0xFF) | v << 8
            elif lo == 0x22:
                self.rep, self.act = v & 1, v >> 1 & self.disco
                if self.act:
                    self.cta = self.rec
            elif lo == 0x23:
                self.disco, self.son = v & 1, v >> 1 & 1
                if not self.disco:
                    self.act = 0
            elif lo == 0x25:
                if self.disco:
                    self.mir = v >> 3 & 1
            elif self.son:
                if lo == 0x80:
                    self.vs, self.ve = v & 0x40, 1 - (v >> 7)
                    if v & 0x80:
                        self.vg = v & 0x3F
                elif lo == 0x84:
                    self.ms, self.me = v & 0x40, 1 - (v >> 7)
                    if v & 0x80:
                        self.mg = v & 0x3F
                elif lo == 0x85:
                    self.cont = v & 0x7F
                elif lo == 0x87:
                    if v >> 7 and not self.parado:        # (las pruebas del OS: lo que avanzó mientras corría)
                        self.mpos = (self.mpos + self.avance) & 63
                    self.parado = v >> 7
                elif lo == 0x88 and self.parado:
                    self.mpos = (self.mpos + 2) & 63
                elif lo == 0x89:
                    self.onda = v >> 7
        elif a >> 8 == 0x42:
            if lo == 0x10:
                self.vent = v & 1
            elif lo == 0x12:
                self.cara = v & 7
            elif lo == 0x13:
                self.cab = (self.cab & 0xFF00) | v
            elif lo == 0x14:
                self.cab = (self.cab & 0xFF) | v << 8
            elif lo == 0x15:
                self.cab = (self.cab + 1) & 0xFFFF
            elif lo == 0x16:
                self.apoyo = v
            elif lo == 0x19:
                self.caras = v & 7

    def espia(self, a, v):
        lo = a & 0xFF
        if a >> 8 != 0x40 or not self.son:
            return None
        if 0x40 <= lo < 0x80:
            return (lo, v) if self.onda else None
        if lo == 0x88:
            return (0x80 + (self.mpos >> 1), v) if self.parado else None
        return (0xA0 + (lo & 15), v) if 0x80 <= lo <= 0x8A else None

    @staticmethod
    def copia_inicial(mapper):
        return {0xAA: 0xE8}                     # el valor de $408A al encender el chip

    def bytes(self):
        return [self.rec & 0xFF, self.rec >> 8, self.cta & 0xFF, self.cta >> 8,
                self.ve << 7 | self.me << 6 | self.vent << 5 | self.mir << 4 | self.son << 3 | self.disco << 2 | self.act << 1 | self.rep,
                self.cab & 0xFF, self.cab >> 8, self.apoyo, self.caras << 4 | self.cara, 0x80 | self.vs | self.vg, 0x80 | self.ms | self.mg,
                self.cont, self.mpos]

    @staticmethod
    def previa(mapper):
        s = lambda r: ('w', 0x4000 + r, ('s', r + 0x20))        # $4080-$408A: la copia en $42A0
        return [('w', 0x4022, ('k', 0)), ('w', 0x4023, ('k', 3)), ('w', 0x4025, ('d', 4, 1)),
                ('w', 0x4083, ('k', 0xC0)), s(0x8A), ('w', 0x4089, ('k', 0x80)), ('sec', 0x4040, 0x40, 64, 1),
                ('w', 0x4087, ('k', 0x80)), ('esp', PV_FDS), ('w', 0x4085, ('b', 11)),
                ('w', 0x4080, ('b', 9)), ('si', 4, 0x80), s(0x80), s(0x82),
                ('w', 0x4084, ('b', 10)), ('si', 4, 0x40), s(0x84), s(0x86), s(0x87), s(0x89), s(0x83),
                ('w', 0x4210, ('d', 4, 5)), ('w', 0x4219, ('d', 8, 4)), ('w', 0x4212, ('b', 8)),
                ('w', 0x4213, ('b', 5)), ('w', 0x4214, ('b', 6)), ('w', 0x4216, ('b', 7)), ('w', 0x4023, ('d', 4, 2))]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x4020, ('b', 2)), ('w', 0x4021, ('b', 3)), ('w', 0x4022, ('b', 4)), ('w', 0x4020, ('b', 0)),
                ('w', 0x4021, ('b', 1))]


# ----------------------------------------------------------------------------------------------- fase 5a (101.RBF)
class VRC1(Mapa):
    """75 y 151 (el mismo chip, en las placas VS). 0-2 PRG, 3 $9000 (espejo y los bits altos de las dos CHR), 4-5 los 4 bits bajos de cada CHR."""
    numeros = (75, 151)

    def reiniciar(self):
        self.r = [0, 0, 0, 0 if self.cfg & 1 else 1, 0, 0]

    def escribir(self, a, v):
        i = {0: 0, 1: 3, 2: 1, 4: 2, 6: 4, 7: 5}.get((a >> 12) & 7)
        if _rom(a) and i is not None:
            self.r[i] = v & (0x3F, 0x3F, 0x3F, 7, 15, 15)[i]

    def bytes(self):
        return self.r

    @staticmethod
    def tabla(mapper):
        return [('w', d, ('b', i)) for d, i in ((0x8000, 0), (0x9000, 3), (0xA000, 1), (0xC000, 2), (0xE000, 4), (0xF000, 5))]


class IremG101(Mapa):
    """32. 0-1 PRG, 2 {modo, espejo}, 3-10 CHR."""
    numeros = (32,)

    def reiniciar(self):
        self.r = [0, 0, 0 if self.cfg & 1 else 1] + [0] * 8

    def escribir(self, a, v):
        pg = a >> 12
        if pg in (8, 10):
            self.r[pg >> 1 & 1] = v & 0x1F
        elif pg == 9:
            self.r[2] = v & 3
        elif pg == 11:
            self.r[3 + (a & 7)] = v

    def bytes(self):
        return self.r

    @staticmethod
    def tabla(mapper):
        return ([('w', 0x8000, ('b', 0)), ('w', 0x9000, ('b', 2)), ('w', 0xA000, ('b', 1))] +
                [('w', 0xB000 + i, ('b', 3 + i)) for i in range(8)])


class IremH3001(Mapa):
    """65. 0 {espejo, PRG 0}, 1 {IRQ activa, PRG 1}, 2 PRG 2, 3-4 recarga, 5-6 contador, 7-14 CHR.
    Contador exacto: se escribe como recarga, $9004 lo carga y luego la recarga de verdad."""
    numeros = (65,)
    sin_comparar = (5, 6)

    def reiniciar(self):
        self.p = [0, 1, 0x3E]
        self.mir = 0 if self.cfg & 1 else 1
        self.en = self.rl = self.cnt = 0
        self.chr = [0] * 8

    def escribir(self, a, v):
        pg, lo = a >> 12, a & 7
        if pg in (8, 10, 12) and lo == 0:
            self.p[(pg - 8) >> 1] = v & 0x3F
        elif pg == 9:
            if lo == 1:
                self.mir = v >> 7
            elif lo == 3:
                self.en = v >> 7
            elif lo == 4:
                self.cnt = self.rl
            elif lo == 5:
                self.rl = (self.rl & 0xFF) | v << 8
            elif lo == 6:
                self.rl = (self.rl & 0xFF00) | v
        elif pg == 11:
            self.chr[lo] = v

    def bytes(self):
        return [self.mir << 7 | self.p[0], self.en << 7 | self.p[1], self.p[2], self.rl & 0xFF, self.rl >> 8,
                self.cnt & 0xFF, self.cnt >> 8] + self.chr

    @staticmethod
    def tabla(mapper):
        return ([('w', 0x8000, ('b', 0)), ('w', 0x9001, ('b', 0)), ('w', 0xA000, ('b', 1)), ('w', 0xC000, ('b', 2))] +
                [('w', 0xB000 + i, ('b', 7 + i)) for i in range(8)] +
                [('w', 0x9003, ('k', 0)), ('w', 0x9005, ('b', 6)), ('w', 0x9006, ('b', 5)), ('w', 0x9004, ('k', 0)),
                 ('w', 0x9005, ('b', 4)), ('w', 0x9006, ('b', 3)), ('w', 0x9003, ('b', 1))])


class TaitoX1005(Mapa):
    """80 y 207. 0-5 CHR, 6 el permiso de la RAM interna, 7-9 PRG, 10 espejo."""
    numeros = (80, 207)
    sitio = (0, 1, 2, 3, 4, 5, 10, 10, 6, 6, 7, 7, 8, 8, 9, 9)

    def reiniciar(self):
        self.r = [0] * 10 + [self.cfg & 1]

    def escribir(self, a, v):
        if a & 0xFFF0 == 0x7EF0:
            i = self.sitio[a & 15]
            self.r[i] = v & (0x3F if 7 <= i <= 9 else 1 if i == 10 else 0xFF)

    def bytes(self):
        return self.r

    @staticmethod
    def tabla(mapper):
        return ([('w', 0x7EF0 + i, ('b', i)) for i in range(6)] +
                [('w', d, ('b', i)) for d, i in ((0x7EF6, 10), (0x7EF8, 6), (0x7EFA, 7), (0x7EFC, 8), (0x7EFE, 9))])


class TaitoX1017(Mapa):
    """82. 0-5 CHR, 6-8 los permisos de la RAM, 9-11 PRG (en los bits 7-2), 12 {modo de CHR, espejo}."""
    numeros = (82,)
    sitio = (0, 1, 2, 3, 4, 5, 12, 6, 7, 8, 9, 10, 11)

    def reiniciar(self):
        self.r = [0] * 12 + [self.cfg & 1]

    def escribir(self, a, v):
        if 0x7EF0 <= a <= 0x7EFC:
            i = self.sitio[a & 15]
            self.r[i] = v & (0xFC if 9 <= i <= 11 else 3 if i == 12 else 0xFF)

    def bytes(self):
        return self.r

    @staticmethod
    def tabla(mapper):
        return [('w', 0x7EF0 + k, ('b', i)) for k, i in enumerate(TaitoX1017.sitio)]


class Sunsoft4(Mapa):
    """68. 0-3 CHR, 4-5 las nametables de la CHR-ROM (D7 siempre 1), 6 {nametables de ROM, espejo}, 7 {RAM, PRG}."""
    numeros = (68,)

    def reiniciar(self):
        self.r = [0, 0, 0, 0, 0x80, 0x80, 0 if self.cfg & 1 else 1, 0]

    def escribir(self, a, v):
        if _rom(a):
            i = (a >> 12) & 7
            self.r[i] = v if i < 4 else v | 0x80 if i < 6 else v & (0x13 if i == 6 else 0x17)

    def bytes(self):
        return self.r

    @staticmethod
    def tabla(mapper):
        return [('w', 0x8000 + 0x1000 * i, ('b', i)) for i in range(8)]


class Sunsoft3(Mapa):
    """67. 0-3 CHR, 4 PRG, 5 {falta la mitad baja del contador, espejo}, 6-7 contador, 8 IRQ activa (D4).
    El contador se escribe en dos mitades por $C800; $D800 vuelve a la alta. A medias: se repite la primera al final."""
    numeros = (67,)
    sin_comparar = (6, 7)

    def reiniciar(self):
        self.chr = [0] * 4
        self.prg = self.media = self.cnt = self.en = 0
        self.mir = 0 if self.cfg & 1 else 1

    def escribir(self, a, v):
        if not _rom(a) or not a & 0x800:
            return
        i = (a >> 12) & 7
        if i < 4:
            self.chr[i] = v
        elif i == 4:
            self.cnt = (self.cnt & 0xFF00) | v if self.media else (self.cnt & 0xFF) | v << 8
            self.media ^= 1
        elif i == 5:
            self.en, self.media = v & 0x10, 0
        elif i == 6:
            self.mir = v & 3
        else:
            self.prg = v & 0x1F

    def bytes(self):
        return self.chr + [self.prg, self.media << 7 | self.mir, self.cnt & 0xFF, self.cnt >> 8, self.en]

    @staticmethod
    def tabla(mapper):
        return ([('w', 0x8800 + 0x1000 * i, ('b', i)) for i in range(4)] +
                [('w', 0xE800, ('b', 5)), ('w', 0xF800, ('b', 4)),
                 ('w', 0xD800, ('k', 0)), ('w', 0xC800, ('b', 7)), ('w', 0xC800, ('b', 6)), ('w', 0xD800, ('b', 8)),
                 ('si', 5, 0x80), ('w', 0xC800, ('b', 7))])


class Sunsoft2(Mapa):
    """89 y 93. 0 el registro, 1 si ya se escribió (hasta entonces manda la cabecera: no se escribe)."""
    numeros = (89, 93)

    def reiniciar(self):
        self.r = [0, 0]

    def escribir(self, a, v):
        if _rom(a):
            self.r = [v, 1]

    def bytes(self):
        return self.r

    @staticmethod
    def tabla(mapper):
        return [('si', 1, 1), ('w', 0x8000, ('b', 0))]


class Jaleco72(Mapa):
    """72 y 92. PRG y CHR se cargan cuando D7 y D6 pasan de 0 a 1. 0 {D7, D6 de la última escritura, PRG}, 1 {PRG ya escrita, PRG}
    y 2 {$4, CHR}: escribiendo 0, el 1, el 2 y el 0 se cargan los dos bancos y D7/D6 quedan como estaban."""
    numeros = (72, 92)

    def reiniciar(self):
        self.prg = self.chr = self.f = self.puesto = 0

    def escribir(self, a, v):
        if _rom(a):
            sube = v & ~self.f
            if sube & 0x80:
                self.prg, self.puesto = v & (15 if self.m == 92 else 7), 0x80
            if sube & 0x40:
                self.chr = v & 15
            self.f = v & 0xC0

    def bytes(self):
        return [self.f | self.prg, self.puesto | self.prg, 0x40 | self.chr]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x8000, ('k', 0)), ('w', 0x8000, ('b', 1)), ('w', 0x8000, ('b', 2)), ('w', 0x8000, ('b', 0))]


class Jaleco78(CNROM):
    """78. El último dato (PRG, espejo y CHR)."""
    numeros = (78,)


# ----------------------------------------------------------------------------------------------- fase 5c
class Latch(Uno):
    """94 (UN1ROM), 188 (Karaoke Studio) y 77 (Napoleon Senki): el último dato escrito en $8000-$FFFF; 97 (Irem TAM-S1): en
    $8000-$BFFF; 30 (UNROM 512): en $C000-$FFFF si la cabecera dice que hay pila (la flash), y si no, en $8000-$FFFF."""
    numeros = (94, 97, 188, 77, 30)

    def ve(self, a):
        return _rom(a) and not (self.m == 97 and a >= 0xC000) and not (self.m == 30 and self.cfg & 2 and a < 0xC000)

    @staticmethod
    def tabla(mapper):
        return [('w', 0xC000 if mapper == 30 else 0x8000, ('b', 0))]


# ----------------------------------------------------------------------------------------------- fase 5e
class CPROM(Uno):
    """13. El último dato (el banco de CHR-RAM de $1000)."""
    numeros = (13,)


class Action53(Mapa):
    """28. 0 el registro elegido (como se escribe en $5000: D7 y D0), 1 {espejo de pantalla única en D4, CHR}, 2 PRG interno, 3 modo,
    4 PRG externo. Las escrituras de R0 y R1 (D4) y R2 (D0) cambian el espejo: R0, con el espejo guardado en su D4, va el último."""
    numeros = (28,)

    def reiniciar(self):
        self.r, self.sel, self.espejo = [0, 0, 0, 15], 0, 0

    def escribir(self, a, v):
        if 0x5000 <= a < 0x6000:
            self.sel = v >> 6 & 2 | v & 1
        elif _rom(a):
            self.r[self.sel] = v & (3, 15, 63, 15)[self.sel]
            if self.sel < 3:
                self.espejo = v & 1 if self.sel == 2 else v >> 4 & 1

    def bytes(self):
        r = self.r
        return [(self.sel & 2) << 6 | self.sel & 1, self.espejo << 4 | r[0], r[1], r[2], r[3]]

    @staticmethod
    def tabla(mapper):
        t = []
        for n, i in ((0x80, 3), (0x81, 4), (0x01, 2), (0x00, 1)):
            t += [('w', 0x5000, ('k', n)), ('w', 0x8000, ('b', i))]
        return t + [('w', 0x5000, ('b', 0))]


class OekaKids(Uno):
    """96. 0 el último dato, 1 las A9-A8 de la última entrada de la PPU en $2000-$2FFF (la mitad baja de la CHR-RAM las sigue)."""
    numeros = (96,)
    especial = ESP_OEKA

    def reiniciar(self):
        self.b = self.dentro = self.nt = 0

    def ppu_bus(self, a):
        nt = a & 0x3000 == 0x2000
        if nt and not self.nt:
            self.dentro = a >> 8 & 3
        self.nt = nt

    ppu_leer = ppu_bus

    def bytes(self):
        return [self.b, self.dentro]


class VRC3(Mapa):
    """73. 0 PRG, 1-2 recarga, 3 lo de $C000 {modo de 8 bits, activa, activar al reconocer}, 4-5 contador.
    Contador exacto si la IRQ está activa: se escribe como recarga, $C000 lo carga y luego va la recarga de verdad. Con ella
    parada y D0 = 1 ($D000 la reanudaría donde estaba), queda unos ciclos adelantado."""
    numeros = (73,)
    sin_comparar = (4, 5)

    def reiniciar(self):
        self.prg = self.rl = self.ctl = self.cnt = 0

    def escribir(self, a, v):
        if not _rom(a):
            return
        i = (a >> 12) & 7
        if i < 4:
            self.rl = self.rl & ~(15 << 4 * i) | (v & 15) << 4 * i
        elif i == 4:
            self.ctl = v & 7
            if v & 2:
                self.cnt = self.rl
        elif i == 5:
            self.ctl = self.ctl & 5 | (self.ctl & 1) << 1
        elif i == 7:
            self.prg = v & 7

    def bytes(self):
        return [self.prg, self.rl & 0xFF, self.rl >> 8, self.ctl, self.cnt & 0xFF, self.cnt >> 8]

    @staticmethod
    def tabla(mapper):
        def recarga(i):
            return [('w', 0x8000, ('b', i)), ('w', 0x9000, ('d', i, 4)), ('w', 0xA000, ('b', i + 1)), ('w', 0xB000, ('d', i + 1, 4))]
        return ([('w', 0xF000, ('b', 0))] + recarga(4) + [('w', 0xC000, ('k', 2)), ('w', 0xC000, ('b', 3))] + recarga(1))


# ----------------------------------------------------------------------------------------------- fase 6a: mapper_latch.v
class Dato(Uno):
    """El último dato: 38 en $7000-$7FFF, 101 en $6000-$7FFF, 145 en $4100-$7FFF con A8, 240 en $4020-$5FFF y los demás en la ROM."""
    numeros = (38, 101, 107, 145, 149, 177, 203, 240)
    grupo = 2

    def ve(self, a):
        return {38: 0x7000 <= a < 0x8000, 101: _w6000(a), 145: 0x4000 <= a < 0x8000 and a & 0x100 != 0,
                240: 0x4020 <= a < 0x6000}.get(self.m, _rom(a))

    @staticmethod
    def tabla(mapper):
        return [('w', {38: 0x7000, 101: 0x6000, 145: 0x5100, 240: 0x5000}.get(mapper, 0x8000), ('b', 0))]


class Direccion(Mapa):
    """Multicarts que guardan la dirección de la escritura. 0 el dato (solo le importa al 15), 1-2 la dirección (A14-A0)."""
    numeros = (15, 58, 61, 200, 201, 202, 212, 213, 214, 216, 227, 229, 231, 242)
    grupo = 2

    def reiniciar(self):
        self.a = self.d = 0

    def escribir(self, a, v):
        if _rom(a):
            self.a, self.d = a & 0x7FFF, v

    def bytes(self):
        return [self.d, self.a & 0xFF, self.a >> 8]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x8000, ('a', 1, 0))]


class NTDEC221(Direccion):
    """221. Como los de arriba, el modo en $8000-$BFFF; 3 el banco interior (A2-A0 de una escritura en $C000-$FFFF)."""
    numeros = (221,)

    def reiniciar(self):
        self.a = self.d = self.r = 0

    def escribir(self, a, v):
        if a >= 0xC000:
            self.r = a & 7
        else:
            super().escribir(a, v)

    def bytes(self):
        return super().bytes() + [self.r]

    @staticmethod
    def tabla(mapper):
        return Direccion.tabla(mapper) + [('w', 0xC000, ('a', 3, 0))]


class Registros(Mapa):
    """Mappers cuyos registros exportados se reponen tal cual, cada uno en su dirección (dirs: byte a byte)."""
    dirs = ()
    inicial = None

    def reiniciar(self):
        self.r = list(self.inicial or [0] * len(self.dirs))

    def bytes(self):
        return self.r

    @classmethod
    def tabla(cls, mapper):
        return [('w', d, ('b', i)) for i, d in enumerate(cls.dirs)]


class GK57(Registros):
    """57. $8000 (A11 = 0) y $8800 (A11 = 1)."""
    numeros = (57,)
    grupo = 2
    dirs = (0x8000, 0x8800)

    def escribir(self, a, v):
        if _rom(a):
            self.r[a >> 11 & 1] = v


class Ventanas8(Registros):
    """31 (INL NSF: ocho ventanas de 4 KiB, $5000-$5FFF)."""
    numeros = (31,)
    grupo = 2
    dirs = tuple(range(0x5000, 0x5008))
    inicial = [0, 0, 0, 0xFF, 0, 0, 0, 0xFF]            # (la 3 es la del 246; el 31 comparte registros con él)

    def escribir(self, a, v):
        if 0x5000 <= a < 0x6000:
            self.r[a & 7] = v


class FengShenBang(Ventanas8):
    """246. $6000-$67FF, A2-A0."""
    numeros = (246,)
    dirs = tuple(range(0x6000, 0x6008))

    def escribir(self, a, v):
        if 0x6000 <= a < 0x6800:
            self.r[a & 7] = v


class BMC51(Registros):
    """51. 0 el modo como se escribe en $6000 (D4 y D1), 1 el banco ($8000-$FFFF; en $C000-$DFFF también el D4 del modo)."""
    numeros = (51,)
    grupo = 2
    dirs = (0x6000, 0x8000)
    inicial = [2, 0]

    def escribir(self, a, v):
        if _w6000(a):
            self.r[0] = v & 0x12
        elif _rom(a):
            self.r[1] = v & 15
            if a & 0x6000 == 0x4000:
                self.r[0] = self.r[0] & 2 | v & 0x10


class Reset60(Registros):
    """60. El juego del multicart (lo cambia el botón RESET); solo el programa de la M4K lo puede escribir."""
    numeros = (60,)
    grupo = 2
    dirs = (0x8000,)

    def escribir(self, a, v):
        if _rom(a) and self.repon:
            self.r[0] = v & 3


class FDS108(Registros):
    """108. 0 el banco de $6000, 1 el de la CHR: con A12 = 0 o en $F000 los dos; en las demás, solo el segundo con D0 (el programa
    de la M4K, entero)."""
    numeros = (108,)
    grupo = 2
    dirs = (0x8000, 0x9000)
    inicial = [0xFF, 0]

    def escribir(self, a, v):
        if not _rom(a):
            return
        if not a & 0x1000 or a >= 0xF000:
            self.r = [v, v]
        else:
            self.r[1] = v if self.repon else v & 1


class Waixing164(Registros):
    """164. $5000 los bits 3-0 y $5100 los 7-4."""
    numeros = (164,)
    grupo = 2
    inicial = [0x0F]

    def escribir(self, a, v):
        if 0x5000 <= a < 0x6000 and not a & 0x200:
            self.r[0] = self.r[0] & 0x0F | (v & 15) << 4 if a & 0x100 else self.r[0] & 0xF0 | v & 15

    @staticmethod
    def tabla(mapper):
        return [('w', 0x5000, ('b', 0)), ('w', 0x5100, ('d', 0, 4))]


class Kaiser171(Registros):
    """171. $F000 y $F080 (A7)."""
    numeros = (171,)
    grupo = 2
    dirs = (0xF000, 0xF080)

    def escribir(self, a, v):
        if a >= 0xF000:
            self.r[a >> 7 & 1] = v


class Kaiser175(Registros):
    """175. 0 el espejo (D2 de $8000), 1 el registro de $A000, 2 el banco en uso (el registro, al leer $FFFC; $A001 para el
    programa de la M4K)."""
    numeros = (175,)
    grupo = 2
    dirs = (0x8000, 0xA000, 0xA001)

    def escribir(self, a, v):
        if a == 0x8000:
            self.r[0] = v & 4
        elif a == 0xA000:
            self.r[1] = v & 15
        elif a == 0xA001 and self.repon:
            self.r[2] = v & 15

    def leer(self, a):
        if a == 0xFFFC:
            self.r[2] = self.r[1]


class MagicKid190(Registros):
    """190. 0 PRG (D3 = el grupo: $C000-$DFFF), 1-4 CHR de 2 KiB ($A000/$E000, A1-A0; al encender, lineal)."""
    numeros = (190,)
    grupo = 2
    inicial = [0, 0, 1, 2, 3]

    def escribir(self, a, v):
        if _rom(a):
            if a & 0x2000:
                self.r[1 + (a & 3)] = v
            else:
                self.r[0] = v & 7 | (8 if a & 0x4000 else 0)

    @staticmethod
    def tabla(mapper):
        return ([('w', 0x8000, ('b', 0)), ('si', 0, 8), ('w', 0xC000, ('b', 0))] +
                [('w', 0xA000 + i, ('b', 1 + i)) for i in range(4)])


class Decathlon244(Registros):
    """244. 0 PRG y 1 CHR (con D3), ya permutados: con D6-D4 = 0 la placa no los cambia."""
    numeros = (244,)
    grupo = 2
    dirs = (0x8000, 0x8000)
    inicial = [0, 8]
    CHR = ((2, 1, 0), (2, 0, 1), (1, 2, 0), (0, 2, 1), (0, 1, 2), (1, 0, 2))       # (qué bit va a D2, D1 y D0)

    def escribir(self, a, v):
        if not _rom(a):
            return
        if v & 8:
            m = v >> 4 & 7
            p = self.CHR[m] if m < 6 else None
            self.r[1] = 8 | (~v & 7 if p is None else sum((v >> b & 1) << 2 - i for i, b in enumerate(p)))
        else:
            q = (v & 1) << 1 | v >> 1 & 1 if v & 0x20 else v & 3
            self.r[0] = q ^ (3 if v & 0x10 else 0)


# ----------------------------------------------------------------------------------------------- fase 6a: 101, 104 y 105.RBF
class Sachen8259(Mapa):
    """137, 138, 139, 141 (8259) y 150, 243 (74LS374N). 0-3 los ocho registros de 3 bits (dos por byte), 4 el elegido."""
    numeros = (137, 138, 139, 141, 150, 243)
    grupo = 2

    def reiniciar(self):
        self.r, self.sel = [0] * 8, 0

    def escribir(self, a, v):
        if 0x4000 <= a < 0x8000 and a & 0x100:
            if a & 1:
                self.r[self.sel] = v & 7
            else:
                self.sel = v & 7

    def bytes(self):
        return [self.r[i] | self.r[i + 1] << 4 for i in (0, 2, 4, 6)] + [self.sel]

    @staticmethod
    def tabla(mapper):
        t = []
        for i in range(8):
            t += [('w', 0x5100, ('k', i)), ('w', 0x5101, ('d', i >> 1, 4) if i & 1 else ('b', i >> 1))]
        return t + [('w', 0x5100, ('b', 4))]


class Sachen133(Mapa):
    """133. {PRG, CHR} de $4100 (A14 = 1, A13 = 0 y A8 = 1: también en $C100)."""
    numeros = (133,)
    grupo = 2

    def reiniciar(self):
        self.b = 0

    def escribir(self, a, v):
        if a & 0x6100 == 0x4100:
            self.b = v & 7

    def bytes(self):
        return [self.b]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x5100, ('b', 0))]


class TXC(Registros):
    """36, 132, 136, 147, 172, 173 y 143 (que no tiene registros). 0 acumulador, 1 inversor, 2 intermedio, 3 salida, 4 la CHR del
    36, 5 {Y, invertir, incrementar}. El programa de la M4K los escribe directamente en $5100-$5105."""
    numeros = (36, 132, 136, 143, 147, 172, 173)
    grupo = 2
    dirs = tuple(range(0x5100, 0x5106))

    def reiniciar(self):
        self.jv = self.m in (172, 136, 147)
        self.k = 15 if self.jv else 7
        self.r = [0, 0, 0, 0, 0, 2 if self.jv else 0]

    def cable(self, v):
        if self.m == 172:
            return sum((v >> i & 1) << 5 - i for i in range(6))
        return {136: v & 63, 147: (v & 3) << 6 | v >> 2, 36: v >> 4 & 3}.get(self.m, v & 15)

    def regs(self, a):
        return (0x4100 if self.m == 36 else 0x4020) <= a < 0x6000

    def escribir(self, a, v):
        r, k = self.r, self.k
        if self.m == 143:
            return
        if self.repon:
            if self.regs(a) and a & 0x100 and a & 7 < 6:
                r[a & 7] = v & 7 if a & 7 == 5 else v
            return
        if not self.regs(a) and not _rom(a):
            return
        w, inv, inc = self.cable(v), r[5] >> 1 & 1, r[5] & 1
        if _rom(a):
            r[3] = r[1] & 0xF0 | r[0] & 15 if self.jv else (r[1] >> 3 & 1) << 4 | r[0] & 15
        elif a & 0x100:
            i = a & 3
            if i == 0:
                r[0] = (r[0] + 1 if inc else (r[0] & ~k | r[2] & k) ^ (0xFF if inv else 0)) & 0xFF
            elif i == 1:
                inv = w & 1
            elif i == 2:
                r[2], r[1] = w & k, w & ~k & 0xFF
            else:
                inc = w & 1
        if self.m == 36 and a & 0xF200 == 0x4200:
            r[4] = v
        r[5] = (0 if inv and not w & 16 else 4) | inv << 1 | inc

    def leer(self, a):
        if self.m != 143 and not self.gancho and self.regs(a) and a & 0x103 == 0x100:      # la lectura también fija Y
            r = self.r
            inv = r[5] >> 1 & 1
            v = r[0] & self.k | (r[1] ^ (0xFF if inv else 0)) & ~self.k
            r[5] = r[5] & 3 | (0 if inv and not v & 16 else 4)

    @classmethod
    def tabla(cls, mapper):
        return [] if mapper == 143 else super().tabla(mapper)


class Caltron41(Mapa):
    """41. 0 los bits bajos de la CHR (solo se escriben con A2 = 1 en el otro registro), 1 la dirección (A5-A0) de $6000-$67FF."""
    numeros = (41,)
    grupo = 2

    def reiniciar(self):
        self.a = self.b = 0

    def escribir(self, a, v):
        if 0x6000 <= a < 0x6800:
            self.a = a & 63
        elif _rom(a) and self.a & 4:
            self.b = v & 3

    def bytes(self):
        return [self.b, self.a]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x6004, ('k', 0)), ('w', 0x8000, ('b', 0)), ('w', 0x6000, ('a', 1, 0))]


class Rumble46(Registros):
    """46. 0 $8000-$FFFF, 1 $6000-$7FFF."""
    numeros = (46,)
    grupo = 2
    dirs = (0x8000, 0x6000)

    def escribir(self, a, v):
        if a >= 0x6000:
            self.r[a < 0x8000] = v


class Action52(Direccion):
    """228. 0 el dato (D1-D0), 1-2 la dirección (A13-A5 y A3-A0)."""
    numeros = (228,)

    def escribir(self, a, v):
        if _rom(a):
            self.a, self.d = a & 0x3FEF, v & 3

    cache = 512                     # (el 112.RBF, por trozos)

    def paginas(self):
        chip, b = self.a >> 11 & 3, self.a >> 6 & 31
        b |= (2 if chip == 3 else chip) << 5
        p = [b, b] if self.a & 0x20 else [b & ~1, b | 1]
        return [p[0] << 1, p[0] << 1 | 1, p[1] << 1, p[1] << 1 | 1]


class Dato241(Uno):
    """241. El último dato en $8000-$FFFF."""
    numeros = (241,)
    grupo = 2


class NTDEC112(Mapa):
    """112. 0-7 los registros, 8 el elegido, 9 $C000, 10 el espejo."""
    numeros = (112,)
    grupo = 2

    def reiniciar(self):
        self.r = [0] * 11

    def escribir(self, a, v):
        if _rom(a) and not a & 1:
            i = a >> 13 & 3
            if i == 1:
                self.r[self.r[8]] = v
            else:
                self.r[(8, 0, 9, 10)[i]] = v & (7, 0, 0xFF, 1)[i]

    def bytes(self):
        return self.r

    @staticmethod
    def tabla(mapper):
        t = []
        for i in range(8):
            t += [('w', 0x8000, ('k', i)), ('w', 0xA000, ('b', i))]
        return t + [('w', 0x8000, ('b', 8)), ('w', 0xC000, ('b', 9)), ('w', 0xE000, ('b', 10))]


class Daou156(Mapa):
    """156. 0-7 los bytes bajos de la CHR, 8 los bits altos, 9 PRG, 10 el espejo (2, sin escribir: solo lo pone la M4K)."""
    numeros = (156,)
    grupo = 2

    def reiniciar(self):
        self.r = [0] * 10 + [2]

    def escribir(self, a, v):
        if not 0xC000 <= a < 0xC020:
            return
        a &= 31
        i = a & 3 | a >> 1 & 4
        if a < 16 and not a & 4:
            self.r[i] = v
        elif a < 16:
            self.r[8] = self.r[8] & ~(1 << i) | (v & 1) << i
        elif a == 0x10:
            self.r[9] = v & 31
        elif a == 0x14:
            self.r[10] = v & (3 if self.repon else 1)

    def bytes(self):
        return self.r

    @staticmethod
    def tabla(mapper):
        return ([('w', 0xC000 | i & 3 | (i & 4) << 1, ('b', i)) for i in range(8)] +
                [('w', 0xC004 | i & 3 | (i & 4) << 1, ('d', 8, i)) for i in range(8)] +
                [('w', 0xC010, ('b', 9)), ('w', 0xC014, ('b', 10))])


class NTDEC193(Registros):
    """193. $6000-$7FFF, A1-A0: tres de CHR (D7-D1) y el de PRG."""
    numeros = (193,)
    grupo = 2
    dirs = tuple(range(0x6000, 0x6004))

    def escribir(self, a, v):
        if _w6000(a):
            self.r[a & 3] = v & (0x3F if a & 3 == 3 else 0xFE)


class Maxi15(Registros):
    """234. 0 el banco exterior ($FF80-$FF9F; bloqueado si ya tiene D5-D0), 1 el interior ($FFE8-$FFF7). El juego los pone con lecturas
    de la ROM; el programa de la M4K, en $8000 y $8001 (en las tablas, $FF de dirección alta es el final)."""
    numeros = (234,)
    grupo = 2
    dirs = (0x8000, 0x8001)

    def escribir(self, a, v):
        if self.repon:
            if _rom(a):
                self.r[a & 1] = v
        elif 0xFF80 <= a < 0xFFA0 and not self.r[0] & 63:
            self.r[0] = v
        elif 0xFFE8 <= a < 0xFFF8:
            self.r[1] = v


class BS5(Registros):
    """286. 0-3 las páginas de PRG, 4-7 las de CHR: el juego las pone con la dirección; el programa de la M4K, con el dato."""
    numeros = (286,)
    grupo = 2
    dirs = tuple(0xA000 + 0x400 * i for i in range(4)) + tuple(0x8000 + 0x400 * i for i in range(4))
    inicial = [0x3F] * 4 + [0xFF] * 4

    def escribir(self, a, v):
        i = a >> 10 & 3
        if 0x8000 <= a < 0x9000:
            self.r[4 + i] = v if self.repon else a & 31
        elif 0xA000 <= a < 0xB000 and (self.repon or a & 16):
            self.r[i] = v & 63 if self.repon else a & 15


class HP898F(Registros):
    """319. A2 elige el registro, en $6000-$7FFF y $E000-$FFFF."""
    numeros = (319,)
    grupo = 2
    dirs = (0x6000, 0x6004)

    def escribir(self, a, v):
        if a & 0x6000 == 0x6000:
            self.r[a >> 2 & 1] = v


class T3H59(Direccion):
    """59. 1 la dirección (A7-A0; con A8 = 1 la CPU no lee la ROM, ni el vector del NMI: al guardar siempre es 0)."""
    numeros = (59,)

    def escribir(self, a, v):
        if _rom(a):
            self.a = a & 0xFF


# ----------------------------------------------------------------------------------------------- fase 6b
class MMC3x220(MMC3):
    """220. En el 100.RBF, el MMC3 sin la protección de $A001."""
    numeros = (220,)
    grupo = 2

    def escribir(self, a, v):
        super().escribir(a, v & 0xCF if a >= 0x8000 and a & 0x6001 == 0 else v)


class MMC3b(MMC3):
    """Las placas con MMC3 de los grupos 1 y 2 (mapper_mmc3.v). 0-12 como el MMC3 y 13-15 (y lo que la placa no usa) lo de fuera.
    Al reponer (`repon`) los puertos del MMC3 no están cruzados y los registros de la placa se escriben en $5000-$5005 (PUERTOS)."""
    numeros = (12, 44, 45, 49, 52, 74, 134, 182, 187, 191, 196, 197, 198, 199, 205, 238, 245, 249, 250,
               114, 121, 165, 192, 194, 195, 208, 215, 219, 248)
    grupo = 2
    sin_comparar = ()
    # el byte exportado que va a cada puerto
    PUERTOS = {45: (13, 14, 15, 10), 199: (13, 14, 15, 10), 121: (13, 14, 15), 215: (13, 14, 15), 208: (13, 14, 15, 10, 6, 7),
               219: (13, 14, 15, 8, 10, 9), 248: (14, 15, 13),
               **{m: (14,) for m in (12, 49, 52, 114, 134, 165, 187, 196, 205, 238, 249)}}
    SEL = (0, 3, 1, 5, 6, 7, 2, 4)                                              # 114 y 182: $8000 D2-D0 barajados
    P215 = {1: (3, 2, 0, 4, 1, 5, 6, 7), 3: (5, 0, 1, 2, 3, 7, 6, 4), 4: (3, 1, 0, 5, 2, 4, 6, 7)}      # 215, según $5007: el puerto...
    S215 = {1: (0, 2, 6, 1, 7, 3, 4, 5), 2: (0, 5, 4, 1, 7, 2, 6, 3), 3: (0, 6, 3, 7, 5, 2, 4, 1), 4: (0, 2, 5, 3, 6, 1, 7, 4)}   # ...y la selección

    def reiniciar(self):
        super().reiniciar()
        self.x = {45: [0, 0, 0x0F, 0], 199: [0xFE, 0xFF, 1, 3], 215: [0, 3, 0], 208: [0x11, 0, 0, 0, 0, 0]}.get(self.m, [0] * 4)
        self.i45 = self.s114 = self.latch = self.prot = 0
        self.e = [0, 0, 0, 0x80, 0, 0, 0, 0]                                    # 121
        self.er, self.pp, self.cc = [0, 0, 0], [0x3C, 0x3D, 0x3E, 0x3F], list(range(8))     # 219

    @classmethod
    def lut208(cls, i):
        """La tabla de la protección del 208: la del HDL (no hace falta otra copia)."""
        if not hasattr(cls, '_lut'):
            import os
            import re
            v = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'hdl', 'rtl', 'mapper_mmc3.v')
            t = {int(a): int(b, 16) for a, b in re.findall(r"8'd(\d+): lut208 = 8'h(\w\w);", open(v, encoding='utf-8').read())}
            cls._lut = [t[j] for j in range(256)]
        return cls._lut[i]

    def puerto(self, i, v):
        m, x, e = self.m, self.x, self.e
        if i == 0:
            self.ext = v
            self.latch = v & 3
        if i == 1:
            self.ext_chr = v & 1
        if i == 2:
            self.prot = v
        if i < len(self.PUERTOS.get(m, ())) and m in (45, 199, 208, 215):
            # (208: x208, p208[0-3], i208)
            x[i] = v
        if m == 121:
            if i == 0:
                e[3], e[7], e[0] = v & 0x80, v >> 6 & 1, v & 63
            elif i == 1:
                e[4], e[1] = 0x42 if v & 0x80 else 0x83 if v & 0x40 else 0, v & 63
            elif i == 2:
                e[2] = v & 63
        if m == 219:
            er, pp = self.er, self.pp
            bajo = lambda j, n: pp.__setitem__(j, pp[j] & 0x30 | n & 15)
            if i == 0:
                er[2] = v & 0xF0
                bajo(0, v)
            elif i in (1, 2):
                er[i - 1] = v
            elif i == 3:
                bajo(1, v >> 4)
                bajo(2, v)
            elif i == 4:
                bajo(3, v)
            elif i == 5:
                for j in range(4):
                    pp[j] = pp[j] & 15 | (0x30 if v >> (4 + j) & 1 else 0)

    def fuera(self, a, v):
        """$4000-$7FFF."""
        m, x = self.m, self.x
        if m == 248:
            if a == 0x5080:
                self.prot = v
            else:
                self.m = 115
                super().escribir(a, v)
                self.m = m
        elif (m == 12 and 0x4020 <= a < 0x6000 or m == 205 and a >= 0x6000 or m == 134 and a == 0x6001 or m == 249 and a == 0x5000 or
              m == 187 and a in (0x5000, 0x6000) or m == 114 and a >= 0x5000 or
              m == 49 and a >= 0x6000 and self.r[10] == 0x80 or m == 52 and a >= 0x6000 and self.r[10] == 0x80 and not self.ext & 0x80):
            self.ext = v
        elif m == 238 and a >= 0x4020:                                           # (no la APU ni $4016)
            self.ext = (0, 2, 2, 3)[v & 3]
        elif m == 196 and 0x6000 <= a < 0x7000:
            self.ext = 0x80 | (v | v >> 4) & 15
        elif m == 45 and a >= 0x6000 and not x[3] & 0x40:
            x[self.i45] = v
            self.i45 = (self.i45 + 1) & 3
        elif m == 208 and a & 0x1800 == 0x0800 and a >= 0x4800:
            x[0] = v
        elif m == 208 and 0x5000 <= a < 0x5800:
            x[5] = v
        elif m == 208 and 0x5800 <= a < 0x6000:
            x[1 + (a & 3)] = v ^ self.lut208(x[5])
        elif m == 121 and 0x5000 <= a < 0x6000:
            self.e[4] = (0x83, 0x83, 0x42, 0)[v & 3]
            if a & 0x180 == 0x180:
                self.e[3] = v
        elif m == 215 and a in (0x5000, 0x5001, 0x5007):
            x[min(a & 7, 2)] = v

    def orden121(self, c, v):
        e, c6 = self.e, c & 63
        if c6 in (0x20, 0x29, 0x2B, 0x3C, 0x3F):
            e[7], e[0] = 1, v
        elif c6 == 0x26:
            e[7], e[0] = 0, v
        elif c6 == 0x2C:
            e[7], e[0] = 1, v or e[0]
        elif c6 == 0x28:
            e[7], e[1] = 0, v
        elif c6 == 0x2A:
            e[7], e[2] = 0, v
        elif c6 != 0x2F:
            c = 0
        e[5] = c

    def escribir219(self, a, v):
        er, d = self.er, v >> 1 & 0x7F
        if a & 3 == 0:
            er[0], er[1] = 0, v
        elif a & 3 == 2:
            er[0], er[1] = v, 0
        elif a & 3 == 1:
            if 0x23 <= er[0] <= 0x26:
                self.pp[0x26 - er[0]] = (v >> 2 & 1) << 3 | (v >> 3 & 1) << 2 | (v >> 4 & 1) << 1 | v >> 5 & 1
            q = er[1]
            if q in (0x08, 0x0A, 0x0E, 0x12, 0x16, 0x1A, 0x1E):
                er[2] = v << 4 & 0xF0
            else:
                for j, qs, y, o in ((0, (9,), 14, 0), (1, (0x0B,), 0x7F, 1), (2, (0x0C, 0x0D), 14, 0), (3, (0x0F,), 0x7F, 1),
                                    (4, (0x10, 0x11), 15, 0), (5, (0x14, 0x15), 15, 0), (6, (0x18, 0x19), 15, 0), (7, (0x1C, 0x1D), 15, 0)):
                    if q in qs:
                        self.cc[j] = er[2] | d & y | o

    def nucleo(self, k, v):
        r = self.r
        if k == 0:
            r[8] = v & 0xCF
        elif k == 5:
            return
        else:
            super().escribir(0x8000 | (k & 6) << 12 | k & 1, v)

    def escribir(self, a, v):
        m, r = self.m, self.r
        if a < 0x4000:
            return
        k = a >> 12 & 6 | a & 1
        if self.repon:
            if a < 0x8000:
                if a >> 12 == 5:
                    self.puerto(a & 7, v)
                return
            if k == 1 and m == 219:
                self.cc[r[8] & 7] = v
            if k == 2:
                self.i45, self.s114, self.e[6] = v >> 2 & 3, v >> 2 & 1, v >> 2
            if k == 3:
                self.e[5] = v & 63
                if m == 44:
                    self.ext = 6 if v & 7 == 7 else v & 7
            self.nucleo(k, v)
            return
        if a < 0x8000:
            self.fuera(a, v)
            return
        if m == 219 and a < 0xA000:
            self.escribir219(a, v)
            return
        if m == 44 and k == 3:
            self.ext = 6 if v & 7 == 7 else v & 7
        if m == 250:
            k, v = k & 6 | a >> 10 & 1, a & 0xFF
        elif m == 196:
            k = k & 6 | (1 if a & 12 or a < 0xC000 and a & 2 else 0)
            if a & 1 and not a & 12 and not (a < 0xC000 and a & 2):
                k &= 6
        elif m == 182:
            if k == 5:
                r[11] = v
            k = {1: 2, 2: 0, 4: 1, 6: 6, 7: 7}.get(k)
            if k == 0:
                v = v & 0xF8 | self.SEL[v & 7]
        elif m == 114:
            if k == 4:
                if not self.s114:
                    return
                self.s114 = 0
            elif k == 2:
                self.s114 = 1
            k = {1: 2, 2: 0, 3: 4, 4: 1, 5: 5, 6: 6, 7: 7}.get(k)
            if k == 0:
                v = v & 0xC0 | self.SEL[v & 7]
        elif m == 121 and k == 1:
            v6 = int('{:06b}'.format(v & 63)[::-1], 2)
            if a & 2:
                self.orden121(v, self.e[6])
                k = 0
            else:
                self.e[6] = v6
                if not self.e[7]:
                    self.orden121(self.e[5], v6)
        elif m == 215:
            k = self.P215.get(self.x[2] & 7, range(8))[k]
            if k == 0:
                v = v & 0xC0 | self.S215.get(self.x[2] & 7, range(8))[v & 7]
        elif m == 199 and k == 1 and r[8] & 8:
            self.x[r[8] & 3] = v
            return
        if k is not None:
            self.nucleo(k, v)

    def ppu_leer(self, a):
        if self.m == 165 and not a & 0x2000 and a & 0xFF8 in (0xFD0, 0xFE8):       # 165: el latch de CHR, como el del MMC2
            n = a >> 12 & 1
            self.latch = self.latch & ~(1 << n) | (a >> 3 & 1) << n

    def bytes(self):
        b, m, x, e = super().bytes(), self.m, self.x, self.e
        if m == 44:
            b[10] |= self.ext
        elif m in (45, 199):
            b[13:16], b[10] = x[:3], x[3]
            b[9] |= self.i45 << 2 if m == 45 else 0
        elif m == 114:
            b[9] |= self.s114 << 2
        elif m == 165:
            b[14] = self.latch
        elif m == 248:
            b[13] = self.prot
        elif m == 208:
            b[13:16], b[10], b[6], b[7] = x[:3], x[3], x[4], x[5]
        elif m == 121:
            b[13:16] = [e[3] & 0x80 | e[7] << 6 | e[0], (e[4] >> 6 & 1) << 7 | (e[4] >> 7) << 6 | e[1], e[2]]
            b[9], b[10] = b[9] | e[6] << 2, b[10] | e[5] & 63
        elif m == 215:
            b[13:16] = x[:3]
        elif m == 219:
            pp, er = self.pp, self.er
            b[:8] = self.cc
            b[13:16] = [er[2] | pp[0] & 15, er[0], er[1]]
            b[8], b[10] = (pp[1] & 15) << 4 | pp[2] & 15, b[10] | pp[3] & 15
            b[9] |= sum((pp[j] >> 5 & 1) << (4 + j) for j in range(4))
        return b

    @classmethod
    def tabla(cls, mapper):
        return [('w', 0x5000 + i, ('b', n)) for i, n in enumerate(cls.PUERTOS.get(mapper, ()))]


class Somari116(Mapa):
    """116 (102.RBF): VRC2, MMC3 y MMC1 en una placa. Bytes: ver mapper116.v; R0-R7 y el latch del MMC3, en la copia ($4240...)."""
    numeros = (116,)
    grupo = 2
    INI = {0x41: 2, 0x42: 4, 0x43: 5, 0x44: 6, 0x45: 7, 0x47: 1, 0x48: 0xFE, 0x49: 0xFF, 0x4A: 0xFF, 0x4B: 0xFF, 0x4C: 0xFC, 0x4D: 0xFD}

    def reiniciar(self):
        self.modo = self.vp0 = self.vmir = self.ctl = self.mir = self.ien = self.buf = self.n = 0
        self.vp1 = 1
        self.vc = [0xFF] * 4 + [4, 5, 6, 7]
        self.m1 = [0x0C, 0, 0, 0]

    @classmethod
    def copia_inicial(cls, mapper):
        return cls.INI                          # (la misma para el 116 y el 176: ss.s)

    def puerto(self, i, v):
        if i < 8:
            self.vc[i] = v
        elif i == 8:
            self.ien, self.mir, self.vp0 = v >> 7, v >> 6 & 1, v & 63
        elif i == 9:
            self.vmir, self.vp1 = v >> 6 & 1, v & 63
        elif i == 10:
            self.ctl, self.modo = v & 0xC7, v >> 3 & 7
        elif i == 11:
            self.n, self.m1[0] = v >> 5, v & 31
        elif i < 15:
            self.m1[i - 11] = v & 31
        elif i == 15:
            self.buf = v & 31

    def escribir(self, a, v):
        if a < 0x4000:
            return
        if self.repon and a < 0x8000:
            if a >> 12 == 5:
                self.puerto(a & 31, v)
            return
        if a < 0x8000:
            if a & 0x100:
                self.modo = v & 7
                if a & 1:
                    self.m1[0], self.m1[3], self.buf, self.n = 0x0C, 0, 0, 0
            return
        chip, p = self.modo & 3, a >> 12 & 7
        if chip == 0:
            if 0xB000 <= a <= 0xE003:
                j = (a >> 11 & 6 | a >> 11 & 1 | a >> 1 & 1) + 2 & 7
                self.vc[j] = v << 4 & 0xF0 | self.vc[j] & 15 if a & 1 else self.vc[j] & 0xF0 | v & 15
            elif p == 0:
                self.vp0 = v & 63
            elif p == 2:
                self.vp1 = v & 63
            elif p == 1:
                self.vmir = v & 1
        elif chip == 1:
            k = p & 6 | a & 1
            if k == 0:
                self.ctl = v & 0xC7
            elif k == 2:
                self.mir = v & 1
            elif k >= 6:
                self.ien = k & 1
        elif v & 0x80:
            self.m1[0] |= 0x0C
            self.buf = self.n = 0
        else:
            self.buf |= (v & 1) << self.n
            self.n += 1
            if self.n == 5:
                self.m1[p >> 1] = self.buf
                self.buf = self.n = 0

    def espia(self, a, v):
        if _rom(a) and self.modo & 3 == 1:
            k = a >> 12 & 6 | a & 1
            if k == 1:
                r = self.ctl & 7
                return (0x40 + r + (6 if r > 5 else 0), v)
            if k == 4:
                return (0x4E, v)
        return None

    def bytes(self):
        return self.vc + [self.ien << 7 | self.mir << 6 | self.vp0, self.vmir << 6 | self.vp1, self.ctl & 0xC0 | self.modo << 3 | self.ctl & 7,
                          self.n << 5 | self.m1[0]] + self.m1[1:] + [self.buf]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x5000 + i, ('b', i)) for i in range(16)] + [('w', 0x5010 + j, ('s', 0x40 + j)) for j in (0, 1, 2, 3, 4, 5, 12, 13, 14)]


class FK23C(Mapa):
    """176 (105.RBF). Bytes: ver mapper_fk23c.v; R0-R11 y el latch de IRQ, en la copia ($4240-$424B, $424E)."""
    numeros = (176,)
    grupo = 2

    def reiniciar(self):
        self.b = [0x20, 0, 0, 0, 0, 0]
        self.r = [0, 2, 4, 5, 6, 7, 0, 1, 0xFE, 0xFF, 0xFF, 0xFF]
        self.ps = [0, 1, 0x3E, 0x3F]

    @staticmethod
    def copia_inicial(mapper):
        return Somari116.INI

    def bancos(self):
        """Los bancos PRG siguen a los registros menos en los modos 5-7."""
        b, r = self.b, self.r
        modo, base = b[0] & 7, (b[3] & 0xC0) << 2 | b[1]
        if modo > 4:
            return
        if modo == 3:
            p = [base * 2, base * 2 + 1] * 2
        elif modo == 4:
            p = [(base & ~1) * 2 + i for i in range(4)]
        else:
            m = 0x3F >> modo
            p = [(x | base * 2) if b[0] & 0x40 else (x & m | base * 2 & ~m) for x in ((r[6], r[7], r[8], r[9]) if b[0] & 0x40 else (r[6], r[7], 0xFE, 0xFF))]
            if b[4] & 0x40:
                p[0], p[2] = p[2], p[0]
        self.ps = [x & 63 for x in p]

    def reg(self):
        s = self.b[4] >> 2 & 15
        return s if self.b[0] & 0x40 else s & 7

    def escribir(self, a, v):
        b = self.b
        if self.repon and a < 0x8000:
            if a >> 12 == 5:
                i = a & 31
                if i < 6:
                    b[i] = v & (0xFF, 0xFF, 0xFF, 0xFF, 0xFE, 0xF8)[i]
                elif 16 <= i < 28:
                    self.r[i - 16] = v
        elif 0x5000 <= a < 0x6000:
            if a & 16 and (b[5] & 0x40 or not b[5] & 0x20):
                i = a & 3
                if i == 0:
                    b[0] = b[0] & 0xC0 | (not v & 0x40) << 5 | (v >> 5 & 1) << 4 | (v >> 4 & 1) << 3 | v & 7
                    b[1] = b[1] & 0x7F | (v >> 3 & 1) << 7
                    b[3] = b[3] & 0xBF | v >> 7 << 6
                elif i == 1:
                    b[1] = b[1] & 0x80 | v & 0x7F
                elif i == 2:
                    b[2], b[3] = v, b[3] & 0x4F | (v >> 6 & 1) << 7
                else:
                    b[0] = b[0] & 0x3F | (v >> 1 & 1) << 6 | (v >> 6 & 1 | v >> 2 & 1) << 7
        elif _rom(a):
            k = a >> 12 & 6 | a & 1
            if b[0] & 0x80 and (a < 0xA000 or a >= 0xC000):
                b[3] = b[3] & 0xCF | (v & 3) << 4
            if k == 0:
                b[4] = b[4] & 2 | (v & 0xC0) | (v & 15) << 2
            elif k == 1 and self.reg() < 12:
                self.r[self.reg()] = v
            elif k == 2:
                b[3] = b[3] & 0xF3 | (v & 3) << 2
            elif k == 3:
                on = v >> 5 & 1
                b[3] = b[3] & 0xFC | (v & 3 if on else 0)
                b[5] = v & 0xE0 | (v & 8) << 1 & (on << 4) | (v & 4) << 1 & (on << 3)
            elif k >= 6:
                b[4] = b[4] & ~2 | (k & 1) << 1
        self.bancos()

    def espia(self, a, v):
        if _rom(a):
            k = a >> 12 & 6 | a & 1
            if k == 4:
                return (0x4E, v)
            if k == 1 and self.reg() < 12:
                return (0x40 + self.reg(), v)
        return None

    def bytes(self):
        return self.b + self.ps

    @staticmethod
    def previa(mapper):
        # Los bancos van aquí y no en la salida: eran 168 ciclos del VBlank del juego, y uno que lo llena (Koudai Jingling: 64
        # bytes de letras) acababa de escribir en $2007 con la pantalla ya dibujándose (tiles rotos al cargar, NES, 2026-12-28).
        # Primero, los bancos PRG puestos: con el modo extendido y la base a 0 son R6-R9; el modo guardado los deja o los rehace
        t = [('w', 0x5001, ('k', 0)), ('w', 0x5003, ('k', 0)), ('w', 0x5004, ('k', 0)), ('w', 0x5000, ('k', 0x40))]
        t += [('w', 0x5016 + i, ('b', 6 + i)) for i in range(4)] + [('w', 0x5000 + i, ('b', i)) for i in range(6)]
        return t + [('sec', 0x5010, 0x40, 12, 1)]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x5004, ('b', 4)), ('w', 0x501E, ('s', 0x4E))]     # la IRQ: si está activa, la recarga y su contador


class Coolboy(Mapa):
    """268 (104.RBF). Bytes: ver mapper_coolboy.v."""
    numeros = (268,)
    grupo = 2

    def reiniciar(self):
        self.r = [0, 2, 4, 5, 6, 7, 0, 1, 0, 0, 0 if self.cfg & 1 else 1, 0, 0, 0, 0, 0]

    def escribir(self, a, v):
        r = self.r
        if self.repon and a < 0x8000:
            if a >> 12 == 5 and a & 15 != 11:
                r[a & 15] = v & 1 if a & 15 == 10 else v
        elif _w6000(a):
            if not r[15] & 0x80 or r[15] & 0x10:
                r[12 + (a & 3)] = v
        elif _rom(a):
            k = a >> 12 & 6 | a & 1
            if k == 0:
                r[8] = r[8] & 0x38 | v & 0xC7
            elif k == 1:
                r[r[8] & 7] = v & (0xFE if r[8] & 7 < 2 else 0xFF)
            elif k == 2:
                r[10] = v & 1
            elif k == 3:
                r[8] = r[8] & 0xCF | v >> 2 & 0x30
            elif k == 4:
                r[9] = v
            elif k >= 6:
                r[8] = r[8] & 0xF7 | (k & 1) << 3

    def bytes(self):
        return self.r

    cache = 512                     # (el 111.RBF, por trozos)

    def paginas(self):
        r, x0, x1, x3 = self.r, self.r[12], self.r[13], self.r[15]
        assert not x3 & 0x50                                # (sin los modos GNROM y el de $C000 a 0)
        m = 0x3F ^ (x0 & 0x40) >> 2 ^ (x1 & 0x80) >> 2 | x1 & 0x40 | (x1 & 0x20) << 2
        base = (x0 >> 4 & 3) << 6 | (x1 >> 2 & 3) << 4 | (x1 >> 4 & 1) << 3 | x0 & 7
        p = [r[6], r[7], 0xFE, 0xFF]
        if r[8] & 0x40:
            p[0], p[2] = p[2], p[0]
        return [base << 4 & ~m | x & m for x in p]

    @staticmethod
    def tabla(mapper):
        return [('w', 0x5000 + i, ('b', i)) for i in range(16) if i != 11]


class Grande(Mapa):
    """Un mapper de los RBF de ROM grandes: con `repon`, $5000-$500F reponen los 16 bytes que se exportan (self.r).
    MASC: los bits que existen de cada uno. Para tools/bios/parada.py: `cache` y paginas(), la página de cada ventana de 8 KiB."""
    grupo = 2
    INI = [0] * 16
    MASC = [0xFF] * 16
    cache = 16                      # páginas de 16 KiB, con bits de uso (63, 162, 176)

    def reiniciar(self):
        self.r = list(self.INI)

    def escribir(self, a, v):
        if self.repon and a < 0x8000:
            if a >> 12 == 5:
                self.r[a & 15] = v & self.MASC[a & 15]
        elif not self.gancho:
            self.juego(a, v)

    def bytes(self):
        return self.r

    @staticmethod
    def tabla(mapper):
        return [('w', 0x5000 + i, ('b', i)) for i in range(16)]


class FS304(Grande):
    """162 (116.RBF): los cuatro registros, $5000-$5300."""
    numeros = (162,)
    MASC = [0xFF] * 4 + [0] * 12

    def juego(self, a, v):
        if a >> 12 == 5:
            self.r[a >> 8 & 3] = v

    def paginas(self):
        """La página de 16 KiB de cada ventana de 8 KiB (None: no lee la ROM)."""
        r = self.r
        a16 = r[0] >> 1 & 1 if r[3] & 4 else 1
        a15 = (r[0] & 1 if r[3] & 4 else 1) if r[3] & 1 else r[1] >> 1 & 1
        b = (r[2] & 3) << 4 | r[0] & 0x0C | a16 << 1 | a15
        return [b << 1, b << 1, b << 1 | 1, b << 1 | 1]


class BMC63(Grande):
    """63 (113.RBF): los 15 bits bajos de la dirección escrita."""
    numeros = (63,)
    MASC = [0xFF, 0x7F] + [0] * 14

    def juego(self, a, v):
        if _rom(a):
            self.r[0], self.r[1] = a & 0xFF, a >> 8 & 0x7F

    def bancos(self):
        """Los bancos de 8 KiB de las cuatro ventanas."""
        la = self.r[1] << 8 | self.r[0]
        pg, x = (la >> 3 & 0x7F) << 2, la >> 2 & 1
        b = [pg | (i if la & 2 else x << 1 | i & 1) for i in range(4)]
        if la & 0x800:
            b[3] = (la >> 2 & 31) << 2 | ((la >> 2 | la >> 1) & 1) << 1 | 1
        return b

    def bajos(self):
        return [x & 1 for x in self.bancos()]

    def paginas(self):
        b = [x >> 1 for x in self.bancos()]
        return [None, None] + b[2:] if self.r[1] & 3 == 3 else b


class SV53(Grande):
    """53 (113.RBF): $6000 (juego, modo y espejo; solo en el modo del menú) y el banco de 16 KiB."""
    numeros = (53,)
    MASC = [0x3F, 7] + [0] * 14
    cache = 53

    def juego(self, a, v):
        if _rom(a):
            self.r[1] = v & 7
        elif _w6000(a) and not self.r[0] & 16:
            self.r[0] = v & 0x3F


class GA23C(Grande):
    """45 (114.RBF, por trozos). 0-3 los registros de fuera; 4-11 R0-R7; 12 {IRQ, espejo, CHR y PRG invertidas, 0, elegido}; 13 cuál de
    los de fuera toca; 14 el latch de la IRQ. (Interno: 100; el 45 pequeño exporta otra cosa.)"""
    numeros = (100,)
    INI = [0, 0, 0, 0, 0, 2, 4, 5, 6, 7, 0, 1, 0, 0, 0, 0]
    MASC = [0xFF] * 12 + [0xF7, 3, 0xFF, 0]
    cache = 512

    def mmc3(self, k, v):
        """Una escritura en el MMC3 (k = {A14, A13, A0})."""
        r = self.r
        if k == 0:
            r[12] = r[12] & 0xC0 | v >> 2 & 0x30 | v & 7
        elif k == 1:
            n = r[12] & 7
            r[4 + n] = v & (0xFE if n < 2 and self.cache == 512 else 0xFF)
        elif k == 2:
            r[12] = r[12] & 0xBF | (v & 1) << 6
        elif k == 4:
            r[14] = v
        elif k >= 6:
            r[12] = r[12] & 0x7F | (k & 1) << 7

    def juego(self, a, v):
        r = self.r
        if _w6000(a) and not r[3] & 0x40:
            r[r[13]] = v
            r[13] = r[13] + 1 & 3
        elif _rom(a):
            self.mmc3(a >> 12 & 6 | a & 1, v)

    def bancos_mmc3(self):
        r = self.r
        b = [r[10], r[11], 0xFE, 0xFF]
        return [b[2], b[1], b[0], b[3]] if r[12] & 0x10 else b

    def paginas(self):
        return [x & (0x3F ^ self.r[3] & 0x3F) | self.r[1] for x in self.bancos_mmc3()]


class Varios121(GA23C):
    """El 121.RBF: 45 (placa 2), 126 (3), 215 (4 y 5), 46 (6), 104 (7) y 289 (8). Los bytes, como en el 45; 0-3, los de cada placa."""
    numeros = (120,)
    cache = 121

    def juego(self, a, v):
        r, p = self.r, self.sub
        if _rom(a):
            if p == 6:
                r[1] = v
            elif p == 8:
                r[2] = v
            elif p == 7:
                if a & 0x4000:
                    r[0] = r[0] & 0xF0 | v & 15
                elif not a & 0x2000 and v & 8:
                    r[0] = r[0] & 0x8F | (v & 7) << 4
            else:
                self.mmc3(a >> 12 & 6 | a & 1, v)       # (sin el orden cambiado del 215)
        elif _w6000(a):
            if p == 2 and not r[3] & 0x40:
                r[r[13]] = v ^ (15 if r[13] == 2 else 0)
                r[13] = r[13] + 1 & 3
            elif p == 3 and (a & 3 in (1, 2) or not r[3] & 0x80):
                r[a & 3] = v
            elif p == 6:
                r[0] = v
            elif p == 8 and a & 0x1FFE == 0:
                r[a & 1] = v
        elif a >> 12 == 5 and p in (4, 5) and a & 7 in (0, 1, 7):
            r[{0: 0, 1: 1, 7: 2}[a & 7]] = v ^ (3 if a & 7 == 1 else 0)

    def paginas(self):
        """Solo la placa del 45, la de las pruebas."""
        assert self.sub == 2
        return GA23C.paginas(self)

    def paginas_chr(self):
        r = self.r
        x2 = r[2] ^ 15
        m = 0xFF >> (7 - (x2 & 7)) if x2 & 8 else 0
        c2, c1 = [r[4] & 0xFE, r[4] | 1, r[5] & 0xFE, r[5] | 1], r[6:10]
        return [(x & m | r[0] | (x2 >> 4 & 7) << 8) >> 3 for x in (c1 + c2 if r[12] & 0x20 else c2 + c1)]

    def tamanos(self):
        r, x2 = self.r, self.r[2] ^ 15
        if r[13] or not any(r[:4]):
            return 2, 2
        return next((6 - i for i in range(4) if not r[3] >> (5 - i) & 1), 2), {15: 5, 14: 4, 13: 3, 12: 2, 11: 1}.get(x2 & 15, 0)


class OneBus(Grande):
    """256 (118.RBF). 0-6 $4100, $4105, $4107-$410B; 7-12 $2012-$2017; 13 {IRQ, espejo, 000, $2018 bits 6-4}; 14 $201A; 15 el latch de la IRQ."""
    numeros = (109,)
    INI = [0, 0, 0, 1] + [0] * 12
    MASC = [0xFF] * 13 + [0xC7, 0xFF, 0xFF]
    cache = 118

    def irq(self, k, v):
        r = self.r
        if k == 0:
            r[15] = v
        elif k >= 2:
            r[13] = r[13] & 0x7F | (k & 1) << 7

    def juego(self, a, v):
        r = self.r
        if a & 0xFFF0 == 0x4100:
            i = a & 15
            if i in (0, 5, 7, 8, 9, 10, 11):
                r[{0: 0, 5: 1}.get(i, i - 5)] = v
            elif 1 <= i <= 4:
                self.irq(i - 1, v)
            elif i == 6:
                r[13] = r[13] & 0xBF | (v & 1) << 6
        elif a & 0xFFF0 == 0x2010:
            i = a & 15
            if 2 <= i <= 7:
                r[i + 5] = v
            elif i == 8:
                r[13] = r[13] & 0xF8 | v >> 4 & 7
            elif i == 10:
                r[14] = v
        elif _rom(a) and not r[6] & 8:
            k = a >> 12 & 6 | a & 1
            if k == 0:
                r[1] = r[1] & 0x20 | v & 0xDF
            elif k == 1:
                r[(11, 12, 7, 8, 9, 10, 2, 3)[r[1] & 7]] = v
            elif k == 2:
                r[13] = r[13] & 0xBF | (v & 1) << 6
            elif k >= 4:
                self.irq(k - 4, v)

    def paginas(self):
        r = self.r
        m = (0x3F, 0x1F, 0x0F, 7, 3, 1, 0, 0xFF)[r[6] & 7]
        p = [r[2], r[3], r[4] if r[6] & 0x40 else 0xFE, 0xFF]
        if r[1] & 0x40:
            p[0], p[2] = p[2], p[0]
        return [(r[0] >> 4 & 3) << 8 | x & m | r[5] & ~m & 0xFF for x in p]

    def paginas_chr(self):
        r = self.r
        m = {1: 0x7F, 2: 0x3F, 4: 0x1F, 5: 0x0F, 6: 7}.get(r[14] & 7, 0xFF)
        c2, c1 = [r[11] & 0xFE, r[11] | 1, r[12] & 0xFE, r[12] | 1], r[7:11]
        return [((r[0] & 3) << 11 | (r[13] & 7) << 8 | x & m | r[14] & 0xF8 & ~m) >> 3 for x in (c1 + c2 if r[1] & 0x80 else c2 + c1)]

    def tamanos(self):
        return self.r[6] & 7, self.r[14] & 7


class JY90(Grande):
    """90 (119.RBF). 0-3 los bancos de PRG; 4 el bit 8 de los ocho de CHR; 5 $D000; 6 $D003; 7-8 los factores; 9 $5803; 10 {IRQ activa,
    espejo}; 11-14 la IRQ ($C001, $C004-$C006). Los bytes bajos de la CHR, en la copia ($4240-$4247)."""
    numeros = (110,)
    MASC = [0x7F] * 4 + [0xFF] * 6 + [0x83, 0xFF, 0xFF, 0xFF, 0xFF, 0]
    cache = 119

    def reiniciar(self):
        super().reiniciar()
        self.cl = [0] * 8

    def escribir(self, a, v):
        if self.repon and a >> 12 == 5 and a & 16:
            self.cl[a & 7] = v
        else:
            super().escribir(a, v)

    def espia(self, a, v):
        return (0x40 + (a & 7), v) if a >> 12 == 9 and not self.gancho else None

    def juego(self, a, v):
        r = self.r
        z = a >> 12
        if z == 8:
            r[a & 3] = v & 0x7F
        elif z == 9:
            self.cl[a & 7] = v
        elif z == 10:
            r[4] = r[4] & ~(1 << (a & 7)) | (v & 1) << (a & 7)
        elif z == 12:
            k = a & 7
            if k in (0, 2, 3):
                r[10] = r[10] & 0x7F | (v << 7 & 0x80 if k == 0 else 0 if k == 2 else 0x80)
            elif k == 1:
                r[11] = v
            elif 4 <= k <= 6:
                r[8 + k] = v ^ (r[14] if k < 6 else 0)
        elif z == 13 and not a & 4 and a & 3 != 2:
            if a & 3 == 1:
                r[10] = r[10] & 0x80 | v & 3
            else:
                r[5 if a & 3 == 0 else 6] = v
        elif a & 0xF800 == 0x5800 and a & 3 != 2:
            r[(7, 8, 0, 9)[a & 3]] = v

    def paginas(self):
        r, m = self.r, self.r[5]
        p = [int('{:07b}'.format(x)[::-1], 2) & 0x77 if m & 3 == 3 else x for x in r[:4]]
        fijo = p[3] if m & 4 else 0x3F
        q = {0: [(fijo & 15) << 2 | i for i in range(4)],
             1: [(p[1] & 31) << 1, (p[1] & 31) << 1 | 1, (fijo & 31) << 1, (fijo & 31) << 1 | 1]}.get(m & 3, p[:3] + [fijo])
        return [(r[6] >> 1 & 3) << 6 | x & 63 for x in q]

    def paginas_chr(self):
        r, m = self.r, self.r[5] >> 3 & 3
        out = []
        for i in range(8):
            j = (0, i & 4, i & 6, i)[m]
            if m & 2 and r[6] & 0x80:
                j &= ~2
            b = (r[4] >> j & 1) << 8 | self.cl[j]
            b = (b << 3 | i, b << 2 | i & 3, b << 1 | i & 1, b)[m] & 0x1FF
            hi = b >> 8 if r[6] & 0x20 else r[6] & 1
            out.append(((r[6] >> 3 & 3) << 9 | hi << 8 | b & 0xFF) >> 3)
        return out

    def tamanos(self):
        return (16, 16) if self.r[5] >> 3 & 3 == 3 else (4, 2)

    @staticmethod
    def tabla(mapper):
        return [('w', 0x5010 + i, ('s', 0x40 + i)) for i in range(8)] + Grande.tabla(mapper)


class FK23Cc(FK23C):
    """176 (115.RBF): como el pequeño, con bancos de 11 bits y el byte 10 = la parte alta del submapper 3 ($5006 al reponer)."""
    numeros = (102,)
    cache = 16

    def reiniciar(self):
        super().reiniciar()
        self.msb = 0
        self.ps = [0, 1, 0xFE, 0xFF] if self.sub == 3 else [0, 1, 0x3E, 0x3F]

    def escribir(self, a, v):
        if self.repon and a == 0x5006:
            self.msb = v & 15
        else:
            super().escribir(a, v)

    def bancos(self):
        b, r = self.b, self.r
        modo, sub3 = b[0] & 7, self.sub == 3
        if modo > 4:
            return
        base = (self.msb << 8 | (b[1] & 0x7F) << 1) if sub3 else ((b[3] & 0xC0) << 2 | b[1]) << 1
        if modo == 3:
            p = [base, base | 1] * 2
        elif modo == 4:
            p = [base & ~3 | i for i in range(4)]
        else:
            m, ext = 0xFF if sub3 and not modo else 0x3F >> modo, b[0] & 0x40
            p = [x | base if ext else x & m | base & ~m for x in (r[6], r[7], r[8] if ext else 0xFE, r[9] if ext else 0xFF)]
            if b[4] & 0x40:
                p[0], p[2] = p[2], p[0]
        self.ps = p

    def bajos(self):
        return [x & 1 for x in self.ps]

    def paginas(self):
        assert max(self.ps) < 512                           # (hasta 4 MiB)
        return [x >> 1 for x in self.ps]

    def info(self):
        return 0x80 | self.b[0] & 7

    def bytes(self):
        return self.b + [x & 0xFF for x in self.ps] + [self.msb]

    @staticmethod
    def previa(mapper):
        return [('w', 0x5006, ('b', 10))] + FK23C.previa(176)


FAMILIAS = [UxROM, CNROM, AxROM, MMC1, MMC3,
            ColorDreams, GxROM, Nina03, HES, Jaleco87, Sachen148, Bandai152, Sunsoft1, Jaleco86, Jaleco140, Bandai70,
            Camerica, Quattro, BNROM, Namco108, Taito33,
            MMC2, VRC24, SS88006, FME7, Namco210, BandaiFCG, Datach, RAMBO1, VRC6, VRC7, N163, MMC5, FDS,
            VRC1, IremG101, IremH3001, TaitoX1005, TaitoX1017, Sunsoft4, Sunsoft3, Sunsoft2, Jaleco72, Jaleco78, Latch, VRC3,
            CPROM, Action53, OekaKids,
            Dato, Direccion, NTDEC221, GK57, Ventanas8, FengShenBang, BMC51, Reset60, FDS108, Waixing164, Kaiser171, Kaiser175,
            MagicKid190, Decathlon244,
            Sachen8259, Sachen133, TXC, Caltron41, Rumble46, Action52, Dato241, NTDEC112, Daou156, NTDEC193, Maxi15, BS5, HP898F, T3H59,
            MMC3x220, MMC3b, Somari116, FK23C, Coolboy,
            FS304, BMC63, SV53, GA23C, Varios121, OneBus, JY90, FK23Cc]

# El número de un byte con que el OS y la cabecera de los estados conocen los mappers de 256 en adelante (los dos números internos son
# de mappers sin RBF). l_n20 (el byte 8 de la cabecera, que también va en el estado) los distingue de todos modos.
ALIAS = {268: 62, 286: 29, 319: 98}

ADMITIDOS = {0: None}
for _f in FAMILIAS:
    for _n in _f.numeros:
        assert _n not in ADMITIDOS, _n
        ADMITIDOS[_n] = _f

# Los de los RBF de ROM grandes (111-121): sus registros no son los del mismo mapper en su RBF pequeño. ss.s elige el número por
# el RBF (l_grande); 113 lleva dos. Los del 111, el 112 y el 117 son el 268, el 228 y el MMC5 de siempre: esperan por su RBF.
GRANDES = {111: 268, 112: 228, 113: 63, 114: 100, 115: 102, 116: 162, 117: 5, 118: 109, 119: 110, 121: 120}
SOLO_GRANDES = {63, 53, 100, 102, 162, 109, 110, 120}
RBF_EN_ESPERA = {111}                              # (el 112, el 117 y los de SOLO_GRANDES: vistos en la NES el 28 y el 29-12-2026)

# Programados y bien en el PC, pero sin comprobar en una consola: el OS que se publica los lanza sin save states, como hasta ahora.
# Al comprobar uno se quita de aquí. Con N8_SS_TODOS=1 al compilar el OS (y al correr probar_ss.py) entran todos, para probarlos;
# con N8_SS_TODOS=96,12,r111, solo esos (r111: el 111.RBF, RBF_EN_ESPERA; todos a la vez apenas caben en el overlay 2).
EN_ESPERA = {
    96,                                             # Oeka Kids: solo lee la tableta y el menú no se abre
    319,                                            # sus multicarts salen en negro (también en Mesen2 con su propio mapper)
    12,                                             # Dragon Ball Z 5 se queda en negro en la NES, también sin save states
    134,                                            # 7-in-1 se congela en la NES (sin averiguar si es por los save states)
    15, 38, 51, 61, 101, 149, 151, 171, 175, 200, 201, 202, 203, 213, 214, 221, 231, 243,   # fase 6a
    44, 49, 52, 182, 198, 199, 205, 220, 248,                                             # fase 6b
}
assert EN_ESPERA <= set(ADMITIDOS)


def en_el_os():
    """Los mappers con save states en el OS que se compila."""
    todos = os.environ.get('N8_SS_TODOS', '')
    if todos == '1':
        return set(ADMITIDOS)
    return set(ADMITIDOS) - (EN_ESPERA - {int(n) for n in todos.split(',') if n and n[0] != 'r'})


def grande_en_el_os(rbf):
    """El mapper que repone un RBF de ROM grandes en el OS que se compila; None si no lleva save states."""
    todos = os.environ.get('N8_SS_TODOS', '')
    m = GRANDES.get(rbf)
    if m not in en_el_os() or rbf in RBF_EN_ESPERA and todos != '1' and 'r%d' % rbf not in todos.split(','):
        return None
    return m


def modelo(mapper, cfg=0, sub=0):
    """El modelo del mapper (None si no se admite o es el 0, que no tiene registros)."""
    f = ADMITIDOS.get(mapper)
    return f(mapper, cfg, sub) if f else None


def tabla(mapper):
    f = ADMITIDOS.get(mapper)
    return f.tabla(mapper) if f else []


def especial(mapper):
    f = ADMITIDOS.get(mapper)
    return f.especial if f else ESP_NADA


def previa(mapper):
    f = ADMITIDOS.get(mapper)
    return f.previa(mapper) if f else []


def copia_vacia(mapper):
    """La copia ($4230-$42BF) como la deja el OS al lanzar."""
    c = [0] * COPIA_N
    f = ADMITIDOS.get(mapper)
    for lo, v in (f.copia_inicial(mapper) if f else {}).items():
        c[lo - COPIA] = v
    return c


def _origen(e, b, snd):
    """(dirección, dato) de una entrada ('w', dir, origen)."""
    _, d, o = e
    t, x = o[0], o[1]
    if t == 'b':
        return d, b[x]
    if t == 'd':
        return d, b[x] >> o[2]
    if t == 'k':
        return d, x
    if t == 's':
        return d, snd[x - COPIA]
    if t == 'a':
        return d | b[x] | b[x + 1] << 8, b[o[2]]
    return d & 0xFF00, b[x] | (d & 0xFF)


def escrituras(mapper, b, snd=None):
    """Las escrituras (dirección, dato) que hace la tabla de salida con los bytes exportados `b` y la copia `snd` (144)."""
    snd = snd or [0] * COPIA_N
    out, saltar = [], False
    for e in tabla(mapper):
        if saltar:
            saltar = False
        elif e[0] == 'si':
            saltar = (b[e[1]] & e[2]) == 0
        else:
            out.append(_origen(e, b, snd))
    return out


def _seguidos(t, i):
    """Cuántas entradas desde la i son n bytes seguidos (exportados enteros o de la copia) en n direcciones seguidas."""
    n, d, o = 0, t[i][1], t[i][2]
    while i + n < len(t) and t[i + n][0] == 'w' and t[i + n][1] == d + n and tuple(t[i + n][2]) == (o[0], o[1] + n) and (d + n) >> 8 == d >> 8:
        n += 1
    return n if o[0] in 'bs' else 1


def codificar_tabla(t, juntar=False):
    out, hechas = [], 0
    for i, e in enumerate(t):
        if i < hechas:
            continue
        if juntar and e[0] == 'w' and (i == 0 or t[i - 1][0] != 'si') and _seguidos(t, i) > 1:
            n = _seguidos(t, i)
            out += [e[1] >> 8, e[1] & 0xFF, 0x86, e[2][1], n]
            hechas = i + n
            continue
        assert e[0] != 'si' or t[i + 1][0] == 'w'
        if e[0] == 'si':
            out += [0x00, e[2], e[1]]
        elif e[0] == 'esp':
            out += [0x01, e[1]]
        elif e[0] == 'sec':
            _, d, lo, n, paso = e
            assert COPIA <= lo and lo + n <= COPIA + COPIA_N and 0 < n < 256
            out += [d >> 8, d & 0xFF, 0x83, lo, n, paso]
        elif e[0] == 'par':
            _, d, i0, lo, n = e
            out += [d >> 8, d & 0xFF, 0x84, i0, lo, n]
        else:
            _, d, o = e
            assert 0x4000 <= d < 0xFF00 and (o[0] in 'ks' or o[1] < 16)
            out += [d >> 8, d & 0xFF]
            out += {'b': lambda: [o[1]], 'd': lambda: [o[2] << 4 | o[1]], 'k': lambda: [0x80, o[1]], 's': lambda: [0x81, o[1]],
                    'o': lambda: [0x82, o[1]], 'a': lambda: [0x85, o[1], o[2]]}[o[0]]()
    return out + [0xFF]


def codificar(mapper):
    """Las tablas en bytes para el OS: especial, la previa y la de salida, cada una hasta su $FF."""
    return [especial(mapper)] + codificar_tabla(previa(mapper)) + codificar_tabla(tabla(mapper), True)


def escrituras_especial(mapper, b):
    """Lo que el residente escribe con su código propio después de la tabla (os/src/ss_res.s, programa_salida)."""
    e = especial(mapper)
    out = []
    if e == ESP_MMC1:
        out.append((0x8000, 0x80))
        for x, d in enumerate((0x8000, 0xA000, 0xC000, 0xE000)):
            out += [(d, (b[x] >> j) & 1) for j in range(5)]
        n = b[5] & 7
        if 1 <= n <= 4:
            v = b[4] >> (5 - n)
            out += [(0x8000, (v >> j) & 1) for j in range(n)]
    elif e == ESP_MMC3:
        for i in range(8):
            out += [(0x8000, (b[8] & 0xE0) | i), (0x8001, b[i])]
        out += [(0x8000, b[8]), (0xA000, b[9]), (0xA001, b[10]), (0xC000, b[11]), (0xC001, b[11]),
                (0xE000 | (b[12] & 1), b[12] & 1)]
    return out


def escrituras_previas(mapper, b, snd=None, ahora=None, exram=None, r2000=0):
    """Lo que hacen los programas previos, en orden: (dirección, dato) o (dirección, None) si es una lectura. ahora: lo que exporta
    el chip en ese momento (FDS: el paso del modulador); exram: la ExRAM guardada (MMC5; sin ella no se incluye); r2000: $2000."""
    snd = snd or [0] * COPIA_N
    out, saltar = [], False
    for e in previa(mapper):
        if saltar:
            saltar = False
        elif e[0] == 'si':
            saltar = (b[e[1]] & e[2]) == 0
        elif e[0] == 'w':
            out.append(_origen(e, b, snd))
        elif e[0] == 'sec':
            _, d, lo, n, paso = e
            out += [(d + i * paso, snd[lo - COPIA + i]) for i in range(n)]
        elif e[0] == 'par':
            _, d, i0, lo, n = e
            for i in range(n):
                out += [(d, i0 + i), (d | 0x20, snd[lo - COPIA + i])]
        elif e[1] == PV_N163:
            if b[3] & 0x80:
                out += [(0x4800, None)] * ((b[4] - b[3]) & 0x7F)
        elif e[1] == PV_FDS:                # hasta el paso guardado y luego la tabla entera, que da la vuelta y acaba ahí
            k = ((b[12] - (ahora or b)[12]) >> 1) & 31
            q = b[12] >> 1
            out += [(0x4088, 0)] * k + [(0x4088, snd[0x80 - COPIA + ((q + i) & 31)]) for i in range(32)]
        elif e[1] == PV_EXRAM:
            for i in range(256):
                out += [(0x5C00 + i + 256 * p, x[i + 256 * p]) for x in ([exram] if exram else []) for p in range(4)]
        elif e[1] == PV_PPU:
            out.append((0x2000, r2000 & 0x7F))
    return out


def lecturas_ppu(mapper, b):
    """Las lecturas de la PPU ($2006/$2007) con que el residente deja los latches del MMC2/MMC4 y del 96 como estaban (en el 96,
    la primera es solo la dirección $0000 que el residente ya había puesto: hay que entrar en las nametables desde fuera)."""
    if especial(mapper) == ESP_OEKA:
        return [0x0000, 0x20D8 | b[1] << 8]
    if especial(mapper) != ESP_MMC2:
        return []
    return [0x0FE8 if b[6] & 1 else 0x0FD8, 0x1FE8 if b[6] & 2 else 0x1FD8]


def comparables(mapper, b):
    """Los bytes exportados que se comparan (sin los contadores que cambian solos)."""
    f = ADMITIDOS.get(mapper)
    fuera = f.sin_comparar if f else ()
    return [x for i, x in enumerate(b) if i not in fuera]


def reponer(mapper, b, snd=None, **k):
    """Todas las escrituras (y lecturas) al cargar: los programas previos, la tabla de salida y luego lo especial."""
    return escrituras_previas(mapper, b, snd, **k) + escrituras(mapper, b, snd) + escrituras_especial(mapper, b)
