; eeprom.s — partidas de las EEPROM serie del Bandai (mappers 16, 157 y 159). GPL-3.0-or-later, código propio.
;
; La EEPROM del juego vive en la FPGA (hdl/rtl/eeprom_24c0x.v, en el 100.RBF), no en la PRG-RAM con pila. En el
; modo OS el mapper está en reset y su memoria se ve en una ventana (hdl/rtl/mapper_bandaifcg.v):
;   $5400-$54FF  EEPROM principal (24C02 de 256 bytes; la 24C01 del 159 usa $5400-$547F)
;   $5500-$557F  24C01 del cartucho del Datach (Battle Rush)
;   $5580-$55FF  se lee $A5 (con otro RBF, o recién encendida la consola, ahí hay bus abierto: $55)
; El RBF sigue cargado tras un RESET, así que la memoria sobrevive al RESET pero no al apagado.
;
; La partida pasa por el banco 8 de la PRG-RAM ($6E00-$6FFF, un sector): partida.s lee ahí el .srm al lanzar
; (pt_eep) y lo escribe desde ahí al guardar. Formato del .srm: los bytes de la EEPROM tal cual, 256 (16 y 157),
; 128 (159) o 384 (157 con la 24C01 del cartucho: 256 de la base y después 128 del cartucho), como los .sav de los
; emuladores (Mesen2 los llama .eeprom256 y .eeprom128; el de 384, en dos archivos).
;
; La ranura 2 lleva además, en sus últimos 1024 bytes (OVL_FUENTE = $7C00, segmento FUENTEOVL), los glifos de $80-$FF de la
; fuente (los de $20-$7F van en la ROM): principal.s carga la ranura tras montar la tarjeta y
; tras cargar el idioma, y fuente_alta los sube a la PPU, o, con el polaco y el ruso, los de su fuente de LANG.BIN.
;
; Es el overlay 2 (segmento EEPOVL: overlay.s lo lee de la tarjeta al banco 8, $7000, justo antes de cada llamada; ahí
; eep_cargar, eep_volcar y eep_aviso de overlay.s son los trampolines): se llama con el banco 8 en la ventana. Entradas
; desde $7013: eep_cargar, eep_volcar, eep_aviso (la primera, $7010, es ss_preparar de ss.s: va en esta misma ranura).
;   eep_cargar  (con el RBF del juego ya en el FPGA, antes de saltar) $6E00 -> ventana, y la relee. Acarreo = 1
;               (A = L_EEPROM) si no coincide o no está la firma $A5: no se lanza.
;   eep_volcar  (al guardar, con la marca de partida pendiente de EEPROM) ventana -> $6E00. Acarreo = 1 (A = 0) si no está
;               la firma: la FPGA se recargó (apagado) y la partida de esta sesión se perdió.
;   eep_aviso   (al lanzar) «Pulsa RESET antes de apagar» (la ayuda del mensaje 26, en el idioma activo) en la fila de mensajes, 1,5 s con la pantalla encendida.
;   ult_guardar (al lanzar; guardar_ultimo de overlay.s) la ruta y el cursor del juego que se lanza, en el banco 8 ($6040).
;   ult_cargar  (al encender; cargar_ultimo) si el banco 8 tiene un último juego válido y su carpeta sigue ahí, lo pone en
;               la ruta y el cursor. Las dos estaban en principal.s hasta el 2026-12-12 (se movieron para hacer sitio en la ROM).

        .setcpu "6502"
        .include "os.inc"
        .include "textos_ids.inc"

        .import ppu_dir, cadena, espacio, sin_scroll, txt_ptr
        .importzp tmp2
        .importzp ptr
        .import ss_preparar
        .import l_cfg, pt_eep_tam, pt_sect_nueva, tz
        .importzp l_mapper, l_n20
        .import lang_sector, arch_avanzar, arch_leer, sector, cp_tabla, idioma_cargado, sf_tiles, reg_chr, fat_error, pt_err

EEP     = $5400
EEP_X   = $5500
EEP_ID  = $5580
FIRMA   = $A5
CP_N    = 27                    ; entradas de la tabla de nombres de la fuente normal (fuente.py)
BUF_E   = $6E00
FILA_MSJ = $2000 + 26 * 32 + 1    ; la fila de información del menú (principal.s)

        .segment "EEPOVL"
        ovl_cabecera OVL_EEP
        jmp     ss_preparar             ; $7010 (ss.s: la entrada 0, la que encadena ovl_entrada0)
        jmp     eep_cargar              ; $7013
        jmp     eep_volcar              ; $7016
        jmp     eep_aviso               ; $7019
        jmp     fuente_alta             ; $701C
        jmp     eep_tam_partida         ; $701F (lanzar.s: el tamaño de la partida nueva)

; ------------------------------------------------------------------------------------------------ tam_partida
; (desde lanzar.s, por el trampolín tam_partida de overlay.s). Va en OS.BIN y no en OSX.BIN: lo necesita cualquier .nes.
; Además repone los trozos de `bloque` (tz, lanzar.s): un RESET a mitad de copiar una ROM UNIF los dejaba cambiados en la
; imagen del OS y todos los juegos siguientes se copiaban mal (error 09).
; EEPROM serie del Bandai (eeprom.s): 159 = 24C01 (128 bytes), 16 con pila = 24C02 (256), 157 (Datach) = 24C02 de la
; base (256) y, con pila, la 24C01 del cartucho detrás (384). La partida es un sector. Sin EEPROM, pt_eep_tam = 0.
eep_tam_partida:
        lda     #16
        sta     tz
        lda     #240
        sta     tz+2
        lda     #0
        sta     tz+1
        sta     pt_eep_tam
        sta     pt_eep_tam+1
        lda     l_n20                   ; los mappers 256 en adelante (NES 2.0) no son los de 8 bits con el mismo nombre
        and     #$0F
        bne     @tam
        lda     l_mapper
        cmp     #159
        bne     @n16
        lda     #$80
        sta     pt_eep_tam
        bne     @eep
