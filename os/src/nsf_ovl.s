; nsf_ovl.s — el lanzador de NSF que no cabe en la ROM del OS (docs/reproductor-nsf.md). GPL-3.0-or-later, código
; propio.
;
; Se enlaza con el OS (n8os.cfg: segmento NSFOVL, para correr en $D580) pero no va en OS.BIN: ld65 lo deja en
; build/NSFOVL.BIN y el Makefile lo pone al principio de EDFC/NSFPLAY.BIN, delante del reproductor. nsf.s lo lee a la
; zona de trabajo y salta a su principio con ns_e = 0 (nsf_prep) o 1 (nsf_carga).
;
; nsf_prep: con el NSF recién abierto (r_ini, y su tamaño en ns_atam) comprueba la cabecera (pistas, dirección de
; carga en $8000-$FFFF, o $6000-$FFFF con el FDS, y datos + desplazamiento hasta 0x7E000, o 0x3D000 con el FDS) y
; deja el lanzamiento listo: mapper 31, 512 KiB de PRG, CHR-RAM, sin partida, l_nsf = el RBF, l_cfg = los chips que
; suenan con él y nsf_volv = el volumen del primero. El RBF es el 108 (el reproductor con el VRC7, siempre encendido:
; l_cfg = 0) si el NSF declara el VRC7 y ningún otro chip; si no, el 107 (VRC6, MMC5, N163 y 5B; mapper_nsf.v los lee
; en el reg 134: bits 2, 4, 5 y 6; volumen del primero de VRC6, 5B, N163, MMC5), y un VRC7 junto a otros no suena.
; Con el FDS, el 109 (el reproductor con el FDS, siempre encendido: l_cfg = 0; volumen el del FDS), y los otros chips
; que declare no suenan.
; nsf_carga: con el 107.RBF o el 108.RBF ya en el FPGA (modo OS), copia a la SRAM PRG el reproductor (8 KiB, a los bancos
; 126, la fuente desde 0x7E100, y 127 = 0x7F000), la cabecera del NSF (a 0x7FE80, donde el reproductor la lee), en 0x7FF00 los chips que suenan (el
; reproductor los prepara y los enseña) y los datos del NSF desde 0x00000 + (dirección de carga & $FFF).
; Con el FDS (109.RBF; mapper_nsf.v: $6000-$DFFF es RAM, en la SRAM PRG, y hay bancos también en $5FF6/$5FF7):
;   - sin bancos, los datos van desde 0x00000 + (carga - $6000): las 10 ventanas de $6000-$FFFF son los bancos 0-9;
;   - el NSF se escribe a sí mismo, así que el reproductor lo repone en cada pista: aquí se copia dos veces, en
;     0x00000 y en 0x40000 (la copia limpia), con lo que no lleva a cero delante y detrás, y la rutina que lo repone
;     (`ayuda`) va al banco 126 (0x7E000);
;   - en la cabecera que lee el reproductor: $6E/$6F los bancos de $6000/$7000 (los $76/$77 de la cabecera, como
;     manda el formato), $7D los bancos de 4 KiB que se reponen y, sin bancos, la carga pasa a $60xx.
; En la cabecera, para todos: $7C = la ventana más baja donde puede estar PLAY para la pantalla en vivo ($80, o $60
; con el FDS); sin el FDS, $6E/$6F y $7D a 0; $7E/$7F = la velocidad de PLAY NTSC (los $6E/$6F de la cabecera) en
; unidades de 2 µs, o 8320 (un fotograma) si es 0 o está a ±1,5 % de 60 Hz.
; (Los bytes $6E-$6F y $7C-$7F originales de la cabecera no los usa el reproductor.)
;
; El NSF se lanza como un juego del mapper 31 (bancos de 4 KiB en $5FF8-$5FFF, como pide el formato); al encender, el
; mapper pone el banco 127 (el reproductor) en $F000 y el juego arranca en su vector de reset.

        .setcpu "6502"
        .include "os.inc"

        .import sector, arch_ini, arch_reabrir, arch_leer, arch_avanzar, arch_abrir, dir_buscar, fat_error
        .import abrir_edfc, n_nsfplay, r_ini, l_prg16, l_chr8, l_cfg, pt_eep_tam, vol_reg, idioma_cargado
        .importzp nombre, l_mapper, l_nsf, nsf_volv, ns_atam, ns_e

