; unif.s — ROMs en formato UNIF (.unf/.unif): su cabecera iNES equivalente. GPL-3.0-or-later, código propio.
;
; Va en la ranura $83 (EXOVL, con extra_ovl.s; entrada 2, $7016): leer_cabecera (lanzar.s) la llama por el
; trampolín unif_leer de overlay.s cuando el archivo empieza por «UN». Formato UNIF: 32 bytes de cabecera («UNIF», la
; versión y ceros) y bloques: nombre de 4 letras, tamaño de 32 bits (little endian) y los datos. Se usan MAPR (el nombre
; de la placa), PRG0, CHR0, MIRR y BATR; los demás (NAME, READ, DINF, PCK0, TVCI, CTRL...) se saltan.
;
; Con la cabecera del archivo en `sector` (y el archivo abierto en el sector 0) recorre los bloques hacia delante (sin
; leer los datos de la PRG ni de la CHR: solo se pasa por sus sectores), busca la placa en la tabla (unif_placas.inc,
; tools/unif/placas.py: los nombres de Mesen2) y deja en `sector` (bytes 0-15) la cabecera que tendría la misma ROM
; convertida a .nes: iNES, o NES 2.0 si el mapper pasa de 255 o la PRG de 255 bancos. Después leer_cabecera sigue como
; con un .nes. Deja además en ESTADO (lanzar.s) u_es = 1 y dónde empiezan los datos: u_ps/u_pd (PRG: sector del archivo
; y byte dentro de él) y u_cs/u_cd (CHR). La copia la hace mj_ovl.s (mj_inicial, con un trozo de bloque de lanzar.s que
; empieza donde toque: tz).
;
; También los volcados sin cabecera conocidos (1.3.0.72): `crudo`.
;
; No se pueden lanzar (acarreo = 1):
;   - sin MAPR o sin PRG0, con PRG1-PRGF o CHR1-CHRF (la ROM partida en varios bloques), o una placa que no está en la
;     tabla: A = L_NOINES («No es una ROM válida»), con el sector 0 otra vez en `sector`;
;   - PRG que no es múltiplo de 16 KiB o pasa de 4095 bancos, CHR que no es múltiplo de 8 KiB o pasa de 512 KiB, o PRG
;     de más de 512 KiB con CHR (solo el multijuego con CHR-RAM; el 90, hasta 2 MiB de cada): A = L_TAM;
;   - error de la tarjeta: A = L_SD.

        .setcpu "6502"
        .include "os.inc"

        .export unif_ovl
        .import sector, arch_leer, arch_avanzar, arch_reabrir, arch_tam
        .import u_es, u_pd, u_ps, u_cd, u_cs
        .importzp lz_dst

NOM_MAX = 23

        .segment "FDSBSS"
u_pos:  .res 4                  ; el byte del archivo que se lee ahora
u_sec:  .res 2                  ; el sector del archivo que hay en `sector`
u_sec2: .res 1                  ; (su byte alto: los bloques tras una PRG de 32 MiB, la Pocket Games, pasan del 65535)
u_t4:   .res 1
u_fin:  .res 4                  ; el byte tras el bloque actual
u_cc:   .res 4                  ; el nombre del bloque actual
u_len:  .res 4                  ; su tamaño
u_t:    .res 4
u_pl:   .res 4                  ; PRG0: tamaño y posición de los datos
u_pp:   .res 4
u_cl:   .res 4                  ; CHR0
u_cp:   .res 4
u_mir:  .res 1
u_bat:  .res 1
u_hay:  .res 1                  ; bit 0 = PRG0, bit 1 = CHR0, bit 2 = MAPR
u_map:  .res 2
u_p16:  .res 2
u_c8:   .res 1
u_i:    .res 1
u_nom:  .res NOM_MAX + 1

        .segment "EXOVL"
unif_ovl:
        ldx     #3
@f:     lda     sector,x
        cmp     firma,x
        beq     :+
        jmp     crudo                   ; no es UNIF: ¿un volcado sin cabecera?
:
        dex
        bpl     @f
        lda     #0
        ldx     #u_nom + NOM_MAX - u_pos
