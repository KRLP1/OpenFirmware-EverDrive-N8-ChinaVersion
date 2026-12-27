; jp_ovl.s — (y, desde la 1.3.0.74, la carga de las UNIF pequeñas, u_copiar) Jim Power - The Lost Dimension (NES 2.0 268, submapper 1, 2 MiB): la carga para el 122.RBF. GPL-3.0-or-later,
; código propio. Ranura $82 (EDFC/OSX.BIN, 1.3.0.73): la llama ob_inicial (cb_ovl.s) al lanzar con l_grande = 122.
;
; El juego copia sus gráficos (0x1C0000-0x1FFFFF) a la CHR-RAM con una rutina en la RAM de la CPU: son lecturas de datos, y
; la FPGA no puede parar ahí para cargar otro trozo (111.RBF). Pero la ROM está casi vacía: solo usa las páginas de 8 KiB
; $00-$1F, $3C-$3F y $E0-$FF. El 122.RBF (mapper_coolboy.v, MJ = 2) las ve todas a la vez: $3C-$3F en los bancos 4-7 de la
; PRG-RAM y las demás en la SRAM PRG ($E0-$FF en 0x40000). Así no hay paradas.

        .setcpu "6502"
        .include "os.inc"

        .import mj_ok, c5_bit, l_prg16, l_chr8, l_grande, u_cd, u_cs, m45_pp
        .importzp l_n20
        .import mj_ini, mj_upd, mj_ups, mj_salto, mj_n, bloque, tramo_chr, prg_rest, chr_rest, saltar, banco_prg, banco_chr, tz
        .import tramo_ini, tramo_sig, tr_lba, tr_n, tr_fin, fat_desp, arch_ini, sd_multi_ini, sd_parar, sd_base
        .importzp lz_dst, lz_bloques, sd_lba, sd_ptr

REG_PRG = 128
REG_RAM_BANCO = 129
VENTANA = $4800
T_RUT   = $D600                 ; zona de trabajo (como en mj_ovl.s)
M45_AYU = $7F80                 ; la ayuda del 114, en la PRG-RAM del juego (banco 0; mj_ovl.s)

        .segment "JPOVL"
        ovl_cabecera OVL_JP

; $7010. Con l_grande = 122, el Jim Power (el fallo, en c5_bit, 0 o 1, como ob_inicial); si no, una UNIF pequeña.
        lda     l_grande
        cmp     #122
        beq     jp_inicial
        tay                             ; el 114 con un lanzador general: solo su ayuda (m45_pp)
        bne     m45_ayuda
        jmp     u_copiar
m45_ayuda:
        ldx     #(TR_AYU_LEN - 1)
@r:     lda     m45_tr_ayu,x
        sta     T_RUT,x
        dex
        bpl     @r
        ldx     #(AYU_LEN - 1)
@c:     lda     m45_ayu,x
        sta     T_RUT + TR_AYU_LEN,x
        dex
        bpl     @c
        lda     m45_pp
        sta     T_RUT + TR_AYU_LEN + 7
        sta     T_RUT + TR_AYU_LEN + $11
        sta     T_RUT + TR_AYU_LEN + $17
        jsr     T_RUT
        clc
        rts
m45_tr_ayu:                             ; (en T_RUT) la ayuda (detrás, en T_RUT + TR_AYU_LEN) al banco 0
        lda     #REG_RAM_BANCO
        sta     REG_SEL
        lda     #0
        sta     REG_DAT
        ldx     #(AYU_LEN - 1)
:       lda     T_RUT + TR_AYU_LEN,x
        sta     M45_AYU,x
        dex
        bpl     :-
        lda     #8                      ; el banco del OS (BANCO_MARCA)
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
        rts
TR_AYU_LEN = * - m45_tr_ayu
m45_ayu:
        .byte   $A2, $08                                ; +00 ldx #8
        .byte   $BD, <(M45_AYU + $18), >(M45_AYU + $18) ; +02 lda M45_AYU+$18,x
        .byte   $9D, $00, $00                           ; +05 sta $pp00,x
        .byte   $CA, $10, $F7                           ; +08 dex / bpl +02
        .byte   $A9, $06, $8D, $F2, $5F                 ; +0B lda #$06 / sta $5FF2
        .byte   $A9, $00, $8D, $F3, $5F                 ; +10 lda #pp / sta $5FF3
        .byte   $4C, $00, $00                           ; +15 jmp $pp00
        .byte   $8D, $F1, $5F, $6C, $FC, $FF, $6C, $FC, $FF ; +18 lo que va a $pp00
