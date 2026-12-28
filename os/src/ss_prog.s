; ss_prog.s — save states (docs/save-states-diseno.md, fase 4b): los programas de la M4K con que se repone un juego.
; GPL-3.0-or-later, código propio.
;
; Va en el overlay 4 (segmento SSOVL, con ss.s): al lanzar, ss_res.s lo lee de la tarjeta al banco 8 ($7000), donde se
; queda mientras dura el juego. El residente (ss_res.s) lo llama en el modo SS con el banco 8 en la ventana: aquí no se cambia
; la ventana ni se usa la SD.
;
;   prog_poner    los programas PREVIOS (salen del modo SS, escriben en el mapper y vuelven a entrar; los que hagan falta) y el
;                 de SALIDA, que queda montado en SS_SALIDA: los registros del mapper, A, X, Y y el salto al NMI del juego. Lo del
;                 mapper, solo al restaurar la zona B: con la A no ha cambiado.
;                 Antes, la EEPROM del Bandai (eep_poner).
;   prog_fuente   la fuente a la tabla de patrones $0000, para los juegos con 512 KiB de CHR-ROM (ss_res.s, prestada).
;   prog_exram    al capturar: la ExRAM del MMC5 o la EEPROM del Bandai a la RAM de la consola ($0300-$06FF).
;
; Las tablas (ss_tablas.inc) salen de tools/bios/ss_mapas.py, que explica su codificación.

        .import obj, r_reg, pon_mapa, m_i, m_pad, m_nuevo, e_lo, e_hi, e_modo, ss_especial
        .import fuente, prestada, lang_sector, idioma_cargado
        .export prog_poner, prog_exram, prog_fuente, prog_final
        .import l_grande, r_banco8, poner_banco, copiar, cp_db, cp_dp

O_MAP     = obj + 80            ; los 16 bytes del mapper que se reponen
PREVIO_MAX = SS_APU - 4 - 30    ; un previo se cierra al pasar de aquí: el trozo más largo mide 29 bytes y el cierre, 4

prog_poner:
        jsr     pp_ini
        lda     r_reg+9                 ; la tabla del mapper
        ldx     #SS_MAPAS_N - 1
@m:     cmp     ss_mapas_num,x
        beq     @si
        dex
        bpl     @m
        lda     #<SS_TABLA              ; no está: es de las del overlay 2, que ss.s dejó en el banco 8 al lanzar
        sta     sd_ptr
        lda     #>SS_TABLA
        bne     @hi
@si:    lda     ss_mapas_lo,x
        sta     sd_ptr
        lda     ss_mapas_hi,x
@hi:    sta     sd_ptr+1
        jsr     lee
        sta     ss_especial
        lda     pon_mapa
        beq     @fin
        jsr     eep_poner
        lda     #0
        sta     e_modo
        jsr     interpreta              ; los previos
        jsr     vaciar
        inc     e_modo
        jsr     interpreta              ; la salida
        lda     ss_especial
        cmp     #1
        bne     :+
        jsr     esp_mmc1
:       cmp     #2
        bne     @fin
        jsr     esp_mmc3
@fin:   ldy     #salida_fin_n - 1       ; el final
@t:     lda     salida_fin,y
        sta     (pp),y
        dey
        bpl     @t
        ldx     #2
@axy:   lda     obj,x
        sta     SS_A,x
        dex
        bpl     @axy
        rts
salida_fin:
        ldy     SS_Y
        ldx     SS_X
        lda     SS_A
        jmp     ($FFFA)
salida_fin_n = * - salida_fin

pp_ini: lda     #<SS_LISTA
        sta     pp
        lda     #>SS_LISTA
        sta     pp+1
        rts

; El byte siguiente de la tabla, con sus banderas. Y = el byte.
lee:    ldy     #0
        lda     (sd_ptr),y
        inc     sd_ptr
        bne     :+
        inc     sd_ptr+1
:       tay
        rts

; Cierra el previo que hay en la M4K, si tiene algo, y lo corre.
vaciar: lda     pp
        cmp     #<SS_LISTA
        beq     @r
        ldy     #3
:       lda     previo_fin,y
        sta     (pp),y
        dey
        bpl     :-
        jsr     SS_SALIDA               ; (sta SS_SALE, lo suyo, sta SS_ENTRA y rts)
        jmp     pp_ini
