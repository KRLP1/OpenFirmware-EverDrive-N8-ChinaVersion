; nsf_ovl.s — el lanzador de NSF que no cabe en la ROM del OS (docs/reproductor-nsf.md). GPL-3.0-or-later, código
; propio.
;
; Se enlaza con el OS (n8os.cfg: segmento NSFOVL, para correr en $D600) pero no va en OS.BIN: ld65 lo deja en
; build/NSFOVL.BIN y el Makefile lo pone al principio de EDFC/NSFPLAY.BIN, delante del reproductor. nsf.s lo lee a la
; zona de trabajo y salta a su principio con ns_e = 0 (nsf_prep) o 1 (nsf_carga).
;
; nsf_prep: con el NSF recién abierto (r_ini, y su tamaño en ns_atam) comprueba la cabecera (pistas, dirección de
; carga en $8000-$FFFF, o $6000-$FFFF con el FDS, y datos + desplazamiento hasta 0x7E000, o 0x3D000 con el FDS) y
; deja el lanzamiento listo: mapper 31, 512 KiB de PRG, CHR-RAM, sin partida, l_nsf = el RBF, l_cfg = los chips que
; suenan con él y nsf_volv = el volumen del primero. El RBF es el 108 (el reproductor con el VRC7, siempre encendido:
; l_cfg = 0) si el NSF declara el VRC7 y ningún otro chip; si no, el 107 (VRC6, MMC5, N163 y 5B; mapper_nsf.v los lee
; en el reg 134: bits 2, 4, 5 y 6; volumen del primero de VRC6, 5B, N163, MMC5), y un VRC7 junto a otros no suena.
; Con el FDS solo, el 109 (el reproductor con el FDS, siempre encendido: l_cfg = 0; volumen el del FDS); con el FDS y
; alguno de VRC6, MMC5 y N163, el 124 (los cuatro a la vez, con la memoria y los bits del 107; el FDS, siempre
; encendido), y un VRC7 o un 5B que también declare no suenan.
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
        .importzp E_FIN
        .import abrir_edfc, n_nsfplay, r_ini, l_prg16, l_chr8, l_cfg, pt_eep_tam, vol_reg, idioma_cargado
        .importzp nombre, l_mapper, l_nsf, nsf_volv, ns_atam, ns_e

NSFOVL_SEC = 4                  ; sectores de este trozo (nsf.s; n8os.cfg: NSFO mide NSFOVL_SEC * 512)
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
prep:   lda     #0
        sta     e_guarda
        jsr     cabeza                  ; la cabecera (la del NSF, o una igual hecha con los bloques del NSFe) a `cab`
        bcc     :+
        tax
        beq     @mal1
        jmp     @sd
:       lda     cab+6                ; pistas
        beq     @mal1
        lda     cab+$7B              ; chips de expansión
        sta     ns_chip
        jsr     chips
        lda     #0
        sta     ns_nb
        lda     cab+9                ; carga en $8000-$FFFF (con el FDS, $6000-$FFFF)
        and     #$0F
        sta     ns_ofs
        lda     cab+9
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
@bs:    ora     cab+$70,x
        dex
        bpl     @bs
        tax
        bne     :+
        lda     cab+9
        sec
        sbc     #$60
        sta     ns_ofs
:       lda     d_tam+3
        beq     :+
        jmp     @grande
:
        ldx     #2
:       lda     d_tam,x
        sta     ns_tam,x
        sta     ns_tam0,x
        dex
        bpl     :-
        clc                             ; fin = datos + desplazamiento: hasta 0x7E000 (FDS: 0x3D000)
        lda     ns_tam
        adc     cab+8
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
        cpx     #$D0                    ; (0x7D000 en un NSFe: el banco 125 lleva los nombres y las duraciones)
        bcc     @vale
        lda     cab+5                   ; (la versión: 0 = NSFe)
        beq     @grande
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
        ; ---- el reproductor: EDFC/NSFPLAY.BIN, detrás de este trozo (16 sectores por idioma, en el orden de
        ;      IDIOMAS; el del idioma del menú), a 0x7E000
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
        lda     idioma_cargado          ; 0-5 ($FF, a medio copiar: inglés)
        cmp     #IDIOMAS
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
        lda     #1                      ; (y, en un NSFe, los nombres y las duraciones al banco 125)
        sta     e_guarda
        jsr     cabeza
        bcc     :+
        jmp     @sd