@z:     sta     u_pos,x                 ; todas las variables a cero
        dex
        bpl     @z
        lda     #32
        sta     u_pos
        ; ---- los bloques
@sig:   sec                             ; ¿quedan 8 bytes en el archivo?
        ldx     #0
        ldy     #4
@r:     lda     arch_tam,x
        sbc     u_pos,x
        sta     u_t,x
        inx
        dey
        bne     @r
        bcc     @fin
        lda     u_t+1
        ora     u_t+2
        ora     u_t+3
        bne     :+
        lda     u_t
        cmp     #8
        bcc     @fin
:       ldx     #0
@cab:   jsr     u_byte
        bcc     :+
        jmp     sd_mal
:
        sta     u_cc,x
        inx
        cpx     #8
        bne     @cab                    ; (u_cc y u_len van seguidos)
        clc                             ; u_fin = u_pos + tamaño
        ldx     #0
        ldy     #4
@s:     lda     u_pos,x
        adc     u_len,x
        sta     u_fin,x
        inx
        dey
        bne     @s
        bcs     @fin                    ; se sale de 4 GiB: el archivo se acabó antes
        lda     u_cc
        cmp     #'M'
        beq     @mapr
        cmp     #'B'
        beq     @batr
        cmp     #'P'
        beq     @prg
        cmp     #'C'
        beq     @chr
@salta: ldx     #3                      ; al siguiente bloque
@ps:    lda     u_fin,x
        sta     u_pos,x
        dex
        bpl     @ps
        bmi     @sig
@fin:   jmp     fin

@batr:  ldx     #n_batr - nombres
        jsr     u_es_cc
        bne     @salta
        jsr     u_dato
        bcc     :+
        jmp     sd_mal
:
        sta     u_bat
        jmp     @salta
@mapr:  ldx     #n_mapr - nombres
        jsr     u_es_cc
        beq     :+
        ldx     #n_mirr - nombres
        jsr     u_es_cc
        bne     @salta
        jsr     u_dato
        bcs     sd_mal
        sta     u_mir
        jmp     @salta
:       lda     #4
        ora     u_hay
        sta     u_hay
@m:     jsr     u_dato
        bcs     sd_mal
        beq     @salta                  ; (fin del nombre o del bloque: 0)
        cmp     #'a'                    ; en mayúsculas
        bcc     :+
        cmp     #'z' + 1
        bcs     :+
        and     #$DF
:       ldx     u_i
        cpx     #NOM_MAX
        bcs     @m                      ; (demasiado largo: no estará en la tabla)
        sta     u_nom,x
        inc     u_i
        bne     @m
@prg:   ldx     #n_prg - nombres
        jsr     u_es_cc3
        bne     @salta
        lda     u_cc+3
        cmp     #'0'
        bne     no_vale                 ; PRG1-PRGF: la ROM en varios bloques
        lda     #1
        ldx     #u_pp - u_t + 3         ; u_pl y u_pp
        bne     @dato
@chr:   ldx     #n_chr - nombres
        jsr     u_es_cc3
        beq     :+
        jmp     @salta
:
        lda     u_cc+3
        cmp     #'0'
        bne     no_vale
        lda     #2
        ldx     #u_cp - u_t + 3         ; u_cl y u_cp
@dato:  ora     u_hay
        sta     u_hay
        ldy     #3
@d:     lda     u_pos,y                 ; posición de los datos
        sta     u_t,x
        lda     u_len,y                 ; y tamaño (4 bytes antes)
        sta     u_t - 4,x
        dex
        dey
        bpl     @d
        jmp     @salta

sd_mal: lda     #L_SD
        sec
        rts

no_vale:
        jsr     arch_reabrir            ; el sector 0 otra vez en `sector` (lanzar mira después si es NSF o FDS)
        jsr     arch_leer
no_ines:
        lda     #L_NOINES
        sec
        rts
muy_grande:
        lda     #L_TAM
        sec
        rts

