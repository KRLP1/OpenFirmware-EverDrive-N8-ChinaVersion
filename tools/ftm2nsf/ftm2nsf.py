#!/usr/bin/env python3
"""ftm2nsf.py — convierte un módulo de FamiTracker (.ftm/.dnm, archivo 4.x) en .nsf sin Windows. GPL-3.0-or-later.

Los datos se arman como lo hace el exportador de Dn-FamiTracker (Compiler.cpp y PatternCompiler.cpp, GPL) y el
driver es el suyo (Source/drivers/asm), ensamblado con ca65 solo con los chips del módulo: con todos («ALL»)
quedan 1,1 KB para instrumentos y secuencias; con cuatro chips, 2,6 KB.

  python3 -I ftm2nsf.py MODULO.ftm SALIDA.nsf --driver RUTA/drivers/asm [--cc65 RUTA/bin]
"""
import argparse, math, os, re, struct, subprocess, sys, tempfile

VRC6, VRC7, FDS, MMC5, N163, S5B = 1, 2, 4, 8, 16, 32
NOMBRES = {VRC6: 'VRC6', VRC7: 'VRC7', FDS: 'FDS', MMC5: 'MMC5', N163: 'N163', S5B: 'S5B'}
MAX_INST, HOLD, MAX_VOL, MAX_SEQ = 64, 0xFF, 16, 252
NONE, RELEASE, HALT, ECHO = 0, 13, 14, 15

EF = ('NONE SPEED JUMP SKIP HALT VOLUME PORTAMENTO PORTAOFF SWEEPUP SWEEPDOWN ARPEGGIO VIBRATO TREMOLO PITCH DELAY DAC '
      'PORTA_UP PORTA_DOWN DUTY_CYCLE SAMPLE_OFFSET SLIDE_UP SLIDE_DOWN VOLUME_SLIDE NOTE_CUT RETRIGGER DELAYED_VOLUME '
      'FDS_MOD_DEPTH FDS_MOD_SPEED_HI FDS_MOD_SPEED_LO DPCM_PITCH SUNSOFT_ENV_TYPE SUNSOFT_ENV_HI SUNSOFT_ENV_LO '
      'SUNSOFT_NOISE VRC7_PORT VRC7_WRITE NOTE_RELEASE GROOVE TRANSPOSE N163_WAVE_BUFFER FDS_VOLUME FDS_MOD_BIAS '
      'PHASE_RESET HARMONIC TARGET_VOLUME_SLIDE').split()
EFN = {n: i for i, n in enumerate(EF)}
# orden de efectos de los archivos de FamiTracker (< 0x450) → orden de 0CC/Dn
CONV = {'SUNSOFT_NOISE': 'NOTE_RELEASE', 'VRC7_PORT': 'GROOVE', 'VRC7_WRITE': 'TRANSPOSE',
        'NOTE_RELEASE': 'N163_WAVE_BUFFER', 'GROOVE': 'FDS_VOLUME', 'TRANSPOSE': 'FDS_MOD_BIAS',
        'N163_WAVE_BUFFER': 'SUNSOFT_NOISE', 'FDS_VOLUME': 'VRC7_PORT', 'FDS_MOD_BIAS': 'VRC7_WRITE'}
# órdenes del driver, con el chip que tiene que estar compilado para que exista
CMD = [(c, 0) for c in ('INSTRUMENT HOLD SET_DURATION RESET_DURATION SPEED TEMPO JUMP SKIP HALT VOLUME CLEAR PORTAUP '
       'PORTADOWN PORTAMENTO ARPEGGIO VIBRATO TREMOLO PITCH RESET_PITCH DUTY DELAY SWEEP DAC OFFSET SLIDE_UP SLIDE_DOWN '
       'VOL_SLIDE NOTE_CUT RETRIGGER DPCM_PITCH NOTE_RELEASE LINEAR_COUNTER GROOVE DELAYED_VOLUME TRANSPOSE PHASE_RESET '
       'DPCM_PHASE_RESET HARMONIC TARGET_VOL_SLIDE').split()] + \
      [(c, VRC7) for c in ('VRC7_PATCH', 'VRC7_PORT', 'VRC7_WRITE')] + \
      [(c, FDS) for c in ('FDS_MOD_DEPTH', 'FDS_MOD_RATE_HI', 'FDS_MOD_RATE_LO', 'FDS_VOLUME', 'FDS_MOD_BIAS')] + \
      [('N163_WAVE_BUFFER', N163)] + \
      [(c, S5B) for c in ('S5B_ENV_TYPE', 'S5B_ENV_RATE_HI', 'S5B_ENV_RATE_LO', 'S5B_NOISE')]
