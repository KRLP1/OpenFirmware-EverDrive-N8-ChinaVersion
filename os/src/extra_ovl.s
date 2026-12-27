; extra_ovl.s — lo que no cabe en la ranura de la EEPROM: el último juego, la cabecera de las ROMs UNIF (unif.s) y el tamaño de la
; partida nueva. GPL-3.0-or-later, código propio.
;
; Ranura $83 de EDFC/OSX.BIN (segmento EXOVL). Hasta la 1.3.0.74 iba en la 2, con eeprom.s, que desde la beta 6 lleva también el
; lanzamiento con save states (ss.s) y la mitad alta de la fuente.

        .setcpu "6502"
        .include "os.inc"

        .import unif_ovl
        .importzp l_n20, l_mapper
        .import l_cfg, sector, pt_eep_tam, pt_sect_nueva
        .import ruta_n, abrir_actual, dir_siguiente
        .importzp ptr, dir_ent, cur_k, cur_k_ok, sel_k, tmp

        .segment "EXOVL"
        ovl_cabecera OVL_EX
        jmp     ult_guardar             ; $7010
        jmp     ult_cargar              ; $7013
        jmp     unif_ovl                ; $7016 (unif.s)
        jmp     eep_tam_partida         ; $7019

; ------------------------------------------------------------------------------------------------ último juego
; En el banco 8 (PRG-RAM con pila, detrás de la marca de partida): "N8UL", la ruta (RUTA_TAM bytes), la k del juego en su
; carpeta (2) y la suma ($5A + todo). El overlay ya corre con el banco 8 en la ventana.
ULT = $6040
ult_guardar:
        ldx     #3
@f:     lda     firma_ult,x
        sta     ULT,x
        dex
        bpl     @f
        lda     #$5A
        sta     tmp
        ldx     #0
@r:     lda     ruta_n,x
        sta     ULT+4,x
        clc
        adc     tmp
        sta     tmp
        inx
        cpx     #RUTA_TAM
        bne     @r
        lda     sel_k                   ; el juego: su k en la carpeta
        sta     ULT+4+RUTA_TAM
        clc
        adc     tmp
        sta     tmp
        lda     sel_k+1
        sta     ULT+5+RUTA_TAM
        clc
        adc     tmp
        sta     ULT+6+RUTA_TAM
        rts

ult_cargar:
        ldx     #3
@f:     lda     ULT,x
        cmp     firma_ult,x
        bne     @no
        dex
        bpl     @f
        lda     #$5A
        ldx     #0
@s:     clc
        adc     ULT+4,x
        inx
        cpx     #RUTA_TAM + 2
        bne     @s
        cmp     ULT+6+RUTA_TAM
        bne     @no
        lda     ULT+4                   ; profundidad
        cmp     #PROF + 1
        bcs     @no
        ldx     #0
@c:     lda     ULT+4,x
        sta     ruta_n,x
        inx
        cpx     #RUTA_TAM
        bne     @c
        lda     ULT+4+RUTA_TAM
        sta     cur_k
        lda     ULT+5+RUTA_TAM
        sta     cur_k+1
        lda     #1
        sta     cur_k_ok
        lda     ruta_n                  ; la carpeta tiene que seguir siendo una carpeta: su primera entrada es «.»
        beq     @si
        jsr     abrir_actual
        jsr     dir_siguiente
        bcs     @raiz
        ldy     #10
@p:     lda     (dir_ent),y
        cmp     n_punto,y
        bne     @raiz
        dey
        bpl     @p
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        beq     @raiz
@si:    rts
@raiz:  lda     #0
        sta     ruta_n
        sta     cur_k_ok
@no:    rts

firma_ult:  .byte "N8UL"
n_punto:    .byte ".          "

; ------------------------------------------------------------------------------------------------ tam_partida
; (desde lanzar.s, por el trampolín tam_partida de overlay.s; aquí desde la 1.3.0.41 para hacer sitio en la ROM)
; EEPROM serie del Bandai (eeprom.s): 159 = 24C01 (128 bytes), 16 con pila = 24C02 (256), 157 (Datach) = 24C02 de la
; base (256) y, con pila, la 24C01 del cartucho detrás (384). La partida es un sector. Sin EEPROM, pt_eep_tam = 0.
eep_tam_partida:
        lda     #0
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
        sta     pt_sect_nueva
        clc
        rts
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
@d:     cpx     #0
        beq     @fin
        asl
        dex
        jmp     @d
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