; ---- con todos los bloques vistos
fin:    lda     u_hay
        and     #5
        cmp     #5
        bne     no_vale                 ; sin MAPR o sin PRG0
        ; PRG: múltiplo de 16 KiB, de 1 a 4095 bancos
        lda     u_pl+3
        cmp     #4
        bcs     muy_grande
        lda     u_pl
        bne     muy_grande
        lda     u_pl+1
        and     #$3F
        bne     muy_grande
        lda     u_pl+1                  ; u_p16 = u_pl >> 14
        asl
        rol     u_p16
        asl
        rol     u_p16
        lda     u_pl+2
        asl
        asl
        ora     u_p16
        sta     u_p16
        lda     u_pl+2
        lsr
        lsr
        lsr
        lsr
        lsr
        lsr
        sta     u_p16+1
        lda     u_pl+3
        asl
        asl
        ora     u_p16+1
        sta     u_p16+1
        cmp     #16
        bcs     muy_grande
        ora     u_p16
        beq     no_vale
        ; CHR: múltiplo de 8 KiB, 512 KiB como mucho (y nada con más de 512 KiB de PRG)
        lda     u_hay
        and     #2
        beq     @chr_ok
        lda     u_cl
        bne     muy_grande
        lda     u_cl+3
        bne     muy_grande
        lda     u_cl+1
        and     #$1F
        bne     muy_grande
        lda     u_cl+2                  ; u_c8 = u_cl >> 13 (como mucho 64)
        cmp     #$20
        bne     @c2
        ldx     u_cl+1                  ; 2 MiB justos: 255 (solo el 90)
        bne     :+
        lda     #255
        sta     u_c8
        bne     @chr_ok
@c2:    bcs     :+
        asl
        asl
        asl
        sta     u_c8
        lda     u_cl+1
        lsr
        lsr
        lsr
        lsr
        lsr
        ora     u_c8
        sta     u_c8
        bne     @chr_ok
:       jmp     muy_grande
@chr_ok:
        ; ---- la placa: sin el prefijo NES-, UNL-, HVC-, BTL- o BMC-
@placa: ldy     #0
        lda     u_nom+3
        cmp     #'-'
        bne     @tabla
        ldx     #0
@pre:   lda     u_nom
        cmp     prefijos,x
        bne     @pre_n
        lda     u_nom+1
        cmp     prefijos+1,x
        bne     @pre_n
        lda     u_nom+2
        cmp     prefijos+2,x
        beq     @pre_si
@pre_n: inx
        inx
        inx
        cpx     #15
        bne     @pre
        beq     @tabla
@pre_si:
        ldy     #4
@tabla: sty     u_i                     ; donde empieza el nombre en u_nom
        lda     #<unif_placas
        sta     lz_dst
        lda     #>unif_placas
        sta     lz_dst+1
@ent:   ldy     #0
        lda     (lz_dst),y
        bne     :+
        jmp     no_vale                 ; no está
:       ldx     u_i
@c:     lda     (lz_dst),y
        and     #$7F
        cmp     u_nom,x
        bne     @otra
        lda     (lz_dst),y
        bmi     @ult
        iny
        inx
        bne     @c
@ult:   lda     u_nom+1,x               ; el nombre tiene que acabar aquí
        beq     @esta
@otra:  lda     (lz_dst),y              ; a la siguiente entrada
        bmi     :+
        iny
        bne     @otra
:       tya
        sec                             ; + la última letra y los dos bytes del mapper
        adc     #2
        clc
        adc     lz_dst
        sta     lz_dst
        bcc     @ent
        inc     lz_dst+1
        bne     @ent
@esta:  iny
        lda     (lz_dst),y
        sta     u_map
        iny
        lda     (lz_dst),y
        sta     u_map+1
        ldx     u_c8                    ; con CHR, más de 512 KiB de PRG o de CHR: solo el 90 (119) y el 176 (115)
        beq     @cab
        cpx     #65
        bcs     @s90
        lda     u_p16+1
        bne     @s90
        lda     u_p16
        cmp     #33
        bcc     @cab
@s90:   lda     u_map+1                 ; (bits 7-4: submapper)
        and     #$0F
        bne     @mg
        lda     u_map
        cmp     #90
        beq     @cab
        cmp     #176
        beq     @cab
        cmp     #215
        beq     @cab
