#!/usr/bin/env python3
"""Genera MAPROUT.BIN (tabla mapper -> RBF del OS del EverDrive N8) a partir de hdl/rtl/n8_top.v.

El archivo tiene 1024 bytes (dos sectores). Sector 0 = el formato de fábrica: tabla normal (bytes 0-255) y
tabla de save state (256-511). Sector 1 (bytes 512-1023) = extensión propia para NES 2.0: los mappers 256-767
(byte 512 + mapper - 256). Cada byte es el número del RBF de MAPS/ que atiende ese mapper, o $FF si no está
soportado. El OS de fábrica solo lee los primeros 512; el propio, con un MAPROUT de 512 bytes, da «no soportado»
a los mappers de 256 en adelante. Aquí:
  - cada mapper del selector de n8_top.v va al RBF en cuyo bloque `ifdef N8_RBF_nnn` aparece
    (el mapper 0 lo tienen todos; va al 100);
  - 254 (FDS) queda apuntando a 254.RBF, el del propio cartucho, si se pide con --fds;
  - el 107.RBF, el 108.RBF y el 109.RBF (reproductor NSF; el 108, con el VRC7; el 109, con el FDS; y el 124, con los seis chips) no entran: los elige el OS al abrir un .nsf (SOLO_OS); tampoco los multijuegos 111-119 y 121, ni el 122;
  - la tabla de save state queda vacía: nuestros RBF no implementan save states.

  python3 -I hdl/tools/gen_maprout.py SALIDA/MAPROUT.BIN [--fds] [--lista]
"""
import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]


# RBF que no van en MAPROUT: los elige el OS (107, 108 y 109: el reproductor NSF, con su mapper 31; el 108 con el VRC7
# y el 109 con el FDS; los juegos del mapper 31 siguen en el RBF de siempre).
SOLO_OS = {107, 108, 109, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 124}   # 124: el reproductor NSF con los seis chips; 114: el mapper 45 grande (lo elige el OS); 115: el 176 grande (ídem); 118: el 256 y 119: el 90 grande (ídem); 121: 45, 46, 104, 126, 215 y 289; 122: el 268 del Jim Power; 116: el 162 grande (ídem); 120: la prueba de los save states (el 110 del autor)


def routing(text):
    """{mapper: rbf} según los bloques `ifdef N8_RBF_nnn del case (mapper_id) del selector `g`."""
    body = text.split("case (mapper_id)", 1)[1].split("endcase", 1)[0]
    rbf, pending, out = None, [], {}
    for line in body.splitlines():
        m = re.search(r"`ifdef N8_RBF_(\d+)", line)
        if m:
            rbf = int(m.group(1))
        code = line.split("//", 1)[0]
        pending += [int(n) for n in re.findall(r"(?:8|12)'d(\d+)", code)]
        if re.search(r"\bg\s*=\s*bus_\w+", code):
            if rbf not in SOLO_OS:
                for n in pending:
                    out[n] = rbf
            pending = []
    out.setdefault(0, 100)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("salida")
    ap.add_argument("--fds", action="store_true", help="mapper 254 (FDS) -> 254.RBF del cartucho")
    ap.add_argument("--lista", action="store_true", help="escribir también la lista de mappers por RBF")
    ap.add_argument("--base", metavar="MAPROUT", help="partir de este MAPROUT (el de fábrica): los mappers que no "
                    "implementamos siguen en sus RBF, y su tabla de save state se conserva")
    ap.add_argument("--maps", metavar="DIR", help="con --base: carpeta MAPS de la SD; los mappers de la base cuyo "
                    "RBF no esté ahí pasan a $FF (no soportado)")
    a = ap.parse_args()
    r = routing((ROOT / "hdl/rtl/n8_top.v").read_text())
    if any(v is None for v in r.values()):
        sys.exit("mapper fuera de un bloque N8_RBF_nnn: " + str(sorted(k for k, v in r.items() if v is None)))
    data = bytearray([0xFF] * 1024)
    de_base = {}
    if a.base:
        base = pathlib.Path(a.base).read_bytes()
        if len(base) not in (256, 512, 1024):
            sys.exit(f"{a.base}: {len(base)} bytes; un MAPROUT mide 256, 512 o 1024")
        data[:len(base)] = base
        if a.maps:                                   # rutas de la base a RBF que no existen -> no soportado
            for i in range(1024):
                if data[i] != 0xFF and not (pathlib.Path(a.maps) / f"{data[i]:03d}.RBF").exists():
                    data[i] = 0xFF
    for m, v in r.items():
        if m < 256:
            data[m] = v
            data[256 + m] = 0xFF                     # nuestros RBF no tienen save states
        elif m < 768:
            data[512 + m - 256] = v                  # NES 2.0: el sector 1 del MAPROUT propio
        else:
            print(f"AVISO: mapper {m} >= 768: no cabe en el MAPROUT de 1 KiB (no se escribe)", file=sys.stderr)
    if a.base:
        de_base = {m: data[m] for m in range(256) if data[m] != 0xFF and m not in r}
        de_base.update({m: data[512 + m - 256] for m in range(256, 768) if data[512 + m - 256] != 0xFF and m not in r})
    if a.fds:
        data[254] = 254
    out = pathlib.Path(a.salida)
    out.write_bytes(bytes(data))
    por_rbf = {}
    for m, v in sorted(r.items()):
        por_rbf.setdefault(v, []).append(m)
    print(f"{out}: {len(r)} mappers en {len(por_rbf)} RBF" + (" + FDS (254)" if a.fds else "")
          + (f" + {len(de_base)} de la base ({a.base})" if a.base else ""))
    if a.lista:
        for v in sorted(por_rbf):
            print(f"  {v:03d}.RBF ({len(por_rbf[v])}): " + ", ".join(map(str, por_rbf[v])))
        if de_base:
            print("  de la base: " + ", ".join(f"{m}->{v:03d}" for m, v in sorted(de_base.items())))
    return 0


if __name__ == "__main__":
    sys.exit(main())