:
        lda     #$FF
        jsr     ventana_ini
        lda     #<(VENTANA + $680)
        sta     ns_dst
        lda     #>(VENTANA + $680)
        sta     ns_dst+1
        lda     #<cab
        sta     ns_src
        lda     #>cab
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
:       cpx     #124
        bne     :+
        lda     #$3F                    ; 124: todos
:       and     ns_chip
        ldy     #0
        sta     (ns_dst),y              ; (ns_dst = la ventana + $700, justo detrás de la cabecera)
        ; ---- la cabecera para el reproductor: $7C, $7D, $6E/$6F y, con el FDS sin bancos, la carga
        ; $7E/$7F = la velocidad de PLAY NTSC ($6E/$6F, µs) en unidades de 2 µs; 8320 (un fotograma) si es 0 o está
        ; a ±1,5 % de 60 Hz (16417-16917 µs = 8208-8458 = $2010-$210A), como el 16666 de casi todos
        lda     cab+$6F
        lsr
        tay
        lda     cab+$6E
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
        lda     cab+$76
        sta     CABV + $6E
        lda     cab+$77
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
        jsr     abre_nsf
        lda     d_sec                   ; los sectores de delante (NSFe: los datos pueden estar en cualquier sitio)
        sta     e_sec
        lda     d_sec+1
        sta     e_sec+1
@as:    lda     e_sec
        ora     e_sec+1
        beq     @al
        jsr     arch_avanzar
        bcs     @f
        lda     e_sec
        bne     :+
        dec     e_sec+1
:       dec     e_sec
        jmp     @as
@al:    jsr     arch_leer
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
        lda     cab+8
        sta     ns_dst
        clc                             ; del primer sector, desde d_ofs
        lda     #<sector
        adc     d_ofs
        sta     ns_src
        lda     #>sector
        adc     d_ofs+1
        sta     ns_src+1
        sec
        lda     #<512
        sbc     d_ofs
        sta     ns_n
        lda     #>512
        sbc     d_ofs+1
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
; primero en este orden: VRC6, 5B, N163, MMC5 (sitios 1, 3, 4 y 5 de vol_reg). Y l_nsf = el RBF: el 124 si declara
; el FDS y VRC6, MMC5 o N163 (nsf_cfg y volumen los de esos chips); el 109 si declara el FDS (nsf_cfg = 0, volumen el del FDS: sitio 0); si no, el 108 si el único chip es el VRC7 (nsf_cfg = 0, volumen
; el del VRC7: sitio 2); si no, el 107. Lo deja en ns_k: prep lo pasa a l_nsf
; solo si el NSF vale.
chips:  ldx     #107
        lda     ns_chip
        and     #$3F                    ; VRC6, VRC7, FDS, MMC5, N163 y 5B
        cmp     #$02                    ; el VRC7 solo, el 108; el FDS solo, el 109
        bne     :+
        inx
:       cmp     #$04
        bne     :+
        ldx     #109
:       cpx     #107
        bne     :+
        and     #$06                    ; el VRC7 o el FDS con otros: el 124, con los seis
        beq     :+
        ldx     #124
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
        jsr     del_sector
        jmp     copiar
del_sector:
        lda     #<sector
        sta     ns_src
        lda     #>sector
        sta     ns_src+1
        lda     #0
        sta     ns_n
        lda     #2
        sta     ns_n+1
        rts
sector_entero_tam:
        jsr     del_sector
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


; ---- La cabecera a `cab` y dónde están los datos (d_sec, d_ofs, d_tam). Acarreo = 1 si no se puede: A = 0 no es un NSF,
; 1 falla la SD.
; NSF: los 128 bytes del principio. NSFe: bloques [largo de 4 bytes][nombre de 4 letras][datos] en cualquier orden; de ellos
; salen INFO, BANK, DATA, RATE y `auth`, y, con e_guarda = 1, `time` (duraciones, ms, 4 bytes por pista) al principio del
; banco 125 (0x7D000, 1 KiB, $FF si no hay) y `tlbl` (los nombres, cada uno acabado en 0) detrás (3 KiB, ceros si no hay).
; Los demás se saltan. La versión (cab+5) a 0 le dice al reproductor que es un NSFe.
abre_nsf:
        ldx     #3