@mg:    jmp     muy_grande
@cab:
        ; ---- dónde empiezan los datos: sector (u_pos >> 9) y byte dentro de él
        ldx     #u_pp - u_t
        jsr     u_sitio
        bcc     :+
        jmp     muy_grande
:
        sta     u_ps
        sty     u_ps+1
        stx     u_pd
        lda     u_t + 1
        sta     u_pd+1
        ldx     #u_cp - u_t
        jsr     u_sitio
        bcc     :+
        jmp     muy_grande
:
        sta     u_cs
        sty     u_cs+1
        stx     u_cd
        lda     u_t + 1
        sta     u_cd+1
        ; ---- la cabecera
        ldx     #15
        lda     #0
@cero:  sta     sector,x
        dex
        cpx     #3
        bne     @cero
@nes:   lda     firma_nes,x
        sta     sector,x
        dex
        bpl     @nes
        lda     u_p16
        sta     sector+4
        lda     u_c8
        sta     sector+5
        lda     u_map                   ; byte 6: mapper 3-0, cuatro pantallas, pila, vertical
        asl
        asl
        asl
        asl
        ldx     u_mir
        cpx     #1
        bne     :+
        ora     #$01
:       cpx     #4
        bne     :+
        ora     #$08
:       ldx     u_bat
        beq     :+
        ora     #$02
:       sta     sector+6
        lda     u_map
        and     #$F0
        sta     sector+7
        lda     u_map+1                 ; NES 2.0 si el mapper o la PRG no caben en iNES
        ora     u_p16+1
        beq     @listo
        lda     sector+7
        ora     #$08
        sta     sector+7
        lda     u_map+1
        sta     sector+8
        lda     u_p16+1
        sta     sector+9
        lda     u_c8
        bne     @listo
        lda     #7                      ; CHR-RAM de 8 KiB
        sta     sector+11
@listo: lda     #1
        sta     u_es
        clc
        rts

; X = u_pp - u_t o u_cp - u_t: la posición (u_t + X, 4 bytes) -> A/Y = sector (posición >> 9, 16 bits), X = byte
; bajo del desplazamiento dentro del sector y u_t+1 = su bit 8. Acarreo = 1 si pasa de 32 MiB.
u_sitio:
        lda     u_t+3,x
        cmp     #2
        bcs     @mal
        lsr                             ; C = bit 0 del byte 3
        lda     u_t+2,x
        ror
        tay                             ; sector, alto
        lda     u_t+1,x
        and     #1
        sta     u_t+1
        lda     u_t+2,x
        lsr                             ; C = bit 0 del byte 2
        lda     u_t+1,x
        ror                             ; sector, bajo
        pha
        lda     u_t,x
        tax
        pla
        clc
        rts
@mal:   sec
        rts

; Z = 1 si u_cc es el nombre de 4 letras de nombres + X (u_es_cc3: solo las 3 primeras).
u_es_cc:
        lda     u_cc+3
        cmp     nombres+3,x
        bne     u_cc_r
u_es_cc3:
        lda     u_cc
        cmp     nombres,x
        bne     u_cc_r
        lda     u_cc+1
        cmp     nombres+1,x
        bne     u_cc_r
        lda     u_cc+2
        cmp     nombres+2,x
u_cc_r: rts

; El siguiente byte del bloque actual (u_pos < u_fin) en A; A = 0 si el bloque se acabó. Acarreo = 1 si falla la
; tarjeta. Z según A.
u_dato:
        ldx     #3
@c:     lda     u_pos,x
        cmp     u_fin,x
        bcc     u_byte                  ; u_pos < u_fin
        bne     @no
        dex
        bpl     @c
@no:    lda     #0                      ; (acarreo = 1: hay que borrarlo)
        clc
        rts

; El byte u_pos del archivo en A (y u_pos + 1). Solo hacia delante: si el sector es otro, avanza hasta él y lo lee.
; Acarreo = 1 si falla. No toca X ni Y. Z según A. Usa u_t.
u_byte:
        txa
        pha
        tya
        pha
        lda     u_pos+3                 ; sector = u_pos >> 9 (24 bits: u_t+2, u_t+3, u_t4)
        lsr
        sta     u_t4
        lda     u_pos+2
        ror
        sta     u_t+3
        lda     u_pos+1
        ror
        sta     u_t+2
        cmp     u_sec
        bne     @av
        lda     u_t+3
        cmp     u_sec+1
        bne     @av
        lda     u_t4
        cmp     u_sec2
        beq     @leer