@r:     rts
previo_fin:
        sta     SS_ENTRA
        rts

; ---- una tabla, hasta su $FF
interpreta:
        lda     e_modo                  ; en los previos, sitio para la entrada más larga
        bne     :+
        lda     pp
        cmp     #<PREVIO_MAX
        bcc     :+
        jsr     vaciar
:       jsr     lee
        cmp     #$FF
        beq     @r
        cmp     #1
        beq     @esp
        sta     e_hi
        jsr     lee
        sta     e_lo                    ; (en una condición, la máscara)
        jsr     lee
        ldx     e_hi
        bne     @w
        lda     O_MAP,y                 ; condición: si (byte & máscara) = 0, salta la escritura siguiente
        and     e_lo
        bne     interpreta
        jsr     lee
        jsr     lee
        jsr     lee
        bpl     interpreta
        jsr     lee
        jmp     interpreta
@r:     rts
@esp:   jsr     lee
        dey
        beq     @n163
        dey
        beq     @fds
        dey
        beq     @exram
        lda     obj+7                   ; 4: $2000 con el tamaño de los sprites y sin NMI (el MMC5 lo espía)
        and     #$7F
        ldx     #$20
        stx     e_hi
        ldx     #0
        stx     e_lo
        jsr     escritura
        jmp     interpreta
@n163:  jsr     esp_n163
        jmp     interpreta
@fds:   jsr     esp_fds
        jmp     interpreta
@exram: ldx     #exram_pone - plantillas
        lda     #29
        jsr     plantilla
        jmp     interpreta

@w:     cmp     #$80
        bcs     @ext
        and     #$0F                    ; el byte (bits 3-0) >> n (bits 6-4)
        tax
        lda     O_MAP,x
        sta     m_pad
        tya
        lsr
        lsr
        lsr
        lsr
        tay
        beq     @b
:       lsr     m_pad
        dey
        bne     :-
@b:     lda     m_pad
@esc:   jsr     escritura
        jmp     interpreta
@ext:   and     #$0F
        pha
        jsr     lee
        sta     m_i
        pla
        beq     @k                      ; $80: constante
        tax
        dex
        beq     @s                      ; $81: la copia
        dex
        beq     @o                      ; $82: byte | dirección baja, en dirección alta:00
        dex
        beq     @sec
        dex
        beq     @par
        dex
        beq     :+
        jmp     @seg
:       ldy     m_i                     ; $85: el byte j en la dirección | los bytes i e i + 1
        lda     O_MAP,y
        ora     e_lo
        sta     e_lo
        lda     O_MAP+1,y
        ora     e_hi
        sta     e_hi
        jsr     lee
        lda     O_MAP,y
        jmp     @esc
@sec:   jsr     lee                     ; $83: n bytes seguidos de la copia
        sta     m_nuevo
        jsr     lee                     ; (0: siempre a la misma dirección)
        pha
        ldx     #pl_sec - plantillas
        lda     #13
        jsr     plantilla
        pla
        beq     :+
        lda     #$9D                    ; sta abs,x
        sta     SS_SALIDA + 5 - 13,x
:       lda     m_i
        sta     SS_SALIDA + 3 - 13,x
        lda     e_lo
        sta     SS_SALIDA + 6 - 13,x
        lda     e_hi
        sta     SS_SALIDA + 7 - 13,x
        lda     m_nuevo
        sta     SS_SALIDA + 10 - 13,x
        jmp     interpreta
@k:     lda     m_i
        jmp     @esc
@s:     ldy     m_i
        lda     SS_SONDEO,y
        jmp     @esc
@o:     ldy     m_i
        lda     O_MAP,y
        ora     e_lo
        ldy     #0
        sty     e_lo
        jmp     @esc
@par:   ldx     #pl_par - plantillas       ; $84: parejas índice y dato (el puerto FM del VRC7)
        lda     #16
        jsr     plantilla
        lda     m_i
        sta     SS_SALIDA + 1 - 16,x
        lda     e_lo
        sta     SS_SALIDA + 3 - 16,x
        ora     #$20
        sta     SS_SALIDA + 9 - 16,x
        lda     e_hi
        sta     SS_SALIDA + 4 - 16,x
        sta     SS_SALIDA + 10 - 16,x
        jsr     lee                     ; lo: la base es lo - i0
        sec
        sbc     m_i
        sta     SS_SALIDA + 6 - 16,x
        jsr     lee                     ; n: hasta i0 + n
        clc
        adc     m_i
        sta     SS_SALIDA + 13 - 16,x
        jmp     interpreta