# canales: número del archivo (chan_id_t del 0.4.x) → nombre
SQ1, SQ2, TRI, NOI, DPCM = range(5)


class Lector:
    def __init__(s, d): s.d, s.o = d, 0
    def i(s): v, = struct.unpack_from('<i', s.d, s.o); s.o += 4; return v
    def c(s): v = s.d[s.o]; s.o += 1; return v
    def sc(s): v = s.c(); return v - 256 if v > 127 else v
    def b(s, n): v = s.d[s.o:s.o + n]; assert len(v) == n; s.o += n; return v
    def fin(s): return s.o >= len(s.d)


class Sec:
    def __init__(s): s.datos, s.bucle, s.suelta, s.modo = b'', -1, -1, 0


class Inst: pass


class Modulo:
    def __init__(m, ruta):
        b = open(ruta, 'rb').read()
        if b[:18] == b'FamiTracker Module': o = 18
        elif b[:19] == b'Dn-FamiTracker Module'[:19]: o = 21
        else: sys.exit('no es un módulo de FamiTracker')
        m.ver, = struct.unpack_from('<I', b, o); o += 4
        m.B = {}
        while b[o:o + 3] != b'END':
            n = b[o:o + 16].split(b'\0')[0].decode(); v, t = struct.unpack_from('<II', b, o + 16)
            m.B[n] = (v, b[o + 24:o + 24 + t]); o += 24 + t
        for x in m.B:
            if x in ('GROOVES', 'DETUNETABLES', 'PARAMS_EXTRA', 'TUNING', 'SEQUENCES_S5B'): sys.exit('bloque sin hacer: ' + x)
        m.params(); m.info(); m.header(); m.instrumentos(); m.secuencias(); m.frames(); m.patrones(); m.muestras(); m.fds_octavas()

    def params(m):
        v, d = m.B['PARAMS']; r = Lector(d); assert 4 <= v <= 6
        m.chip = r.c(); m.nch = r.i(); m.pal = r.i(); m.vel = r.i(); m.vib = r.i(); r.i(); r.i()
        if m.nch == 5: m.chip = 0
        m.n163 = r.i() if v >= 5 and m.chip & N163 else 0
        m.corte = r.i() if v >= 6 else 21
        if m.chip & (VRC7 | S5B): sys.exit('VRC7 y 5B sin hacer')
        # canales en el orden del archivo
        c = [(0, x) for x in ('SQ1', 'SQ2', 'TRI', 'NOI', 'DPCM')]
        if m.chip & VRC6: c += [(VRC6, 'V1'), (VRC6, 'V2'), (VRC6, 'VS')]
        if m.chip & MMC5: c += [(MMC5, 'M1'), (MMC5, 'M2')]
        if m.chip & N163: c += [(N163, 'N%d' % i) for i in range(m.n163)]
        if m.chip & FDS: c += [(FDS, 'F')]
        m.can = c

    def info(m):
        d = m.B['INFO'][1]; m.tit, m.aut, m.cop = d[:32], d[32:64], d[64:96]

    def header(m):
        v, d = m.B['HEADER']; r = Lector(d); assert v == 3
        m.pistas = r.c() + 1; o = d.index
        for _ in range(m.pistas): r.o = d.index(0, r.o) + 1
        m.fx = []; ids = []
        for _ in range(m.nch): ids.append(r.c()); m.fx.append([r.c() + 1 for _ in range(m.pistas)])
        assert r.fin()
        m.ids = ids
        assert len(m.can) == m.nch, (len(m.can), m.nch)

    def instrumentos(m):
        v, d = m.B['INSTRUMENTS']; r = Lector(d); assert 2 <= v <= 6; m.inst = {}
        def sec5(i):
            assert r.i() == 5; i.sec = [(r.c(), r.c()) for _ in range(5)]
        for _ in range(r.i()):
            n = r.i(); i = Inst(); i.tipo = r.c()
            if i.tipo == 1:
                sec5(i); i.dpcm = {}
                for oc in range(8):
                    for no in range(12):
                        s, p = r.c(), r.c(); dl = r.c() if v > 5 else 0xFF
                        i.dpcm[oc, no] = (s, p & 0x8F, dl)
            elif i.tipo == 2: sec5(i)
            elif i.tipo == 4:
                i.onda = r.b(64); i.mod = r.b(32); i.mv, i.mp, i.mr = r.i(), r.i(), r.i(); i.fs = []
                for k in range(3):
                    s = Sec(); c = r.c(); s.bucle, s.suelta, s.modo = r.i(), r.i(), r.i(); s.datos = r.b(c)
                    if k == 0 and v <= 3: s.datos = bytes(x * 2 & 255 for x in s.datos)
                    i.fs.append(s)
            elif i.tipo == 5:
                sec5(i); i.tam, i.pos, k = r.i(), r.i(), r.i(); i.ondas = [r.b(i.tam) for _ in range(k)]
            else: sys.exit('instrumento de tipo %d' % i.tipo)
            i.nombre = r.b(r.i()); m.inst[n] = i
        assert r.fin(), (r.o, len(d))

    def secuencias(m):
        m.sec = {}
        for blo, tipo in (('SEQUENCES', 1), ('SEQUENCES_VRC6', 2), ('SEQUENCES_N163', 5), ('SEQUENCES_N106', 5)):
            if blo not in m.B: continue
            v, d = m.B[blo]; r = Lector(d); n = r.i(); orden = []
            for _ in range(n):
                k = r.i(); t = r.i(); s = Sec(); c = r.c(); s.bucle = r.i()
                if s.bucle == c: s.bucle = -1
                if v == 4 or tipo == 5: s.suelta, s.modo = r.i(), r.i()
                s.datos = r.b(c)[:MAX_SEQ]; m.sec[tipo, k, t] = s; orden.append(s)
            if tipo != 5:
                assert v in (4, 6), v
                if v == 6:
                    for s in orden: s.suelta, s.modo = r.i(), r.i()
            assert r.fin(), blo

    def frames(m):
        v, d = m.B['FRAMES']; r = Lector(d); assert v == 3; m.p = []
        for _ in range(m.pistas):
            p = Inst(); n = r.i(); p.vel = r.i(); p.tempo = r.i(); p.filas = r.i()
            p.frames = [list(r.b(m.nch)) for _ in range(n)]; m.p.append(p)
        assert r.fin()

    def patrones(m):
        v, d = m.B['PATTERNS']; r = Lector(d); assert 4 <= v <= 5; m.pat = {}
        while not r.fin():
            t, c, p, n = r.i(), r.i(), r.i(), r.i()
            filas = m.pat.setdefault((t, c, p), {})
            for _ in range(n):
                f = r.i(); no, oc, ins, vol = r.b(4); ef = []
                for _ in range(m.fx[c][t]):
                    e, q = r.c(), r.c()
                    if e:
                        e = EF[e]
                        if m.can[c][0] == N163 and e == 'SAMPLE_OFFSET': e = 'N163_WAVE_BUFFER'
                        if m.ver < 0x450: e = CONV.get(e, e)   # (mismo orden que ReadBlock_Patterns)
                        ef.append((e, q))
                    else: ef.append(('NONE', 0))
                filas[f] = (no, oc, ins, vol, ef)

    def muestras(m):
        m.dpcm = {}
        if 'DPCM SAMPLES' not in m.B: return
        r = Lector(m.B['DPCM SAMPLES'][1])
        for _ in range(r.c()):
            k = r.c(); nom = r.b(r.i()); t = r.i(); d = r.b(t); m.dpcm[k] = d + b'\xAA' * ((1 - t) & 15)
        assert r.fin()

    def fds_octavas(m):
        """archivos de antes del bloque PATTERNS 5: el FDS se anotaba dos octavas más arriba (FamiTrackerDoc.cpp)"""
        if m.B['PATTERNS'][0] >= 5 or not m.chip & FDS: return
        c = m.can.index((FDS, 'F'))
        for (t, k, p), f in m.pat.items():
            if k != c: continue
            for q, (no, oc, ins, vol, ef) in list(f.items()):
                if 0 < no < 13:
                    n = min(no - 1 + oc * 12 + 24, 95); f[q] = (n % 12 + 1, n // 12, ins, vol, ef)
        for x in m.inst.values():
            if x.tipo == 4 and x.fs[1].datos and x.fs[1].modo == 1:
                x.fs[1].datos = bytes(min((b - 256 if b > 127 else b) + 24, 95) & 255 for b in x.fs[1].datos)


def tablas(m):
    """periodos (SoundGen.cpp, DetuneTable.cpp) y vibrato"""
    clk = 1789773.0
    f = lambda n: 440.0 * 2 ** ((n - 45) / 12)
    r = lambda x: int(math.floor(x + .5))
    P = {'ntsc': [r(clk / f(n) / 16 - 1) for n in range(96)], 'sawtooth': [r(clk / f(n) / 14 - 1) for n in range(96)],
         'fds': [r(f(n) * 65536 * 16 / clk) for n in range(96)] }
    if m.n163: P['n163'] = [min(0xFFFF, r(f(n) * m.n163 * 15 * 262144 / clk)) for n in range(96)]
    nv = [1, 1.5, 2.5, 4, 5, 7, 10, 12, 14, 17, 22, 30, 44, 64, 96, 128]
    ov = [1, 1, 2, 3, 4, 7, 8, 15, 16, 31, 32, 63, 64, 127, 128, 255]
    V = bytes((int(math.sin(j / 16 * 3.1415 / 2) * nv[i]) if m.vib else int(j * ov[i] / 16 + 1)) & 255
              for i in range(16) for j in range(16))
    return P, V


def driver(m, asm, cc65):
    d = tempfile.mkdtemp(); cfg = d + '/d.cfg'
    open(cfg, 'w').write('MEMORY{ZP:start=$00,size=$100,type=rw,file="";RAM:start=$200,size=$600,type=rw,file="";'
                         'PRG:start=$8000,size=$8000,type=rw,file=%O;}\nSEGMENTS{ZEROPAGE:load=ZP,type=zp;'
                         'BSS:load=RAM,type=bss;CODE:load=PRG,type=rw;}\n')
    D = ['NAMCO_CHANNELS=%d' % max(m.n163, 1), 'RELOCATE_MUSIC', 'USE_BANKSWITCH', 'USE_OLDVIBRATO', 'USE_LINEARPITCH', 'PACKAGE']
    D += ['USE_' + n for c, n in NOMBRES.items() if m.chip & c]
    x = [os.path.join(cc65, 'ca65') if cc65 else 'ca65', os.path.join(asm, 'driver.s'), '-g', '-o', d + '/d.o']
    for k in D: x += ['-D', k]
    subprocess.run(x, check=True)
    subprocess.run([os.path.join(cc65, 'ld65') if cc65 else 'ld65', '-C', cfg, '-o', d + '/d.bin', '-Ln', d + '/d.lbl', d + '/d.o'], check=True)
    L = {n: int(a, 16) for a, n in re.findall(r'al 00(\w{4}) \.(\S+)', open(d + '/d.lbl').read())}
    b = bytearray(open(d + '/d.bin', 'rb').read()); P, V = tablas(m)
    dif = {}
    for n, t in P.items():
        e = 'ft_periods_' + n
        if e in L:
            o = L[e] - 0x8000; v = struct.unpack_from('<96H', b, o); dif[n] = max(abs(x - y) for x, y in zip(v, t))
            struct.pack_into('<96H', b, o, *t)
    o = L['ft_vibrato_table'] - 0x8000; b[o:o + 256] = V
    if 'ft_channel_enable' in L:
        o = L['ft_channel_enable'] - 0x8000; b[o:o + m.nch] = b'\1' * m.nch
    assert L['ft_music_addr'] == 0x8000 + len(b) - 2
    b[-2:] = struct.pack('<H', 0x8000 + len(b))
    return b, dif


class Trozo:
    def __init__(s, tipo, eti): s.tipo, s.eti, s.d, s.banco = tipo, eti, [], 0
    def b(s, *v): s.d += [x & 255 for x in v]
    def w(s, v): s.d += [v & 255, v >> 8 & 255]
    def r(s, e): s.d.append(('ref', e))
    def tam(s): return sum(2 if isinstance(x, tuple) and x[0] == 'ref' else 1 for x in s.d)


def compila_patron(m, t, p, c, asig, mapa):
    filas = m.pat.get((t, c, p), {}); nf = m.p[t].filas; chip, nom = m.can[c]
    cmds = [n for n, k in CMD if not k or m.chip & k]; C = lambda n: cmds.index(n) | 0x80
    out = []; dur = 0; defd = 0xFF; ult = MAX_INST + 1; dinst = 0
    vacia = (0, 0, MAX_INST, MAX_VOL, [])
    sal = lambda *v: out.extend(x & 255 for x in v)
    def wd():
        nonlocal dur
        if defd == 0xFF:
            if not out and dur > 0: sal(0)
            if dur > 0: sal(dur - 1)
        dur = 0
    def usada(f):
        x = filas.get(f, vacia)
        return x[0] > 0 or x[2] < MAX_INST or x[2] == HOLD or x[3] < MAX_VOL or any(e != 'NONE' for e, _ in x[4])
    def huecos(f0):
        ini, esp, n = -1, 0, 0
        for f in range(f0, nf):
            u = usada(f)
            if f == f0 and not u: return 0xFF, ini
            if f > f0:
                if u:
                    if ini == -1: ini = esp
                    elif ini == esp: n += 1
                    else: return n, ini
                    esp = 0
                else: esp += 1
        if ini == esp: n += 1
        return n, ini
    dp = nom == 'DPCM'; lineal = chip in (FDS, N163)
    for f in range(nf):
        no, oc, ins0, vol, ef = filas.get(f, vacia); ef = list(ef)
        ins = ins0 if ins0 in (MAX_INST, HOLD) else (asig.index(ins0) if ins0 in asig else 0)
        acc = False
        for e, q in list(ef):
            if e == 'DELAY' and q > 0:
                wd()
                for k, (e2, q2) in enumerate(ef):
                    if e2 in ('SKIP', 'JUMP'): sal(C(e2), q2 + 1); ef[k] = ('NONE', 0)
                acc = True; sal(C('DELAY'), q)
        n, tam = huecos(f); tam &= 0xFF if tam >= 0 else 0xFFFF
        if n > 2:
            if tam != defd and n != 0xFF: wd(); defd = tam & 0xFF; sal(C('SET_DURATION'), defd)
        elif defd != 0xFF and defd != tam: wd(); defd = 0xFF; sal(C('RESET_DURATION'))
        if no not in (HALT, RELEASE):
            if ins != ult and ins < MAX_INST:
                ult = ins
                if not dp:
                    wd()
                    if ins < 16: sal(0xE0 | ins)
                    else: sal(C('INSTRUMENT'), ins << 1)
                    acc = True
                else: dinst = ins0; vol = MAX_VOL
            if ins == HOLD and not dp: wd(); sal(C('HOLD')); acc = True
            if ins == ult and ins < MAX_INST and not dp: wd(); acc = True
        if no == 0: nn = 0xFF
        elif no == HALT: nn = 0x7E
        elif no == RELEASE: nn = 0x7D
        elif no == ECHO: nn = 0x6F + oc
        elif dp:
            k = mapa.get((dinst, oc, no - 1), 0); nn = k - 1 if k else 0xFF
            if not k: print('aviso: DPCM sin muestra, patrón %d fila %d' % (p, f))
        elif nom == 'NOI': nn = ((no - 1 + oc * 12) & 15) | 16
        else: nn = no - 1 + oc * 12
        for e, q in ef:
            if e == 'NONE': continue
            wd(); acc = True
            if e == 'SPEED': sal(C('TEMPO' if q >= m.corte and m.p[t].tempo else 'SPEED'), q or 1)
            elif e in ('JUMP', 'SKIP'): sal(C(e), q + 1)
            elif e == 'HALT': sal(C(e), q)
            elif e == 'VOLUME':
                if nom in ('SQ1', 'SQ2', 'TRI', 'NOI', 'M1', 'M2') and (q <= 0x1F or 0xE0 <= q <= 0xE3): sal(C(e), q & 0x9F)
            elif e == 'PORTAMENTO' and not dp: sal(*((C(e), q) if q else (C('CLEAR'),)))
            elif e in ('PORTA_UP', 'PORTA_DOWN') and not dp:
                if not q: sal(C('CLEAR'))
                else: sal(C('PORTAUP' if (e == 'PORTA_UP') != lineal else 'PORTADOWN'), q)
            elif e in ('SWEEPUP', 'SWEEPDOWN'):
                if c < 2: sal(C('SWEEP'), (0x88 if e == 'SWEEPUP' else 0x80) | q & 0x77)
            elif e == 'ARPEGGIO' and not dp: sal(*((C(e), q) if q else (C('CLEAR'),)))
            elif e in ('VIBRATO', 'TREMOLO') and not dp: sal(C(e), (q & 15) << 4 | q >> 4)
            elif e == 'PITCH' and not dp:
                if q == 0x80: sal(C('RESET_PITCH'))
                else: sal(C('PITCH'), ((256 - q) & 255 or 255) if lineal else q)
            elif e == 'DAC' and dp: sal(C(e), q & 0x7F)
            elif e == 'DUTY_CYCLE' and nom not in ('TRI', 'DPCM'): sal(C('DUTY'), q)
            elif e == 'SAMPLE_OFFSET' and dp: sal(C('OFFSET'), q)
            elif e in ('SLIDE_UP', 'SLIDE_DOWN') and not dp: sal(C(e), q)
            elif e == 'VOLUME_SLIDE' and not dp: sal(C('VOL_SLIDE'), q)
            elif e == 'NOTE_CUT':
                if q >= 0x80 and nom == 'TRI': sal(C('LINEAR_COUNTER'), q - 0x80)
                elif q < 0x80: sal(C(e), q)
            elif e == 'RETRIGGER' and (dp or nom == 'TRI'):
                if dp: sal(C(e), q + 1)
                elif q <= 0x7F: sal(C(e), q)
            elif e == 'DPCM_PITCH' and dp: sal(C(e), q)
            elif e == 'NOTE_RELEASE' and q < 0x80: sal(C(e), q)
            elif e == 'DELAYED_VOLUME' and not dp and q >> 4 and q & 15: sal(C(e), q)
            elif e == 'TRANSPOSE' and not dp: sal(C(e), q)
            elif e == 'PHASE_RESET': sal(C('DPCM_PHASE_RESET' if dp else e), q)
            elif e == 'HARMONIC': sal(C(e), q)
            elif e == 'TARGET_VOLUME_SLIDE' and not dp: sal(C('TARGET_VOL_SLIDE'), q)
            elif e.startswith('FDS_') and nom == 'F':
                sal(C(e.replace('SPEED', 'RATE')), (0x80 if q == 0xE0 else q ^ 0x40) if e == 'FDS_VOLUME' else q)
            elif e == 'N163_WAVE_BUFFER' and chip == N163 and q <= 0x7F: sal(C(e), 0x80 if q == 0x7F else q)
        if vol < MAX_VOL: wd(); sal(0xF0 | vol); acc = True
        if nn == 0xFF:
            if acc: sal(0)
        else: wd(); sal(nn + 1)
        dur += 1
    wd()
    return bytes(out)


def musica(m):
    T = []
    def nuevo(tipo, eti): x = Trozo(tipo, eti); T.append(x); return x
    usados = {x[2] for f in m.pat.values() for x in f.values()}
    asig = [i for i in range(MAX_INST) if i in m.inst and i in usados]
    acc = set(); ins = 0; orden = []
    for t, p in enumerate(m.p):
        for fr in p.frames:
            fil = m.pat.get((t, DPCM, fr[DPCM]), {})
            for k in range(p.filas):
                x = fil.get(k)
                if x:
                    if x[2] < MAX_INST: ins = x[2]
                    if 0 < x[0]: acc.add((ins, x[1], x[0] - 1))
    cab = nuevo('CAB', '')
    for e in ('CANCIONES', 'INSTS', 'MLISTA', 'MUESTRAS', 'GROOVES'): cab.r(e)
    ofl = cab.tam(); iflag = len(cab.d); cab.b(0 if m.vib else 2)
    if m.chip & FDS: cab.r('ONDASFDS')
    vel = m.vel or 60; cab.w(vel * 60); cab.w((m.vel or 50) * 60)
    if m.chip & N163: cab.b(m.n163)
    # secuencias
    def sec(s, e):
        x = nuevo('SEC', e); n = len(s.datos)
        x.b(n, -1 if s.bucle > n else s.bucle, s.suelta + 1 if s.suelta != -1 else 0, s.modo); x.b(*s.datos)
    us = {(m.inst[i].tipo, k, t) for i in asig if m.inst[i].tipo != 4 for t, (on, k) in enumerate(m.inst[i].sec) if on}
    for k in sorted(us):
        if k in m.sec and m.sec[k].datos: sec(m.sec[k], ('s',) + k)
    for i, x in sorted(m.inst.items()):
        if x.tipo == 4 and i in asig:
            for k, s in enumerate(x.fs):
                if s.datos: sec(s, ('f', i, k))
    lis = nuevo('LI', 'INSTS'); of = nuevo('ONDAS', 'ONDASFDS') if m.chip & FDS else None
    ondas = {}; num = {}
    for i in asig:
        x = m.inst[i]
        if x.tipo == 5:
            k = (x.tam, tuple(x.ondas))
            if k not in ondas:
                ondas[k] = i; z = nuevo('ONDAN', ('w', i)); z.b(len(x.ondas))
                for w in x.ondas: z.b(*[w[j + 1] << 4 | w[j] for j in range(0, x.tam, 2)])
    nw = 0
    for n, i in enumerate(asig):
        x = m.inst[i]; lis.r(('i', n)); z = nuevo('INST', ('i', n))
        if x.tipo == 4:
            z.b(7, sum(1 << k for k, s in enumerate(x.fs) if s.datos))
            for k, s in enumerate(x.fs):
                if s.datos: z.r(('f', i, k))
            z.b(*[x.mod[2 * k] | x.mod[2 * k + 1] << 3 for k in range(16)]); z.b(x.mr, x.mp); z.w(x.mv)
            of.b(*x.onda); z.b(nw); nw += 1
        else:
            si = [(t, k) for t, (on, k) in enumerate(x.sec) if on and (x.tipo, k, t) in m.sec and m.sec[x.tipo, k, t].datos]
            z.b({1: 0, 2: 4, 5: 9}[x.tipo], sum(1 << t for t, _ in si))
            for t, k in si: z.r(('s', x.tipo, k, t))
            if x.tipo == 5: z.b(x.tam >> 1, x.pos); z.r(('w', ondas[x.tam, tuple(x.ondas)]))
    # muestras DPCM
    ml = nuevo('ML', 'MLISTA'); mapa = {}; banco = []
    for i in sorted(m.inst):
        x = m.inst[i]
        if x.tipo != 1: continue
        for (oc, no), (s, pi, dl) in sorted(x.dpcm.items()):
            if s and (i, oc, no) in acc and s - 1 in m.dpcm:
                if s - 1 not in banco: banco.append(s - 1)
                ml.b(pi | (pi & 0x80) >> 1, dl, banco.index(s - 1) * 3); mapa[i, oc, no] = len(mapa) + 1
    mu = nuevo('MU', 'MUESTRAS'); mu.b(*[0] * 3 * len(banco))
    nuevo('G', 'GROOVES').b(0)
    cs = nuevo('LC', 'CANCIONES'); can = []
    for t, p in enumerate(m.p):
        cs.r(('c', t)); z = nuevo('C', ('c', t)); z.r(('fl', t)); z.b(len(p.frames), p.filas, p.vel, p.tempo, 0); can.append(z)
        z.b(0)
    # orden de los canales en el driver
    nom = [n for _, n in m.can]
    on = [n for n in ['SQ1', 'SQ2', 'TRI', 'NOI', 'M1', 'M2', 'V1', 'V2', 'VS'] + ['N%d' % i for i in range(8)] + ['F', 'DPCM'] if n in nom]
    ordc = [nom.index(n) for n in on]
    vistos = {}; frames = []; npat = 0
    for t, p in enumerate(m.p):
        fl = nuevo('FL', ('fl', t)); fs = []
        for k, fr in enumerate(p.frames): fl.r(('fr', t, k)); fs.append(nuevo('FR', ('fr', t, k)))
        eti = {}
        for pp in range(256):
            for c in range(m.nch):
                if any(fr[c] == pp for fr in p.frames):
                    d = compila_patron(m, t, pp, c, asig, mapa); npat += 1
                    if d not in vistos: vistos[d] = ('p', t, pp, c); nuevo('PAT', vistos[d]).b(*d)
                    eti[pp, c] = vistos[d]
        for z, fr in zip(fs, p.frames):
            z.pats = [eti[fr[c], c] for c in ordc]
            for e in z.pats: z.r(e)
            frames.append(z)
        fl.total = fl.tam() + sum(z.tam() for z in fs)
    datos = [m.dpcm[k] for k in banco]
    return T, cab, iflag, can, mu, datos, frames, npat, len(vistos)


def enlaza(m, drv, asm_info):
    T, cab, iflag, can, mu, datos, frames, npat, nu = musica(m); D = len(drv)
    tot = sum(x.tam() for x in T); mt = sum(len(d) + (-len(d) & 63) for d in datos)
    ini = D + tot; ini = 0xC000 if ini < 0x4000 else ini + (-ini & 63) + 0x8000
    conb = ini + mt > 0xFFFF or mt > 0x4000 or D + tot + mt > 0x8000
    por = {x.eti: x for x in T}; L = {}; PB = 3
    if conb:
        for z in frames: z.d += [('ban', e) for e in z.pats]
        cab.d[iflag] |= 1; o = 0
        FIJ = ('FL', 'FR', 'PAT')
        for x in T:
            if x.tipo not in FIJ: L[x.eti] = o; o += x.tam()
        if o + D > 0x3000: sys.exit('instrumentos y secuencias: %d bytes de más' % (o + D - 0x3000))
        libres = 0x3000 - o - D; b = PB
        for x in T:
            if x.tipo not in FIJ: continue
            s = x.tam()
            if x.tipo == 'FL': s = s + sum(z.tam() for z in frames if z.eti[1] == x.eti[1])
            if x.tipo != 'FR' and o + D + s > 0x4000: o = 0x3000 - D; b += 1
            L[x.eti] = o; x.banco = b if b >= 4 else (o + D) >> 12; o += x.tam()
        bm = (b if b >= 4 else (o + D) >> 12) + 1
    else: o = 0
    if not conb:
        for x in T: L[x.eti] = o; o += x.tam()
    # punteros de las muestras
    dirs = []; a, ba = (0xC000, bm) if conb else (ini, 0)
    mu.d = []
    for d in datos:
        if conb and a + len(d) >= 0xF000: a = 0xC000; ba += 3
        mu.b(a >> 6, len(d) >> 4, ba); dirs.append((ba, a)); a += len(d); a += -a & 63
    if conb:
        for z in can: z.d[-1] = max(por[z.d[0][1]].banco, PB)
    img = bytearray(drv)
    def pon(x):
        for v in x.d:
            if isinstance(v, tuple):
                if v[0] == 'ref': img.extend(struct.pack('<H', L[v[1]]))
                else: img.append(max(por[v[1]].banco, PB))
            else: img.append(v)
    if conb:
        for x in [x for x in T if x.tipo not in FIJ] + [x for x in T if x.tipo in FIJ]:
            if x.tipo in FIJ and x.banco > PB:
                while len(img) >> 12 < x.banco: img.extend(b'\0' * (0x1000 - (len(img) & 0xFFF)))
            pos = (x.banco << 12 | (L[x.eti] + D) & 0xFFF) if x.tipo in FIJ and x.banco >= 4 else L[x.eti] + D
            assert len(img) == pos, (x.eti, hex(len(img)), hex(pos))
            pon(x)
        for (ba, a), d in zip(dirs, datos):
            p = ba * 4096 + a - 0xC000; img.extend(b'\0' * (p - len(img))); img.extend(d)
        ultimo = (dirs[-1][0] if dirs else bm) + 1
        bancos = [0, 1, 2, 3] + [min(bm + i, ultimo) for i in range(3)] + [ultimo]
        img.extend(b'\0' * (-len(img) & 0xFFF))
        while len(img) >> 12 <= ultimo: img.extend(b'\0' * 4096)
    else:
        for x in T: pon(x)
        for (ba, a), d in zip(dirs, datos): img.extend(b'\0' * (a - 0x8000 - len(img))); img.extend(d)
        bancos = [0] * 8
    vel = 1000000 // m.vel if m.vel else 16666   # (Dn-FamiTracker pone 1000000 / 60; así lo leen todos)
    h = b'NESM\x1a\x01' + bytes([m.pistas, 1]) + struct.pack('<HHH', 0x8000, 0x8008, 0x800B) + m.tit + m.aut + m.cop
    h += struct.pack('<H', vel) + bytes(bancos) + struct.pack('<H', 1000000 // (m.vel or 50)) + bytes([0, m.chip, 0, 0, 0, 0])
    assert len(h) == 128
    print('driver %d, datos %d, muestras %d, %s' % (D, tot, mt, 'bancos %s' % bancos if conb else 'sin bancos'))
    if conb: print('libres para instrumentos: %d' % libres)
    print('patrones %d (%d distintos)' % (npat, nu))
    return h + bytes(img)


if __name__ == '__main__':
    a = argparse.ArgumentParser(); a.add_argument('ftm'); a.add_argument('nsf'); a.add_argument('--driver', required=True)
    a.add_argument('--cc65', default=''); a = a.parse_args()
    m = Modulo(a.ftm); drv, dif = driver(m, a.driver, a.cc65); print('tablas de notas, diferencia con las del driver:', dif)
    print('canales', m.ids); s = enlaza(m, drv, None); open(a.nsf, 'wb').write(s); print(len(s), 'bytes')
