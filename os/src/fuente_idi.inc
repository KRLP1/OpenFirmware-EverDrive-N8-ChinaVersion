; fuente_idi.inc — la mitad alta de la fuente ($80-$FF) de un idioma, de EDFC/LANG.BIN a la PPU. GPL-3.0-or-later, código propio.
; Lo incluyen el overlay de la EEPROM (al arrancar) y el de Opciones (al cambiar de idioma): la ROM del OS está llena.

; A = idioma: su fuente (0 la normal, 1 la polaca, 2 la rusa) a las tres tablas de patrones y su tabla de nombres a cp_tabla (fat.s).
; Con la pantalla apagada. Acarreo = 1 si no se puede leer.
fuente_idi:
        ldx     #LG_FTE
        cmp     #IDI_POLACO
        bcc     @l
        ldx     #LG_FTE + 3
        cmp     #IDI_RUSO
        bne     @l
        ldx     #LG_FTE + 6
@l:     txa
        jsr     lang_sector
        bcs     @r
        lda     #$08                    ; los tiles $80-$BF
        jsr     fuente_sube
        jsr     arch_avanzar
        bcs     @r
        jsr     arch_leer
        bcs     @r
        lda     #$0C                    ; $C0-$FF
        jsr     fuente_sube
        jsr     arch_avanzar
        bcs     @r
        jsr     arch_leer
        bcs     @r
        ldx     #CP_TAM
@c:     lda     sector - 1,x
        sta     cp_tabla - 1,x
        dex
        bne     @c
        clc
@r:     rts

; Los 64 glifos de `sector` a los tiles desde A x 256 de las tres tablas (como subir_fuente, principal.s).
fuente_sube:
        pha
        lda     #<sector
        sta     ptr
        lda     #>sector
        sta     ptr+1
        pla
        ldx     #64
; Lo mismo con X glifos de ptr.
fuente_tres:
        sta     fi_dir
        stx     fi_n
        lda     ptr
        sta     fi_ptr
        lda     ptr+1
        sta     fi_ptr+1
        lda     #0
@t:     sta     tmp2                    ; 0 = $0000 (plano 0), 1 = $1000 (plano 1), 2 = $1000 del banco siguiente (los dos planos)
        lsr                             ; (2: REG_CHR = 1)
        jsr     reg_chr
        lda     fi_ptr
        sta     ptr
        lda     fi_ptr+1
        sta     ptr+1
        lda     fi_dir
        ldx     tmp2
        beq     :+
        ora     #$10
:       ldx     #0
        jsr     ppu_dir
        ldx     fi_n
        jsr     sf_tiles
        ldx     tmp2
        inx
        txa
        cmp     #3
        bne     @t
        lda     #0
        jmp     reg_chr

        .segment "ZEROPAGE"
fi_dir: .res 1
fi_n:   .res 1
fi_ptr: .res 2
