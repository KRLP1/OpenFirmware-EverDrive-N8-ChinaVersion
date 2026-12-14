; s0.s — Prueba S0 de los save states en la consola (docs/save-states-diseno.md, fase 0). GPL-3.0-or-later, código
; propio. Con el mapper 239 de prueba (hdl/rtl/mapper_prueba_ss.v, RBF 110) comprueba:
;   1. que la FPGA ve el mando: «MANDO FPGA» (lo espiado en $4016) debe ser igual que «CPU» (lo que lee la ROM en su
;      NMI) al pulsar botones;
;   2. el gancho del vector NMI: «CONDUCIR» (la FPGA conduce $FFFA/$FFFB) y «PAGINA» (el vector sale de la otra
;      mitad de la PRG) deben valer 01 tras arrancar; «MANDO» sube en 1 cada vez que se pulsa Abajo+Start;
;   3. el modo 11 del CPLD en mitad del juego: con el modo 11 pedido se lee la ROM ($8000, $FFFC), un registro de la
;      FPGA ($5F08 = A5) y el estado del CPLD ($4403), se inicia la SD y se lee el sector 0 (firma 55AA del MBR); luego
;      vuelve al modo 01 y el juego sigue (el contador NMI sube).
; Los valores se ven en hexadecimal y se actualizan en cada fotograma.

PPUCTRL   = $2000
PPUMASK   = $2001
PPUSTATUS = $2002
PPUSCROLL = $2005
PPUADDR   = $2006
PPUDATA   = $2007
APU_EST   = $4015
JOY1      = $4016
APU_CONT  = $4017

S_JOY     = $5F00               ; lecturas de la FPGA (mapper_prueba_ss.v)
S_CRUDO   = $5F01
S_N4016   = $5F02
S_GANCHOS = $5F03
S_2000    = $5F04
S_4003    = $5F05
S_NAPU    = $5F06
S_EST     = $5F07
S_A5      = $5F08
S_WP      = $5F09               ; posición de escritura del registro de M2
S_LOG     = $5E00               ; registro de M2: 128 entradas de 16 bits
S_MODO    = $5F10               ; escrituras
S_VLO     = $5F11
S_VHI     = $5F12
S_COMBO   = $5F13
S_PIDE11  = $5F20
CPLD_EST  = $4403

        .import sd_iniciar, sd_leer_sector, sd_error, sd_r1
        .importzp sd_lba, sd_ptr

        .segment "CABECERA"
        .byte   "NES", $1A, 4, 1, $F1, $E0, 0, 0, 0, 0, 0, 0, 0, 0     ; mapper 239, mirroring vertical

        .segment "ZEROPAGE"
nmi_n:  .res 1
alt1:   .res 1
alt2:   .res 1
alt3:   .res 1
cpu_joy: .res 1
t:      .res 2
p:      .res 2
ult:    .res 1
ent:    .res 1
sel_ant: .res 1                 ; Select en el fotograma anterior (prueba del modo 00)
c00:    .res 1
todo:   .res 1                  ; 1 = el NMI repinta también los valores fijos (filas 14-19)                  ; lo que lee la CPU en la prueba del modo 00                  ; tramos: la entrada del registro de M2

; Valores en pantalla (índice = fila de la tabla `pos`)
V_JOY = 0
V_CPU = 1
V_CRUDO = 2
V_LECT = 3
V_2000 = 4
V_4003 = 5
V_NAPU = 6
V_EST = 7
V_ALT1 = 8
V_ALT2 = 9
V_ALT3 = 10
V_GANCHOS = 11
V_8000_11 = 12
V_8000_01 = 13
V_FFFC_11 = 14
V_FFFC_01 = 15
V_5F08_11 = 16
V_4403_11 = 17
V_SDERR = 18
V_SDR1 = 19
V_FIRMA_A = 20
V_FIRMA_B = 21
V_NMI = 22
V_8000_DESP = 23
V_00F = 24
V_00C = 25
V_00R = 26
NV = 27

        .segment "BSS"
vis:    .res NV
sector: .res 512

        .segment "CODE"
reset:  sei
        cld
        ldx     #$FF
        txs
        lda     #0
        sta     PPUCTRL
        sta     PPUMASK
        sta     APU_EST                 ; canales apagados: la escritura de $4003 de abajo no suena
        lda     #$40
        sta     APU_CONT
        bit     PPUSTATUS
:       bit     PPUSTATUS
        bpl     :-
:       bit     PPUSTATUS
        bpl     :-
        lda     #0
        ldx     #0
