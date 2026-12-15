"""ss_mapas.py — los mappers con save states (fase 3): un modelo de cada uno y su tabla de reposición.

GPL-3.0-or-later. Ver docs/save-states-diseno.md («Plan de la fase 3»).

Es la fuente única de tres cosas que tienen que cuadrar:
  - el modelo de cada mapper (lo que exporta su `sst` en hdl/rtl tras unas escrituras de la CPU): lo usa el modelo del
    motor de tools/bios/maquina.py y el generador de vectores del banco hdl/sim/tb_ss_mapas.v (gen_ss_mapas.py), que
    comprueba que el HDL exporta lo mismo que el modelo y que reponer con la tabla deja el mapper igual;
  - la tabla de reposición (las escrituras que el programa de salida hace al cargar), que os/herramientas/ss_tablas.py
    convierte en os/build/ss_tablas.inc para el overlay 4 (os/src/ss.s);
  - qué mappers se admiten.

Una tabla es una lista de entradas:
  ('w', dir, origen)   escribir en dir. origen: ('b', i) el byte i exportado; ('n', i) su nibble alto (byte >> 4);
                       ('k', c) la constante c (0-63); ('o', i) el byte i | (dir & $FF), escrito en dir & $FF00.
  ('si', i, mascara)   si (byte i & mascara) == 0, se salta la entrada siguiente.
Codificación para el OS (3 bytes por entrada): escribir = dir alta, dir baja, origen ($00-$0F byte, $10-$1F nibble alto,
$40-$7F constante, $80-$8F byte | dir baja); condición = $00, máscara, byte.
`especial`: lo que el residente hace además, después de la tabla: 0 nada, 1 MMC1 (el serie), 2 MMC3 (R0-R7 y lo demás);
3 MMC2/MMC4: al restaurar (también tras guardar) lee por $2007 $0FD8/$0FE8 y $1FD8/$1FE8 para dejar los latches como
estaban (los mueven las lecturas de la PPU del modo SS).
`sin_comparar`: bytes exportados que cambian solos (contadores de IRQ): ni el banco ni las pruebas los comparan.
"""

ESP_NADA, ESP_MMC1, ESP_MMC3, ESP_MMC2 = 0, 1, 2, 3


def _rom(a):
    return a >= 0x8000


def _w6000(a):
    return 0x6000 <= a < 0x8000


class Mapa:
    """Un mapper: estado, escrituras de la CPU (dirección de 16 bits) y exportación (16 bytes; None = no se compara)."""
    numeros = ()
    especial = ESP_NADA
    sin_comparar = ()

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
    numeros = (4, 118, 37, 47, 115, 189)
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
    """206 y sus variantes 76, 88, 95: R0-R7 y el registro elegido."""
    numeros = (206, 76, 88, 95)

    def reiniciar(self):
        self.r = [0, 2, 4, 5, 6, 7, 0, 1]
        self.sel = 0

    def escribir(self, a, v):
        if _rom(a):
            if a & 1 == 0:
                self.sel = v & 7
            else:
                self.r[self.sel] = v & (0x3F if self.sel < 6 else 0x0F)

    def bytes(self):
        return self.r + [self.sel, 0]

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
            t += [('w', d, ('b', 4 + i)), ('w', d | l0, ('n', 4 + i))]
        if mapper != 22:
            t += [('w', 0xF000, ('b', 12)), ('w', 0xF000 | l0, ('n', 12)), ('w', 0xF000 | l1, ('b', 13))]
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
            t += [('w', d, ('b', i)), ('w', d + 1, ('n', i))]
        for i in range(8):
            d = 0xA000 + 0x1000 * (i >> 1) + 2 * (i & 1)
            t += [('w', d, ('b', 3 + i)), ('w', d + 1, ('n', 3 + i))]
        t += [('w', 0xE000, ('b', 13)), ('w', 0xE001, ('n', 13)), ('w', 0xE002, ('b', 14)), ('w', 0xE003, ('n', 14)),
              ('w', 0xF000, ('k', 0)),
              ('w', 0xE000, ('b', 11)), ('w', 0xE001, ('n', 11)), ('w', 0xE002, ('b', 12)), ('w', 0xE003, ('n', 12)),
              ('w', 0xF001, ('b', 15)), ('w', 0xF002, ('n', 15))]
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
        return t + [('w', 0x8000, ('n', 12))]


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
    """16 y 153 (103.RBF). 0-7 CHR, 8 PRG, 9 espejo, 10 IRQ activa, 11-12 contador, 13-14 recarga, 15 SRAM del 153 (D5).
    Todo por $8000 (LZ93D50): el contador se escribe como recarga y $800A lo carga (exacto también en los FCG-1/2)."""
    numeros = (16, 153)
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


FAMILIAS = [UxROM, CNROM, AxROM, MMC1, MMC3,
            ColorDreams, GxROM, Nina03, HES, Jaleco87, Sachen148, Bandai152, Sunsoft1, Jaleco86, Jaleco140, Bandai70,
            Camerica, Quattro, BNROM, Namco108, Taito33,
            MMC2, VRC24, SS88006, FME7, Namco210, BandaiFCG, RAMBO1]

ADMITIDOS = {0: None}
for _f in FAMILIAS:
    for _n in _f.numeros:
        assert _n not in ADMITIDOS, _n
        ADMITIDOS[_n] = _f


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


def escrituras(mapper, b):
    """Las escrituras (dirección, dato) que hace la tabla con los bytes exportados `b` (lo que hará el residente)."""
    out, saltar = [], False
    for e in tabla(mapper):
        if saltar:
            saltar = False
            continue
        if e[0] == 'si':
            saltar = (b[e[1]] & e[2]) == 0
            continue
        _, d, (t, x) = e
        if t == 'b':
            out.append((d, b[x]))
        elif t == 'n':
            out.append((d, b[x] >> 4))
        elif t == 'k':
            out.append((d, x))
        else:
            out.append((d & 0xFF00, b[x] | (d & 0xFF)))
    return out


def codificar(mapper):
    """La tabla en bytes para el OS: especial, número de entradas y 3 bytes por entrada."""
    t = tabla(mapper)
    out = [especial(mapper), len(t)]
    for e in t:
        if e[0] == 'si':
            out += [0x00, e[2], e[1]]
            continue
        _, d, (k, x) = e
        assert d >= 0x5000
        if k == 'b':
            o = x
        elif k == 'n':
            o = 0x10 | x
        elif k == 'k':
            assert 0 <= x < 0x40
            o = 0x40 | x
        else:
            o = 0x80 | x
        assert (k in 'bno' and x < 16) or k == 'k'
        out += [d >> 8, d & 0xFF, o]
    return out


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


def lecturas_ppu(mapper, b):
    """Las lecturas de la PPU ($2006/$2007) con que el residente deja los latches del MMC2/MMC4 como estaban."""
    if especial(mapper) != ESP_MMC2:
        return []
    return [0x0FE8 if b[6] & 1 else 0x0FD8, 0x1FE8 if b[6] & 2 else 0x1FD8]


def comparables(mapper, b):
    """Los bytes exportados que se comparan (sin los contadores que cambian solos)."""
    f = ADMITIDOS.get(mapper)
    fuera = f.sin_comparar if f else ()
    return [x for i, x in enumerate(b) if i not in fuera]


def reponer(mapper, b):
    """Todas las escrituras del programa de salida al cargar: la tabla y luego lo especial."""
    return escrituras(mapper, b) + escrituras_especial(mapper, b)