@r:     lda     r_ini,x
        sta     arch_ini,x
        dex
        bpl     @r
        jmp     arch_reabrir
cabeza: jsr     abre_nsf
        jsr     arch_leer
        bcs     @sd
        ldx     #3                      ; «NSFE»
@f1:    lda     sector,x
        cmp     f_nsfe,x
        bne     @nsf
        dex
        bpl     @f1
        jmp     nsfe
@nsf:   ldx     #4                      ; «NESM» $1A
@f2:    lda     sector,x
        cmp     f_nsf,x
        bne     @mal
        dex
        bpl     @f2
        ldx     #127
@c:     lda     sector,x
        sta     cab,x
        dex
        bpl     @c
        lda     cab+5                   ; (un NSF con la versión a 0 no es un NSFe)
        bne     :+
        inc     cab+5
:       lda     #0
        sta     d_sec
        sta     d_sec+1
        sta     d_ofs+1
        lda     #128
        sta     d_ofs
        sec                             ; datos = tamaño - 128
        lda     ns_atam
        sbc     #128
        sta     d_tam
        lda     ns_atam+1
        sbc     #0
        sta     d_tam+1
        lda     ns_atam+2
        sbc     #0
        sta     d_tam+2
        lda     ns_atam+3
        sbc     #0
        sta     d_tam+3
        bcc     @mal                    ; menos de 128 bytes
        clc
        rts
@mal:   lda     #0
        sec
        rts
@sd:    lda     #1
        sec
        rts

nsfe:   ldx     #127                    ; la cabecera en blanco: una pista, la primera, NTSC a 60 Hz, sin bancos
        lda     #0
@z:     sta     cab,x
        dex
        bpl     @z
        ldx     #4
:       lda     f_nsf,x
        sta     cab,x
        dex
        bpl     :-
        lda     #0
        sta     d_sec
        sta     d_sec+1
        sta     d_hay
        sta     e_sec
        sta     e_sec+1
        sta     e_ofs+1
        lda     #4
        sta     e_ofs
        lda     e_guarda
        beq     nsfe_bl
        lda     #$FA                    ; el banco 125: 1 KiB a $FF y 3 KiB a 0
        jsr     ventana_ini
        ldx     #$FF
        ldy     #4
        jsr     llena
        ldx     #0
        ldy     #12
        jsr     llena
nsfe_bl:
        ldx     #0                      ; largo y nombre
@h:     stx     e_x
        lda     #$FF                    ; (sin límite de bloque)
        sta     e_n+3
        jsr     byte
        bcc     :+
        jmp     nsfe_fin                ; el archivo se acaba sin NEND: vale si estaba lo necesario
:       ldx     e_x
        sta     e_h,x
        inx
        cpx     #8
        bne     @h
        ldx     #3
:       lda     e_h,x
        sta     e_n,x
        dex
        bpl     :-
        ldy     #0                      ; ¿cuál es?
@b:     ldx     #0
@l:     lda     bl_nom,y
        beq     nsfe_sig                ; ninguno
        cmp     e_h+4,x
        bne     @o
        iny
        inx
        cpx     #4
        bne     @l
        lda     bl_dir,y                ; (la dirección va detrás de las letras)
        sta     ns_src
        lda     bl_dir+1,y
        sta     ns_src+1
        jmp     (ns_src)
@o:     iny                             ; el siguiente: 6 bytes cada uno
        inx
        cpx     #6
        bne     @o
        beq     @b
nsfe_sig:
        jsr     salta
        bcs     @err
        jmp     nsfe_bl
@err:   lda     fat_error               ; fin del archivo a mitad de un salto: como el fin
        cmp     #<E_FIN
        beq     nsfe_fin
        lda     #1
        sec
        rts
nsfe_fin:
        lda     #0
        sta     fat_error
        lda     d_hay                   ; hacen falta INFO y DATA
        cmp     #3
        bne     @mal
        clc
        rts
@mal:   lda     #0
        sec
        rts