:       sta     $00,x
        sta     vis,x
        inx
        bne     :-
        sta     S_MODO
        sta     S_PIDE11
        lda     #$5A                    ; para el espía de la APU
        sta     $4003
        jsr     pantalla
        ; ---- 3. modo 11 en mitad del juego (antes de encender el NMI: aquí nada puede interrumpir)
        lda     $8000
        sta     vis+V_8000_01
        lda     $FFFC
        sta     vis+V_FFFC_01
        ldx     #ram_fin - ram_ini - 1  ; el cambio de modo, desde la RAM (por si la ROM no se ve en el modo 11)
:       lda     ram_ini,x
        sta     $0300,x
        dex
        bpl     :-
        jsr     $0300
        lda     vis+V_8000_11           ; ¿se veía la ROM en el modo 11?
        cmp     vis+V_8000_01
        bne     @sin_sd
        lda     vis+V_FFFC_11
        cmp     vis+V_FFFC_01
        bne     @sin_sd
.ifdef SIN_SD                           ; variante para el simulador (no tiene la SD del CPLD)
        jmp     @sin_sd
.endif
        lda     #1
        sta     S_PIDE11
        jsr     sd_iniciar
        bcs     @sd_fin
        lda     #0
        sta     sd_lba
        sta     sd_lba+1
        sta     sd_lba+2
        sta     sd_lba+3
        lda     #<sector
        sta     sd_ptr
        lda     #>sector
        sta     sd_ptr+1
        jsr     sd_leer_sector
@sd_fin:
        lda     #0
        sta     S_PIDE11
        lda     sd_error
        sta     vis+V_SDERR
        lda     sd_r1
        sta     vis+V_SDR1
        lda     sector+510
        sta     vis+V_FIRMA_A
        lda     sector+511
        sta     vis+V_FIRMA_B
        jmp     @tras_sd
@sin_sd:
        lda     #$EE                    ; sin probar la SD: la ROM no se ve en el modo 11
        sta     vis+V_SDERR
@tras_sd:
        lda     $8000                   ; de vuelta en el modo 01
        sta     vis+V_8000_DESP
        ; ---- NMI encendido
        lda     #1
        sta     todo
        lda     #$80
        sta     PPUCTRL
        ; ---- 2a. gancho «conducir»
        lda     #<nmi_alt1
        sta     S_VLO
        lda     #>nmi_alt1
        sta     S_VHI
        lda     #1
        sta     S_MODO
        jsr     esperar3
        ; ---- 2b. gancho «página» (el vector de la otra mitad apunta a nmi_alt2)
        lda     #2
        sta     S_MODO
        jsr     esperar3
        ; ---- 2c. gancho por el mando: Abajo+Start (se vuelve a armar en nmi_alt3)
        lda     #<nmi_alt3
        sta     S_VLO
        lda     #>nmi_alt3
        sta     S_VHI
        lda     #$14
        sta     S_COMBO
        lda     #5
        sta     S_MODO
        ; ---- bucle: refresca los valores de la FPGA en cada fotograma
@bucle: lda     nmi_n
@esp:   cmp     nmi_n
        beq     @esp
        lda     S_JOY
        sta     vis+V_JOY
        lda     cpu_joy
        sta     vis+V_CPU
        lda     S_CRUDO
        sta     vis+V_CRUDO
        lda     S_N4016
        sta     vis+V_LECT
        lda     S_2000
        sta     vis+V_2000
        lda     S_4003
        sta     vis+V_4003
        lda     S_NAPU
        sta     vis+V_NAPU
        lda     S_EST
        sta     vis+V_EST
        lda     S_GANCHOS
        sta     vis+V_GANCHOS
        lda     alt1
        sta     vis+V_ALT1
        lda     alt2
        sta     vis+V_ALT2
        lda     alt3
        sta     vis+V_ALT3
        lda     nmi_n
        sta     vis+V_NMI
        lda     cpu_joy                 ; Select recién pulsado: prueba del modo 00
        and     #$20
        tax                             ; X = Select ahora
        lda     sel_ant                 ; A = Select antes
        stx     sel_ant
        cmp     #0
        bne     @bucle                  ; ya estaba pulsado
        cpx     #0
        beq     @bucle                  ; no está pulsado
        jsr     prueba00
        jmp     @bucle

; Espera 3 fotogramas.
esperar3:
        lda     nmi_n
        clc
        adc     #3
:       cmp     nmi_n
        bne     :-
        rts

; Prueba del modo 00 del CPLD («espía de bus»): con el NMI apagado, desde la RAM ($0300), el CPLD en 00, la CPU lee el
; mando (strobe y 8 lecturas) y la ROM ($8000), y vuelve al 01. Luego: lo que espió la FPGA ($5F00), lo que leyó la CPU y
; la ROM. Se ve en la fila 18.
prueba00:
        lda     #0
        sta     PPUCTRL
        ldx     #r00_fin - r00_ini - 1
