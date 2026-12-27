; ---------------------------------------------------------------------------------------------------- 118: el OneBus (256)
; (parte de cb_ovl.s) Los multijuegos de las consolas VT02/VT03 (mapper_onebus_cache.v): la PRG y los gráficos salen de la
; misma ROM, con una caché de 32 huecos de 8 KiB para cada una. c5_pag + 0-31 = los 8 bits bajos de la página de cada
; hueco de la PRG, 32-63 de la CHR; + 64 (hasta 127) = 1 si el hueco está ocupado. Al lanzar no se carga nada: el primer
; vector que lee la CPU ya para. En cada parada se carga todo lo que falta ($5FE8-$5FEA, en vivo), por ventanas enteras:
; el tamaño del banco interior ($410B y $201A) es el del juego elegido, así que el programa y los gráficos entran de una
; vez. El fallo, en c5_bit (0 o 1).
REG_C_REF  = 147
REG_C_LADO = 148
REG_TROZO  = 144
OB_USO  = $5FE0
OB_HAY  = $5FE8
OB_PAG  = $5FE9
OB_INF  = $5FEA
OB_OCU  = c5_pag + 64
ob_inicial:
        lda     l_grande                ; 122 (Jim Power): su carga, en la ranura $82 (jp_ovl.s)
        cmp     #122
        bne     :+
        lda     #OVL_JP
        jmp     ovl_entrada0
:       ldx     #0
        txa
@o:     sta     c5_pag,x
        inx
        bpl     @o
        sta     c5_mano
        sta     c5_mano+1
        sta     c5_bit
        sta     mj_p176
        jsr     @cero                   ; (lado 0)
        lda     #1
        jsr     @cero
        lda     l_grande
        cmp     #119
        beq     jy_inicial
        cmp     #121
        bne     :+
        jmp     v121_inicial
:
        ldx     #32                     ; el reg 132 tapa lo que cabe en la SRAM (el 118 no lo usa)
        stx     l_prg16
        cmp     #113
        bne     :+
        jmp     s53_inicial
:       lda     #0                      ; 118: el 256, también si la cabecera dice 220
        sta     l_mapper
        lda     l_n20
        ora     #1
        sta     l_n20
        sta     mj_n20
        rts
@cero:  jsr     ob_sel
        lda     #0
        jsr     fk_ind
        ldy     #0
        tya
:       sta     REG_DAT
        iny
        bne     :-
        rts
; ---- 119: el 90 (J.Y. Company, mapper_jy_cache.v) de hasta 2 + 2 MiB, por el mismo camino que el 256. Cada página tiene su
; hueco fijo (sus 6 bits bajos) y la tabla guarda sus bits 7-6: ni reloj ni bits de uso. $5FEA dice cuántas se cargan
; juntas. c5_pag + 0-3 = dónde empieza la PRG en el archivo (como mj_upd y mj_ups) y + 4-7, la CHR. mj_p176 = 1.
jy_inicial:
        inc     mj_p176
        jsr     jy_sitio
        ldx     #3
@p:     lda     mj_upd,x
        sta     c5_pag+4,x
        lda     fk_prg,x
        sta     c5_pag,x
        dex
        bpl     @p
        lda     #32
        sta     l_prg16
        lda     #64                     ; reg 133: CHR-ROM
        sta     l_chr8
        lda     #0                      ; para la FPGA (y para mj_ovl.s), el 256
        sta     l_mapper
        sta     mj_mapper
        lda     #1
        sta     l_n20
        sta     mj_n20
        rts
; ---- 121: los de mapper_varios_cache.v, como el 119 (hueco fijo). La placa, en el submapper; en $5FEA, cuántas páginas se
; cargan juntas (2^n). mj_p176 = 2.
v121_inicial:
        jsr     v121_busca
        lda     l_n20                   ; el 215 con submapper (8237A)
        and     #$F0
        beq     :+
        lda     #$10
