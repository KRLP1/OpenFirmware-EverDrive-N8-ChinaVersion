"""maquina.py — Modelo del N8 clon en modo BIOS/OS para estudiar el arranque y probar un OS propio.

Componentes (todos propios, GPL-3.0-or-later; ver docs/bios-n8-clon.md):
- CPU 6502 (cpu6502.py), 2 KiB de RAM, PPU mínima (registros $2000/$2001/$2002/$2006/$2007, CHR por la ventana
  del modo OS, nametables y paleta), mando 1 en $4016.
- CPLD: $4400 número de registro, $4401 dato, $4402 modo, $4403 estado / byte de configuración del FPGA.
  reg 0 = dato SPI de la SD; reg 1 = USB (sin datos); reg 2 = control de la SD (bit 1 /CS, bit 2 ráfaga);
  reg 6 = nCONFIG; reg 9 bit 0 = BIOS desconectada ($8000-$FFFF = PRG-RAM). Los demás se guardan y se devuelven.
- FPGA en modo OS (como hdl/rtl/n8_os_iface.v): reg 128 ventana PRG en $4800, reg 129 banco de PRG-RAM en $6000,
  reg 130 CHR. Lo que llega por $4403 se guarda por configuración (cada pulso del reg 6). Mientras se configura
  (del pulso del reg 6 a $4402 = 3) no hay nada en $8000-$FFFF. Con el reg 131 distinto de $FF, modo juego: la
  PRG en $8000-$FFFF con la máscara del reg 132 (modelo NROM, para probar el lanzador del OS).
- SD en modo SPI (SDHC o SDSC) sobre una imagen de disco.
- Motor de los save states (como hdl/rtl/ss_motor.v v6, reg 144 bit 0): lee el mando en las lecturas del juego y engancha
  el NMI solo con una acción (el programa del gancho en la M4K, $4200-$43FF), aplazamiento si el juego está leyendo el
  mando, la acción con Abajo+Start / Arriba+Start (segunda lectura), modo SS
  (mapa de la CPU del OS en mitad del juego, regs 128-130), espías de la PPU (t, x, w, $2000, $2001) y de la APU, y el
  registro del mapper (el último byte escrito en $8000-$FFFF). Con el gancho activo el juego tiene además su PRG-RAM en
  $6000 (banco 0), la CHR en el banco 0 de la SRAM CHR, la OAM ($2003/$2004) y el búfer de lectura de $2007.

La BIOS NO va en el repositorio: se pasa como archivo (16 KiB, ventana $C000-$FFFF).
Todo lo que el programa hace con el hardware queda en `log` y en `accesos`.
"""
import collections
import ctypes
import hashlib
import os
import pathlib
import subprocess
import sys

from cpu6502 import CPU
import ss_mapas
sys.path.append(str(pathlib.Path(__file__).resolve().parents[2] / 'os/herramientas'))
import fuente as _fuente


class SD:
    """Tarjeta SD en modo SPI. sdhc=True: direcciones por bloque; False: por byte (SDSC)."""

    def __init__(self, imagen, sdhc=True, log=None):
        self.img = bytearray(imagen)
        self.sdhc = sdhc
        self.log = log if log is not None else []
        self.cmd = []
        self.salida = collections.deque()
        self.idle = True
        self.acmd = False
        self.app41 = 0
        self.modo = None          # None, 'leer_multi', 'escribir', 'escribir_multi'
        self.bloque = 0
        self.wbuf = None
        self.lecturas = []        # bloques leídos, en orden
        self.escrituras = []

    def _blk(self, arg):
        return arg if self.sdhc else arg // 512

    def _datos(self, b):
        d = bytes(self.img[b * 512:(b + 1) * 512]).ljust(512, b'\0')
        self.lecturas.append(b)
        return [0xFF, 0xFF, 0xFE] + list(d) + [0xAA, 0x55]   # espera, testigo, datos, CRC (no se comprueba)

    def byte(self, v, cs):
        """Un byte de SPI: recibe v y devuelve lo que saca la tarjeta. cs=False: tarjeta sin seleccionar."""
        if not cs:
            return 0xFF
        if self.modo in ('escribir', 'escribir_multi'):
            if self.wbuf is not None:
                self.wbuf.append(v)
                if len(self.wbuf) == 515:                      # testigo + 512 + CRC
                    b = self.bloque
                    self.img[b * 512:(b + 1) * 512] = bytes(self.wbuf[1:513])
                    self.escrituras.append(b)
                    self.log.append(('SD_ESCRIBE', b))
                    self.wbuf = None
                    self.bloque += 1
                    self.salida.extend([0x05, 0x00, 0x00, 0xFF])  # aceptado, ocupada, libre
                    if self.modo == 'escribir':
                        self.modo = None
                return 0xFF
            if v == 0xFE or (v == 0xFC and self.modo == 'escribir_multi'):
                self.wbuf = [v]
                return 0xFF
            if v == 0xFD and self.modo == 'escribir_multi':
                self.modo = None
                self.salida.extend([0xFF, 0x00, 0x00, 0xFF])
                return 0xFF
        r = self.salida.popleft() if self.salida else 0xFF
        if self.modo == 'leer_multi' and not self.salida and not self.cmd and v == 0xFF:
            self.salida.extend(self._datos(self.bloque))
            self.bloque += 1
        if self.cmd or (v & 0xC0) == 0x40:
            self.cmd.append(v)
            if len(self.cmd) == 6:
                self._orden()
                self.cmd = []
        return r

    def _orden(self):
        c = self.cmd[0] & 0x3F
        arg = (self.cmd[1] << 24) | (self.cmd[2] << 16) | (self.cmd[3] << 8) | self.cmd[4]
        self.log.append((('SD_ACMD' if self.acmd else 'SD_CMD') + str(c), arg))
        acmd, self.acmd = self.acmd, False
        r1 = 0x01 if self.idle else 0x00
        out = [0xFF]
        if c == 0:
            self.idle = True; self.modo = None; self.salida.clear(); out += [0x01]
        elif c == 8:
            out += [0x01, 0x00, 0x00, 0x01, self.cmd[4]]
        elif c == 55:
            self.acmd = True; out += [r1]
        elif (c == 41 and acmd) or c == 1:
            self.app41 += 1
            if self.app41 >= 3:
                self.idle = False
            out += [0x01 if self.idle else 0x00]
        elif c == 58:
            out += [r1, 0xC0 if self.sdhc else 0x80, 0xFF, 0x80, 0x00]
        elif c in (16, 59):
            out += [r1]
        elif c in (9, 10):
            out += [0x00, 0xFF, 0xFE, 0x40] + [0] * 15 + [0xAA, 0x55]
        elif c == 17:
            self.salida.clear(); out += [0x00] + self._datos(self._blk(arg))
        elif c == 18:
            self.salida.clear()
            self.bloque = self._blk(arg)
            out += [0x00] + self._datos(self.bloque)
            self.bloque += 1
            self.modo = 'leer_multi'
        elif c == 12:
            self.modo = None; self.salida.clear(); out += [0xFF, 0x00, 0xFF]
        elif c == 24:
            self.bloque = self._blk(arg); self.modo = 'escribir'; out += [0x00]
        elif c == 25:
            self.bloque = self._blk(arg); self.modo = 'escribir_multi'; out += [0x00]
        else:
            out += [0x04 | (1 if self.idle else 0)]                 # orden ilegal
        self.salida.extend(out)