@seg:   jsr     lee                     ; $86: n seguidos, en direcciones seguidas: de los exportados (0-15) o de la copia
        sta     m_nuevo
@sg:    ldx     m_i
        lda     O_MAP,x
        cpx     #16
        bcc     :+
        lda     SS_SONDEO,x
:       jsr     escritura
        inc     e_lo
        inc     m_i
        dec     m_nuevo
        bne     @sg
        jmp     interpreta
; Copia A bytes de plantillas + X a (pp), que avanza. Deja X = pp (bajo): lo copiado está en SS_SALIDA + X - A.
plantilla:
        sta     m_pad
        ldy     #0
:       lda     plantillas,x
        sta     (pp),y
        inx
        iny
        cpy     m_pad
        bne     :-
        tya
        clc
        adc     pp
        sta     pp
        tax
        rts

plantillas:
pl_sec: ldx     #0                      ; los $00 y las direcciones se ponen después
:       lda     SS_SONDEO,x
        sta     $4800
        inx
        cpx     #0
        bne     :-
pl_par: ldx     #0
:       stx     $9010
        lda     SS_SONDEO,x
        sta     $9030
        inx
        cpx     #0
        bne     :-
n163_lee:
        ldx     #0
:       lda     $4800
        dex
        bne     :-
fds_tope:
        ldx     #0
:       sta     $4088
        dex
        bne     :-
fds_tabla:
        ldx     #0
        ldy     #32
:       lda     SS_SONDEO + $80,x
        sta     $4088
        inx
        txa
        and     #31
        tax
        dey
        bne     :-
exram_pone:
        ldx     #0
:       lda     $0300,x
        sta     $5C00,x
        lda     $0400,x
        sta     $5D00,x
        lda     $0500,x
        sta     $5E00,x
        lda     $0600,x
        sta     $5F00,x
        inx
        bne     :-
exram_saca:
        ldx     #0
:       lda     $5C00,x
        sta     $0300,x
        lda     $5D00,x
        sta     $0400,x
        lda     $5E00,x
        sta     $0500,x
        lda     $5F00,x
        sta     $0600,x
        inx
        bne     :-
EXRAM_PONE_N = exram_saca - exram_pone
        .assert exram_saca - plantillas < 256, error, "plantillas: el desplazamiento no cabe en X"
        .assert pl_par - pl_sec = 13 .and n163_lee - pl_par = 16 .and fds_tope - n163_lee = 8 .and fds_tabla - fds_tope = 8, error
        .assert exram_pone - fds_tabla = 18 .and EXRAM_PONE_N = 29 .and * - exram_saca = 29, error

; Namco 163: con el autoincremento, la posición de la RAM interna no se puede escribir junto a la que hay en $F800: se llega
; a ella con lecturas de $4800.
esp_n163:
        lda     O_MAP+3
        bpl     @r
        lda     O_MAP+4
        sec
        sbc     O_MAP+3
        and     #$7F
        beq     @r
        pha
        ldx     #n163_lee - plantillas
        lda     #8
        jsr     plantilla
        pla
        sta     SS_SALIDA + 1 - 8,x
@r:     rts

; FDS: la tabla del modulador se escribe por $4088, que avanza sola: primero hasta el paso que tenía al guardar (el de ahora se
; lee con el chip ya parado: por eso se corre antes lo pendiente) y luego la vuelta entera, que acaba en el mismo.
esp_fds:
        jsr     vaciar
        lda     O_MAP+12
        sec
        sbc     SS_MAP2+4
        lsr
        and     #31
        beq     :+
        pha
        ldx     #fds_tope - plantillas
        lda     #8
        jsr     plantilla
        pla
        sta     SS_SALIDA + 1 - 8,x
:       ldx     #fds_tabla - plantillas
        lda     #18
        jsr     plantilla
        lda     O_MAP+12
        lsr
        and     #31
        sta     SS_SALIDA + 1 - 18,x
        rts

