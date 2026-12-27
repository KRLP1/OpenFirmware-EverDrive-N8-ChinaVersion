; rom_f0.s — ROM de la prueba F0 del multijuego: vuelta suave al OS sin pulsar RESET (112.RBF, mapper 766).
; GPL-3.0-or-later, código propio. Ver tools/multijuego/f0/LEEME.md y hdl/rtl/n8_os_iface.v («vuelta suave»).
;
; Pantalla de un color (sin texto, con la PPU sin dibujar se ve el color 0 de la paleta):
;   AZUL      esperando: A = prueba 1 (escritura desde la ROM, la FPGA pone JMP ($FFFC) en el bus)
;                         B = prueba 2 (escritura desde la RAM, el código hace él mismo JMP ($FFFC))
;   ROJO      prueba 1 fallida: la CPU siguió ejecutando la ROM después de escribir $A5 en $5FF0
;   NARANJA   prueba 2 fallida: el JMP ($FFFC) leyó el vector de esta ROM (el modo juego seguía activo)
; Si la prueba sale bien, la pantalla vuelve al menú del OS con la lista de archivos (el OS ha releído la SD).
; NMI e IRQ apagadas todo el tiempo: la secuencia de la FPGA cuenta con que tras la escritura viene el opcode.

        .setcpu "6502"

PPUCTRL   = $2000
PPUMASK   = $2001
PPUSTATUS = $2002
PPUADDR   = $2006
PPUDATA   = $2007
JOY1      = $4016
VUELTA    = $5FF0               ; registro de la vuelta suave del 112.RBF
MARCA     = $07F0               ; $B2 $4D mientras corre la prueba 2 (si el reset vuelve aquí, falló)
STUB      = $0300

AZUL      = $12
ROJO      = $16
NARANJA   = $27
VERDE     = $1A

        .segment "HEADER"
        .byte   "NES", $1A
        .byte   2               ; 32 KiB de PRG
        .byte   1               ; 8 KiB de CHR
        .byte   $E0             ; mapper 766 = $2FE: bits 3-0 = $E
        .byte   $F8             ; bits 7-4 = $F, NES 2.0
        .byte   $02             ; bits 11-8 = 2, submapper 0
        .byte   0, 0, 0, 0, 0, 0, 0

        .segment "CODE"
reset:
        sei
        cld
        ldx     #$FF
        txs
        lda     #0
        sta     PPUCTRL         ; sin NMI
        sta     PPUMASK
        lda     #$40
        sta     $4017           ; sin IRQ de la APU
        lda     #0
        sta     $4010
        bit     PPUSTATUS
@v1:    bit     PPUSTATUS
        bpl     @v1
@v2:    bit     PPUSTATUS
        bpl     @v2

        lda     MARCA           ; ¿venimos de la prueba 2 sin haber vuelto al OS?
        cmp     #$B2
        bne     :+
        lda     MARCA+1
        cmp     #$4D
        bne     :+
        lda     #0
        sta     MARCA
        sta     MARCA+1
        lda     #NARANJA
        jmp     fin_color
:       lda     #AZUL
        jsr     color

espera:                         ; A o B, soltados antes
        jsr     leer
        bne     espera
@pulsa: jsr     leer
        beq     @pulsa
        cmp     #$80            ; A
        beq     prueba1
        cmp     #$40            ; B
        beq     prueba2
        bne     @pulsa

prueba1:
        lda     #VERDE          ; un instante en verde: se ha pulsado A
        jsr     color
        lda     #$A5
        sta     VUELTA          ; desde aquí la FPGA contesta $6C $FC $FF y la CPU salta al OS
        nop                     ; si llega aquí, no ha pasado
        nop
        nop
        lda     #ROJO
        jmp     fin_color

prueba2:
        lda     #VERDE
        jsr     color
        ldx     #(stub_fin - stub - 1)
@c:     lda     stub,x
        sta     STUB,x
        dex
        bpl     @c
        lda     #$B2
        sta     MARCA
        lda     #$4D
        sta     MARCA+1
        jmp     STUB

stub:   lda     #$5A            ; (se copia a $0300)
        sta     VUELTA          ; modo OS al acabar esta escritura
        jmp     ($FFFC)         ; vector del OS (si no, el de esta ROM: pantalla naranja)
stub_fin:

; A = color de fondo. Pantalla apagada: escribe la paleta y deja PPUADDR fuera de ella.
color:
        pha
        bit     PPUSTATUS
@v:     bit     PPUSTATUS
        bpl     @v
        lda     #$3F
        sta     PPUADDR
        lda     #$00
        sta     PPUADDR
        pla
        sta     PPUDATA
        lda     #$00
        sta     PPUADDR
        sta     PPUADDR
        rts

fin_color:
        jsr     color
@para:  jmp     @para

; A = botones (bit 7 = A, bit 6 = B, ..., bit 0 = derecha); Z según A.
leer:
        lda     #1
        sta     JOY1
        lda     #0
        sta     JOY1
        ldx     #8
@b:     lda     JOY1
        lsr
        rol     $00
        dex
        bne     @b
        lda     $00
        rts

nada:   rti

        .segment "VECTORS"
        .word   nada, reset, nada

        .segment "CHARS"
        .res    8192, 0
