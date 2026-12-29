#!/usr/bin/env python3
"""Empaqueta una compilación completa y propia para la microSD del EverDrive N8 China Version: todo lo que la
BIOS del cartucho lee de la tarjeta sale de este repositorio (nada de Krikzz).

  SD/EDFC/OS.BIN              el OS propio (os/build/OS.BIN)
  SD/EDFC/OSX.BIN             sus overlays de más: multijuego y COOLBOY (os/build/OSX.BIN, 1.3.0.59)
  SD/EDFC/NSFPLAY.BIN         el reproductor NSF (os/build/NSFPLAY.BIN): el OS lo copia a la SRAM al abrir un .nsf
  SD/EDFC/LANG.BIN            los idiomas del OS (os/build/LANG.BIN): inglés, español, portugués de Brasil, alemán, francés, polaco y ruso. Sin él el OS
                              va en inglés (el inglés está dentro de OS.BIN) y avisa si el idioma guardado es otro
  SD/EDFC/MAPS/255.RBF        el RBF del modo OS (hdl/out/255.RBF), el que la BIOS carga al encender
  SD/EDFC/MAPS/100-106.RBF    los mappers (hdl/out)
  SD/EDFC/MAPS/107.RBF        el reproductor NSF (hdl/out): mapper 31 con los chips de sonido y los niveles de canal
  SD/EDFC/MAPS/108.RBF        el reproductor NSF con el VRC7 (hdl/out), para los NSF que solo declaran ese chip
  SD/EDFC/MAPS/109.RBF        el reproductor NSF con el FDS (hdl/out), para los NSF que declaran ese chip
  SD/EDFC/MAPS/111-122.RBF    multijuegos y ROM grandes (hdl/out): multijuegos (111 COOLBOY, 112 Action 52, 114 mapper 45) y cachés de bancos
                              (117 MMC5, 113 mapper 63, 115 mapper 176, 116 mapper 162, 118 mapper 256, 119 mapper 90, 121 varios), 122 Jim Power
  SD/EDFC/MAPS/124.RBF        el reproductor NSF con los seis chips a la vez (hdl/out)
  SD/EDFC/MAPS/254.RBF        el Famicom Disk System (hdl/out; la BIOS FDS la pone el usuario: EDFC/DISKSYS.ROM)
  SD/EDFC/MAPROUT.BIN         mapper -> RBF, generado desde n8_top.v (con el 254 -> 254.RBF)
  SD/EDFC/SAVE/               carpeta vacía para las partidas (el OS la crea si falta)
  SD/EDFC/STATES/             carpeta vacía para los save states (el OS la crea si falta)
  LEEME.md, MAPPERS.txt, LICENSE, SHA256SUMS.txt

  make -C hdl build
  make -C os
  python3 -I release/make_release.py v0.4.0-beta   -> release/out/OpenFirmware-N8-v0.4.0-beta.zip

Exige un árbol git limpio: el LEEME del paquete cita el commit del que sale todo (GPL: fuente correspondiente).
"""
import hashlib
import pathlib
import re
import shutil
import subprocess
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
RBFS = [100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 111, 112, 113, 114, 115, 116, 117, 118, 119, 121, 122, 124, 254, 255]