@n16:   cmp     #16
        bne     @n157
        lda     l_cfg
        and     #$02
        beq     @tam
@e256:  inc     pt_eep_tam+1
@eep:   lda     #1
        bne     @fin
@n157:  cmp     #157
        bne     @tam
        lda     l_cfg
        and     #$02
        beq     @e256
        lda     #$80
        sta     pt_eep_tam
        bne     @e256
@tam:   lda     #16
        sta     pt_sect_nueva
        lda     sector+7
        and     #$0C
        cmp     #$08
        bne     @ines
        lda     sector+10
        lsr
        lsr
        lsr
        lsr
        beq     @ines
        sec
        sbc     #7                      ; 64 << 7 = 8 KiB
        bcc     @ya
        cmp     #3
        bcc     :+
        lda     #3                      ; 64 KiB como mucho
:       tax
        lda     #16
@d:     dex
        bmi     @fin
        asl
        bne     @d                      ; (nunca es 0: 128 como mucho)
@ines:  lda     l_n20
        and     #$0F
        bne     @ya
        lda     l_mapper
        cmp     #5
        bne     @ya
        lda     #64
@fin:   sta     pt_sect_nueva
@ya:    clc
        rts

eep_cargar:
        ldx     #0
@c:     lda     BUF_E,x
        sta     EEP,x
        cmp     EEP,x
        bne     @mal
        lda     BUF_E+$80,x
        sta     EEP+$80,x
        cmp     EEP+$80,x
        bne     @mal
        lda     BUF_E+$100,x
        sta     EEP_X,x
        cmp     EEP_X,x
        bne     @mal
        inx
        bpl     @c
        lda     EEP_ID
        cmp     #FIRMA
        bne     @mal
        clc
        rts
@mal:   lda     #L_EEPROM
        sec
        rts

eep_volcar:
        lda     EEP_ID
        cmp     #FIRMA
        bne     @no
        lda     EEP_ID+$7F
        cmp     #FIRMA
        bne     @no
        ldx     #0
@c:     lda     EEP,x
        sta     BUF_E,x
        lda     EEP+$80,x
        sta     BUF_E+$80,x
        lda     EEP_X,x
        sta     BUF_E+$100,x
        inx
        bpl     @c
        clc
        rts
@no:    lda     #0                      ; (A = 0: no es un fallo de ovl_cargar, que da A = L_SD)
        sec
        rts

; La pantalla está apagada (lanzar_sel) y sin NMI: se espera el VBlank leyendo PPUSTATUS.
eep_aviso:
        lda     #>FILA_MSJ
        ldx     #<FILA_MSJ
        jsr     ppu_dir
        ldx     #T_A0 + 2 * M_EEPPERD   ; la ayuda del mensaje 26 en el idioma de la ranura (idioma.s)
        jsr     txt_ptr
        jsr     cadena
        sty     ptr                     ; (ya no hace falta ptr) letras que ocupa
        lda     #ANCHO
        sec
        sbc     ptr
        beq     @sin_rell
        tax
@b:     jsr     espacio
        dex
        bne     @b
@sin_rell:
        jsr     sin_scroll
        ldx     #90
@v:     bit     PPUSTATUS
        bpl     @v
        lda     #%00001010
        sta     PPUMASK
        dex
        bne     @v
        lda     #0
        sta     PPUMASK
        rts

; La mitad alta de la fuente, al arrancar: la normal (de esta ranura) y, si el idioma del menú lleva la suya, encima la de LANG.BIN
; (si no se puede leer, queda la normal). Pantalla apagada.
fuente_alta:
        ldx     #CP_N                   ; su tabla de nombres (aquí sin el relleno)
        stx     cp_tabla
@c:     lda     cp_normal - 1,x
        sta     cp_tabla + 2 - 1,x
        lda     cp_normal + CP_N - 1,x
        sta     cp_tabla + 2 + CP_MAX - 1,x
        lda     cp_normal + 2 * CP_N - 1,x
        sta     cp_tabla + 2 + 2 * CP_MAX - 1,x
        dex
        bne     @c
        stx     cp_tabla + 1            ; (X = 0: no es la rusa)
        lda     #<OVL_FUENTE
        sta     ptr
        lda     #>OVL_FUENTE
        sta     ptr+1
        ldx     #128
        lda     #$08
        jsr     fuente_tres
        lda     idioma_cargado
        cmp     #IDI_POLACO
        bcc     @r
        cmp     #IDIOMAS
        bcs     @r
        jsr     fuente_idi
        bcc     @r
        lda     #0                      ; (que no quede como un error de la tarjeta)
        sta     fat_error
        sta     pt_err
@r:     rts
cp_normal:
        .incbin "nombres.bin", 2, CP_N
        .incbin "nombres.bin", 2 + CP_MAX, CP_N
        .incbin "nombres.bin", 2 + 2 * CP_MAX, CP_N

        .include "fuente_idi.inc"

        .segment "FUENTEOVL"
        .incbin "fuente_alta.glf"       ; 128 glifos de 8 bytes: los códigos $80-$FF (fuente.py)