NSFOVL_SEC = 2                  ; sectores de este trozo (nsf.s; n8os.cfg: NSFO mide NSFOVL_SEC * 512)
REG_PRG = 128                   ; banco de 2 KiB de la SRAM PRG en $4800-$4FFF
VENTANA = $4800
CABV = VENTANA + $680            ; la cabecera del NSF en la ventana del banco 0x7F800 (0x7FE80)

        .segment "ZEROPAGE"
ns_src: .res 2                  ; origen (en `sector`)
ns_dst: .res 2                  ; destino en la ventana
ns_n:   .res 2                  ; bytes que faltan del trozo
ns_ban: .res 1                  ; banco de la ventana
ns_tam: .res 3                  ; bytes de datos del NSF que faltan por copiar
ns_k:   .res 1
nsf_cfg: .res 1                 ; chips para el reg 134 (0 = ninguno que suene con el 107.RBF; con el 108, siempre 0)
nsf_vol: .res 1                 ; sitio en vol_reg del chip principal ($FF = ninguno)
ns_chip: .res 1                 ; byte $7B de la cabecera
ns_ofs: .res 1                  ; desplazamiento de los datos en la SRAM PRG / 256 (carga & $FFF, o carga - $6000)
ns_nb:  .res 1                  ; FDS: bancos de 4 KiB que se reponen en cada pista (0 = sin FDS)
ns_base: .res 1                 ; banco de 2 KiB donde empieza la copia (0, o 128 la limpia del FDS)
ns_tam0: .res 3                 ; bytes de datos del NSF (ns_tam se gasta al copiar)

        .segment "NSFOVL"
        lda     ns_e
        beq     prep
        jmp     carga

; ---- nsf_prep: el NSF otra vez desde el principio (la cabecera a `sector`) y las comprobaciones
prep:   ldx     #3
@r:     lda     r_ini,x
        sta     arch_ini,x
        dex
        bpl     @r
        jsr     arch_reabrir
        jsr     arch_leer
        bcc     :+
        jmp     @sd
:       lda     sector+6                ; pistas
        beq     @mal1
        lda     sector+$7B              ; chips de expansión
        sta     ns_chip
        jsr     chips
        lda     #0
        sta     ns_nb
        lda     sector+9                ; carga en $8000-$FFFF (con el FDS, $6000-$FFFF)
        and     #$0F
        sta     ns_ofs
        lda     sector+9
        bmi     @c_ok
        ldx     ns_k
        cpx     #109
        bne     @mal1
        cmp     #$60
        bcs     @c_ok
@mal1:  jmp     @mal
@c_ok:  ldx     ns_k                    ; FDS sin bancos: desde carga - $6000
        cpx     #109
        bne     :+
        ldx     #7
        lda     #0
@bs:    ora     sector+$70,x
        dex
        bpl     @bs
        tax
        bne     :+
        lda     sector+9
        sec
        sbc     #$60
        sta     ns_ofs
:       sec                             ; datos = tamaño - 128
        lda     ns_atam
        sbc     #128
        sta     ns_tam
        lda     ns_atam+1
        sbc     #0
        sta     ns_tam+1
        lda     ns_atam+2
        sbc     #0
        sta     ns_tam+2
        lda     ns_atam+3
        sbc     #0
        bcc     @mal                    ; menos de 128 bytes
        bne     @grande
        ldx     #2
:       lda     ns_tam,x
        sta     ns_tam0,x
        dex
        bpl     :-
        clc                             ; fin = datos + desplazamiento: hasta 0x7E000 (FDS: 0x3D000)
        lda     ns_tam
        adc     sector+8
        lda     ns_ofs
        adc     ns_tam+1
        tax
        lda     ns_tam+2
        adc     #0
        ldy     ns_k
        cpy     #109
        beq     @lfds
        cmp     #$07
        bcc     @vale
        bne     @grande
        cpx     #$E0                    ; (0x7E000: los bancos 126 y 127 son del reproductor)
        bcs     @grande
        bcc     @vale
@lfds:  cmp     #$03
        bcc     :+
        bne     @grande
        cpx     #$D0
        bcs     @grande
:       stx     ns_n                    ; bancos que se reponen: fin / 4 KiB + 1, al menos 10 ($6000-$FFFF)
        asl     ns_n
        rol
        asl     ns_n
        rol
        asl     ns_n
        rol
        asl     ns_n
        rol
        adc     #1                      ; (acarreo = 0: A < 64)
        cmp     #10
        bcs     :+
        lda     #10