def git(*a):
    return subprocess.run(["git", "-C", str(ROOT), *a], capture_output=True, text=True, check=True).stdout.strip()


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    ver = sys.argv[1]
    if git("status", "--porcelain"):
        sys.exit("el árbol git tiene cambios sin confirmar: haz commit antes de empaquetar")
    # La versión del título del menú la genera os/herramientas/version.py desde git (os/build/version.inc): en el commit
    # de la etiqueta sale sin número de compilación (v0.6.6-beta -> 0.6.6). Si no coincide, falta etiquetar o recompilar.
    m_ver = re.match(r"v?(\d+\.\d+\.\d+)", ver)
    inc_f = ROOT / "os/build/version.inc"
    inc = re.search(r'VERSION_OS\s+"([^"]*)"', inc_f.read_text()) if inc_f.exists() else None
    # Una beta puede llevar el número de la compilación probada (N8_VERSION_OS=1.3.0.9 al compilar el OS).
    beta = "-" in ver
    if not m_ver or not inc or not (inc.group(1) == m_ver.group(1) or
                                    (beta and re.fullmatch(re.escape(m_ver.group(1)) + r"\.\d+", inc.group(1)))):
        sys.exit(f"os/build/version.inc dice {inc.group(1) if inc else '?'} y la etiqueta {ver} pide "
                 f"{m_ver.group(1) if m_ver else '?'}: etiqueta este commit con {ver} y recompila (make -C os)")
    commit = git("rev-parse", "--short", "HEAD")
    out = ROOT / "release/out"
    name = f"OpenFirmware-N8-{ver}"
    stage = out / name
    if stage.exists():
        shutil.rmtree(stage)
    maps = stage / "SD/EDFC/MAPS"
    maps.mkdir(parents=True)
    (stage / "SD/EDFC/SAVE").mkdir()
    (stage / "SD/EDFC/STATES").mkdir()

    top = (ROOT / "hdl/rtl/n8_top.v").stat().st_mtime
    for n in RBFS:
        src = ROOT / f"hdl/out/{n}.RBF"
        if not src.exists():
            sys.exit(f"falta {src}: make -C hdl build")
        if src.stat().st_mtime < top:
            sys.exit(f"{src} es más antiguo que hdl/rtl/n8_top.v: recompila")
        (maps / f"{n}.RBF").write_bytes(src.read_bytes())

    os_bin = ROOT / "os/build/OS.BIN"
    lang_bin = ROOT / "os/build/LANG.BIN"
    fuentes = list((ROOT / "os/src").iterdir()) + [ROOT / "os/n8os.cfg", ROOT / "os/Makefile", ROOT / "os/herramientas/ovl_textos.py",
                                                    ROOT / "os/textos.json", ROOT / "os/herramientas/ss_textos.py",
                                                    ROOT / "os/herramientas/fuente.py", ROOT / "os/herramientas/textos.py"]
    ultima = max(p.stat().st_mtime for p in fuentes)
    if not os_bin.exists() or os_bin.stat().st_mtime < ultima:
        sys.exit(f"{os_bin} falta o es más antiguo que sus fuentes: make -C os")
    # LANG.BIN solo depende de los textos y de sus herramientas (make no lo rehace si cambia el código del OS)
    ultima_lang = max(p.stat().st_mtime for p in fuentes[-5:])
    if not lang_bin.exists() or lang_bin.stat().st_mtime < ultima_lang:
        sys.exit(f"{lang_bin} falta o es más antiguo que sus fuentes: make -C os")
    if os_bin.stat().st_size != 0xE000:
        sys.exit(f"{os_bin} mide {os_bin.stat().st_size} bytes y tendría que medir 57344 (24 KiB de overlays y 32 KiB de imagen)")
    (stage / "SD/EDFC/OS.BIN").write_bytes(os_bin.read_bytes())
    osx_bin = ROOT / "os/build/OSX.BIN"                                 # las ranuras $80-$83 (multijuego, COOLBOY, Jim Power, UNIF)
    if not osx_bin.exists() or osx_bin.stat().st_mtime < os_bin.stat().st_mtime - 5 or osx_bin.stat().st_size != 0x4000:
        sys.exit(f"{osx_bin} falta, es de otra compilación o no mide 16384 bytes: make -C os")
    (stage / "SD/EDFC/OSX.BIN").write_bytes(osx_bin.read_bytes())
    (stage / "SD/EDFC/LANG.BIN").write_bytes(lang_bin.read_bytes())    # EDFC/LANG.BIN: los siete idiomas
    nsf_bin = ROOT / "os/build/NSFPLAY.BIN"                             # el reproductor NSF (os/nsf)
    ultima_nsf = max(p.stat().st_mtime for p in list((ROOT / "os/nsf").iterdir()) + [ROOT / "os/herramientas/fuente.py"])
    if not nsf_bin.exists() or nsf_bin.stat().st_mtime < ultima_nsf:
        sys.exit(f"{nsf_bin} falta o es más antiguo que sus fuentes: make -C os")
    (stage / "SD/EDFC/NSFPLAY.BIN").write_bytes(nsf_bin.read_bytes())

    lista = subprocess.run([sys.executable, "-I", str(ROOT / "hdl/tools/gen_maprout.py"),
                            str(stage / "SD/EDFC/MAPROUT.BIN"), "--fds", "--lista"],
                           capture_output=True, text=True, check=True).stdout
    (stage / "MAPPERS.txt").write_text(
        f"OpenFirmware-EverDrive-N8-ChinaVersion {ver} (commit {commit})\n"
        "Mapper -> RBF. FDS (254) -> 254.RBF, con la BIOS FDS del usuario en EDFC/DISKSYS.ROM / "
        "FDS (254) -> 254.RBF, with the user's FDS BIOS in EDFC/DISKSYS.ROM.\n\n"
        + "\n".join(l.strip() for l in lista.splitlines()[1:]) + "\n")
    leeme = (ROOT / "release/LEEME.md").read_text().replace("{VERSION}", ver).replace("{COMMIT}", commit)
    (stage / "LEEME.md").write_text(leeme)
    (stage / "LICENSE").write_text((ROOT / "LICENSE").read_text())

    files = sorted(p for p in stage.rglob("*") if p.is_file() and p.name != "SHA256SUMS.txt")
    sums = "".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.relative_to(stage)}\n" for p in files)
    (stage / "SHA256SUMS.txt").write_text(sums)
    zpath = out / f"{name}.zip"
    with zipfile.ZipFile(zpath, "w", zipfile.ZIP_DEFLATED) as z:
        for p in sorted(stage.rglob("*")):
            if p.is_file():
                z.write(p, f"{name}/{p.relative_to(stage)}")
            elif p.is_dir() and not any(p.iterdir()):          # carpetas vacías (EDFC/SAVE)
                z.write(p, f"{name}/{p.relative_to(stage)}/")
    print(f"{zpath} ({zpath.stat().st_size} bytes), commit {commit}")
    print(sums, end="")
    return 0


if __name__ == "__main__":
    sys.exit(main())
