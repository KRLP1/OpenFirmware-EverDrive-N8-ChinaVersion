#!/usr/bin/env python3
"""textos.py textos.json SALIDA/ — Genera los textos del OS en los siete idiomas (inglés, español, portugués de
Brasil, alemán, francés, polaco y ruso).
GPL-3.0-or-later.

La única fuente de los textos es os/textos.json: una lista de entradas {id, seccion, donde, max, sufijo, en, es, pt, de, fr, pl, ru}.
`max` son las columnas que caben (los caracteres del texto; el código puede añadir además `sufijo`, como el «xx» de un
número). Este script comprueba que cada texto cabe y que cada carácter existe en la fuente de su idioma (fuente.py) y escribe en SALIDA/:

  textos_ids.inc   constantes de ca65: T_<ID> = desplazamiento en la tabla de punteros del bloque (2 bytes por texto),
                   IDIOMA_TAM (bytes de un bloque = tamaño de la ranura del OS), IDIOMA_SEC (sectores por bloque en LANG.BIN)
                   e IDIOMA_HASH (huella de la lista de ids: LANG.BIN de otra versión del OS se rechaza)
  idioma_en.bin    el bloque inglés, relleno hasta IDIOMA_TAM: va dentro de OS.BIN (idioma.s: segmento IDIOMA)
  LANG.BIN         EDFC/LANG.BIN: cabecera de un sector, los siete bloques, cada uno de IDIOMA_SEC sectores, los textos que van
                   aparte y las fuentes (LG_*, abajo)

Bloque de idioma: tabla de punteros (un desplazamiento de 16 bits, desde el principio del bloque, por texto, en el orden
de los ids) y las cadenas de 0 terminado con los códigos de la fuente (os.inc: C_*). Es independiente de la dirección:
el OS suma la dirección de la ranura (idioma.s: txt_src, txt_ptr).

Orden de la tabla: m0 (vacío), m1-m27 (mensajes: el número L_* / M_* de os.inc), a0 (vacío), a1-a27 (su ayuda; los avisos
15 y 24 no tienen: salen vacíos) y después el resto de ids en el orden del JSON.

Cabecera de LANG.BIN (sector 0; el resto del sector, a cero):
  +0  "N8LG"        +4 formato (3)     +5 idiomas (7: el orden de IDIOMAS)
  +6  huella (2, little endian)        +8 IDIOMA_TAM (2)        +10 IDIOMA_SEC     +11 0
  +12 suma de los bytes de cada bloque (16 bits, little endian), uno por idioma
El bloque i empieza en el sector 1 + i * IDIOMA_SEC. Detrás, un sector por idioma de cada clase (el del idioma i, en LG_x + i):
  LG_SS   los textos de los save states (ss_textos.py)      LG_OPC  los de Opciones y el nombre del idioma (ovl_textos.py)
  LG_GG   los de la pantalla de trucos (ovl_textos.py)      LG_GLI  los glifos altos que usan los de los save states
y en LG_FTE + 3 * f las fuentes (0 la normal, 1 la polaca, 2 la rusa: fuente.py), tres sectores cada una: los glifos $80-$BF, los
$C0-$FF y la tabla con la que se leen los nombres de archivo. La huella cubre también los ids de los save states."""
import importlib.util, json, pathlib, struct, sys

FORMATO = 3
IDIOMAS = ('en', 'es', 'pt', 'de', 'fr', 'pl', 'ru')      # el orden es el número del idioma en el OS (opc_idi)
NOMBRES = ('English', 'Español', 'Português', 'Deutsch', 'Français', 'Polski', 'Русский')


def cargar_fuente():
    ruta = pathlib.Path(__file__).resolve().parent / 'fuente.py'
    esp = importlib.util.spec_from_file_location('fuente', ruta)
    f = importlib.util.module_from_spec(esp)
    esp.loader.exec_module(f)
    return f


def crc16(datos):
    c = 0xFFFF
    for b in datos:
        c ^= b << 8
        for _ in range(8):
            c = ((c << 1) ^ 0x1021) & 0xFFFF if c & 0x8000 else (c << 1) & 0xFFFF
    return c


def ordenar(entradas):
    """Los ids en el orden de la tabla y los textos: m0, m1-m27, a0, a1-a27 (con huecos vacíos), resto."""
    por_id = {e['id']: e for e in entradas}
    vacio = dict({i: '' for i in IDIOMAS}, max=0, sufijo='')
    nm = max(int(i[1:]) for i in por_id if i[0] == 'm' and i[1:].isdigit())
    orden = []
    for letra in 'ma':
        for n in range(nm + 1):
            i = f'{letra}{n}'
            orden.append(por_id.get(i, dict(vacio, id=i)))
    resto = [e for e in entradas if not (e['id'][0] in 'ma' and e['id'][1:].isdigit())]
    return orden + resto, nm