:       lda     r00_ini,x
        sta     $0300,x
        dex
        bpl     :-
        jsr     $0300
        lda     S_JOY
        sta     vis+V_00F
        lda     c00
        sta     vis+V_00C
        lda     #1
        sta     todo
        lda     #$80
        sta     PPUCTRL
        rts
r00_ini:
        lda     #2
        sta     S_PIDE11
        lda     #1
        sta     JOY1
        lda     #0
        sta     JOY1
        ldx     #8
@l:     lda     JOY1
        lsr
        rol     c00
        dex
        bne     @l
        lda     $8000
        sta     vis+V_00R
        lda     #0
        sta     S_PIDE11
        rts
r00_fin:

; Rutina que se copia a $0300: pide el modo 11, lee la ROM, un registro de la FPGA y el estado del CPLD, y vuelve
; al modo 01. Sin direcciones propias dentro (solo absolutas fuera de ella), así funciona en cualquier sitio.
ram_ini:
        lda     #1
        sta     S_PIDE11
        lda     $8000
        sta     vis+V_8000_11
        lda     $FFFC
        sta     vis+V_FFFC_11
        lda     S_A5
        sta     vis+V_5F08_11
        lda     CPLD_EST
        sta     vis+V_4403_11
        lda     #0
        sta     S_PIDE11
        rts
ram_fin:

; ------------------------------------------------------------------ NMI
nmi_alt1:
        inc     alt1
        jmp     nmi
nmi_alt2:
        inc     alt2
        jmp     nmi
nmi_alt3:
        inc     alt3
        pha
        lda     #5                      ; armar otra vez (esperando a Abajo+Start)
        sta     S_MODO
        pla
        ; sigue en nmi
nmi:    pha
        txa
        pha
        tya
        pha
        ; valores en pantalla
        ldx     #0                      ; cada fotograma, los que cambian (0-11 y el NMI); los fijos, solo con `todo`
@v:     cpx     #V_8000_11
        bcc     @pon
        cpx     #V_NMI
        beq     @pon
        lda     todo
        beq     @sig
@pon:   lda     pos_hi,x
        sta     PPUADDR
        lda     pos_lo,x
        sta     PPUADDR
        lda     vis,x
        jsr     hex
@sig:   inx
        cpx     #NV
        bne     @v
        lda     #0
        sta     todo
        lda     #0
        sta     PPUSCROLL
        sta     PPUSCROLL
        lda     #$80
        sta     PPUCTRL
        ; mando, como un juego: strobe y 8 lecturas (A primero)
        lda     #1
        sta     JOY1
        lda     #0
        sta     JOY1
        ldx     #8
@m:     lda     JOY1
        lsr
        rol     cpu_joy
        dex
        bne     @m
        inc     nmi_n
        pla
        tay
        pla
        tax
        pla
        rti

irq:    rti

; A en hexadecimal en PPUDATA.
hex:    pha
        lsr
        lsr
        lsr
        lsr
        jsr     @d
        pla
        and     #$0F
@d:     cmp     #10
        bcc     :+
        adc     #'A' - '0' - 10 - 1
:       adc     #'0'
        sta     PPUDATA
        rts

; ------------------------------------------------------------------ pantalla (con la PPU apagada)
pantalla:
        lda     #$3F
        sta     PPUADDR
        lda     #$00
        sta     PPUADDR
        ldx     #8
:       lda     #$0F                    ; fondo negro, texto blanco
        sta     PPUDATA
        lda     #$30
        sta     PPUDATA
        sta     PPUDATA
        sta     PPUDATA
        dex
        bne     :-
        lda     #$20
        sta     PPUADDR
        lda     #$00
        sta     PPUADDR
        lda     #' '
        ldx     #0
        ldy     #4
:       sta     PPUDATA
        inx
        bne     :-
        dey
        bne     :-
        lda     #$23
        sta     PPUADDR
        lda     #$C0
        sta     PPUADDR
        lda     #0
        ldx     #64
:       sta     PPUDATA
        dex
        bne     :-
        lda     #<textos                ; textos: fila, columna, texto terminado en 0; fila $FF = fin
        sta     t
        lda     #>textos
        sta     t+1
        ldy     #0
@t:     lda     (t),y
        cmp     #$FF
        beq     @fin
        sta     p                       ; fila
        jsr     sig
        lda     (t),y
        sta     p+1                     ; columna
        jsr     sig
        jsr     cursor
@c:     lda     (t),y
        php
        jsr     sig
        plp
        beq     @t
        sta     PPUDATA
        jmp     @c
@fin:   jsr     tramos
        lda     #0
        sta     PPUSCROLL
        sta     PPUSCROLL
        lda     #$0A
        sta     PPUMASK
        rts

