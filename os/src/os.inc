; os.inc — constantes comunes del OS propio del N8 clon (GPL-3.0-or-later).

PPUCTRL   = $2000
PPUMASK   = $2001
PPUSTATUS = $2002
PPUSCROLL = $2005
PPUADDR   = $2006
PPUDATA   = $2007
APU_DMC   = $4010
APU_EST   = $4015
MANDO1    = $4016
MANDO2    = $4017
APU_CONT  = $4017
REG_SEL   = $4400               ; número de registro (CPLD y FPGA)
REG_DAT   = $4401               ; dato
CPLD_MODO = $4402               ; modo del CPLD: 3 normal, 5 mientras se configura el FPGA
CPLD_EST  = $4403               ; lectura: estado del CPLD (bit 0: SPI libre)
CPLD_CFG  = $4403               ; escritura: byte de configuración del FPGA (con CPLD_MODO = 5)
REG_CHR   = 130                 ; FPGA, modo OS: banco de la CHR visible en $0000-$1FFF de la PPU
REG_ROJA  = 142                 ; FPGA, modo OS: fila de tiles del fondo que usa la tabla $1000 (la fuente roja): bits 4-0 = la
                                ; fila (0-29), bit 6 = también la siguiente, bit 7 = ninguna ($FF = apagado)
