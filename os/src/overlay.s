; overlay.s — overlays bajo demanda: el código que no cabe en la ROM del OS se lee del OS.BIN de la tarjeta al banco 8 de
; la PRG-RAM ($7000-$7FFF) justo antes de usarlo. GPL-3.0-or-later, código propio.
;
; OS.BIN mide 56 KiB = [24 KiB de overlays][32 KiB de imagen] (n8os.cfg). La BIOS lo alinea para que acabe en 0x1FFFF: la
; imagen cae en $8000-$FFFF y la cola de overlays en los bancos 9-11 de la PRG-RAM, que solo la usa el orden alfabético
; (orden.s) y se rehace en cada carpeta: no se usa como memoria de código. Cada overlay es una ranura de 4 KiB de la cola,
; enlazada para correr en $7000, y se lee de la tarjeta en cada llamada (sin caché: unos 50 ms, y una copia dañada de la
; PRG-RAM no se usa nunca). Ranura n = sectores n x 8 .. n x 8 + 7 del archivo.
;
;   $7000  "N8OV", id de la ranura, id de compilación (4 bytes), relleno       (ovl_cabecera, os.inc)
;   $7010  tabla de saltos (jmp) con las entradas del overlay
;
; El id de compilación es el CRC32 de todo el OS.BIN con esos campos a cero (herramientas/sellar_os.py lo escribe, tras
; ld65, aquí —id_compilacion— y en la cabecera de cada ranura): un OS.BIN de la tarjeta de otra compilación (el de la
; tarjeta es el que se lee, aunque el que corre ya fuera otro) se rechaza en vez de ejecutar código que no cuadra.
;
; ovl_localizar (una vez por arranque, tras fat_montar) busca EDFC/OS.BIN, exige 57344 bytes y contiguo y guarda su
; primer sector. No es fatal si falla: solo se marca no válido y ovl_cargar da error. Desde la 1.3.0.59 busca también
; EDFC/OSX.BIN (16 KiB, contiguo): las ranuras $80 (multijuego), $81 (COOLBOY y registro), $82 (Jim Power) y $83 (último juego, UNIF), que no caben en OS.BIN (crecer a
; 64 KiB pisaría el banco 8 al encender: las opciones). Si falta, esas ranuras fallan con $F2 al cargarlas (su sector
; queda a 0 y no tiene la cabecera); con un OSX.BIN de otra compilación, igual (el id de la cabecera no cuadra).
; ovl_cargar (A = id) pone el banco 8 y lee la ranura. Acarreo = 0 si queda cargada. Si no, acarreo = 1, A = L_SD y en
; fat_error (y pt_err) el código OVL_E_*: $F1 OS.BIN no encontrado, de otro tamaño o fragmentado; $F2 de otra
; compilación (o ranura sin cabecera); $F3 error de la tarjeta. El mensaje de L_SD lo enseña como «SD read error: xx».
; No toca `sector` ni el estado de arch_*/dir_*; sí cambia sd_lba y sd_ptr (que los llamadores fijan antes de leer).
;
; Regla del banco 8: el código de un overlay corre con el banco 8 en la ventana $6000 y no lo cambia; si llama a una
; rutina residente que cambia el reg 129 (partida.s, orden.s), esta debe dejarlo otra vez en el 8 al volver.
;
; Los trampolines (fds_carga, fds_pend, fds_bios, eep_cargar, eep_volcar, eep_aviso, guardar_ultimo y cargar_ultimo) tienen el nombre de lo que llaman:
; cargan el overlay y saltan a su entrada; si la carga falla, vuelven con el acarreo a 1 y A = L_SD, que es lo que ya
; hacen esas funciones al fallar la tarjeta (menos fds_pend, que da M_NOGUARDADA; eep_aviso ignora el fallo: es solo un
; aviso, y eep_cargar lo vuelve a dar). El de las opciones está en principal.s (`opciones`).

        .setcpu "6502"
        .include "os.inc"

        .export ovl_localizar, ovl_cargar, id_compilacion, ovl_ok
        .export mj_inicial, mj_recargar, mj_validar, mj_cb, mj_log, guardar_ultimo, cargar_ultimo, unif_leer, tam_partida
        .export fds_carga, fds_pend, fds_bios, eep_cargar, eep_volcar, eep_aviso, fuente_alta, gg_aplicar, gg_pantalla, gg_aviso
        .export ovl_entrada0
        .import opc_bits
        .import abrir_edfc, dir_buscar, arch_abrir, arch_contiguo, arch_lba, arch_tam, fat_error, pt_err
        .import sd_leer_sector, banco_marca
        .importzp sd_lba, sd_ptr, nombre

MARCA_FDS = $6180               ; la marca del disco FDS en el banco 8 (fds_ovl.s): "N8FD"
GG_REG    = $6280               ; el registro "N8GG" de gg.s en el banco 8

        .segment "BSS"