; Los últimos 24 tramos del registro de M2 (el más viejo primero), 4 por fila en las filas 22-27: «P0123» = parado,
; «C0123» = corriendo, en hexadecimal y en unidades de 163,84 us. Con la PPU apagada (al arrancar: tras un reset se ve
; el reset que acaba de pasar).
tramos: lda     #21
        sta     p
        lda     S_WP
        sec
        sbc     #24
        and     #$7F
        sta     ent                     ; entrada a enseñar
        ldy     #0                      ; cuántas van
@ent:   tya
        and     #3
        bne     @misma
        inc     p                       ; fila nueva
        lda     #2
        sta     p+1
        tya
        pha
        jsr     cursor
        pla
        tay
@misma: lda     ent
        asl
        tax                             ; X = byte bajo de la dirección ($5E00 + 2 x entrada)
        lda     S_LOG+1,x
        bmi     @par
        pha
        lda     #'C'
        bne     @let
@par:   pha
        lda     #'P'
@let:   sta     PPUDATA
        pla
        and     #$7F
        jsr     hex
        lda     S_LOG,x
        jsr     hex
        lda     #' '
        sta     PPUDATA
        lda     ent
        clc
        adc     #1
        and     #$7F
        sta     ent
        iny
        cpy     #24
        bne     @ent
        rts

; t = t + 1 (el puntero de los textos).
sig:    inc     t
        bne     :+
        inc     t+1
:       rts

; PPUADDR = $2000 + fila (p) * 32 + columna (p+1). Usa ult.
cursor: lda     #0
        sta     ult
        lda     p
        asl
        asl
        asl
        asl
        rol     ult
        asl
        rol     ult
        ora     p+1
        pha
        lda     ult
        ora     #$20
        sta     PPUADDR
        pla
        sta     PPUADDR
        rts

        .segment "RODATA"
textos:
        .byte   2, 3, "PRUEBA S0 - SAVE STATES", 0
        .byte   4, 2, "MANDO FPGA", 0
        .byte   4, 18, "CPU", 0
        .byte   5, 2, "CRUDO 4016", 0
        .byte   5, 18, "LECT", 0
        .byte   6, 2, "ESPIA 2000", 0
        .byte   6, 18, "4003", 0
        .byte   7, 2, "APU ESCR", 0
        .byte   7, 18, "EST", 0
        .byte   9, 2, "GANCHO CONDUCIR", 0
        .byte   10, 2, "GANCHO PAGINA", 0
        .byte   11, 2, "GANCHO MANDO", 0
        .byte   11, 23, "ABAJO+", 0
        .byte   12, 23, "START", 0
        .byte   12, 2, "GANCHOS FPGA", 0
        .byte   14, 2, "MODO 11: 8000", 0
        .byte   14, 21, "/", 0
        .byte   15, 11, "FFFC", 0
        .byte   15, 21, "/", 0
        .byte   16, 2, "5F08", 0
        .byte   16, 11, "4403", 0
        .byte   17, 2, "SD ERR", 0
        .byte   17, 11, "R1", 0
        .byte   17, 17, "FIRMA", 0
        .byte   18, 2, "MODO 00: JOY", 0
        .byte   18, 17, "/", 0
        .byte   18, 21, "8000", 0
        .byte   19, 2, "MODO 01 8000", 0
        .byte   20, 2, "NMI", 0
        .byte   21, 2, "M2: P=PARADO C=CORRE X0,164MS", 0
        .byte   $FF

; posición de cada valor (índice V_*)
.define POS(f, c) ($2000 + (f) * 32 + (c))
posiciones:
pos_lo: .lobytes POS(4,13), POS(4,23), POS(5,13), POS(5,23), POS(6,13), POS(6,23), POS(7,13), POS(7,23)
        .lobytes POS(9,19), POS(10,19), POS(11,19), POS(12,19)
        .lobytes POS(14,18), POS(14,22), POS(15,18), POS(15,22), POS(16,7), POS(16,16), POS(17,9), POS(17,14)
        .lobytes POS(17,23), POS(17,25), POS(20,7), POS(19,16), POS(18,15), POS(18,18), POS(18,26)
pos_hi: .hibytes POS(4,13), POS(4,23), POS(5,13), POS(5,23), POS(6,13), POS(6,23), POS(7,13), POS(7,23)
        .hibytes POS(9,19), POS(10,19), POS(11,19), POS(12,19)
        .hibytes POS(14,18), POS(14,22), POS(15,18), POS(15,22), POS(16,7), POS(16,16), POS(17,9), POS(17,14)
        .hibytes POS(17,23), POS(17,25), POS(20,7), POS(19,16), POS(18,15), POS(18,18), POS(18,26)

        .segment "VECTORS"
        .word   nmi, reset, irq

        .segment "VECTORS2"             ; solo se lee con el gancho «página»
        .word   nmi_alt2, reset, irq

        .segment "CHARS"
        .incbin "fuente.chr", 0, $2000