; MMC5, al capturar: la ExRAM a $0300-$06FF, con el modo 2 (el único en que se lee y se escribe) y luego el del juego.
; La fuente en la CHR del juego, en el color 1 (plano 0): los glifos $20-$7F de la ROM del OS y, de la mitad alta, los que usan los
; textos de los save states (ss_glifos.inc). Los demás tiles no salen en pantalla. Pantalla apagada.
prog_fuente:
        jsr     prestada                ; (los demás juegos la ven en el banco 127)
        beq     @r
        sta     SS_CTL                  ; prestada, hasta que restaurar la reponga
        lda     #$02                    ; tile $20
        sta     PPUADDR
        lda     #$00
        sta     PPUADDR
        lda     #<fuente
        sta     pp
        lda     #>fuente
        sta     pp+1
        ldx     #96
@t:     ldy     #0
@g:     lda     (pp),y
        sta     PPUDATA
        iny
        cpy     #8
        bne     @g
        jsr     @ceros
        lda     pp
        clc
        adc     #8
        sta     pp
        bcc     :+
        inc     pp+1
:       dex
        bne     @t
        lda     #<(ss_glifos + 1)
        sta     pp
        lda     #>(ss_glifos + 1)
        sta     pp+1
        ldx     ss_glifos               ; de la mitad alta, el código (su sitio en la PPU: código x 16) y los 8 bytes de cada uno
@a:     ldy     #0
        lda     (pp),y
        lsr
        lsr
        lsr
        lsr
        sta     PPUADDR
        lda     (pp),y
        asl
        asl
        asl
        asl
        sta     PPUADDR
@b:     iny
        lda     (pp),y
        sta     PPUDATA
        cpy     #8
        bne     @b
        jsr     @ceros
        lda     pp
        clc
        adc     #9
        sta     pp
        bcc     :+
        inc     pp+1
:       dex
        bne     @a
@r:     rts
@ceros: lda     #0
        ldy     #8
@z:     sta     PPUDATA
        dey
        bne     @z
        rts
        .include "ss_glifos.inc"
        .assert SS_GLI_MAX > 256 .and SS_GLI_MAX <= 512, error, "ss_glifos: prog_glifos copia entre 257 y 512 bytes"

; Al lanzar (ss_res.s, r_programas): los glifos del idioma del menú, de EDFC/LANG.BIN, encima de los del inglés.
; Lo último al lanzar (desde r_programas): los glifos y, en una ROM grande, el banco 8 entero al 4, que esos juegos no usan: las
; paradas cargan ahí el overlay del multijuego, y el residente trabaja con la copia.
prog_final:
        jsr     prog_glifos
        lda     l_grande
        beq     @r
        lda     #4
        sta     r_banco8 + 1
        sta     cp_db
        ldx     #$60
        stx     cp_dp
        ldy     #32
        lda     #8
        jsr     copiar                  ; (vuelve con el banco 4 en la ventana: ya es igual)
        lda     #8
        jmp     poner_banco
@r:     rts
prog_glifos:
        lda     idioma_cargado
        beq     @r
        cmp     #IDIOMAS
        bcs     @r
        adc     #LG_GLI                 ; (acarreo = 0)
        jsr     lang_sector
        bcs     @mal
        ldx     #0
@c:     lda     sector,x
        sta     ss_glifos,x
        inx
        bne     @c
@d:     lda     sector + 256,x
        sta     ss_glifos + 256,x
        inx
        cpx     #SS_GLI_MAX - 256
        bne     @d
@r:     rts
@mal:   lda     #0
        sta     fat_error
        rts

prog_exram:
        lda     r_reg+9
        cmp     #5
        bne     eep_sacar
        jsr     pp_ini
        lda     #$51
        sta     e_hi
        lda     #$04
        sta     e_lo
        lda     #2
        jsr     escritura
        ldx     #exram_saca - plantillas
        lda     #29
        jsr     plantilla
        lda     SS_SONDEO + $44         ; (la copia de $5104)
        jsr     escritura
        jmp     vaciar

; Las EEPROM del Bandai (16, 157 y 159). En el modo SS la FPGA da su ventana (mapper_bandaifcg.v): $5400 la principal,
; $5500 la del cartucho, $5580-$55BF se lee $A5 y $55C0-$55CF el protocolo, por si se guardó a mitad de una transferencia.
; Los 512 bytes van tal cual al bloque; los $A5 dicen al cargar que están (un estado de la versión anterior no los lleva,
; y entonces la EEPROM se queda como está).
EEP     = $5400
EEP_BUF = $0300
es_eep: lda     r_reg+9                 ; Z = 1: mapper con EEPROM
        cmp     #16
        beq     @r
        cmp     #157
        beq     @r
        cmp     #159