ovl_ok:     .res 1              ; 1 = OS.BIN localizado y válido
ovl_lba:    .res 8              ; su primer sector y el de EDFC/OSX.BIN (seguidos: ovl_cargar los toma con X = 0 o 4)
ovl_id:     .res 1              ; la ranura que se carga
ovl_n:      .res 1              ; sectores que faltan

        .segment "CODE"

ovl_localizar:
        lda     #0
        sta     ovl_ok
        ldx     #<n_osxbin              ; EDFC/OSX.BIN (ranuras $80-$83): si falta, esas ranuras dan $F2 (cabecera)
        ldy     #$40                    ; 16 KiB
        jsr     ovl_busca
        bcs     :+
        ldx     #4
        jsr     ovl_apunta
:       ldx     #<n_osbin
        ldy     #$E0                    ; 56 KiB
        jsr     ovl_busca
        bcs     ovl_fin
        ldx     #0
        inc     ovl_ok
ovl_apunta:                             ; su primer sector a ovl_lba + X
        ldy     #0
@c:     lda     arch_lba,y
        sta     ovl_lba,x
        inx
        iny
        cpy     #4
        bne     @c
ovl_fin:
        rts
; X = byte bajo del nombre (n_osbin o n_osxbin, misma página), Y = tamaño / 256: acarreo = 0 si está, mide eso y es contiguo.
ovl_busca:
        stx     ovl_id                  ; (abrir_edfc usa `nombre`)
        sty     ovl_n
        jsr     abrir_edfc
        bcs     ovl_fin
        lda     ovl_id
        sta     nombre
        lda     #>n_osbin
        sta     nombre+1
        jsr     dir_buscar
        bcs     ovl_fin
        jsr     arch_abrir
        lda     arch_tam
        ora     arch_tam+2
        ora     arch_tam+3
        bne     :+
        lda     arch_tam+1
        cmp     ovl_n
        bne     :+
        jmp     arch_contiguo           ; (deja el archivo al principio)
:       sec
        rts

; La cabecera iNES de una ROM UNIF (unif.s, en la ranura $83), desde leer_cabecera.
unif_leer:
        lda     #OVL_EX
        jsr     ovl_cargar
        bcc     :+
        rts
:       jmp     OVL_TAB + 3 * 2
; El tamaño de la partida nueva (eeprom.s, en OS.BIN: sin EDFC/OSX.BIN los juegos normales se lanzan igual), desde lanzar.
tam_partida:
        lda     #OVL_EEP
        jsr     ovl_cargar
        bcc     :+
        rts
:       jmp     OVL_TAB + 3 * 5

ovl_cargar:
        sta     ovl_id
        lda     #OVL_E_NOHAY
        ldx     ovl_ok
        beq     ovl_err
        jsr     banco_marca
        ldx     #0
        lda     ovl_id
        bpl     :+
        ldx     #4                      ; las ranuras $80-$83: de EDFC/OSX.BIN (el bit 7 se pierde al multiplicar)
:       asl
        asl
        asl                             ; 8 sectores por ranura
        clc
        adc     ovl_lba,x
        sta     sd_lba
        lda     ovl_lba+1,x
        adc     #0
        sta     sd_lba+1
        lda     ovl_lba+2,x
        adc     #0
        sta     sd_lba+2
        lda     ovl_lba+3,x
        adc     #0
        sta     sd_lba+3
        lda     #<OVL_RUN
        sta     sd_ptr
        lda     #>OVL_RUN
        sta     sd_ptr+1
        lda     #8
        sta     ovl_n
@s:     jsr     sd_leer_sector          ; (no cambia sd_lba ni sd_ptr)
        bcs     @sd
        inc     sd_ptr+1
        inc     sd_ptr+1
        inc     sd_lba
        bne     :+
        inc     sd_lba+1
        bne     :+
        inc     sd_lba+2
        bne     :+
        inc     sd_lba+3
:       dec     ovl_n
        bne     @s
        ldx     #3
@f:     lda     OVL_RUN,x
        cmp     firma_ovl,x
        bne     @otra
        dex
        bpl     @f
        lda     OVL_RUN+4
        cmp     ovl_id
        bne     @otra
        ldx     #3
@i:     lda     OVL_RUN+5,x
        cmp     id_compilacion,x
        bne     @otra
        dex
        bpl     @i
        clc
        rts
@sd:    lda     #OVL_E_SD
        bne     ovl_err
@otra:  lda     #OVL_E_OTRA
ovl_err:
        sta     fat_error
        sta     pt_err
        lda     #L_SD
        sec
ovl_rts:
        rts

.macro llamar id, entrada
        lda     #id
        jsr     ovl_cargar
        bcs     ovl_rts
        jmp     OVL_TAB + 3 * entrada
.endmacro

; ---- los trampolines
fds_carga:
        lda     #OVL_FDS