REG_INFO  = 143                 ; FPGA, modo OS: fila de tiles del fondo que usa el banco de REG_CHR + 1 (la fuente en el
                                ; color 3: la línea de información del juego, issue #16); bit 7 = ninguna
FILA_INFO_T = 26                ; la fila de tiles de la línea de información

; pantalla del menú (principal.s): filas de la lista por página y letras de cada fila (columnas 1-30 de la nametable)
FILAS     = 20
ANCHO     = 30

; tipos de arranque (arranque.s)
TIPO_FRIO   = 0                 ; la BIOS acaba de cargar el OS.BIN
TIPO_RESET  = 1                 ; reset (botón o kit Lava) estando en el OS
TIPO_VUELTA = 2                 ; reset estando en un juego: el RBF ha vuelto al modo OS

; caracteres de la fuente fuera de ASCII: los códigos son los de Windows-1252 (herramientas/fuente.py: codigo()), salvo
; ▶ ◀ █, que van en tres huecos sin definir de CP-1252 ($80-$FF se suben desde el overlay de la EEPROM: OVL_FUENTE)
C_a = $E1                       ; á
C_e = $E9                       ; é
C_i = $ED                       ; í
C_o = $F3                       ; ó
C_u = $FA                       ; ú
C_n = $F1                       ; ñ
C_ud = $FC                      ; ü
C_A = $C1                       ; Á
C_E = $C9                       ; É
C_I = $CD                       ; Í
C_O = $D3                       ; Ó
C_U = $DA                       ; Ú
C_N = $D1                       ; Ñ
C_UD = $DC                      ; Ü
C_INT = $BF                     ; ¿
C_EXC = $A1                     ; ¡
C_CURSOR = $81                  ; cursor del menú ▶
C_IZQ = $8D                     ; ◀
C_PUNTOS = $85                  ; … (nombre cortado)
C_BLOQUE = $8F                  ; bloque macizo (código del modo banco)
C_at = $E3                      ; ã
C_ot = $F5                      ; õ
C_ac = $E2                      ; â
C_ec = $EA                      ; ê
C_oc = $F4                      ; ô
C_cc = $E7                      ; ç
C_ag = $E0                      ; à
C_AC = $C2                      ; Â

; motivos por los que no se puede lanzar un juego (lanzar.s)
L_NOINES    = 1                 ; no empieza por "NES" $1A
L_TAM       = 2                 ; PRG o CHR fuera de lo que cabe (512 KiB cada una)
L_MAPROUT   = 3                 ; no está EDFC/MAPROUT.BIN
L_SINMAPPER = 4                 ; MAPROUT no tiene RBF para ese mapper
L_SINRBF    = 5                 ; no está EDFC/MAPS/NNN.RBF
L_FRAG      = 6                 ; el RBF no está contiguo en la tarjeta
L_SD        = 7                 ; error de lectura (fat_error)
L_FPGA      = 8                 ; no llegan los datos durante la configuración
; (9 = M_PROF, en principal.s)
L_SINSAVE   = 10                ; no está la carpeta EDFC/SAVE
L_LLENA     = 11                ; no hay sitio en la SD para una partida nueva
L_ESCRIBIR  = 12                ; error al escribir en la SD (pt_err)
L_PERDIDA   = 13                ; la partida de EDFC/SAVE está vacía (0 bytes)
L_PENDIENTE = 14                ; no se pudo guardar la partida anterior: no se lanza nada (pt_err)
; resultados de partida_pendiente (partida.s), que el menú enseña al arrancar
M_GUARDADA   = 15
M_NOGUARDADA = 16               ; (pt_err)
M_PERDIDA    = 17
M_NOARCH     = 18               ; modo banco: la ruta de la lista no está en la SD
; discos FDS (fds.s)
L_FDSMAL    = 19                ; imagen .fds mal formada (tamaño o bloque 1)
L_FDSNO     = 20                ; disco con rutina de disco propia: no carga con la BIOS parcheada
L_SINBIOS   = 21                ; no está EDFC/DISKSYS.ROM
L_BIOSEMU   = 22                ; BIOS FDS de un emulador (no corre en una consola)
L_BIOSRARA  = 23                ; BIOS FDS desconocida o de otro tamaño
M_DISCO     = 24                ; al arrancar: disco FDS guardado en la SD (fds_ovl.s)
; EEPROM serie del Bandai (eeprom.s)
L_EEPROM    = 25                ; la ventana de la EEPROM no responde (RBF sin ella o lectura que no llega)
M_EEPPERD   = 26                ; al arrancar: la consola se apagó sin RESET y la EEPROM de esa sesión se perdió
; idiomas (idioma.s)
IDIOMAS    = 7                 ; 0 inglés, 1 español, 2 portugués, 3 alemán, 4 francés, 5 polaco, 6 ruso (textos.py)
IDI_POLACO = 5
IDI_RUSO   = 6
CP_MAX     = 45                ; entradas de la tabla de nombres de cada fuente (fuente.py: NOMBRES_MAX)
CP_TAM     = 2 + 3 * CP_MAX    ; +0 entradas, +1 modo (1 = ruso), +2 altos, bajos y códigos
L_SINLANG   = 27                ; no está EDFC/LANG.BIN (o no es de esta versión del OS, o no cuadra su suma)
; reproductor NSF (nsf.s)
L_NSFFDS    = 28                ; (ya no se usa: los NSF del FDS van al 109.RBF desde la 1.3.0)
L_NSFPLAY   = 29                ; no está EDFC/NSFPLAY.BIN


; overlays bajo demanda (overlay.s): código que corre en el banco 8 de la PRG-RAM ($7000-$7FFF) y se lee del OS.BIN de la
; tarjeta (cola de 24 KiB: seis ranuras de 4 KiB, offset de archivo id x 4096) justo antes de usarlo.
OVL_RUN   = $7000
OVL_TAB   = OVL_RUN + $10       ; tabla de saltos (jmp, 3 bytes cada entrada)
OVL_FDS   = 0                   ; fds_ovl.s: tabla = fds_cargar, fds_pendiente, fds_bios
OVL_OPC   = 1                   ; opciones.s: tabla = opc_pantalla
OVL_EEP   = 2                   ; ss.s y eeprom.s: tabla = ss_preparar (save states, al lanzar: gg.s y fds_ovl.s lo encadenan), eep_cargar, eep_volcar, eep_aviso
OVL_GG    = 3                   ; gg.s: tabla = gg_aplicar (trucos Game Genie al lanzar un .nes), gg_pantalla (Start), gg_aviso (A)
OVL_SS    = 4                   ; ss_prog.s: sin tabla de saltos; el residente (ss_res.s) lo llama durante el juego
OVL_SS2   = 5                   ; ss_res.s: tabla = instalar (el residente de los save states; ss.s lo encadena)
; Las de EDFC/OSX.BIN (1.3.0.59) llevan el bit 7: ranura $80 + n = posición n en ese archivo (overlay.s).
OVL_MJ    = $80                 ; mj_ovl.s (multijuego): tabla = mjo_inicial, mjo_recargar, mjo_validar
OVL_CB    = $81                 ; cb_ovl.s (COOLBOY y registro del 111.RBF): tabla = cb_parche, mjl_anotar
OVL_JP    = $82                 ; jp_ovl.s (122.RBF, Jim Power): tabla = su única entrada (sin saltos)
OVL_EX    = $83                 ; extra_ovl.s y unif.s: tabla = ult_guardar, ult_cargar, unif_ovl, eep_tam_partida
OVL_FUENTE = $7C00              ; en la ranura 2 (EEPROM), tras su código: los 128 glifos de $80-$FF de la fuente (1024 bytes)
; códigos de ovl_cargar (el mensaje L_SD los enseña como «SD read error: xx», en fat_error)
OVL_E_NOHAY = $F1               ; no está EDFC/OS.BIN, no mide 48 KiB o no está contiguo en la tarjeta
OVL_E_OTRA  = $F2               ; la ranura no tiene cabecera N8OV, su id o el id de compilación del OS
OVL_E_SD    = $F3               ; error de lectura de la tarjeta

; Cabecera de cada ranura: "N8OV", id, id de compilación (4 bytes; sellar_os.py los rellena) y relleno hasta $7010.
.macro ovl_cabecera id
        .byte   "N8OV", id, 0, 0, 0, 0
        .res    7
.endmacro

; Save states (fase 2): las combinaciones que se pueden elegir en Opciones (opciones.s) para guardar, cargar y abrir el menú
; dentro del juego (ss.s las escribe en el motor al lanzar: $43F9-$43FB). Cada una, el byte del mando (A B Select Start Arriba
; Abajo Izquierda Derecha, bit 7-0). Sin Select sola ni Select+A (kit Lava) ni Select+Start (resets de los juegos).
; N8OP +19, +20, +21 = índices de guardar, cargar y menú (0-9, distintos salvo el 9); +22 = su suma + $A5. Si no cuadra, de
; fábrica. El 9 es «Desactivada» (issue #32): solo para guardar y cargar (el menú siempre tiene tecla); $FF no se puede
; pulsar (arriba y abajo a la vez), así que el motor no la reconoce nunca.
SS_COMBOS   = 10
SS_C_NINGUNA = 9
SS_C_GUARDAR = 0                ; de fábrica: Abajo+Start
SS_C_CARGAR  = 1                ;             Arriba+Start
SS_C_MENU    = 5                ;             Arriba+Select
OPC_SS_MSJ = $6120 + 25          ; N8OP +25: 1 = sin los mensajes de «Guardado» y «Cargado» en el juego; +26 su suma + $A5
OPC_SS_TECLAS = $6120 + 19      ; N8OP +19..+22
.macro ss_combos_tabla
        .byte   $14, $18, $12, $11      ; Abajo, Arriba, Izquierda, Derecha + Start
        .byte   $24, $28, $22, $21      ; Abajo, Arriba, Izquierda, Derecha + Select
        .byte   $60                     ; Select + B
        .byte   $FF                     ; desactivada
.endmacro

; La ruta de carpetas del menú (principal.s; el último juego de eeprom.s la guarda entera)
PROF    = 8                     ; carpetas de profundidad
NOM     = 20                    ; caracteres del nombre de cada carpeta de la ruta
RUTA_TAM = 1 + 4 * PROF + PROF + PROF + NOM * PROF      ; ruta_n, ruta_clus, ruta_pag, ruta_fila y ruta_nom, seguidos