; ---- los bloques. Acaban en nsfe_sig, que salta lo que quede.
b_info: ldx     #0                      ; carga, INIT, PLAY (6 bytes), región, chips, pistas, la primera (0 = la primera)
@i:     stx     e_x
        jsr     byte
        bcs     @f
        ldx     e_x
        ldy     info_a,x
        sta     cab,y
        inx
        cpx     #10
        bne     @i
@f:     inc     cab+7                   ; en el NSF cuentan desde 1
        lda     e_x
        cmp     #7
        bcc     @no
        cmp     #8                      ; sin número de pistas: una
        bcs     :+
        lda     #1
        sta     cab+6
:       lda     d_hay
        ora     #1
        sta     d_hay
@no:    jmp     nsfe_sig
b_bank: ldx     #$70
        ldy     #8
        bne     a_cab
b_rate: ldx     #$6E
        ldy     #2
a_cab:  sty     e_k                     ; Y bytes del bloque a cab+X
@i:     stx     e_x
        jsr     byte
        bcs     @f
        ldx     e_x
        sta     cab,x
        inx
        dec     e_k
        bne     @i
@f:     jmp     nsfe_sig
b_auth: ldx     #$0E                    ; título, autor y derechos: cadenas acabadas en 0, hasta 31 letras
@s:     stx     e_y
@i:     stx     e_x
        jsr     byte
        bcs     @f
        ldx     e_x
        cmp     #$A9                    ; «©»: la fuente del reproductor no lo lleva
        beq     @i
        cmp     #0
        beq     @fin
        sta     cab,x
        inx
        txa
        sec
        sbc     e_y
        cmp     #32
        bcc     @i
        dex                             ; no cabe más: se lee sin guardar
        lda     #0
        sta     cab,x
        beq     @i
@fin:   lda     e_y
        clc
        adc     #32
        tax
        cpx     #$6E
        bcc     @s
@f:     jmp     nsfe_sig
b_data: lda     e_sec                   ; dónde empieza y cuánto mide
        sta     d_sec
        lda     e_sec+1
        sta     d_sec+1
        lda     e_ofs
        sta     d_ofs
        lda     e_ofs+1
        sta     d_ofs+1
        cmp     #2                      ; justo al final de un sector: el siguiente
        bcc     :+
        lda     #0
        sta     d_ofs+1
        inc     d_sec
        bne     :+
        inc     d_sec+1
:       ldx     #3
:       lda     e_n,x
        sta     d_tam,x
        dex
        bpl     :-
        lda     d_hay
        ora     #2
        sta     d_hay
        jmp     nsfe_sig
b_time: lda     #0                      ; al banco 125: 1 KiB como mucho
        ldy     #4
        bne     a_125
b_tlbl: lda     #4                      ; y detrás, 3 KiB menos uno (el 0 del final)
        ldy     #12
a_125:  ldx     e_guarda
        beq     @f
        sty     e_k                     ; páginas
        pha
        lda     #$FA
        jsr     ventana_ini
        pla
        clc
        adc     #>VENTANA
        sta     ns_dst+1
@i:     jsr     byte
        bcs     @f
        jsr     pon1
        lda     ns_dst
        cmp     #$FF                    ; (el último byte de cada página: ¿era la última?)
        bne     @i
        ldx     e_k
        dex
        beq     @f                      ; se queda el último sin escribir
        stx     e_k
        jsr     byte
        bcs     @f
        jsr     pon1
        jmp     @i
@f:     jmp     nsfe_sig
b_nend: jmp     nsfe_fin

; A = el siguiente byte del bloque (e_n = los que quedan). Acarreo = 1 si no quedan o falla la lectura. Conserva Y y no X.
byte:   lda     e_n
        ora     e_n+1
        ora     e_n+2
        ora     e_n+3
        beq     @no
        lda     e_ofs+1                 ; ¿el sector siguiente?
        cmp     #2
        bcc     @ya
        jsr     otro_sec
        bcs     @no
@ya:    clc
        lda     #<sector
        adc     e_ofs
        sta     ns_src
        lda     #>sector
        adc     e_ofs+1
        sta     ns_src+1
        inc     e_ofs
        bne     :+
        inc     e_ofs+1