:       ora     v121_placa,x
        pha
        lda     l_chr8
        pha
        jsr     jy_inicial
        inc     mj_p176
        pla
        bne     :+
        sta     l_chr8                  ; CHR-RAM
:       pla
        sta     l_n20
        sta     mj_n20
        rts
v121_busca:                             ; X = la entrada de l_mapper y l_n20 (bits 3-0), o negativo si no está
        ldx     #V121_N - 1
@b:     lda     l_n20
        and     #$0F
        cmp     v121_alto,x
        bne     @s
        lda     l_mapper
        cmp     v121_map,x
        beq     @r
@s:     dex
        bpl     @b
@r:     txa
        rts
v121_map:   .byte 45, 0, 126, 215, 217, 46, 7, 71, 104, <289 ; (el 217 y el 7 o 71 grandes: Golden Card 6-in-1 y Pegasus 5-in-1)
V121_N  = * - v121_map
v121_alto:  .byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 1
v121_placa: .byte $21, $21, $31, $41, $41, $61, $71, $71, $71, $81
; ---- 113: el 53 (Supervision, los «Super 8-in-1»; mapper_sv53.v): 32 KiB de menú y juegos de 128 KiB. El menú va al
; lanzar al 0x20000 de la SRAM PRG y se queda; el juego elegido, entero, al 0x00000. En $5FE9, el juego que falta; en la
; entrada 0 de la tabla, el que hay. mj_p176 = $80. El submapper 1 no lo mira la FPGA (es para EmuDrive).
s53_inicial:
        lda     #$80
        sta     mj_p176
        lda     #0
        sta     l_mapper
        sta     mj_mapper
        sta     ob_lado
        sta     ob_inf
        lda     #$11
        sta     l_n20
        sta     mj_n20
        lda     #4                      ; el menú: 4 páginas de 8 KiB, al hueco 16
        sta     ob_n
        lda     #16
        sta     ob_h
        lda     #0
        tax
        jsr     ob_copia
        rol     c5_bit
        rts
s53_carga:
        lda     OB_PAG                  ; (antes de tocar la tabla: luego ya no falta)
        sta     ob_pl
        lda     #16
        sta     ob_n
        lda     #0
        sta     ob_h
        sta     ob_inf
        jsr     fk_ind                  ; la entrada 0
        lda     ob_pl
        ora     #$80
        sta     REG_DAT
        lda     mj_prg16                ; juegos: (prg16 - 2) / 8 (8 o 16; validado)
        lsr
        lsr
        lsr
        sec
        sbc     #1
        and     ob_pl
        asl
        asl
        asl
        asl
        adc     #4                      ; (acarreo = 0) tras el menú
        ldx     #0
        jmp     ob_copia
jy_carga:
        lda     ob_inf
        and     #$1F
        ldx     mj_p176
        dex
        beq     @jy
        tax                             ; 121: 2^n
        lda     #1
@pot:   dex
        bmi     @n
        asl
        bne     @pot
@jy:    cmp     #16                     ; 16 = un juego grande: su bloque entero (512 KiB de PRG, 256 KiB de CHR), para que no
        bne     @n                      ; pare jugando
        lda     #64
        ldx     ob_lado
        beq     @n
        lsr
@n:     sta     ob_n
        lda     #0                      ; la primera página: & -n
        sec
        sbc     ob_n
        and     OB_PAG
        sta     ob_pl
        and     #63
        sta     ob_h
        jsr     fk_ind                  ; la tabla: ob_n entradas seguidas
        lda     #0
        ldy     #2
        ldx     ob_pl
        stx     ob_i
:       asl     ob_i
        rol
        dey
        bne     :-
        ora     #$80
        ldy     ob_n
:       sta     REG_DAT
        dey
        bne     :-
        lda     ob_lado                 ; de qué parte del archivo
        asl
        asl
        tax
@d:     lda     c5_pag,x
        sta     mj_upd,y
        inx
        iny
        cpy     #4
        bne     @d
        lda     #255                    ; & (páginas - 1); con más de 1 MiB (el Pegasus, 1280 KiB), todos
        ldx     mj_prg16
        cpx     #65
        bcs     :+
        txa
        asl
