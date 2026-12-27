#!/usr/bin/env python3
# placas.py — la tabla de placas UNIF del OS (os/src/unif_placas.inc): nombre de la placa (campo MAPR, sin el prefijo
# NES-/UNL-/HVC-/BTL-/BMC-) -> número de mapper de iNES/NES 2.0. GPL-3.0-or-later.
#
# Los nombres y números son los de la tabla de Mesen2 (Core/NES/Loaders/UnifLoader.cpp, _boardMappings), solo las
# placas que tienen número de mapper (las que Mesen trata con un número propio fuera de iNES no se pueden lanzar aquí).
# El OS compara sin distinguir mayúsculas; aquí se guardan en mayúsculas.
#
# Formato de cada entrada: las letras del nombre (la última con el bit 7 encendido), el mapper (bits 7-0) y sus bits
# 11-8. La tabla acaba con un 0.
#
# Uso: python3 tools/unif/placas.py > os/src/unif_placas.inc

PLACAS = [
    ("11160", 299),
    ("12-IN-1", 331),
    ("190in1", 300),
    ("22211", 132),
    ("411120-C", 287),
    ("42in1ResetSwitch", 226),
    ("43272", 227),
    ("603-5052", 238),
    ("64in1NoRepeat", 314),
    ("70in1", 236),
    ("70in1B", 236),
    ("810544-C-A1", 261),
    ("830425C-4391T", 320),
    ("8157", 301),
    ("8237", 215),
    ("8237A", 215 | 0x1000),            # submapper 1
    ("830118C", 348),
    ("A65AS", 285),
    ("ANROM", 7),
    ("AX5705", 530),
    ("BB", 108),
    ("BS-5", 286),
    ("CITYFIGHT", 266),
    ("COOLBOY", 268),
    ("CNROM", 3),
    ("CPROM", 13),
    ("D1038", 59),
    ("DANCE", 256),
    ("DANCE2000", 518),
    ("DREAMTECH01", 521),
    ("EDU2000", 329),
    ("EKROM", 5),
    ("ELROM", 5),
    ("ETROM", 5),
    ("EWROM", 5),
    ("FARID_SLROM_8-IN-1", 323),
    ("FARID_UNROM_8-IN-1", 324),
    ("FK23C", 176),
    ("FK23CA", 176),
    ("FS304", 162),
    ("G-146", 349),
    ("GK-192", 58),
    ("GS-2004", 283),
    ("H2288", 123),
    ("HKROM", 4),
    ("KOF97", 263),
    ("KONAMI-QTAI", 190),
    ("K-3046", 336),
    ("KS7012", 346),
    ("KS7013B", 312),
    ("KS7016", 306),
    ("KS7017", 303),
    ("KS7031", 305),
    ("KS7032", 142),
    ("KS7037", 307),
    ("KS7057", 302),
    ("LH10", 522),
    ("LH32", 125),
    ("LH51", 309),
    ("MALISB", 325),
    ("MHROM", 66),
    ("N625092", 221),
    ("NROM", 0),
    ("NROM-128", 0),
    ("NROM-256", 0),
    ("NTBROM", 68),
    ("NTD-03", 290),
    ("NovelDiamond9999999in1", 201),
    ("RESET-TXROM", 313),
    ("RET-CUFROM", 29),
    ("RROM", 0),
    ("RROM-128", 0),
    ("SA-002", 136),
    ("SA-0036", 149),
    ("SA-0037", 148),
    ("SA-009", 160),
    ("SA-016-1M", 146),
    ("SA-72007", 145),
    ("SA-72008", 133),
    ("SA-9602B", 513),
    ("SA-NROM", 143),
    ("SAROM", 1),
    ("SBROM", 1),
    ("SC-127", 35),
    ("SCROM", 1),
    ("SEROM", 1),
    ("SGROM", 1),
    ("SHERO", 262),
    ("SKROM", 1),
    ("SL12", 116),
    ("SL1632", 14),
    ("SL1ROM", 1),
    ("SLROM", 1),
    ("SMB2J", 304),
    ("SNROM", 1),
    ("SOROM", 1),
    ("SUNSOFT_UNROM", 93),
    ("Sachen-74LS374N", 150),
    ("Sachen-74LS374NA", 243),
    ("Sachen-8259A", 141),
    ("Sachen-8259B", 138),
    ("Sachen-8259C", 139),
    ("Sachen-8259D", 137),
    ("Super24in1SC03", 176),
    ("SuperHIK8in1", 45),
    ("Supervision16in1", 53),
    ("T-230", 529),
    ("T-262", 265),
    ("TBROM", 4),
    ("TC-U01-1.5M", 147),
    ("TEK90", 90),
    ("TEROM", 4),
    ("TF1201", 298),
    ("TFROM", 4),
    ("TGROM", 4),
    ("TKROM", 4),
    ("TKSROM", 4),
    ("TLROM", 4),
    ("TLSROM", 4),
    ("TQROM", 4),
    ("TR1ROM", 4),
    ("TSROM", 4),
    ("TVROM", 4),
    ("UNROM", 2),
    ("UNROM-512-8", 30),
    ("UNROM-512-16", 30),
    ("UNROM-512-32", 30),
    ("UOROM", 2),
    ("VRC7", 85),
    ("YOKO", 264),
    ("158B", 258),
    ("DRAGONFIGHTER", 292),
    ("EH8813A", 519),
    ("HP898F", 319),
    ("F-15", 259),
    ("RT-01", 328),
    ("8-IN-1", 333),
    ("WS", 332),
    ("80013-B", 274),
    ("WAIXING-FW01", 227),
    ("HPxx", 260),
    ("HP2018A", 260),
    ("DRIPGAME", 284),
    ("60311C", 289),
    ("CHINA_ER_SAN2", 19),
    ("OneBus", 256),
]


def main():
    vistos = {}
    print("; unif_placas.inc — generado por tools/unif/placas.py (no editar a mano)")
    print("unif_placas:")
    total = 0
    for nombre, mapper in PLACAS:
        u = nombre.upper()
        if u in vistos:
            assert vistos[u] == mapper, nombre
            continue
        vistos[u] = mapper
        assert all(32 < ord(c) < 127 for c in u), nombre
        b = [ord(c) for c in u]
        b[-1] |= 0x80
        b += [mapper & 0xFF, mapper >> 8]
        total += len(b)
        print("        .byte   " + ", ".join("${:02X}".format(x) for x in b) + "   ; " + nombre + " = " + str(mapper))
    print("        .byte   0")
    print("; {} placas, {} bytes".format(len(vistos), total + 1))


if __name__ == "__main__":
    main()
