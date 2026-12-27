; arranque.s — entrada del OS propio del EverDrive N8 clon: clasifica el arranque y deja el hardware en un estado
; conocido. GPL-3.0-or-later. Ver docs/bios-n8-clon.md §1, §3, §4 y §7.
;
; Por dónde entra la CPU en $8000 (siempre en modo OS: el FPGA con el mapper $FF y el reg 9 del CPLD = x1):
;   FRÍO    la BIOS acaba de cargar el OS.BIN (encendido): la zona de estado de la imagen llega a cero.
;   RESET   botón RESET o reset del kit Lava (Select ~2 s y luego Select+A) estando en el OS. No pasa por la BIOS:
;           la CPU usa el vector RESET que dejamos en la RAM. Con el Lava llegan varios seguidos (unos 0,7 s cada
;           1,4 s mientras se mantiene Select+A), así que esta entrada tiene que ser rápida y repetible.
;   VUELTA  igual que RESET, pero estábamos en un juego: el RBF del juego vuelve al modo OS cuando M2 se para (botón
;           RESET, o el Lava mantenido unos 5 s; con un reset corto del Lava el juego solo vuelve a arrancar y aquí no
;           entramos). La RAM de la CPU, la PPU, la APU y el reg 9 llegan como los dejó el juego.
; Contrato con el lanzador de juegos (etapa 3): justo antes de escribir el reg 131, poner `en_juego` = 1 y guardar en
; `ultimo_juego` lo que haga falta para volver a él (por ejemplo, el índice en la lista). Aquí se lee y se borra.
;
; La zona de estado (segmento ESTADO, $FB40) forma parte del OS.BIN, que vive en la PRG-RAM: sobrevive a los resets y
; la BIOS la vuelve a poner a cero al cargar el archivo en cada encendido.

        .setcpu "6502"

        .include "os.inc"
        .export reset, nada
        .export tipo_arranque, arranques, resets, vueltas, ultimo_juego, en_juego, ult_pagina, ult_fila
        .export e_a, e_x, e_y, e_s, e_p, e_regs, e_4403
        .import principal, nmi

MJ_PEND   = $5FF8               ; FPGA (111/112.RBF), modo OS: $4D si hay un trozo pendiente (n8_os_iface.v)
REG_RAM_BANCO = 129             ; FPGA, modo OS: banco de 8 KiB de la PRG-RAM en $6000-$7FFF
REG9_OS   = %00000001           ; reg 9 del CPLD en el OS: bits 1:0 = 01 ($8000-$FFFF = PRG-RAM), sin más bits.
                                ; Es lo que deja la BIOS. Un juego (o el lanzador del v13) puede haber puesto los
                                ; bits 2-4; los bits 1:0 no cambian (estamos corriendo en esa RAM).

; ------------------------------------------------------------------------------------------------ estado
        .segment "ESTADO"
firma:          .res 4          ; "N8OS" cuando el estado es válido (si no, arranque en frío)
tipo_arranque:  .res 1          ; TIPO_FRIO, TIPO_RESET o TIPO_VUELTA
arranques:      .res 1          ; entradas desde la última carga de la BIOS (la primera es la del frío)
resets:         .res 1          ; resets dentro del OS
vueltas:        .res 1          ; vueltas desde un juego
en_juego:       .res 1          ; lo pone el lanzador antes de saltar al juego
ultimo_juego:   .res 2          ; lo deja el lanzador; el menú lo usa para poner el cursor
ult_pagina:     .res 1          ; página y fila del cursor del menú (principal.s los guarda en cada fotograma): un RESET
ult_fila:       .res 1          ; en el menú los recupera
e_a:            .res 1          ; registros de la CPU al entrar (diagnóstico)
e_x:            .res 1
e_y:            .res 1
e_s:            .res 1
e_p:            .res 1
e_regs:         .res 6          ; regs 2, 9, 10, 138, 139, 140 al entrar, antes de tocar nada
e_4403:         .res 1

; ------------------------------------------------------------------------------------------------ entrada
        .segment "ARRANQUE"

; $8000. El primer byte no puede ser $EA: el 255.RBF de fábrica activaría su cargador (bios-n8-clon.md §4).
; El 111.RBF (1.3.0.57) y el 117 (1.3.0.63) vuelven aquí por JMP ($6C6C) con el puntero $8000 fijo en la FPGA (n8_os_iface.v).
reset:
        .assert reset = $8000, lderror, "reset tiene que estar en $8000 (la vuelta del 111.RBF y del 117)"
        php                             ; P del juego (multijuego: se le devuelve; antes del sei para guardar su bit I)
        sei
        sta     e_a
        lda     #0                      ; sin NMI ya (1.3.0.64): en una parada el PPUCTRL es el del juego, y una NMI entre el
        sta     PPUCTRL                 ; txs de abajo y la copia de su RAM le pisaba el final de la pila ($01FB-$01FF)
        stx     e_x
        sty     e_y
        pla
        sta     e_p
        tsx
        stx     e_s
        cld
        ldx     #$FF
        txs

        ; registros del CPLD tal como llegan (solo lectura)
        ldx     #0