# ---------------------------------------------------------------- el acelerador en C (cpu6502_rapida.c)
_IO_LEER = ctypes.CFUNCTYPE(ctypes.c_int32, ctypes.c_int32, ctypes.c_int32)
_IO_ESCRIBIR = ctypes.CFUNCTYPE(ctypes.c_int32, ctypes.c_int32, ctypes.c_int32, ctypes.c_int32)


class _Est(ctypes.Structure):
    _fields_ = [(k, ctypes.c_int32) for k in 'a x y s pc c z i d v n'.split()] + [
        ('ciclos', ctypes.c_int64), ('lee', ctypes.c_void_p * 8), ('esc', ctypes.c_void_p * 8),
        ('lim_vec', ctypes.c_int32), ('sram_esc', ctypes.c_int32), ('io_leer', _IO_LEER), ('io_escribir', _IO_ESCRIBIR)]


def _cargar_rapida():
    """Compila cpu6502_rapida.c (una vez por versión, en __pycache__) y lo carga; None si no hay compilador o con N8_CPU_PY=1."""
    if os.environ.get('N8_CPU_PY') == '1':
        return None
    try:
        aqui = pathlib.Path(__file__).resolve().parent
        fuente = (aqui / 'cpu6502_rapida.c').read_bytes()
        lib = aqui / '__pycache__' / f'cpu6502_rapida-{hashlib.sha256(fuente).hexdigest()[:16]}.so'
        if not lib.exists():
            lib.parent.mkdir(exist_ok=True)
            tmp = lib.with_suffix(f'.{os.getpid()}.tmp')
            subprocess.run(['cc', '-O2', '-shared', '-fPIC', '-o', str(tmp), str(aqui / 'cpu6502_rapida.c')], check=True,
                           capture_output=True)
            os.replace(tmp, lib)               # (atómico: las pruebas corren en paralelo)
        f = ctypes.CDLL(str(lib)).correr
        f.argtypes, f.restype = [ctypes.POINTER(_Est), ctypes.c_int64], ctypes.c_int64
        return f
    except (OSError, subprocess.CalledProcessError) as e:
        print(f'maquina.py: sin el acelerador en C ({e}): más lento, mismo resultado', file=sys.stderr)
        return None


_RAPIDA = _cargar_rapida()


def solo_es(f):
    """Marca una condición de parada de `correr` que solo depende de los registros de E/S (PPU, CPLD, FPGA, motor) y de en qué
    zona está el PC ($0000, $8000, $C000 o $FC00 en adelante): se evalúa cuando eso puede cambiar, no en cada instrucción."""
    f.solo_es = True
    return f


def _letras():
    """(código, sus 8 bytes) -> letra, de las letras propias de las fuentes polaca y rusa."""
    r = {}
    for f in ('pl', 'ru'):
        g = _fuente.glifos(f)
        r.update({(c, g[(c - 0x20) * 8:(c - 0x20) * 8 + 8]): l for l, c in _fuente.PROPIAS[f].items()})
    return r