:       ldx     ob_lado
        beq     :+
        lda     mj_chr8
:       cmp     #255                    ; (255 = 2 MiB de CHR: unif.s)
        beq     :+
        sec
        sbc     #1
:       and     ob_pl
        ldx     #0
        jmp     ob_copia

ob_sel: ldx     #REG_C_LADO
        stx     REG_SEL
        sta     REG_DAT
        rts

ob_falta:
        lda     #0
        sta     c5_bit
        lda     #24                     ; (12 ventanas como mucho: de sobra)
        sta     ob_v
@otra:  lda     OB_HAY
        bpl     @fin
        dec     ob_v
        beq     @fin
        jsr     ob_carga
        bcc     @otra
        inc     c5_bit
        rts
@fin:   lda     #REG_C_REF              ; bits de uso a cero y nada pendiente
        sta     REG_SEL
        sta     REG_DAT
        lda     #REG_TROZO
        sta     REG_SEL
        lda     #0
        sta     REG_DAT
        rts

; La ventana de lo primero que falta, a la SRAM. Acarreo = 1 si falla.
ob_carga:
        lda     OB_INF
        sta     ob_inf
        asl
        lda     #0
        rol
        sta     ob_lado
        jsr     ob_sel
        lda     mj_p176
        beq     @ob
        bpl     :+
        jmp     s53_carga
:       jmp     jy_carga
@ob:    lda     ob_inf                  ; el tamaño: por $410B bits 2-0 o por $201A bits 2-0
        and     #7
        ldx     ob_lado
        beq     :+
        ora     #8
:       tax
        lda     ob_tam,x
        sta     ob_n
        lda     #0                      ; la primera página: & ~(n - 1) = & -n
        sec
        sbc     ob_n
        and     OB_PAG
        sta     ob_pl
        ldy     #0                      ; sus páginas que ya estén sueltas en otros huecos, fuera antes de elegir (la tabla va
@e:     sty     ob_i                    ; por los 8 bits bajos: no puede haber dos huecos con los mismos)
        tya
        clc
        adc     ob_pl
        jsr     ob_echa
        ldy     ob_i
        iny
        cpy     ob_n
        bcc     @e
        jsr     ob_hueco
        lda     #0
        sta     ob_i
@p:     jsr     ob_xi                   ; cada hueco: fuera lo que había y dentro la página nueva
        lda     OB_OCU,x
        beq     :+
        jsr     ob_fuera
        jsr     ob_xi
:       inc     OB_OCU,x
        lda     ob_i
        clc
        adc     ob_pl
        sta     c5_pag,x
        jsr     fk_ind
        lda     ob_i
        clc
        adc     ob_h
        sta     fk_t
        lda     ob_inf                  ; {cargada, bloque de 2 MiB, hueco}
        and     #$60
        ora     #$80
        ora     fk_t
        sta     REG_DAT
        inc     ob_i
        lda     ob_i
        cmp     ob_n
        bcc     @p
        ; ---- la copia: sector = página x 16 (de la ROM: repetida si se sale)
        lda     mj_prg16                ; 8 bits bajos: & (páginas - 1); con 2 MiB o más, todos
        asl
        sec
        sbc     #1
        and     ob_pl
        ldx     mj_prg16+1              ; el bloque de 2 MiB: prg_hi = 1 (4 MiB) o 2 (8 MiB): & 1 o & 3