@regs:  lda     regs_medidos,x
        sta     REG_SEL
        lda     REG_DAT
        sta     e_regs,x
        inx
        cpx     #6
        bne     @regs
        lda     CPLD_EST
        sta     e_4403

        ; clasificar
        ldx     #3
@firma: lda     firma,x
        cmp     texto_firma,x
        bne     @frio
        dex
        bpl     @firma
        lda     en_juego
        beq     @reset
        lda     #0
        sta     en_juego
        inc     vueltas
        lda     #TIPO_VUELTA
        bne     @tipo
@reset: inc     resets
        lda     #TIPO_RESET
        bne     @tipo
@frio:  lda     #0                      ; estado nuevo
        ldx     #(e_a - firma - 1)
@cero:  sta     firma,x
        dex
        bpl     @cero
        ldx     #3
@copia: lda     texto_firma,x
        sta     firma,x
        dex
        bpl     @copia
        lda     #TIPO_FRIO
@tipo:  sta     tipo_arranque
        inc     arranques

        ; hardware a un estado conocido (valga para frío, reset y vuelta de un juego)
        lda     #0
        sta     PPUMASK                 ; sin dibujar
        lda     #9
        sta     REG_SEL
        lda     #REG9_OS
        sta     REG_DAT

        ; La APU. En una parada del multijuego o de la caché (111-117: la FPGA tiene algo pendiente) el juego sigue
        ; después y solo enciende los canales al empezar: desde la 1.3.0.44 no se tocan ni los canales ni $4010 ni $4017
        ; (antes se quedaba mudo). Solo se para el DMC ($4015 = $0F: los otros cuatro siguen encendidos), porque su DMA
        ; repite lecturas de la CPU y el OS lee la SD. En el resto de entradas, todo callado como siempre.
        ldx     #$0F
        lda     MJ_PEND
        cmp     #$4D
        beq     entra_apu
        lda     #0
        sta     APU_DMC                 ; sin IRQ del DMC
nada    = * + 1                         ; (el $40 de aquí es también un RTI: la NMI y la IRQ que no hacen nada)
        lda     #$40
        sta     APU_CONT                ; sin IRQ de la secuencia de la APU
        bit     APU_EST                 ; borrar IRQ pendientes (en una parada no: la del juego le sigue tocando a él)
        ldx     #0                      ; canales callados
entra_apu:
        stx     APU_EST                 ; (escribir $4015 borra también la IRQ del DMC)

        ; vectores propios en la RAM (la BIOS dejó los suyos al copiar su página $FC00)
        lda     #<nada                  ; NMI provisional (está apagada) hasta tener la de verdad
        sta     $FFFA
        sta     $FFFE
        lda     #<reset
        sta     $FFFC
        .assert >reset = >nada, lderror, "reset y nada, en la misma página"
        lda     #>nada
        sta     $FFFB
        sta     $FFFD
        sta     $FFFF

        ; Multijuego (111/112.RBF, mj_ovl.s): si la FPGA tiene un trozo pendiente, la RAM del juego (2 KiB) se guarda en el
        ; banco 9 de la PRG-RAM antes de borrarla (el banco del orden alfabético: el menú lo rehace al entrar en la carpeta).
        ; mj_ovl.s la devuelve justo antes de seguir con el juego. El código se cambia a sí mismo (corre en la PRG-RAM).
        lda     MJ_PEND
        cmp     #$4D
        bne     @borrar
        lda     #REG_RAM_BANCO
        sta     REG_SEL
        lda     #9
        sta     REG_DAT
        lda     #$00
        sta     @g + 2
        lda     #$60
        sta     @g + 5
        ldy     #8
        ldx     #0
@g:     lda     a:$0000,x               ; (absoluto: el byte alto se cambia)
        sta     $6000,x
        inx
        bne     @g
        inc     @g + 2
        inc     @g + 5
        dey
        bne     @g

        ; RAM de la CPU a cero (la pila está vacía: no hemos llamado a nada)
@borrar:
        lda     #0
        tax
@ram:   sta     $0000,x
        sta     $0100,x
        sta     $0200,x
        sta     $0300,x
        sta     $0400,x
        sta     $0500,x
        sta     $0600,x
        sta     $0700,x
        inx
        bne     @ram

        ; la PPU se resetea con la consola: esperar a que arranque (dos VBlank)
        bit     PPUSTATUS
@vb1:   bit     PPUSTATUS
        bpl     @vb1
@vb2:   bit     PPUSTATUS
        bpl     @vb2

        ; ahora sí, la NMI de verdad
        lda     #<nmi
        sta     $FFFA
        lda     #>nmi
        sta     $FFFB
        jmp     principal

        .segment "RODATA"
texto_firma:
        .byte   "N8OS"
regs_medidos:
        .byte   2, 9, 10, 138, 139, 140

; La BIOS pisa estos vectores con los suyos al copiar su página $FC00; los de verdad se escriben en `reset`.
        .segment "VECTORS"
        .word   nada, reset, nada
