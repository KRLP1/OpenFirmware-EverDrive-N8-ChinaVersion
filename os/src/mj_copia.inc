; mj_copia.inc — copiar un trozo de la ROM a la SRAM. Lo incluyen mj_ovl.s y cb_ovl.s (dos ranuras de overlay que no están
; cargadas a la vez): cada una lleva su copia. GPL-3.0-or-later, código propio.

; Todo a cero salvo los bytes del sector que se saltan hasta los datos: los 16 de la cabecera de un .nes (mj_upd; UNIF:
; donde empieza el bloque PRG0, o CHR0 en u_copiar). Suma a mj_salto los sectores de antes de los datos (mj_ups: con un
; .nes, 0).
mj_nada:
        lda     #0
        sta     prg_rest
        sta     prg_rest+1
        sta     prg_rest+2
        sta     chr_rest
        sta     chr_rest+1
        sta     chr_rest+2
        lda     mj_upd
        sta     saltar
        lda     mj_upd+1
        sta     saltar+1
        clc
        lda     mj_salto
        adc     mj_ups
        sta     mj_salto
        lda     mj_salto+1
        adc     mj_ups+1
        sta     mj_salto+1
        rts

; tz (los trozos de `bloque`, lanzar.s) para que uno empiece en el byte A + 256 X del bloque (0-511): los datos que se
; copian empiezan ahí, y los cambios de banco caen también ahí. Con 16 (un .nes), 16, 256 y 240.
mj_tz:  cpx     #0
        bne     @alto
        tay
        beq     @cero
        sta     tz                      ; 1-255: A, 256, 256 - A
        lda     #0
        sta     tz+1
        sec
        sbc     tz
        sta     tz+2
        rts
@cero:  lda     #128                    ; 0: 128, 128, 256
        sta     tz
        sta     tz+1
        lda     #0
        sta     tz+2
        rts
@alto:  tay
        beq     @c256
        sta     tz+1                    ; 257-511: 256, A, 256 - A
        lda     #0
        sta     tz
        sec
        sbc     tz+1
        sta     tz+2
        rts
@c256:  lda     #0                      ; 256: 256, 128, 128
        sta     tz
        lda     #128
        sta     tz+1
        sta     tz+2
        rts

; Busca el sector mj_salto del archivo y copia desde ahí con `bloque` hasta que no falte nada (saltar, prg_rest y
; chr_rest a cero). Acarreo = 1 si falla.
mj_copiar:
        lda     saltar                  ; los trozos de `bloque` según dónde empiezan los datos (al acabar, otra vez los de
        ldx     saltar+1                ; un .nes: mj_fin)
        jsr     mj_tz
        jsr     mj_copia
mj_fin: php
        pha
        lda     #16
        sta     tz
        lda     #0
        sta     tz+1
        lda     #240
        sta     tz+2
        pla
        plp
        rts
mj_copia:
        ldx     #3
@c:     lda     mj_ini,x
        sta     arch_ini,x
        dex
        bpl     @c
        jsr     tramo_ini
@tramo: jsr     tramo_sig
        bcc     :+
        jmp     @mal
:       lda     tr_n                    ; sectores del tramo = clústeres x sectores por clúster
        sta     mj_n
        lda     tr_n+1
        sta     mj_n+1
        lda     #0
        sta     mj_n+2
        ldx     fat_desp
        beq     @lba
@x:     asl     mj_n
        rol     mj_n+1
        rol     mj_n+2
        dex
        bne     @x
@lba:   lda     mj_n+2                  ; más de 65535 sectores: el primero que se copia está aquí seguro
        bne     @aqui
        lda     mj_salto                ; ¿el primer sector que se copia está en este tramo?
        cmp     mj_n
        lda     mj_salto+1
        sbc     mj_n+1
        bcc     @aqui
        sta     mj_salto+1              ; no: saltar el tramo entero
        lda     mj_salto
        sbc     mj_n
        sta     mj_salto
        lda     tr_fin
        beq     @tramo
        jmp     @mal
@aqui:  clc                             ; sí: empezar en tr_lba + mj_salto
        lda     tr_lba
        adc     mj_salto
        sta     sd_lba
        lda     tr_lba+1
        adc     mj_salto+1
        sta     sd_lba+1
        lda     tr_lba+2
        adc     #0
        sta     sd_lba+2
        lda     tr_lba+3
        adc     #0
        sta     sd_lba+3
        sec                             ; bloques = sectores del tramo desde ahí (como mucho 65535: con eso basta)
        lda     mj_n
        sbc     mj_salto
        sta     lz_bloques
        lda     mj_n+1
        sbc     mj_salto+1
        sta     lz_bloques+1
        lda     mj_n+2
        sbc     #0
        beq     :+
        lda     #$FF
        sta     lz_bloques
        sta     lz_bloques+1
:       lda     #0
        sta     mj_salto
        sta     mj_salto+1
        jsr     sd_multi_ini
        bcs     @mal
        lda     #2                      ; ráfaga y tarjeta seleccionada; el dato SPI en $4401
        sta     REG_SEL
        lda     sd_base
        ora     #%00000100
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
@bloque:
        jsr     bloque
        bcs     @parar
        lda     saltar
        ora     saltar+1
        ora     prg_rest
        ora     prg_rest+1
        ora     prg_rest+2
        ora     chr_rest
        ora     chr_rest+1
        ora     chr_rest+2
        beq     @todo
        lda     lz_bloques
        bne     :+
        dec     lz_bloques+1
:       dec     lz_bloques
        lda     lz_bloques
        ora     lz_bloques+1
        bne     @bloque
        jsr     sd_parar
        lda     tr_fin
        bne     @mal
        jmp     @tramo
@todo:  jsr     sd_parar
        clc
        rts
@parar: jsr     sd_parar
@mal:   sec
        rts