def main():
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import ovl_textos                       # (los textos que van aparte, detrás de los bloques)
    import ss_textos
    fuente = cargar_fuente()
    entradas = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding='utf-8'))
    salida = pathlib.Path(sys.argv[2])
    salida.mkdir(parents=True, exist_ok=True)
    errores = []
    ids = [e['id'] for e in entradas]
    if len(set(ids)) != len(ids):
        errores.append('ids repetidos')
    orden, nm = ordenar(entradas)
    if len(orden) * 2 > 254:
        errores.append(f'{len(orden)} textos: la tabla no cabe en 256 bytes (se indexa con X)')

    def codificar(i, idioma, texto):
        b = bytearray()
        for c in texto:
            if c not in fuente.G and c != ' ':
                errores.append(f'{i} ({idioma}): «{c}» no está en la fuente')
                continue
            try:
                b.append(fuente.codigo(c, idioma))
            except (AssertionError, UnicodeEncodeError):
                errores.append(f'{i} ({idioma}): «{c}» no está en la fuente de ese idioma')
        if 0 in b:
            errores.append(f'{i} ({idioma}): código 0 dentro del texto')
        return bytes(b)

    bloques = []
    for idioma in IDIOMAS:
        tabla = bytearray()
        cadenas = bytearray()
        vistos = {}
        base = len(orden) * 2
        for e in orden:
            texto = e[idioma]
            if len(texto) > e['max']:
                errores.append(f'{e["id"]} ({idioma}): «{texto}» mide {len(texto)} y caben {e["max"]}')
            cod = codificar(e['id'], idioma, texto)
            if cod not in vistos:
                vistos[cod] = base + len(cadenas)
                cadenas += cod + b'\0'
            tabla += struct.pack('<H', vistos[cod])
        bloques.append(bytes(tabla + cadenas))
    if errores:
        sys.exit('textos.json no es válido:\n  ' + '\n  '.join(errores))

    usados = max(len(b) for b in bloques)
    tam = (usados + 15) & ~15
    sec = (tam + 511) // 512
    aparte = [('LG_SS', [ss_textos.bloque(i) for i in IDIOMAS]), ('LG_OPC', [ovl_textos.opc(i) for i in IDIOMAS]),
              ('LG_GG', [ovl_textos.gg(i) for i in IDIOMAS]), ('LG_GLI', [ss_textos.glifos(i) for i in IDIOMAS])]
    fuentes = []
    for f in fuente.FUENTES:
        g = fuente.glifos(f)[768:]
        fuentes += [g[:512], g[512:], fuente.tabla_nombres(f)]
    aparte.append(('LG_FTE', fuentes))
    huella = crc16(','.join([e['id'] for e in orden] + [t[0] for t in ss_textos.TEXTOS]).encode())
    bloques = [b.ljust(tam, b'\0') for b in bloques]

    inc = ['; textos_ids.inc — GENERADO por herramientas/textos.py desde textos.json: no se edita.',
           f'IDIOMA_TAM  = {tam}                ; bytes de un bloque de idioma = tamaño de la ranura',
           f'IDIOMA_SEC  = {sec}                   ; sectores de un bloque en LANG.BIN',
           f'IDIOMA_HASH = ${huella:04X}              ; huella de la lista de ids',
           f'T_N         = {len(orden)}                  ; textos por bloque',
           '; el texto del mensaje n está en T_M0 + 2 * n (T_M0 = 0) y su ayuda en T_A0 + 2 * n']
    for k, e in enumerate(orden):
        inc.append(f'T_{e["id"].upper():<10} = {2 * k}')
    s = 1 + len(IDIOMAS) * sec
    for nombre, sectores in aparte:
        inc.append(f'{nombre:<12} = {s}                ; (sector de LANG.BIN)')
        s += len(sectores)
    assert s < 256
    (salida / 'textos_ids.inc').write_text('\n'.join(inc) + '\n')
    (salida / 'idioma_en.bin').write_bytes(bloques[0])

    cab = bytearray(b'N8LG' + bytes([FORMATO, len(IDIOMAS)]) + struct.pack('<HHBB', huella, tam, sec, 0))
    for b in bloques:
        cab += struct.pack('<H', sum(b) & 0xFFFF)
    lang = bytes(cab).ljust(512, b'\0')
    for b in bloques:
        lang += b.ljust(sec * 512, b'\0')
    for _, sectores in aparte:
        for b in sectores:
            assert len(b) <= 512
            lang += b.ljust(512, b'\0')
    (salida / 'LANG.BIN').write_bytes(lang)
    print(f'textos: {len(orden)} textos, bloque de {tam} bytes ({usados} usados), '
          f'LANG.BIN {len(lang)} bytes')


if __name__ == '__main__':
    main()
