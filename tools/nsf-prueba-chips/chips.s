; chips.s — música de prueba para el 124.RBF: un la (440 Hz) en cada chip de expansión. GPL-3.0-or-later, código propio.
; Pista 1: los seis por turno, un segundo cada uno. Pistas 2-7: un chip solo. Pista 8: los seis a la vez. Ver hacer.py.
.zeropage
p:      .res 2
r:      .res 2
pista:  .res 1
cuadro: .res 1
chip:   .res 1

.code
init:   sta     pista
        lda     #0
        sta     cuadro
        sta     chip
        lda     #<t_ini                 ; todo en silencio y las ondas del N163 y del 5B
        ldx     #>t_ini
        jsr     manda
        lda     #$80                    ; la onda del FDS: un triángulo
        sta     $4089
        ldx     #63
@w:     txa
        cmp     #32
        bcc     :+
        eor     #63
:       asl
        sta     $4040,x
        dex
        bpl     @w
        lda     #0
        sta     $4089
        lda     #$80
        sta     $4087
        lda     #$E8
        sta     $408A
        ldx     #$8F                    ; y la del N163, 32 muestras: un triángulo
        stx     $4080                   ; (FDS: volumen 15 a mano, y enseguida 0)
        lda     #$80
        sta     $4080
        sta     $F800
        ldx     #0
@n:     lda     onda,x
        sta     $4800
        inx
        cpx     #16
        bne     @n
        ldx     pista
        beq     suena                   ; pista 1: empieza por el primero
        cpx     #7
        beq     @todos
        dex
        stx     chip
        jmp     suena
@todos: jsr     suena
        inc     chip
        lda     chip
        cmp     #6
        bne     @todos
        rts

play:   lda     pista
        bne     @fin
        inc     cuadro
        lda     cuadro
        cmp     #60
        bne     @fin
        lda     #0
        sta     cuadro
        ldx     chip
        lda     off_l,x
        pha
        lda     off_h,x
        tax
        pla
        jsr     manda
        ldx     chip
        inx
        cpx     #6
        bcc     :+
        ldx     #0
:       stx     chip
        jmp     suena
@fin:   rts

suena:  ldx     chip
        lda     on_l,x
        pha
        lda     on_h,x
        tax
        pla
; Escribe la lista X:A de (dirección, valor); acaba con una dirección 0. La espera es la que pide el VRC7.
manda:  sta     p
        stx     p+1
@o:     ldy     #0
        lda     (p),y
        sta     r
        iny
        lda     (p),y
        beq     @f
        sta     r+1
        iny
        lda     (p),y
        ldy     #0
        sta     (r),y
        ldy     #10
:       dey
        bne     :-
        lda     p
        clc
        adc     #3
        sta     p
        bcc     @o
        inc     p+1
        bne     @o
@f:     rts

.macro  e dir, val
        .word   dir
        .byte   val
.endmacro
.macro  fm reg, val
        e       $9010, reg
        e       $9030, val
.endmacro
.macro  nam reg, val
        e       $F800, reg
        e       $4800, val
.endmacro
.macro  sun reg, val
        e       $C000, reg
        e       $E000, val
.endmacro

.rodata
on_l:   .lobytes on0, on1, on2, on3, on4, on5
on_h:   .hibytes on0, on1, on2, on3, on4, on5
off_l:  .lobytes of0, of1, of2, of3, of4, of5
off_h:  .hibytes of0, of1, of2, of3, of4, of5
onda:   .byte $10,$32,$54,$76,$98,$BA,$DC,$FE,$EF,$CD,$AB,$89,$67,$45,$23,$01

t_ini:  e       $9003, 0                ; VRC6
        e       $9000, 0
        e       $A000, 0
        e       $B000, 0
        fm      $20, 0                  ; VRC7
        fm      $21, 0
        fm      $22, 0
        fm      $23, 0
        fm      $24, 0
        fm      $25, 0
        e       $5015, $03              ; MMC5
        e       $5000, $B0
        e       $5004, $B0
        nam     $7F, 0                  ; N163: un canal
        sun     7, $3E                  ; 5B: solo el tono A
        sun     8, 0
        sun     9, 0
        sun     10, 0
        .word   0
on0:    e       $9001, $FD              ; VRC6: pulso 1
        e       $9002, $80
        e       $9000, $7A
        .word   0
of0:    e       $9000, 0
        e       $9002, 0
        .word   0
on1:    fm      $30, $32                ; VRC7: el piano, canal 1
        fm      $10, $22
        fm      $20, $19
        .word   0
of1:    fm      $20, $09
        .word   0
on2:    e       $4082, $07              ; FDS
        e       $4083, $04
        e       $4080, $A0
        .word   0
of2:    e       $4080, $80
        .word   0
on3:    e       $5000, $BA              ; MMC5: pulso 1
        e       $5002, $FD
        e       $5003, $08
        .word   0
of3:    e       $5000, $B0
        .word   0
on4:    nam     $78, $35                ; N163: canal 8, onda de 32 muestras
        nam     $7A, $1E
        nam     $7C, $E0
        nam     $7E, $00
        nam     $7F, $0C
        .word   0
of4:    nam     $7F, 0
        .word   0
on5:    sun     0, $7F                  ; 5B: tono A
        sun     1, 0
        sun     8, $0C
        .word   0
of5:    sun     8, 0
        .word   0
.export init, play
