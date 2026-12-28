; pg.s — ROM de prueba de las ROM grandes y sus save states en la consola. GPL-3.0-or-later, código propio.
; Se ensambla con MAPA = 5 (MMC5 de 1 MiB, 117.RBF) o MAPA = 53 (menú de 32 KiB + 8 juegos de 128 KiB, 113.RBF).
; Los 16 KiB de $C000-$FFFF son iguales en todos los bancos; en $8000-$BFFF, el byte i de la página p del banco b vale
; b + 7p + i (hacer.py). Cada segundo cambia de banco y compara un byte de cada una de las 64 páginas.
;   Izquierda/Derecha: ZONA (color, tono, barra y PRG-RAM)   A: parar o seguir los cambios de banco   B: un cambio
;   En el 53, primero el menú: Izquierda/Derecha elige el juego y A entra (después solo un RESET cambia de juego).
; Al cargar un save state vuelven la zona, el banco, los pasos, el color, el tono y la barra; FALLOS y RAM siguen en 0.

vueltas = $10
pad     = $11
nmis    = $12
leido   = $13           ; el banco que contesta
banco   = $14           ; el que se pide
auto    = $15           ; 1 = cambia solo
zona    = $16
fallos  = $17           ; 2 bytes
pasos   = $19           ; 2 bytes
fallram = $1B
cuenta  = $1C
antes   = $1D
nuevas  = $1E
pinta   = $1F           ; 1 = la NMI escribe
barra   = $20           ; 1 = hay que pintar la barra
menu    = $21           ; 1 = en el menú del 53
ptr     = $22
tmp     = $24
desp    = $25
suma    = $26

        .segment "CODE"
inicio: sei
        cld
        ldx     #$FF
        txs
        inx
        stx     $2000
        stx     $2001
        stx     $4015
        lda     #$40
        sta     $4017
:       bit     $2002
        bpl     :-
        txa
:       sta     $00,x
        inx
        bne     :-
:       bit     $2002
        bpl     :-
.if MAPA = 5
        stx     $5101                   ; CHR en bancos de 8 KiB
        stx     $5104
        lda     #$44
        sta     $5105
        stx     $5127
        lda     #2                      ; PRG-RAM con permiso de escritura
        sta     $5102
        lda     #1
        sta     $5103
.else
        lda     #<fuente                ; CHR-RAM: la fuente
        sta     ptr
        lda     #>fuente
        sta     ptr+1
        stx     $2006
        stx     $2006
        ldx     #32
        ldy     #0
:       lda     (ptr),y
        sta     $2007
        iny
        bne     :-
        inc     ptr+1
        dex
        bne     :-
.endif
        lda     #$20                    ; pantalla en blanco
        sta     $2006
        lda     #0
        sta     $2006
        ldx     #4
        ldy     #0
        lda     #' '
:       cpx     #1
        bne     :+
        cpy     #$C0
        bcc     :+
        lda     #0
:       sta     $2007
        iny
        bne     :--
        dex
        bne     :--
        ldy     #0                      ; los textos: dirección, letras, 0; $FF al final
@t:     lda     textos,y
        cmp     #$FF
        beq     @fin
        sta     $2006
        iny
        lda     textos,y
        sta     $2006
        iny
@c:     lda     textos,y
        iny
        cmp     #0
        beq     @t
        sta     $2007
        bne     @c
@fin:   lda     #$3F
        sta     $2006
        lda     #0
        sta     $2006
        ldx     #0
:       lda     #$0F
        sta     $2007
        lda     #$30
        sta     $2007
        sta     $2007
        sta     $2007
        inx
        cpx     #8
        bne     :-
        lda     #1
        sta     $4015
        lda     #$B3
        sta     $4000
        lda     #8
        sta     $4001
        jsr     poner_zona
        lda     #1
        sta     auto
        sta     pinta
.if MAPA = 53
        sta     menu
.else
        lda     #$FF
        sta     leido                   ; el primer banco se pone siempre
.endif
        lda     #$80
        sta     $2000

