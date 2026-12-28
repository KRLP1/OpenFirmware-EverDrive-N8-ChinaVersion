; extra_ovl.s — lo que no cabe en la ranura de la EEPROM: el último juego y la cabecera de las ROMs UNIF (unif.s).
; GPL-3.0-or-later, código propio.
;
; Ranura $83 de EDFC/OSX.BIN (segmento EXOVL). Hasta la 1.3.0.74 iba en la 2, con eeprom.s, que desde la beta 6 lleva también el
; lanzamiento con save states (ss.s) y la mitad alta de la fuente.

        .setcpu "6502"
        .include "os.inc"

        .import unif_ovl
        .import ruta_n, abrir_actual, dir_siguiente
        .importzp ptr, dir_ent, cur_k, cur_k_ok, sel_k, tmp

        .segment "EXOVL"
        ovl_cabecera OVL_EX
        jmp     ult_guardar             ; $7010
        jmp     ult_cargar              ; $7013
        jmp     unif_ovl                ; $7016 (unif.s)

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