@av:    lda     u_sec
        cmp     u_t+2
        bne     :+
        lda     u_sec+1
        cmp     u_t+3
        bne     :+
        lda     u_sec2
        cmp     u_t4
        beq     @ya
:       jsr     arch_avanzar
        bcs     @mal
        inc     u_sec
        bne     @av
        inc     u_sec+1
        bne     @av
        inc     u_sec2
        jmp     @av
@ya:    jsr     arch_leer
        bcs     @mal
@leer:  ldx     u_pos
        lda     u_pos+1
        lsr
        lda     sector,x
        bcc     :+
        lda     sector+256,x
:       sta     u_t
        inc     u_pos
        bne     :+
        inc     u_pos+1
        bne     :+
        inc     u_pos+2
        bne     :+
        inc     u_pos+3
:       pla
        tay
        pla
        tax
        lda     u_t
        clc
        rts
@mal:   pla
        tay
        pla
        tax
        sec
        rts

; ---------------------------------------------------------------------------------------------------- volcados sin cabecera
; Un .nes que es solo la ROM (sin los 16 bytes de iNES). Solo se admiten los de la tabla: por el tamaño justo del archivo
; y ocho bytes de su primer sector. Deja en `sector` la cabecera que le falta y, como con un UNIF (u_es = 1), dónde
; empiezan la PRG (el byte 0) y la CHR. A = L_NOINES si no es ninguno.
CR_N = 16                               ; bytes por entrada
crudo:  lda     arch_tam
        ora     arch_tam+3
        bne     @no
        tax
@e:     lda     arch_tam+1
        cmp     crudos,x
        bne     @otro
        lda     arch_tam+2
        cmp     crudos+1,x
        bne     @otro
        stx     u_i
        ldy     crudos+2,x
        lda     #8
        sta     u_t
@b:     lda     sector,y
        cmp     crudos+3,x
        bne     @otro_i
        iny
        inx
        dec     u_t
        bne     @b
        ldy     #0                      ; es este: la cabecera
        ldx     u_i
@c:     lda     firma_cr,y
        sta     sector,y
        lda     crudos+11,x
        sta     sector+4,y
        lda     #0
        sta     sector+8,y
        sta     sector+12,y
        inx
        iny
        cpy     #4
        bne     @c
        sta     u_ps
        sta     u_ps+1
        sta     u_pd
        sta     u_pd+1
        sta     u_cs+1
        sta     u_cd
        sta     u_cd+1
        lda     crudos+11,x             ; (X = la entrada + 4)
        sta     u_cs
        lda     #1
        sta     u_es
        clc
        rts
@otro_i:
        ldx     u_i
@otro:  txa
        clc
        adc     #CR_N
        tax
        cpx     #crudos_fin - crudos
        bne     @e
@no:    jmp     no_ines

; tamaño / 256 (2), dónde se mira (1), los ocho bytes, bytes 4-7 de la cabecera, sector de la CHR
crudos: .byte   $00,$02, $26, $4C,$5C,$80,$85,$38,$A5,$35,$09, 4, 8, $F0,$40, 128      ; AV Super Real Pachinko: 79
        .byte   $60,$00, $00, $07,$03,$0F,$04,$FF,$08,$60,$A2, 1, 0, $00,$00, 32       ; Wild Ball: NROM-128, CHR-RAM
crudos_fin:

firma:      .byte "UNIF"
firma_cr:
firma_nes:  .byte "NES", $1A
prefijos:   .byte "NESUNLHVCBTLBMC"
nombres:
n_mapr:     .byte "MAPR"
n_mirr:     .byte "MIRR"
n_batr:     .byte "BATR"
n_prg:      .byte "PRG0"
n_chr:      .byte "CHR0"

        .include "unif_placas.inc"