:       sta     ns_nb
@vale:  lda     #31                     ; mapper 31, 512 KiB de PRG, CHR-RAM, sin partida
        sta     l_mapper
        lda     #32
        sta     l_prg16
        lda     #0
        sta     l_chr8
        sta     pt_eep_tam
        sta     pt_eep_tam+1
        lda     nsf_cfg                 ; chips de expansión que suenan con el 107.RBF (con el 108: 0)
        sta     l_cfg
        ldx     nsf_vol                 ; volumen: el del chip principal; sin chips ($FF), el calibrado (4)
        bmi     @v4
        lda     vol_reg,x
        .byte   $2C                     ; (bit abs: se salta el lda #4)
@v4:    lda     #4
        sta     nsf_volv
        lda     ns_k                    ; el RBF (chips)
        sta     l_nsf
        clc
        rts
@grande:
        lda     #L_TAM
        sec
        rts
@mal:   lda     #L_NOINES
        sec
        rts
@sd:    lda     #L_SD
        sec
        rts

; ---- nsf_carga
carga:
        ; ---- el reproductor: EDFC/NSFPLAY.BIN, detrás de este trozo (16 sectores por idioma: inglés, español y
        ;      portugués; el del idioma del menú), a 0x7E000
        jsr     abrir_edfc
        bcc     :+
        jmp     @sd
:
        lda     #<n_nsfplay
        sta     nombre
        lda     #>n_nsfplay
        sta     nombre+1
        jsr     dir_buscar
        bcc     @hay
        lda     fat_error
        beq     :+
        jmp     @sd
:
        lda     #L_NSFPLAY
        sec
        rts
@hay:   jsr     arch_abrir
        lda     idioma_cargado          ; 0 inglés, 1 español, 2 portugués ($FF, a medio copiar: inglés)
        cmp     #3
        bcc     :+
        lda     #0
:       asl
        asl
        asl
        asl
        adc     #NSFOVL_SEC             ; (acarreo = 0) los primeros sectores son este trozo y los idiomas de antes
        sta     ns_k
@salta: jsr     arch_avanzar
        bcc     :+
        jmp     @sd
:
        dec     ns_k
        bne     @salta
        lda     #$FC                    ; los bancos 126 (la fuente) y 127 (el reproductor): 16 sectores; `ayuda`, con
        jsr     ventana_ini             ; el FDS, se copia después en $E000-$E0FF del 126, que la fuente deja libre
        lda     #16
        sta     ns_k
@s:     jsr     arch_leer
        bcc     :+
        jmp     @sd
:
        jsr     sector_entero
        jsr     arch_avanzar            ; (después del último puede no haber más: da igual)
        dec     ns_k
        bne     @s
        ; ---- el NSF desde el principio: la cabecera a $FE80 del reproductor
        ldx     #3
@r:     lda     r_ini,x
        sta     arch_ini,x
        dex
        bpl     @r
        jsr     arch_reabrir
        jsr     arch_leer
        bcc     :+
        jmp     @sd
:
        lda     #$FF
        jsr     ventana_ini
        lda     #<(VENTANA + $680)
        sta     ns_dst
        lda     #>(VENTANA + $680)
        sta     ns_dst+1
        lda     #<sector
        sta     ns_src
        lda     #>sector
        sta     ns_src+1
        lda     #128
        sta     ns_n
        lda     #0
        sta     ns_n+1
        jsr     copiar
        ; ---- 0x7FF00: los chips que suenan (los de la cabecera que lleva el RBF)
        lda     #$39                    ; 107: VRC6, MMC5, N163 y 5B
        ldx     l_nsf
        cpx     #108
        bne     :+
        lda     #$02                    ; 108: el VRC7
:       cpx     #109
        bne     :+
        lda     #$04                    ; 109: el FDS
:       and     ns_chip
        ldy     #0
        sta     (ns_dst),y              ; (ns_dst = la ventana + $700, justo detrás de la cabecera)
        ; ---- la cabecera para el reproductor: $7C, $7D, $6E/$6F y, con el FDS sin bancos, la carga
        ; $7E/$7F = la velocidad de PLAY NTSC ($6E/$6F, µs) en unidades de 2 µs; 8320 (un fotograma) si es 0 o está
        ; a ±1,5 % de 60 Hz (16417-16917 µs = 8208-8458 = $2010-$210A), como el 16666 de casi todos
        lda     sector+$6F
        lsr
        tay
        lda     sector+$6E
        ror
        tax
        cpy     #$20
        bne     @v21
        cpx     #$10
        bcs     @v60
@v21:   cpy     #$21
        bne     @v0
        cpx     #$0B
        bcc     @v60
@v0:    tya
        bne     @vok
        txa
        bne     @vok
@v60:   ldx     #<8320
        ldy     #>8320
@vok:   stx     CABV + $7E
        sty     CABV + $7F
        lda     ns_nb
        sta     CABV + $7D
        ldx     #$80
        ldy     #0
        sty     CABV + $6E
        sty     CABV + $6F
        cmp     #0
        beq     @c7c
        ldx     #$60
        lda     sector+$76
        sta     CABV + $6E
        lda     sector+$77
        sta     CABV + $6F
        lda     ns_ofs
        cmp     #$10
        bcc     @c7c
        lda     #$60                    ; (sin bancos: los datos desde carga - $6000, como si cargara en $60xx)
        sta     CABV + $09
@c7c:   stx     CABV + $7C
        ; ---- FDS: la rutina que repone el NSF, al banco 126, y las dos copias de los datos, con ceros alrededor
        lda     ns_nb
        beq     @una
        lda     #$FC
        jsr     ventana_ini
        lda     #<ayuda_rom
        sta     ns_src
        lda     #>ayuda_rom
        sta     ns_src+1
        lda     #<AYUDA_N
        sta     ns_n
        lda     #0
        sta     ns_n+1
        jsr     copiar
        lda     #0
        jsr     ceros
        lda     #128
        jsr     ceros
        lda     #128
        jsr     datos
        bcs     @sd
@una:   lda     #0
        jsr     datos
        bcs     @sd
        clc
        rts
@sd:    lda     #L_SD
        sec
        rts

; ceros: 2 x ns_nb bancos de 2 KiB a cero desde el banco A.
ceros:  jsr     ventana_ini
        lda     ns_nb
        asl
        sta     ns_k
@b:     lda     #0
        tay
:       sta     (ns_dst),y
        iny
        bne     :-
        inc     ns_dst+1
        lda     ns_dst+1
        cmp     #>(VENTANA + $800)
        bne     @b
        dec     ns_k
        beq     @f
        lda     ns_ban
        clc
        adc     #1
        jsr     ventana_ini
        jmp     @b
@f:     rts

; datos: los datos del NSF desde el banco A de 2 KiB + el desplazamiento (el archivo otra vez desde el principio).
; Acarreo = 1 si falla la SD.
datos:  sta     ns_base
        ldx     #3
@r:     lda     r_ini,x
        sta     arch_ini,x
        dex
        bpl     @r
        jsr     arch_reabrir
        jsr     arch_leer
        bcs     @f
        ldx     #2
:       lda     ns_tam0,x
        sta     ns_tam,x
        dex
        bpl     :-
        lda     ns_ofs
        lsr
        lsr
        lsr
        clc
        adc     ns_base
        jsr     ventana_ini
        lda     ns_ofs
        and     #$07
        ora     #>VENTANA
        sta     ns_dst+1
        lda     sector+8
        sta     ns_dst
        lda     #<(sector + 128)
        sta     ns_src
        lda     #>(sector + 128)
        sta     ns_src+1
        lda     #<384
        sta     ns_n
        lda     #>384
        sta     ns_n+1
        jsr     trozo
@sig:   lda     ns_tam
        ora     ns_tam+1
        ora     ns_tam+2
        beq     @fin
        jsr     arch_avanzar
        bcs     @f
        jsr     arch_leer
        bcs     @f
        jsr     sector_entero_tam
        jmp     @sig
@fin:   clc
@f:     rts

; nsf_cfg y nsf_vol desde ns_chip. Bits de la cabecera: 0 VRC6, 1 VRC7, 2 FDS, 3 MMC5, 4 N163, 5 5B. Volumen: el
; primero en este orden: VRC6, 5B, N163, MMC5 (sitios 1, 3, 4 y 5 de vol_reg). Y l_nsf = el RBF: el 109 si declara
; el FDS (nsf_cfg = 0, volumen el del FDS: sitio 0); si no, el 108 si el único chip es el VRC7 (nsf_cfg = 0, volumen
; el del VRC7: sitio 2); si no, el 107. Lo deja en ns_k: prep lo pasa a l_nsf
; solo si el NSF vale.
chips:  ldx     #107
        lda     ns_chip
        and     #$3F                    ; VRC6, VRC7, FDS, MMC5, N163 y 5B
        cmp     #$02
        bne     :+
        ldx     #108
:       and     #$04                    ; con el FDS, el 109
        beq     :+
        ldx     #109
:       stx     ns_k
        lda     #0
        sta     nsf_cfg
        lda     #$FF
        sta     nsf_vol
        ldx     #3
@c:     lda     ns_chip
        and     ch_bit,x
        beq     @n
        lda     nsf_cfg
        ora     ch_cfg,x
        sta     nsf_cfg
        lda     ch_vol,x
        sta     nsf_vol
@n:     dex
        bpl     @c
        lda     ns_k
        ldx     #2                      ; 108: el volumen del VRC7 y nada en el reg 134
        cmp     #108
        beq     :+
        dex                             ; 109: el del FDS (sitio 0) y nada en el reg 134
        dex
        cmp     #109
        bne     @r
:       stx     nsf_vol
        lda     #0
        sta     nsf_cfg
@r:     rts

; Ventana $4800 = banco A de 2 KiB de la SRAM PRG, destino al principio de la ventana.
ventana_ini:
        sta     ns_ban
        jsr     pon_ventana
        lda     #<VENTANA
        sta     ns_dst
        lda     #>VENTANA
        sta     ns_dst+1
        rts
pon_ventana:
        ldx     #REG_PRG
        stx     REG_SEL
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
        rts

; Los 512 bytes de `sector` a la ventana (sector_entero), o hasta lo que quede del NSF (sector_entero_tam).
sector_entero:
        lda     #<sector
        sta     ns_src
        lda     #>sector
        sta     ns_src+1
        lda     #0
        sta     ns_n
        lda     #2
        sta     ns_n+1
        jmp     copiar
sector_entero_tam:
        lda     #<sector
        sta     ns_src
        lda     #>sector
        sta     ns_src+1
        lda     #0
        sta     ns_n
        lda     #2
        sta     ns_n+1
        ; sigue en trozo
; ns_n = el mínimo de ns_n y ns_tam; ns_tam -= ns_n; copia.
trozo:  lda     ns_tam+2
        bne     @resta
        lda     ns_tam+1
        cmp     ns_n+1
        bcc     @queda
        bne     @resta
        lda     ns_tam
        cmp     ns_n
        bcs     @resta
@queda: lda     ns_tam
        sta     ns_n
        lda     ns_tam+1
        sta     ns_n+1
@resta: sec
        lda     ns_tam
        sbc     ns_n
        sta     ns_tam
        lda     ns_tam+1
        sbc     ns_n+1
        sta     ns_tam+1
        lda     ns_tam+2
        sbc     #0
        sta     ns_tam+2
        lda     ns_n
        ora     ns_n+1
        bne     copiar
        rts

; Copia ns_n bytes (> 0) de (ns_src) a (ns_dst), pasando al banco siguiente al llegar al final de la ventana.
copiar: ldy     #0
@b:     lda     (ns_src),y
        sta     (ns_dst),y
        inc     ns_src
        bne     :+
        inc     ns_src+1
:       inc     ns_dst
        bne     @c
        inc     ns_dst+1
        lda     ns_dst+1
        cmp     #>(VENTANA + $800)
        bne     @c
        lda     #>VENTANA
        sta     ns_dst+1
        inc     ns_ban
        lda     ns_ban
        jsr     pon_ventana
        ldy     #0
@c:     lda     ns_n
        bne     :+
        dec     ns_n+1
:       dec     ns_n
        lda     ns_n
        ora     ns_n+1
        bne     @b
        rts


; (tablas) de menos a más prioridad para el volumen (el último que se encuentra manda): MMC5, N163, 5B, VRC6
ch_bit:     .byte $08, $10, $20, $01
ch_cfg:     .byte $10, $20, $40, $04
ch_vol:     .byte 5, 4, 3, 1

; ---- La rutina que repone el NSF del FDS en cada pista: el OS la copia al banco 126 (0x7E000) y el reproductor la
; llama en $E000 (con el banco 126 en $5FFE) antes de poner los bancos del NSF. Copia los bancos de 4 KiB 0 a N-1
; (N = $7D de la cabecera, en $FEFD: el reproductor está en $F000) desde la copia limpia (banco + 64) con $C000 de
; origen y $D000 de destino. Usa $00-$03 (la RAM del NSF se borra después). Unos 65 000 ciclos por banco.
ayuda_rom:
        .org    $E000
ayuda:  ldx     $FEFD
@b:     dex
        bmi     @f
        stx     $5FFD
        txa
        ora     #$40
        sta     $5FFC
        ldy     #0
        sty     $00
        sty     $02
        lda     #$C0
        sta     $01
        lda     #$D0
        sta     $03
@c:     lda     ($00),y
        sta     ($02),y
        iny
        bne     @c
        inc     $03
        inc     $01
        lda     $01
        cmp     #$D0
        bne     @c
        beq     @b
@f:     rts
ayuda_fin:
        .reloc
AYUDA_N = ayuda_fin - ayuda