:       ldx     #0                      ; e_n - 1
:       lda     e_n,x
        bne     :+
        dec     e_n,x
        inx
        bne     :-
:       dec     e_n,x
        ldx     #0
        lda     (ns_src,x)
        clc
        rts
@no:    sec
        rts
; El sector siguiente a `sector` (e_ofs = 0). Conserva Y.
otro_sec:
        tya
        pha
        jsr     avanza_sec
        bcs     @f
        jsr     arch_leer
@f:     pla
        tay
        lda     #0
        sta     e_ofs
        sta     e_ofs+1
        rts
avanza_sec:
        jsr     arch_avanzar
        bcs     @f
        inc     e_sec
        bne     @f
        inc     e_sec+1
        clc
@f:     rts
; Se salta los e_n bytes que quedan del bloque. Acarreo = 1 si falla o se acaba el archivo.
salta:  clc
        lda     e_n
        adc     e_ofs
        sta     e_ofs
        lda     e_n+1
        adc     e_ofs+1
        sta     e_n+1                   ; e_n+1..3 = la posición / 256
        lda     e_n+2
        adc     #0
        sta     e_n+2
        lda     e_n+3
        adc     #0
        sta     e_n+3
        lda     e_n+1                   ; dentro del sector: 0 o 1; lo demás, sectores
        and     #1
        sta     e_ofs+1
        lsr     e_n+3
        ror     e_n+2
        ror     e_n+1
        lda     e_n+1
        ora     e_n+2
        ora     e_n+3
        beq     @no                     ; el mismo sector
@s:     jsr     avanza_sec
        bcs     @f
        lda     e_n+1
        bne     @2
        lda     e_n+2
        bne     @1
        dec     e_n+3
@1:     dec     e_n+2
@2:     dec     e_n+1
        lda     e_n+1
        ora     e_n+2
        ora     e_n+3
        bne     @s
        jmp     arch_leer
@no:    clc
@f:     rts
; Y páginas de la ventana (desde ns_dst, con ns_dst = 0) llenas de X.
llena:  stx     e_y
        sty     e_k
@b:     lda     e_y
        jsr     pon1
        lda     ns_dst
        bne     @b
        dec     e_k
        bne     @b
        rts
; A en (ns_dst), y al siguiente (con el paso al banco siguiente al final de la ventana).
pon1:   ldy     #0
        sta     (ns_dst),y
        inc     ns_dst
        bne     @f
        inc     ns_dst+1
        lda     ns_dst+1
        cmp     #>(VENTANA + $800)
        bne     @f
        lda     #>VENTANA
        sta     ns_dst+1
        inc     ns_ban
        lda     ns_ban
        jsr     pon_ventana
@f:     rts
f_nsfe: .byte   "NSFE"
f_nsf:  .byte   "NESM", $1A
info_a: .byte   8, 9, 10, 11, 12, 13, $7A, $7B, 6, 7
.macro  bloque_ n, d
        .byte   n
        .word   d
.endmacro
bl_nom: bloque_ "INFO", b_info
        bloque_ "BANK", b_bank
        bloque_ "DATA", b_data
        bloque_ "RATE", b_rate
        bloque_ "auth", b_auth
        bloque_ "time", b_time
        bloque_ "tlbl", b_tlbl
        bloque_ "NEND", b_nend
        .byte   0
bl_dir = bl_nom

; Variables: en la zona de trabajo, detrás del sitio de este trozo ($D600 + NSFOVL_SEC sectores)
cab     = $E000                 ; 128 bytes: la cabecera
d_sec   = $E080                 ; sector del archivo donde empiezan los datos (2 bytes)
d_ofs   = $E082                 ; y byte en él (2)
d_tam   = $E084                 ; cuántos son (4)
d_hay   = $E088                 ; NSFe: bit 0 INFO, bit 1 DATA
e_guarda = $E089                ; 1: `time` y `tlbl` al banco 125
e_sec   = $E08A                 ; por dónde va la lectura: sector (2)
e_ofs   = $E08C                 ; y byte (2; 512 = hay que pasar al siguiente)
e_n     = $E08E                 ; bytes que quedan del bloque (4)
e_h     = $E092                 ; largo y nombre del bloque (8)
e_x     = $E09A
e_y     = $E09B
e_k     = $E09C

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
