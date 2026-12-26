; ss.inc — constantes de los save states compartidas por ss.s (overlay 4: preparar al lanzar) y ss_res.s (overlay 5:
; instalar y código residente). GPL-3.0-or-later. Ver docs/save-states-diseno.md.

REG_RAM   = 129
SS_TABLA  = $6600               ; banco 8: la tabla de reposición del mapper del juego, si es de las del overlay 2 (ss.s la copia al
                                ; lanzar; hasta entonces es el búfer de un sector de gg.s y fds_ovl.s, que ya han acabado)
OPC_SS    = $6131               ; N8OP +17: save states (0/1) y +18 su suma + $A5 (opciones.s)
SS_REG    = $6160               ; banco 8: "N8SS", +4 1 = archivo usable, +5..+8 su primer sector, +9 mapper, +10 byte 8,
                                ; +11 cfg, +12 CHR, +13 PRG, +14 sesión (sube en cada lanzamiento), +15 1 = la FPGA ve
                                ; el dato de las escrituras de la APU (en las dos consolas: medido en la NES el 23-12-2026;
                                ; con 0 la APU no se restaura con lo espiado), +16 ranura actual (0-3), +17 ranuras del archivo (1-4)
SS_REG_TAM = 18
SS_SONDEO = $4200               ; la M4K de la FPGA (ss_motor.v)
SS_SALIDA = $4300               ; el programa de salida: «sta SS_SALE» y, desde SS_LISTA, lo que monta el residente
SS_LISTA  = SS_SALIDA + 3
SS_LISTA_FIN = $43C0 - 12       ; hasta aquí las escrituras del mapper (5 bytes cada una); luego ldy/ldx/lda/jmp
SS_APU    = $43C0
SS_MAP2   = $43D8               ; bytes 8-15 de los registros del mapper (versión 2 del motor)
SS_COPIA  = $4230               ; la copia del espía: registros del juego que no salen por SS_MAP (144 bytes; VRC6, VRC7, N163,
SS_COPIA_N = 144                ; MMC5 y FDS: tools/bios/ss_mapas.py)
SS_PPU    = $43E0               ; t bajo, t alto, w|x, $2000, $2001
SS_VER    = $43E6
SS_FIRMA  = $43E7
SS_MAP    = $43E8
SS_A      = $43F0
SS_X      = $43F1
SS_Y      = $43F2
SS_S      = $43F3
SS_ENTRA  = $43F5
SS_SALE   = $43F6
SS_CTL    = $43F7               ; bit 0 = vista de la fuente, bits 2-1 = banco de CHR-RAM (30, 28, 96 y 13), bit 3 = CHR prestada (512 KiB), bit 7 = al menú del OS
SS_ACCION = $43F8               ; 1 guardar, 2 cargar, 3 menú
SS_COMBO  = $43F9               ; guardar, cargar, menú
MOTOR_VER = 7                   ; v5: lee el mando en las lecturas del juego (modo 00 del CPLD en $4016 + bit 3 del
                                ; reg 9 en la NES) y engancha el NMI solo con acción; copia de la paleta, página de la OAM; v6: copia de 144 bytes; v7: la CHR prestada (SS_CTL, bit 3)
SS_PAL    = $42E0               ; la copia de la paleta del juego (32; $FF = sin escribir)
SS_OAM    = $43FC               ; la página de la última DMA de la OAM; +1 bit 7 = se vio
SECTORES  = 48                  ; una ranura (24 KiB)
SECT_GRANDE = 96                ; una ranura de los mappers con RAM grande (5, 254, 30, 28 y 96): detrás, los bancos 1-3 de la PRG-RAM
SECT_ARCH = 192                 ; el archivo: 4 ranuras (128 con clústeres de 64 KiB: 2 ranuras)
VERSION   = 2                   ; del bloque (la 1, de la fase 1, llevaba 8 bytes del mapper)
B_A       = 9                   ; zona A (bancos 9-11): el estado de ahora, capturado al entrar
B_B       = 5                   ; zona B (bancos 5-7): lo que se carga (la ranura de la SD o la copia sin archivo)