; A = ranura: la lee y salta a su entrada 0. Un overlay encadena así otro al acabar (gg.s -> ss.s al lanzar un juego): el
; segundo vuelve a quien llamó al primero.
ovl_entrada0:
        jsr     ovl_cargar
        bcs     ovl_rts
        jmp     OVL_TAB
fds_bios:                               ; la BIOS del usuario a la SRAM PRG y su CRC32
        llamar  OVL_FDS, 2
eep_cargar:
        llamar  OVL_EEP, 1
eep_volcar:
        llamar  OVL_EEP, 2
eep_aviso:
        llamar  OVL_EEP, 3
; La mitad alta de la fuente (al arrancar). Si el overlay no se puede leer, el OS sigue sin ella y sin mensaje.
fuente_alta:
        lda     #OVL_EEP
        jsr     ovl_cargar
        bcs     @no
        jmp     OVL_TAB + 3 * 4
@no:    lda     #0
        sta     fat_error
        sta     pt_err
        rts

; Los trucos Game Genie (gg.s) al lanzar un .nes. Invalida el registro N8GG de la vez anterior (si el overlay no se puede
; cargar, el registro no puede parecer de este lanzamiento). Un fallo se ignora: el juego se lanza igual.
; El overlay se carga siempre: aplica los parches de compatibilidad (gg.s: compat) y, con los trucos en «Sí» (opc_bits bit 7),
; los trucos.
gg_aplicar:
        jsr     banco_marca
        lda     #0
        sta     GG_REG
        llamar  OVL_GG, 0
; La pantalla de trucos del juego (Start) y el aviso de los trucos activados (A) de principal.s: gg.s. Un fallo (acarreo = 1) se
; ignora: el juego se lanza igual.
gg_pantalla:
        llamar  OVL_GG, 1
gg_aviso:
        llamar  OVL_GG, 2
; El último juego (extra_ovl.s): al lanzar y al encender. Si el overlay no se puede cargar no se guarda / no se recupera.
; (ovl_rts queda lejos para un bcs: la vuelta con el fallo es el rts de abajo)
guardar_ultimo:
        lda     #OVL_EX
        jsr     ovl_cargar
        bcs     ult_rts
        jmp     OVL_TAB + 3 * 0
cargar_ultimo:
        lda     #OVL_EX
        jsr     ovl_cargar
        bcs     ult_rts
        jmp     OVL_TAB + 3 * 1

.macro llamar2 id, entrada               ; como `llamar`, con la vuelta de aquí
        lda     #id
        jsr     ovl_cargar
        bcs     ult_rts
        jmp     OVL_TAB + 3 * entrada
.endmacro
; Multijuego (mj_ovl.s, en su ranura desde la 1.3.0.38; antes, en la de las opciones): la carga inicial desde lanzar y la
; recarga de un trozo al volver.
mj_inicial:
        llamar2 OVL_MJ, 0
; principal: el registro del 111.RBF a EDFC/MJLOG.TXT (cb_ovl.s, ranura de las opciones) y luego mj_recargar.
mj_log: lda     #OVL_CB
        jsr     ovl_cargar
        bcs     mj_recargar
        jsr     OVL_TAB + 3
mj_recargar:
        llamar2 OVL_MJ, 1
mj_validar:                             ; desde leer_cabecera, con una ROM grande
        llamar2 OVL_CB, 2
ult_rts:
        rts

; El disco FDS pendiente de guardar: sin marca (casi siempre) no se lee el overlay.
fds_pend:
        jsr     banco_marca
        ldx     #3
@m:      lda    MARCA_FDS,x
        cmp     firma_fds,x
        bne     @nada
        dex
        bpl     @m
        lda     #OVL_FDS
        jsr     ovl_cargar
        bcc     :+
        lda     #M_NOGUARDADA           ; (acarreo = 1; pt_err = el código)
        rts
:       jmp     OVL_TAB + 3
@nada:  lda     #0
        clc
        rts

        .segment "RODATA"
n_osbin:    .byte "OS      BIN"
n_osxbin:   .byte "OSX     BIN"
        .assert >n_osbin = >n_osxbin, error, "n_osbin y n_osxbin en la misma página (ovl_busca)"
firma_ovl:  .byte "N8OV"
firma_fds:  .byte "N8FD"
id_compilacion:
        .byte   0, 0, 0, 0              ; el CRC32 de todo el OS.BIN (herramientas/sellar_os.py)

; Desde mj_trozo (en la ranura del multijuego), con el trozo 0 ya copiado: cb_parche (cb_ovl.s, en la ranura de las
; opciones) y otra vez la del multijuego, para volver a donde estaba.
mj_cb:  lda     #OVL_CB
        jsr     ovl_cargar
        bcs     :+
        jsr     OVL_TAB
:       lda     #OVL_MJ
        jmp     ovl_cargar