@r:     rts
eep_sacar:
        jsr     es_eep
        bne     eep_r
        ldx     #0
@c:     lda     EEP,x
        sta     EEP_BUF,x
        lda     EEP+$100,x
        sta     EEP_BUF+$100,x
        inx
        bne     @c
eep_r:  rts
eep_poner:
        jsr     es_eep
        bne     eep_r
        ldx     #$3F
@f:     lda     EEP_BUF+$180,x
        cmp     #$A5
        bne     eep_r
        dex
        bpl     @f
        inx                             ; (0; el protocolo, al final)
@p:     lda     EEP_BUF,x
        sta     EEP,x
        lda     EEP_BUF+$100,x
        sta     EEP+$100,x
        inx
        bne     @p
        rts

; ---- lo especial de la salida
esp_mmc1:
        lda     #$80                    ; reinicia el serie
        sta     e_hi
        lda     #0
        sta     e_lo
        lda     #$80
        jsr     escritura
        ldx     #0                      ; control, CHR 0, CHR 1, PRG: cinco bits a $8000, $A000, $C000, $E000
@m1:    stx     m_i
        lda     mmc1_dir,x
        sta     e_hi
        lda     O_MAP,x
        ldy     #5
        jsr     bits
        ldx     m_i
        inx
        cpx     #4
        bne     @m1
        lda     #$80                    ; los bits que ya tenía el serie: en shift[4 : 5 - cuenta], el primero el más bajo
        sta     e_hi
        lda     O_MAP+5
        and     #7
        beq     bits_r
        cmp     #5
        bcs     bits_r
        tay
        sta     m_nuevo                 ; cuenta
        lda     O_MAP+4
        ldx     #5                      ; desplazar a la derecha 5 - cuenta
@d:     cpx     m_nuevo
        beq     bits
        lsr
        dex
        bne     @d
; Y bits de A, el bajo primero, a (e_hi:e_lo). Vuelve con A = 0.
bits:   sta     m_pad
        sty     m_nuevo
:       lda     m_pad
        and     #1
        jsr     escritura
        lsr     m_pad
        dec     m_nuevo
        bne     :-
bits_r: lda     #0
        rts

esp_mmc3:
        ldx     #0                      ; R0-R7: $8000 = (lo que había) & $E0 | i, $8001 = Ri
@m3:    stx     m_i
        lda     #$80
        sta     e_hi
        lda     #0
        sta     e_lo
        lda     O_MAP+8
        and     #$E0
        ora     m_i
        jsr     escritura
        inc     e_lo
        ldx     m_i
        lda     O_MAP,x
        jsr     escritura
        ldx     m_i
        inx
        cpx     #8
        bne     @m3
        ldx     #0                      ; $8000, $A000, $A001, $C000 (latch), $C001 (recarga), $E000/$E001
@m3b:   stx     m_i
        lda     mmc3_hi,x
        sta     e_hi
        lda     mmc3_lo,x
        sta     e_lo
        ldy     mmc3_src,x
        lda     O_MAP,y
        jsr     escritura
        ldx     m_i
        inx
        cpx     #5
        bne     @m3b
        lda     #$E0
        sta     e_hi
        lda     O_MAP+12
        and     #1
        sta     e_lo
        ; (sigue en escritura)

; «lda #A / sta e_hi:e_lo» en (pp), que avanza. No toca X.
escritura:
        ldy     #1
        sta     (pp),y
        dey
        lda     #$A9                    ; lda #
        sta     (pp),y
        ldy     #2
        lda     #$8D                    ; sta abs
        sta     (pp),y
        iny
        lda     e_lo
        sta     (pp),y
        iny
        lda     e_hi
        sta     (pp),y
        lda     pp
        clc
        adc     #5
        sta     pp
        rts

mmc1_dir: .byte $80, $A0, $C0, $E0
mmc3_hi:  .byte $80, $A0, $A0, $C0, $C0
mmc3_lo:  .byte $00, $00, $01, $00, $01
mmc3_src: .byte 8, 9, 10, 11, 11