class Maquina:
    ROJO = False                         # pantalla(): marcar con ▶ la fila en rojo (registro 142 de la FPGA) del OS propio
    # RBF con la ventana de las EEPROM del Bandai (hdl/rtl/mapper_bandaifcg.v): una función que recibe los bytes de la
    # configuración y dice si ese RBF la lleva. Sin ella, ningún RBF la tiene.
    RBF_EEPROM = None
    # N8 de NES: el dato de las escrituras de $4000-$41FF no llega a la FPGA (el espía de la APU no ve nada)
    NES_APU_CIEGA = False
    # La FPGA ve el dato del mando en las lecturas de $4016 del juego. None = como el hardware con el motor v4: en la
    # Famicom siempre; en la NES solo con el bit 3 del reg 9 del CPLD y el reg 144 = 3 (el motor pide el modo 00 en esas
    # lecturas: medido el 21-12-2026). False simula una consola en la que no llega nunca.
    FPGA_VE_MANDO = None
    def __init__(self, bios, sd, prgram=None):
        if len(bios) != 0x4000:
            raise ValueError('la BIOS debe medir 16 KiB (ventana $C000-$FFFF)')
        self.bios = bytes(bios)
        self.sd = sd
        self.log = sd.log
        self.ram = bytearray(0x800)
        self.prgram = bytearray(prgram if prgram else bytes(0x20000))
        self.prgrom = bytearray(0x80000)
        self.chr = bytearray(0x80000)
        self.nt = bytearray(0x1000)    # la CIRAM, 2 KiB; con 4 pantallas (30 y 77), los 4 KiB de la SRAM CHR
        self.pal = bytearray(0x20)
        self.cpld = collections.defaultdict(int)
        self.sel = 0
        self.m4402 = None
        self.fpga = {128: 0, 129: 0, 130: 0, 142: 0xFF, 143: 0xFF}   # 142 (fila roja del fondo) y 143 (línea de información): $FF = apagado
        self.mapper = 0xFF             # reg 131: $FF = modo OS; otro valor = juego (modelo NROM: solo PRG)
        self.configurando = False      # entre el pulso de nCONFIG y el final de la carga: el FPGA no mapea nada
        self.pc_en_config = set()      # instrucciones ejecutadas en $8000-$FFFF mientras se configuraba
        self.fpga_cfgs = []            # bytes recibidos por $4403 en cada configuración (pulso 0->1 del reg 6)
        self.eeprom = None             # memoria de las EEPROM (384 bytes: 256 + 128 del Datach) si el RBF la lleva
        self.eep_prot = bytearray(16)  # su protocolo a medias, tal como lo da la ventana en el modo SS
        self.ultimo_spi = 0xFF
        self.ppu_ctrl = self.ppu_mask = self.ppu_addr = self.ppu_latch = self.vbl = 0
        self.n_nmi = 0                # NMI dadas (correr con nmi_cada)
        self.latches = []             # cada LATCH del mando ($4016 bit 0 = 1): (NMI, pantalla encendida)
        self.escrituras_prgram = collections.Counter()   # por banco de 8 KiB
        self.pad = 0                   # botones del mando 1: bit 7 = A ... bit 0 = Derecha (orden de lectura)
        self.pad_sr = 0
        self.cpu = CPU(self.rd, self.wr)
        self._est, self._est_clave, self._est_bufs = _Est(), None, None
        self._est_error = None
        self._est_io = (_IO_LEER(self._io_leer_c), _IO_ESCRIBIR(self._io_escribir_c), _IO_LEER(), _IO_ESCRIBIR())
        self.accesos = []              # (pc, 'R'/'W', puerto 0-3, registro seleccionado, valor)
        self.max_accesos = 200000
        self.oam = bytearray(256)
        self.oam_dir = 0
        self.ppu_buf = 0
        self.ss_reiniciar()
        self.ss_combos = [0x14, 0x18, 0x28]   # $43F9-$43FB: guardar, cargar, menú (de fábrica al configurar la FPGA)
        self.al_os = 0                 # veces que el modo SS pidió volver al menú del OS (para las pruebas)
        self.m4k = bytearray(512)

    # ---------------------------------------------------------------- save states (ss_motor.v)
    def ss_reiniciar(self):
        self.ss_est = 0                # 0 reposo, 1 vector leído, 2 en el programa del gancho
        self.ss_os = False
        self.ss_strobe = self.ss_pend = False
        self.ss_n16 = self.ss_n17 = 0
        self.ss_sh_juego = 0           # el byte con las lecturas del mando del juego (v5)
        self.oam_pag = None            # fase 3: la página de la última DMA de la OAM ($4014)
        self.ult_strobe = 0
        self.ss_pad_ant = self.ss_accion = 0
        self.ss_igual = False
        self.ss_r2000 = self.ss_r2001 = self.ss_t = self.ss_x = 0
        self.ss_w = False
        self.map_ultimo = 0            # el registro del mapper (0, 2, 3 y 7: el último byte escrito en $8000-$FFFF)
        self.ss_nmi = False            # la salida del residente ya encendió el NMI
        self.ss_nmi_salta = False      # y el que toque ahora por la cuenta es demasiado pronto
        self.chr_perdidas = 0          # escrituras en la CHR-ROM en el modo SS sin el bit 3 de $43F7: la FPGA no las hace
        self.ss_ctl = 0                # $43F7 (fase 2): bit 0 = vista de la fuente (CHR del banco 127), bit 3 = CHR prestada (v7), bit 7 = al menú del OS
        self.mapper_reiniciar()
        self.ganchos = 0               # NMI con gancho (para las pruebas)
        self.entradas = 0              # entradas en el modo SS (para las pruebas)

    def mapper_reiniciar(self):
        # el modelo del mapper del juego (tools/bios/ss_mapas.py: el mismo que comprueba el banco hdl/sim/tb_ss_mapas.v)
        cfg = (self.fpga.get(133, 0) & 0x80) | (self.fpga.get(134, 0) & 0x7F)
        # (reg 141: bits 3-0 = los 11-8 del mapper, NES 2.0; self.mapper es solo el byte bajo)
        n = (self.fpga.get(141, 0) & 15) << 8 | self.mapper
        self.mapa = ss_mapas.modelo(n, cfg, self.fpga.get(141, 0) >> 4) if self.mapper != 0xFF else None
        self.ult_strobe = 0
        self.map_escrituras = []       # las escrituras del juego que ve el mapper (dirección, dato)

    # compatibilidad con las pruebas de las fases 1 y 2: los registros del MMC1 y del MMC3 (listas del modelo)
    @property
    def mmc1(self):
        return self.mapa.r

    @property
    def mmc3(self):
        return self.mapa.r

    def mapper_escribir(self, a, v):
        self.map_ultimo = v
        self.map_escrituras.append((a, v))
        if self.mapa is not None:
            r = self.mapa.espia(a, v)                        # el espía copia en la M4K ($4200 + lo)
            if r is not None and self.ss_on() and self.ss_juego():
                self.m4k[r[0]] = r[1]
            self.mapa.repon = self.ss_est == 2 and not self.ss_os   # el programa de la M4K (la señal repon del motor)
            self.mapa.escribir(a, v)

    def mapper_exportar(self):
        if self.mapa is None:
            return [0] * 16
        return [0 if x is None else x for x in self.mapa.exportar()]

    def ss_on(self):
        return self.mapper != 0xFF and bool(self.fpga.get(144, 0) & 1)

    def ss_juego(self):
        return self.mapper != 0xFF and not self.ss_os and self.ss_est == 0

    def ss_armado(self):
        return (self.ss_on() and not self.ss_os and not self.ss_pend
                and self.ss_n16 in (0, 8) and self.ss_n17 in (0, 8)
                and self.ss_accion != 0)                    # v5: solo con una acción

    def ve_mando(self):
        if self.FPGA_VE_MANDO is not None:
            return self.FPGA_VE_MANDO
        return not self.NES_APU_CIEGA or (bool(self.cpld[9] & 8) and bool(self.fpga.get(144, 0) & 1))

    def _accion_de(self, p):
        ac = 0
        if p == self.ss_pad_ant and not self.ss_igual:
            ac = (1 if p == self.ss_combos[0] else 2 if p == self.ss_combos[1] else 3 if p == self.ss_combos[2] else 0)
        self.ss_igual = p == self.ss_pad_ant
        self.ss_pad_ant = p
        return ac

    def ss_leer(self, a):
        i = a & 0x1FF
        if i == 0x1F8:
            return self.ss_accion
        if i == 0x1FC:
            return self.oam_pag or 0
        if i == 0x1FD:
            return 0x80 if self.oam_pag is not None else 0
        if 0x1D8 <= i < 0x1E0:
            return self.mapper_exportar()[8 + (i & 7)]
        if 0x1E0 <= i < 0x1F0:
            r = i & 0xF
            if r >= 8:
                return self.mapper_exportar()[r & 7]
            return [self.ss_t & 0xFF, self.ss_t >> 8, (0x80 if self.ss_w else 0) | self.ss_x, self.ss_r2000, self.ss_r2001,
                    0x60 | (self.fpga.get(144, 0) & 1) << 4 | int(self.ss_armado()) << 3 | self.ss_est << 1 | int(self.ss_os),
                    0x07, 0xA5][r]
        return self.m4k[i]

    def ss_escribir(self, a, v):
        i = a & 0x1FF
        self.m4k[i] = v
        if 0x1F9 <= i <= 0x1FB:
            self.ss_combos[i - 0x1F9] = v
        if self.ss_os and i == 0x1F7:
            self.ss_ctl = v
            if v & 0x80:                                     # al menú del OS: el modo OS (como el RESET largo)
                self.al_os += 1
                self.mapper = 0xFF
                self.fpga[142] = 0xFF
                self.fpga[143] = 0xFF
                self.fpga.pop(144, None)
                self.ss_reiniciar()
                return
        if self.ss_est == 2 or self.ss_os:
            if i == 0x1F5:
                self.ss_os = True
                self.entradas += 1
            elif i == 0x1F6:
                self.ss_os = False
                self.ss_ctl = 0
                self.ss_accion = 0

    # ---------------------------------------------------------------- mapa de memoria
    def ventana_eeprom(self):
        return (self.eeprom is not None and not self.configurando
                and (self.mapper == 0xFF or self.ss_os and self.mapper in (16, 157, 159)))

    def bios_off(self):
        return self.cpld[9] & 1

    def rd(self, a):
        if self.ss_est == 1 and a != 0xFFFB:
            self.ss_est = 0                                  # no era el NMI
        if a < 0x2000:
            return self.ram[a & 0x7FF]
        if a < 0x4000:
            r = a & 7
            if r == 2:                                       # VBlank alterno: los bucles de espera avanzan
                self.vbl ^= 1
                self.ppu_latch = 0
                if self.ss_juego():
                    self.ss_w = False
                return 0x80 if self.vbl else 0x00
            if r == 4:
                return self.oam[self.oam_dir]
            if r == 7:
                v = self._ppu_rd(self.ppu_addr)
                if self.ss_on() and self.ppu_addr < 0x3F00:  # el búfer de lectura (la paleta va sin él)
                    v, self.ppu_buf = self.ppu_buf, v
                self._ppu_inc()
                return v
            return 0
        if a == 0x4016:
            v = (self.pad_sr >> 7) & 1
            self.pad_sr = (self.pad_sr << 1) & 0xFF
            if self.ss_juego() and self.ss_n16 != 8:
                self.ss_n16 += 1
                if self.ss_n16 == 8:
                    self.ss_pend = False
                if self.ve_mando():                          # la FPGA ve el dato del mando en esta lectura
                    self.ss_sh_juego = ((self.ss_sh_juego << 1) | v) & 0xFF
                    if self.ss_n16 == 8 and self.ss_on():    # la acción con las lecturas del juego
                        ac = self._accion_de(self.ss_sh_juego)
                        if self.ss_accion == 0:
                            self.ss_accion = ac
            return 0x40 | v
        if a == 0x4017:
            if self.ss_juego() and self.ss_n17 != 8:
                self.ss_n17 += 1
                if self.ss_n17 == 8:
                    self.ss_pend = False
            return 0x40
        if 0x4200 <= a < 0x4400:
            if self.mapper == 0xFF or self.ss_os or self.ss_est == 2:
                return self.ss_leer(a)
            return a >> 8
        if a < 0x4020:
            return 0x40
        if a < 0x6000 and self.mapa is not None and not self.ss_os and not 0x4400 <= a < 0x4600:
            self.mapa.gancho = self.ss_est != 0
            v = self.mapa.leer(a)                            # lo que conduce el chip (N163: la RAM interna; MMC5: la ExRAM)
            if v is not None:
                self.map_escrituras.append((a, None))
                return v
        if 0x4400 <= a <= 0x45FF:
            v = self._io_rd(a)
            if len(self.accesos) < self.max_accesos:
                self.accesos.append((self.cpu.pc, 'R', a & 3, self.sel, v))
            return v
        if 0x4800 <= a < 0x5000:
            return self.prgrom[((self.fpga[128] << 11) | (a & 0x7FF)) & 0x7FFFF]
        if 0x5400 <= a < 0x5600:                             # ventana de las EEPROM (modo OS o modo SS, con su RBF)
            if not self.ventana_eeprom():
                return a >> 8                                # bus abierto
            if self.mapper != 0xFF and a & 0x1F0 == 0x1C0:   # modo SS: el protocolo de las dos ($55C0 y $55C8, 5 bytes)
                return self.eep_prot[a & 15]
            return self.eeprom[a - 0x5400] if a < 0x5580 else 0xA5
        if 0x6000 <= a < 0x8000:
            if self.ss_on() and not self.ss_os:              # juego con save states: su PRG-RAM (banco 0)
                return self.prgram[a & 0x1FFF]
            return self.prgram[((self.fpga[129] & 0x0F) << 13) | (a & 0x1FFF)]
        if a >= 0x8000:
            if self.configurando and a == self.cpu.pc:
                self.pc_en_config.add(a)
            if not self.bios_off():
                return self.bios[a & 0x3FFF]
            if self.configurando:
                return 0xFF                                  # FPGA sin configurar: nadie contesta
            if self.mapper != 0xFF and not self.ss_os and a in (0xFFFA, 0xFFFB):   # el gancho del NMI
                if a == 0xFFFA and self.ss_est == 0 and self.ss_armado():
                    self.ss_est = 1
                    return 0x00
                if (a == 0xFFFA and self.ss_est == 0 and self.ss_on() and self.ss_pend and self.ss_n16 == 0
                        and self.ss_n17 == 0):
                    self.ss_pend = False                     # un strobe sin lecturas: este NMI sin gancho
                if a == 0xFFFB and self.ss_est == 1:
                    self.ss_est = 2
                    self.ganchos += 1
                    return 0x42
                if a == 0xFFFB and self.ss_est == 2:
                    self.ss_est = 0                          # el jmp ($FFFA) del final
            if self.mapper != 0xFF and not self.ss_os:      # juego: PRG con la máscara del reg 132
                return self.prgrom[(a & 0x7FFF) & (((self.fpga.get(132, 0) & 0x1F) + 1 << 14) - 1)]
            return self.prgram[0x18000 | (a & 0x7FFF)]
        return 0xFF

    def wr(self, a, v):
        if self.ss_est == 1:
            self.ss_est = 0
        if a < 0x2000:
            self.ram[a & 0x7FF] = v
            return
        if a < 0x4000:
            r = a & 7
            if self.ss_juego():                              # los espías de la PPU (t, x, w como la PPU)
                if r == 0:
                    self.ss_r2000 = v
                    self.ss_t = (self.ss_t & ~0x0C00) | ((v & 3) << 10)
                elif r == 1:
                    self.ss_r2001 = v
                elif r == 5:
                    if not self.ss_w:
                        self.ss_t = (self.ss_t & ~0x1F) | (v >> 3)
                        self.ss_x = v & 7
                    else:
                        self.ss_t = (self.ss_t & ~0x73E0) | ((v >> 3) << 5) | ((v & 7) << 12)
                    self.ss_w = not self.ss_w
                elif r == 6:
                    if not self.ss_w:
                        self.ss_t = (self.ss_t & 0xFF) | ((v & 0x3F) << 8)
                    else:
                        self.ss_t = (self.ss_t & 0x7F00) | v
                    self.ss_w = not self.ss_w
            if r == 0:
                self.ppu_ctrl = v
                self.ss_nmi = self.ss_os and v & 0x80 != 0   # (en la salida; ver correr)
                self.ss_nmi_salta = self.ss_nmi
            elif r == 1:
                self.ppu_mask = v
            elif r == 3:
                self.oam_dir = v
            elif r == 4:
                self.oam[self.oam_dir] = v
                self.oam_dir = (self.oam_dir + 1) & 0xFF
            elif r == 5:
                self.ppu_latch ^= 1                          # $2005 y $2006 comparten el conmutador w (como la PPU)
            elif r == 6:
                if self.ppu_latch == 0:
                    self.ppu_addr = (self.ppu_addr & 0xFF) | ((v & 0x3F) << 8)
                else:
                    self.ppu_addr = (self.ppu_addr & 0xFF00) | v
                    self._ppu_bus()
                self.ppu_latch ^= 1
            elif r == 7:
                if self.ss_juego() and self.ss_on() and 0x3F00 <= self.ppu_addr < 0x4000:   # la copia de la paleta
                    i = self.ppu_addr & 0x1F
                    if i & 0x13 == 0x10:
                        i &= 0x0F
                    self.m4k[0xE0 + i] = v
                self._ppu_wr(self.ppu_addr, v)
                self._ppu_inc()
            return
        if (0x4020 <= a < 0x8000 and self.mapper != 0xFF and not self.ss_os and not self.configurando
                and not (0x4200 <= a < 0x4400 and self.ss_est != 0 and self.mapper != 254)   # en el gancho, la M4K (n8_top.v)
                and not (a < 0x4200 and self.NES_APU_CIEGA)):                    # NES: el dato de $4000-$41FF no llega
            self.mapper_escribir(a, v)                       # registros del mapper en $4020-$7FFF (fase 3)
        if a < 0x4018 and (self.ss_juego() or self.mapper == 0xFF) and not self.NES_APU_CIEGA:
            self.m4k[0x1C0 + (a & 0x1F)] = v                # el espía de la APU
        if a == 0x4014 and self.ss_juego() and self.ss_on():
            self.oam_pag = v                                 # (la FPGA la saca de las lecturas de la DMA)
            for k in range(256):
                self.oam[(self.oam_dir + k) & 0xFF] = self.ram[(v << 8 | k) & 0x7FF] if v < 0x20 else 0
        if a == 0x4016 and self.ss_juego():
            self.ss_pend = True                              # (sin mirar el dato: en el N8 de NES no llega)
            self.ss_n16 = self.ss_n17 = 0
        if 0x4200 <= a < 0x4400:
            if self.mapper == 0xFF or self.ss_os or (self.ss_est == 2 and a >= 0x4300):   # (v6: el gancho, solo $43xx)
                self.ss_escribir(a, v)
            return
        if a == 0x4016:
            if v & 1:
                self.pad_sr = self.pad
                self.latches.append((self.n_nmi, bool(self.ppu_mask & 0x08)))   # (NMI, pantalla encendida)
            return
        if 0x4400 <= a <= 0x45FF:
            if len(self.accesos) < self.max_accesos:
                self.accesos.append((self.cpu.pc, 'W', a & 3, self.sel, v))
            self._io_wr(a, v)
            return
        if 0x4800 <= a < 0x5000:
            self.prgrom[((self.fpga[128] << 11) | (a & 0x7FF)) & 0x7FFFF] = v
            return
        if 0x5400 <= a < 0x5580:
            if self.ventana_eeprom():
                self.eeprom[a - 0x5400] = v
            return
        if 0x55C0 <= a < 0x55D0:
            if self.ventana_eeprom() and self.mapper != 0xFF and a & 7 < 5:
                self.eep_prot[a & 15] = v & (0x1F if a & 7 == 1 else 0xFF)
            return
        if 0x6000 <= a < 0x8000:
            b = self.fpga[129] & 0x0F
            if self.ss_on() and not self.ss_os:              # juego con save states: su PRG-RAM (banco 0)
                b = 0
            self.prgram[(b << 13) | (a & 0x1FFF)] = v
            self.escrituras_prgram[b] += 1
            return
        if a >= 0x8000:
            if self.mapper != 0xFF and not self.ss_os and not self.configurando:
                self.mapper_escribir(a, v)                   # el registro del mapper (en el modo SS no ve nada)
            if self.bios_off() and (self.configurando or (self.mapper != 0xFF and not self.ss_os)):
                pass                                         # sin FPGA o en un juego: no es la RAM del OS
            elif self.bios_off():
                self.prgram[0x18000 | (a & 0x7FFF)] = v
            else:
                self.log.append(('ESCRITURA_EN_FLASH', self.cpu.pc, a, v))   # nunca debería pasar

    # ---------------------------------------------------------------- PPU
    def _ppu_inc(self):
        self.ppu_addr = (self.ppu_addr + (32 if self.ppu_ctrl & 4 else 1)) & 0x3FFF
        self._ppu_bus()

    def _ppu_bus(self):
        if self.mapper == 96:                                # (con la pantalla apagada, v sale por el bus de la PPU)
            self.mapa.ppu_bus(self.ppu_addr)

    def _chr_dir(self, a):
        if self.ss_on():
            if self.ss_os and self.ss_ctl & 1:
                return 0x7F000 | (a & 0xFFF)                 # modo SS, vista de la fuente: el banco 127
            # el juego: la CHR-RAM (en el TQROM, la suya, aparte de la CHR-ROM) o la CHR del banco 0
            return (0x40000 if self.mapper == 176 else 0x7C000 if self.mapper in (119, 77, 74, 165, 191, 192, 194, 195, 199) else (self.ss_ctl >> 1 & 3) << 13 if self.mapper in (30, 28, 96, 13) and self.ss_os else 0) | (a & 0x1FFF)
        b = self.fpga[130] & 0x7F
        if not (a & 0x1000):
            b = (b - 1) & 0x7F
        return (b << 12) | (a & 0xFFF)

    def _nt_dir(self, a):
        c = self.fpga.get(134, 0)
        cuatro = self.ss_on() and c & 8 and (self.mapper == 77 or self.mapper == 30 and c & 1)
        return a & (0xFFF if cuatro else 0x7FF)

    def _ppu_wr(self, a, v):
        if a < 0x2000:
            if self.ss_os and (self.ss_ctl & 1 or not (self.ss_ctl & 8 or self.fpga.get(133, 0) & 0x80 or
                                                       self.mapper in (119, 77, 74, 165, 191, 192, 194, 195, 199, 51, 176))):
                self.chr_perdidas += 1
                return
            self.chr[self._chr_dir(a)] = v
        elif a < 0x3F00:
            self.nt[self._nt_dir(a)] = v
        else:
            self.pal[a & 0x1F] = v

    def _ppu_rd(self, a):
        if a < 0x2000:
            if self.mapa is not None and not (self.mapper == 165 and self.ss_os):
                self.mapa.ppu_leer(a)                    # los latches del MMC2/MMC4 (también en el modo SS; el del 165 no: `pausa`)
            return self.chr[self._chr_dir(a)]
        if a < 0x3F00:
            return self.nt[self._nt_dir(a)]
        return self.pal[a & 0x1F]

    # La fuente del OS propio (os/herramientas/fuente.py): ASCII en $20-$7E y Windows-1252 en $80-$FF, con ▶ ◀ █ en tres huecos
    # de CP-1252 ($81, $8D, $8F); $A0 es un espacio. Los demás códigos ($00-$1F, $7F) no tienen carácter. El polaco y el ruso llevan
    # otra mitad alta: el carácter se saca del dibujo que hay de verdad en la CHR (LETRAS), que tiene que ser el de una de las tres.
    EXTRA = {c: bytes([c]).decode('cp1252') for c in range(0x80, 0x100) if c not in (0x81, 0x8D, 0x8F, 0x90, 0x9D, 0xA0)}
    EXTRA.update({0x81: '\u25b6', 0x8D: '\u25c0', 0x8F: '\u2588'})
    LETRAS = _letras()

    def caracter(self, c):
        if 32 <= c < 127:
            return chr(c)
        if c < 0x80:
            return ' '
        z = self._chr_dir(c * 16)
        return self.LETRAS.get((c, bytes(self.chr[z:z + 8])), self.EXTRA.get(c, ' '))

    def pantalla(self):
        """Nametable 0 como texto (la BIOS y el v13 usan tiles con código ASCII; el OS propio, además, $80-$FF). Con ROJO,
        las filas en rojo (registro 142 de la FPGA: la elegida del menú) llevan un ▶ entre el número de fila y el texto."""
        rojas = self.rojas() if self.ROJO else set()
        filas = []
        for f in range(30):
            t = bytes(self.nt[f * 32:(f + 1) * 32])
            s = ''.join(self.caracter(c) for c in t).rstrip()
            if s.strip():
                filas.append(f'{f:2d}{"▶" if f in rojas else " "}{s}')     # ▶ delante de la fila en rojo (la elegida)
        return '\n'.join(filas)

    def rojas(self):
        """Filas de la nametable 0 que la FPGA sirve en rojo (registro 142, solo modo OS): bits 4-0 = la fila, bit 6 = también
        la siguiente, bit 7 = ninguna."""
        r = self.fpga.get(142, 0xFF)
        if r & 0x80:
            return set()
        f = r & 0x1F
        return {f, f + 1} if r & 0x40 else {f}

    # ---------------------------------------------------------------- CPLD / FPGA
    def _cs(self):
        return not (self.cpld[2] & 2)

    def _spi(self, v):
        self.ultimo_spi = self.sd.byte(v, self._cs())
        return self.ultimo_spi

    def _io_rd(self, a):
        p = a & 3
        if p == 1:
            if self.sel == 0:
                if self.cpld[2] & 4:                 # ráfaga: cada lectura saca un byte nuevo
                    return self._spi(0xFF)
                return self.ultimo_spi
            if self.sel == 1:
                return 0x00                          # USB: nada que leer
            if self.sel < 128:
                return self.cpld[self.sel]
            return 0xFF                              # el FPGA no conduce: bus abierto
        if p == 3:
            return 0x01                              # SPI libre; USB sin datos y sin sitio
        return 0xFF

    def _io_wr(self, a, v):
        p = a & 3
        if p == 0:
            self.sel = v
        elif p == 1:
            if self.sel == 0:
                self._spi(v)
            elif self.sel == 1:
                self.log.append(('USB_TX', v))
            elif self.sel < 128:
                ant = self.cpld[self.sel]
                self.cpld[self.sel] = v
                if self.sel == 6 and ant == 0 and v == 1:
                    self.fpga_cfgs.append(bytearray())
                    self.configurando = True
                self.log.append(('CPLD', self.sel, ant, v, self.cpu.pc))
            elif self.mapper != 0xFF and self.ss_os and self.sel in (128, 129, 130):
                self.fpga[self.sel] = v                      # modo SS de los save states: las ventanas
            elif self.mapper != 0xFF:
                self.log.append(('FPGA_EN_JUEGO', self.sel, v, self.cpu.pc))   # en un juego, el dato no se acepta
            else:
                self.fpga[self.sel] = v
                self.log.append(('FPGA', self.sel, v, self.cpu.pc))
                if self.sel == 149:              # los save states; en los RBF sin paradas, también con el 144 (n8_os_iface.v)
                    self.fpga[144] = v
                if self.sel == 131:
                    self.mapper = v
                    self.mapper_reiniciar()
        elif p == 2:
            if v != self.m4402:
                self.log.append(('4402', v, self.cpu.pc))
            if self.configurando and self.m4402 == 5 and v == 3:    # fin de la carga: RBF nuevo, en modo OS
                self.configurando = False
                self.fpga = {128: 0, 129: 0, 130: 0, 142: 0xFF, 143: 0xFF}
                self.mapper = 0xFF
                self.m4k = bytearray(512)
                self.ss_reiniciar()
                self.ss_combos = [0x14, 0x18, 0x28]
                self.eeprom = bytearray(0x180) if self.RBF_EEPROM and self.RBF_EEPROM(self.fpga_cfgs[-1]) else None
                self.log.append(('FPGA_CONFIG', len(self.fpga_cfgs[-1]), self.cpu.pc))
            self.m4402 = v
        else:
            if self.fpga_cfgs:
                self.fpga_cfgs[-1].append(v)

    # ---------------------------------------------------------------- ejecución
    def lote_ok(self):
        """Una clase derivada con su rd y su wr: ¿el mapa de memoria de ahora es el de siempre (el de _lote)?"""
        return False

    def correr(self, max_pasos, parar=None, nmi_cada=None):
        """Ejecuta hasta max_pasos instrucciones. nmi_cada: NMI cada N instrucciones si $2000 bit 7 está a 1."""
        cpu = self.cpu
        por_lotes = _RAPIDA is not None and (parar is None or getattr(parar, 'solo_es', False)) and type(cpu) is CPU
        rapida = (por_lotes and type(self).rd is Maquina.rd and type(self).wr is Maquina.wr and type(cpu) is CPU
                  and not {'rd', 'wr'} & self.__dict__.keys() and not {'paso', 'nmi'} & cpu.__dict__.keys()
                  and cpu.rd == self.rd and cpu.wr == self.wr)          # una prueba que vigila los accesos: todo en Python
        n = 0
        while n < max_pasos:
            k = 0
            if (rapida or por_lotes and self.lote_ok()) and (n or parar is None):                         # (la condición se mira al menos tras la primera)
                k = max_pasos - n
                if nmi_cada:
                    k = min(k, nmi_cada - n % nmi_cada)
                k = self._lote(k)
            if k == 0:
                k = 1
                if not cpu.paso():
                    self.log.append(('ILEGAL', cpu.ilegal))
                    return 'ilegal'
            n += k
            if parar is not None and parar(self):
                return 'parada'
            # (el residente de los save states acaba encendiendo el NMI justo tras ver el VBlank y esperándolo en el modo SS: llega un
            # fotograma después, no antes de que esté esperando; y el siguiente, otro después, no en el programa de salida. Aquí
            # podían caer en medio según la cuenta de instrucciones)
            if self.ss_nmi_salta and nmi_cada and n % nmi_cada == 0:
                self.ss_nmi_salta = False
            elif nmi_cada and n % nmi_cada == 0 and (self.ppu_ctrl & 0x80) and not (self.ss_nmi and self.ss_est == 2 and not self.ss_os):
                self.n_nmi += 1
                self.vbl = 0                  # (en el NMI la bandera está a 1 hasta que se lea: la primera lectura de $2002 da $80)
                cpu.nmi()
        return 'limite'

    def _io_leer_c(self, a, pc):
        try:
            self.cpu.pc = pc
            return self.rd(a)
        except BaseException as e:             # (ctypes se la tragaría): correr la lanza al salir del lote
            self._est_error = e
            return -1

    def _io_escribir_c(self, a, v, pc):
        try:
            self.cpu.pc = pc
            self.wr(a, v)
            return 0 if a & 3 in (0, 3) or (a & 3 == 1 and self.sel == 0) else 1     # elegir registro, SPI, datos del RBF
        except BaseException as e:
            self._est_error = e
            return 1

    def _lote(self, maximo):
        """Corre en C hasta `maximo` instrucciones sin efectos de E/S con el mapa de memoria de ahora (el de rd y wr)."""
        if self.ss_est == 1:
            return 0
        cpu = self.cpu
        f = self.fpga
        clave = (self.cpld[9] & 1, self.configurando, self.mapper, self.ss_os, f.get(144, 0) & 1, f[129] & 0x0F, f.get(132, 0) & 0x1F)
        bufs = (self.ram, self.prgram, self.prgrom)
        e = self._est
        if clave != self._est_clave or any(x is not y for x, y in zip(bufs, self._est_bufs)):
            bios_off, conf, mapper, ss_os, gancho, banco, prg = clave
            if self._est_bufs is None or any(x is not y for x, y in zip(bufs, self._est_bufs)):
                self._est_dir = [ctypes.addressof(ctypes.c_char.from_buffer(b)) for b in bufs]
                self._est_vivos = [ctypes.c_char.from_buffer(b) for b in bufs] + [ctypes.create_string_buffer(self.bios, 0x4000)]
                self._est_dir.append(ctypes.addressof(self._est_vivos[3]))
                self._est_bufs = bufs
            ram, prgram, prgrom, bios = self._est_dir
            juego = mapper != 0xFF
            e.lee[0] = e.esc[0] = ram
            for i in (1, 2, 3):
                e.lee[i] = e.esc[i] = None
            sram = prgram + ((0 if juego and gancho and not ss_os else banco) << 13)
            e.lee[3] = sram
            e.esc[3] = None if juego and not ss_os and not conf else sram     # (el mapper del juego ve la escritura)
            for i in range(4):
                lee = esc = None
                if not bios_off:
                    lee = bios + ((i << 13) & 0x3FFF)
                elif conf:
                    pass
                elif juego and not ss_os:
                    lee = prgrom + (((i << 13) & (((prg + 1) << 14) - 1)))
                else:
                    lee = esc = prgram + 0x18000 + (i << 13)
                e.lee[4 + i], e.esc[4 + i] = lee, esc
            e.lim_vec = 1 if juego else 0
            # en el juego, el mapper ve también esas escrituras: por el camino lento
            e.io_leer, e.io_escribir = self._est_io[2:] if juego and not ss_os else self._est_io[:2]
            self._est_clave = clave
        e.a, e.x, e.y, e.s, e.pc = cpu.a, cpu.x, cpu.y, cpu.s, cpu.pc
        e.c, e.z, e.i, e.d, e.v, e.n = cpu.c, cpu.z, cpu.i, cpu.d, cpu.v, cpu.n
        k = _RAPIDA(e, maximo)
        if self._est_error is not None:
            error, self._est_error = self._est_error, None
            raise error
        cpu.pc = e.pc
        if k:
            cpu.a, cpu.x, cpu.y, cpu.s, cpu.pc = e.a, e.x, e.y, e.s, e.pc
            cpu.c, cpu.z, cpu.i, cpu.d, cpu.v, cpu.n = e.c, e.z, e.i, e.d, e.v, e.n
            cpu.ciclos += 3 * k
            if e.sram_esc:
                self.escrituras_prgram[clave[5]] += e.sram_esc
                e.sram_esc = 0
        return k

    def reset_consola(self):
        """Reset de la consola: M2 se para, el RBF vuelve al modo OS y la CPU lee su vector de reset."""
        self.mapper = 0xFF
        self.fpga[142] = 0xFF            # al volver al modo OS la fila roja está apagada
        self.fpga[143] = 0xFF            # y la línea de información también
        self.fpga.pop(144, None)         # y el gancho de los save states
        self.ss_reiniciar()
        self.cpu.reset()

    def arrancar_bios(self, max_pasos=4_000_000):
        """Reset y BIOS hasta que salta al OS (bios_off = 1 y PC en $8000-$FBFF)."""
        self.cpu.reset()
        return self.correr(max_pasos, solo_es(lambda m: m.bios_off() and 0x8000 <= m.cpu.pc < 0xFC00))