ob_copia:                               ; A = página en el archivo, X = prg_hi: ob_n páginas al hueco ob_h
        pha
        asl
        asl
        asl
        asl
        sta     mj_salto
        lda     ob_bloq,x
        and     ob_inf
        lsr                             ; bits 6-5 -> x 4096 sectores (bits 5-4 del byte alto)
        sta     mj_salto+1
        pla
        lsr
        lsr
        lsr
        lsr
        ora     mj_salto+1
        sta     mj_salto+1
        jsr     mj_nada
        lda     ob_n                    ; n x 8192
        lsr
        lsr
        lsr
        tay
        lda     ob_n
        asl
        asl
        asl
        asl
        asl
        ldx     ob_lado
        bne     @chr
        sta     prg_rest+1
        sty     prg_rest+2
        lda     ob_h                    ; bancos de 2 KiB: hueco x 4
        asl
        asl
        sta     banco_prg
        ldx     #REG_PRG
        stx     REG_SEL
        sta     REG_DAT
        lda     #0
        sta     lz_dst
        lda     #>VENTANA
        sta     lz_dst+1
        jmp     mj_copiar
@chr:   sta     chr_rest+1
        sty     chr_rest+2
        lda     ob_h                    ; bancos de 4 KiB de la PPU: hueco x 2 + 1 (tramo_chr: el anterior y este)
        asl
        ora     #1
        sta     banco_chr
        jsr     tramo_chr
        jmp     mj_copiar

; ob_h = el primero de ob_n huecos seguidos (alineados) sin uso, con un reloj; si todos lo tienen, se borran los bits (los
; de lo que el juego tiene puesto vuelven a encenderse solos) y otra vuelta; y si no, el que toque.
ob_hueco:
        lda     #0
        sta     ob_c
@v:     lda     #32
        sta     ob_i
@g:     ldx     ob_lado
        lda     #0
        sec
        sbc     ob_n
        and     c5_mano,x
        and     #31
        sta     ob_h
        clc
        adc     ob_n
        and     #31
        sta     c5_mano,x
        ldy     ob_n
        lda     ob_h
@b:     pha                             ; ¿alguno ocupado y en uso?
        jsr     ob_x
        lda     OB_OCU,x
        beq     @lib
        pla
        pha
        and     #7
        tax
        lda     ob_bits,x
        sta     fk_t
        pla
        pha
        lsr
        lsr
        lsr
        ldx     ob_lado
        beq     :+
        ora     #4
:       tax
        lda     OB_USO,x
        and     fk_t
        bne     @no
@lib:   pla
        clc
        adc     #1
        dey
        bne     @b
        rts
@no:    pla
        lda     ob_i
        sec
        sbc     ob_n
        sta     ob_i
        bne     @g
        lda     ob_c
        bne     @r
        inc     ob_c
        lda     #REG_C_REF
        sta     REG_SEL
        sta     REG_DAT
        bne     @v
@r:     rts

ob_xi:  lda     ob_i                    ; X = el hueco ob_h + ob_i en c5_pag
        clc
        adc     ob_h
ob_x:   ldx     ob_lado                 ; X = el hueco A en c5_pag
        beq     :+
        ora     #32
:       tax
        rts
ob_echa:                                ; la página A (sus 8 bits bajos), fuera del hueco donde esté
        sta     ob_c
        lda     #0
        jsr     ob_x
        ldy     #32
@b:     lda     OB_OCU,x
        beq     @s
        lda     c5_pag,x
        cmp     ob_c
        beq     ob_fuera
@s:     inx
        dey
        bne     @b
        rts
ob_fuera:                               ; el hueco X (en c5_pag), vacío y su página fuera de la tabla
        lda     #0
        sta     OB_OCU,x
        lda     c5_pag,x
        jsr     fk_ind
        lda     #0
        sta     REG_DAT
        rts
ob_tam:  .byte 1, 1, 16, 8, 4, 2, 1, 1          ; por $410B: 512, 256, 128, 64, 32, 16, 8 KiB y 2 MiB (512, 256 y 2 MiB: de una en una)
         .byte 8, 16, 8, 1, 4, 2, 1, 1          ; por $201A: 256 (de 64 en 64), 128, 64, -, 32, 16, 8 KiB, -
ob_bloq: .byte $00, $20, $60
ob_bits: .byte 1, 2, 4, 8, 16, 32, 64, 128
        .include "mj_copia.inc"