bucle:  lda     nmis                    ; una vuelta por fotograma
:       cmp     nmis
        beq     :-
        inc     vueltas
        lda     pad                     ; botones recién pulsados (con Start o Select, ninguno: son las teclas del cartucho)
        tax
        eor     antes
        stx     antes
        and     antes
        sta     nuevas
        txa
        and     #$30
        beq     :+
        lda     #0
        sta     nuevas
:
.if MAPA = 53
        lda     menu
        beq     @juego
        lda     nuevas
        lsr
        bcc     :+
        lda     banco
        adc     #7
        and     #$38
        sta     banco
:       lda     nuevas
        and     #2
        beq     :+
        lda     banco
        sec
        sbc     #8
        and     #$38
        sta     banco
:       lda     nuevas
        bpl     bucle
        lda     #0
        sta     menu
        lda     #$FF
        sta     leido
        bne     @cambio
@juego:
.endif
        lda     nuevas
        and     #3
        beq     @sinz
        lsr                             ; Derecha: +1; Izquierda: -1
        lda     #1
        bcs     :+
        lda     #$FF
:       clc
        adc     zona
        and     #7
        sta     zona
        jsr     poner_zona
@sinz:  bit     nuevas
        bpl     :+
        lda     auto
        eor     #1
        sta     auto
:       bit     nuevas
        bvs     @otro
        lda     auto
        beq     @cambio
        inc     cuenta
        lda     cuenta
        cmp     #60
        bcc     @cambio
@otro:  lda     #0
        sta     cuenta
.if MAPA = 53
        lda     banco                   ; los bancos 0-6 del juego
        and     #7
        clc
        adc     #3
        cmp     #7
        bcc     :+
        sbc     #7
:       sta     tmp
        lda     banco
        and     #$38
        ora     tmp
.else
        lda     banco                   ; x5 + 3: pasa por los 32
        asl
        asl
        adc     banco
        adc     #3
        and     #31
.endif
        sta     banco
@cambio: lda    banco
        cmp     leido
        beq     @igual
        jsr     poner_banco
        jsr     comprobar
@igual: jmp     bucle

; El banco `banco` en $8000.
poner_banco:
.if MAPA = 5
        lda     banco
        asl
        asl
        sta     tmp
        ora     #$80
        sta     $5117
        jmp     poner_chr
.else
        lda     banco
        lsr
        lsr
        lsr
        ora     #16
        sta     $6000
        lda     banco
        and     #7
        sta     $8000
        rts
.endif

; Un byte de cada página, y la PRG-RAM.
comprobar:
        inc     pasos
        bne     :+
        inc     pasos+1
:       lda     $8000
        sta     tmp
        lda     #0
        sta     ptr
        lda     #$80
        sta     ptr+1
        lda     pasos
        sta     desp
        clc
        adc     banco
        sta     suma
        ldy     desp
        ldx     #64
@p:     lda     (ptr),y
        cmp     suma
        beq     :+
        inc     fallos
        bne     :+
        inc     fallos+1
:       lda     suma
        clc
        adc     #7
        sta     suma
        inc     ptr+1
        dex
        bne     @p
        lda     tmp
        sta     leido
        cmp     banco                   ; si contesta otro, se apunta y se sigue
        beq     ram
        inc     fallos
        lda     banco
        sta     leido
ram:
.if MAPA = 5
        ldx     #3                      ; los 4 bancos de 8 KiB: la marca de la zona
@r:     stx     $5113
        txa
        ora     #$50
        eor     zona
        cmp     $6100
        bne     @mal
        cmp     $7F00
        beq     @bien
@mal:   inc     fallram
@bien:  dex
        bpl     @r
        inx
        stx     $5113
.endif
        rts

; Color, tono, barra y marcas de la PRG-RAM según la zona.
poner_zona:
        ldx     zona
        lda     tonos,x
        sta     $4002
        lda     #1
        sta     $4003
        sta     barra
.if MAPA = 5
        ldx     #3
