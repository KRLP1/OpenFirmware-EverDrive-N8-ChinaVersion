#!/usr/bin/env python3
"""probar_os.py --bios BIOS.bin --rbf 255.RBF --trabajo DIR — Prueba el OS (etapa 6) con la BIOS real en el modelo
de tools/bios: arranque y resets, mando, lectura de la SD (FAT16/FAT32, SDHC/SDSC, con y sin MBR, raíz con cadena
de clústeres, reset a mitad de lectura, tarjeta muda) y lanzamiento de juegos (carga del RBF, PRG, CHR, registros,
salto, vuelta al menú y errores), carpetas (entrar, volver, páginas, vuelta de un juego dentro de una carpeta) y
nombres largos (acentos, cortados, ocultos, borrados) y partidas con pila (crear, cargar, guardar al volver y al
encender, nombres largos, carpeta ampliada, FAT16, SDSC, tarjeta que no deja escribir), menú ordenado (carpetas primero, acentos, ñ), información del juego, repetición,
saltos por letra, último juego al encender y la pantalla de opciones (volumen del sonido de expansión) y los trucos Game Genie (EDFC/GG). Comprueba que solo escribe
en la tarjeta las partidas (y lo que la FAT necesita para crearlas, validado con fsck.fat) y nunca en la flash."""
import argparse, json, os, pathlib, re, shutil, subprocess, sys

RAIZ = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ / 'tools/bios'))
from maquina import Maquina, SD, solo_es   # noqa: E402
# La versión del título la genera os/herramientas/version.py desde git (make la deja en os/build/version.inc).
VERSION_OS = re.search(r'VERSION_OS "([^"]*)"', (RAIZ / 'os/build/version.inc').read_text()).group(1)
Maquina.ROJO = True                 # la fila seleccionada va en rojo (registro 142 de la FPGA: la fuente roja de la tabla $1000)

p = argparse.ArgumentParser()
p.add_argument('--bios', required=True)
p.add_argument('--rbf', required=True)
p.add_argument('--trabajo', required=True)
p.add_argument('--os', default=str(RAIZ / 'os/build/OS.BIN'))
p.add_argument('--lang', default=None, help='LANG.BIN (por defecto, el que está junto a OS.BIN)')
a = p.parse_args()
RUTA_OS = a.os                              # (`a` se reutiliza más abajo como variable suelta)
t = pathlib.Path(a.trabajo)
t.mkdir(parents=True, exist_ok=True)
(t / 'edfc').mkdir(exist_ok=True)
shutil.copy(a.os, t / 'edfc/OS.BIN')
if (pathlib.Path(a.os).parent / 'OSX.BIN').exists():   # las ranuras $80 y $81 (1.3.0.59)
    shutil.copy(pathlib.Path(a.os).parent / 'OSX.BIN', t / 'edfc/OSX.BIN')
shutil.copy(a.rbf, t / 'edfc/255.RBF')
RUTA_LANG = a.lang or str(pathlib.Path(a.os).parent / 'LANG.BIN')
shutil.copy(RUTA_LANG, t / 'edfc/LANG.BIN')            # las imágenes de SD llevan EDFC/LANG.BIN (como el zip de la release)
os.environ.setdefault('MTOOLS_SKIP_CHECK', '1')
os.environ['LC_ALL'] = 'C.UTF-8'          # mtools: nombres largos con acentos
bios = pathlib.Path(a.bios).read_bytes()

# Los textos: la misma fuente que usa el OS (os/textos.json). Las pruebas antiguas corren en español (el idioma va en
# N8OP +6 bits 4-5, como el diagnóstico, y en +23 y +24) y miran los textos de ahí; las nuevas, en los siete idiomas.
TEXTOS = {e['id']: e for e in json.loads((RAIZ / 'os/textos.json').read_text(encoding='utf-8'))}
IDIOMAS = ('en', 'es', 'pt', 'de', 'fr', 'pl', 'ru')
NOMBRES_IDI = ('English', 'Español', 'Português', 'Deutsch', 'Français', 'Polski', 'Русский')
def tx(i, idioma='es'):
    return TEXTOS[i][idioma]
IDIOMA = 1                                  # el idioma de las pruebas antiguas: español

def imagen(nombre, fat, mbr, archivos):
    """Imagen con EDFC, una carpeta y `archivos` (nombre -> tamaño) en la raíz, en ese orden."""
    img = t / nombre
    subprocess.run(['sh', str(RAIZ / 'tools/bios/hacer_sd.sh'), str(img), str(fat), 'si' if mbr else 'no',
                    str(t / 'edfc')], check=True, stdout=subprocess.DEVNULL)
    dest = f'{img}@@{8192 * 512}' if mbr else str(img)
    subprocess.run(['mmd', '-i', dest, '::PRUEBAS'], check=True)
    for n, tam in archivos:
        f = t / 'tmp.bin'
        f.write_bytes(bytes((i * 31 + len(n)) & 0xFF for i in range(tam)))
        subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)
    return img

fallos = []
def comprobar(cond, texto):
    print(('ok    ' if cond else 'FALLO ') + texto)
    if not cond:
        fallos.append(texto)

def particion(m, desp=8192 * 512):
    f = t / 'part.img'
    f.write_bytes(bytes(m.sd.img[desp:]) if isinstance(m, Maquina) else m[desp:])
    return f

def fsck(m, desp=8192 * 512):
    """Avisos de fsck.fat -n (sin el de la FSInfo «sin calcular», que es lo que deja el OS a propósito)."""
    r = subprocess.run(['fsck.fat', '-n', str(particion(m, desp))], capture_output=True, text=True)
    avisos = [l for l in r.stdout.split('\n') if l and not l.startswith('fsck.fat ') and 'files,' not in l
              and 'Free cluster summary uninitialized' not in l]
    return avisos + ([f'salida {r.returncode}'] if r.returncode else [])

def leer_archivo(m, ruta, desp=8192 * 512):
    f = t / 'sacado.bin'
    f.unlink(missing_ok=True)
    r = subprocess.run(['mcopy', '-n', '-i', str(particion(m, desp)), f'::{ruta}', str(f)], capture_output=True)
    return f.read_bytes() if r.returncode == 0 else None

def nombres_save(m, desp=8192 * 512):
    r = subprocess.run(['mdir', '-b', '-i', str(particion(m, desp)), '::EDFC/SAVE'], capture_output=True, text=True)
    return sorted(l.rsplit('/', 1)[-1] for l in r.stdout.split('\n') if l.strip())

etiquetas = {}
for linea in (pathlib.Path(a.os).parent / 'os.lbl').read_text().split('\n'):
    if linea.startswith('al '):
        _, dire, nombre = linea.split()
        etiquetas[nombre.lstrip('.')] = int(dire, 16)

LISTA0, LISTA1 = 6, 25                     # filas de la pantalla de la lista (20)
FILAS = 20                                  # entradas por página
FILA_INFO = 26                              # información del juego y mensajes
FILA_AYUDA = 27                             # ayuda (o el mando en vivo, con diagnóstico)

def filas_pan(pan, desde, hasta):
    """(¿roja?, texto desde la columna 0) de las filas desde..hasta de m.pantalla() (la roja lleva ▶ tras el número)."""
    return [(l[2] == '▶', l[3:]) for l in pan.split('\n') if desde <= int(l[:2]) <= hasta]

# La lista enseña los nombres con su extensión. Las pruebas viejas hablan del nombre sin «.nes» / «.fds»: mientras VER_EXT[0] sea
# False, lista(), cursor_en() e ir_a_nombre() comparan sin la extensión (por los dos lados, valen las dos formas); las pruebas de las
# extensiones (VER_EXT[0] = True) comparan el texto tal cual sale en pantalla.
VER_EXT = [False]
def quita_ext(t):
    return t[:-4] if t.lower().endswith(('.nes', '.fds')) else t
def _v(t):
    return t if VER_EXT[0] else quita_ext(t)

def lista(pan):
    """Las entradas de la lista (filas 6-25): el texto sin los espacios de la columna 0."""
    return [_v(t.lstrip(' ')) for _, t in filas_pan(pan, LISTA0, LISTA1)]

def cursor_en(pan, texto):
    """La fila elegida (en rojo) es la de `texto`, y es la única."""
    rojas = [_v(t[1:]) for r, t in filas_pan(pan, LISTA0, LISTA1) if r]
    return rojas == [_v(texto)]

def sin_cursor(pan):
    return not any(r for r, _ in filas_pan(pan, LISTA0, LISTA1))

def cabecera(pan):
    return ' '.join(next((l[3:] for l in pan.split('\n') if l[:2] == ' 4'), '').split())

def lista_raiz(pan):
    filas = [l[3:] for l in pan.split('\n')]
    return (any(l.strip().startswith('Raíz') and l.rstrip().endswith('1/1') for l in filas)
            and [_v(l.strip()) for l in filas if l.startswith(' ') and _v(l.strip()) in
                 ('EDFC/', 'PRUEBAS/', 'IRQ65', 'Super Mario Bros. (World)', 'ZELDA', 'NOTAS.TXT')]
            == ['EDFC/', 'PRUEBAS/', 'IRQ65', 'NOTAS.TXT', 'Super Mario Bros. (World)', 'ZELDA'])

def fila25(pan):
    """La fila de información (la 26 de la pantalla; el nombre viene de cuando era la 25)."""
    return next((l[3:].strip() for l in pan.split('\n') if int(l[:2]) == FILA_INFO), '')

def fila_texto(pan, n):
    return next((l[3:].strip() for l in pan.split('\n') if int(l[:2]) == n), '')

GG_ON = [False]                             # las pruebas de los trucos Game Genie arrancan con la opción en Sí (bit 7 de N8OP +6)
DIAG = True                                 # las pruebas viejas miran el diagnóstico: se enciende al arrancar (ver diag_on)

def diag_on(m, on=True, idioma=None):
    """El N8OP del banco 8 de la PRG-RAM ($6120) con las opciones (bit 0 = diagnóstico, bits 4-5 = idioma), como lo deja la
    pantalla de opciones."""
    n_ = IDIOMA if idioma is None else idioma
    bits = int(on) | ((n_ << 4) if n_ < 3 else 0) | (0x80 if GG_ON[0] else 0)
    n = bytearray(b'N8OP') + bytes([4, 4 + 0x5A, bits, (bits + 0xA5) & 0xFF])
    m.prgram[0x10120:0x10128] = n
    if n_ > 2:                              # los que un OS de antes no conoce, solo en +23 y +24 (los demás, como los dejaba él)
        idi23(m.prgram, n_)

def idi23(ram, n):
    """N8OP +23 = idioma (0-6) y +24 = su suma con +7."""
    ram[0x10137:0x10139] = bytes([n, (n + ram[0x10127]) & 0xFF])

def idioma_guardado(m):
    """El idioma de N8OP +23 si cuadra +24; None si no."""
    n, suma = m.prgram[0x10137:0x10139]
    return n if n < 7 and suma == (n + m.prgram[0x10127]) & 0xFF else None

def arrancar(img, sdhc=True, sd=None, diag=DIAG, idioma=None):
    m = Maquina(bios, sd or SD(pathlib.Path(img).read_bytes(), sdhc=sdhc))
    ok = m.arrancar_bios() == 'parada' and m.cpu.pc == 0x8000
    if diag or (idioma if idioma is not None else IDIOMA):
        diag_on(m, diag, idioma)
    m.n_log = len(m.log)
    m.partidas = bytes(m.prgram[:0x12000])
    m.prg_antes = dict(m.escrituras_prgram)
    return m, ok

def estado(m, nombre):
    return m.prgram[0x18000 | (etiquetas[nombre] & 0x7FFF)]
def contadores(m):
    return estado(m, 'arranques'), estado(m, 'resets'), estado(m, 'vueltas')
def solo_lectura(m):
    ordenes = {e[0] for e in m.log[m.n_log:] if e[0].startswith('SD_')}
    return not m.sd.escrituras and ordenes <= {'SD_CMD0', 'SD_CMD8', 'SD_CMD55', 'SD_ACMD41', 'SD_CMD58', 'SD_CMD16',
                                               'SD_CMD17', 'SD_CMD18', 'SD_CMD12'}
PASOS = 2_500_000

def toca(m, mascara):
    m.pad = mascara; m.correr(30_000, nmi_cada=9000); m.pad = 0; m.correr(30_000, nmi_cada=9000)

def pulsa(m, mascara, despues=300_000):
    """Pulsa y espera a que la página nueva (20 filas, cada una con su lectura de la SD) termine de subir a la PPU
    (2 filas por fotograma)."""
    toca(m, mascara)
    m.correr(despues, nmi_cada=9000)

AVISOS = ('Partida guardada', 'Disco FDS guardado')      # se borran solos a los 4 s (240 fotogramas)

def correr_pasos(m, pasos=PASOS):
    """Como m.correr(pasos, nmi_cada=9000), pero se detiene 3 fotogramas después de que salga un aviso (que se borra
    solo a los 4 s: PASOS son 277 fotogramas y lo borrarían antes de mirar la pantalla)."""
    for _ in range(pasos // 9000):
        m.correr(9000, nmi_cada=9000)
        pan = m.pantalla()
        if any(a in pan for a in AVISOS):
            m.correr(27_000, nmi_cada=9000)
            return

ARCHIVOS = [('IRQ65.NES', 24592), ('Super Mario Bros. (World).nes', 40976), ('ZELDA.NES', 131088), ('NOTAS.TXT', 300)]

# ------------------------------------------------------------------ FAT32 con MBR, SDHC: el caso de la SD real
img32 = imagen('f32.img', 32, True, ARCHIVOS)
m, ok = arrancar(img32)
comprobar(ok, 'la BIOS salta a $8000')
os_bin0 = pathlib.Path(RUTA_OS).read_bytes()
comprobar(len(os_bin0) == 0xE000 and bytes(m.prgram[0x18000:0x1FC00]) == os_bin0[0x6000:0x6000 + 0x7C00]
          and bytes(m.prgram[0x12000:0x18000]) == os_bin0[:0x6000],
          'OS.BIN de 56 KiB: la BIOS deja la imagen en $8000 (0x18000; la BIOS pisa $FC00) y la cola de overlays en los bancos 9-11 (0x12000)')
r = m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar(r == 'limite', 'el OS sigue corriendo (sin opcodes ilegales)')
comprobar('OpenFirmware N8 v' + VERSION_OS in pan and 'Inicio: encendido' in pan and contadores(m) == (1, 0, 0),
          'encendido: FRIO, contadores 1/0/0')
comprobar(m.ppu_mask & 0x08 and m.ppu_ctrl & 0x80, 'fondo visible y NMI activa')
comprobar('SD: SDHC FAT32 clúster 01' in pan, 'tarjeta SDHC, FAT32')
comprobar(lista_raiz(pan), 'la raíz: cabecera «Raíz 1/1» y las 6 entradas, en orden alfabético (carpetas primero)')
comprobar(lista(pan) == ['EDFC/', 'PRUEBAS/', 'IRQ65', 'NOTAS.TXT', 'Super Mario Bros. (World)', 'ZELDA'],
          f'en la lista: {lista(pan)}')
comprobar(cursor_en(pan, 'EDFC/') and 'IRQ65.NES' in pan and 'World).nes' in pan,
          'cursor en la primera entrada; con la extensión (.NES del 8.3 y .nes del nombre largo)')
comprobar(m.cpld[2] == 0x0B, f'reg 2 al terminar = $0B: rápido, tarjeta libre, SDHC (${m.cpld[2]:02X})')
comprobar(solo_lectura(m), 'solo órdenes de lectura; ninguna escritura en la tarjeta')
m.pad = 0x80 | 0x20
m.correr(60_000, nmi_cada=9000)
comprobar('Mando: A - S - - - - -' in m.pantalla(), 'el mando se ve en vivo (Select+A)')
m.pad = 0

# resets: en el OS, en ráfaga (alguno a mitad de la lectura de la SD) y vuelta de un juego
m.cpu.reset()
m.correr(PASOS, nmi_cada=9000)
comprobar('Inicio: reset' in m.pantalla() and contadores(m) == (2, 1, 0) and lista_raiz(m.pantalla()),
          'reset en el OS: RESET 2/1/0 y la SD se vuelve a leer bien')
for pasos in (500, 3000, 20_000, 60_000, 150_000, 400_000):      # los últimos caen dentro de la lectura de la SD
    m.correr(pasos, nmi_cada=9000)
    m.cpu.reset()
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar('Inicio: reset' in pan and contadores(m) == (8, 7, 0) and lista_raiz(pan) and 'error' not in pan,
          f'ráfaga de 6 resets, algunos a mitad de lectura: contadores {contadores(m)} y la SD bien')
m.prgram[0x18000 | (etiquetas['en_juego'] & 0x7FFF)] = 1
m.cpld[9] = 0x15
m.cpld[2] = 0x0D                          # tarjeta seleccionada y en ráfaga, como si se hubiera cortado una lectura
for i in range(0x800):
    m.ram[i] = 0xA5
m.cpu.reset()
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar('Inicio: vuelta de juego' in pan and contadores(m) == (9, 7, 1) and lista_raiz(pan),
          'vuelta de un juego: VUELTA DE JUEGO 9/7/1 y la SD bien')
comprobar(estado(m, 'en_juego') == 0 and m.cpld[9] == 1, 'marca en_juego borrada y reg 9 = 01')
cpld = [e for e in m.log[m.n_log:] if e[0] == 'CPLD']
comprobar(all(e[1] in (2, 9) for e in cpld) and all(e[3] == 1 for e in cpld if e[1] == 9),
          'del CPLD solo escribe el reg 2 (SD) y reg 9 = 01')
otros = [e for e in m.log[m.n_log:] if e[0] in ('4402', 'ESCRITURA_EN_FLASH', 'USB_TX') or (e[0] == 'FPGA' and e[1] not in (129, 130, 142, 143))]
comprobar(not otros, f'no toca la flash, $4402 ni otros registros del FPGA que el 129 (marca de partida), el 130, el 142 (fila roja) y el 143 (línea de información) ({otros[:3]})')
tocados = {b for b, n in m.escrituras_prgram.items() if n != m.prg_antes.get(b, 0)}
comprobar(tocados <= set(range(12)) and bytes(m.prgram[0x10000:0x11000]) == m.partidas[0x10000:0x11000],
          f'en la PRG-RAM solo escribe el orden (claves en los bancos 0-7, posiciones en 9-11) y en el banco 8 solo la zona de '
          f'overlays ($7000: la mitad alta de la fuente); sus marcas ($6000-$6FFF) quedan como estaban ({sorted(tocados)})')
comprobar(solo_lectura(m) and bytes(m.sd.img) == pathlib.Path(img32).read_bytes(), 'la imagen de la SD queda idéntica')

# ------------------------------------------------------------------ otras tarjetas
m, ok = arrancar(img32, sdhc=False)
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar('SD: SDSC FAT32' in pan and lista_raiz(pan) and m.cpld[2] == 0x03,
          'SDSC (direcciones en bytes): misma lista; reg 2 = $03')

m, ok = arrancar(imagen('f16.img', 16, True, ARCHIVOS))
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar('SD: SDHC FAT16 clúster' in pan and lista_raiz(pan), 'FAT16 con MBR')

m, ok = arrancar(imagen('f32nombr.img', 32, False, ARCHIVOS))
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar('FAT32' in pan and lista_raiz(pan), 'FAT32 sin MBR (sin particiones)')

muchos = [(f'J{i:03d}.NES', 16 + i) for i in range(60)]
for fat in (32, 16):
    m, ok = arrancar(imagen(f'muchos{fat}.img', fat, True, muchos))
    m.correr(PASOS + 1_500_000, nmi_cada=9000)
    pan = m.pantalla()
    comprobar(cabecera(pan) == 'Raíz 1/4' and lista(pan)[-1] == 'J017' and len(lista(pan)) == FILAS and 'error' not in pan,
              f'FAT{fat}: raíz de 62 entradas (varios sectores{" y cadena de clústeres" if fat == 32 else ""}): 4 páginas de 20')
    for _ in range(3):
        pulsa(m, 0x02)                    # izquierda: de la 1 a la 4, 3 y 2
    pan = m.pantalla()
    comprobar(cabecera(pan) == 'Raíz 2/4' and lista(pan) == [f'J{i:03d}' for i in range(18, 38)] and cursor_en(pan, 'J018'),
              f'FAT{fat}: izquierda da la vuelta (1 -> 4 -> 3 -> 2) y la página 2 son J018-J037 (empieza a mitad de un bloque de 16)')
    pulsa(m, 0x01)
    pulsa(m, 0x01)
    pan = m.pantalla()
    comprobar(cabecera(pan) == 'Raíz 4/4' and lista(pan) == ['J058', 'J059'] and cursor_en(pan, 'J058'),
              f'FAT{fat}: derecha dos veces: la última página, con 2')
    comprobar(solo_lectura(m), f'FAT{fat}: solo lectura')

class SDmuda(SD):
    def byte(self, v, cs):
        return 0xFF
m, ok = arrancar(img32)
m.sd.__class__ = SDmuda                   # la tarjeta deja de contestar después de que la BIOS cargue el OS
r = m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar(r == 'limite' and 'SD: error 01 R1=FF' in pan and 'Pad:' in pan and m.ppu_mask & 0x08,
          'tarjeta muda: ERROR 01 en pantalla y el OS sigue vivo')

# ------------------------------------------------------------------ etapa 3: lanzar juegos
def rom(prg16, chr8, mapper, byte6=0, trainer=False, semilla=1, cola=None):
    """ROM iNES de prueba: datos reconocibles y, en el vector de reset ($C000 del último banco), un programa que
    deja una marca en $0700 (A5, el primer byte de la PRG y S) y se queda en un bucle."""
    prg = bytearray((i * 13 + semilla) & 0xFF for i in range(prg16 * 16384))
    cod = bytes([0xA9, 0xA5, 0x8D, 0x00, 0x07, 0xAD, 0x00, 0x80, 0x8D, 0x01, 0x07, 0xBA, 0x8E, 0x02, 0x07, 0x4C, 0x0F, 0xC0])
    prg[-0x4000:-0x4000 + len(cod)] = cod
    prg[-6:] = bytes([0x0F, 0xC0, 0x00, 0xC0, 0x0F, 0xC0])
    chr_ = bytes((i * 3 + semilla) & 0xFF for i in range(chr8 * 8192))
    cab = bytes([0x4E, 0x45, 0x53, 0x1A, prg16, chr8, (mapper & 15) << 4 | byte6 | (4 if trainer else 0), mapper & 0xF0]) + bytes(8)
    if cola is not None:                  # bytes 7-15 tal cual (NES 2.0, basura de cabeceras antiguas)
        cab = cab[:7] + bytes(cola)
    return cab + (bytes(range(256)) * 2 if trainer else b'') + bytes(prg) + chr_, bytes(prg), chr_

maprout = bytearray([0xFF]) * 512
for mp, r in ((0, 100), (132, 100), (4, 100), (1, 101), (219, 105), (254, 254), (16, 100), (157, 100), (159, 100),
               (24, 100), (26, 100), (85, 100), (69, 100), (19, 100), (5, 100)):
    maprout[mp] = r
(t / 'edfc/MAPROUT.BIN').write_bytes(maprout)
rbf100 = bytes((i * 7 + 1) & 0xFF for i in range(51200))
rbf105 = bytes((i * 5 + 3) & 0xFF for i in range(76288 - 300))        # tamaño que no es múltiplo de 512
Maquina.RBF_EEPROM = staticmethod(lambda cfg: bytes(cfg[:64]) == rbf100[:64])   # el 100.RBF lleva la ventana
ROMS = [('JUEGO.NES', rom(2, 1, 0, byte6=1)), ('CHRRAM.NES', rom(1, 0, 0, semilla=2)),
        ('MMC3.NES', rom(8, 8, 4, byte6=2, semilla=3)), ('TRAINER.NES', rom(2, 1, 0, trainer=True, semilla=4)),
        ('M219.NES', rom(4, 2, 219, semilla=5)), ('NOTAS.TXT', (b'no soy una ROM' * 40, b'', b'')),
        ('SINRBF.NES', rom(2, 1, 65, semilla=6)), ('FALTA.NES', rom(2, 1, 1, semilla=7)),
        # la cabecera de «219 Toy Story (Asia) (En) (Pirate).nes»: NES 2.0 con región y mando en los bytes 12 y 15
        ('NES20.NES', rom(4, 2, 219, semilla=8, cola=[0xD8, 0, 0, 0, 0, 2, 0, 0, 1])),
        # «DiskDude!» en los bytes 7-15: solo vale el nibble bajo (mapper 4)
        ('DUDE.NES', rom(8, 8, 0x44, semilla=9, cola=b'DiskDude!'))]

def imagen3(nombre, fragmentar=False, fragmentar_roms=(), fat=32):
    img = t / nombre
    subprocess.run(['sh', str(RAIZ / 'tools/bios/hacer_sd.sh'), str(img), str(fat), 'si', str(t / 'edfc')], check=True,
                   stdout=subprocess.DEVNULL)
    dest = f'{img}@@{8192 * 512}'
    subprocess.run(['mmd', '-i', dest, '::PRUEBAS'], check=True)
    for n, datos in (('EDFC/MAPS/100.RBF', rbf100), ('EDFC/MAPS/105.RBF', rbf105)) + tuple((n, r[0]) for n, r in ROMS):
        f = t / 'tmp.bin'
        f.write_bytes(datos)
        subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)
    if fragmentar:
        subprocess.run([sys.executable, '-I', str(RAIZ / 'tools/bios/fragmentar.py'), str(img), '8192',
                        'EDFC/MAPS/100.RBF'], check=True, stdout=subprocess.DEVNULL)
    if fragmentar_roms:
        subprocess.run([sys.executable, '-I', str(RAIZ / 'tools/bios/fragmentar.py'), str(img), '8192',
                        *fragmentar_roms], check=True, stdout=subprocess.DEVNULL)
    return img


def visto(nombre):
    """Cómo sale un archivo en el menú: su nombre entero, con la extensión."""
    return nombre

def ir_a_nombre(m, texto, maximo=40):
    """Lleva el cursor a la fila `texto`: la busca en la página (derecha pasa a la siguiente, dando la vuelta) y
    sube o baja hasta ella. No depende del orden de la lista."""
    for _ in range(maximo):
        pan = m.pantalla()
        filas = lista(pan)
        texto_v = _v(texto)
        if texto_v in filas:
            actual = next((i for i, l in enumerate(filas) if cursor_en(pan, l)), 0)
            for _ in range(abs(filas.index(texto_v) - actual)):
                toca(m, 0x04 if filas.index(texto_v) > actual else 0x08)
            m.correr(60_000, nmi_cada=9000)
            return cursor_en(m.pantalla(), texto)
        pulsa(m, 0x01)
    return False

def menu3(img, nombre):
    """Arranca, baja el cursor hasta `nombre` y devuelve la máquina."""
    m, ok = arrancar(img)
    m.correr(PASOS, nmi_cada=9000)
    m.pc_en_config.clear()
    m.n_cfg = len(m.fpga_cfgs)
    ir_a_nombre(m, visto(nombre))
    m.n_cfg = len(m.fpga_cfgs)
    return m

def lanzar(m, boton=0x80):
    m.pad = boton
    r = m.correr(6_000_000, solo_es(lambda m: m.mapper != 0xFF), nmi_cada=9000)
    m.pad = 0
    return r == 'parada'

img3 = imagen3('e3.img')
for nombre, prg16, chr8, mapper, r132, r133, r134, rbf in (
        ('JUEGO.NES', 2, 1, 0, 1, 0, 1, rbf100), ('CHRRAM.NES', 1, 0, 0, 0, 0xFF, 0, rbf100),
        ('MMC3.NES', 8, 8, 4, 7, 7, 2, rbf100), ('TRAINER.NES', 2, 1, 0, 1, 0, 0, rbf100),
        ('M219.NES', 4, 2, 219, 3, 1, 0x10, rbf105), ('NES20.NES', 4, 2, 219, 3, 1, 0x10, rbf105),
        ('DUDE.NES', 8, 8, 4, 7, 7, 0, rbf100)):
    _, prg, chr_ = dict(ROMS)[nombre]
    m = menu3(img3, nombre)
    comprobar(cursor_en(m.pantalla(), nombre.split('.')[0]), f'{nombre}: el cursor llega a la entrada')
    ok = lanzar(m)
    comprobar(ok and m.mapper == mapper and m.cpu.pc < 0x0800,
              f'{nombre}: reg 131 = {mapper} (el de la cabecera), escrito desde la RAM')
    cfg = m.fpga_cfgs[m.n_cfg:]
    comprobar(len(cfg) == 1 and bytes(cfg[0][:len(rbf)]) == rbf and len(cfg[0]) >= len(rbf) + 256,
              f'{nombre}: el FPGA recibe el RBF entero y relojes de sobra ({len(cfg[0]) if cfg else 0} bytes)')
    comprobar(not m.pc_en_config, f'{nombre}: nada se ejecuta en $8000-$FFFF mientras se configura el FPGA')
    r9 = [(e[2], e[3]) for e in m.log[m.n_log:] if e[0] == 'CPLD' and e[1] == 9]
    comprobar((1, 0) in r9 and r9[-1] == (0, 1) and m.cpld[9] == 1, f'{nombre}: reg 9 a 0 durante la carga y de vuelta a 1')
    comprobar(bytes(m.prgrom[:len(prg)]) == prg, f'{nombre}: la PRG ({len(prg) // 1024} KiB) queda igual en la SRAM')
    comprobar(bytes(m.chr[:len(chr_)]) == chr_, f'{nombre}: la CHR ({len(chr_) // 1024} KiB) queda igual en la SRAM')
    comprobar((m.fpga.get(132), m.fpga.get(133), m.fpga.get(134), m.fpga.get(136)) == (r132, r133, r134, 0),
              f'{nombre}: regs 132/133/134/136 = {r132:02X}/{r133:02X}/{r134:02X}/00')
    pila = nombre == 'MMC3.NES'           # byte 6 = 2: con pila, crea EDFC/SAVE/MMC3.SRM
    comprobar(estado(m, 'en_juego') == 1 and (pila or solo_lectura(m)) and not [e for e in m.log[m.n_log:] if e[0] == 'ESCRITURA_EN_FLASH'],
              f'{nombre}: marca en_juego puesta; {"crea su partida" if pila else "la SD solo se lee"}; nada escrito en la flash')
    if mapper == 0:
        m.correr(3000)
        comprobar(bytes(m.ram[0x700:0x703]) == bytes([0xA5, prg[0], 0xFD]), f'{nombre}: el juego corre (marca en la RAM, S = $FD)')
        m.reset_consola()
        m.correr(PASOS, nmi_cada=9000)
        pan = m.pantalla()
        comprobar('Inicio: vuelta de juego' in pan and contadores(m) == (2, 0, 1) and cursor_en(pan, nombre.split('.')[0]),
                  f'{nombre}: tras el reset, «vuelta de juego» 2/0/1 y el cursor sobre el juego')

for nombre, mensaje in (('NOTAS.TXT', tx('m1')), ('SINRBF.NES', tx('m4') + '65'), ('FALTA.NES', tx('m5') + '101')):
    m = menu3(img3, nombre)
    ok = lanzar(m)
    m.correr(200_000, nmi_cada=9000)
    comprobar(not ok and mensaje in m.pantalla() and m.ppu_mask & 0x08 and not m.fpga_cfgs[m.n_cfg:],
              f'{nombre}: no se lanza, «{mensaje}», el FPGA no se toca y el menú sigue')
    toca(m, 0x08)
    comprobar(not sin_cursor(m.pantalla()) and estado(m, 'en_juego') == 0, f'{nombre}: el cursor se sigue moviendo')
m, ok = arrancar(img3)
m.correr(PASOS, nmi_cada=9000)
lanzo = lanzar(m)
m.correr(1_000_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(not lanzo and cabecera(pan) == 'EDFC 1/1' and lista(pan) == ['MAPS/', 'SAVE/', 'LANG.BIN', 'MAPROUT.BIN', 'OS.BIN', 'OSX.BIN']
          and cursor_en(pan, 'MAPS/') and m.ppu_mask & 0x08, f'A sobre EDFC: entra en la carpeta ({lista(pan)})')
pulsa(m, 0x40, 1_000_000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Raíz 1/1' and cursor_en(pan, 'EDFC/'), 'B: vuelve a la raíz con el cursor sobre EDFC')
pulsa(m, 0x40, 1_000_000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Raíz 1/1' and cursor_en(pan, 'EDFC/') and solo_lectura(m), 'B en la raíz: no hace nada')
m = menu3(img3, 'JUEGO.NES')
comprobar(not lanzar(m, 0x80 | 0x20), 'Select+A (reset del kit Lava) no lanza el juego')
m = menu3(img3, 'JUEGO.NES')
comprobar(lanzar(m, 0x10) and m.mapper == 0, 'Start también lanza')

# ------------------------------------------------------------------ etapa 4: carpetas y nombres largos
def imagen4(nombre):
    img = imagen3(nombre)
    dest = f'{img}@@{8192 * 512}'
    def copia(datos, destino):
        f = t / 'tmp.bin'
        f.write_bytes(datos)
        subprocess.run(['mcopy', '-i', dest, str(f), destino], check=True)
    subprocess.run(['mmd', '-i', dest, '::Juegos', '::Juegos/Mapper 4 (MMC3)', '::Juegos/Vacía'], check=True)
    for i in range(40):
        copia(bytes(100), f'::Juegos/Juego de prueba número {i:02d}.nes')
    copia(bytes(50), '::Juegos/borrado con nombre largo.nes')
    subprocess.run(['mdel', '-i', dest, '::Juegos/borrado con nombre largo.nes'], check=True)
    copia(dict(ROMS)['MMC3.NES'][0], '::Juegos/Mapper 4 (MMC3)/Súper Prueba ñ (España).nes')
    copia(bytes(10), '::Juegos/Mapper 4 (MMC3)/._Súper Prueba ñ (España).nes')
    copia(bytes(10), '::Juegos/Mapper 4 (MMC3)/OCULTO.NES')
    subprocess.run(['mattrib', '-i', dest, '+h', '::Juegos/Mapper 4 (MMC3)/OCULTO.NES'], check=True)
    copia(bytes(10), '::Juegos/Mapper 4 (MMC3)/Un nombre larguísimo que no cabe en la pantalla.nes')
    copia(bytes(10), '::Juegos/Mapper 4 (MMC3)/zelda.nes')
    copia(bytes(10), '::Juegos/Mapper 4 (MMC3)/Ölçü àèìòù ÇÄÖ.nes')
    copia(bytes(10), '::Juegos/Mapper 4 (MMC3)/Zeta é ß ø € “q” 日.nes')   # CP-1252 ($80-$9F: € “ ”), Latin-1 y uno fuera de CP-1252
    return img

img4 = imagen4('e4.img')
m, ok = arrancar(img4)
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar(lista(pan)[:3] == ['EDFC/', 'Juegos/', 'PRUEBAS/'], 'la carpeta «Juegos» (nombre largo con minúsculas), con las carpetas')
ir_a_nombre(m, 'Juegos/')
comprobar(cursor_en(m.pantalla(), 'Juegos/'), 'el cursor llega a Juegos/')
pulsa(m, 0x80, 2_000_000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Juegos 1/3' and cursor_en(pan, 'Mapper 4 (MMC3)/')
          and lista(pan) == ['Mapper 4 (MMC3)/', 'Vacía/'] + [f'Juego de prueba número {i:02d}' for i in range(18)],
          'dentro de Juegos: cabecera «Juegos 1/3», carpetas, acentos, 20 por página; el borrado no sale')
comprobar(m.rojas() == {LISTA0}, f'la fila del cursor (la {LISTA0}) va en rojo y las demás no ({sorted(m.rojas())})')
# arriba y abajo cambian de página en los bordes (la 3 tiene solo 2 filas): abajo en la última fila -> la siguiente con el cursor en la
# primera; arriba en la primera -> la anterior con el cursor en la última (la última de esa página); dan la vuelta como ◀ ▶
pulsa(m, 0x08)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Juegos 3/3' and cursor_en(pan, 'Juego de prueba número 39') and m.rojas() == {LISTA0 + 1} and lista(pan)[0] == 'Juego de prueba número 38',
          f'arriba en la primera fila de la página 1: la página 3 (da la vuelta) con el cursor en su última fila, que es la 2.ª ({sorted(m.rojas())})')
pulsa(m, 0x04)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Juegos 1/3' and cursor_en(pan, 'Mapper 4 (MMC3)/') and m.rojas() == {LISTA0},
          'abajo en la última fila de la última página: la página 1 con el cursor en la primera fila')
for _ in range(FILAS - 1):
    toca(m, 0x04)
m.correr(150_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Juegos 1/3' and cursor_en(pan, 'Juego de prueba número 17') and m.rojas() == {LISTA1},
          f'abajo hasta la última fila de la página: sigue en la página 1 y la fila va en rojo ({sorted(m.rojas())})')
pulsa(m, 0x04)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Juegos 2/3' and cursor_en(pan, 'Juego de prueba número 18') and m.rojas() == {LISTA0},
          'abajo en la última fila: la página 2 con el cursor en la primera fila')
pulsa(m, 0x08)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Juegos 1/3' and cursor_en(pan, 'Juego de prueba número 17') and m.rojas() == {LISTA1},
          'arriba en la primera fila de la página 2: la página 1 con el cursor en su última fila (la 20.ª)')
for _ in range(FILAS - 1):
    toca(m, 0x08)
m.correr(150_000, nmi_cada=9000)
comprobar(cursor_en(m.pantalla(), 'Mapper 4 (MMC3)/') and m.rojas() == {LISTA0}, 'y arriba vuelve a la primera fila')
pulsa(m, 0x02)
comprobar(cabecera(m.pantalla()) == 'Juegos 3/3' and cursor_en(m.pantalla(), 'Juego de prueba número 38') and m.rojas() == {LISTA0},
          'izquierda desde la página 1: la 3 (dando la vuelta), con la fila del cursor en rojo')
pulsa(m, 0x01)
comprobar(cabecera(m.pantalla()) == 'Juegos 1/3' and cursor_en(m.pantalla(), 'Mapper 4 (MMC3)/'), 'derecha: vuelve a la 1')
pulsa(m, 0x01)
comprobar(cabecera(m.pantalla()) == 'Juegos 2/3' and cursor_en(m.pantalla(), 'Juego de prueba número 18'), 'derecha: página 2')
pulsa(m, 0x02)
toca(m, 0x04)
pulsa(m, 0x80, 1_000_000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Vacía' and lista(pan) == ['(carpeta vacía)'] and sin_cursor(pan), 'carpeta vacía: aviso y sin cursor')
pulsa(m, 0x40, 2_000_000)
comprobar(cursor_en(m.pantalla(), 'Vacía/') and cabecera(m.pantalla()) == 'Juegos 1/3', 'B: vuelve a Juegos con el cursor sobre Vacía/')
toca(m, 0x08)
pulsa(m, 0x80, 1_000_000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Mapper 4 (MMC3) 1/1' and 'Súper Prueba ñ (España)' in lista(pan), 'nombre largo con ú y ñ')
comprobar(lista(pan) == ['Ölçü àèìòù ÇÄÖ', 'Súper Prueba ñ (España)', 'Un nombre larguísimo que no cabe en la pantalla'[:29] + '…', 'zelda',
                         'Zeta é ß ø € “q” ?'],
          f'sin «._» de macOS ni ocultos; cortado con «…»; «zelda» (8.3 en minúsculas); todos los Latin-1 con su dibujo (Ö ç ü à è ì ò ù Ç Ä), é ß ø € “ ” de CP-1252 y 日 (fuera de CP-1252) como «?»: {lista(pan)}')
comprobar(solo_lectura(m), 'navegar por carpetas: solo lectura')
ir_a_nombre(m, 'Súper Prueba ñ (España)')
m.n_cfg = len(m.fpga_cfgs)
_, prg, chr_ = dict(ROMS)['MMC3.NES']
ok = lanzar(m)
comprobar(ok and m.mapper == 4 and bytes(m.prgrom[:len(prg)]) == prg and bytes(m.chr[:len(chr_)]) == chr_,
          'lanza un juego de una subcarpeta (2 niveles): MMC3, PRG y CHR iguales')
m.reset_consola()
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar('Inicio: vuelta de juego' in pan and cabecera(pan) == 'Mapper 4 (MMC3) 1/1' and cursor_en(pan, 'Súper Prueba ñ (España)'),
          'tras el reset: vuelve a la subcarpeta con el cursor sobre el juego')
pulsa(m, 0x40, 2_000_000)
comprobar(cursor_en(m.pantalla(), 'Mapper 4 (MMC3)/') and cabecera(m.pantalla()) == 'Juegos 1/3', 'B: a Juegos, cursor sobre la subcarpeta')
pulsa(m, 0x40, 1_000_000)
comprobar(cursor_en(m.pantalla(), 'Juegos/') and cabecera(m.pantalla()) == 'Raíz 1/1', 'B: a la raíz, cursor sobre Juegos')
m.cpu.reset()
m.correr(PASOS, nmi_cada=9000)
comprobar('Inicio: reset' in m.pantalla() and 'Raíz' in m.pantalla(), 'reset en el menú: sigue en la carpeta (raíz)')
comprobar(fsck(m) == [] and leer_archivo(m, 'EDFC/SAVE/Súper Prueba ñ (España).srm') == bytes([0xFF]) * 8192,
          'la partida del juego de la subcarpeta: «Súper Prueba ñ (España).srm», y la FAT sin errores')


# ------------------------------------------------------------------ etapa 5: partidas con pila
PILA = [('Juego con pila (USA).nes', rom(2, 1, 0, byte6=2, semilla=11)),
        ('Otro juego (Japan).nes', rom(2, 1, 0, byte6=2, semilla=12)),
        # NES 2.0 con 32 KiB de PRG-NVRAM (byte 10 = $90: 64 << 9)
        ('Grande NES 2.0.nes', rom(2, 1, 0, byte6=2, semilla=13, cola=[0x08, 0, 0, 0x90, 0, 0, 0, 0, 0]))]
OTRA = bytes((i * 7 + 5) & 0xFF for i in range(8192))          # partida que ya estaba (copiada de un emulador)
FF8 = bytes([0xFF]) * 8192

def imagen5(nombre, fat=32, relleno=0, ocupar=False, sin_save=False):
    img = imagen3(nombre, fat=fat)
    dest = f'{img}@@{8192 * 512}'
    def copia(datos, destino):
        f = t / 'tmp.bin'
        f.write_bytes(datos)
        subprocess.run(['mcopy', '-i', dest, str(f), destino], check=True)
    for n, r in PILA:
        copia(r[0], f'::{n}')
    if sin_save:
        subprocess.run(['mrd', '-i', dest, '::EDFC/SAVE'], check=True)
    else:
        copia(OTRA, '::EDFC/SAVE/OTRO JUEGO (Japan).SRM')           # mayúsculas distintas: tiene que valer
    for i in range(relleno):
        copia(b'x', f'::EDFC/SAVE/R{i:02d}.BIN')
    if ocupar:                                                      # casi llena: menos de 8 KiB libres
        out = subprocess.run(['mdir', '-i', dest, '::'], capture_output=True, text=True).stdout
        libres = int(out.strip().split('\n')[-1].split('bytes')[0].replace(' ', ''))
        f = t / 'grande.bin'
        with open(f, 'wb') as g:
            g.truncate(libres - 2048)
        subprocess.run(['mcopy', '-i', dest, str(f), '::RELLENO.BIN'], check=True)
    return img

def encender(img_bytes, prgram=None, sdhc=True, sd=None, diag=DIAG, idioma=None):
    m = Maquina(bios, sd or SD(img_bytes, sdhc=sdhc), prgram=prgram)
    ok = m.arrancar_bios() == 'parada' and m.cpu.pc == 0x8000
    if prgram is None and (diag or (idioma if idioma is not None else IDIOMA)):   # con la RAM de antes, las opciones son las que tenía
        diag_on(m, diag, idioma)
    m.n_log = len(m.log)
    correr_pasos(m)
    m.n_cfg = len(m.fpga_cfgs)
    return m, ok

def ir_a(m, nombre):
    """Baja hasta la ROM `nombre` de PILA."""
    ir_a_nombre(m, visto(nombre))

def suma_marca(r):
    """La suma de partida.s: $A5 + bytes 17..0 con ADC (el acarreo se arrastra)."""
    a, c = 0xA5, 0
    for x in reversed(r[0x10000:0x10012]):
        v = a + x + c
        a, c = v & 0xFF, v >> 8
    return a

def marca(m):
    return bytes(m.prgram[0x10000:0x10004]) == b'N8SV'

def escrituras(m):
    return [e for e in m.log[m.n_log:] if e[0] == 'SD_CMD24']

def volver(m):
    m.correr(3000)
    m.reset_consola()
    correr_pasos(m)
    return m.pantalla()

JP = 'Juego con pila (USA)'
img5 = imagen5('e5.img')
m, ok = encender(pathlib.Path(img5).read_bytes())
ir_a(m, JP + '.nes')
comprobar(cursor_en(m.pantalla(), JP), 'partidas: el cursor llega al juego con pila')
m.prgram[:0x2000] = bytes(0x2000)
ok = lanzar(m)
comprobar(ok and m.mapper == 0 and leer_archivo(m, f'EDFC/SAVE/{JP}.srm') == FF8 and bytes(m.prgram[:0x2000]) == FF8,
          'juego con pila sin partida: crea «EDFC/SAVE/Juego con pila (USA).srm» (8 KiB a $FF) y la PRG-RAM queda a $FF')
comprobar(marca(m) and fsck(m) == [], 'marca de partida pendiente en el banco 8; fsck.fat sin errores')
comprobar(nombres_save(m) == sorted([f'{JP}.srm', 'OTRO JUEGO (Japan).SRM']), f'EDFC/SAVE: {nombres_save(m)}')
comprobar(not [e for e in m.log if e[0] == 'ESCRITURA_EN_FLASH'], 'nada escrito en la flash')
PAT = bytes((i * 11 + 3) & 0xFF for i in range(8192))
m.prgram[:0x2000] = PAT                    # lo que guarda el juego
pan = volver(m)
comprobar('Inicio: vuelta de juego' in pan and 'Partida guardada' in pan and cursor_en(pan, JP),
          'RESET en el juego: «Partida guardada», con el cursor sobre el juego')
comprobar(leer_archivo(m, f'EDFC/SAVE/{JP}.srm') == PAT and not marca(m) and fsck(m) == [],
          'el .srm tiene lo que dejó el juego, la marca se borra y la FAT sigue bien')
n_esc = len(escrituras(m))
m.prgram[:0x2000] = bytes(0x2000)
m.n_cfg = len(m.fpga_cfgs)
ok = lanzar(m)
comprobar(ok and bytes(m.prgram[:0x2000]) == PAT and len(escrituras(m)) == n_esc and len(nombres_save(m)) == 2,
          'al lanzarlo otra vez carga la partida guardada, sin escribir nada ni crear otra')
PAT2 = bytes((i * 5 + 9) & 0xFF for i in range(8192))
m.prgram[:0x2000] = PAT2
ram = bytearray(m.prgram)
ram[0x12000:] = bytes(len(ram) - 0x12000)  # al encender, la BIOS vuelve a cargar el OS
m2, ok = encender(bytes(m.sd.img), prgram=ram)
pan = m2.pantalla()
comprobar(ok and 'Inicio: encendido' in pan and 'Partida guardada' in pan and leer_archivo(m2, f'EDFC/SAVE/{JP}.srm') == PAT2
          and not marca(m2) and fsck(m2) == [], 'apagado dentro del juego (RAM con pila): al encender se guarda la partida')
m3, ok = encender(bytes(m.sd.img))           # RAM sin pila: llega a cero, no hay marca
comprobar(ok and 'Partida' not in m3.pantalla() and solo_lectura(m3), 'encendido con la RAM a cero: no escribe nada')
mal = bytearray(ram)
mal[0x10012] ^= 1                            # marca con la suma mal
comprobar(suma_marca(ram) == ram[0x10012], 'la suma de la marca se calcula como en partida.s')
m3, ok = encender(bytes(m.sd.img), prgram=mal)
comprobar(ok and 'Partida' not in m3.pantalla() and solo_lectura(m3), 'marca con la suma de comprobación mal: no escribe nada')
mal = bytearray(ram)
mal[0x1000A] ^= 0x40                         # marca que apunta a otro clúster (con su suma bien)
mal[0x10012] = suma_marca(mal)
m3, ok = encender(bytes(m.sd.img), prgram=mal)
comprobar(ok and 'Partida no encontrada' in m3.pantalla() and solo_lectura(m3) and not marca(m3),
          'marca que no coincide con el archivo: «Partida no encontrada», no escribe y la borra')

m, ok = encender(pathlib.Path(img5).read_bytes())
ir_a(m, 'Otro juego (Japan).nes')
ok = lanzar(m)
comprobar(ok and bytes(m.prgram[:0x2000]) == OTRA and len(nombres_save(m)) == 1 and not escrituras(m),
          'partida que ya estaba («OTRO JUEGO (Japan).SRM», otras mayúsculas): se carga, sin crear nada')
m, ok = encender(pathlib.Path(img5).read_bytes())
ir_a(m, 'Grande NES 2.0.nes')
ok = lanzar(m)
comprobar(ok and leer_archivo(m, 'EDFC/SAVE/Grande NES 2.0.srm') == bytes([0xFF]) * 32768 and bytes(m.prgram[:0x8000]) == bytes([0xFF]) * 32768,
          'NES 2.0 con 32 KiB de PRG-NVRAM: partida de 32 KiB (4 bancos de la PRG-RAM)')
PAT32 = bytes((i * 3 + (i >> 9)) & 0xFF for i in range(32768))
m.prgram[:0x8000] = PAT32
pan = volver(m)
comprobar('Partida guardada' in pan and leer_archivo(m, 'EDFC/SAVE/Grande NES 2.0.srm') == PAT32 and fsck(m) == [],
          'los 32 KiB se guardan al volver')
m, ok = encender(pathlib.Path(img5).read_bytes())
ir_a_nombre(m, 'MMC3')
ok = lanzar(m)
comprobar(ok and 'MMC3.SRM' in nombres_save(m) and leer_archivo(m, 'EDFC/SAVE/MMC3.SRM') == FF8 and fsck(m) == [],
          'ROM con nombre 8.3 (MMC3.NES): su partida es MMC3.SRM, sin nombre largo')

# carpeta SAVE casi llena (clúster de 512 bytes = 16 entradas): la partida nueva empieza en el clúster y sigue en otro
m, ok = encender(pathlib.Path(imagen5('e5dir.img', relleno=9)).read_bytes())
ir_a(m, JP + '.nes')
ok = lanzar(m)
comprobar(ok and leer_archivo(m, f'EDFC/SAVE/{JP}.srm') == FF8 and fsck(m) == [] and len(nombres_save(m)) == 11,
          'EDFC/SAVE sin sitio: se le añade un clúster y el nombre largo queda partido entre los dos; fsck.fat bien')
m.prgram[:0x2000] = PAT
pan = volver(m)
comprobar('Partida guardada' in pan and leer_archivo(m, f'EDFC/SAVE/{JP}.srm') == PAT, 'y se guarda bien al volver')

# sin la carpeta EDFC/SAVE (la SD de la v0.4.0-beta no la trae): se crea
m, ok = encender(pathlib.Path(imagen5('e5sinsave.img', sin_save=True)).read_bytes())
ir_a(m, JP + '.nes')
ok = lanzar(m)
comprobar(ok and nombres_save(m) == [f'{JP}.srm'] and leer_archivo(m, f'EDFC/SAVE/{JP}.srm') == FF8 and fsck(m) == [],
          'sin EDFC/SAVE: crea la carpeta («.» y «..») y la partida; fsck.fat sin errores')

# FAT16 y SDSC
m, ok = encender(pathlib.Path(imagen5('e5f16.img', fat=16)).read_bytes())
ir_a(m, JP + '.nes')
ok = lanzar(m)
m.prgram[:0x2000] = PAT
pan = volver(m)
comprobar(ok and 'FAT16' in pan and 'Partida guardada' in pan and leer_archivo(m, f'EDFC/SAVE/{JP}.srm') == PAT and fsck(m) == [],
          'FAT16: crea, guarda al volver y fsck.fat sin errores')
m, ok = encender(pathlib.Path(img5).read_bytes(), sdhc=False)
ir_a(m, JP + '.nes')
ok = lanzar(m)
m.prgram[:0x2000] = PAT
pan = volver(m)
comprobar(ok and 'SDSC' in pan and 'Partida guardada' in pan and leer_archivo(m, f'EDFC/SAVE/{JP}.srm') == PAT and fsck(m) == [],
          'SDSC (direcciones en bytes): crea y guarda')

# tarjeta llena
m, ok = encender(pathlib.Path(imagen5('e5llena.img', fat=16, ocupar=True)).read_bytes())
ir_a(m, JP + '.nes')
ok = lanzar(m)
m.correr(200_000, nmi_cada=9000)
comprobar(not ok and tx('m11') in m.pantalla() and not m.fpga_cfgs[m.n_cfg:] and fsck(m) == [],
          'SD sin sitio: «SD llena», no lanza y la FAT queda bien')

# tarjeta que no deja escribir (protegida): la marca se queda y no se lanza nada hasta guardar
class SDprotegida(SD):
    def byte(self, v, cs):
        if cs and self.modo == 'escribir' and self.wbuf is not None and len(self.wbuf) == 514:
            self.wbuf = None
            self.modo = None
            self.salida.extend([0x0D, 0xFF])           # bloque rechazado (error de escritura)
            return 0xFF
        return super().byte(v, cs)
m, ok = encender(pathlib.Path(img5).read_bytes())
ir_a(m, JP + '.nes')
ok = lanzar(m)
m.prgram[:0x2000] = PAT
m.sd.__class__ = SDprotegida
pan = volver(m)
comprobar('Partida no guardada: 0B' in pan and marca(m), 'tarjeta que no deja escribir: «Partida no guardada: 0B» y la marca se queda')
comprobar(lista(pan)[:4] == ['EDFC/', 'PRUEBAS/', 'JUEGO', 'CHRRAM'] and bytes(m.prgram[:0x2000]) == PAT,
          'con la partida sin guardar en la RAM, la lista sale en el orden de la FAT (sin claves en la PRG-RAM)')
toca(m, 0x08)                                # arriba: a NOTAS.TXT... el cursor está en el juego; subir y bajar
toca(m, 0x04)
m.n_cfg = len(m.fpga_cfgs)
lanzo = lanzar(m)
m.correr(200_000, nmi_cada=9000)
comprobar(not lanzo and tx('m14') + '0B' in m.pantalla() and not m.fpga_cfgs[m.n_cfg:] and bytes(m.prgram[:0x2000]) == PAT,
          'con la partida sin guardar no se lanza nada (ni se toca la PRG-RAM)')
m.sd.__class__ = SD
m.cpu.reset()
correr_pasos(m)
comprobar('Partida guardada' in m.pantalla() and leer_archivo(m, f'EDFC/SAVE/{JP}.srm') == PAT and not marca(m),
          'cuando la tarjeta vuelve a dejar escribir, el reset guarda la partida')
m, ok = encender(pathlib.Path(img5).read_bytes(), sd=SDprotegida(pathlib.Path(img5).read_bytes()))
ir_a(m, JP + '.nes')
lanzo = lanzar(m)
m.correr(200_000, nmi_cada=9000)
comprobar(not lanzo and tx('m12') + '0B' in m.pantalla() and not m.fpga_cfgs[m.n_cfg:],
          'no se puede crear la partida: «Error al escribir la SD 0B» y no lanza')

# ------------------------------------------------------------------ EEPROM serie del Bandai (eeprom.s)
EEP = [('Saiya 159 (Japan).nes', rom(2, 1, 159, byte6=2, semilla=21)),                 # 24C01: 128 bytes
       ('Gundam 16 (Japan).nes', rom(2, 1, 16, byte6=2, semilla=22)),                  # 24C02: 256 bytes
       ('Datach 157 (Japan).nes', rom(2, 0, 157, semilla=23)),                         # base: 256 bytes, sin pila
       ('Battle 157 (Japan).nes', rom(2, 0, 157, byte6=2, semilla=24)),                # + 24C01 del cartucho: 384
       ('FCG 16 (Japan).nes', rom(2, 1, 16, semilla=25)),                              # FCG-1/2 sin pila: nada
       ('Viejo 16 (Japan).nes', rom(2, 1, 16, byte6=2, semilla=26))]                   # con un .srm de 8 KiB de antes
VIEJO = bytes((i * 9 + 1) & 0xFF for i in range(8192))

def imagen_eep(nombre):
    img = imagen5(nombre)
    dest = f'{img}@@{8192 * 512}'
    for n, datos in [(n, r[0]) for n, r in EEP] + [('EDFC/SAVE/Viejo 16 (Japan).srm', VIEJO)]:
        f = t / 'tmp.bin'
        f.write_bytes(datos)
        subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)
    return img

def marca_eep(m):
    """Bits 4 (EEPROM) y 5 (recogida) del byte del índice de la marca."""
    return m.prgram[0x10009] & 0x30 if marca(m) else None

img_e = pathlib.Path(imagen_eep('eep.img')).read_bytes()
for nombre, tam in (('Saiya 159 (Japan)', 128), ('Gundam 16 (Japan)', 256), ('Datach 157 (Japan)', 256),
                    ('Battle 157 (Japan)', 384)):
    m, ok = encender(img_e)
    ir_a(m, nombre + '.nes')
    ok = lanzar(m)
    srm = f'EDFC/SAVE/{nombre}.srm'
    comprobar(ok and leer_archivo(m, srm) == bytes([0xFF]) * tam and m.eeprom is not None
              and bytes(m.eeprom[:tam]) == bytes([0xFF]) * tam and marca_eep(m) == 0x10 and fsck(m) == [],
              f'{nombre}: crea «{srm}» de {tam} bytes a $FF, lo pasa a la EEPROM y deja la marca de EEPROM')
    comprobar(tx('a26') in fila25(m.pantalla()) and bytes(m.prgram[:0x2000]) != bytes([0xFF]) * 0x2000,
              f'{nombre}: aviso «{tx("a26")}» y la PRG-RAM de los bancos 0-7 no se usa')
    pat = bytes((i * 29 + tam) & 0xFF for i in range(tam))
    m.eeprom[:tam] = pat                       # lo que guarda el juego
    pan = volver(m)
    comprobar('Partida guardada' in pan and leer_archivo(m, srm) == pat and not marca(m) and fsck(m) == [],
              f'{nombre}: RESET en el juego: la EEPROM se recoge y se guarda ({tam} bytes, la marca se borra)')
    n_esc = len(escrituras(m))
    m.n_cfg = len(m.fpga_cfgs)
    ok = lanzar(m)
    comprobar(ok and bytes(m.eeprom[:tam]) == pat and len(escrituras(m)) == n_esc,
              f'{nombre}: al lanzarlo otra vez (FPGA recién configurada) la EEPROM recibe la partida, sin escribir nada')

m, ok = encender(img_e)
ir_a(m, 'FCG 16 (Japan).nes')
ok = lanzar(m)
comprobar(ok and not marca(m) and nombres_save(m) == sorted(['OTRO JUEGO (Japan).SRM', 'Viejo 16 (Japan).srm']),
          'mapper 16 sin pila (FCG-1/2): sin partida ni marca')
m, ok = encender(img_e)
ir_a(m, 'Viejo 16 (Japan).nes')
ok = lanzar(m)
comprobar(ok and bytes(m.eeprom[:256]) == VIEJO[:256] and marca_eep(m) == 0x10,
          '.srm de 8 KiB de una versión anterior: la EEPROM recibe sus primeros 256 bytes')
pat = bytes((i * 3 + 7) & 0xFF for i in range(256))
m.eeprom[:256] = pat
pan = volver(m)
comprobar('Partida guardada' in pan and leer_archivo(m, 'EDFC/SAVE/Viejo 16 (Japan).srm') == pat + VIEJO[256:] and fsck(m) == [],
          'y al guardar solo cambian esos 256 bytes (el archivo sigue midiendo 8 KiB)')

# apagado dentro del juego: la FPGA se recarga y la EEPROM se pierde (la PRG-RAM con pila guarda la marca)
m, ok = encender(img_e)
ir_a(m, 'Saiya 159 (Japan).nes')
ok = lanzar(m)
m.eeprom[:128] = bytes(range(128))
ram = bytearray(m.prgram)
ram[0x12000:] = bytes(len(ram) - 0x12000)
m2, ok = encender(bytes(m.sd.img), prgram=ram)
comprobar(ok and 'EEPROM perdida al apagar' in m2.pantalla() and not marca(m2) and solo_lectura(m2)
          and leer_archivo(m2, 'EDFC/SAVE/Saiya 159 (Japan).srm') == bytes([0xFF]) * 128,
          'apagado sin RESET: «EEPROM perdida al apagar», la marca se borra y el .srm no se toca')
# recogida pero sin poder escribir (tarjeta protegida) y después apagado: la copia del banco 8 se guarda al encender
m, ok = encender(img_e)
ir_a(m, 'Saiya 159 (Japan).nes')
ok = lanzar(m)
pat = bytes((i * 17 + 1) & 0xFF for i in range(128))
m.eeprom[:128] = pat
m.sd.__class__ = SDprotegida
pan = volver(m)
comprobar('Partida no guardada: 0B' in pan and marca_eep(m) == 0x30,
          'EEPROM recogida con la tarjeta protegida: «Partida no guardada: 0B» y la marca dice «recogida»')
ram = bytearray(m.prgram)
ram[0x12000:] = bytes(len(ram) - 0x12000)
m2, ok = encender(bytes(m.sd.img), prgram=ram)
comprobar(ok and 'Partida guardada' in m2.pantalla() and leer_archivo(m2, 'EDFC/SAVE/Saiya 159 (Japan).srm') == pat
          and not marca(m2) and fsck(m2) == [], 'al encender con la tarjeta bien se guarda la copia recogida en el banco 8')
# un RBF sin la ventana (o una lectura que no llega a la CPU): no se lanza
Maquina.RBF_EEPROM = None
m, ok = encender(img_e)
ir_a(m, 'Gundam 16 (Japan).nes')
lanzo = lanzar(m)
m.correr(200_000, nmi_cada=9000)
comprobar(not lanzo and 'La EEPROM no responde' in m.pantalla() and not marca(m), 'RBF sin la ventana: «La EEPROM no responde» y no lanza')
Maquina.RBF_EEPROM = staticmethod(lambda cfg: bytes(cfg[:64]) == rbf100[:64])

# ------------------------------------------------------------------ etapa 6: menú ordenado, información y último juego
def imagen6(nombre):
    img = imagen3(nombre)
    dest = f'{img}@@{8192 * 512}'
    subprocess.run(['mmd', '-i', dest, '::zeta', '::Ábaco'], check=True)
    for n, datos in (('Ñandú.nes', rom(16, 16, 4, semilla=21)[0]), ('nube.nes', rom(1, 1, 2, semilla=22)[0]),
                     ('Final Fantasy II.nes', rom(2, 1, 1, byte6=2, semilla=23)[0]),
                     ('Final Fantasy.nes', rom(2, 1, 1, byte6=2, semilla=24)[0]),
                     ('Ábaco/Sin pila.nes', rom(2, 1, 0, semilla=25)[0])):
        f = t / 'tmp.bin'
        f.write_bytes(datos)
        subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)
    return img

ORDEN6 = ['Ábaco/', 'EDFC/', 'PRUEBAS/', 'zeta/', 'CHRRAM', 'DUDE', 'FALTA', 'Final Fantasy', 'Final Fantasy II',
          'JUEGO', 'M219', 'MMC3', 'NES20', 'NOTAS.TXT', 'nube', 'Ñandú', 'SINRBF', 'TRAINER']
img6 = imagen6('e6.img')
m, ok = arrancar(img6)
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Raíz 1/1' and lista(pan) == ORDEN6,
          f'orden alfabético: carpetas primero, sin mayúsculas ni acentos, «Final Fantasy» < «II», ñ tras la n: {lista(pan)}')
pulsa(m, 0x01)
comprobar(cabecera(m.pantalla()) == 'Raíz 1/1' and lista(m.pantalla()) == ORDEN6, 'con una sola página (18 entradas de 20), derecha no cambia nada')
pulsa(m, 0x02)
m.correr(300_000, nmi_cada=9000)
comprobar(fila25(m.pantalla()) == '', 'cursor sobre una carpeta: la fila de información queda vacía')
for nombre, info in (('Final Fantasy II', 'Mapper 1  32K+8K  ' + tx('pila')), ('CHRRAM', 'Mapper 0  16K+RAM'),
                     ('Ñandú', 'Mapper 4  256K+128K'), ('NOTAS.TXT', tx('m1')), ('M219', 'Mapper 219  64K+16K')):
    ir_a_nombre(m, nombre)
    m.correr(300_000, nmi_cada=9000)
    comprobar(fila25(m.pantalla()) == info, f'información de {nombre}: «{fila25(m.pantalla())}»')
toca(m, 0x08)                                # se mueve: la fila se vacía enseguida (no queda la del juego anterior)
comprobar(fila25(m.pantalla()) == '', f'al mover el cursor, la fila de información se vacía: «{fila25(m.pantalla())}»')
m.correr(300_000, nmi_cada=9000)
comprobar(fila25(m.pantalla()) == 'Mapper 0  32K+8K', f'y luego sale la del juego nuevo (JUEGO, encima de M219): «{fila25(m.pantalla())}»')
comprobar(solo_lectura(m), 'el orden y la información no escriben en la tarjeta')

# orden natural de los números (2026-12-11): «2» antes que «10»; los ceros de la izquierda no cuentan
NUMS = [('Juego 10.nes', 100), ('Juego 2.nes', 100), ('Juego 1.nes', 100), ('Juego 007.nes', 100),
        ('Juego 11.nes', 100), ('Juego 3b.nes', 100), ('Juego 3a.nes', 100), ('100 Mundos.nes', 100),
        ('9 Vidas.nes', 100), ('Zelda 2.nes', 100), ('Zelda.nes', 100), ('Zelda 10.nes', 100)]
m, ok = arrancar(imagen('nums.img', 32, True, NUMS))
m.correr(PASOS, nmi_cada=9000)
ORDEN_NUM = ['EDFC/', 'PRUEBAS/', '9 Vidas', '100 Mundos', 'Juego 1', 'Juego 2', 'Juego 3a', 'Juego 3b', 'Juego 007',
             'Juego 10', 'Juego 11', 'Zelda', 'Zelda 2', 'Zelda 10']
comprobar(lista(m.pantalla()) == ORDEN_NUM, f'números en orden natural (1, 2, 3a, 3b, 007, 10, 11; 9 antes que 100): {lista(m.pantalla())}')

m, ok = arrancar(img6)                      # repetición: abajo mantenido
m.correr(PASOS, nmi_cada=9000)
m.pad = 0x04
m.correr(60 * 9000, nmi_cada=9000)
m.pad = 0
m.correr(200_000, nmi_cada=9000)
fila = next((i for i, l in enumerate(lista(m.pantalla())) if cursor_en(m.pantalla(), l)), 0)
comprobar(fila >= 6, f'abajo mantenido un segundo: el cursor se repite (fila {fila})')

def con_select(m, boton):
    m.pad = 0x20
    m.correr(20_000, nmi_cada=9000)
    m.pad = 0x20 | boton
    m.correr(30_000, nmi_cada=9000)
    m.pad = 0x20
    m.correr(30_000, nmi_cada=9000)
    m.pad = 0
    m.correr(300_000, nmi_cada=9000)
m, ok = arrancar(img6)
m.correr(PASOS, nmi_cada=9000)
con_select(m, 0x01)
comprobar(cursor_en(m.pantalla(), 'EDFC/'), 'Select+derecha en «Ábaco/»: a la siguiente letra («EDFC/»)')
ir_a_nombre(m, 'FALTA')
con_select(m, 0x01)
comprobar(cursor_en(m.pantalla(), 'JUEGO'), 'Select+derecha en «FALTA»: salta las F y va a «JUEGO»')
ir_a_nombre(m, 'Final Fantasy II')
con_select(m, 0x02)
comprobar(cursor_en(m.pantalla(), 'FALTA'), 'Select+izquierda en «Final Fantasy II»: al principio de la F')
con_select(m, 0x02)
comprobar(cursor_en(m.pantalla(), 'DUDE'), 'Select+izquierda otra vez: a la letra anterior («DUDE»)')
ir_a_nombre(m, 'SINRBF')
con_select(m, 0x01)
con_select(m, 0x01)
comprobar(cursor_en(m.pantalla(), 'Ábaco/') and cabecera(m.pantalla()) == 'Raíz 1/1',
          'Select+derecha en la última letra: vuelve al principio')

m, ok = arrancar(img6)                      # último juego: al encender con la RAM con pila
m.correr(PASOS, nmi_cada=9000)
ir_a_nombre(m, 'Ábaco/')
pulsa(m, 0x80, 1_000_000)
ir_a_nombre(m, 'Sin pila')
ok = lanzar(m)
ram = bytearray(m.prgram)
ram[0x12000:] = bytes(len(ram) - 0x12000)
m2, ok2 = encender(bytes(m.sd.img), prgram=ram)
pan = m2.pantalla()
comprobar(ok and 'Inicio: encendido' in pan and cabecera(pan) == 'Ábaco 1/1' and cursor_en(pan, 'Sin pila'),
          'al encender (RAM con pila): abre la carpeta del último juego con el cursor sobre él')
pulsa(m2, 0x40, 1_000_000)
comprobar(cabecera(m2.pantalla()) == 'Raíz 1/1' and cursor_en(m2.pantalla(), 'Ábaco/'), 'y B vuelve a la raíz con el cursor sobre la carpeta')
m3, ok3 = encender(bytes(m.sd.img))
comprobar(cabecera(m3.pantalla()) == 'Raíz 1/1' and cursor_en(m3.pantalla(), 'Ábaco/'), 'con la RAM a cero: la raíz')

# ------------------------------------------------------------------ etapa 7: modo banco (EDFC/BANCO.TXT)
def codigo_banco(pan):
    """El número que pintan las filas 16 y 17 (bloques = 1, entre dos bloques de marca; la 17 es el complemento),
    como lo leerá el PC. None si no es válido."""
    filas = {int(l[:2]): l[3:] for l in pan.split('\n')}
    a, b = filas.get(16, '').ljust(20)[2:20], filas.get(17, '').ljust(20)[2:20]
    if not (a[0] == a[17] == b[0] == b[17] == '█'):
        return None
    va = int(''.join('1' if c == '█' else '0' for c in a[1:17]), 2)
    vb = int(''.join('1' if c == '█' else '0' for c in b[1:17]), 2)
    return va if va ^ vb == 0xFFFF else None

def titulo_banco(pan):
    return next((l[3:].strip() for l in pan.split('\n') if l[:2] == ' 7'), '')

LISTA7 = '# lista de prueba\n\nJUEGO.NES\r\nJuegos/Mapper 4 (MMC3)/Súper Prueba ñ (España).nes\nNO/EXISTE.nes\nzelda.nes\n'
def imagen7(nombre, lista=LISTA7):
    img = imagen4(nombre)
    dest = f'{img}@@{8192 * 512}'
    f = t / 'tmp.bin'
    f.write_bytes(lista.encode())
    subprocess.run(['mcopy', '-i', dest, str(f), '::EDFC/BANCO.TXT'], check=True)
    f.write_bytes(dict(ROMS)['JUEGO.NES'][0])
    subprocess.run(['mcopy', '-i', dest, '-o', str(f), '::ZELDA.NES'], check=True)
    return img

img7 = imagen7('e7.img')
m, ok = arrancar(img7)
m.correr(PASOS + 1_000_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(titulo_banco(pan) == 'Modo banco  1/4' and 'JUEGO.NES' in pan and fila_texto(pan, 25) == '' and codigo_banco(pan) == 0,
          f'con BANCO.TXT: pantalla de banco, entrada 1/4 (sin la línea vacía ni el comentario), código 0: {titulo_banco(pan)}')
comprobar(any('Mapper 0  32K+8K' in l for l in pan.split('\n')) and m.rojas() == set(), 'información de la entrada; sin rojo')
comprobar(solo_lectura(m), 'la pantalla de banco no escribe en la tarjeta')
ok = lanzar(m, 0x10)
_, prg, chr_ = dict(ROMS)['JUEGO.NES']
comprobar(ok and m.mapper == 0 and bytes(m.prgrom[:len(prg)]) == prg, 'Start lanza la entrada (JUEGO.NES, mapper 0)')
m.reset_consola()
m.correr(PASOS + 1_000_000, nmi_cada=9000)
pan = m.pantalla()
ruta7 = ''.join(l[3:].ljust(30)[2:30] for l in pan.split('\n') if 9 <= int(l[:2]) <= 11)
comprobar(titulo_banco(pan) == 'Modo banco  2/4' and codigo_banco(pan) == 1 and 'Súper Prueba ñ' in ruta7,
          f'RESET en el juego: la pantalla de banco con la siguiente (2/4, código 1, nombre largo con ñ en UTF-8)')
ok = lanzar(m, 0x10)
_, prg, chr_ = dict(ROMS)['MMC3.NES']
comprobar(ok and m.mapper == 4 and bytes(m.prgrom[:len(prg)]) == prg, 'lanza la ruta con carpetas y nombre largo (MMC3)')
m.reset_consola()
m.correr(PASOS + 1_000_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(titulo_banco(pan) == 'Modo banco  3/4' and 'No encuentro el archivo' in pan and codigo_banco(pan) == 2,
          'la entrada 3 no existe: «No encuentro el archivo»')
m.n_cfg = len(m.fpga_cfgs)
lanzo = lanzar(m, 0x10)
m.correr(500_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(not lanzo and titulo_banco(pan) == 'Modo banco  4/4' and fila_texto(pan, 25) == 'No encuentro el archivo'
          and not m.fpga_cfgs[m.n_cfg:], 'Start sobre ella: no lanza, pasa a la 4 y dice por qué en la fila 25')
pulsa(m, 0x01, 2_000_000)
pan = m.pantalla()
comprobar(titulo_banco(pan) == 'Modo banco  5/4' and 'Lista terminada' in pan and codigo_banco(pan) == 4, 'derecha: «Lista terminada» (5/4)')
pulsa(m, 0x01, 2_000_000)
comprobar(titulo_banco(m.pantalla()) == 'Modo banco  1/4' and codigo_banco(m.pantalla()) == 0, 'derecha otra vez: vuelve a la 1')
pulsa(m, 0x02, 2_000_000)
pulsa(m, 0x02, 2_000_000)
comprobar(titulo_banco(m.pantalla()) == 'Modo banco  4/4' and 'zelda.nes' in m.pantalla(), 'izquierda dos veces: la 4 (zelda.nes, 8.3 en minúsculas)')
ram = bytearray(m.prgram)
ram[0x12000:] = bytes(len(ram) - 0x12000)
m2, ok2 = encender(bytes(m.sd.img), prgram=ram)
m2.correr(1_000_000, nmi_cada=9000)
comprobar(titulo_banco(m2.pantalla()) == 'Modo banco  4/4', 'al encender (RAM con pila) sigue en la misma entrada')
m3, ok3 = encender(bytes(m.sd.img))
m3.correr(1_000_000, nmi_cada=9000)
comprobar(titulo_banco(m3.pantalla()) == 'Modo banco  1/4', 'con la RAM a cero: la primera')
pulsa(m, 0x40, 3_000_000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Raíz 1/1' and 'Modo banco' not in pan, 'B: sale al menú normal')
m.cpu.reset()
m.correr(PASOS + 1_000_000, nmi_cada=9000)
comprobar('Modo banco' not in m.pantalla() and cabecera(m.pantalla()) == 'Raíz 1/1', 'y un reset lo deja en el menú (hasta apagar)')
img7c = imagen7('e7c.img', lista='!ram=00\nMMC3.NES\nJUEGO.NES\n')
m5, ok5 = encender(pathlib.Path(img7c).read_bytes())
m5.correr(1_000_000, nmi_cada=9000)
pan = m5.pantalla()
comprobar(titulo_banco(pan) == 'Modo banco  1/2  RAM=00', f'!ram=00: no cuenta como entrada y sale en el título: {titulo_banco(pan)}')
m5.prgram[:0x10000] = bytes([0x5A]) * 0x10000
ok5 = lanzar(m5, 0x10)
comprobar(ok5 and m5.mapper == 4 and bytes(m5.prgram[:0x10000]) == bytes(0x10000) and not marca(m5)
          and 'MMC3.SRM' not in nombres_save(m5) and not escrituras(m5),
          'juego con pila con !ram=00: los 64 KiB de la PRG-RAM a $00, sin partida (no se crea ni se marca) y sin escribir')
m5.prgram[:0x2000] = PAT
m5.reset_consola()
m5.correr(PASOS + 1_000_000, nmi_cada=9000)
comprobar(titulo_banco(m5.pantalla()) == 'Modo banco  2/2  RAM=00' and 'Partida' not in m5.pantalla() and not escrituras(m5),
          'tras el RESET: la siguiente, y lo que «guardó» el juego no se escribe en la SD')
img7b = imagen7('e7b.img', lista='zelda.nes\nJUEGO.NES\n')
m4, ok4 = encender(pathlib.Path(img7b).read_bytes(), prgram=ram)
m4.correr(1_000_000, nmi_cada=9000)
comprobar(titulo_banco(m4.pantalla()) == 'Modo banco  1/2', 'otra BANCO.TXT (otro tamaño): empieza por la primera aunque la RAM guarde otra entrada')

# ------------------------------------------------------------------ FDS: reconocer discos y la BIOS (fds.s)
import zlib
sys.path.insert(0, str(RAIZ / 'tools/fds'))
import fds as fdsmod

def forzar_crc(datos, pos, objetivo):
    """Cambia datos[pos:pos+4] para que zlib.crc32(datos) == objetivo (el CRC es lineal: 32 ecuaciones)."""
    d = bytearray(datos)
    d[pos:pos + 4] = bytes(4)
    base = zlib.crc32(d)
    base_v = {}                                 # base de los efectos de cada bit, por su bit más alto
    for b in range(32):
        e = bytearray(d)
        e[pos + b // 8] ^= 1 << (b % 8)
        v, m = zlib.crc32(e) ^ base, 1 << b
        while v:
            h = v.bit_length() - 1
            if h not in base_v:
                base_v[h] = (v, m)
                break
            v ^= base_v[h][0]
            m ^= base_v[h][1]
    meta, x = objetivo ^ base, 0
    for h in sorted(base_v, reverse=True):
        if meta >> h & 1:
            meta ^= base_v[h][0]
            x ^= base_v[h][1]
    assert meta == 0
    d[pos:pos + 4] = x.to_bytes(4, 'little')
    assert zlib.crc32(d) == objetivo
    return bytes(d)

def cara_fds(codigo=b'ABC', rev=2, cara=0, semilla=1):
    """Una cara sintética (formato público del FDS): bloque 1, bloque 2 con un archivo, bloques 3 y 4."""
    b1 = bytes([1]) + fdsmod.FIRMA + bytes([0x01]) + codigo + b' ' + bytes([rev, cara, 0, 0, 0, 0x0F]) + bytes([0xFF] * 5)
    b1 = b1 + bytes(56 - len(b1))
    datos = bytes((i * 13 + semilla) & 0xFF for i in range(1024))
    c = b1 + bytes([2, 1]) + bytes([3, 0, 0]) + b'PROGRAMA' + bytes([0x00, 0x60, 0x00, 0x04, 0]) + bytes([4]) + datos
    return c + bytes(fdsmod.CARA - len(c))

FDS2 = cara_fds() + cara_fds(cara=1)
FDS_FW = b'FDS\x1a' + bytes([1]) + bytes(11) + cara_fds(codigo=b'XYZ', rev=0)
FDS_MAL = cara_fds() + bytes(10)
inc = (RAIZ / 'os/src/fds_tablas.inc').read_text()
malos = [int(l.split('$')[1][:8], 16) for l in inc.split('fds_malos:')[1].split('\n') if '.dword' in l]
bios_si = [c for c, b in fdsmod.BIOS.items() if b[1] == 'si']
bios_no = [c for c, b in fdsmod.BIOS.items() if b[1] != 'si']
FDS_PROPIO = forzar_crc(cara_fds(semilla=7)[:fdsmod.INI], 400, malos[0]) + cara_fds(semilla=7)[fdsmod.INI:]
RELLENO_BIOS = bytes((i * 101 + 3) & 0xFF for i in range(8192))      # no es la BIOS: datos propios

def imagen_fds(nombre, bios_fds):
    img = imagen3(nombre)
    dest = f'{img}@@{8192 * 512}'
    archivos = [('Disco (Japan).fds', FDS2), ('Con cabecera.FDS', FDS_FW), ('Roto.fds', FDS_MAL),
                ('Carga propia.fds', FDS_PROPIO)]
    if bios_fds is not None:
        archivos.append(('EDFC/DISKSYS.ROM', bios_fds))
    for n, datos in archivos:
        f = t / 'tmp.bin'
        f.write_bytes(datos)
        subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)
    return img

imgf = imagen_fds('fds1.img', forzar_crc(RELLENO_BIOS, 100, bios_si[0]))
m, ok = arrancar(imgf)
m.correr(PASOS, nmi_cada=9000)
filas = lista(m.pantalla())
comprobar('Disco (Japan)' in filas and 'Con cabecera' in filas and 'Roto' in filas,
          f'los .fds salen en el menú sin la extensión: {[f for f in filas if "fds" in f.lower() or f in ("Roto", "Con cabecera")]}')
for nombre, info in (('Disco (Japan)', 'Disco FDS  2 caras  ABC r2'), ('Con cabecera', 'Disco FDS  1 cara  XYZ r0'),
                     ('Roto', 'Imagen FDS no válida'), ('Carga propia', tx('m20'))):
    ir_a_nombre(m, nombre)
    m.correr(300_000, nmi_cada=9000)
    comprobar(fila25(m.pantalla()) == info, f'información de {nombre}: «{fila25(m.pantalla())}»')
for bios_fds, mensaje in ((forzar_crc(RELLENO_BIOS, 100, bios_si[0]), tx('m5') + '254'),
                          (forzar_crc(RELLENO_BIOS, 100, bios_si[2]), tx('m5') + '254'),
                          (forzar_crc(RELLENO_BIOS, 100, bios_no[0]), 'BIOS FDS de emulador'),
                          (RELLENO_BIOS, 'BIOS FDS desconocida'), (RELLENO_BIOS[:4096], 'BIOS FDS desconocida'),
                          (None, tx('m21'))):
    img = imagen_fds('fds2.img', bios_fds)
    m = menu3(img, 'Disco (Japan).fds')
    m.correr(100_000, nmi_cada=9000)
    ir_a_nombre(m, 'Disco (Japan)')
    ok = lanzar(m)
    m.correr(200_000, nmi_cada=9000)
    comprobar(not ok and mensaje in m.pantalla() and m.ppu_mask & 0x08 and not m.fpga_cfgs[m.n_cfg:] and solo_lectura(m),
              f'lanzar un .fds con {"sin BIOS" if bios_fds is None else f"BIOS de {len(bios_fds)} B CRC {zlib.crc32(bios_fds):08X}"}: «{mensaje}», sin tocar el FPGA ni escribir')
for nombre, mensaje in (('Roto', 'Imagen FDS no válida'), ('Carga propia', tx('m20'))):
    m = menu3(imgf, 'Disco (Japan).fds')
    ir_a_nombre(m, nombre)
    ok = lanzar(m)
    m.correr(200_000, nmi_cada=9000)
    comprobar(not ok and mensaje in m.pantalla(), f'lanzar {nombre}: «{mensaje}»')

# ------------------------------------------------------------------ F4: lanzar un disco FDS y guardarlo al volver
rbf254 = bytes((i * 11 + 5) & 0xFF for i in range(40000))
parche_bin = (RAIZ / 'os/build/fds_parche.bin').read_bytes()
BIOS_F4 = forzar_crc(RELLENO_BIOS, 100, bios_si[0])

def poner(d, pos, b):
    d[pos:pos + len(b)] = b

def cara_f4(codigo, cara, semilla):
    """Cara sintética con un PRG grande (lecturas de $403x por todas partes, una a caballo entre dos bancos de 2 KiB
    de la ventana), un CHR con los mismos bytes (no se tocan) y un PRG oculto."""
    b1 = bytes([1]) + fdsmod.FIRMA + bytes([0x01]) + codigo + b' ' + bytes([1, cara, 0, 0, 0, 0x0F]) + bytes([0xFF] * 5)
    b1 = b1 + bytes(56 - len(b1))
    prg = bytearray((i * 13 + semilla) & 0xFF for i in range(6000))
    ini = 56 + 2 + 16 + 1                                   # donde empiezan los datos del PRG en la cara
    for off, b in ((10, b'\xAD\x32\x40'), (300, b'\x2C\x30\x40'), (301 + 2048, b'\xBD\x33\x40'),
                   (2046 - ini, b'\xAD\x32\x40'), (4095 - ini, b'\xAE\x30\x40'), (900, b'\x8D\x32\x40'),
                   (1000, b'\xAD\x31\x40'), (1100, b'\xAD\x32\x41'), (5997, b'\xCD\x32\x40')):
        poner(prg, off, b)
    chr_ = bytearray(512)
    poner(chr_, 40, b'\xAD\x32\x40')
    oculto = bytearray(64)
    poner(oculto, 5, b'\xAD\x30\x40')
    c = b1 + bytes([2, 2])
    for n, (nom, dire, datos, tipo) in enumerate(((b'PROGRAMA', 0x6000, prg, 0), (b'GRAFICOS', 0x0000, chr_, 1),
                                                  (b'OCULTO  ', 0x7000, oculto, 0))):
        c += bytes([3, n, n]) + nom + bytes([dire & 0xFF, dire >> 8, len(datos) & 0xFF, len(datos) >> 8, tipo])
        c += bytes([4]) + bytes(datos)
    return c + bytes((i * 7 + semilla) & 0xFF for i in range(fdsmod.CARA - len(c)))

CARAS_F4 = [cara_f4(b'NFD', 0, 3), cara_f4(b'NFD', 1, 9)]
FDS_F4 = b'FDS\x1a' + bytes([2]) + bytes(11) + b''.join(CARAS_F4)        # con cabecera fwNES: 16 bytes delante

def imagen_f4(nombre):
    img = imagen3(nombre)
    dest = f'{img}@@{8192 * 512}'
    for n, datos in (('EDFC/MAPS/254.RBF', rbf254), ('EDFC/DISKSYS.ROM', BIOS_F4), ('Disco F4.fds', FDS_F4)):
        f = t / 'tmp.bin'
        f.write_bytes(datos)
        subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)
    return img

esperado = fdsmod.montar_sram(BIOS_F4, parche_bin, CARAS_F4)
cambios = [fdsmod.cambiar_cara(c)[1] for c in CARAS_F4]
img_f4 = imagen_f4('f4.img')
m = menu3(img_f4, 'Disco F4.fds')
comprobar(cursor_en(m.pantalla(), 'Disco F4'), 'F4: el cursor llega al disco')
def lanzar_f4(m):
    m.pad = 0x80
    r = m.correr(60_000_000, solo_es(lambda m: m.mapper != 0xFF), nmi_cada=9000)
    m.pad = 0
    return r == 'parada'

ok = lanzar_f4(m)
comprobar(ok and m.mapper == 254 and m.cpu.pc < 0x0800, 'F4: reg 131 = 254, escrito desde la RAM')
cfg = m.fpga_cfgs[m.n_cfg:]
comprobar(len(cfg) == 1 and bytes(cfg[0][:len(rbf254)]) == rbf254, 'F4: el FPGA recibe el 254.RBF')
comprobar((m.fpga.get(132), m.fpga.get(133), m.fpga.get(134), m.fpga.get(136)) == (31, 0xFF, 0, 0),
          f'F4: regs 132/133/134/136 = 1F/FF/00/00 ({[m.fpga.get(r) for r in (132, 133, 134, 136)]})')
for k in range(2):
    a = k * 0x10000
    comprobar(m.prgrom[a:a + fdsmod.CARA] == esperado[a:a + fdsmod.CARA],
              f'F4: cara {k} en la SRAM como fds.cambiar_cara ({len(cambios[k])} lecturas cambiadas)')
comprobar(m.prgrom[0x7D000:0x7D000 + len(parche_bin)] == parche_bin and m.prgrom[0x7DFFF] == 2,
          'F4: el bloque del parche en 0x7D000 y 2 caras en 0x7DFFF')
comprobar(m.prgrom[0x7E000:0x80000] == esperado[0x7E000:0x80000], 'F4: la BIOS en 0x7E000 con los enganches del parche')
mk = m.prgram[0x10180:0x10180 + 22]
comprobar(mk[:5] == b'N8FD\x01' and mk[18:21] == bytes([2, 16, sum(map(len, cambios))])
          and int.from_bytes(mk[14:18], 'little') == len(FDS_F4),
          f'F4: marca N8FD en el banco 8 (2 caras, cabecera 16, {sum(map(len, cambios))} cambios, tamaño {len(FDS_F4)})')
comprobar(solo_lectura(m) and estado(m, 'en_juego') == 1, 'F4: la SD solo se lee; marca en_juego puesta')
comprobar(m.fpga.get(137) == 4, f'F4: reg 137 = 4 con el volumen de fábrica ({m.fpga.get(137)})')
# el volumen del FDS es el primero de los seis: un N8OP con pasos distintos (FDS = 2) llega al reg 137 del disco
m_v, _ = arrancar(img_f4, diag=False)
m_v.prgram[0x10120:0x10130] = b'N8OP' + bytes([2, 2 + 0x5A, 0, 0xA5, 2, 5, 6, 7, 1, 3, (0x5A + 24) & 0xFF, 0])
m_v.correr(PASOS, nmi_cada=9000)
ir_a_nombre(m_v, 'Disco F4')
ok_v = lanzar_f4(m_v)
comprobar(ok_v and m_v.mapper == 254 and m_v.fpga.get(137) == 2, f'F4: un disco FDS (mapper 254) lleva el paso del FDS en el reg 137 ({m_v.fpga.get(137)})')

# el juego escribe en el disco: un byte del PRG, una lectura cambiada reescrita entera y el final de la cara 2
sram = m.prgrom
sram[75 + 500] ^= 0xFF
p0 = cambios[0][0]
sram[p0:p0 + 2] = b'\x11\x22'
sram[0x10000 + 65499] ^= 0x5A
caras_juego = [bytes(sram[k * 0x10000:k * 0x10000 + fdsmod.CARA]) for k in range(2)]
fds_esperado = FDS_F4[:16] + b''.join(fdsmod.deshacer_cara(c, cambios[k]) for k, c in enumerate(caras_juego))
dif = {i // 512 for i in range(len(FDS_F4)) if FDS_F4[i] != fds_esperado[i]}
n24 = len(escrituras(m))
m.reset_consola()
nmi0, lat0 = m.n_nmi, len(m.latches)
m.correr(60_000_000, lambda m: m.prgram[0x10180] != 0x4E, nmi_cada=9000)     # hasta que se borra la marca
lat = [(n - nmi0, pan) for n, pan in m.latches[lat0:]]
comprobar(lat and lat[0][0] >= 6 and any(not pan for _, pan in lat),
          f'F4: al volver, ningún LATCH del mando en las 6 primeras NMI (el Nano ve el reset) y sí mientras se compara '
          f'el disco con la pantalla apagada (el kit Lava ve los botones sueltos) (primero en la NMI {lat[0][0] if lat else "-"}, '
          f'{sum(1 for _, p in lat if not p)} con la pantalla apagada)')
correr_pasos(m)
pan = m.pantalla()
comprobar('Disco FDS guardado' in pan and 'Inicio: vuelta de juego' in pan, f'F4: al volver, «Disco FDS guardado» ({fila25(pan)})')
comprobar(leer_archivo(m, 'Disco F4.fds') == fds_esperado,
          'F4: el .fds de la SD = el disco con lo que escribió el juego y las lecturas otra vez como estaban')
comprobar(len(escrituras(m)) - n24 == len(dif) and fsck(m) == [],
          f'F4: solo se escriben los {len(dif)} sectores que cambiaron ({len(escrituras(m)) - n24}); fsck.fat sin errores')
comprobar(m.prgram[0x10180:0x10184] != b'N8FD', 'F4: la marca N8FD se borra')

# lanzar otra vez y apagar sin RESET: al encender no se escribe nada (la SRAM PRG no tiene pila)
m2 = Maquina(bios, SD(bytes(m.sd.img), sdhc=True), prgram=m.prgram)
m2.arrancar_bios()
m2.correr(PASOS, nmi_cada=9000)
m2.n_cfg = len(m2.fpga_cfgs)
ir_a_nombre(m2, 'Disco F4')
ok = lanzar_f4(m2)
comprobar(ok and m2.prgram[0x10180:0x10184] == b'N8FD', 'F4: el disco guardado se vuelve a lanzar (marca N8FD)')
img_ahora = bytes(m2.sd.img)
m3, _ = encender(img_ahora, prgram=m2.prgram)
comprobar(not escrituras(m3) and m3.prgram[0x10180:0x10184] != b'N8FD' and 'Disco F4' in lista(m3.pantalla()),
          'F4: encender con la marca N8FD: se borra sin escribir en la SD')


sys.path.insert(0, str(RAIZ / 'os/herramientas'))
import fuente as fuentemod

CICLOS = [  # ciclos base de cada opcode oficial del 6502 (0 = no oficial)
    7, 6, 0, 0, 0, 3, 5, 0, 3, 2, 2, 0, 0, 4, 6, 0,   2, 5, 0, 0, 0, 4, 6, 0, 2, 4, 0, 0, 0, 4, 7, 0,
    6, 6, 0, 0, 3, 3, 5, 0, 4, 2, 2, 0, 4, 4, 6, 0,   2, 5, 0, 0, 0, 4, 6, 0, 2, 4, 0, 0, 0, 4, 7, 0,
    6, 6, 0, 0, 0, 3, 5, 0, 3, 2, 2, 0, 3, 4, 6, 0,   2, 5, 0, 0, 0, 4, 6, 0, 2, 4, 0, 0, 0, 4, 7, 0,
    6, 6, 0, 0, 0, 3, 5, 0, 4, 2, 2, 0, 5, 4, 6, 0,   2, 5, 0, 0, 0, 4, 6, 0, 2, 4, 0, 0, 0, 4, 7, 0,
    0, 6, 0, 0, 3, 3, 3, 0, 2, 0, 2, 0, 4, 4, 4, 0,   2, 6, 0, 0, 4, 4, 4, 0, 2, 5, 2, 0, 0, 5, 0, 0,
    2, 6, 2, 0, 3, 3, 3, 0, 2, 2, 2, 0, 4, 4, 4, 0,   2, 5, 0, 0, 4, 4, 4, 0, 2, 4, 2, 0, 4, 4, 4, 0,
    2, 6, 0, 0, 3, 3, 5, 0, 2, 2, 2, 0, 4, 4, 6, 0,   2, 5, 0, 0, 0, 4, 6, 0, 2, 4, 0, 0, 0, 4, 7, 0,
    2, 6, 0, 0, 3, 3, 5, 0, 2, 2, 2, 0, 4, 4, 6, 0,   2, 5, 0, 0, 0, 4, 6, 0, 2, 4, 0, 0, 0, 4, 7, 0]
RAMAS = {0x10, 0x30, 0x50, 0x70, 0x90, 0xB0, 0xD0, 0xF0}                         # saltos condicionales: +1 si saltan
MAS_UNO = {0x1D, 0x3D, 0x5D, 0x7D, 0xBD, 0xDD, 0xFD, 0xBC, 0x19, 0x39, 0x59, 0x79, 0xB9, 0xD9, 0xF9, 0xBE,
           0x11, 0x31, 0x51, 0x71, 0xB1, 0xD1, 0xF1}                             # lecturas indexadas: +1 si cruzan página (aquí, siempre)

class Vigilante:
    """Se engancha a una Maquina: estima los ciclos que pasan desde cada NMI (cota superior) y anota, de las
    escrituras a la PPU con la pantalla encendida, cuántos ciclos después de la NMI caen; y las escrituras a PPUMASK."""
    def __init__(self, m):
        self.m = m
        self.desde_nmi = 0
        self.max_ppu = 0                  # ciclos tras la NMI de la última escritura a la PPU en un fotograma (máximo)
        self.fuera = 0                    # escrituras a $2006/$2007 con la pantalla encendida pasado el presupuesto
        self.apaga = 0                    # escrituras a PPUMASK que apagan el fondo
        self.mask = []
        cpu = m.cpu
        self._paso, self._nmi, self._wr = cpu.paso, cpu.nmi, cpu.wr
        cpu.paso, cpu.nmi, cpu.wr = self.paso, self.nmi, self.wr
    def quitar(self):
        cpu = self.m.cpu
        cpu.paso, cpu.nmi, cpu.wr = self._paso, self._nmi, self._wr
    def paso(self):
        cpu = self.m.cpu
        op = self.m.rd(cpu.pc) if cpu.pc < 0x2000 or cpu.pc >= 0x6000 else 0xEA
        pc0 = cpu.pc
        r = self._paso()
        c = CICLOS[op] or 3
        if op in RAMAS and cpu.pc != ((pc0 + 2) & 0xFFFF):
            c += 1
        if op in MAS_UNO:
            c += 1
        self.desde_nmi += c
        return r
    def nmi(self):
        self.desde_nmi = 7
        self._nmi()
    def wr(self, a, v):
        if 0x2000 <= a < 0x4000:
            r = a & 7
            if r == 1:
                self.mask.append(v)
                if not v & 0x08:
                    self.apaga += 1
            if r in (6, 7) and self.m.ppu_mask & 0x08:
                self.max_ppu = max(self.max_ppu, self.desde_nmi)
                if self.desde_nmi > 2270:
                    self.fuera += 1
        self._wr(a, v)

def nombres_filas(pan, desde=LISTA0, hasta=LISTA1):
    return [t for _, t in filas_pan(pan, desde, hasta)]

# ------------------------------------------------------------------ opciones: volumen del sonido de expansión
def opc_abre():
    m, _ = arrancar(img3, diag=False)
    m.correr(PASOS, nmi_cada=9000)
    sel_start(m)
    return m
def baja(m, n=1, tecla=0x04):
    for _ in range(n):
        toca(m, tecla)
        m.correr(60_000, nmi_cada=9000)     # (el cambio de opción se reparte en cuatro fotogramas)
    m.correr(60_000, nmi_cada=9000)
def tema(m):
    return list(m.pal[:3])
# Pantalla de opciones: la fila de cada una, con su valor a la derecha (▶ en la columna 30), en cuatro grupos
FILA_OPC = {'idioma': 5, 'diag': 6, 'colores': 7, 'ultimo': 9, 'ultimo_reset': 10, 'edfc': 12, 'gg': 13, 'reset': 14, 'ss': 16, 'volumen': 17,
            'controles': 18, 'acerca': 19}
FILA_TIT_OPC = 3    # el título de las páginas de opciones
# filas en rojo cuando una opción es la elegida: la suya
ROJO_OPC = {o: {FILA_OPC[o]} for o in FILA_OPC}
def con_valor(etiqueta, valor):
    """La fila de una opción: la etiqueta desde la columna 1 y el valor hasta la 30."""
    assert len(etiqueta) + len(valor) < 30, (etiqueta, valor)
    return etiqueta + valor.rjust(30 - len(etiqueta))
def val_opc(pan, opcion):
    """El valor de una opción («◀ Sí ▶»), si acaba en la columna 30; si no, None."""
    f = fila_texto(pan, FILA_OPC[opcion])
    return f[f.index('◀'):] if '◀' in f and len(f) == 30 else None
# descripción de cada opción: sus textos de las filas 24 y 25 (None = fila vacía)
# «RESET reinicia el juego»: sus textos van en el overlay de opciones (el bloque de idioma está lleno), no en textos.json
RST_ETQ = {'en': 'RESET restarts game', 'es': 'RESET reinicia juego', 'pt': 'RESET reinicia jogo'}
RST_ETQ.update(de='RESET startet neu', fr='RESET relance le jeu', pl='RESET restartuje grę')
RST_ETQ.update(ru='RESET: игра заново')
RST_DESC = {'en': 'Hold RESET 3 s: to the menu', 'es': 'Mantén RESET 3 s: al menú', 'pt': 'Segure RESET 3 s: ao menu'}
RST_DESC.update(de='RESET 3 s halten: zum Menü', fr='Tenir RESET 3 s : au menu', pl='Trzymaj RESET 3 s: do menu', ru='Держать RESET 3 с: в меню')
def rst_fila(v, idioma='es'):
    return con_valor(RST_ETQ[idioma], sino(v, idioma))
# «Ocultar carpeta EDFC» (issue 39): igual
EDF_TXT = {'en': ('Hide EDFC folder', 'Only in this menu'), 'es': ('Ocultar carpeta EDFC', 'Solo en este menú'),
           'pt': ('Ocultar pasta EDFC', 'Só neste menu'), 'de': ('EDFC ausblenden', 'Nur in diesem Menü'),
           'fr': ('Masquer dossier EDFC', 'Seulement dans ce menu'), 'pl': ('Ukryj folder EDFC', 'Tylko w tym menu'),
           'ru': ('Скрыть папку EDFC', 'Только в этом меню')}
def edf_fila(v, idioma='es'):
    return con_valor(EDF_TXT[idioma][0], sino(v, idioma))
# «Save states» (save states, ss.s): también con sus textos en el overlay de opciones
SS_ETQ = 'Save states'
SS_DESC = {'en': 'Press A: turn on, buttons', 'es': 'Pulsa A: activar y botones', 'pt': 'Aperte A: ativar e teclas'}
SS_DESC.update(de='A: einschalten und Tasten', fr='A : activer et boutons', pl='A: włącz i wybierz klawisze', ru='A: включить и кнопки')
SS_ESTADO = {'en': ('Off', 'On'), 'es': ('Desactivado', 'Activado'), 'pt': ('Desativado', 'Ativado'), 'de': ('Aus', 'An'),
             'fr': ('Désactivé', 'Activé'), 'pl': ('Wyłączone', 'Włączone'), 'ru': ('Выключено', 'Включено')}
SS_MSJ = {'en': ('Messages', 'Messages: on save and load'), 'es': ('Mensaje', 'Mensaje: al guardar y cargar'),
          'pt': ('Aviso', 'Aviso: ao salvar e carregar'), 'de': ('Meldung', 'Meldung: beim Sichern, Laden'),
          'fr': ('Message', 'Message : sauver et charger'), 'pl': ('Komunikaty', 'Komunikaty: zapis, wczytanie'),
          'ru': ('Сообщения', 'Сообщения: запись, загрузка')}
def ss_msj_fila(v, idioma='es'):
    """La última fila de la página de save states: los mensajes al guardar y cargar."""
    return SS_MSJ[idioma][0].ljust(13) + valor_opc(SS_ESTADO[idioma][v])
def ss_estado_fila(v, idioma='es'):
    """La primera fila de la página de save states."""
    return SS_ETQ.ljust(13) + valor_opc(SS_ESTADO[idioma][v])
# descripción de cada opción: el texto de la fila 25 (None = vacía); la 24 ya es Acerca de
DESC_OPC = {'idioma': None, 'diag': 'o_dn', 'colores': None, 'ultimo': 'o_un', 'ultimo_reset': 'o_urn', 'edfc': 'EDF', 'gg': 'o_ggn', 'reset': 'RST',
            'ss': 'SS', 'volumen': 'o_vd1', 'controles': 'o_pag', 'acerca': 'o_pag'}
def desc_ok(pan, opcion, idioma='es'):
    """Las filas 24 y 25 son la descripción de la opción (o están vacías)."""
    a = DESC_OPC[opcion]
    esp = RST_DESC[idioma] if a == 'RST' else EDF_TXT[idioma][1] if a == 'EDF' else SS_DESC[idioma] if a == 'SS' else (tx(a, idioma).strip() if a else '')
    return fila_texto(pan, 25) == esp
ORDEN_OPC = ['idioma', 'diag', 'colores', 'ultimo', 'ultimo_reset', 'edfc', 'gg', 'reset', 'ss', 'volumen', 'controles', 'acerca']
def gg_fila(v, idioma='es'):
    """La fila de los trucos Game Genie: la etiqueta y, a la derecha, «◀ Sí ▶»."""
    return con_valor(tx('o_gg', idioma), sino(v, idioma))
# página de volumen: una fila por chip (7, 9, ... 17), el nombre fijo en seis columnas, el paso y la barra
CHIPS = ('FDS', 'VRC6', 'VRC7', '5B', 'N163', 'MMC5')
FILA_CHIP = [7 + 2 * c for c in range(6)]
def valor_opc(texto, ancho=None):
    """El valor de una opción como lo pinta el OS: «◀ texto ▶» (flechas pegadas al valor; el resto de la fila, en blanco)."""
    return '◀ ' + texto + ' ▶'
def idi_txt(n):
    return valor_opc(NOMBRES_IDI[n], 10)
def sino(v, idioma='es'):
    return valor_opc(tx('o_si' if v else 'o_no', idioma), 4)
def tema_txt(n, idioma='es'):
    return valor_opc(tx(f'o_t{n}', idioma), 10)
def vol_txt(paso, chip=0):
    """La fila de un chip en la página de volumen: «FDS   ◀ -2 ▶  ███------»."""
    v = paso - 4
    return CHIPS[chip].ljust(6) + ('◀ ' + ('0' if v == 0 else f'{v:+d}') + ' ▶').ljust(8) + '█' * (paso + 1) + '-' * (8 - paso)
def fila_chip(pan, chip):
    return fila_texto(pan, FILA_CHIP[chip])
def vol_pagina_ok(pan, pasos, idioma='es'):
    """Título, las seis filas con sus pasos, las dos notas y las dos ayudas de la página de volumen."""
    return (fila_texto(pan, FILA_TIT_OPC) == tx('o_vol', idioma) and all(fila_chip(pan, c) == vol_txt(pasos[c], c) for c in range(6))
            and fila_texto(pan, 21) == tx('o_vp1', idioma) and fila_texto(pan, 22) == tx('o_vp2', idioma)
            and fila_texto(pan, 26) == tx('o_a1', idioma) and fila_texto(pan, 27) == tx('o_a2', idioma))
def sel_start(m):
    """Select y luego Select+Start, como lo pulsa una persona."""
    m.pad = 0x20; m.correr(20_000, nmi_cada=9000)
    m.pad = 0x30; m.correr(30_000, nmi_cada=9000)
    m.pad = 0; m.correr(300_000, nmi_cada=9000)
def opc_guardado(m):
    r = m.prgram[0x10120:0x10126]
    return bytes(r[:4]) == b'N8OP' and r[5] == (0x5A + r[4]) & 0xFF and r[4]
def opc_vols(m):
    """Los seis pasos de N8OP +8..+13 (FDS, VRC6, VRC7, 5B, N163, MMC5) si cuadra la suma de +14 ($5A + los seis)."""
    r = m.prgram[0x10128:0x10130]
    return list(r[:6]) if (0x5A + sum(r[:6])) & 0xFF == r[6] else None
def opc_bits_guardados(m):
    """Las opciones del banco 8 ($6126 y su suma + $A5 en $6127): el valor si cuadran, None si no."""
    r = m.prgram[0x10126:0x10128]
    return r[0] if (r[0] + 0xA5) & 0xFF == r[1] else None
# Juegos con chip de sonido de expansión (un mapper por chip; el 24 y el 26 son el VRC6) para ver el reg 137 de cada uno
CHIP_ROMS = [('VRC6A.NES', 24, 1), ('VRC6B.NES', 26, 1), ('VRC7.NES', 85, 2), ('CINCOB.NES', 69, 3), ('N163.NES', 19, 4),
             ('MMC5.NES', 5, 5)]                                   # (archivo, mapper, chip en vol_reg)
def imagen_chips(nombre):
    img = imagen3(nombre)
    dest = f'{img}@@{8192 * 512}'
    for n, mapper, _ in CHIP_ROMS:
        f = t / 'tmp.bin'
        f.write_bytes(rom(2, 1, mapper, semilla=mapper)[0])
        subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)
    return img
img_chips = imagen_chips('e3chips.img')
def reg137(img, ram, nombre, n8op=None):
    """Arranca con la RAM `ram`, lanza `nombre` y devuelve el reg 137 del FPGA (None si no se lanza)."""
    m, _ = encender(bytes(img), prgram=ram)
    if not ir_a_nombre(m, visto(nombre)):
        return None
    return m.fpga.get(137) if lanzar(m) else None

m = menu3(img_chips, 'JUEGO.NES')
pan0 = m.pantalla()
sel_start(m)
pan = m.pantalla()
comprobar(m.mapper == 0xFF and 'Opciones' in pan and fila_texto(pan, FILA_OPC['volumen']) == tx('o_vol')
          and m.ppu_mask & 0x08 and 'Diagnóstico' in pan and m.rojas() == ROJO_OPC['idioma'] and desc_ok(pan, 'idioma'),
          'Select+Start: la pantalla de opciones, con Volumen entre las páginas, el idioma (etiqueta y valor) en rojo y sin lanzar nada')
baja(m, 9)                                    # abajo nueve veces: Volumen (la primera es el idioma)
comprobar(m.rojas() == ROJO_OPC['volumen'] and desc_ok(m.pantalla(), 'volumen') and val_opc(m.pantalla(), 'ultimo_reset') == sino(1),
          'abajo x8: la opción elegida es Volumen (sin valor, con «Un volumen por chip»)')
v = Vigilante(m)
toca(m, 0x80)
m.correr(300_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(vol_pagina_ok(pan, [4] * 6) and m.rojas() == {FILA_CHIP[0]} and m.ppu_mask & 0x08 and 'Opciones' not in pan,
          'A sobre Volumen: la página con un volumen por chip (los seis calibrados), el primero entero en rojo, notas y ayudas')
toca(m, 0x04)
m.correr(300_000, nmi_cada=9000)
comprobar(m.rojas() == {FILA_CHIP[1]} and fila_chip(m.pantalla(), 0) == vol_txt(4, 0), 'abajo: el VRC6 elegido (su fila entera en rojo; el FDS vuelve a blanco)')
toca(m, 0x08)
m.correr(300_000, nmi_cada=9000)
toca(m, 0x08)
m.correr(300_000, nmi_cada=9000)
comprobar(m.rojas() == {FILA_CHIP[5]}, 'arriba desde el primero: da la vuelta al MMC5')
toca(m, 0x04)
m.correr(300_000, nmi_cada=9000)
comprobar(m.rojas() == {FILA_CHIP[0]}, 'abajo desde el último: da la vuelta al FDS')
for _ in range(3):
    toca(m, 0x01)
comprobar(fila_chip(m.pantalla(), 0) == vol_txt(7, 0) and fila_chip(m.pantalla(), 1) == vol_txt(4, 1), f'▶ tres veces en el FDS: +3 («{fila_chip(m.pantalla(), 0)}») y los demás no cambian')
for _ in range(3):
    toca(m, 0x01)
comprobar(fila_chip(m.pantalla(), 0) == vol_txt(8, 0), 'más ▶: se queda en +4')
m.pad = 0x02
m.correr(1_500_000, nmi_cada=9000)            # ◀ mantenido: se repite hasta -4
m.pad = 0
m.correr(30_000, nmi_cada=9000)
comprobar(fila_chip(m.pantalla(), 0) == vol_txt(0, 0), f'◀ mantenido: se repite y se queda en -4 («{fila_chip(m.pantalla(), 0)}»)')
toca(m, 0x01)                                 # FDS: -3
PASOS_CHIP = [1, 7, 0, 8, 2, 6]               # lo que se deja en cada chip: -3, +3, -4, +4, -2, +2
for c in range(1, 6):
    toca(m, 0x04)
    m.correr(300_000, nmi_cada=9000)
    for _ in range(abs(PASOS_CHIP[c] - 4)):
        toca(m, 0x01 if PASOS_CHIP[c] > 4 else 0x02)
    m.correr(30_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(vol_pagina_ok(pan, PASOS_CHIP) and m.rojas() == {FILA_CHIP[5]}, f'cada chip con su paso (-3, +3, -4, +4, -2, +2): {[fila_chip(pan, c) for c in range(6)]}')
comprobar(v.fuera == 0, f'la página de volumen escribe en la PPU solo en el VBlank (máximo {v.max_ppu} ciclos tras la NMI)')
MAX_VB_VOL = [v.max_ppu]
v.quitar()
pulsa(m, 0x40, 300_000)
pan = m.pantalla()
comprobar('Opciones' in pan and m.rojas() == ROJO_OPC['volumen'] and desc_ok(pan, 'volumen') and tx('o_vol') == fila_texto(pan, FILA_OPC['volumen']),
          'B: vuelve a las opciones con Volumen elegido (sin guardar todavía)')
comprobar(opc_vols(m) is None or opc_vols(m) != PASOS_CHIP, 'y aún no se ha guardado nada')
pulsa(m, 0x40, 300_000)
pan = m.pantalla()
def lista_y_cabecera(pan):
    return [l for l in pan.split('\n') if 3 <= int(l[:2]) <= 25]
comprobar(lista_y_cabecera(pan) == lista_y_cabecera(pan0) and cursor_en(pan, 'JUEGO') and opc_guardado(m) == 1 and opc_vols(m) == PASOS_CHIP,
          'B otra vez: vuelve a la lista igual que estaba y guarda los seis pasos (N8OP +8..+13, suma en +14) y el del FDS en +4 con su suma')
comprobar(solo_lectura(m) and m.mapper == 0xFF, 'opciones: la SD solo se lee y no se lanza nada')
ok = lanzar(m)
comprobar(ok and m.mapper == 0 and m.fpga.get(137) == 4, f'un juego sin chip (mapper 0): reg 137 = 4, el calibrado ({m.fpga.get(137)})')
ram = bytearray(m.prgram)
img_ch = bytes(m.sd.img)
for nombre, mapper, chip in CHIP_ROMS:
    r = reg137(img_ch, bytearray(ram), nombre)
    comprobar(r == PASOS_CHIP[chip], f'{nombre} (mapper {mapper}): reg 137 = {PASOS_CHIP[chip]}, el paso del {CHIPS[chip]} ({r})')
m2, ok2 = encender(img_ch, prgram=bytearray(ram))
sel_start(m2)
baja(m2, 9)
toca(m2, 0x80)
m2.correr(300_000, nmi_cada=9000)
comprobar(vol_pagina_ok(m2.pantalla(), PASOS_CHIP), 'al encender (RAM con pila): la página de volumen muestra los seis pasos guardados')
pulsa(m2, 0x10, 300_000)
pulsa(m2, 0x10, 300_000)
comprobar(cursor_en(m2.pantalla(), 'JUEGO') and 'Opciones' not in m2.pantalla(), 'Start también vuelve (de la página a las opciones y de ahí a la lista)')
comprobar(m2.fpga[143] == 26, f'al volver a la lista, la línea de información otra vez en su color (registro 143 = {m2.fpga[143]})')
ram2 = bytearray(ram)
ram2[0x10125] ^= 0xFF                         # la suma del +4 mal: nada vale
comprobar(reg137(img_ch, ram2, 'VRC6A.NES') == 4, 'suma de +4 mal: volumen calibrado en todos (reg 137 = 4)')
ram2 = bytearray(ram)
ram2[0x1012E] ^= 0xFF                         # la suma de +14 mal: vale el +4 para los seis (como un N8OP de la v1.0.0)
comprobar(reg137(img_ch, ram2, 'N163.NES') == PASOS_CHIP[0] and reg137(img_ch, ram2, 'MMC5.NES') == PASOS_CHIP[0],
          'suma de +14 mal: los seis chips toman el paso de +4 (migración de un N8OP de la v1.0.0)')
ram2 = bytearray(ram)
ram2[0x1012B] = 9                             # un paso fuera de 0-8 (con la suma al día)
ram2[0x1012E] = (0x5A + sum(ram2[0x10128:0x1012E])) & 0xFF
comprobar(reg137(img_ch, ram2, 'CINCOB.NES') == PASOS_CHIP[0], 'un paso mayor que 8: no se fía de los seis y usa el de +4')
m4, ok4 = encender(img_ch)
ir_a_nombre(m4, 'VRC6A')
ok = lanzar(m4)
comprobar(ok and m4.fpga.get(137) == 4, 'RAM a cero: volumen calibrado (reg 137 = 4)')
m = menu3(imagen3('e3frag.img', fragmentar=True), 'JUEGO.NES')
ok = lanzar(m)
m.correr(200_000, nmi_cada=9000)
comprobar(not ok and 'RBF fragmentado en la SD' in m.pantalla() and not m.fpga_cfgs[m.n_cfg:],
          'RBF fragmentado: aviso y el FPGA no se toca')

# ROMs fragmentadas en la tarjeta: la copia va por tramos de clústeres seguidos (varias lecturas múltiples)
img3f = imagen3('e3romfrag.img', fragmentar_roms=('JUEGO.NES', 'MMC3.NES', 'TRAINER.NES'))
for nombre in ('JUEGO.NES', 'MMC3.NES', 'TRAINER.NES'):
    _, prg, chr_ = dict(ROMS)[nombre]
    m = menu3(img3f, nombre)
    n18 = sum(1 for e in m.log[m.n_log:] if e[0] == 'SD_CMD18')
    c0 = m.cpu.ciclos
    ok = lanzar(m)
    n18 = sum(1 for e in m.log[m.n_log:] if e[0] == 'SD_CMD18') - n18
    comprobar(ok and bytes(m.prgrom[:len(prg)]) == prg and bytes(m.chr[:len(chr_)]) == chr_ and n18 >= 4,
              f'{nombre} fragmentada: PRG y CHR iguales, {n18} lecturas múltiples (RBF + 3 tramos de la ROM)')

# ------------------------------------------------------------------ interfaz: pantalla limpia, diagnóstico opcional, 20 filas, 30 letras
# --- de fábrica: inglés (sin N8OP) y pantalla limpia
m, ok = arrancar(img3, diag=False, idioma=0)
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
volcados_idioma = [('pantalla principal, de fábrica (inglés)', pan)]
comprobar(ok and fila_texto(pan, 2) == 'OpenFirmware N8 v' + VERSION_OS, f'título: «{fila_texto(pan, 2)}» (la versión de os/build/version.inc: {VERSION_OS})')
comprobar(fila_texto(pan, 3) == '' and fila_texto(pan, 5) == '' and 'Boot:' not in pan and 'SD:' not in pan and 'Pad' not in pan,
          'de fábrica el diagnóstico está oculto: sin «Boot:», «SD:» ni «Pad:» y las filas 3 y 5 vacías')
comprobar(fila_texto(pan, FILA_AYUDA) == tx('ayuda', 'en') == 'A open  B back  ◀▶ page', f'de fábrica, en inglés: la ayuda va en la fila 27: «{fila_texto(pan, FILA_AYUDA)}»')
comprobar(cabecera(pan) == 'Root 1/1' and cursor_en(pan, 'EDFC/') and m.rojas() == {LISTA0} and contadores(m) == (1, 0, 0)
          and estado(m, 'idioma_cargado') == 0,
          'inglés de fábrica (RAM a cero): cabecera «Root 1/1» en la fila 4, la lista desde la 6, la fila elegida en rojo')
comprobar(solo_lectura(m), 'el inglés de fábrica no escribe nada en la tarjeta (el bloque inglés va dentro de OS.BIN)')

# --- de fábrica en español: pantalla limpia
m, ok = arrancar(img3, diag=False)
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar(ok and fila_texto(pan, 2) == 'OpenFirmware N8 v' + VERSION_OS, f'título: «{fila_texto(pan, 2)}» (la versión de os/build/version.inc: {VERSION_OS})')
comprobar(fila_texto(pan, 3) == '' and fila_texto(pan, 5) == '' and 'Inicio:' not in pan and 'SD:' not in pan and 'Mando' not in pan,
          'sin diagnóstico: sin «Inicio:», «SD:» ni «Mando:» y las filas 3 y 5 vacías')
comprobar(fila_texto(pan, FILA_AYUDA) == tx('ayuda'), f'la ayuda va en la fila 27: «{fila_texto(pan, FILA_AYUDA)}»')
comprobar(cabecera(pan) == 'Raíz 1/1' and cursor_en(pan, 'EDFC/') and m.rojas() == {LISTA0} and contadores(m) == (1, 0, 0)
          and estado(m, 'idioma_cargado') == 1,
          'cabecera en la fila 4, la lista desde la 6, la fila elegida en rojo y el español en la ranura')
m.pad = 0x80 | 0x20
m.correr(60_000, nmi_cada=9000)
comprobar('Mando' not in m.pantalla(), 'sin diagnóstico el mando no se pinta')
m.pad = 0
chr_ppu = bytes(m.chr[m._chr_dir(a)] for a in range(0x2000))
chr_ref = fuentemod.chr_completo()
comprobar(chr_ppu == chr_ref and len(fuentemod.glifos()) == 1792 and len(chr_ref) == 0x2000,
          'la fuente (1792 bytes: $20-$7F de la ROM y $80-$FF del overlay de la EEPROM): subir_fuente y fuente_alta dejan en la PPU las dos tablas de patrones de chr_completo (color 1 en $0000, color 2 en $1000)')
for car in 'ãõâêôçàÂéñ¿¡€“”ß▶◀…█äöüÄÖÜèùîÉÀóƒ†‡ˆ‰˜¤¦¨¬¯¶¸':
    cod = fuentemod.codigo(car)
    comprobar(any(fila != '........' for fila in fuentemod.G[car])
              and all(bytes(m.chr[m._chr_dir(base + cod * 16 + i)] for i in range(16)) == chr_ref[base + cod * 16:base + cod * 16 + 16]
                      for base in (0, 0x1000)),
              f'glifo «{car}» (${cod:02X}) en las dos tablas de la CHR de la PPU')
comprobar(all(not any(m.chr[m._chr_dir(base + t * 16 + i)] for i in range(16)) for base in (0, 0x1000) for t in range(0x20)),
          'los tiles $00-$1F quedan vacíos en las dos tablas')
# la tercera copia (color 3: el glifo en los dos planos) en el banco siguiente al de la tabla $1000, para la línea de información
banco3 = ((m.fpga[130] + 1) & 0x7F) << 12
gl = fuentemod.glifos()
ok3 = all(bytes(m.chr[banco3 + c * 16:banco3 + c * 16 + 16]) == gl[(c - 0x20) * 8:(c - 0x20) * 8 + 8] * 2 for c in range(0x20, 0x100))
comprobar(ok3 and m.fpga[143] == 26, 'la línea de información (fila 26) en el color 3: registro 143 = 26 y la fuente en los dos planos en el banco de REG_CHR + 1')
m3, _ = arrancar(img32, diag=False)
m3.sd.__class__ = SDmuda
m3.correr(PASOS, nmi_cada=9000)
p3 = m3.pantalla()
comprobar('SD: error 01 R1=FF' in fila_texto(p3, 5) and 'Mando' not in p3 and fila_texto(p3, 3) == '',
          'tarjeta que falla, sin diagnóstico: la fila de la SD con el error aparece igual')
comprobar(estado(m3, 'idioma_cargado') == 0, 'sin tarjeta no se puede leer LANG.BIN: la ranura sigue en inglés')

# --- N8OP: el volumen vale aunque no estén las opciones; las opciones solo con su suma
def con_n8op(volumen, bits=None, suma=None, pasos=None, suma_pasos=None):
    """N8OP en el banco 8 (+4 volumen, +6 opciones, +8..+13 los seis pasos, +14 su suma) y el menú ya arrancado."""
    m, _ = arrancar(img3, diag=False, idioma=0)
    n = bytearray(b'N8OP') + bytes([volumen, (volumen + 0x5A) & 0xFF])
    if bits is not None:
        n += bytes([bits, (bits + 0xA5) & 0xFF if suma is None else suma])
    if pasos is not None:
        n += bytes(8 - len(n)) if len(n) < 8 else b''
        n += bytes(pasos) + bytes([(0x5A + sum(pasos)) & 0xFF if suma_pasos is None else suma_pasos])
    m.prgram[0x10120:0x10120 + len(n)] = n
    m.correr(PASOS, nmi_cada=9000)
    return m
vol_dir = etiquetas['vol_reg']
def vols(m):
    return list(m.ram[vol_dir:vol_dir + 6])
m = con_n8op(6)
comprobar(vols(m) == [6] * 6 and fila_texto(m.pantalla(), 3) == '', 'N8OP viejo (sin opciones): el volumen vale (6) para los seis chips y el diagnóstico queda oculto')
m = con_n8op(2, bits=0, pasos=[1, 2, 3, 4, 5, 6])
comprobar(vols(m) == [1, 2, 3, 4, 5, 6], 'N8OP con los seis pasos (+8..+13) y su suma: cada chip el suyo (el +4 no cuenta)')
m = con_n8op(2, bits=0, pasos=[1, 2, 3, 4, 5, 6], suma_pasos=0)
comprobar(vols(m) == [2] * 6, 'N8OP con la suma de los seis pasos mal: los seis toman el de +4 (migración de la v1.0.0)')
m = con_n8op(2, bits=0, pasos=[1, 2, 3, 4, 9, 6])
comprobar(vols(m) == [2] * 6, 'N8OP con un paso mayor que 8: los seis toman el de +4')
m = con_n8op(7, bits=1 | 0x10, suma=0)
comprobar(vols(m) == [7] * 6 and fila_texto(m.pantalla(), 3) == '' and fila_texto(m.pantalla(), FILA_AYUDA) == tx('ayuda', 'en'),
          'N8OP con la suma de las opciones mal: diagnóstico oculto, idioma inglés, volumen bien')
m = con_n8op(2, bits=1)
comprobar(vols(m) == [2] * 6 and 'Boot: power-on' in m.pantalla() and 'Pad:' in m.pantalla(), 'N8OP con diagnóstico = 1 y su suma: se ve (en inglés: los bits 4-5 son 0)')
m = con_n8op(3, bits=0)
comprobar(vols(m) == [3] * 6 and fila_texto(m.pantalla(), 3) == '', 'N8OP con diagnóstico = 0: oculto')
m = con_n8op(4, bits=0x30)
comprobar(estado(m, 'idioma_cargado') == 0 and fila_texto(m.pantalla(), FILA_AYUDA) == tx('ayuda', 'en'),
          'N8OP con el idioma 3 en los bits 4-5 (que no existe): inglés')
for n_, que in ((3, None), (5, None), (7, 'fuera de rango'), (4, 'con la suma mal (un OS de antes cambió las opciones)')):
    m, _ = arrancar(img3, diag=False, idioma=0)
    m.prgram[0x10120:0x10128] = b'N8OP' + bytes([4, 4 + 0x5A, 0x10, 0x10 + 0xA5])
    idi23(m.prgram, n_)
    if que and n_ < 6:
        m.prgram[0x10138] ^= 1
    m.correr(PASOS, nmi_cada=9000)
    e_ = 1 if que else n_
    comprobar(estado(m, 'idioma_cargado') == e_ and fila_texto(m.pantalla(), FILA_AYUDA) == tx('ayuda', IDIOMAS[e_]),
              f'N8OP +23 = {n_} con los bits 4-5 en español: {que + ": vale el de los bits" if que else "manda +23"} ({IDIOMAS[e_]})')

# --- la opción: Select+Start, abajo, derecha (Sí), B; sobrevive a un reset
LB = IDIOMA << 4                                  # los bits del idioma en N8OP +6
m, _ = arrancar(img3, diag=False)
m.correr(PASOS, nmi_cada=9000)
pan0 = m.pantalla()
v = Vigilante(m)
sel_start(m)
pan = m.pantalla()
comprobar('Opciones' in pan and val_opc(pan, 'diag') == sino(0) and m.rojas() == ROJO_OPC['idioma'],
          f'opciones: Diagnóstico «{val_opc(pan, "diag")}», elegido el idioma (rojo)')
toca(m, 0x04)
m.correr(150_000, nmi_cada=9000)
comprobar(m.rojas() == ROJO_OPC['diag'], 'abajo: la opción elegida (en rojo) es Diagnóstico')
toca(m, 0x01)
m.correr(60_000, nmi_cada=9000)
comprobar(val_opc(m.pantalla(), 'diag') == sino(1) and fila_texto(m.pantalla(), FILA_OPC['volumen']) == tx('o_vol'), 'derecha: Sí')
comprobar(v.fuera == 0, f'la pantalla de opciones escribe en la PPU solo en el VBlank (máximo {v.max_ppu} ciclos tras la NMI)')
v.quitar()
pulsa(m, 0x40, 400_000)
pan = m.pantalla()
comprobar('Inicio: encendido' in pan and 'SD: SDHC FAT32' in pan and 'Mando:' in pan and 'Opciones' not in pan
          and fila_texto(pan, FILA_AYUDA).startswith('Mando:') and opc_bits_guardados(m) == 1 | LB and opc_guardado(m) == 4 and opc_vols(m) == [4] * 6
          and nombres_filas(pan, 6, 25) == nombres_filas(pan0, 6, 25) and cursor_en(pan, 'EDFC/'),
          'B: el diagnóstico aparece (arranque, contadores, SD, mando en vivo), la ayuda cede la fila 27, la lista sigue igual y se guarda')
comprobar(re.search(r'010000$', fila_texto(pan, 3)) is not None, f'contadores (entradas, resets y vueltas, en hexadecimal) en las columnas 25-30: «{fila_texto(pan, 3)}»')
m.pad = 0x40                              # B: en la raíz no hace nada
m.correr(60_000, nmi_cada=9000)
m.pad = 0
comprobar('Mando: - B - - - - - -' in m.pantalla(), 'el mando en vivo')
m.cpu.reset()
m.correr(PASOS, nmi_cada=9000)
comprobar('Inicio: reset' in m.pantalla() and fila_texto(m.pantalla(), FILA_AYUDA).startswith('Mando:'), 'tras un reset el diagnóstico sigue a la vista (guardado en el banco 8)')
sel_start(m)
toca(m, 0x04)
m.correr(150_000, nmi_cada=9000)
comprobar(m.rojas() == ROJO_OPC['diag'], 'abajo: la opción elegida es Diagnóstico')
toca(m, 0x02)
m.correr(60_000, nmi_cada=9000)
pulsa(m, 0x10, 400_000)
pan = m.pantalla()
comprobar('Inicio:' not in pan and 'Mando' not in pan and fila_texto(pan, 3) == '' and fila_texto(pan, 5) == '' and opc_bits_guardados(m) == 0 | LB
          and fila_texto(pan, FILA_AYUDA) == tx('ayuda') and nombres_filas(pan, 6, 25) == nombres_filas(pan0, 6, 25),
          'izquierda en Diagnóstico y Start: otra vez oculto (y la ayuda vuelve a la fila 27)')

# ------------------------------------------------------------------ bloque 3: colores, último juego, controles, acerca de
TEMAS = {0: [0x0F, 0x30, 0x16], 1: [0x01, 0x30, 0x28], 2: [0x0F, 0x2A, 0x30], 3: [0x0F, 0x27, 0x30]}   # clásico, azul, verde, ámbar
m = con_n8op(4, bits=0x0C)
comprobar(list(m.pal[:3]) == TEMAS[3] and list(m.pal[16:19]) == TEMAS[3], f'N8OP con el tema 3 (bits 2-3): al arrancar sube la paleta ámbar ({[hex(x) for x in m.pal[:3]]})')
m = con_n8op(4, bits=0x0C, suma=0)
comprobar(list(m.pal[:3]) == TEMAS[0], 'N8OP con la suma de las opciones mal: colores de fábrica (clásico)')
m = con_n8op(5)
comprobar(list(m.pal[:3]) == TEMAS[0] and cursor_en(m.pantalla(), 'EDFC/'), 'N8OP viejo (sin opciones): clásico y último juego en Sí')

volcados_b3 = []
MAX_VB3 = []
m = opc_abre()
v = Vigilante(m)
pan = m.pantalla()
volcados_b3.append(('pantalla de opciones (de fábrica)', pan))
comprobar([fila_texto(pan, r) for r in (FILA_TIT_OPC,) + tuple(FILA_OPC[o] for o in ORDEN_OPC)] ==
          [tx('o_tit'), con_valor(tx('o_idi'), idi_txt(1)), con_valor(tx('o_dia'), sino(0)), con_valor(tx('o_col'), tema_txt(0)),
           con_valor(tx('o_ule'), sino(1)), con_valor(tx('o_ulr'), sino(1)), edf_fila(0), gg_fila(0), rst_fila(0), SS_ETQ, tx('o_vol'),
           tx('o_ctl'), tx('o_acd')]
          and val_opc(pan, 'idioma') == idi_txt(1) and val_opc(pan, 'colores') == tema_txt(0)
          and val_opc(pan, 'ultimo') == sino(1) and val_opc(pan, 'ultimo_reset') == sino(1)
          and val_opc(pan, 'diag') == sino(0)
          and m.rojas() == ROJO_OPC['idioma'] and tema(m) == TEMAS[0]
          and all(fila_texto(pan, r) == '' for r in (4, 8, 11, 15, 20, 21, 22, 23, 24)) and desc_ok(pan, 'idioma'),
          'opciones: doce opciones con sus valores (Español, Diagnóstico No, Clásico, Último juego al encender Sí y tras RESET Sí, Ocultar EDFC No, Trucos Game Genie No, RESET No, Save states No), cada valor en la fila de su etiqueta y hasta la columna 30, en cuatro grupos, Volumen, Controles y Acerca de sin valor, la primera (etiqueta y valor) en rojo y la paleta clásica')
anchos = [len(l[3:]) for l in pan.split('\n')]
comprobar(max(anchos) <= 30 + 1, f'la pantalla de opciones cabe en 30 columnas (máx. {max(anchos)})')
pila_sel = []
desc_sel = []
for o in ORDEN_OPC[1:]:
    baja(m)
    pila_sel.append(m.rojas() == ROJO_OPC[o])
    desc_sel.append(desc_ok(m.pantalla(), o))
comprobar(all(pila_sel), f'abajo recorre las ocho opciones, con la etiqueta y el valor de la elegida en rojo y las demás en blanco ({pila_sel})')
comprobar(all(desc_sel), f'y cada una enseña su descripción en la fila 25 ({desc_sel})')
baja(m)
comprobar(m.rojas() == ROJO_OPC['idioma'] and desc_ok(m.pantalla(), 'idioma'), 'abajo desde la última: da la vuelta a la primera')
baja(m, 1, 0x08)
comprobar(m.rojas() == ROJO_OPC['acerca'] and desc_ok(m.pantalla(), 'acerca'), 'arriba desde la primera: da la vuelta a la última')
baja(m, 9, 0x08)
comprobar(m.rojas() == ROJO_OPC['colores'] and desc_ok(m.pantalla(), 'colores'), 'arriba x9: Colores')
nombres = []
for esperado in (1, 2, 3, 0):
    baja(m, 1, 0x01)
    nombres.append((val_opc(m.pantalla(), 'colores'), tema(m)))
    comprobar(tema(m) == TEMAS[esperado], f'Colores ▶: «{nombres[-1][0]}» con la paleta {[hex(x) for x in tema(m)]}')
comprobar([n for n, _ in nombres] == [tema_txt(1), tema_txt(2), tema_txt(3), tema_txt(0)], f'los cuatro temas en orden y de ancho fijo ({[n for n, _ in nombres]})')
baja(m, 1, 0x02)
comprobar(val_opc(m.pantalla(), 'colores') == tema_txt(3) and tema(m) == TEMAS[3], 'Colores ◀ desde Clásico: da la vuelta a Ámbar')
baja(m, 1, 0x01)
baja(m, 1, 0x01)
comprobar(val_opc(m.pantalla(), 'colores') == tema_txt(1) and tema(m) == TEMAS[1], 'Colores: otra vez Azul (el que se guarda)')
comprobar(m.pal[3] == 0x27 and m.fpga[143] == FILA_TIT_OPC, f'Azul: la línea de información y el título de las opciones en naranja ($27: el celeste no se distinguía; {m.pal[3]:02X}) y el título (fila 3) en ese color (registro 143 = {m.fpga[143]})')
baja(m)
baja(m, 1, 0x02)
comprobar(m.rojas() == ROJO_OPC['ultimo'] and val_opc(m.pantalla(), 'ultimo') == sino(0), 'Último juego ◀: No (el valor sigue en rojo)')
baja(m, 1, 0x02)
comprobar(val_opc(m.pantalla(), 'ultimo') == sino(1), 'Último juego ◀ otra vez: Sí (cualquiera de las dos flechas cambia al otro valor)')
baja(m, 1, 0x01)
comprobar(val_opc(m.pantalla(), 'ultimo') == sino(0), 'Último juego ▶: No')
m.pad = 0x01                                         # ▶ mantenido: cambia una sola vez (las repeticiones no cuentan)
vals_ = [sino(0)]
for _ in range(40):
    m.correr(50_000, nmi_cada=9000)
    if (v_ := val_opc(m.pantalla(), 'ultimo')) != vals_[-1]:
        vals_.append(v_)
m.pad = 0
m.correr(60_000, nmi_cada=9000)
comprobar(vals_ == [sino(0), sino(1)], f'Último juego con ▶ mantenido: cambia una vez y se queda ({vals_})')
comprobar(val_opc(m.pantalla(), 'ultimo') == sino(1) and val_opc(m.pantalla(), 'ultimo_reset') == sino(1), 'Último juego ▶: Sí (y el de tras RESET no cambia)')
baja(m, 1, 0x02)
baja(m)
comprobar(m.rojas() == ROJO_OPC['ultimo_reset'] and desc_ok(m.pantalla(), 'ultimo_reset') and val_opc(m.pantalla(), 'ultimo_reset') == sino(1),
          'abajo: Último juego tras RESET (en rojo, con su descripción), todavía en Sí')
baja(m, 1, 0x02)
comprobar(val_opc(m.pantalla(), 'ultimo_reset') == sino(0) and val_opc(m.pantalla(), 'ultimo') == sino(0), 'tras RESET ◀: No (el de al encender sigue en No)')
baja(m, 1, 0x01)
comprobar(val_opc(m.pantalla(), 'ultimo_reset') == sino(1) and val_opc(m.pantalla(), 'ultimo') == sino(0), 'tras RESET ▶: Sí (sin tocar el de al encender)')
baja(m, 1, 0x02)
baja(m, 3, 0x08)
baja(m, 1, 0x01)
comprobar(m.rojas() == ROJO_OPC['diag'] and val_opc(m.pantalla(), 'diag') == sino(1) and val_opc(m.pantalla(), 'colores') == tema_txt(1)
          and val_opc(m.pantalla(), 'ultimo') == sino(0) and val_opc(m.pantalla(), 'ultimo_reset') == sino(0)
          and val_opc(m.pantalla(), 'idioma') == idi_txt(1),
          'Diagnóstico ▶: Sí; los demás valores intactos (Azul, Último al encender No, tras RESET No, Español)')
comprobar(v.fuera == 0, f'cambiar de opción y de valor escribe en la PPU solo en el VBlank (máximo {v.max_ppu} ciclos tras la NMI; límite 2270)')
MAX_VB3.append(v.max_ppu)
v.quitar()
pulsa(m, 0x40, 400_000)
comprobar(opc_bits_guardados(m) == 1 | 2 | 4 | 0x40 | LB and opc_guardado(m) == 4 and opc_vols(m) == [4] * 6 and tema(m) == TEMAS[1],
          f'B: guardado en N8OP +6 = diagnóstico | no-último al encender | azul | no-último tras RESET | español = {1 | 2 | 4 | 0x40 | LB} (guardado: {opc_bits_guardados(m)})')
comprobar('Inicio:' in m.pantalla() and tema(m) == TEMAS[1], 'la lista vuelve con el diagnóstico y los colores azules')
m.cpu.reset()
m.correr(PASOS, nmi_cada=9000)
comprobar('Inicio: reset' in m.pantalla() and tema(m) == TEMAS[1] and list(m.pal[28:31]) == TEMAS[1], 'tras un reset: diagnóstico, Azul en toda la paleta y todo sigue guardado')
sel_start(m)
pan = m.pantalla()
comprobar(val_opc(pan, 'colores') == tema_txt(1) and val_opc(pan, 'ultimo') == sino(0) and val_opc(pan, 'diag') == sino(1)
          and val_opc(pan, 'ultimo_reset') == sino(0) and val_opc(pan, 'idioma') == idi_txt(1),
          'al reabrir las opciones tras el reset, los valores guardados (con el idioma)')
pulsa(m, 0x40, 300_000)

# último juego al encender = No: la raíz con el cursor arriba; la vuelta de un juego sigue poniendo el cursor sobre él
m, _ = arrancar(img3, diag=False)
m.correr(PASOS, nmi_cada=9000)
ir_a_nombre(m, 'JUEGO')
sel_start(m)
baja(m, 3)
baja(m, 1, 0x02)
pulsa(m, 0x10, 300_000)
ok = lanzar(m)
comprobar(ok and opc_bits_guardados(m) == 2 | LB, 'Último juego al encender = No (N8OP +6 = 2 | idioma) y el juego se lanza')
ram = bytearray(m.prgram)
ram_si = bytearray(ram)
ram_si[0x10126] = LB
ram_si[0x10127] = (LB + 0xA5) & 0xFF
m2, _ = encender(bytes(m.sd.img), prgram=ram)
pan = m2.pantalla()
comprobar(cabecera(pan) == 'Raíz 1/1' and cursor_en(pan, 'EDFC/'), 'al encender con Último = No: la raíz con el cursor arriba, aunque haya un último juego')
m3, _ = encender(bytes(m.sd.img), prgram=ram_si)
comprobar(cursor_en(m3.pantalla(), 'JUEGO'), 'con Último = Sí (mismo N8OP con el bit a 0): el cursor sobre el último juego')
pan = volver(m)
comprobar(cursor_en(pan, 'JUEGO') and opc_bits_guardados(m) == 2 | LB, 'Último al encender = No: la vuelta de un juego sigue poniendo el cursor sobre él (es el ajuste de tras RESET el que manda)')

# último juego tras RESET = No: la vuelta de un juego abre la raíz con el cursor arriba (los dos ajustes son independientes)
LB6 = LB | 0x40
def n8op_bits(m, bits):
    m.prgram[0x10126:0x10128] = bytes([bits, (bits + 0xA5) & 0xFF])
def con_bits(img, bits):
    m, _ = arrancar(img, diag=False)
    n8op_bits(m, bits)
    m.correr(PASOS, nmi_cada=9000)
    return m
def juego_en_subcarpeta(m):
    ir_a_nombre(m, 'Juegos/')
    pulsa(m, 0x80, 2_000_000)
    pulsa(m, 0x80, 1_000_000)
    ir_a_nombre(m, 'Súper Prueba ñ (España)')
    return lanzar(m)
SUB = 'Súper Prueba ñ (España)'
m = con_bits(img4, LB6)
ok = juego_en_subcarpeta(m)
ram = bytearray(m.prgram)
img_b6 = bytes(m.sd.img)
pan = volver(m)
comprobar(ok and cabecera(pan) == 'Raíz 1/1' and cursor_en(pan, 'EDFC/') and contadores(m)[2] == 1 and estado(m, 'en_juego') == 0,
          'tras RESET = No (bit 6): la vuelta de un juego de una subcarpeta abre la raíz con el cursor arriba')
comprobar(leer_archivo(m, 'EDFC/SAVE/Súper Prueba ñ (España).srm') == bytes([0xFF]) * 8192 and fsck(m) == [],
          'y la partida del juego se guarda igual (eso no cambia)')
m2, _ = encender(img_b6, prgram=bytearray(ram))
comprobar(cabecera(m2.pantalla()) == 'Mapper 4 (MMC3) 1/1' and cursor_en(m2.pantalla(), SUB),
          'con bit 6 y el bit 1 a 0: al encender sigue abriendo el último juego (son independientes)')
ram_ab = bytearray(ram)
ram_ab[0x10126] = LB6 | 2
ram_ab[0x10127] = ((LB6 | 2) + 0xA5) & 0xFF
m3, _ = encender(img_b6, prgram=ram_ab)
comprobar(cabecera(m3.pantalla()) == 'Raíz 1/1' and cursor_en(m3.pantalla(), 'EDFC/'), 'con los dos bits (no al encender y no tras RESET): al encender abre la raíz')
m = con_bits(img4, LB | 2)
ok = juego_en_subcarpeta(m)
pan = volver(m)
comprobar(ok and cabecera(pan) == 'Mapper 4 (MMC3) 1/1' and cursor_en(pan, SUB),
          'solo el bit 1 (no al encender): la vuelta de un juego sigue poniendo el cursor sobre él, en su subcarpeta')
m = con_bits(img4, LB)
ok = juego_en_subcarpeta(m)
pan = volver(m)
comprobar(ok and cabecera(pan) == 'Mapper 4 (MMC3) 1/1' and cursor_en(pan, SUB), 'de fábrica (los dos a 0): la vuelta abre la subcarpeta con el cursor sobre el juego')
# vuelta de un juego en la raíz con el bit 6: el cursor arriba, no sobre el juego; con 0, sobre el juego
m = con_bits(img3, LB6)
ir_a_nombre(m, 'JUEGO')
ok = lanzar(m)
pan = volver(m)
comprobar(ok and cursor_en(pan, 'EDFC/') and cabecera(pan) == 'Raíz 1/1', 'bit 6 en la raíz: la vuelta pone el cursor arriba (EDFC/), no sobre el juego')

# Controles y Acerca de
CONTROLES = {FILA_TIT_OPC: tx('o_ctl'), 6: tx('c_l'), 7: tx('c1'), 8: tx('c2'), 9: tx('c3'), 10: tx('c4'), 11: tx('c5'), 12: tx('c6'), 13: tx('c11'),
             14: tx('c_j'), 15: tx('c7'), 16: tx('c8'), 17: tx('c9'), 18: tx('c10'), 27: tx('c_v')}
ACERCA = {FILA_TIT_OPC: tx('d_tit'), 6: 'OpenFirmware N8 v' + VERSION_OS, 7: tx('d1'), 8: tx('d2'), 10: tx('d3'), 11: 'Luisk Aycardi', 12: tx('d4'),
          14: tx('d5'), 15: 'github.com/LuiskAycardi/', 16: 'OpenFirmware-EverDrive-N8-', 17: 'ChinaVersion', 19: tx('d6'),
          20: 'ko-fi.com/luiskaycardi', 27: tx('c_v')}
def pagina(pan):
    return {int(l[:2]): l[3:].strip() for l in pan.split('\n') if int(l[:2]) != 2}
m = opc_abre()
v = Vigilante(m)
toca(m, 0x80)
m.correr(300_000, nmi_cada=9000)
comprobar('Opciones' in m.pantalla() and m.rojas() == ROJO_OPC['idioma'], 'A sobre el idioma no hace nada (sigue en las opciones)')
for sel, nombre, texto, tecla in ((10, 'Controles', CONTROLES, 0x80), (11, 'Acerca de', ACERCA, 0x80)):
    m.pad = 0
    pan0 = m.pantalla()
    baja(m, 10 if sel == 10 else 1)
    toca(m, tecla)
    m.correr(300_000, nmi_cada=9000)
    pan = m.pantalla()
    volcados_b3.append((f'página {nombre}', pan))
    comprobar(pagina(pan) == texto and m.ppu_mask & 0x08, f'A sobre «{nombre}»: la página con el texto exacto y la pantalla encendida')
    comprobar(all(len(t) <= 30 for t in texto.values()) and not m.rojas() and not any(len(l[3:]) > 31 for l in pan.split('\n')),
              f'«{nombre}»: todas las líneas caben en 30 columnas, sin rojo')
    pulsa(m, 0x40, 300_000)
    pan = m.pantalla()
    comprobar('Opciones' in pan and m.rojas() == ROJO_OPC['controles' if sel == 10 else 'acerca'] and tx('o_vol') in pan,
              f'B: vuelve a las opciones con «{nombre}» elegida')
toca(m, 0x08)
m.correr(150_000, nmi_cada=9000)
toca(m, 0x01)
m.correr(300_000, nmi_cada=9000)
comprobar(pagina(m.pantalla()) == CONTROLES, '▶ sobre Controles también abre la página')
pulsa(m, 0x10, 300_000)
comprobar('Opciones' in m.pantalla() and m.rojas() == ROJO_OPC['controles'], 'Start vuelve a las opciones')
toca(m, 0x01)
m.correr(300_000, nmi_cada=9000)
pulsa(m, 0x80, 300_000)
comprobar('Opciones' in m.pantalla() and m.rojas() == ROJO_OPC['controles'], 'A también vuelve (y no la abre otra vez)')
comprobar(v.fuera == 0, f'abrir y cerrar las páginas deja las escrituras con la pantalla encendida dentro del VBlank (máximo {v.max_ppu} ciclos)')
MAX_VB3.append(v.max_ppu)
v.quitar()
pulsa(m, 0x40, 400_000)
comprobar('Opciones' not in m.pantalla() and cursor_en(m.pantalla(), 'EDFC/'), 'tras Controles y Acerca de, B guarda y vuelve a la lista')

# --- 20 filas por página y nombres de 30 letras, con los bloques de 16 de la caché
LETRAS = [(f'{chr(65 + i // 3)}{i % 3}.NES', 16 + i) for i in range(66)]            # A0 ... V2
m, _ = arrancar(imagen('letras.img', 32, True, LETRAS), diag=False)
m.correr(PASOS + 1_500_000, nmi_cada=9000)
pan = m.pantalla()
filas = [int(l[:2]) for l in pan.split('\n') if LISTA0 <= int(l[:2]) <= LISTA1]
comprobar(cabecera(pan) == 'Raíz 1/4' and filas == list(range(LISTA0, LISTA1 + 1)) and len(lista(pan)) == FILAS
          and lista(pan)[:3] == ['EDFC/', 'PRUEBAS/', 'A0'] and lista(pan)[-1] == 'F2',
          f'20 filas (6-25), 68 entradas = 4 páginas de 20: «{lista(pan)[-1]}» al final de la primera')
ir_a_nombre(m, 'M1')
con_select(m, 0x02)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Raíz 2/4' and cursor_en(pan, 'M0') and m.rojas() == {LISTA0 + 18},
          'Select+izquierda en «M1»: al principio de la M (puesto 38: página 2, fila 18)')
con_select(m, 0x02)
comprobar(cursor_en(m.pantalla(), 'L0') and cabecera(m.pantalla()) == 'Raíz 2/4', 'otra vez: «L0» (puesto 35)')
ir_a_nombre(m, 'S2')
con_select(m, 0x01)
comprobar(cursor_en(m.pantalla(), 'T0') and cabecera(m.pantalla()) == 'Raíz 3/4', 'Select+derecha en «S2»: «T0» (puesto 59, última fila de la página 3)')
con_select(m, 0x01)
comprobar(cursor_en(m.pantalla(), 'U0') and cabecera(m.pantalla()) == 'Raíz 4/4', 'y otra vez: «U0» (puesto 62, página 4)')
comprobar(solo_lectura(m), 'saltos por letra: solo lectura')

VER_EXT[0] = True                                       # hasta el bloque 2: los nombres tal cual salen en pantalla
L30 = 'A' * 10 + 'b' * 16 + '.nes'                 # (con la extensión: es lo que se ve)
L31 = 'C' * 10 + 'd' * 17 + '.nes'
L40 = 'E' * 10 + 'f' * 26 + '.nes'
m, _ = arrancar(imagen('largos.img', 32, True, [(L30, 16), (L31, 17), (L40, 18), ('Corto.nes', 19)]), diag=False)
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
nombres = lista(pan)
comprobar(L30 in nombres and (L31[:29] + '…') in nombres and (L40[:29] + '…') in nombres and 'Corto.nes' in nombres,
          f'nombre de 30 letras entero; con 31 o más, 29 y «…»: {nombres[2:]}')
fila30 = next(i for i, (r, tx) in enumerate(filas_pan(pan, LISTA0, LISTA1)) if tx.strip() == L30)
dir_nt = (LISTA0 + fila30) * 32
comprobar(bytes(m.nt[dir_nt:dir_nt + 32]) == b' ' + L30.encode() + b' ', 'el nombre de 30 letras ocupa las columnas 1-30 de la nametable (la 0 y la 31, en blanco)')

# --- sin parpadeo y dentro del VBlank: cambiar de carpeta, de página y mover el cursor
def vigilado(img, diag):
    m, _ = arrancar(img, diag=diag)
    m.correr(PASOS, nmi_cada=9000)
    return m, Vigilante(m)
for diag in (False, True):
    m, v = vigilado(img4, diag)
    ir_a_nombre(m, 'Juegos/')
    pulsa(m, 0x80, 2_000_000)                   # entra en Juegos (42 entradas)
    comprobar(cabecera(m.pantalla()) == 'Juegos 1/3', f'(diag={diag}) entra en Juegos')
    for _ in range(4):
        toca(m, 0x04)
    pulsa(m, 0x01)
    pulsa(m, 0x01)
    for _ in range(3):
        toca(m, 0x08)
    m.correr(150_000, nmi_cada=9000)
    pulsa(m, 0x40, 2_000_000)                   # B: a la raíz
    comprobar(cabecera(m.pantalla()) == 'Raíz 1/1', f'(diag={diag}) B: la raíz')
    m.pad = 0x04
    m.correr(30 * 9000, nmi_cada=9000)          # abajo mantenido
    m.pad = 0
    m.correr(150_000, nmi_cada=9000)
    comprobar(v.apaga == 0, f'(diag={diag}) cambiar de carpeta, de página y mover el cursor no apagan la pantalla (escrituras a PPUMASK: {len(v.mask)}, apagan: {v.apaga})')
    comprobar(v.fuera == 0, f'(diag={diag}) toda escritura a la PPU con la pantalla encendida cae dentro del VBlank: como mucho {v.max_ppu} ciclos tras la NMI (límite 2270)')
    v.quitar()

# un mensaje con la pantalla encendida (sin parpadeo): demasiadas carpetas
img_prof = imagen('prof.img', 32, True, [])
dest_prof = f'{img_prof}@@{8192 * 512}'
subprocess.run(['mmd', '-i', dest_prof] + ['::' + '/'.join(f'd{j}' for j in range(1, i + 1)) for i in range(1, 10)], check=True)
m, _ = arrancar(img_prof, diag=False)
m.correr(PASOS, nmi_cada=9000)
v = Vigilante(m)
for _ in range(8):
    pulsa(m, 0x80, 700_000)
comprobar(cabecera(m.pantalla()) == 'd8 1/1' and cursor_en(m.pantalla(), 'd9/'), f'8 carpetas dentro: «{cabecera(m.pantalla())}»')
pulsa(m, 0x80, 700_000)
pan = m.pantalla()
comprobar(fila_texto(pan, FILA_INFO) == tx('m9') and cabecera(pan) == 'd8 1/1' and cursor_en(pan, 'd9/') and v.apaga == 0 and v.fuera == 0,
          f'la novena: «{fila_texto(pan, FILA_INFO)}» en la fila 26, sin apagar la pantalla (apagones: {v.apaga}) y dentro del VBlank (máximo {v.max_ppu} ciclos)')
toca(m, 0x08)
m.correr(300_000, nmi_cada=9000)
comprobar(fila_texto(m.pantalla(), FILA_INFO) in ('', tx('m9')) and v.apaga == 0, 'y el menú sigue vivo')
v.quitar()

# ------------------------------------------------------------------ nombre largo que se desplaza en la fila elegida
N40 = 'E' * 10 + 'f' * 26 + '.nes'                         # 40 letras con la extensión (el resto de la fila lleva «…»)
N30 = 'A' * 10 + 'b' * 16 + '.nes'                         # 30 letras con la extensión: cabe entero
N34 = 'A' * 10 + 'b' * 20 + '.nes'                         # 30 letras sin la extensión, 34 con ella: se desplaza
FOLD = 'Carpeta con un nombre muy largo para la prueba'      # 46 letras: «/» al final
N40v, N34v, FOLDv = N40[:29] + '…', N34[:29] + '…', FOLD[:29] + '/'
CORTOS = [f'Z{i:02d}.nes' for i in range(25)]                # que haya dos páginas
img_sc = imagen('scroll.img', 32, True, [(N40, 16), (N30, 17), (N34, 19), ('Corto.nes', 18)] + [(n, 20) for n in CORTOS])
subprocess.run(['mmd', '-i', f'{img_sc}@@{8192 * 512}', f'::{FOLD}'], check=True)
MAX_VB_ESC = []
def roja(pan):
    """El texto (desde la columna 1) de la fila elegida de la lista, o None si no hay una sola."""
    r = [t[1:] for r_, t in filas_pan(pan, LISTA0, LISTA1) if r_]
    return r[0] if len(r) == 1 else None
def fotograma(m, n=1):
    for _ in range(n):
        m.correr(9000, nmi_cada=9000)
def traza(m, fotogramas):
    """Fotograma a fotograma: [(fotograma, texto de la fila roja)] cada vez que cambia."""
    cambios = [(0, roja(m.pantalla()))]
    for f in range(1, fotogramas + 1):
        fotograma(m)
        r = roja(m.pantalla())
        if r != cambios[-1][1]:
            cambios.append((f, r))
    return cambios
def ir_quieto(m, texto):
    """ir_a_nombre, esperando antes a que la fila elegida esté como siempre (desplazada no se reconoce)."""
    for _ in range(400):
        pan = m.pantalla()
        if roja(pan) in lista(pan):
            break
        fotograma(m)
    return ir_a_nombre(m, texto)
def ventanas(nombre, inicial):
    """Lo que se ve en cada paso del desplazamiento: la fila de siempre y las ventanas de 30 letras hasta el final (sin los
    espacios del final, que m.pantalla() quita)."""
    return [inicial] + [nombre[k:k + 30].rstrip() for k in range(1, len(nombre) - 30 + 1)]
for diag in (False, True):
    m, _ = arrancar(img_sc, diag=diag)
    m.correr(PASOS, nmi_cada=9000)
    ir_a_nombre(m, N40v)
    v = Vigilante(m)
    fotograma(m, 15)                                      # (la información del juego sale a los 12 fotogramas quieto)
    info = fila_texto(m.pantalla(), FILA_INFO)
    tr = traza(m, 380)
    lect = len(m.sd.lecturas)
    esperado = ventanas(N40, N40v)
    # primer ciclo: la fila de siempre, 10 ventanas, y la vuelta a la fila de siempre
    textos = [r for _, r in tr]
    comprobar(textos[:len(esperado) + 1] == esperado + [N40v] and tr[0][1] == N40v,
              f'(diag={diag}) nombre de 40 letras: se desplaza una letra cada vez hasta ver el final («{esperado[-1]}») y vuelve a empezar: {textos[:4]}...')
    pasos = [tr[k + 1][0] - tr[k][0] for k in range(1, len(esperado) - 1)]
    comprobar(30 <= tr[1][0] <= 90 and all(7 <= d <= 9 for d in pasos),
              f'(diag={diag}) tras casi 1 s quieto empieza (primer paso en el fotograma {tr[1][0]} desde que se mira) y avanza cada 8 fotogramas ({pasos})')
    final = tr[len(esperado) - 1][0], tr[len(esperado)][0]
    comprobar(80 <= final[1] - final[0] <= 100, f'(diag={diag}) con el final a la vista se queda unos 1,5 s ({final[1] - final[0]} fotogramas) y vuelve al principio')
    comprobar(len(tr) > len(esperado) + 1 and tr[len(esperado) + 1][1] == esperado[1] and 50 <= tr[len(esperado) + 1][0] - tr[len(esperado)][0] <= 70,
              f'(diag={diag}) y repite mientras el cursor siga ahí (segundo ciclo tras {tr[len(esperado) + 1][0] - tr[len(esperado)][0] if len(tr) > len(esperado) + 1 else "-"} fotogramas)')
    comprobar(fila_texto(m.pantalla(), FILA_INFO) == '' and info != '',
              f'(diag={diag}) la información (fila 26) se borra a los 3 s aunque el nombre se siga moviendo («{info}»)')
    # las lecturas de la SD solo son las del cursor quieto (mostrar_info), ninguna por paso
    l1 = len(m.sd.lecturas)
    fotograma(m, 200)
    comprobar(len(m.sd.lecturas) == l1 and solo_lectura(m), f'(diag={diag}) desplazar no lee la tarjeta ni escribe en ella')
    comprobar(v.fuera == 0 and v.max_ppu < 2000, f'(diag={diag}) el desplazamiento escribe en la PPU solo en el VBlank y dentro del presupuesto (máximo {v.max_ppu} ciclos tras la NMI)')
    MAX_VB_ESC.append(v.max_ppu)
    comprobar(v.apaga == 0, f'(diag={diag}) y no apaga la pantalla')
    v.quitar()

m, _ = arrancar(img_sc, diag=False)
m.correr(PASOS, nmi_cada=9000)
ir_quieto(m, N30)
tr = traza(m, 300)
comprobar(len(tr) == 1 and tr[0][1] == N30, 'un nombre de 30 letras (con la extensión) cabe entero: la fila no se mueve nunca')
ir_quieto(m, 'Corto.nes')
tr = traza(m, 300)
comprobar(len(tr) == 1 and tr[0][1] == 'Corto.nes', 'un nombre corto tampoco')
# 30 letras sin la extensión, 34 con ella: la extensión cuenta, así que se desplaza hasta verla entera
ir_quieto(m, N34v)
tr = traza(m, 200)
esperado = ventanas(N34, N34v)
comprobar([r for _, r in tr][:len(esperado)] == esperado and esperado[-1].endswith('.nes'),
          f'un nombre de 30 letras que con «.nes» pasa de 30 se desplaza hasta ver la extensión («{esperado[-1]}»)')
ir_quieto(m, 'EDFC/')
tr = traza(m, 200)
comprobar(len(tr) == 1 and tr[0][1] == 'EDFC/', 'ni una carpeta de nombre corto')
# la carpeta de nombre largo: la «/» va con el nombre y se ve al final
ir_quieto(m, FOLDv)
tr = traza(m, 400)
esperado = ventanas(FOLD + '/', FOLDv)
comprobar([r for _, r in tr][:len(esperado) + 1] == esperado + [FOLDv] and esperado[-1].endswith('/'),
          f'una carpeta de nombre largo se desplaza igual y acaba en «{esperado[-1]}» (con su «/»)')
# mover el cursor a mitad del desplazamiento: la fila vuelve a su texto de siempre y la nueva no se mueve
ir_quieto(m, N40v)
fotograma(m, 130)
r = roja(m.pantalla())
comprobar(r in ventanas(N40, N40v)[1:], f'a mitad del desplazamiento («{r}»)...')
toca(m, 0x08)
fotograma(m, 8)
pan = m.pantalla()
filas_n40 = [t[1:] for _, t in filas_pan(pan, LISTA0, LISTA1)]
comprobar(N40v in filas_n40 and roja(pan) != N40v, '...mover el cursor: la fila vieja se repinta con su «…» (y deja de estar en rojo)')
tr = traza(m, 200)
comprobar(len(tr) == 1 and N40v in [t[1:] for _, t in filas_pan(m.pantalla(), LISTA0, LISTA1)], 'la fila vieja no vuelve a moverse y la nueva (más corta) tampoco')
# cambio de página a mitad del desplazamiento
ir_quieto(m, N40v)
fotograma(m, 130)
comprobar(roja(m.pantalla()) in ventanas(N40, N40v)[1:], 'a mitad del desplazamiento otra vez')
pulsa(m, 0x01, 300_000)
fotograma(m, 150)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Raíz 2/2' and roja(pan) == lista(pan)[next(i for i, (r_, _) in enumerate(filas_pan(pan, LISTA0, LISTA1)) if r_)] and roja(pan) not in ventanas(N40, N40v),
          f'cambiar de página lo para: la fila elegida es la de la página nueva («{roja(pan)}») y nada de la anterior se queda a medias')
# arriba en la primera fila, con su nombre largo desplazándose: la página anterior (la última, que da la vuelta) con el cursor en su
# última fila; el desplazamiento no se queda a medias, la fila roja y la información van con la nueva
pulsa(m, 0x02, 300_000)
ir_quieto(m, FOLDv)
fotograma(m, 130)
comprobar(roja(m.pantalla()) in ventanas(FOLD + '/', FOLDv)[1:] and cabecera(m.pantalla()) == 'Raíz 1/2', 'la primera fila (una carpeta de nombre largo) se está desplazando')
pulsa(m, 0x08, 300_000)
fotograma(m, 150)
pan = m.pantalla()
n2 = len(lista(pan))
comprobar(cabecera(pan) == 'Raíz 2/2' and roja(pan) == lista(pan)[-1] and m.rojas() == {LISTA0 + n2 - 1} and FOLDv not in lista(pan)
          and fila_texto(pan, FILA_INFO) != '', f'arriba en la primera fila: la página 2 (da la vuelta) con el cursor en su última fila, la {n2}.ª («{roja(pan)}») y su información')
tr = traza(m, 150)
comprobar(len(tr) == 1, 'y la fila roja nueva (corta) no se mueve')
pulsa(m, 0x04, 300_000)
fotograma(m, 20)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Raíz 1/2' and m.rojas() == {LISTA0} and roja(pan) in ventanas(FOLD + '/', FOLDv) and len(lista(pan)) == 20,
          'abajo en la última fila de la última página: la página 1 con el cursor en la primera fila (la carpeta de nombre largo)')
# mantener abajo (se repite cada 4 fotogramas) atravesando páginas, con el VBlank vigilado
m, v = vigilado(img4, False)
ir_a_nombre(m, 'Juegos/')
pulsa(m, 0x80, 2_000_000)
m.pad = 0x04
m.correr(200 * 9000, nmi_cada=9000)
m.pad = 0
m.correr(400_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(len(m.rojas()) == 1 and cabecera(pan).startswith('Juegos ') and roja(pan) in lista(pan) and v.fuera == 0 and v.apaga == 0,
          f'mantener abajo 200 fotogramas atraviesa las páginas (ahora «{cabecera(pan)}», cursor «{roja(pan)}») sin salirse del VBlank ni apagar la pantalla')
m.pad = 0x08
m.correr(200 * 9000, nmi_cada=9000)
m.pad = 0
m.correr(400_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(len(m.rojas()) == 1 and cabecera(pan).startswith('Juegos ') and roja(pan) in lista(pan) and v.fuera == 0 and v.apaga == 0,
          f'mantener arriba 200 fotogramas también (ahora «{cabecera(pan)}», cursor «{roja(pan)}»)')
v.quitar()
# carpeta de una sola página: abajo en la última fila va a la primera y arriba en la primera, a la última (sin leer otra página)
m, _ = arrancar(img3, diag=False)
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
n1 = len(lista(pan))
l0 = len(m.sd.lecturas)
toca(m, 0x08)
m.correr(150_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(m.rojas() == {LISTA0 + n1 - 1} and cabecera(pan).endswith('1/1') and len(lista(pan)) == n1 and len(m.sd.lecturas) - l0 < 40,
          f'una sola página: arriba en la primera fila va a la última ({n1}.ª, «{roja(pan)}»)')
toca(m, 0x04)
m.correr(150_000, nmi_cada=9000)
comprobar(m.rojas() == {LISTA0}, 'una sola página: abajo en la última fila va a la primera')
for _ in range(2 * n1):
    toca(m, 0x04)
m.correr(150_000, nmi_cada=9000)
comprobar(m.rojas() == {LISTA0}, f'y dar dos vueltas enteras abajo deja el cursor donde estaba')
# abrir las opciones lo para: al volver, la fila está como siempre
m, _ = arrancar(img_sc, diag=False)
m.correr(PASOS, nmi_cada=9000)
pulsa(m, 0x02, 300_000)
ir_quieto(m, N40v)
fotograma(m, 130)
comprobar(roja(m.pantalla()) in ventanas(N40, N40v)[1:], 'a mitad del desplazamiento una tercera vez')
sel_start(m)
pulsa(m, 0x40, 400_000)
pan = m.pantalla()
comprobar('Opciones' not in pan and roja(pan) == N40v, f'abrir las opciones y volver: la fila elegida está como siempre («{roja(pan)}»)')
# un mensaje en las filas 26-27 (A sobre algo que no es una ROM): se queda como está y el nombre ya no se mueve (el lanzador
# fallido vuelve a leer la página)
ir_quieto(m, N40v)
fotograma(m, 130)
lanzar(m)
fotograma(m, 20)
msj = (fila_texto(m.pantalla(), FILA_INFO), fila_texto(m.pantalla(), FILA_AYUDA))
tr = traza(m, 200)
comprobar(msj == (tx('m1'), tx('a1')) and (fila_texto(m.pantalla(), FILA_INFO), fila_texto(m.pantalla(), FILA_AYUDA)) == msj
          and len(tr) == 1 and roja(m.pantalla()) == N40v,
          f'un mensaje en las filas 26-27 («{msj[0]}» con su ayuda) no cambia mientras el cursor no se mueve, y la fila elegida queda como siempre')

VER_EXT[0] = False

# ------------------------------------------------------------------ interfaz, bloque 2: ayuda de los errores y avisos que se van solos
AYUDA_FIJA = tx('ayuda')
AYUDAS = {n: (tx(f'm{n}'), tx(f'a{n}') if f'a{n}' in TEXTOS else None) for n in range(1, 27)}   # (texto del mensaje, ayuda de la fila 27)

# Los textos del OS: cada idioma de LANG.BIN y el inglés de la ranura de OS.BIN contra textos.json, id por id
os_bin = pathlib.Path(RUTA_OS).read_bytes()
lang_bin = pathlib.Path(RUTA_LANG).read_bytes()
ids_inc = {}
for linea in (pathlib.Path(RUTA_OS).parent / 'textos_ids.inc').read_text().split('\n'):
    m_ = re.match(r'(\w+)\s*=\s*(\$?[0-9A-Fa-f]+)', linea)
    if m_:
        ids_inc[m_.group(1)[2:] if m_.group(1).startswith('T_') else m_.group(1)] = int(m_.group(2).lstrip('$'), 16 if '$' in m_.group(2) else 10)
CARS = {i: fuentemod.caracteres(i) for i in IDIOMAS}
def decodifica(bloque, desp, idioma='en'):
    p_ = int.from_bytes(bloque[desp:desp + 2], 'little')
    return ''.join(CARS[idioma][c] for c in bloque[p_:bloque.index(0, p_)])
TAM_B, SEC_B = int(ids_inc['IDIOMA_TAM']), int(ids_inc['IDIOMA_SEC'])
bloques = [lang_bin[512 + i * SEC_B * 512:512 + i * SEC_B * 512 + TAM_B] for i in range(7)]
ranura = 0x6000 + etiquetas['ranura'] - 0x8000          # OS.BIN: 24 KiB de overlays y la imagen de 32 KiB
cab = lang_bin[:512]
comprobar(cab[:4] == b'N8LG' and cab[4] == 3 and cab[5] == 7 and cab[8] | cab[9] << 8 == TAM_B and cab[10] == SEC_B
          and all(sum(bloques[i]) & 0xFFFF == cab[12 + 2 * i] | cab[13 + 2 * i] << 8 for i in range(7)) and len(lang_bin) == 512 * (1 + 7 * SEC_B + 4 * 7 + 3 * 3),
          f'LANG.BIN: cabecera N8LG, formato 3, 7 idiomas, bloques de {TAM_B} bytes ({SEC_B} sectores), sumas y tamaño ({len(lang_bin)} bytes)')
comprobar(os_bin[ranura:ranura + TAM_B] == bloques[0], 'la ranura de OS.BIN es el bloque inglés de LANG.BIN')
for i_, idioma in enumerate(IDIOMAS):
    mal = [t for t, e in TEXTOS.items() if decodifica(bloques[i_], ids_inc[t.upper()], idioma) != e[idioma]]
    comprobar(not mal, f'LANG.BIN ({idioma}): los {len(TEXTOS)} textos son los de textos.json ({mal[:3]})')
    anchos = [(t, len(e[idioma]), e['max']) for t, e in TEXTOS.items() if len(e[idioma]) > e['max']]
    comprobar(not anchos, f'({idioma}) todos los textos caben en sus columnas ({anchos[:3]})')
comprobar(all(len(tx(f'a{n}', i_)) <= 30 for n in range(1, 27) if f'a{n}' in TEXTOS for i_ in IDIOMAS)
          and max(len(tx(f'a{n}', i_)) for n in range(1, 27) if f'a{n}' in TEXTOS for i_ in IDIOMAS) <= 30,
          'las ayudas caben en 30 columnas en los siete idiomas')
import ss_textos as sst  # noqa: E402
for i_, idioma in enumerate(IDIOMAS):       # los textos de los save states, un sector por idioma detrás de los bloques
    sec_ = lang_bin[(ids_inc['LG_SS'] + i_) * 512:][:512]
    comprobar(sec_[0] == 2 * len(sst.TEXTOS) and [decodifica(sec_, 2 * k, idioma) for k in range(len(sst.TEXTOS))] == [t_[1 + i_] for t_ in sst.TEXTOS],
              f'LANG.BIN ({idioma}): los {len(sst.TEXTOS)} textos de los save states en su sector')
    sec_ = lang_bin[(ids_inc['LG_OPC'] + i_) * 512:][:512]
    comprobar(decodifica(sec_, 0, idioma) == RST_ETQ[idioma] and (decodifica(sec_, 36, idioma), decodifica(sec_, 38, idioma)) == EDF_TXT[idioma]
              and decodifica(sec_, 40, idioma) == NOMBRES_IDI[i_], f'LANG.BIN ({idioma}): los textos de Opciones y «{NOMBRES_IDI[i_]}»')
for i_, f_ in enumerate(fuentemod.FUENTES):
    comprobar(lang_bin[(ids_inc['LG_FTE'] + 3 * i_) * 512:][:1024 + 137] == fuentemod.glifos(f_)[768:] + fuentemod.tabla_nombres(f_), f'LANG.BIN: la fuente {f_} y su tabla de nombres')
comprobar(all(decodifica(bloques[1], ids_inc['A0'] + 2 * n) == '' for n in (15, 24)) and decodifica(bloques[0], ids_inc['M0']) == '',
          'los avisos 15 y 24 no tienen ayuda (texto vacío en la tabla)')
# el generador rechaza lo que no cabe y lo que no está en la fuente
for nombre_, cambio in (('texto largo', lambda e: e.__setitem__('pt', 'x' * (e['max'] + 1))), ('carácter que no existe', lambda e: e.__setitem__('es', 'Ω'))):
    malo = json.loads((RAIZ / 'os/textos.json').read_text(encoding='utf-8'))
    cambio(malo[5])
    (t / 'malo.json').write_text(json.dumps(malo, ensure_ascii=False), encoding='utf-8')
    r_ = subprocess.run([sys.executable, '-I', str(RAIZ / 'os/herramientas/textos.py'), str(t / 'malo.json'), str(t / 'salida_mala')],
                        capture_output=True, text=True)
    comprobar(r_.returncode != 0 and 'no es válido' in r_.stderr, f'el generador de textos rechaza un {nombre_}')

MAX_VB = []
def esperar(m, fotogramas):
    for _ in range(fotogramas):
        m.correr(9000, nmi_cada=9000)

def hasta_texto(m, texto, maximo=400):
    """Corre fotograma a fotograma hasta que `texto` está en la pantalla (para ver un aviso desde que sale)."""
    for _ in range(maximo):
        m.correr(9000, nmi_cada=9000)
        if texto in m.pantalla():
            return True
    return False

def fila27_normal(pan, diag):
    f = fila_texto(pan, FILA_AYUDA)
    return f.startswith('Mando:') if diag else f == AYUDA_FIJA

def menu_diag(img, nombre, diag):
    m, _ = arrancar(img, diag=diag)
    m.correr(PASOS, nmi_cada=9000)
    ir_a_nombre(m, visto(nombre))
    m.n_cfg = len(m.fpga_cfgs)
    return m

volcados = []
for diag in (False, True):
    for nombre, num, extra in (('NOTAS.TXT', 1, ''), ('SINRBF.NES', 4, '65'), ('FALTA.NES', 5, '101')):
        m = menu_diag(img3, nombre, diag)
        v = Vigilante(m)
        lanzar(m)
        esperar(m, 12)
        pan = m.pantalla()
        texto, ayuda = AYUDAS[num]
        comprobar(fila_texto(pan, FILA_INFO) == texto + extra and fila_texto(pan, FILA_AYUDA) == ayuda and m.ppu_mask & 0x08,
                  f'(diag={diag}) {nombre}: «{fila_texto(pan, FILA_INFO)}» con su ayuda en la fila 27: «{fila_texto(pan, FILA_AYUDA)}»')
        if nombre == 'NOTAS.TXT':
            volcados.append((f'error con ayuda, diag={diag}', pan))
        if diag:                                  # el mando en vivo no escribe sobre la ayuda
            m.pad = 0x40
            esperar(m, 10)
            m.pad = 0
            esperar(m, 3)
            comprobar(fila_texto(m.pantalla(), FILA_AYUDA) == ayuda, f'(diag=True) {nombre}: con la ayuda a la vista el mando en vivo no la pisa')
        esperar(m, 120)                          # se queda hasta que el cursor se mueve
        comprobar(fila_texto(m.pantalla(), FILA_INFO) == texto + extra and fila_texto(m.pantalla(), FILA_AYUDA) == ayuda,
                  f'(diag={diag}) {nombre}: el error y su ayuda se quedan mientras el cursor no se mueve')
        toca(m, 0x04)
        pan = m.pantalla()
        comprobar(fila_texto(pan, FILA_INFO) == '' and fila27_normal(pan, diag),
                  f'(diag={diag}) {nombre}: al mover el cursor, la fila 26 se vacía y la 27 vuelve a «{fila_texto(pan, FILA_AYUDA)}»')
        if diag:
            m.pad = 0x40
            esperar(m, 6)
            comprobar(fila_texto(m.pantalla(), FILA_AYUDA) == 'Mando: - B - - - - - -', f'(diag=True) {nombre}: «Mando:» vuelve a mostrar los botones')
            m.pad = 0
            esperar(m, 3)
        esperar(m, 40)
        comprobar(fila_texto(m.pantalla(), FILA_INFO) != texto + extra, f'(diag={diag}) {nombre}: y la información del juego del cursor sale después')
        comprobar(v.fuera == 0, f'(diag={diag}) {nombre}: todo por el VBlank (máximo {v.max_ppu} ciclos; límite 2270)')
        MAX_VB.append(v.max_ppu)
        v.quitar()

# «Demasiadas carpetas» (el error sale con la pantalla encendida, sin lanzar nada) con su ayuda y un reset después
for diag in (False, True):
    m, _ = arrancar(img_prof, diag=diag)
    m.correr(PASOS, nmi_cada=9000)
    v = Vigilante(m)
    for _ in range(9):
        pulsa(m, 0x80, 700_000)
    pan = m.pantalla()
    comprobar(fila_texto(pan, FILA_INFO) == tx('m9') and fila_texto(pan, FILA_AYUDA) == tx('a9') and v.apaga == 0 and v.fuera == 0,
              f'(diag={diag}) la novena carpeta: «{fila_texto(pan, FILA_INFO)}» y «{fila_texto(pan, FILA_AYUDA)}» sin apagar la pantalla')
    MAX_VB.append(v.max_ppu)
    pulsa(m, 0x40, 700_000)                   # B: sube una carpeta (con una sola entrada el cursor no puede moverse)
    esperar(m, 5)
    comprobar(fila_texto(m.pantalla(), FILA_INFO) == '' and fila27_normal(m.pantalla(), diag) and cabecera(m.pantalla()) == 'd7 1/1' and v.fuera == 0,
              f'(diag={diag}) y al cambiar de carpeta vuelve lo de siempre')
    v.quitar()

# Avisos: se borran solos a los ~240 fotogramas (y la ayuda de la fila 27 no cambia), o antes si se mueve el cursor
def con_aviso(diag, mover=False):
    m, ok = encender(pathlib.Path(img5).read_bytes(), diag=diag)
    ir_a(m, JP + '.nes')
    m.prgram[:0x2000] = bytes(0x2000)
    lanzar(m)
    m.prgram[:0x2000] = PAT
    m.correr(3000)
    m.reset_consola()
    hasta_texto(m, 'Partida guardada')
    return m
for diag in (False, True):
    m = con_aviso(diag)
    v = Vigilante(m)
    esperar(m, 3)
    pan = m.pantalla()
    comprobar(fila_texto(pan, FILA_INFO) == 'Partida guardada' and fila27_normal(pan, diag) and cursor_en(pan, JP),
              f'(diag={diag}) aviso «Partida guardada»: sin línea de ayuda (fila 27: «{fila_texto(pan, FILA_AYUDA)}»)')
    volcados.append((f'aviso antes de borrarse, diag={diag}', pan))
    n0 = m.n_nmi
    while fila_texto(m.pantalla(), FILA_INFO) == 'Partida guardada' and m.n_nmi - n0 < 400:
        esperar(m, 1)
    dur = m.n_nmi - n0
    pan = m.pantalla()
    comprobar(225 <= dur <= 245, f'(diag={diag}) el aviso se borra solo a los {dur} fotogramas (~4 s = 240), sin mover el cursor')
    comprobar(fila_texto(pan, FILA_INFO) == '' and fila27_normal(pan, diag) and cursor_en(pan, JP),
              f'(diag={diag}) tras borrarse: fila 26 vacía, fila 27 intacta y el cursor donde estaba')
    volcados.append((f'aviso justo tras borrarse, diag={diag}', pan))
    esperar(m, 30)
    pan = m.pantalla()
    comprobar(fila_texto(pan, FILA_INFO).startswith('Mapper 0'), f'(diag={diag}) y la fila 26 muestra la información del juego: «{fila_texto(pan, FILA_INFO)}»')
    volcados.append((f'aviso, informacion del juego despues, diag={diag}', pan))
    comprobar(v.fuera == 0, f'(diag={diag}) el aviso y su borrado, dentro del VBlank (máximo {v.max_ppu} ciclos)')
    MAX_VB.append(v.max_ppu)
    v.quitar()
    m = con_aviso(diag)
    esperar(m, 100)
    toca(m, 0x08)
    esperar(m, 3)
    comprobar(fila_texto(m.pantalla(), FILA_INFO) == '' and fila27_normal(m.pantalla(), diag), f'(diag={diag}) aviso: si el cursor se mueve, se borra antes de los 4 s')

# Un error nuevo después de un aviso (y al revés) no deja restos: el aviso no se borra encima del error
m = con_aviso(False)
esperar(m, 60)
toca(m, 0x04)
esperar(m, 40)
ir_a_nombre(m, 'NOTAS.TXT')
lanzar(m)
esperar(m, 12)
pan = m.pantalla()
comprobar(fila_texto(pan, FILA_INFO) == tx('m1') and fila_texto(pan, FILA_AYUDA) == tx('a1'),
          'un error después de un aviso: sale con su ayuda')
esperar(m, 300)
comprobar(fila_texto(m.pantalla(), FILA_INFO) == tx('m1'), 'y el error no se borra solo aunque pasen más de 4 s')

# ------------------------------------------------------------------ bloque 4: idiomas (inglés de fábrica, los demás desde EDFC/LANG.BIN)
MAX_VB4 = []
OPC_IDI = etiquetas['opc_idi']
def img_con_lang(nombre, datos):
    """Copia de la imagen de las pruebas con otro EDFC/LANG.BIN (None = sin él)."""
    img = t / nombre
    shutil.copy(img3, img)
    dest = f'{img}@@{8192 * 512}'
    if datos is None:
        subprocess.run(['mdel', '-i', dest, '::EDFC/LANG.BIN'], check=True)
    else:
        f = t / 'tmp.bin'
        f.write_bytes(datos)
        subprocess.run(['mcopy', '-o', '-i', dest, str(f), '::EDFC/LANG.BIN'], check=True)
    return img
def ranura_es(m, idioma):
    """¿Tiene la ranura de idioma (en la RAM del OS) el bloque de `idioma`?"""
    return bytes(m.prgram[0x18000 | ((etiquetas['ranura'] + 0) & 0x7FFF):][:TAM_B]) == bloques[idioma]
def err_lang(idioma):
    return tx('m27', idioma), tx('a27', idioma)

# (en secciones aparte: probar_par.py las corre a la vez)
# ------------------------------------------------------------------ idiomas: la pantalla principal, de la SD al cargar el idioma guardado: lo mismo en los siete idiomas
for n, idioma in enumerate(IDIOMAS):
    m, _ = arrancar(img3, diag=True, idioma=n)
    m.correr(PASOS, nmi_cada=9000)
    pan = m.pantalla()
    volcados_idioma.append((f'pantalla principal con diagnóstico, {idioma}', pan))
    raiz = tx('raiz', idioma)
    mando = fila_texto(pan, FILA_AYUDA)
    comprobar(estado(m, 'idioma_cargado') == n and ranura_es(m, n) and cabecera(pan) == f'{raiz} 1/1' and fila_texto(pan, 3).startswith(tx('arr', idioma) + ' ' + tx('frio', idioma)),
              f'({idioma}) encendido en frío con el idioma guardado: lee su bloque de LANG.BIN a la ranura; cabecera «{raiz}» y «{fila_texto(pan, 3)}»')
    comprobar(fila_texto(pan, 5) == f"SD: SDHC FAT32 {tx('cluster', idioma)} 01" and mando == tx('mando', idioma) + ' - - - - - - - -',
              f'({idioma}) diagnóstico: «{fila_texto(pan, 5)}» y «{mando}» (los botones, justo tras el rótulo)')
    m.pad = 0x40
    m.correr(60_000, nmi_cada=9000)
    m.pad = 0
    comprobar(fila_texto(m.pantalla(), FILA_AYUDA) == tx('mando', idioma) + ' - B - - - - - -', f'({idioma}) mando en vivo: «{fila_texto(m.pantalla(), FILA_AYUDA)}»')
    comprobar(solo_lectura(m) and not [e for e in m.log[m.n_log:] if e[0] == 'ESCRITURA_EN_FLASH'], f'({idioma}) leer LANG.BIN es solo lectura')
    # la información del juego (con pila) y de un disco FDS, y un error con ayuda, en el idioma
    ir_a_nombre(m, 'MMC3')
    m.correr(300_000, nmi_cada=9000)
    comprobar(fila25(m.pantalla()) == 'Mapper 4  128K+64K  ' + tx('pila', idioma),
              f'({idioma}) información de un juego con pila: «{fila25(m.pantalla())}»')
    ir_a_nombre(m, 'NOTAS.TXT')
    lanzar(m)
    m.correr(300_000, nmi_cada=9000)
    pan = m.pantalla()
    comprobar(fila_texto(pan, FILA_INFO) == tx('m1', idioma) and fila_texto(pan, FILA_AYUDA) == tx('a1', idioma),
              f'({idioma}) un error con su ayuda: «{fila_texto(pan, FILA_INFO)}» / «{fila_texto(pan, FILA_AYUDA)}»')
    volcados_idioma.append((f'error con ayuda, {idioma}', pan))
    # discos FDS
    mf, _ = arrancar(imgf, diag=False, idioma=n)
    mf.correr(PASOS, nmi_cada=9000)
    for nom, caras, cod, rev in (('Disco (Japan)', 2, 'ABC', 2), ('Con cabecera', 1, 'XYZ', 0)):
        ir_a_nombre(mf, nom)
        mf.correr(300_000, nmi_cada=9000)
        esperado = f"{tx('fds', idioma)}  {caras} {tx('caras' if caras > 1 else 'cara', idioma)}  {cod} r{rev}"
        comprobar(fila25(mf.pantalla()) == esperado, f'({idioma}) información de un disco FDS: «{fila25(mf.pantalla())}»')

# ------------------------------------------------------------------ idiomas: la pantalla de opciones en cada uno: las siete opciones y sus textos, dentro del VBlank
for n, idioma in enumerate(IDIOMAS):
    m, _ = arrancar(img3, diag=False, idioma=n)
    m.correr(PASOS, nmi_cada=9000)
    v = Vigilante(m)
    sel_start(m)
    pan = m.pantalla()
    volcados_idioma.append((f'pantalla de opciones, {idioma}', pan))
    esperado = {3: tx('o_tit', idioma), 5: con_valor(tx('o_idi', idioma), idi_txt(n)), 6: con_valor(tx('o_dia', idioma), sino(0, idioma)),
                7: con_valor(tx('o_col', idioma), tema_txt(0, idioma)), 9: con_valor(tx('o_ule', idioma), sino(1, idioma)),
                10: con_valor(tx('o_ulr', idioma), sino(1, idioma)), 12: edf_fila(0, idioma), 13: gg_fila(0, idioma), 14: rst_fila(0, idioma), 16: SS_ETQ,
                17: tx('o_vol', idioma), 18: tx('o_ctl', idioma), 19: tx('o_acd', idioma),
                26: tx('o_a1', idioma), 27: tx('o_a2', idioma)}
    obtenido = {int(l[:2]): l[3:].strip() for l in pan.split('\n') if int(l[:2]) != 2}
    comprobar(obtenido == {k: x.strip() for k, x in esperado.items()} and m.rojas() == ROJO_OPC['idioma'],
              f'({idioma}) pantalla de opciones con los textos y valores exactos (sin descripción en la primera) y la primera opción en rojo')
    desc_i = []
    for o in ORDEN_OPC[1:]:
        baja(m)
        desc_i.append(m.rojas() == ROJO_OPC[o] and desc_ok(m.pantalla(), o, idioma))
        if o == 'volumen':
            volcados_idioma.append((f'pantalla de opciones, {idioma}, con Volumen elegida', m.pantalla()))
        if o in ('ultimo', 'ultimo_reset'):
            volcados_idioma.append((f'pantalla de opciones, {idioma}, con {o} elegida', m.pantalla()))
    comprobar(all(desc_i), f'({idioma}) al moverse por las ocho opciones, la etiqueta y el valor van en rojo y cambia la descripción ({desc_i})')
    baja(m, 2, 0x08)                       # arriba dos veces: Volumen otra vez, y su página en el idioma
    toca(m, 0x80)
    m.correr(300_000, nmi_cada=9000)
    volcados_idioma.append((f'página de volumen, {idioma}', m.pantalla()))
    comprobar(vol_pagina_ok(m.pantalla(), [4] * 6, idioma) and m.rojas() == {FILA_CHIP[0]},
              f'({idioma}) página de volumen con los textos exactos (título, notas y ayudas) y el primer chip en rojo')
    pulsa(m, 0x40, 300_000)
    baja(m, 2)
    baja(m, 1, 0x01)                       # (en Acerca de, ▶ abre la página y la cierra al volver)
    m.correr(300_000, nmi_cada=9000)
    pulsa(m, 0x40, 300_000)
    comprobar(v.fuera == 0, f'({idioma}) las opciones escriben en la PPU solo en el VBlank (máximo {v.max_ppu} ciclos tras la NMI)')
    MAX_VB4.append(v.max_ppu)
    v.quitar()
    # Controles y Acerca de en el idioma
    m2, _ = arrancar(img3, diag=False, idioma=n)
    m2.correr(PASOS, nmi_cada=9000)
    sel_start(m2)
    baja(m2, 10)
    toca(m2, 0x80)
    m2.correr(300_000, nmi_cada=9000)
    ctl = {FILA_TIT_OPC: tx('o_ctl', idioma), 6: tx('c_l', idioma), 7: tx('c1', idioma), 8: tx('c2', idioma), 9: tx('c3', idioma), 10: tx('c4', idioma),
           11: tx('c5', idioma), 12: tx('c6', idioma), 13: tx('c11', idioma), 14: tx('c_j', idioma), 15: tx('c7', idioma), 16: tx('c8', idioma), 17: tx('c9', idioma),
           18: tx('c10', idioma), 27: tx('c_v', idioma)}
    comprobar(pagina(m2.pantalla()) == ctl, f'({idioma}) página Controles con los textos exactos')
    volcados_idioma.append((f'página Controles, {idioma}', m2.pantalla()))
    pulsa(m2, 0x40, 300_000)
    baja(m2, 1)
    toca(m2, 0x80)
    m2.correr(300_000, nmi_cada=9000)
    acd = {FILA_TIT_OPC: tx('d_tit', idioma), 6: 'OpenFirmware N8 v' + VERSION_OS, 7: tx('d1', idioma), 8: tx('d2', idioma), 10: tx('d3', idioma), 11: 'Luisk Aycardi',
           12: tx('d4', idioma), 14: tx('d5', idioma), 15: 'github.com/LuiskAycardi/', 16: 'OpenFirmware-EverDrive-N8-', 17: 'ChinaVersion',
           19: tx('d6', idioma), 20: 'ko-fi.com/luiskaycardi', 27: tx('c_v', idioma)}
    comprobar(pagina(m2.pantalla()) == acd, f'({idioma}) página Acerca de con los textos exactos')

# ------------------------------------------------------------------ idiomas: cambiar desde las opciones: se repinta, se guarda, sobrevive a un reset sin releer LANG.BIN y vuelve a inglés
imgm = imagen('muchos_idioma.img', 32, True, muchos)
m, _ = arrancar(imgm, diag=False, idioma=0)
m.correr(PASOS + 1_500_000, nmi_cada=9000)
pan0 = m.pantalla()
comprobar(cabecera(pan0) == 'Root 1/4' and estado(m, 'idioma_cargado') == 0, 'idiomas: carpeta de 62 entradas en inglés (4 páginas)')
v = Vigilante(m)
sel_start(m)
comprobar(val_opc(m.pantalla(), 'idioma') == idi_txt(0) and m.rojas() == ROJO_OPC['idioma'], 'opciones en inglés: «◀ English ▶» y el idioma elegido en rojo')
leidos0 = len(m.sd.lecturas)
toca(m, 0x01)
m.correr(1_500_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(val_opc(pan, 'idioma') == idi_txt(1) and fila_texto(pan, FILA_TIT_OPC) == tx('o_tit') and fila_texto(pan, FILA_OPC['volumen']) == tx('o_vol')
          and fila_texto(pan, 26) == tx('o_a1') and m.rojas() == ROJO_OPC['idioma'] and estado(m, 'idioma_cargado') == 1 and ranura_es(m, 1) and m.ppu_mask & 0x08,
          '▶ sobre el idioma: Español (la pantalla de opciones se repinta entera, con el idioma elegido en rojo)')
comprobar(len(m.sd.lecturas) > leidos0 and bytes(m.sd.img) == bytes(pathlib.Path(imgm).read_bytes()) and solo_lectura(m),
          'cambiar de idioma lee la SD y no escribe nada en ella')
toca(m, 0x01)
m.correr(1_500_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(val_opc(pan, 'idioma') == idi_txt(2) and fila_texto(pan, FILA_TIT_OPC) == tx('o_tit', 'pt') and fila_texto(pan, FILA_OPC['acerca']) == tx('o_acd', 'pt')
          and estado(m, 'idioma_cargado') == 2 and ranura_es(m, 2), '▶ otra vez: Português (con ê, ã, ç, õ en la ranura)')
for n in (3, 4, 5, 6):
    toca(m, 0x01)
    m.correr(1_500_000, nmi_cada=9000)
    pan = m.pantalla()
    comprobar(val_opc(pan, 'idioma') == idi_txt(n) and fila_texto(pan, FILA_TIT_OPC) == tx('o_tit', IDIOMAS[n])
              and estado(m, 'idioma_cargado') == n and ranura_es(m, n), f'▶ otra vez: {NOMBRES_IDI[n]}')
toca(m, 0x01)
m.correr(1_500_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(val_opc(pan, 'idioma') == idi_txt(0) and fila_texto(pan, FILA_TIT_OPC) == tx('o_tit', 'en') and estado(m, 'idioma_cargado') == 0 and ranura_es(m, 0),
          '▶ desde Русский: da la vuelta a English (el bloque inglés se recarga de LANG.BIN)')
toca(m, 0x02)
m.correr(1_500_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(val_opc(pan, 'idioma') == idi_txt(6) and estado(m, 'idioma_cargado') == 6, '◀ desde English: Русский')
for n in (5, 4, 3, 2):
    toca(m, 0x02)
    m.correr(1_500_000, nmi_cada=9000)
comprobar(val_opc(m.pantalla(), 'idioma') == idi_txt(2) and estado(m, 'idioma_cargado') == 2, '◀ cuatro veces más: Português')
comprobar(v.fuera == 0 and v.apaga >= 1, f'cambiar de idioma: lo que se pinta con la pantalla encendida cae en el VBlank (máximo {v.max_ppu} ciclos); el repintado entero va con la pantalla apagada')
MAX_VB4.append(v.max_ppu)
v.quitar()
m.pad = 0x01                                         # ▶ mantenido: no vuelve a cargar (solo vale una pulsación nueva)
m.correr(20 * 9000, nmi_cada=9000)
m.pad = 0
m.correr(1_500_000, nmi_cada=9000)
comprobar(estado(m, 'idioma_cargado') in (2, 3) and val_opc(m.pantalla(), 'idioma') in (idi_txt(2), idi_txt(3)), 'mantener ▶ no recarga una y otra vez (la pulsación nueva cuenta una vez)')
if estado(m, 'idioma_cargado') != 2:
    toca(m, 0x02)
    m.correr(1_500_000, nmi_cada=9000)
pulsa(m, 0x40, 4_000_000)
pan = m.pantalla()
comprobar(opc_bits_guardados(m) == 0x20 and idioma_guardado(m) == 2 and cabecera(pan) == 'Raiz 1/4' and fila_texto(pan, FILA_AYUDA) == tx('ayuda', 'pt') and cursor_en(pan, 'EDFC/')
          and 'Opciones' not in pan and 'Options' not in pan,
          'B: el idioma (Português = 2) se guarda en N8OP +6 bits 4-5 y en +23 y la lista vuelve en portugués («Raiz 1/4»)')
pulsa(m, 0x01, 600_000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Raiz 2/4' and lista(pan) == [f'J{i:03d}' for i in range(18, 38)],
          'tras cambiar de idioma la carpeta se vuelve a recorrer: derecha pasa a la página 2 (J018-J037, el orden sigue bien)')
comprobar(solo_lectura(m), 'cambiar de idioma y volver a la lista: la SD solo se lee')
# reset: el idioma sigue en la ranura sin releer LANG.BIN (se estropea el archivo en la SD para comprobarlo)
off = bytes(m.sd.img).find(lang_bin[:512])
comprobar(off > 0, f'LANG.BIN está en la imagen de la SD (byte {off})')
m.sd.img[off:off + len(lang_bin)] = bytes(len(lang_bin))
m.cpu.reset()
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Raiz 2/4' and fila_texto(pan, FILA_AYUDA) == tx('ayuda', 'pt') and estado(m, 'idioma_cargado') == 2 and 'LANG' not in pan,   # (un RESET en el menú deja la página 2)
          'tras un RESET el idioma sigue (la ranura conserva el bloque): no relee LANG.BIN (con el archivo a ceros no hay error)')
m.sd.img[off:off + len(lang_bin)] = lang_bin
# ranura sucia (un reset a mitad de la copia): se vuelve a cargar
m.prgram[0x18000 | (etiquetas['idioma_cargado'] & 0x7FFF)] = 0xFF
m.prgram[0x18000 | (etiquetas['ranura'] & 0x7FFF):0x18000 | ((etiquetas['ranura'] + 200) & 0x7FFF)] = bytes(200)
m.cpu.reset()
m.correr(PASOS, nmi_cada=9000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Raiz 2/4' and estado(m, 'idioma_cargado') == 2 and ranura_es(m, 2),
          'ranura sucia (reset a mitad de la copia): el arranque siguiente vuelve a cargar el idioma guardado')
# reencendido en frío con Português guardado (RAM con pila): carga LANG.BIN
ram = bytearray(m.prgram)
m2, _ = encender(bytes(m.sd.img), prgram=ram)
comprobar(estado(m2, 'idioma_cargado') == 2 and cabecera(m2.pantalla()) == 'Raiz 1/4', 'encendido en frío con Português en la RAM con pila: lo carga de LANG.BIN')
# volver a inglés desde español, con ◀
ram[0x10126] = 0x10
ram[0x10127] = (0x10 + 0xA5) & 0xFF
m3, _ = encender(bytes(m.sd.img), prgram=ram)
comprobar(estado(m3, 'idioma_cargado') == 1 and cabecera(m3.pantalla()) == 'Raíz 1/4', 'encendido con Español guardado')
sel_start(m3)
toca(m3, 0x02)
m3.correr(1_500_000, nmi_cada=9000)
comprobar(val_opc(m3.pantalla(), 'idioma') == idi_txt(0) and estado(m3, 'idioma_cargado') == 0 and fila_texto(m3.pantalla(), FILA_TIT_OPC) == 'Options',
          '◀ desde Español: English (otra vez desde LANG.BIN)')
pulsa(m3, 0x40, 4_000_000)
comprobar(opc_bits_guardados(m3) == 0 and idioma_guardado(m3) == 0 and cabecera(m3.pantalla()) == 'Root 1/4' and fila_texto(m3.pantalla(), FILA_AYUDA) == tx('ayuda', 'en'),
          'B: inglés guardado (bits 4-5 = 0) y la lista en inglés')
# un idioma que un OS de antes no conoce: +23 lo dice y los bits 4-5 quedan en inglés; sobrevive a un apagado
sel_start(m3)
toca(m3, 0x02)
m3.correr(1_500_000, nmi_cada=9000)
pulsa(m3, 0x40, 4_000_000)
comprobar(opc_bits_guardados(m3) == 0 and idioma_guardado(m3) == 6 and cabecera(m3.pantalla()) == tx('raiz', 'ru') + ' 1/4',
          f'Русский guardado: N8OP +23 = 6 con su suma, bits 4-5 = 0 y «{cabecera(m3.pantalla())}»')
ram = bytearray(m3.prgram)
m2, _ = encender(bytes(m3.sd.img), prgram=ram)
comprobar(estado(m2, 'idioma_cargado') == 6 and cabecera(m2.pantalla()) == tx('raiz', 'ru') + ' 1/4', 'encendido en frío con Русский guardado')

# ------------------------------------------------------------------ idiomas: LANG.BIN que falta, de otra versión o con la suma mal: inglés y el mensaje nuevo
def n8op(bits):
    return bytes(b'N8OP') + bytes([4, 4 + 0x5A, bits, (bits + 0xA5) & 0xFF])
roto_hash = bytearray(lang_bin); roto_hash[6] ^= 0xFF
roto_fmt = bytearray(lang_bin); roto_fmt[4] = 9
roto_suma = bytearray(lang_bin); roto_suma[512 + SEC_B * 512 + 100] ^= 0x55          # un byte del bloque español
corto = lang_bin[:512 + SEC_B * 512]                                               # solo el inglés
for nombre_, datos, idioma_n, que in (('falta', None, 1, 'sin EDFC/LANG.BIN'), ('hash', bytes(roto_hash), 1, 'de otra versión (huella distinta)'),
                                      ('formato', bytes(roto_fmt), 2, 'de otro formato'), ('suma', bytes(roto_suma), 1, 'con la suma del bloque mal'),
                                      ('corto', corto, 2, 'truncado')):
    img = img_con_lang(f'lang_{nombre_}.img', datos)
    m, _ = arrancar(img, diag=False, idioma=idioma_n)
    m.correr(PASOS, nmi_cada=9000)
    pan = m.pantalla()
    msj, ayu = err_lang('en')
    comprobar(estado(m, 'idioma_cargado') == 0 and fila_texto(pan, FILA_INFO) == msj and fila_texto(pan, FILA_AYUDA) == ayu and cabecera(pan) == 'Root 1/1'
              and m.ram[OPC_IDI] == 0 and ranura_es(m, 0),
              f'LANG.BIN {que}, idioma guardado {IDIOMAS[idioma_n]}: queda en inglés y dice «{fila_texto(pan, FILA_INFO)}» / «{fila_texto(pan, FILA_AYUDA)}»')
    if nombre_ == 'falta':
        volcados_idioma.append(('sin EDFC/LANG.BIN (idioma guardado: español)', pan))
        comprobar(msj == 'Missing EDFC/LANG.BIN' and ayu == 'Copy EDFC from the zip', 'el mensaje nuevo: «Missing EDFC/LANG.BIN» / «Copy EDFC from the zip»')
        comprobar(tx('m27', 'es') == 'Falta EDFC/LANG.BIN' and tx('a27', 'es') == 'Copia EDFC desde el zip'
                  and tx('m27', 'pt') == 'Falta EDFC/LANG.BIN' and tx('a27', 'pt') == 'Copie EDFC do zip', 'y en español y en portugués')
        esperar(m, 3)
        toca(m, 0x04)
        esperar(m, 3)
        comprobar(fila_texto(m.pantalla(), FILA_INFO) != msj, 'el aviso se va al mover el cursor, como los demás errores')
# el bloque que sí está funciona aunque otro esté roto
m, _ = arrancar(img_con_lang('lang_suma.img', bytes(roto_suma)), diag=False, idioma=2)
m.correr(PASOS, nmi_cada=9000)
comprobar(estado(m, 'idioma_cargado') == 2 and cabecera(m.pantalla()) == 'Raiz 1/1' and fila_texto(m.pantalla(), FILA_INFO) == '',
          'con la suma del bloque español mal, el portugués se carga bien (cada bloque lleva su suma)')

# --- cambiar de idioma sin LANG.BIN: el valor no cambia y la pantalla avisa
img = img_con_lang('lang_falta2.img', None)
m, _ = arrancar(img, diag=False, idioma=0)
m.correr(PASOS, nmi_cada=9000)
sel_start(m)
toca(m, 0x01)
m.correr(600_000, nmi_cada=9000)
pan = m.pantalla()
volcados_idioma.append(('opciones: no se puede cargar el idioma (sin LANG.BIN)', pan))
comprobar(val_opc(pan, 'idioma') == idi_txt(0) and fila_texto(pan, 25) == tx('m27', 'en') and fila_texto(pan, 26) == tx('a27', 'en')
          and estado(m, 'idioma_cargado') == 0 and m.ram[OPC_IDI] == 0 and m.rojas() == ROJO_OPC['idioma'] and m.ppu_mask & 0x08,
          'sin LANG.BIN, ▶ sobre el idioma: se queda en English y las filas 25 y 26 dicen «Missing EDFC/LANG.BIN» / «Copy EDFC from the zip»')
pulsa(m, 0x40, 400_000)
comprobar(opc_bits_guardados(m) == 0 and cabecera(m.pantalla()) == 'Root 1/1' and cursor_en(m.pantalla(), 'EDFC/'),
          'B: sin cambios (inglés) y la lista como estaba')

# ------------------------------------------------------------------ fuentes por idioma: la normal, la polaca y la rusa (LANG.BIN)
def fuente_ppu(m, idioma):
    """¿Están en la PPU las tres copias de la fuente del idioma?"""
    gl_ = fuentemod.glifos(idioma)
    b3 = ((m.fpga[130] + 1) & 0x7F) << 12
    return (bytes(m.chr[m._chr_dir(x)] for x in range(0x2000)) == fuentemod.chr_completo(idioma)
            and all(bytes(m.chr[b3 + c * 16:b3 + c * 16 + 16]) == gl_[(c - 0x20) * 8:(c - 0x20) * 8 + 8] * 2 for c in range(0x20, 0x100)))
def tabla_ram(m, idioma):
    return bytes(m.prgram[0x18000 | (etiquetas['cp_tabla'] & 0x7FFF):][:137]) == fuentemod.tabla_nombres(idioma)
NOMBRES_F = ['Zorro.nes', 'Łódź.nes', 'Lima.nes', 'Mapa.nes', 'Ёлка.nes', 'Жук.nes', 'дом.nes', 'Éclair ñu.nes', 'Signo ¤†¶.nes']
def imagen_nombres():
    img = t / 'nombres_f.img'
    subprocess.run(['sh', str(RAIZ / 'tools/bios/hacer_sd.sh'), str(img), '32', 'si', str(t / 'edfc')], check=True, stdout=subprocess.DEVNULL)
    f = t / 'tmp.bin'
    f.write_bytes(rom(2, 1, 0, semilla=5)[0])
    for n_, d_ in (('EDFC/MAPS/100.RBF', rbf100),):
        (t / 'tmp2.bin').write_bytes(d_)
        subprocess.run(['mcopy', '-o', '-i', f'{img}@@{8192 * 512}', str(t / 'tmp2.bin'), f'::{n_}'], check=True)
    for n_ in NOMBRES_F:
        subprocess.run(['mcopy', '-i', f'{img}@@{8192 * 512}', str(f), f'::{n_}'], check=True)
    return img
img_f = imagen_nombres()
def sin_ext(l):
    return [x[:-4] if x.lower().endswith('.nes') else x for x in l if x != 'EDFC/']
for n, idioma in enumerate(IDIOMAS):
    m, _ = arrancar(img_f, diag=False, idioma=n)
    m.correr(PASOS, nmi_cada=9000)
    comprobar(fuente_ppu(m, idioma) and tabla_ram(m, idioma), f'({idioma}) al arrancar: su fuente en la PPU y su tabla de nombres')
    l_ = sin_ext(lista(m.pantalla()))
    if idioma == 'es':
        comprobar({'Éclair ñu', 'Lima', 'Mapa', 'Signo ¤†¶', 'Zorro', '?ód?', '????', '???'} == set(l_), f'fuente normal: los signos se ven y lo que no tiene, «?» ({l_})')
    if idioma == 'pl':
        comprobar([x for x in l_ if '?' not in x] == ['Éclair ñu', 'Lima', 'Łódź', 'Mapa', 'Zorro'] and 'Signo ???' in l_,
                  f'fuente polaca: «Łódź» se lee y va con la L; los signos que no tiene, «?» ({l_})')
    if idioma == 'ru':
        comprobar([x for x in l_ if '?' not in x] == ['Eclair nu', 'Lima', 'Mapa', 'Signo ¤†¶', 'Zorro', 'дом', 'Ёлка', 'Жук'] and '?od?' in l_,
                  f'fuente rusa: el cirílico, tras la Z y en su orden, y las latinas sin acento ({l_})')
        ir_a_nombre(m, 'Ёлка')
        comprobar(lanzar(m), 'fuente rusa: un juego con el nombre en cirílico se lanza')
# al cambiar de idioma en las opciones cambian la fuente y los nombres
m, _ = arrancar(img_f, diag=False, idioma=0)
m.correr(PASOS, nmi_cada=9000)
sel_start(m)
v = Vigilante(m)
def ir_idioma(m, n, tecla=0x02):
    for _ in range(7):
        toca(m, tecla)
        m.correr(1_800_000, nmi_cada=9000)
        if estado(m, 'idioma_cargado') == n:
            return
for idioma, tecla in (('ru', 0x02), ('pl', 0x02), ('fr', 0x02), ('pl', 0x01), ('ru', 0x01), ('en', 0x01)):
    ir_idioma(m, IDIOMAS.index(idioma), tecla)
    k_ = estado(m, 'idioma_cargado')
    comprobar(k_ == IDIOMAS.index(idioma) and fuente_ppu(m, idioma) and tabla_ram(m, idioma) and val_opc(m.pantalla(), 'idioma') == idi_txt(k_)
              and fila_texto(m.pantalla(), FILA_OPC['reset']) == rst_fila(0, idioma) and m.ppu_mask & 0x08, f'opciones: al pasar a {NOMBRES_IDI[k_]}, su fuente, sus nombres y sus textos propios')
comprobar(v.fuera == 0, 'cambiar de fuente: con la pantalla encendida solo se escribe en el VBlank')
v.quitar()
ir_idioma(m, 6)
pulsa(m, 0x40, 4_000_000)
comprobar('Ёлка' in sin_ext(lista(m.pantalla())) and cabecera(m.pantalla()).startswith(tx('raiz', 'ru')), 'al salir en ruso, la lista vuelve con los nombres en cirílico')
m.cpu.reset()
m.correr(PASOS, nmi_cada=9000)
comprobar('Ёлка' in sin_ext(lista(m.pantalla())) and fuente_ppu(m, 'ru') and tabla_ram(m, 'ru'), 'tras un RESET, la fuente rusa sigue')

# ------------------------------------------------------------------ resets en el menú: filas 26-27 y dónde queda el cursor
VER_EXT[0] = True                                       # (nombres tal cual salen en pantalla, con la extensión)
def filas_26_27(pan, info, idioma='en'):
    """Las filas 26 y 27: `info` (la información del juego o nada) y la ayuda de siempre; ni un mensaje ni una ayuda de error."""
    return fila_texto(pan, FILA_INFO) == info and fila_texto(pan, FILA_AYUDA) == tx('ayuda', idioma)

INFO_JUEGO = ''                                          # (la información del juego se borra a los 3 s; correr_pasos espera más)
for ultimo_reset, nombre_op in ((0, 'Yes'), (0x40, 'No')):          # «Last game after RESET»: bit 6 = 1 es No
    m = con_bits(img3, ultimo_reset)
    comprobar(filas_26_27(m.pantalla(), ''), f'RESET = {nombre_op}: al encender, las filas 26-27 sin mensaje')
    ir_a_nombre(m, 'JUEGO.NES')
    lanzar(m)
    m.correr(3000)
    m.reset_consola()                                                # la vuelta de un juego con RESET (TIPO_VUELTA)
    correr_pasos(m)
    pan = m.pantalla()
    dest = 'EDFC/' if ultimo_reset else 'JUEGO.NES'
    comprobar('Inicio: vuelta de juego' not in pan and cursor_en(pan, dest) and cabecera(pan) == 'Root 1/1'
              and filas_26_27(pan, '' if ultimo_reset else INFO_JUEGO) and estado(m, 'en_juego') == 0 and contadores(m)[2] == 1,
              f'RESET = {nombre_op}, vuelta de un juego: el cursor en «{dest}» y las filas 26-27 sin mensaje («{fila_texto(pan, FILA_INFO)}» / «{fila_texto(pan, FILA_AYUDA)}»)')
    for k in range(3):                                               # los resets siguientes (el kit Lava manda varios): TIPO_RESET
        m.correr(2_000_000, nmi_cada=9000)
        m.reset_consola()
        correr_pasos(m)
        pan = m.pantalla()
        comprobar(cursor_en(pan, dest) and cabecera(pan) == 'Root 1/1' and filas_26_27(pan, '' if ultimo_reset else INFO_JUEGO)
                  and contadores(m)[1] == k + 1,
                  f'RESET = {nombre_op}, reset {k + 1} en el menú: sigue el cursor en «{dest}» y las filas 26-27 sin mensaje («{fila_texto(pan, FILA_INFO)}» / «{fila_texto(pan, FILA_AYUDA)}»)')

# un reset en el menú conserva la carpeta, la página y la fila del cursor (la raíz de 62 entradas: páginas de 20)
m, _ = arrancar(imagen('muchos_rs.img', 32, True, muchos), diag=False, idioma=0)
m.correr(PASOS + 1_500_000, nmi_cada=9000)
pulsa(m, 0x01)                                                        # página 2
for _ in range(5):
    toca(m, 0x04)
m.correr(300_000, nmi_cada=9000)
pan = m.pantalla()
destino = roja(pan)
comprobar(cabecera(pan) == 'Root 2/4' and destino is not None and lista(pan).index(destino) == 5, f'página 2, fila 5: «{destino}»')
for k in range(2):
    m.reset_consola()
    m.correr(PASOS + 1_500_000, nmi_cada=9000)
    pan = m.pantalla()
    comprobar(cabecera(pan) == 'Root 2/4' and roja(pan) == destino and lista(pan).index(destino) == 5 and filas_26_27(pan, fila_texto(pan, FILA_INFO))
              and contadores(m)[1] == k + 1,
              f'reset {k + 1} en el menú en la página 2, fila 5: sigue ahí («{roja(pan)}», «{cabecera(pan)}»)')
pulsa(m, 0x01)                                                        # página 3 y reset: sigue en la 3 (el 3/4 sale de ult_pagina)
pulsa(m, 0x01)
m.reset_consola()
m.correr(PASOS + 1_500_000, nmi_cada=9000)
comprobar(cabecera(m.pantalla()) == 'Root 4/4', 'reset en la página 4 (la última, de 2 entradas): sigue en la 4')
# la tarjeta cambiada: la página y la fila guardadas (4/4, fila 1) no caben en la carpeta nueva (una sola página), el cursor queda dentro
m.sd = SD(pathlib.Path(img3).read_bytes())
m.reset_consola()
m.correr(PASOS + 1_500_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Root 1/1' and roja(pan) is not None and roja(pan) in lista(pan) and filas_26_27(pan, fila_texto(pan, FILA_INFO)),
          f'con otra tarjeta (una sola página), la página y la fila guardadas se quedan dentro de la carpeta («{cabecera(pan)}», «{roja(pan)}»)')

# ------------------------------------------------------------------ mantener una dirección: la espera de 20 fotogramas (issue #3)
def mantener_derecha(m, frames, interrumpe):
    """Mantiene derecha `frames` fotogramas. Con `interrumpe` (1 o 2), en el segundo cambio de página (la lectura de la SD bloquea el
    bucle unos 8 fotogramas) la suelta ese número de fotogramas y la vuelve a pulsar sin que el OS llegue a verlo. Devuelve los
    fotogramas en que cambia la página."""
    m.pad = 0x01
    prev, ant, inicios, cambios, cab = len(m.sd.lecturas), 0, [], [], cabecera(m.pantalla())
    for f in range(frames):
        if interrumpe and len(inicios) >= 2:
            if f == inicios[1] + 2:
                m.pad = 0
            if f == inicios[1] + 2 + interrumpe:
                m.pad = 0x01
        fotograma(m)
        d = len(m.sd.lecturas) - prev
        prev += d
        if d >= 3 and ant < 3:
            inicios.append(f)
        ant = d
        c = cabecera(m.pantalla())
        if c != cab:
            cambios.append(f)
            cab = c
    m.pad = 0
    return cambios
img_rep = imagen('muchos_rep.img', 32, True, muchos)
resultados = {}
for interrumpe in (0, 1, 2):
    m, _ = arrancar(img_rep, diag=False, idioma=0)
    m.correr(PASOS + 1_500_000, nmi_cada=9000)
    resultados[interrumpe] = mantener_derecha(m, 100, interrumpe)
sin, uno, con = resultados[0], resultados[1], resultados[2]
comprobar(len(sin) >= 5 and 20 <= sin[1] - sin[0] <= 30 and all(3 <= sin[i + 1] - sin[i] <= 16 for i in range(1, len(sin) - 1)),
          f'derecha mantenida: tras la espera de 20 fotogramas cambia de página cada ~12 (la lectura de la SD incluida; la página 4, de 2 entradas, se lee antes): {sin}')
comprobar(len(con) >= 5 and con[2] - con[1] <= 3 and con[3] - con[2] >= 24,
          f'soltar (dos fotogramas) y volver a pulsar derecha mientras el OS lee la SD cuenta como pulsación nueva: se mueve una vez y espera los 20 fotogramas ({con})')
comprobar(len(uno) >= 5 and all(3 <= uno[i + 1] - uno[i] <= 16 for i in range(1, len(uno) - 1)),
          f'una sola lectura del mando sin la dirección (un fotograma) no cuenta como soltarla: la repetición sigue igual ({uno})')
m, _ = arrancar(img_rep, diag=False, idioma=0)
m.correr(PASOS + 1_500_000, nmi_cada=9000)
m.pad = 0x04
fotograma(m, 70)
m.pad = 0
fotograma(m, 5)
pan = m.pantalla()
comprobar(lista(pan).index(roja(pan)) == 14, f'abajo mantenido 70 fotogramas (1,2 s): la fila 1 + 13 repeticiones (la espera de 20 y luego cada 4), «{roja(pan)}»')

# los nombres llevan su extensión (.nes y .fds) en la lista
img_ext = imagen('ext.img', 32, True, [('Juego uno.nes', 16), ('Disco.fds', 17), ('Otro.FDS', 18), ('Datos.bin', 19)])
m, _ = arrancar(img_ext, diag=False, idioma=0)
m.correr(PASOS, nmi_cada=9000)
comprobar(lista(m.pantalla()) == ['EDFC/', 'PRUEBAS/', 'Datos.bin', 'Disco.fds', 'Juego uno.nes', 'Otro.FDS'],
          f'la lista enseña las extensiones (.nes, .fds, .FDS y .bin) y el orden no las cuenta: {lista(m.pantalla())}')

VER_EXT[0] = False
# ------------------------------------------------------------------ overlays bajo demanda (overlay.s): OS.BIN de 56 KiB
# Los overlays (FDS, opciones y EEPROM) se leen del EDFC/OS.BIN de la tarjeta al banco 8 justo antes de cada uso. Si no se
# puede, el menú sigue vivo y enseña «SD read error: xx» con un código propio: F1 (OS.BIN no encontrado, de otro tamaño o
# fragmentado), F2 (de otra compilación) o F3 (error de la tarjeta).
OVL = pathlib.Path(RUTA_OS).read_bytes()
def err_ovl(idioma, cod):
    return tx('m7', idioma) + cod
def tocar_ovl(m, ranura, campo=5):
    """Estropea en la tarjeta del modelo el id de compilación de la cabecera de una ranura de OS.BIN (como un OS.BIN de otra versión)."""
    cab = OVL[ranura * 4096:ranura * 4096 + 16]
    off = bytes(m.sd.img).find(cab)
    assert off > 0, 'la cabecera de la ranura no está en la imagen de la SD'
    m.sd.img[off + campo] ^= 0xFF
    return off

m, _ = arrancar(img3, diag=False, idioma=0)
m.correr(PASOS, nmi_cada=9000)
comprobar(m.ram[etiquetas['ovl_ok']] == 1 and bytes(m.prgram[0x10000:0x11000]) == m.partidas[0x10000:0x11000],
          'OS.BIN de 56 KiB contiguo: se localiza al arrancar (solo se lee la ranura 2, la fuente alta: las marcas del banco 8 quedan como estaban)')
off = tocar_ovl(m, 1)
sel_start(m)
pan = m.pantalla()
comprobar(fila_texto(pan, FILA_INFO) == err_ovl('en', 'F2') and tx('o_tit', 'en') not in pan and lista(pan)[0] == 'EDFC/'
          and m.ppu_mask & 0x08 and solo_lectura(m),
          f'opciones con el overlay de otra compilación: «{fila_texto(pan, FILA_INFO)}» (F2), el menú sigue vivo y no escribe nada')
toca(m, 0x04)
m.correr(300_000, nmi_cada=9000)
comprobar(not cursor_en(m.pantalla(), 'EDFC/') and cursor_en(m.pantalla(), lista(m.pantalla())[1]), 'tras el error el cursor se mueve (sin cuelgue)')
m.sd.img[off + 5] ^= 0xFF
sel_start(m)
comprobar(fila_texto(m.pantalla(), FILA_TIT_OPC) == tx('o_tit', 'en'), 'con el OS.BIN bueno otra vez, las opciones se abren (el overlay se lee en cada uso)')

# un disco FDS con el overlay del FDS de otra compilación: error sin tocar el FPGA ni la SD
m = menu3(imgf, 'Disco (Japan).fds')
tocar_ovl(m, 0)
lanzar(m)
m.correr(300_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(fila_texto(pan, FILA_INFO) == err_ovl('es', 'F2') and not m.fpga_cfgs[m.n_cfg:] and m.mapper == 0xFF and not m.sd.escrituras,
          f'lanzar un .fds con el overlay del FDS de otra compilación: «{fila_texto(pan, FILA_INFO)}», sin tocar el FPGA ni escribir')

# OS.BIN de otro tamaño (48 KiB, sin las dos primeras ranuras: la BIOS lo carga igual, la imagen sigue en $8000): el menú
# arranca y los overlays dan F1
img56 = t / 'os48.img'
shutil.copy(img3, img56)
f = t / 'tmp.bin'
f.write_bytes(OVL[0x2000:])
subprocess.run(['mcopy', '-o', '-i', f'{img56}@@{8192 * 512}', str(f), '::EDFC/OS.BIN'], check=True)
m, ok = arrancar(img56, diag=False, idioma=0)
m.correr(PASOS, nmi_cada=9000)
comprobar(ok and m.ram[etiquetas['ovl_ok']] == 0 and lista(m.pantalla())[0] == 'EDFC/', 'OS.BIN de 48 KiB: el OS arranca y el menú sale; los overlays no se encuentran')
sel_start(m)
comprobar(fila_texto(m.pantalla(), FILA_INFO) == err_ovl('en', 'F1') and tx('o_tit', 'en') not in m.pantalla(),
          f'opciones con OS.BIN de otro tamaño: «{fila_texto(m.pantalla(), FILA_INFO)}» (F1)')

# OS.BIN fragmentado después de arrancar: el siguiente arranque (RESET) lo ve y las opciones dan F1
m, _ = arrancar(img3, diag=False, idioma=0)
m.correr(PASOS, nmi_cada=9000)
frag = t / 'frag.img'
frag.write_bytes(bytes(m.sd.img))
r = subprocess.run([sys.executable, '-I', str(RAIZ / 'tools/bios/fragmentar.py'), str(frag), '8192', 'EDFC/OS.BIN'],
                   capture_output=True, text=True)
comprobar(r.returncode == 0, f'fragmentar EDFC/OS.BIN en la imagen de la SD ({r.stdout.strip() or r.stderr.strip()[-80:]})')
if r.returncode == 0:
    m.sd.img[:] = frag.read_bytes()
    m.cpu.reset()
    m.correr(PASOS, nmi_cada=9000)
    sel_start(m)
    comprobar(m.ram[etiquetas['ovl_ok']] == 0 and fila_texto(m.pantalla(), FILA_INFO) == err_ovl('en', 'F1'),
              f'OS.BIN fragmentado: «{fila_texto(m.pantalla(), FILA_INFO)}» (F1)')

# una ranura de OS.BIN sin cabecera (los códigos F1-F3 están en overlay.s; F3, el error de la tarjeta, no se puede provocar aquí)
m, _ = arrancar(img3, diag=False, idioma=0)
m.correr(PASOS, nmi_cada=9000)
off = bytes(m.sd.img).find(OVL[4096:4096 + 16])
comprobar(off > 0 and off % 512 == 0, 'el overlay de las opciones empieza en un sector de la tarjeta')
if off > 0:
    m.sd.img[off:off + 512] = bytes(512)                   # sin cabecera N8OV: F2 (no es lo mismo que un fallo de la tarjeta)
    sel_start(m)
    comprobar(fila_texto(m.pantalla(), FILA_INFO) == err_ovl('en', 'F2'), f'ranura sin cabecera N8OV: «{fila_texto(m.pantalla(), FILA_INFO)}» (F2)')
    m.sd.img[off:off + 512] = OVL[4096:4096 + 512]

# el fallo C: un idioma que no se puede cargar (suma mala) tras pisar la zona de trabajo; la lista sigue ordenada en las dos páginas
imgc = imagen('muchos_lang_malo.img', 32, True, muchos)
lang_malo = bytearray(lang_bin)
lang_malo[512 + SEC_B * 512 + 100] ^= 0x55                 # el bloque español: la suma no cuadra
f = t / 'tmp.bin'
f.write_bytes(bytes(lang_malo))
subprocess.run(['mcopy', '-o', '-i', f'{imgc}@@{8192 * 512}', str(f), '::EDFC/LANG.BIN'], check=True)
m, _ = arrancar(imgc, diag=False, idioma=0)
m.correr(PASOS + 1_500_000, nmi_cada=9000)
sel_start(m)
toca(m, 0x01)                                              # ▶: Español; el bloque está mal
m.correr(1_500_000, nmi_cada=9000)
comprobar(estado(m, 'idioma_cargado') == 0 and val_opc(m.pantalla(), 'idioma') == idi_txt(0),
          'idioma con la suma mala: el valor no cambia (English)')
pulsa(m, 0x40, 4_000_000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Root 1/4' and lista(pan)[:3] == ['EDFC/', 'PRUEBAS/', 'J000'] and 'Options' not in pan,
          f'tras el fallo de idioma, B vuelve a la lista (la zona de trabajo se rehace): {lista(pan)[:3]}')
pulsa(m, 0x01, 600_000)
pan = m.pantalla()
comprobar(cabecera(pan) == 'Root 2/4' and lista(pan) == [f'J{i:03d}' for i in range(18, 38)],
          'tras el fallo de idioma el orden de las páginas sigue bien (fallo C: la zona de trabajo no queda con basura)')

# ------------------------------------------------------------------ trucos Game Genie (gg.s): EDFC/GG/<nombre>.txt
# Al lanzar un .nes el OS (overlay 3) parchea la copia de la PRG en la SRAM antes de saltar al juego. El registro «N8GG» del banco 8
# ($6280: firma, leídos, aplicados, saltados, no válidos, suma) dice qué ha pasado. La referencia de la decodificación es la tabla de
# bits de Mesen2 (CheatManager.cpp, solo leída): aquí se usa para fabricar los códigos de prueba.
GG_ON[0] = True                       # la opción «Trucos Game Genie» en Sí (de fábrica está en No)
GGL = 'APZLGITYEOXUKSVN'
GG_DIR = [14, 13, 12, 19, 22, 21, 20, 7, 10, 9, 8, 15, 18, 17, 16]
GG_VAL6 = [3, 6, 5, 4, 23, 2, 1, 0]
GG_VAL8 = [3, 6, 5, 4, 31, 2, 1, 0]
GG_CMP = [27, 30, 29, 28, 23, 26, 25, 24]

def gg_codigo(addr, val, cmp=None):
    raw = 0
    for i, b in enumerate(GG_DIR):
        raw |= (((addr - 0x8000) >> (14 - i)) & 1) << b
    for i, b in enumerate(GG_VAL6 if cmp is None else GG_VAL8):
        raw |= ((val >> (7 - i)) & 1) << b
    if cmp is not None:
        for i, b in enumerate(GG_CMP):
            raw |= ((cmp >> (7 - i)) & 1) << b
    return ''.join(GGL[(raw >> (4 * i)) & 15] for i in range(6 if cmp is None else 8))

comprobar(gg_codigo(0x91D9, 0xAD) == 'SXIOPO', 'referencia: SXIOPO = $91D9:$AD (Super Mario Bros., vidas)')

def rom_gg(prg16, chr8, mapper, semilla, cambios=()):
    """rom() con bytes puestos a mano en la PRG: cambios = ((desplazamiento, valor), ...)."""
    f, prg, chr_ = rom(prg16, chr8, mapper, semilla=semilla)
    prg = bytearray(prg)
    for o, v in cambios:
        prg[o] = v
    return f[:16] + bytes(prg) + chr_, bytes(prg), chr_

def con(prg, *cambios):
    p = bytearray(prg)
    for o, v in cambios:
        p[o] = v
    return bytes(p)

# GRANDE: 128 KiB (16 páginas de 8 KiB). En $8123 de cada página hay 0x10 + página, salvo las páginas 3 y 9 ($77); en $8200 hay
# 0x20 + página, salvo la 5 ($5A). Así una comparación solo casa donde debe.
cambios_g = [(p * 8192 + 0x123, 0x77 if p in (3, 9) else 0x10 + p) for p in range(16)]
cambios_g += [(p * 8192 + 0x200, 0x5A if p == 5 else 0x20 + p) for p in range(16)]
ROM_G = rom_gg(8, 8, 4, 23, cambios_g)
ROM_SMB = rom_gg(1, 1, 0, 21)
ROM_ZEL = rom_gg(2, 1, 0, 24)
ROM_LFN = rom_gg(2, 1, 0, 22, [(0x5000, 0xC3), (0x600F, 0x01)])
ROM_MUCHOS = rom_gg(1, 1, 0, 25)
ROM_SIN = rom_gg(2, 1, 0, 26)
ROM_NOGG = rom_gg(2, 1, 0, 27)
# MULTI: 32 KiB; en $9400 y $9700 de cada página de 8 KiB hay 0x40 + p y 0x70 + p (una comparación casa en una sola página)
ROM_MULTI = rom_gg(2, 1, 0, 28, [(p * 8192 + o, b + p) for p in range(4) for o, b in ((0x1400, 0x40), (0x1700, 0x70))])

grande = '\n'.join([
    '# trucos de prueba',
    gg_codigo(0x8123, 0xEE, 0x77) + '  ocho letras: solo donde casa la comparación',
    ' \t' + gg_codigo(0xC456, 0x99).lower() + '\tbanco final',
    gg_codigo(0x9000, 0x11) + '#seis letras fuera del último banco: saltado',
    '',
    ';otro comentario',
    'c789:44 crudo',
    '8200?5a:33',
    '8300?FE:01  nunca casa',
    '7FFF:12  dirección fuera de la PRG',
    'esto no es un código',
    '']) + '\n'
GG_SMB = 'SXIOPO  vidas infinitas\n'
c8 = gg_codigo(0x9400, 0x4F, 0x41)
GG_MULTI = '\n'.join([
    'SXIOPO+' + gg_codigo(0x9200, 0x21) + ' combo',                    # dos códigos con «+»
    'sxio-po\t' + c8[:4] + '-' + c8[4:],                               # guiones; código de 8 letras
    gg_codigo(0x9600, 0x61) + ', 9700?72:71 extra',                    # coma y un crudo con comparación
    gg_codigo(0x9800, 0x81) + 'AAAA  diez letras pegadas',             # solo letras, de otra longitud: no válido
    gg_codigo(0x9A00, 0x92) + ' vidas ' + gg_codigo(0x9B00, 0x93)]) + '\n'   # tras el comentario ya no se lee


def imagen_gg(nombre, roms, gg, carpeta=True):
    """SD con las ROMs (nombre -> datos) en la raíz y, en EDFC/GG, los archivos `gg` (nombre -> bytes)."""
    img = t / nombre
    subprocess.run(['sh', str(RAIZ / 'tools/bios/hacer_sd.sh'), str(img), '32', 'si', str(t / 'edfc')], check=True,
                   stdout=subprocess.DEVNULL)
    dest = f'{img}@@{8192 * 512}'
    f = t / 'tmp.bin'
    todo = [('EDFC/MAPS/100.RBF', rbf100)] + [(n, d) for n, d in roms.items()]
    if carpeta:
        subprocess.run(['mmd', '-i', dest, '::EDFC/GG'], check=True)
        todo += [('EDFC/GG/' + n, d) for n, d in gg.items()]
    for n, d in todo:
        f.write_bytes(d if isinstance(d, bytes) else d.encode())
        subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)
    return img

def lanzar_gg(img, nombre, tocar=None):
    m = menu3(img, nombre)
    if tocar:
        tocar(m)
    ok = lanzar(m)
    m.correr(300_000, nmi_cada=9000)
    return m, ok

def reg_gg(m):
    """El registro N8GG del banco 8: (firma, leídos, aplicados, saltados, no válidos, suma ok)."""
    r = bytes(m.prgram[0x10280:0x10289])
    return r[:4], tuple(r[4:8]), r[8] == (0x5A + sum(r[4:8])) & 0xFF

def prg_ok(m, esperada, texto):
    comprobar(bytes(m.prgrom[:len(esperada)]) == esperada, texto)

imgg = imagen_gg('gg.img', {'SMB.NES': ROM_SMB[0], 'ZELDA.NES': ROM_ZEL[0], 'Super Mario Bros 2.nes': ROM_LFN[0],
                            'GRANDE.NES': ROM_G[0], 'MULTI.NES': ROM_MULTI[0], 'MUCHOS.NES': ROM_MUCHOS[0], 'SINGG.NES': ROM_SIN[0],
                            'DOBLES.NES': ROM_MUCHOS[0]},
                 {'SMB.TXT': GG_SMB,
                  'ZELDA.TXT': 'sxiopo\n',
                  'SUPER MARIO BROS 2.TXT': 'sxiopo\r\n# nota\r\n\r\nC123:55\r\nD000?' + '%02X' % ROM_LFN[1][0x5000] + ':66\r\nE00F:77',
                  'GRANDE.TXT': grande, 'MULTI.TXT': GG_MULTI,
                  'MUCHOS.TXT': ''.join('%04X:%02X\n' % (0x8100 + i, i + 1) for i in range(40)),
                  'DOBLES.TXT': ''.join('%04X:%02X+%04X:%02X\n' % (0x8200 + 2 * i, 2 * i + 1, 0x8201 + 2 * i, 2 * i + 2) for i in range(20)),
                  'OTRO.TXT': 'sxiopo\n'})

# 1. NROM-128 con nombre 8.3: un código de 6 letras; el espejo de 16 KiB
m, ok = lanzar_gg(imgg, 'SMB.NES')
prg = con(ROM_SMB[1], (0x11D9, 0xAD))
comprobar(ok and m.mapper == 0, 'GG SMB.NES: se lanza igual')
prg_ok(m, prg, 'GG SMB.NES: SXIOPO pone $AD en 0x11D9 (PRG de 16 KiB) y no toca nada más')
comprobar(reg_gg(m) == (b'N8GG', (1, 1, 0, 0), True), f'GG SMB.NES: registro N8GG 1/1/0/0 ({reg_gg(m)})')
comprobar(solo_lectura(m) and not m.sd.escrituras, 'GG SMB.NES: nada se escribe en la tarjeta')
comprobar(bytes(m.chr[:len(ROM_SMB[2])]) == ROM_SMB[2] and (m.fpga.get(132), m.fpga.get(134)) == (0, 0),
          'GG SMB.NES: la CHR y los registros 132/134 quedan como siempre')

# 2. nombre 8.3 en minúsculas dentro del archivo, PRG de 32 KiB
m, ok = lanzar_gg(imgg, 'ZELDA.NES')
comprobar(ok and reg_gg(m) == (b'N8GG', (1, 1, 0, 0), True), f'GG ZELDA.NES: registro 1/1/0/0 ({reg_gg(m)})')
prg_ok(m, con(ROM_ZEL[1], (0x11D9, 0xAD)), 'GG ZELDA.NES (32 KiB): 0x11D9 = $AD')

# 3. nombre largo (otras mayúsculas), CR LF, crudos, comparación, último renglón sin salto
m, ok = lanzar_gg(imgg, 'Super Mario Bros 2.nes')
prg = con(ROM_LFN[1], (0x11D9, 0xAD), (0x4123, 0x55), (0x5000, 0x66), (0x600F, 0x77))
comprobar(ok and reg_gg(m) == (b'N8GG', (4, 4, 0, 0), True), f'GG nombre largo: registro 4/4/0/0 ({reg_gg(m)})')
prg_ok(m, prg, 'GG nombre largo: SXIOPO, C123:55 (CR LF), D000?CC:66 y E00F:77 sin salto final, 32 KiB')

# 4. PRG de 128 KiB: comparaciones por página y último banco
m, ok = lanzar_gg(imgg, 'GRANDE.NES')
cam = [(0x1C456, 0x99), (0x1C789, 0x44)]
cam += [(p * 8192 + 0x123, 0xEE) for p in (3, 9)] + [(5 * 8192 + 0x200, 0x33)]
prg = con(ROM_G[1], *cam)
comprobar(ok and m.mapper == 4 and reg_gg(m) == (b'N8GG', (6, 4, 2, 2), True), f'GG GRANDE.NES: registro 6/4/2/2 ({reg_gg(m)})')
prg_ok(m, prg, 'GG GRANDE.NES: 8 letras solo en las páginas 3 y 9; 6 letras $C456 y $C789 en el último banco; $9000 y la comparación sin casar, saltados; $7FFF no válido')

# 4b. varios códigos por línea, guiones, comas y comentario
m, ok = lanzar_gg(imgg, 'MULTI.NES')
prg = con(ROM_MULTI[1], (0x11D9, 0xAD), (0x1200, 0x21), (8192 + 0x1400, 0x4F), (0x1600, 0x61), (2 * 8192 + 0x1700, 0x71), (0x1A00, 0x92))
comprobar(ok and reg_gg(m) == (b'N8GG', (7, 7, 0, 1), True), f'GG varios por línea: registro 7/7/0/1 ({reg_gg(m)})')
prg_ok(m, prg, 'GG varios por línea: «+», «,», espacios y «-»; la comparación solo en su página; nada tras el comentario ni el de 10 letras')

# 5. más de 32 códigos: solo los 32 primeros
m, ok = lanzar_gg(imgg, 'MUCHOS.NES')
prg = con(ROM_MUCHOS[1], *[(0x100 + i, i + 1) for i in range(16)])
comprobar(ok and reg_gg(m) == (b'N8GG', (16, 16, 0, 0), True), f'GG 40 líneas: registro 16/16/0/0 ({reg_gg(m)})')
prg_ok(m, prg, 'GG 40 líneas: solo 16 trucos (uno por línea): se aplican los 16 primeros y los demás se ignoran')
m, ok = lanzar_gg(imgg, 'DOBLES.NES')
prg = con(ROM_MUCHOS[1], *[(0x200 + i, i + 1) for i in range(32)])
comprobar(ok and reg_gg(m) == (b'N8GG', (32, 32, 0, 0), True), f'GG 20 líneas de 2 códigos: registro 32/32/0/0 ({reg_gg(m)})')
prg_ok(m, prg, 'GG 20 líneas de 2 códigos: 16 trucos y 32 códigos: se aplican los 32 primeros y los demás se ignoran')

# 6. sin archivo para ese juego (la carpeta existe) y sin la carpeta EDFC/GG: el lanzamiento es el de siempre
m, ok = lanzar_gg(imgg, 'SINGG.NES')
prg_ok(m, ROM_SIN[1], 'GG sin archivo para el juego: PRG intacta')
comprobar(ok and reg_gg(m) == (b'N8GG', (0, 0, 0, 0), True), f'GG sin archivo: registro 0/0/0/0 ({reg_gg(m)})')
img_sin = imagen_gg('gg_sin.img', {'SMB.NES': ROM_SMB[0]}, {}, carpeta=False)
m, ok = lanzar_gg(img_sin, 'SMB.NES')
prg_ok(m, ROM_SMB[1], 'GG sin la carpeta EDFC/GG: PRG intacta')
comprobar(ok and reg_gg(m) == (b'N8GG', (0, 0, 0, 0), True) and solo_lectura(m), f'GG sin carpeta: registro 0/0/0/0 y la SD solo se lee ({reg_gg(m)})')

# 7. el overlay ilegible (OS.BIN de otra compilación): el juego se lanza igual, sin parches, y el registro viejo no se queda
def estropear(m):
    m.prgram[0x10280:0x10289] = b'N8GG' + bytes([1, 1, 0, 0, 0x5A + 2])        # un registro de un lanzamiento anterior
    tocar_ovl(m, 3)
m, ok = lanzar_gg(imgg, 'SMB.NES', estropear)
prg_ok(m, ROM_SMB[1], 'GG con el overlay de otra compilación: el juego se lanza igual, sin parches')
comprobar(ok and m.mapper == 0 and bytes(m.prgram[0x10280:0x10284]) != b'N8GG' and not m.sd.escrituras,
          'GG con el overlay ilegible: el registro de la vez anterior se invalida y no se escribe nada')


# ------------------------------------------------------------------ pantalla de trucos (Start), activar y desactivar, resultados, aviso
# Cada línea con códigos es un truco: nombre = lo que sigue a los códigos (o los códigos); hasta 16. Los desactivados se guardan por juego
# en N8GT ($6210) y el resultado de cada uno del último lanzamiento, en N8GG ($6280, +13 trucos y +14..+17 dos bits por truco).
GGT = {'en': dict(tit='Cheats: ', ok='applied', no='not found', mal='invalid', a1='Up/Down  A: on/off', a2='Start: launch  B: back',
                  av1='Cheats on: #', av2='Invalid: #', vacio='No cheats in the file'),
       'es': dict(tit='Trucos: ', ok='aplicado', no='no hallado', mal='no válido', a1='Arriba/abajo  A: sí/no', a2='Start: lanzar  B: volver',
                  av1='Trucos activos: #', av2='No válidos: #', vacio='El archivo no tiene trucos'),
       'pt': dict(tit='Truques: ', ok='aplicado', no='não achado', mal='inválido', a1='Cima/baixo  A: sim/não', a2='Start: iniciar  B: voltar',
                  av1='Truques ativos: #', av2='Inválidos: #', vacio='O arquivo não tem truques'),
       'de': dict(tit='Cheats: ', ok='aktiv', no='fehlt', mal='ungültig', a1='Hoch/runter  A: ein/aus', a2='Start: Spiel  B: zurück',
                  av1='Cheats aktiv: #', av2='Ungültig: #', vacio='Datei ohne Cheats'),
       'fr': dict(tit='Codes : ', ok='appliqué', no='introuvé', mal='non valide', a1='Haut/bas  A : oui/non', a2='Start : lancer  B : retour',
                  av1='Codes actifs : #', av2='Non valides : #', vacio='Fichier sans codes'),
       'pl': dict(tit='Kody: ', ok='aktywny', no='brak', mal='błędny', a1='Góra/dół  A: wł./wył.', a2='Start: graj  B: wróć',
                  av1='Aktywne kody: #', av2='Błędne: #', vacio='Brak kodów w pliku'),
       'ru': dict(tit='Коды: ', ok='применён', no='не найден', mal='неверный', a1='Вверх/вниз  A: вкл/выкл', a2='Start: играть  B: назад',
                  av1='Включено кодов: #', av2='Неверных: #', vacio='В файле нет кодов')}

def gg_clave(nombre8):
    h = 5381
    for c in nombre8.ljust(8).encode()[:8]:
        h = (h * 33 + c) & 0xFFFFFFFF
    return h.to_bytes(4, 'little')

def gt_tabla(m):
    """N8GT: (¿válida?, [(clave, máscara) x 16])."""
    r = bytes(m.prgram[0x10210:0x10275])
    ok = r[:4] == b'N8GT' and (0x5A + sum(r[4:100])) & 0xFF == r[100]
    return ok, [(r[4 + 6 * i:8 + 6 * i], r[8 + 6 * i] | r[9 + 6 * i] << 8) for i in range(16)]

def gt_con(entradas):
    """Los bytes de una N8GT válida con esas entradas (clave, máscara); el resto vacío."""
    r = bytearray(b'N8GT' + bytes(96) + b'\x00')
    for i, (k, mk) in enumerate(entradas):
        r[4 + 6 * i:8 + 6 * i] = k
        r[8 + 6 * i:10 + 6 * i] = mk.to_bytes(2, 'little')
    r[100] = (0x5A + sum(r[4:100])) & 0xFF
    return bytes(r)

def gg_res(m):
    """N8GG ampliado: (¿firma y las dos sumas bien?, clave, trucos, resultado de cada truco)."""
    r = bytes(m.prgram[0x10280:0x10293])
    ok = (r[:4] == b'N8GG' and r[8] == (0x5A + sum(r[4:8])) & 0xFF and r[18] == (0x5A + sum(r[9:18])) & 0xFF)
    return ok, r[9:13], r[13], [(r[14 + i // 4] >> (2 * (i % 4))) & 3 for i in range(16)]

def tr_fila(marca, nombre, estado=''):
    """Una fila de la pantalla de trucos: el nombre en 15 columnas con resultado y en 26 sin él (cortado con «…»)."""
    w = 15 if estado else 26
    if len(nombre) > w:
        nombre = nombre[:w - 1] + '…'
    return (f'[{marca}] ' + nombre.ljust(w) + ' ' + estado).strip()

def filas_tr(pan, n=16):
    return [fila_texto(pan, 6 + i) for i in range(n)]

def empieza_start(m, despues=600_000):
    pulsa(m, 0x10, despues)
    return m.pantalla()

def espera_tecla(m, mascara):
    toca(m, mascara)
    m.correr(60_000, nmi_cada=9000)

def lanza_hasta(m, boton):
    """Mantiene `boton` hasta que el juego corre (mapper != $FF) y lo suelta."""
    m.pad = boton
    r = m.correr(8_000_000, solo_es(lambda m: m.mapper != 0xFF), nmi_cada=9000)
    m.pad = 0
    m.correr(300_000, nmi_cada=9000)
    return r == 'parada'

cam_tr = [(p * 8192 + 0x200, 0x10 + p) for p in range(4)]
ROM_TR = rom_gg(2, 1, 0, 31, cam_tr)
c8n = gg_codigo(0x8200, 0x11, 0x77)                  # la comparación $77 no casa en ninguna página: no encontrado
TXT_TR = '\n'.join([
    '# Trucos de prueba', 'SXIOPO  vidas infinitas', '', c8n + ' # nunca casa', 'c123:55',
    'SXIOPO+' + gg_codigo(0x9200, 0x21) + ' # dos codigos con un nombre muy largo', 'esto no es un truco', '7FFF:12 mala direccion',
    'QQQQQQ # hola mundo', ';fin']) + '\n'
ROM_VACIO = rom_gg(2, 1, 0, 32)
TXT_MUCHOS = ''.join('%04X:%02X  truco %d\n' % (0x8100 + i, i + 1, i) for i in range(20))
img2 = imagen_gg('gg2.img', {'TRUCOS.NES': ROM_TR[0], 'SMB.NES': ROM_SMB[0], 'SINGG.NES': ROM_SIN[0], 'VACIO.NES': ROM_VACIO[0],
                             'MUCHOS.NES': ROM_MUCHOS[0], 'Super Mario Bros 2.nes': ROM_LFN[0], 'SOLO.FDS': b'\x00' * 100},
                 {'TRUCOS.TXT': TXT_TR, 'SMB.TXT': GG_SMB, 'VACIO.TXT': '# nada\n;\n\n', 'MUCHOS.TXT': TXT_MUCHOS,
                  'SUPER MARIO BROS 2.TXT': 'sxiopo  nombre largo\n', 'SOLO.TXT': 'sxiopo\n'})
KT = gg_clave('TRUCOS')
ESP = GGT['es']
NOMBRES_TR = ['vidas infinitas', 'nunca casa', 'c123:55', 'dos codigos con un nombre muy largo', 'esto no es un truco',
              '7FFF:12 mala direccion', 'hola mundo']   # (el último, no válido: su nombre es lo que sigue al «#»)

# 1. Start abre la pantalla: título, una fila por truco (los no válidos con «-» y su texto), la primera en rojo, la ayuda; nada se lanza
m = menu3(img2, 'TRUCOS.NES')
v = Vigilante(m)
pan = empieza_start(m)
comprobar(m.mapper == 0xFF and m.ppu_mask & 0x08 and m.rojas() == {6} and fila_texto(pan, 4) == 'Trucos: TRUCOS'
          and fila_texto(pan, 26) == ESP['a1'] and fila_texto(pan, 27) == ESP['a2'] and 'Raíz' not in pan,
          f'GG Start: la pantalla de trucos (título con el juego, ayuda, primera fila en rojo) y no se lanza nada ({fila_texto(pan, 4)})')
comprobar(filas_tr(pan) == [tr_fila('x', NOMBRES_TR[0]), tr_fila('x', NOMBRES_TR[1]), tr_fila('x', NOMBRES_TR[2]), tr_fila('x', NOMBRES_TR[3]),
                            tr_fila('-', NOMBRES_TR[4], ESP['mal']), tr_fila('-', NOMBRES_TR[5], ESP['mal']), tr_fila('-', NOMBRES_TR[6], ESP['mal'])]
          + [''] * 9, f'GG pantalla: siete trucos (nombres tras los códigos o «#»; sin nombre, los códigos; cortados con «…»; tres no válidos) ({filas_tr(pan)[:8]})')
volcados_gg = [('pantalla de trucos (español)', pan)]
comprobar(max(len(l[3:]) for l in pan.split('\n')) <= 31 and solo_lectura(m), 'GG pantalla: cabe en 30 columnas y la SD solo se lee')
ok_t, tabla = gt_tabla(m)
comprobar(ok_t and all(k == bytes(4) for k, _ in tabla), 'GG pantalla: sin cambios todavía, N8GT sin entradas')

# 2. A activa o desactiva; se guarda al momento (N8GT, el más reciente primero); los no válidos no cambian; abajo y arriba dan la vuelta
espera_tecla(m, 0x80)
pan = m.pantalla()
ok_t, tabla = gt_tabla(m)
comprobar(fila_texto(pan, 6) == tr_fila(' ', NOMBRES_TR[0]) and ok_t and tabla[0] == (KT, 1) and all(k == bytes(4) for k, _ in tabla[1:]),
          f'GG A: el primero queda desactivado ([ ]) y N8GT lo guarda con la clave del juego ({tabla[0]})')
espera_tecla(m, 0x04)
comprobar(m.rojas() == {7}, 'GG abajo: la fila elegida pasa a la segunda (en rojo)')
espera_tecla(m, 0x04)
espera_tecla(m, 0x80)                                      # el tercero (c123:55): desactivado
ok_t, tabla = gt_tabla(m)
comprobar(m.rojas() == {8} and fila_texto(m.pantalla(), 8) == tr_fila(' ', NOMBRES_TR[2]) and tabla[0] == (KT, 5), f'GG: el tercero desactivado, máscara 5 ({tabla[0]})')
espera_tecla(m, 0x80)
espera_tecla(m, 0x80)
comprobar(fila_texto(m.pantalla(), 8) == tr_fila(' ', NOMBRES_TR[2]) and gt_tabla(m)[1][0] == (KT, 5), 'GG: A dos veces más lo deja como estaba (desactivado) y la máscara no cambia')
for _ in range(2):
    espera_tecla(m, 0x04)                                  # hasta el quinto (no válido)
espera_tecla(m, 0x80)
comprobar(m.rojas() == {10} and fila_texto(m.pantalla(), 10) == tr_fila('-', NOMBRES_TR[4], ESP['mal']) and gt_tabla(m)[1][0] == (KT, 5),
          'GG: A sobre un truco no válido no hace nada')
for _ in range(3):
    espera_tecla(m, 0x04)
comprobar(m.rojas() == {6}, 'GG abajo desde el último: da la vuelta al primero')
espera_tecla(m, 0x08)
comprobar(m.rojas() == {12}, 'GG arriba desde el primero: da la vuelta al último')
comprobar(v.fuera == 0, f'GG: cambiar de fila y de casilla escribe en la PPU solo en el VBlank (máximo {v.max_ppu} ciclos)')
v.quitar()

# 3. B vuelve al menú tal como estaba (la lista, el cursor sobre el juego); Start otra vez: la máscara sigue
pulsa(m, 0x40, 600_000)
pan = m.pantalla()
comprobar(m.mapper == 0xFF and cursor_en(pan, 'TRUCOS') and cabecera(pan) == 'Raíz 1/1' and 'Trucos:' not in pan and m.ppu_mask & 0x08,
          'GG B: vuelve al menú (la lista, el cursor sobre el juego), sin la pantalla de trucos')
pan = empieza_start(m)
comprobar(filas_tr(pan)[:4] == [tr_fila(' ', NOMBRES_TR[0]), tr_fila('x', NOMBRES_TR[1]), tr_fila(' ', NOMBRES_TR[2]), tr_fila('x', NOMBRES_TR[3])]
          and m.rojas() == {6}, 'GG: al abrirla otra vez, la máscara guardada (el primero y el tercero desactivados) y la elegida otra vez la primera')

# 4. Start lanza con lo elegido: los desactivados no se tocan; resultado por truco en N8GG
comprobar(lanza_hasta(m, 0x10), 'GG Start en la pantalla de trucos: lanza el juego')
prg_ok(m, con(ROM_TR[1], (0x11D9, 0xAD), (0x1200, 0x21)), 'GG: sin los desactivados (el $91D9 solo por el truco de dos códigos; el c123:55, no), con los activados')
comprobar(reg_gg(m) == (b'N8GG', (3, 2, 1, 2), True), f'GG lanzamiento: leídos 3, aplicados 2, saltados 1, no válidos 2 ({reg_gg(m)})')
ok_r, kr, ntr, res = gg_res(m)
comprobar(ok_r and kr == KT and ntr == 7 and res[:7] == [0, 2, 0, 1, 3, 3, 3] and not any(res[7:]),
          f'GG N8GG ampliado: clave del juego, 7 trucos y un resultado por cada uno (desactivado 0, no encontrado 2, aplicado 1, no válido 3) ({res[:8]})')
comprobar(solo_lectura(m) and not m.sd.escrituras, 'GG: nada se escribe en la tarjeta (ni al guardar los trucos)')

# 5. de vuelta al menú: los resultados en la pantalla, junto a cada truco (los desactivados, sin ellos)
pan = volver(m)
comprobar('vuelta de juego' in pan and cursor_en(pan, 'TRUCOS'), 'GG: RESET en el juego: vuelve al menú con el cursor sobre él')
pan = empieza_start(m)
comprobar(filas_tr(pan)[:7] == [tr_fila(' ', NOMBRES_TR[0]), tr_fila('x', NOMBRES_TR[1], ESP['no']), tr_fila(' ', NOMBRES_TR[2]),
                                tr_fila('x', NOMBRES_TR[3], ESP['ok']), tr_fila('-', NOMBRES_TR[4], ESP['mal']), tr_fila('-', NOMBRES_TR[5], ESP['mal']),
                                tr_fila('-', NOMBRES_TR[6], ESP['mal'])],
          f'GG: la pantalla enseña el resultado del último lanzamiento (no hallado, aplicado, no válido) ({filas_tr(pan)[:7]})')
pulsa(m, 0x40, 600_000)

# 6. A sobre el juego lanza directo, con el aviso de los activados (2) y de los no válidos (3) antes de lanzar
v = Vigilante(m)
m.pad = 0x80
m.correr(600_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(m.mapper == 0xFF and fila_texto(pan, 26) == ESP['av1'].replace('#', '2') and fila_texto(pan, 27) == ESP['av2'].replace('#', '3'),
          f'GG A: aviso antes de lanzar («{fila_texto(pan, 26)}» / «{fila_texto(pan, 27)}»)')
comprobar(v.fuera == 0 and v.apaga == 0, f'GG aviso: escribe en la PPU solo en el VBlank (máximo {v.max_ppu} ciclos) y sin apagar la pantalla')
v.quitar()
m.pad = 0

class VigiaCarga:
    """Durante la carga: escrituras de la copia de la PRG (ventana $4800, antes de la CHR) con la pantalla encendida, escrituras a la PPU con ella encendida,
    pantalla encendida mientras se configura el FPGA y PPUMASK al poner el mapper (reg 131)."""
    def __init__(self, m):
        self.m, self.prg, self.prg_vista, self.ppu_vista, self.cfg_vista, self.mask_salto = m, 0, 0, 0, 0, None
        self.chr = False                  # ¿ya se escribe la CHR? (después, los parches de los trucos no son la copia)
        self._wr = m.cpu.wr
        m.cpu.wr = self.wr
    def quitar(self):
        self.m.cpu.wr = self._wr
    def wr(self, a, v):
        on = self.m.ppu_mask & 0x08
        if 0x2000 <= a < 0x4000 and (a & 7) == 7:
            self.chr = True
        if 0x4800 <= a < 0x5000 and not self.chr:
            self.prg += 1
            self.prg_vista += bool(on)
        if 0x2000 <= a < 0x4000 and (a & 7) in (6, 7) and on:
            self.ppu_vista += 1
        if self.m.configurando and on:
            self.cfg_vista += 1
        if 0x4400 <= a <= 0x45FF and self.m.sel == 131 and self.mask_salto is None:
            self.mask_salto = self.m.ppu_mask
        self._wr(a, v)

vc = VigiaCarga(m)
comprobar(lanza_hasta(m, 0x80), 'GG A: tras el aviso se lanza')
vc.quitar()
comprobar(vc.prg > 0 and vc.prg_vista == vc.prg and vc.ppu_vista == 0 and vc.cfg_vista == 0 and vc.mask_salto == 0,
          f'GG A: el aviso sigue a la vista mientras se copia la PRG ({vc.prg_vista} de {vc.prg} escrituras), apagada al configurar el '
          f'FPGA y al copiar la CHR (PPU con ella encendida: {vc.ppu_vista}; configurando: {vc.cfg_vista}) y el juego empieza con ella apagada ({vc.mask_salto})')
prg_ok(m, con(ROM_TR[1], (0x11D9, 0xAD), (0x1200, 0x21)), 'GG A: con los mismos trucos activos')

# 7. apagar y encender (la PRG-RAM con pila): la máscara, el resultado y la opción siguen
ram = bytearray(m.prgram)
m2, ok2 = encender(bytes(m.sd.img), prgram=ram)
ir_a_nombre(m2, 'TRUCOS')
pan = empieza_start(m2)
comprobar(filas_tr(pan)[:4] == [tr_fila(' ', NOMBRES_TR[0]), tr_fila('x', NOMBRES_TR[1], ESP['no']), tr_fila(' ', NOMBRES_TR[2]),
                                tr_fila('x', NOMBRES_TR[3], ESP['ok'])], 'GG tras apagar y encender: la opción sigue en Sí, la máscara y los resultados también')

# 8. sin archivo, otra cosa que un .nes, archivo sin trucos, más de 16 trucos
m = menu3(img2, 'SINGG.NES')
comprobar(lanzar(m, 0x10) and m.mapper == 0, 'GG Start sin archivo para el juego: lanza como siempre (sin pantalla de trucos)')
m = menu3(img2, 'SOLO.FDS')
pulsa(m, 0x10, 600_000)
comprobar('Trucos:' not in m.pantalla(), 'GG Start sobre un .fds con archivo de trucos: no abre la pantalla')
m = menu3(img2, 'VACIO.NES')
pan = empieza_start(m)
comprobar(fila_texto(pan, 6) == ESP['vacio'] and fila_texto(pan, 7) == '' and m.mapper == 0xFF and m.ppu_mask & 0x08,
          f'GG archivo sin trucos (solo comentarios): la pantalla lo dice ({fila_texto(pan, 6)})')
comprobar(lanza_hasta(m, 0x10) and bytes(m.prgrom[:len(ROM_VACIO[1])]) == ROM_VACIO[1], 'GG archivo sin trucos: Start lanza el juego sin tocarlo')
m = menu3(img2, 'MUCHOS.NES')
pan = empieza_start(m)
comprobar(filas_tr(pan, 17)[:16] == [tr_fila('x', f'truco {i}') for i in range(16)] and fila_texto(pan, 22) == '' and fila_texto(pan, 23) == '',
          'GG más de 16 líneas: la pantalla lista 16 trucos (filas 6-21) y se ignoran las demás')
volcados_gg.append(('pantalla de trucos con 16 trucos', pan))
pulsa(m, 0x40, 600_000)
comprobar(lanza_hasta(m, 0x80), 'GG A sobre un juego de 16 trucos: lo lanza')
comprobar(gg_res(m)[2] == 16 and reg_gg(m)[1] == (16, 16, 0, 0), f'GG 16 trucos: N8GG con 16 trucos ({gg_res(m)[2]}, {reg_gg(m)})')

# 9. nombre largo (la clave sale de su resumen); la tabla guarda los últimos 16 (el más reciente primero)
m = menu3(img2, 'Super Mario Bros 2.nes')
pan = empieza_start(m)
comprobar(fila_texto(pan, 4) == 'Trucos: Super Mario Bros 2' and fila_texto(pan, 6) == tr_fila('x', 'nombre largo'),
          f'GG nombre largo: el título lleva el nombre del juego ({fila_texto(pan, 4)})')
espera_tecla(m, 0x80)
ok_t, tabla = gt_tabla(m)
comprobar(ok_t and tabla[0][1] == 1 and tabla[0][0] != KT and tabla[1][0] == bytes(4), 'GG nombre largo: su entrada de N8GT lleva otra clave que la del 8.3')
pulsa(m, 0x40, 600_000)
ram_t = gt_con([(bytes([i + 1, 0, 0, i]), 1 + i) for i in range(16)])
m, _ = arrancar(img2)
m.prgram[0x10210:0x10275] = ram_t
m.correr(PASOS, nmi_cada=9000)
m.n_cfg = len(m.fpga_cfgs)
ir_a_nombre(m, 'TRUCOS')
pan = empieza_start(m)
espera_tecla(m, 0x80)
ok_t, tabla = gt_tabla(m)
comprobar(ok_t and tabla[0] == (KT, 1) and tabla[1:] == [(bytes([i + 1, 0, 0, i]), 1 + i) for i in range(15)],
          'GG N8GT llena (16 juegos): el juego nuevo va el primero, los demás un puesto más abajo y el más antiguo se pierde')
espera_tecla(m, 0x80)
ok_t, tabla = gt_tabla(m)
comprobar(ok_t and tabla[0] == (KT, 0) and len(tabla) == 16, 'GG: volver a activarlo deja su máscara a 0 (la entrada sigue la primera)')
pulsa(m, 0x40, 600_000)
ram_t = gt_con([(bytes([i + 1, 0, 0, i]), 1 + i) for i in range(5)] + [(KT, 6)] + [(bytes([i + 20, 0, 0, i]), 1) for i in range(10)])
m, _ = arrancar(img2)
m.prgram[0x10210:0x10275] = ram_t
m.correr(PASOS, nmi_cada=9000)
m.n_cfg = len(m.fpga_cfgs)
ir_a_nombre(m, 'TRUCOS')
pan = empieza_start(m)
comprobar(filas_tr(pan)[:4] == [tr_fila('x', NOMBRES_TR[0]), tr_fila(' ', NOMBRES_TR[1]), tr_fila(' ', NOMBRES_TR[2]), tr_fila('x', NOMBRES_TR[3])],
          'GG: la máscara de un juego que ya estaba en la tabla (en el puesto 6) se lee bien')
espera_tecla(m, 0x80)
ok_t, tabla = gt_tabla(m)
comprobar(ok_t and tabla[0] == (KT, 7) and tabla[1:6] == [(bytes([i + 1, 0, 0, i]), 1 + i) for i in range(5)] and len(set(k for k, _ in tabla)) == 16,
          'GG N8GT: el juego que ya estaba sube al primer puesto (sin duplicarse) y los anteriores bajan uno')
pulsa(m, 0x40, 600_000)
m, _ = arrancar(img2)
bad = bytearray(ram_t)
bad[100] ^= 0xFF
m.prgram[0x10210:0x10275] = bad
m.correr(PASOS, nmi_cada=9000)
m.n_cfg = len(m.fpga_cfgs)
ir_a_nombre(m, 'TRUCOS')
pan = empieza_start(m)
comprobar(filas_tr(pan)[:4] == [tr_fila('x', NOMBRES_TR[i]) for i in range(4)], 'GG N8GT con la suma mal: se descarta y todos los trucos empiezan activados')
espera_tecla(m, 0x80)
ok_t, tabla = gt_tabla(m)
comprobar(ok_t and tabla[0] == (KT, 1) and all(k == bytes(4) for k, _ in tabla[1:]), 'GG N8GT con la suma mal: se rehace con solo el juego de ahora')

# 10. los siete idiomas: título, ayuda, resultados y aviso
for n, idioma in enumerate(IDIOMAS):
    T = GGT[idioma]
    m, _ = arrancar(img2, idioma=n)
    m.correr(PASOS, nmi_cada=9000)
    m.n_cfg = len(m.fpga_cfgs)
    ir_a_nombre(m, 'TRUCOS')
    pan = empieza_start(m)
    comprobar(fila_texto(pan, 4) == T['tit'].strip() + ' TRUCOS' and fila_texto(pan, 26) == T['a1'] and fila_texto(pan, 27) == T['a2']
              and fila_texto(pan, 10) == tr_fila('-', NOMBRES_TR[4], T['mal']), f'GG ({idioma}) pantalla de trucos: título, ayuda y «{T["mal"]}»')
    volcados_gg.append((f'pantalla de trucos ({idioma})', pan))
    comprobar(all(len(l[3:]) <= 31 for l in pan.split('\n')), f'GG ({idioma}) pantalla de trucos: cabe en 30 columnas')
    pulsa(m, 0x40, 600_000)
    m.pad = 0x80
    m.correr(600_000, nmi_cada=9000)
    pan = m.pantalla()
    comprobar(fila_texto(pan, 26) == T['av1'].replace('#', '4') and fila_texto(pan, 27) == T['av2'].replace('#', '3'),
              f'GG ({idioma}) aviso: «{fila_texto(pan, 26)}» / «{fila_texto(pan, 27)}»')
    volcados_gg.append((f'aviso al lanzar ({idioma})', pan))
    m.pad = 0
    comprobar(lanza_hasta(m, 0x80), f'GG ({idioma}): tras el aviso, el juego se lanza')
    pan = volver(m)
    pan = empieza_start(m)
    comprobar(fila_texto(pan, 7) == tr_fila('x', NOMBRES_TR[1], T['no']) and fila_texto(pan, 9) == tr_fila('x', NOMBRES_TR[3], T['ok']),
              f'GG ({idioma}) resultados: «{T["no"]}» y «{T["ok"]}»')
m, _ = arrancar(img2, idioma=1)
m.correr(PASOS, nmi_cada=9000)
m.n_cfg = len(m.fpga_cfgs)
ir_a_nombre(m, 'VACIO')
volcados_gg.append(('pantalla de trucos sin trucos (español)', empieza_start(m)))

# 11. con la opción en No (de fábrica): Start y A lanzan como siempre, nada se aplica ni se avisa y el registro no se escribe
GG_ON[0] = False
m = menu3(img2, 'TRUCOS.NES')
comprobar(lanza_hasta(m, 0x10) and bytes(m.prgrom[:len(ROM_TR[1])]) == ROM_TR[1], 'GG opción en No: Start lanza el juego sin pantalla de trucos y sin aplicar nada')
comprobar(bytes(m.prgram[0x10280:0x10284]) != b'N8GG' and solo_lectura(m), 'GG opción en No: no se escribe el registro N8GG y la SD solo se lee')
m = menu3(img2, 'SMB.NES')
m.pad = 0x80
m.correr(600_000, nmi_cada=9000)
comprobar(fila_texto(m.pantalla(), 26) != ESP['av1'].replace('#', '1'), 'GG opción en No: A no muestra ningún aviso')
m.pad = 0
comprobar(lanza_hasta(m, 0x80), 'GG opción en No: A lanza')
prg_ok(m, ROM_SMB[1], 'GG opción en No: A lanza el juego sin parches')

# 12. parches de compatibilidad (gg.s: compat), también con los trucos en No: Creatom (TXC, 132) lee $4100, que en el N8 de NES
# no llega a la CPU; el JMP de su comprobación (PRG 0x8028) pasa a BIT. Otra ROM 132 sin la misma firma no se toca.
ROM_CR = rom_gg(4, 2, 132, 31, [(0x8026, 0xF0), (0x8027, 0x03), (0x8028, 0x4C), (0x8029, 0x53)])
ROM_CR2 = rom_gg(4, 2, 132, 32, [(0x8026, 0xF0), (0x8027, 0x03), (0x8028, 0x4C), (0x8029, 0x54)])
ROM_F15 = rom_gg(2, 4, 173, 35, list(zip(range(0x8BB, 0x8BF), (0xF0, 0x01, 0x40, 0x20))) + list(zip(range(0x56B8, 0x56BC), (0x94, 0xFB, 0, 3))))
ROM_VBV = rom_gg(2, 4, 172, 36, list(zip(range(0x1DD, 0x1E1), (0xF0, 3, 0x4C, 1))) + list(zip(range(0x36B, 0x36F), (0xF0, 3, 0x4C, 2))))
SW_ = [b * 0x8000 + o for b in range(4) for o in (0x3703, 0x43AD)]
ROM_SW = rom_gg(8, 16, 36, 37, [(o + i, v) for o in SW_ for i, v in enumerate((0x95, 0xFF, 0xD0, 0xF4))])
ROM_SCR = rom(16, 0, 4, semilla=34, cola=[0x08, 0, 0, 0x07, 0x08, 0, 0, 0, 0])   # NES 2.0: 16 KiB de CHR-RAM (Stunt Car Racer)
ROM_MA = rom(16, 20, 4, semilla=33)                 # 256 KiB + 160 KiB, como Mario Adventure (CHR que no es potencia de 2)
mapr_c = bytearray(maprout)
mapr_c[36] = mapr_c[172] = mapr_c[173] = 100
(t / 'edfc/MAPROUT.BIN').write_bytes(mapr_c)
imgc = imagen_gg('compat.img', {'CREATOM.NES': ROM_CR[0], 'OTRO132.NES': ROM_CR2[0], 'MA160.NES': ROM_MA[0], 'SCR16.NES': ROM_SCR[0],
                              'F15.NES': ROM_F15[0], 'VBV.NES': ROM_VBV[0], 'STRIKE.NES': ROM_SW[0]}, {}, carpeta=False)
(t / 'edfc/MAPROUT.BIN').write_bytes(maprout)
m, ok = lanzar_gg(imgc, 'CREATOM.NES')
comprobar(ok and m.mapper == 132, f'compat: Creatom (132) se lanza ({ok}, {m.mapper})')
prg_ok(m, con(ROM_CR[1], (0x8028, 0x2C)), 'compat: Creatom (132) con los trucos en No: el JMP de la protección pasa a BIT y nada más')
comprobar(bytes(m.prgram[0x10280:0x10284]) != b'N8GG' and solo_lectura(m), 'compat: sin registro N8GG y la SD solo se lee')
m, ok = lanzar_gg(imgc, 'OTRO132.NES')
prg_ok(m, ROM_CR2[1], 'compat: otra ROM 132 sin la firma completa no se toca')
for nom_, rom_, cam_, txt_ in (('F15.NES', ROM_F15, [(0x8BD, 0xEA), (0x56BA, 0x4A)], 'F-15 City War (173): el RTI pasa a NOP y $0300 a $034A'),
                              ('VBV.NES', ROM_VBV, [(0x1DF, 0x2C), (0x36D, 0x2C)], 'Venice Beach Volleyball (172): los dos JMP pasan a BIT'),
                              ('STRIKE.NES', ROM_SW, [(o + 2, 0x24) for o in SW_], 'Strike Wolf (36): los ocho BNE pasan a BIT')):
    m, ok = lanzar_gg(imgc, nom_)
    comprobar(ok, f'compat: {nom_} se lanza')
    prg_ok(m, con(rom_[1], *cam_), f'compat: {txt_} y nada más')
m, ok = lanzar_gg(imgc, 'MA160.NES')
comprobar(ok and (m.fpga.get(132), m.fpga.get(133)) == (15, 31) and bytes(m.chr[:len(ROM_MA[2])]) == ROM_MA[2],
          f'256K+160K: máscara PRG 15 y CHR 31 (la potencia de 2 siguiente, no 19 = %10011) ({m.fpga.get(132)}, {m.fpga.get(133)})')
m, ok = lanzar_gg(imgc, 'SCR16.NES')
comprobar(ok and m.fpga.get(133) == 0x81, f'NES 2.0 con 16 KiB de CHR-RAM: reg 133 = $81 (bit 7 y máscara de 2 bancos) ({m.fpga.get(133)})')

# 12. la opción en la pantalla de opciones: entre «Último juego tras RESET» y «Volumen»; ◀ ▶; se guarda en N8OP +6 bit 7
m = opc_abre()
baja(m, 6)
pan = m.pantalla()
comprobar(m.rojas() == ROJO_OPC['gg'] and fila_texto(pan, FILA_OPC['gg']) == gg_fila(0) and desc_ok(pan, 'gg') and fila_texto(pan, FILA_OPC['volumen']) == tx('o_vol'),
          f'opciones: Trucos Game Genie (en rojo, «No» de fábrica, con su nota) ({gg_fila(0)})')
baja(m, 1, 0x01)
comprobar(fila_texto(m.pantalla(), FILA_OPC['gg']) == gg_fila(1) and m.rojas() == ROJO_OPC['gg'], 'opciones: ▶ en Trucos Game Genie: Sí')
baja(m, 1, 0x01)
comprobar(fila_texto(m.pantalla(), FILA_OPC['gg']) == gg_fila(0), 'opciones: ▶ otra vez: No')
baja(m, 1, 0x02)
comprobar(fila_texto(m.pantalla(), FILA_OPC['gg']) == gg_fila(1), 'opciones: ◀ también cambia: Sí')
baja(m, 5, 0x08)
baja(m, 1, 0x01)                                      # el diagnóstico: Sí (no debe tocar el bit 7)
baja(m, 5)
comprobar(fila_texto(m.pantalla(), FILA_OPC['gg']) == gg_fila(1), 'opciones: encender el diagnóstico no cambia los trucos')
baja(m, 1, 0x02)
comprobar(fila_texto(m.pantalla(), FILA_OPC['gg']) == gg_fila(0), 'opciones: ◀ en Trucos Game Genie: No')
baja(m, 1, 0x01)
pulsa(m, 0x40, 400_000)
comprobar(opc_bits_guardados(m) == 1 | 0x80 | LB and opc_guardado(m) == 4, f'opciones: B guarda el bit 7 (trucos en Sí) sin tocar los demás ({opc_bits_guardados(m)})')
ram = bytearray(m.prgram)
m2, ok2 = encender(bytes(m.sd.img), prgram=ram)
sel_start(m2)
baja(m2, 6)
comprobar(fila_texto(m2.pantalla(), FILA_OPC['gg']) == gg_fila(1), 'opciones: tras apagar y encender, Trucos Game Genie sigue en Sí')
volcados_gg.append(('opciones con Trucos Game Genie elegida', m2.pantalla()))
baja(m2, 5, 0x08)
baja(m2, 1, 0x02)                                     # el diagnóstico a No: el bit 7 se queda
pulsa(m2, 0x40, 400_000)
comprobar(opc_bits_guardados(m2) == 0x80 | LB, f'opciones: apagar el diagnóstico no apaga los trucos ({opc_bits_guardados(m2)})')
m4, _ = encender(pathlib.Path(img2).read_bytes(), prgram=bytearray(m2.prgram))          # (la tarjeta con TRUCOS.NES y las opciones de recién)
ir_a_nombre(m4, 'TRUCOS')
comprobar('Trucos:' in empieza_start(m4), 'opciones: con los trucos en Sí desde las opciones, Start abre la pantalla de trucos')
# 13. «RESET reinicia el juego»: debajo de los trucos, No de fábrica; ◀ ▶; se guarda en N8OP +15 (+16 = suma + $A5) y el
# lanzador lo escribe en el reg 136 (1: un RESET corto reinicia el juego; la FPGA vuelve al menú con 3 s o tres seguidos)
m = opc_abre()
baja(m, 7)
pan = m.pantalla()
comprobar(m.rojas() == ROJO_OPC['reset'] and fila_texto(pan, FILA_OPC['reset']) == rst_fila(0) and desc_ok(pan, 'reset'),
          f'opciones: RESET reinicia el juego (en rojo, «No» de fábrica, con su nota) ({rst_fila(0)} / {fila_texto(pan, 25)})')
baja(m, 1, 0x01)
comprobar(fila_texto(m.pantalla(), FILA_OPC['reset']) == rst_fila(1) and fila_texto(m.pantalla(), FILA_OPC['gg']) == gg_fila(0), 'opciones: ▶ en RESET reinicia el juego: Sí (los trucos no cambian)')
pulsa(m, 0x40, 400_000)
r = m.prgram[0x1012F:0x10131]
comprobar(r[0] == 1 and r[1] == 0xA6 and opc_bits_guardados(m) == LB, f'opciones: B guarda la opción en N8OP +15 = 1 y +16 = $A6, sin tocar las demás ({list(r)})')
ir_a_nombre(m, visto('JUEGO.NES'))
comprobar(lanzar(m), 'RESET reinicia el juego en Sí: se lanza el juego')
comprobar(m.fpga.get(136) == 1, f'RESET reinicia el juego en Sí: el lanzador escribe 1 en el reg 136 ({m.fpga.get(136)})')
m2, ok2 = encender(bytes(m.sd.img), prgram=bytearray(m.prgram))
sel_start(m2)
baja(m2, 7)
comprobar(fila_texto(m2.pantalla(), FILA_OPC['reset']) == rst_fila(1), 'tras apagar y encender, RESET reinicia el juego sigue en Sí')
baja(m2, 1, 0x02)
pulsa(m2, 0x40, 400_000)
ir_a_nombre(m2, visto('JUEGO.NES'))
comprobar(lanzar(m2) and m2.fpga.get(136) == 0, f'RESET reinicia el juego en No: el reg 136 vuelve a 0 ({m2.fpga.get(136)})')
ram = bytearray(m2.prgram)
ram[0x1012F], ram[0x10130] = 1, 0x00                   # la suma mal (un N8OP de antes de la opción): No
m3, _ = encender(bytes(m2.sd.img), prgram=ram)
sel_start(m3)
baja(m3, 7)
comprobar(fila_texto(m3.pantalla(), FILA_OPC['reset']) == rst_fila(0), 'N8OP sin la opción (suma de +16 mal): RESET reinicia el juego en No')

# 14. «Ocultar carpeta EDFC» (issue 39): No de fábrica; con Sí, EDFC no sale en la raíz (y sí dentro de otra carpeta); va en N8OP +15 bit 1
# y no cambia el reg 136 ni toca la tarjeta
img_oc = imagen4('ocultar.img')
subprocess.run(['mmd', '-i', f'{img_oc}@@{8192 * 512}', '::Juegos/Vacía/EDFC'], check=True)
m, _ = arrancar(img_oc, diag=False)
m.correr(PASOS, nmi_cada=9000)
antes_o = lista(m.pantalla())
comprobar(antes_o[0] == 'EDFC/', f'ocultar EDFC en No: la carpeta sale en la raíz ({antes_o[:3]})')
baja(m, len(antes_o) - 1)                              # el cursor en la última: al ocultar, la lista tiene una menos
sel_start(m)
baja(m, 5)
comprobar(m.rojas() == ROJO_OPC['edfc'] and fila_texto(m.pantalla(), FILA_OPC['edfc']) == edf_fila(0) and desc_ok(m.pantalla(), 'edfc'),
          f'opciones: Ocultar carpeta EDFC (en rojo, «No» de fábrica, con su nota) ({edf_fila(0)})')
baja(m, 1, 0x01)
comprobar(fila_texto(m.pantalla(), FILA_OPC['edfc']) == edf_fila(1) and fila_texto(m.pantalla(), FILA_OPC['reset']) == rst_fila(0), 'opciones: ▶: Sí (RESET reinicia el juego no cambia)')
baja(m, 1, 0x02)
comprobar(fila_texto(m.pantalla(), FILA_OPC['edfc']) == edf_fila(0), 'opciones: ◀ también cambia: No')
baja(m, 1, 0x01)
pulsa(m, 0x40, 1_500_000)
r = m.prgram[0x1012F:0x10131]
pan = m.pantalla()
comprobar((r[0], r[1]) == (2, 0xA7) and lista(pan) == antes_o[1:] and cursor_en(pan, antes_o[1]),
          f'B: N8OP +15 = 2, la raíz sin EDFC y el cursor en la primera ({list(r)}, {lista(pan)[:3]})')
ir_a_nombre(m, 'Juegos/')
pulsa(m, 0x80, 2_000_000)
ir_a_nombre(m, 'Vacía/')
pulsa(m, 0x80, 1_500_000)
comprobar(lista(m.pantalla()) == ['EDFC/'], f'dentro de otra carpeta, una EDFC sí se lista ({lista(m.pantalla())})')
comprobar(solo_lectura(m), 'ocultar la carpeta no escribe en la tarjeta')
m2, _ = encender(bytes(m.sd.img), prgram=bytearray(m.prgram))
while cabecera(m2.pantalla()).split(' ')[0] != 'Raíz':
    pulsa(m2, 0x40, 1_500_000)
comprobar('EDFC/' not in lista(m2.pantalla()) and lista(m2.pantalla()), 'tras apagar y encender, EDFC sigue oculta')
ir_a_nombre(m2, visto('JUEGO.NES'))
comprobar(lanzar(m2) and m2.fpga.get(136) == 0, f'con EDFC oculta, el juego se lanza (el RBF sale de EDFC/MAPS) y el reg 136 es 0 ({m2.fpga.get(136)})')
m3, _ = encender(bytes(m2.sd.img), prgram=bytearray(m2.prgram))
while cabecera(m3.pantalla()).split(' ')[0] != 'Raíz':
    pulsa(m3, 0x40, 1_500_000)
sel_start(m3)
baja(m3, 5)
comprobar(fila_texto(m3.pantalla(), FILA_OPC['edfc']) == edf_fila(1), 'las opciones enseñan Sí')
baja(m3, 1, 0x01)
baja(m3, 2)
baja(m3, 1, 0x01)
pulsa(m3, 0x40, 1_500_000)
comprobar(lista(m3.pantalla()) == antes_o and m3.prgram[0x1012F] == 1, f'otra vez No (y RESET en Sí): la carpeta vuelve a salir, N8OP +15 = 1 ({lista(m3.pantalla())[:3]})')

# 14. «Save states»: A abre la página con las combinaciones de guardar, cargar y menú (N8OP +19..+21, +22 = suma + $A5)
SS_DIRS = {'en': ('Down', 'Up', 'Left', 'Right'), 'es': ('Abajo', 'Arriba', 'Izquierda', 'Derecha'),
           'pt': ('Baixo', 'Cima', 'Esquerda', 'Direita')}
SS_FILAS = {'en': ('Save', 'Load', 'Menu'), 'es': ('Guardar', 'Cargar', 'Menú'), 'pt': ('Salvar', 'Carregar', 'Menu')}
SS_FILAS.update(de=('Sichern', 'Laden', 'Menü'), fr=('Sauver', 'Charger', 'Menu'), pl=('Zapisz', 'Wczytaj', 'Menu'), ru=('Запись', 'Загрузка', 'Меню'))
SS_NOTA = {'en': ('Menu: in-game menu', '(slots 1-4)'), 'es': ('Menú: menú en el juego', '(ranuras 1-4)'),
           'pt': ('Menu: menu no jogo', '(slots 1-4)')}
SS_DIRS.update(de=('Runter', 'Hoch', 'Links', 'Rechts'), fr=('Bas', 'Haut', 'Gauche', 'Droite'), pl=('Dół', 'Góra', 'Lewo', 'Prawo'), ru=('Вниз', 'Вверх', 'Влево', 'Вправо'))
SS_NOTA.update(de=('Menü: Menü im Spiel', '(Slots 1-4)'), fr=('Menu : menu en jeu', '(slots 1-4)'), pl=('Menu: menu w grze', '(sloty 1-4)'), ru=('Меню: меню в игре', '(слоты 1-4)'))
SS_COMBOS = 10
SS_NINGUNA = 9                                            # «Desactivada» (issue #32): solo guardar y cargar
SS_OFF = {'en': 'Off', 'es': 'Desactivada', 'pt': 'Desativada'}
SS_OFF.update(de='Aus', fr='Désactivé', pl='Wyłączone', ru='Выключено')
SS_FABRICA = [0, 1, 5]
FILA_SSP = [7, 9, 11]
FILA_SSE = 5                                              # activado o desactivado: la primera fila de la página
FILA_SSM = 13                                             # los mensajes: la última
FILAS_P = [FILA_SSE] + FILA_SSP + [FILA_SSM]
def combo_txt(i, idioma='es'):
    if i == SS_NINGUNA:
        return SS_OFF[idioma]
    if i == 8:
        return 'Select+B'
    return SS_DIRS[idioma][i & 3] + ('+Start' if i < 4 else '+Select')
def ssp_fila(k, i, idioma='es'):
    return SS_FILAS[idioma][k].ljust(9) + valor_opc(combo_txt(i, idioma))
def ssp_ok(pan, sk, idioma='es', activo=None, msj=1):
    est = [ss_estado_fila(v_, idioma) for v_ in ((0, 1) if activo is None else (activo,))]
    return (fila_texto(pan, FILA_TIT_OPC) == SS_ETQ and fila_texto(pan, FILA_SSE) in est
            and fila_texto(pan, FILA_SSM) == ss_msj_fila(msj, idioma) and fila_texto(pan, 20) == SS_MSJ[idioma][1] and all(fila_texto(pan, FILA_SSP[k]) == ssp_fila(k, sk[k], idioma) for k in range(3))
            and fila_texto(pan, 21) == SS_NOTA[idioma][0] and fila_texto(pan, 22) == SS_NOTA[idioma][1]
            and fila_texto(pan, 26) == tx('o_a1', idioma) and fila_texto(pan, 27) == tx('o_a2', idioma))
def ss_teclas_guardadas(m):
    """N8OP +19..+21 (índices) si cuadra la suma de +22 (suma + $A5); None si no."""
    r = m.prgram[0x10133:0x10137]
    return list(r[:3]) if (sum(r[:3]) + 0xA5) & 0xFF == r[3] else None
def ssp_siguiente(sk, k, sentido):
    """Lo que hace ◀ (-1) o ▶ (+1) en la fila k: la combinación contigua que no usa otra fila."""
    c = sk[k]
    while True:
        c = (c + sentido) % SS_COMBOS
        if c == SS_NINGUNA:
            if k < 2:
                return c                                     # guardar y cargar pueden estar las dos desactivadas
            continue
        if c not in [sk[j] for j in range(3) if j != k]:
            return c
def abre_ssp(m):
    """Con las opciones abiertas: baja a Save states (7 veces) y A abre la página."""
    baja(m, 8)
    toca(m, 0x80)
    m.correr(300_000, nmi_cada=9000)

for j in range(SS_COMBOS):                               # (la tabla de nombres del test no repite ninguno)
    comprobar(sum(combo_txt(j) == combo_txt(i) for i in range(SS_COMBOS)) == 1, f'combinación {j}: «{combo_txt(j)}» única')
m = opc_abre()
baja(m, 8)
pan = m.pantalla()
comprobar(m.rojas() == ROJO_OPC['ss'] and fila_texto(pan, FILA_OPC['ss']) == SS_ETQ and desc_ok(pan, 'ss'),
          f'save states: elegida (en rojo, sin valor en la fila) con su nota «{fila_texto(pan, 25)}»')
baja(m, 1, 0x02)
comprobar(m.pantalla() == pan and m.rojas() == ROJO_OPC['ss'], 'save states: ◀ en Opciones no cambia nada')
toca(m, 0x01)
m.correr(300_000, nmi_cada=9000)
comprobar(ssp_ok(m.pantalla(), SS_FABRICA, activo=0) and m.rojas() == {FILA_SSE}, 'save states: ▶ también abre la página, y no los activa')
pulsa(m, 0x40, 300_000)
v = Vigilante(m)
toca(m, 0x80)
m.correr(300_000, nmi_cada=9000)
pan = m.pantalla()
comprobar(ssp_ok(pan, SS_FABRICA, activo=0) and m.rojas() == {FILA_SSE} and 'Opciones' not in pan and m.ppu_mask & 0x08,
          f'A sobre Save states: la página con «{fila_texto(pan, FILA_SSE)}» (de fábrica), Guardar «{fila_texto(pan, 7)}», Cargar «{fila_texto(pan, 9)}» y Menú «{fila_texto(pan, 11)}» de fábrica, nota y ayudas; la primera en rojo')
est_ = []
for n_, tecla in enumerate((0x02, 0x01, 0x01, 0x02, 0x01)):  # ◀ y ▶ cambian al otro valor, sin tocar las combinaciones
    baja(m, 1, tecla)
    est_.append(ssp_ok(m.pantalla(), SS_FABRICA, activo=(n_ + 1) % 2))
comprobar(all(est_), f'save states: ◀ y ▶ cambian entre «{ss_estado_fila(1)}» y «{ss_estado_fila(0)}», y las combinaciones no cambian ({est_})')
activo = msj = 1
sk = list(SS_FABRICA)
fila = -1                                                   # -1 = la de activado; 0-2, las combinaciones; 3 = los mensajes
# una secuencia fija (con las vueltas y los saltos) y otra al azar, comparadas con el modelo
import random
rnd = random.Random(14)
secuencia = [(0x01, 0), (0x02, 0), (0x02, 0), (0x02, 0), (0x04, 0), (0x01, 1), (0x01, 1), (0x04, 0), (0x01, 2), (0x08, 0), (0x08, 0),
             (0x08, 0), (0x02, 0), (0x08, 0), (0x02, 0), (0x02, 0), (0x08, 0), (0x02, 0)] + [(rnd.choice([0x01, 0x02, 0x04, 0x08]), 0) for _ in range(14)]
paso_mal = None
for n, (tecla, _) in enumerate(secuencia):
    baja(m, 1, tecla)
    if tecla == 0x04:
        fila = (fila + 2) % 5 - 1
    elif tecla == 0x08:
        fila = fila % 5 - 1
    elif fila < 0:
        activo ^= 1
    elif fila == 3:
        msj ^= 1
    else:
        sk[fila] = ssp_siguiente(sk, fila, 1 if tecla == 0x01 else -1)
    pan = m.pantalla()
    if not (ssp_ok(pan, sk, activo=activo, msj=msj) and m.rojas() == {FILAS_P[fila + 1]} and len(set(k_ for k_ in sk if k_ != SS_NINGUNA)) ==
            sum(1 for k_ in sk if k_ != SS_NINGUNA) and sk[2] != SS_NINGUNA and 'Opciones' not in pan):
        paso_mal = (n, hex(tecla), sk, [fila_texto(pan, r) for r in FILA_SSP])
        break
comprobar(paso_mal is None, f'save states: {len(secuencia)} pulsaciones (◀▶ con vuelta, ▲▼ con vuelta): cada fila sigue al modelo, saltando las ya usadas y sin repetir ({paso_mal})')
comprobar(v.fuera == 0, f'la página de save states escribe en la PPU solo en el VBlank (máximo {v.max_ppu} ciclos tras la NMI)')
v.quitar()
# estado exacto: guardar = Select+B (8), cargar = Derecha+Start (3), menú = Izquierda+Select (6)
OBJETIVO = [8, 3, 6]
for _ in range(80):                                         # de ▶ en ▶ hasta dejar Select+B, Derecha+Start e Izquierda+Select
    if sk == OBJETIVO:
        break
    cand = [k for k in range(3) if sk[k] != OBJETIVO[k] and OBJETIVO[k] not in [sk[j] for j in range(3) if j != k]]
    k = cand[0] if cand else min(max(fila, 0), 2)                           # (si el objetivo de todas está ocupado, se mueve la de ahora)
    while fila != k:
        baja(m, 1, 0x04)
        fila = (fila + 2) % 5 - 1
    baja(m, 1, 0x01)
    sk[k] = ssp_siguiente(sk, k, 1)
while fila != -1:                                           # y se deja activado y sin mensajes (▲ desde la primera: la última)
    baja(m, 1, 0x04)
    fila = (fila + 2) % 5 - 1
if not activo:
    baja(m, 1, 0x01)
baja(m, 1, 0x08)
if msj:
    baja(m, 1, 0x02)
comprobar(sk == OBJETIVO, f'save states: se llega a Select+B, Derecha+Start e Izquierda+Select (guardar, cargar, menú): {sk}')
pan = m.pantalla()
comprobar(ssp_ok(pan, sk, activo=1, msj=0), f'save states: activado, sin mensajes y con las combinaciones elegidas {sk}')
volcados_b3.append(('página de save states', pan))
# B: vuelve a las opciones con Save states elegida; aún sin guardar; B otra vez: guarda
elegidas = list(sk)
pulsa(m, 0x40, 300_000)
pan = m.pantalla()
comprobar('Opciones' in pan and m.rojas() == ROJO_OPC['ss'] and fila_texto(pan, FILA_OPC['ss']) == SS_ETQ and desc_ok(pan, 'ss'),
          'save states: B vuelve a las opciones con Save states elegida (sin guardar todavía)')
comprobar(ss_teclas_guardadas(m) != elegidas, 'y aún no se ha guardado nada en N8OP +19..+22')
toca(m, 0x80)                                               # A otra vez: la página con lo que se dejó
m.correr(300_000, nmi_cada=9000)
comprobar(ssp_ok(m.pantalla(), elegidas, activo=1, msj=0), 'save states: entrar otra vez en la página enseña lo elegido')
pulsa(m, 0x10, 300_000)                                     # Start también vuelve a las opciones
comprobar('Opciones' in m.pantalla() and m.rojas() == ROJO_OPC['ss'], 'save states: Start también vuelve a las opciones')
pulsa(m, 0x40, 400_000)
r = m.prgram[0x10133:0x10137]
comprobar(list(r[:3]) == elegidas and r[3] == (sum(elegidas) + 0xA5) & 0xFF and ss_teclas_guardadas(m) == elegidas,
          f'save states: B guarda en N8OP +19..+21 los índices {elegidas} y en +22 su suma + $A5 ({list(r)})')
comprobar(m.prgram[0x10131] == 1 and m.prgram[0x10132] == 0xA6 and opc_bits_guardados(m) == LB,
          'save states: el activado en N8OP +17 (+18 = $A6) y las opciones de +6 no cambian')
comprobar(bytes(m.prgram[0x10139:0x1013B]) == b'\x01\xA6', 'save states: sin mensajes, N8OP +25 = 1 y +26 = $A6')
# al encender con la RAM de antes: la página enseña lo guardado
m2, _ = encender(bytes(m.sd.img), prgram=bytearray(m.prgram))
sel_start(m2)
abre_ssp(m2)
comprobar(ssp_ok(m2.pantalla(), elegidas, activo=1, msj=0), 'save states: tras apagar y encender, la página enseña «Activado», los mensajes desactivados y las tres combinaciones guardadas')
# N8OP sin las combinaciones, con la suma mal, con un índice >= 9 o con dos iguales: de fábrica
def ssp_con(teclas, suma=None):
    ram = bytearray(m.prgram)
    ram[0x10133:0x10136] = bytes(teclas)
    ram[0x10136] = (sum(teclas) + 0xA5) & 0xFF if suma is None else suma
    mm, _ = encender(bytes(m.sd.img), prgram=ram)
    sel_start(mm)
    abre_ssp(mm)
    return ssp_ok(mm.pantalla(), SS_FABRICA, msj=0), ssp_ok(mm.pantalla(), teclas, msj=0)
ram = bytearray(m.prgram)
ram[0x10133:0x10137] = bytes(4)
ram[0x1013A] = 0                                            # (y la suma de los mensajes, mal: activados)
mm, _ = encender(bytes(m.sd.img), prgram=ram)
sel_start(mm)
abre_ssp(mm)
comprobar(ssp_ok(mm.pantalla(), SS_FABRICA), 'save states: N8OP sin las combinaciones (+19..+22 a cero) y con +26 mal: los mensajes activados y las de fábrica (Abajo+Start, Arriba+Start, Arriba+Select)')
comprobar(ssp_con([4, 2, 7], suma=0)[0], 'save states: suma de +22 mal: las de fábrica')
comprobar(ssp_con([4, 10, 7])[0], 'save states: un índice igual a 10 (no existe): las de fábrica')
comprobar(ssp_con([4, 2, 200])[0], 'save states: un índice mayor que 10: las de fábrica')
comprobar(ssp_con([4, 2, SS_NINGUNA])[0], 'save states: el menú desactivado (no se permite): las de fábrica')
comprobar(ssp_con([SS_NINGUNA, SS_NINGUNA, 5])[1], 'save states: guardar y cargar desactivadas (issue #32): se respetan')
comprobar(ssp_con([SS_NINGUNA, 1, 5])[1], 'save states: solo guardar desactivada: se respeta')
comprobar(ssp_con([3, 3, 7])[0], 'save states: dos índices iguales (guardar = cargar): las de fábrica')
comprobar(ssp_con([3, 6, 3])[0], 'save states: dos índices iguales (guardar = menú): las de fábrica')
comprobar(ssp_con([2, 6, 6])[0], 'save states: dos índices iguales (cargar = menú): las de fábrica')
comprobar(ssp_con([7, 2, 6])[1], 'save states: tres índices válidos distintos con su suma: se respetan (7, 2, 6)')
# Guardar sin tocar la página escribe las de fábrica con su suma
m = opc_abre()
pulsa(m, 0x40, 400_000)
comprobar(ss_teclas_guardadas(m) == SS_FABRICA, f'save states: salir de las opciones sin tocar nada deja las de fábrica en N8OP +19..+22 ({list(m.prgram[0x10133:0x10137])})')
# los siete idiomas
for n, idioma in enumerate(IDIOMAS):
    mi, _ = arrancar(img3, diag=False, idioma=n)
    mi.correr(PASOS, nmi_cada=9000)
    sel_start(mi)
    baja(mi, 8)
    comprobar(fila_texto(mi.pantalla(), FILA_OPC['ss']) == SS_ETQ and desc_ok(mi.pantalla(), 'ss', idioma),
              f'({idioma}) la opción Save states con su nota «{fila_texto(mi.pantalla(), 25)}»')
    vi = Vigilante(mi)
    toca(mi, 0x80)
    mi.correr(300_000, nmi_cada=9000)
    volcados_idioma.append((f'página de save states, {idioma}', mi.pantalla()))
    ok0 = ssp_ok(mi.pantalla(), SS_FABRICA, idioma, activo=0) and mi.rojas() == {FILA_SSE}
    baja(mi, 1, 0x01)
    ok1 = ssp_ok(mi.pantalla(), SS_FABRICA, idioma, activo=1)
    baja(mi, 1, 0x08)
    baja(mi, 1, 0x02)
    ok1 = ok1 and mi.rojas() == {FILA_SSM} and ssp_ok(mi.pantalla(), SS_FABRICA, idioma, activo=1, msj=0)
    baja(mi, 1, 0x01)
    baja(mi, 2, 0x04)
    comprobar(ok0 and ok1 and ssp_ok(mi.pantalla(), SS_FABRICA, idioma, activo=1) and mi.rojas() == {FILA_SSP[0]},
              f'({idioma}) página de save states con los textos exactos (activado y desactivado, mensajes, filas, combinaciones, nota y ayudas)')
    skl = list(SS_FABRICA)
    todos = []
    for _ in range(SS_COMBOS):                              # la fila Guardar da la vuelta por todas menos las otras dos
        baja(mi, 1, 0x01)
        skl[0] = ssp_siguiente(skl, 0, 1)
        todos.append(fila_texto(mi.pantalla(), 7) == ssp_fila(0, skl[0], idioma))
    comprobar(all(todos), f'({idioma}) ▶ diez veces en Guardar: cada combinación en el idioma (también «{SS_OFF[idioma]}»), sin repetir las de Cargar y Menú')
    comprobar(vi.fuera == 0, f'({idioma}) la página de save states escribe en la PPU solo en el VBlank (máximo {vi.max_ppu} ciclos tras la NMI)')
    MAX_VB4.append(vi.max_ppu)
    vi.quitar()

print('--- volcados de m.pantalla() de la pantalla de trucos ---')
for titulo, pan in volcados_gg:
    print(f'[{titulo}]')
    print(pan)

GG_ON[0] = False

# ------------------------------------------------------------------ reproductor NSF: el banco del idioma del menú
NSF_1 = b'NESM\x1a\x01\x01\x01' + bytes([0x00, 0x80, 0x00, 0x80, 0x03, 0x80]) + b'PRUEBA'.ljust(96, b'\0') + bytes([0x1A, 0x41]) \
    + bytes(8) + bytes([0x20, 0x4E]) + bytes(6) + bytes([0x4C, 0x00, 0x80, 0x60]) + bytes(range(200))
# NSFe: los mismos datos en bloques. Con DATA en medio de un sector y cadenas largas; con los nombres detrás de DATA y sin
# duraciones; y sin DATA (no vale)
def bloque(n, d): return len(d).to_bytes(4, 'little') + n + d
NSFE_D = bytes((7 * i + (i >> 8)) & 0xFF for i in range(70000))
NSFE_I = bloque(b'INFO', bytes([0x23, 0x91, 0x34, 0x92, 0x45, 0x93, 0x00, 0x11, 3, 1]))
NSFE_T = b''.join(x.to_bytes(4, 'little') for x in (90500, 5000, 0xFFFFFFFF))
NSFE_L = b'Uno\0Dos y medio\0Tres\0'
NSFE_1 = b'NSFE' + NSFE_I + bloque(b'BANK', bytes(range(8))) + bloque(b'zzzz', b'x' * 700) + bloque(b'auth', b'T' * 40 + b'\0Autor\0\xa9 2026\0Yo\0') \
    + bloque(b'time', NSFE_T) + bloque(b'tlbl', NSFE_L) + bloque(b'DATA', NSFE_D) + bloque(b'NEND', b'')
NSFE_2 = b'NSFE' + NSFE_I + bloque(b'DATA', NSFE_D[:512 - 26]) + bloque(b'tlbl', NSFE_L) + bloque(b'NEND', b'')
NSFE_3 = b'NSFE' + NSFE_I + bloque(b'tlbl', NSFE_L) + bloque(b'NEND', b'')
# Archivos que no son un NSF: el primero, con las letras 1 y 4 que engañaban a nsf_es (A xor B = N xor M); el segundo, no
NO_NSF = (b'ABCB' + b'TEXTO CUALQUIERA ' * 40, b'ABCD' + b'TEXTO CUALQUIERA ' * 40)
nsfplay = (pathlib.Path(RUTA_OS).parent / 'NSFPLAY.BIN').read_bytes()
def imagen_nsf():
    img = t / 'nsf.img'
    subprocess.run(['sh', str(RAIZ / 'tools/bios/hacer_sd.sh'), str(img), '32', 'si', str(t / 'edfc')], check=True, stdout=subprocess.DEVNULL)
    dest = f'{img}@@{8192 * 512}'
    mapr = bytearray(maprout)
    mapr[31] = 107                                        # (el NSF se lanza como mapper 31)
    for n, datos in (('EDFC/NSFPLAY.BIN', nsfplay), ('EDFC/MAPROUT.BIN', bytes(mapr)), ('EDFC/MAPS/107.RBF', rbf100), ('MUSICA.NSF', NSF_1), ('MUSICB.NSF', NSFE_1), ('MUSICC.NSF', NSFE_2), ('MUSICD.NSF', NSFE_3), ('TEXTOA.TXT', NO_NSF[0]), ('TEXTOB.TXT', NO_NSF[1])):
        f = t / 'tmp.bin'
        f.write_bytes(datos)
        subprocess.run(['mcopy', '-o', '-i', dest, str(f), f'::{n}'], check=True)
    return img
img_nsf = imagen_nsf()
comprobar(len(nsfplay) == 2048 + 7 * 8192 and len({nsfplay[2048 + 8192 * i:][:8192] for i in range(7)}) == 7,
          f'NSFPLAY.BIN: el lanzador y siete bancos distintos ({len(nsfplay)} bytes)')
for n, idioma in enumerate(IDIOMAS):
    m, _ = arrancar(img_nsf, diag=False, idioma=n)
    m.correr(PASOS, nmi_cada=9000)
    ir_a_nombre(m, visto('MUSICA.NSF'))
    ok = lanzar(m)
    b_ = bytes(m.prgrom[0x7E000:0x80000])
    e_ = nsfplay[2048 + 8192 * n:][:8192]
    dif = [k for k in range(8192) if b_[k] != e_[k]]
    # (la cabecera del NSF va a $FE80 y los datos del lanzador detrás: 0x1E80 en adelante)
    comprobar(ok and len(b_) == 8192 and all(k >= 0x1E80 for k in dif), f'NSF ({idioma}): los bancos 126 y 127 son los de su idioma ({ok}, {len(dif)} bytes de otro sitio, {[hex(k) for k in dif[:3]]})')

for nombre_, datos_, tiempos_, titulo_, bancos_ in (('MUSICB.NSF', NSFE_D, NSFE_T, b'T' * 31, bytes(range(8))), ('MUSICC.NSF', NSFE_D[:512 - 26], b'', b'', bytes(8))):
    m, _ = arrancar(img_nsf, diag=False, idioma=1)
    m.correr(PASOS, nmi_cada=9000)
    ir_a_nombre(m, visto(nombre_))
    ok = lanzar(m)
    p_ = bytes(m.prgrom); c_ = p_[0x7FE80:0x7FF00]
    comprobar(ok and p_[0x123:0x123 + len(datos_)] == datos_, f'NSFe {nombre_}: los datos, desde carga & $FFF')
    comprobar(c_[:5] == b'NESM\x1a' and c_[5] == 0 and c_[6:8] == bytes([3, 2]) and c_[8:14] == bytes([0x23, 0x91, 0x34, 0x92, 0x45, 0x93]) and c_[0x7B] == 0x11
              and c_[0x70:0x78] == bancos_, f'NSFe {nombre_}: la cabecera para el reproductor ({c_[:16].hex()} {c_[0x70:0x7C].hex()})')
    comprobar(c_[0x0E:0x2E].rstrip(b'\0') == titulo_ and (not titulo_ or (c_[0x2E:0x4E].rstrip(b'\0') == b'Autor' and c_[0x4E:0x6E].rstrip(b'\0') == b' 2026')),
              f'NSFe {nombre_}: título, autor y derechos ({c_[0x0E:0x6E]})')
    comprobar(p_[0x7D000:0x7D400] == tiempos_ + b'\xff' * (1024 - len(tiempos_)) and p_[0x7D400:0x7E000] == NSFE_L + bytes(3072 - len(NSFE_L)),
              f'NSFe {nombre_}: duraciones y nombres en el banco 125')
m, _ = arrancar(img_nsf, diag=False, idioma=1)
m.correr(PASOS, nmi_cada=9000)
ir_a_nombre(m, visto('MUSICD.NSF'))
comprobar(not lanzar(m), 'NSFe sin DATA: no se lanza')
# Qué RBF carga según los chips: el 107 (VRC6, MMC5, N163, 5B), el 108 (VRC7), el 109 (FDS) y el 124 si el VRC7 o el FDS van con otros
img_nsf4 = t / 'nsf4.img'
subprocess.run(['cp', str(img_nsf), str(img_nsf4)], check=True)
CHIPS_NSF = ((0x00, 107), (0x39, 107), (0x02, 108), (0x04, 109), (0x03, 124), (0x06, 124), (0x24, 124), (0x3F, 124))
for n, datos in [(f'EDFC/MAPS/{r}.RBF', rbf100[:-1] + bytes([r])) for r in (107, 108, 109, 124)] + \
        [(f'CHIP{c:02X}.NSF', NSF_1[:0x7B] + bytes([c]) + NSF_1[0x7C:]) for c, _ in CHIPS_NSF]:
    (t / 'tmp.bin').write_bytes(datos)
    subprocess.run(['mcopy', '-o', '-i', f'{img_nsf4}@@{8192 * 512}', str(t / 'tmp.bin'), f'::{n}'], check=True)
for chips_, rbf_ in CHIPS_NSF:
    m, _ = arrancar(img_nsf4, diag=False, idioma=1)
    m.correr(PASOS, nmi_cada=9000)
    ir_a_nombre(m, visto(f'CHIP{chips_:02X}.NSF'))
    ok = lanzar(m)
    comprobar(ok and m.fpga_cfgs[-1][:len(rbf100)][-1] == rbf_ and m.prgrom[0x7FF00] == chips_ and m.prgrom[0x7FEFB] == chips_,
              f'NSF con los chips ${chips_:02X}: carga el {rbf_}.RBF y suenan todos ({ok}, {m.fpga_cfgs[-1][:len(rbf100)][-1]}, {m.prgrom[0x7FF00]:02X})')
filas_ = []
for nombre_ in ('TEXTOB.TXT', 'TEXTOA.TXT'):
    m, _ = arrancar(img_nsf, diag=False, idioma=1)
    m.correr(PASOS, nmi_cada=9000)
    ir_a_nombre(m, visto(nombre_))
    m.correr(400_000, nmi_cada=9000)
    filas_.append(fila_texto(m.pantalla(), FILA_INFO))
comprobar(filas_[0] == filas_[1] != '' and 'CUALQUIERA' not in filas_[1], f'un texto cualquiera no se toma por un NSF ({filas_})')

# ------------------------------------------------------------------ NES 2.0: mappers 256-767 y submapper (reg 141)
# MAPROUT.BIN de 1 KiB: el sector 1 tiene los RBF de los mappers 256-767 (índice = mapper - 256). El de 512 bytes (el de
# todas las pruebas de arriba) no tiene sitio para ellos.
def cab20(mapper, sub, semilla):
    """ROM NES 2.0 de prueba: mapper de 12 bits y submapper en los bytes 6-8."""
    return rom(2, 1, mapper, semilla=semilla, cola=[0x08 | (mapper & 0xF0), (sub << 4) | (mapper >> 8)] + [0] * 7)

ROMS_N20 = [('M268.NES', cab20(268, 1, 11)), ('M524.NES', cab20(524, 3, 12)), ('M270.NES', cab20(270, 0, 13)),
            ('M800.NES', cab20(800, 0, 14)),
            # iNES 1.0 con basura en el byte 8 (tamaño de la PRG-RAM): no es NES 2.0, así que el reg 141 va a 0
            ('INES.NES', rom(2, 1, 0, semilla=15, cola=[0, 0x55] + [0] * 7))]

def imagen_n20(nombre, maprout_n20):
    (t / 'edfc/MAPROUT.BIN').write_bytes(maprout_n20)
    img = t / nombre
    subprocess.run(['sh', str(RAIZ / 'tools/bios/hacer_sd.sh'), str(img), '32', 'si', str(t / 'edfc')], check=True,
                   stdout=subprocess.DEVNULL)
    dest = f'{img}@@{8192 * 512}'
    for n, datos in (('EDFC/MAPS/100.RBF', rbf100), ('EDFC/MAPS/105.RBF', rbf105)) + tuple((n, r[0]) for n, r in ROMS_N20):
        f = t / 'tmp.bin'
        f.write_bytes(datos)
        subprocess.run(['mcopy', '-i', dest, str(f), f'::{n}'], check=True)
    (t / 'edfc/MAPROUT.BIN').write_bytes(maprout)             # el de 512 bytes de siempre
    return img

mp1k = bytearray([0xFF]) * 1024
mp1k[0] = 100
mp1k[512 + 12] = 100                      # mapper 268 -> 100.RBF
mp1k[512 + 256 + 12] = 105                # mapper 524 -> 105.RBF
img_n20 = imagen_n20('n20.img', mp1k)
for nombre, mapper, reg141, rbf in (('M268.NES', 12, 0x11, rbf100), ('M524.NES', 12, 0x32, rbf105), ('INES.NES', 0, 0, rbf100)):
    m = menu3(img_n20, nombre)
    ok = lanzar(m)
    comprobar(ok and m.mapper == mapper and m.fpga.get(141) == reg141 and m.cpu.pc < 0x0800,
              f'NES 2.0 {nombre}: reg 141 = {reg141:02X} y reg 131 = {mapper} ({m.fpga.get(141)}, {m.mapper})')
    cfg = m.fpga_cfgs[m.n_cfg:]
    comprobar(len(cfg) == 1 and bytes(cfg[0][:len(rbf)]) == rbf, f'NES 2.0 {nombre}: el FPGA recibe el RBF del MAPROUT de 1 KiB')
    prg = dict(ROMS_N20)[nombre][1]
    comprobar(bytes(m.prgrom[:len(prg)]) == prg, f'NES 2.0 {nombre}: la PRG llega igual')
    comprobar(not [e for e in m.log[m.n_log:] if e[0] == 'ESCRITURA_EN_FLASH'], f'NES 2.0 {nombre}: nada escrito en la flash')
for nombre, mensaje in (('M270.NES', '270'), ('M800.NES', '800')):
    m = menu3(img_n20, nombre)
    ok = lanzar(m)
    m.correr(200_000, nmi_cada=9000)
    comprobar(not ok and tx('m4') + mensaje in m.pantalla() and not m.fpga_cfgs[m.n_cfg:] and m.mapper == 0xFF,
              f'NES 2.0 {nombre}: sin RBF, «{tx("m4")}{mensaje}», el FPGA no se toca')
m = menu3(img_n20, 'M268.NES')
m.correr(200_000, nmi_cada=9000)
comprobar(fila25(m.pantalla()).startswith('Mapper 268 '), f'NES 2.0 M268.NES: la información dice «Mapper 268» ({fila25(m.pantalla())})')

img_n20v = imagen_n20('n20v.img', maprout)                    # MAPROUT antiguo, de 512 bytes
for nombre in ('M268.NES', 'M524.NES'):
    m = menu3(img_n20v, nombre)
    ok = lanzar(m)
    m.correr(200_000, nmi_cada=9000)
    n = {'M268.NES': '268', 'M524.NES': '524'}[nombre]
    comprobar(not ok and tx('m4') + n in m.pantalla() and not m.fpga_cfgs[m.n_cfg:] and m.mapper == 0xFF,
              f'MAPROUT de 512 bytes: {nombre} da «{tx("m4")}{n}» y no toca el FPGA')
m = menu3(img_n20v, 'INES.NES')
ok = lanzar(m)
comprobar(ok and m.mapper == 0 and m.fpga.get(141) == 0, 'MAPROUT de 512 bytes: un juego iNES se lanza igual')

print('--- volcados de m.pantalla() (filas 26 y 27) ---')
for titulo, pan in volcados:
    print(f'[{titulo}]')
    print('\n'.join(l for l in pan.split('\n') if int(l[:2]) in (FILA_INFO, FILA_AYUDA)))
print('--- volcados de m.pantalla() de las opciones, Controles y Acerca de ---')
for titulo, pan in volcados_b3:
    print(f'[{titulo}]')
    print(pan)
print('--- volcados de m.pantalla() de la pantalla principal y de las opciones en cada idioma ---')
for titulo, pan in volcados_idioma:
    print(f'[{titulo}]')
    print(pan)
print(f'máximos del VBlank en las opciones (ciclos tras la NMI, límite 2270): {max(MAX_VB3 + MAX_VB_VOL, default=0)}')
print(f'máximos del VBlank con los idiomas (ciclos tras la NMI, límite 2270): {max(MAX_VB4, default=0)}')
print(f'máximos del VBlank en estas pruebas (ciclos tras la NMI, límite 2270): {max(MAX_VB, default=0)}')
print(f'máximos del VBlank con el nombre que se desplaza (ciclos tras la NMI, límite 2270): {max(MAX_VB_ESC, default=0)}')

print('pantalla del caso FAT32:')
m, ok = arrancar(img32)
m.correr(PASOS, nmi_cada=9000)
print(m.pantalla())
sys.exit(1 if fallos else 0)
