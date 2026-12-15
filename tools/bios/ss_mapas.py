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
`especial`: lo que el residente hace además, después de la tabla: 0 nada, 1 MMC1 (el serie), 2 MMC3 (R0-R7 y lo demás).
"""

ESP_NADA, ESP_MMC1, ESP_MMC3 = 0, 1, 2


def _rom(a):
    return a >= 0x8000


def _w6000(a):
    return 0x6000 <= a < 0x8000


class Mapa:
    """Un mapper: estado, escrituras de la CPU (dirección de 16 bits) y exportación (16 bytes; None = no se compara)."""
    numeros = ()
    especial = ESP_NADA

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
        return [x & 0xFF for x in self.r] + [None, self.ext, self.ext_chr]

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


FAMILIAS = [UxROM, CNROM, AxROM, MMC1, MMC3,
            ColorDreams, GxROM, Nina03, HES, Jaleco87, Sachen148, Bandai152, Sunsoft1, Jaleco86, Jaleco140, Bandai70,
            Camerica, Quattro, BNROM, Namco108, Taito33]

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


def reponer(mapper, b):
    """Todas las escrituras del programa de salida al cargar: la tabla y luego lo especial."""
    return escrituras(mapper, b) + escrituras_especial(mapper, b)