AYU_LEN = * - m45_ayu
jp_inicial:
        lda     #0
        sta     mj_ok                   ; no es un multijuego: nada que recargar al volver
        sta     c5_bit
        tax                             ; páginas $00-$3F a la SRAM PRG
        ldy     #8
        jsr     jp_copia
        bcs     @mal
        ldx     #JP_LEN - 1             ; $3C-$3F (0x78000-0x7FFFF de la SRAM) a los bancos 4-7 de la PRG-RAM
@r:     lda     jp_mueve,x
        sta     T_RUT,x
        dex
        bpl     @r
        jsr     T_RUT
        ldx     #$0E                    ; páginas $E0-$FF (sector 0xE00 de la ROM) a 0x40000
        ldy     #4
        lda     #$80
        jsr     jp_copia
        bcs     @mal
        lda     #32
        sta     l_prg16
        lda     #$91                    ; el submapper 9 dice «122.RBF» (EmuDrive; la FPGA solo mira que no sea 0)
        sta     l_n20
        rts
@mal:   inc     c5_bit
        rts

; UNIF de 512 KiB de PRG o menos (desde mjo_inicial, mj_ovl.s; no es un multijuego: mj_ok = 0): la PRG a la SRAM PRG y la CHR a la
; SRAM CHR, cada una desde su bloque del archivo. Acarreo = 1 y A = L_SD si falla.
u_copiar:
        lda     #0
        sta     mj_ok
        sta     mj_salto
        sta     mj_salto+1
        jsr     mj_nada                 ; (mj_upd y mj_ups: la PRG)
        lda     l_prg16                 ; x 16384
        lsr
        ror     prg_rest+1
        lsr
        ror     prg_rest+1
        sta     prg_rest+2
        lda     #0
        sta     banco_prg               ; a la SRAM PRG desde 0x00000, por la ventana $4800
        sta     lz_dst
        lda     #>VENTANA
        sta     lz_dst+1
        ldx     #REG_PRG
        stx     REG_SEL
        lda     #0
        sta     REG_DAT
        jsr     mj_copiar
        bcs     @mal
        lda     l_chr8
        beq     @fin
        ldx     #1                      ; la CHR, desde su bloque
@c:     lda     u_cd,x
        sta     mj_upd,x
        lda     u_cs,x
        sta     mj_ups,x
        dex
        bpl     @c
        lda     #0
        sta     mj_salto
        sta     mj_salto+1
        jsr     mj_nada
        lda     l_chr8                  ; x 8192
        lsr
        ror     chr_rest+1
        lsr
        ror     chr_rest+1
        lsr
        ror     chr_rest+1
        sta     chr_rest+2
        lda     #1                      ; como lanzar: $0000-$0FFF = banco 0 y $1000-$1FFF = banco 1
        sta     banco_chr
        jsr     tramo_chr
        jsr     mj_copiar
        bcs     @mal
@fin:   clc
        rts
@mal:   lda     #L_SD
        sec
        rts

; Y x 64 KiB desde el sector X x 256 de la ROM al banco de 2 KiB A de la SRAM PRG. Acarreo = 1 si falla.
jp_copia:
        pha
        stx     mj_salto+1
        lda     #0
        sta     mj_salto
        jsr     mj_nada
        sty     prg_rest+2
        pla
        sta     banco_prg
        ldx     #REG_PRG
        stx     REG_SEL
        sta     REG_DAT
        lda     #0
        sta     lz_dst
        lda     #>VENTANA
        sta     lz_dst+1
        jmp     mj_copiar

; (en T_RUT: cambia el banco de $6000-$7FFF, donde corre este overlay) Las unidades $F0-$FF de 2 KiB de la SRAM PRG.
jp_mueve:
        lda     #0
        sta     sd_ptr
        sta     lz_dst
        ldx     #$F0
@u:     lda     #REG_PRG
        sta     REG_SEL
        stx     REG_DAT
        lda     #REG_RAM_BANCO
        sta     REG_SEL
        txa                             ; banco = 4 + (unidad / 4) mod 4
        lsr
        lsr
        and     #3
        ora     #4
        sta     REG_DAT
        lda     #>VENTANA
        sta     sd_ptr+1
        txa                             ; destino = $6000 + (unidad mod 4) x $800
        and     #3
        asl
        asl
        asl
        ora     #$60
        sta     lz_dst+1
        ldy     #0
@b:     lda     (sd_ptr),y
        sta     (lz_dst),y
        iny
        bne     @b
        inc     lz_dst+1
        inc     sd_ptr+1
        lda     sd_ptr+1
        cmp     #(>VENTANA + 8)
        bne     @b
        inx
        bne     @u
        lda     #8                      ; el banco del OS (REG_SEL sigue en REG_RAM_BANCO)
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
        rts
JP_LEN = * - jp_mueve
        .assert JP_LEN <= 128, error, "jp_mueve no cabe en el bucle de copia"

        .include "mj_copia.inc"