:       stx     $5113
        txa
        ora     #$50
        eor     zona
        sta     $6100
        sta     $7F00
        dex
        bpl     :-
        inx
        stx     $5113
        lda     banco
        asl
        asl
        sta     tmp
poner_chr:
        lda     zona                    ; CHR: 4 x banco + zona
        and     #3
        ora     tmp
        sta     $5127
.endif
        rts

nmi:    pha
        txa
        pha
        tya
        pha
        lda     #1
        sta     $4016
        lda     #0
        sta     $4016
        ldx     #8
:       lda     $4016
        lsr
        rol     pad
        dex
        bne     :-
        inc     nmis
        lda     pinta
        bne     :+
        jmp     @no
:       bit     $2002
        lda     #$3F
        sta     $2006
        stx     $2006
        ldx     zona
        lda     colores,x
        sta     $2007
        ldx     #$D0                    ; zona
        lda     zona
        jsr     dato
        lda     menu
        beq     :+
        lda     banco                   ; en el menú, el juego
        lsr
        lsr
        lsr
        ldx     #$10
        jsr     dato1
        jmp     @fin
:       lda     banco
        ldx     #$10
        jsr     dato1
        lda     fallos+1
        ldx     #$50
        jsr     dato1
        lda     fallos
        jsr     hex
        lda     pasos+1
        ldx     #$90
        jsr     dato1
        lda     pasos
        jsr     hex
.if MAPA = 5
        lda     fallram
        ldx     #$D0
        jsr     dato1
        lda     #$22                    ; el número que dibuja el propio banco de CHR
        sta     $2006
        lda     #$10
        sta     $2006
        lda     #1
        sta     $2007
        lda     #2
        sta     $2007
.endif
        lda     barra
        beq     @fin
        lda     #$22                    ; la barra: solo al cambiar de zona
        sta     $2006
        lda     #$84
        sta     $2006
        ldx     #0
        stx     barra
:       lda     #'-'
        cpx     zona
        beq     :+
        bcs     :++
:       lda     #'#'
:       sta     $2007
        inx
        cpx     #8
        bne     :---
@fin:   lda     #0
        sta     $2005
        sta     $2005
        lda     #$80
        sta     $2000
        lda     #$0A
        sta     $2001
@no:    pla
        tay
        pla
        tax
        pla
irq:    rti

; A en hexadecimal en $20xx (dato) o $21xx (dato1), xx = X.
dato:   ldy     #$20
        bne     :+
dato1:  ldy     #$21
:       sty     $2006
        stx     $2006
hex:    pha
        lsr
        lsr
        lsr
        lsr
        tax
        lda     cifras,x
        sta     $2007
        pla
        and     #15
        tax
        lda     cifras,x
        sta     $2007
        rts

cifras: .byte   "0123456789ABCDEF"
tonos:  .byte   $AC,$7C,$53,$3F,$1C,$FD,$E2,$D2
colores: .byte  $01,$06,$0A,$04,$17,$0C,$13,$00
textos:
.if MAPA = 5
        .byte   $20,$84,"MMC5 1 MIB - 117.RBF",0
        .byte   $21,$04,"BANCO",0
        .byte   $21,$C4,"FALLOS RAM",0
        .byte   $22,$04,"CHR",0
.else
        .byte   $20,$84,"MAPPER 53 - 113.RBF",0
        .byte   $21,$04,"JUEGO/BANCO",0
        .byte   $23,$04,"MENU: IZQ/DER ELIGE, A ENTRA",0
.endif
        .byte   $20,$C4,"ZONA",0
        .byte   $21,$44,"FALLOS",0
        .byte   $21,$84,"PASOS",0
        .byte   $22,$C4,"IZQ/DER: ZONA  A: PARAR",0
        .byte   $FF
.if MAPA = 53
        .align  256
fuente: .incbin "fuente.chr"
.endif

        .segment "ALTO"                 ; ($FF00: el MMC5 arranca solo con los últimos 8 KiB)
arranque:
.if MAPA = 5
        lda     #0
        sta     $5100
.endif
        jmp     inicio

        .segment "VECTORS"
        .addr   nmi, arranque, irq
