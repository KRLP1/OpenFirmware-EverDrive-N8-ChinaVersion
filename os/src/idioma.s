; idioma.s — idiomas del OS (inglés, español y portugués de Brasil). GPL-3.0-or-later, código propio.
;
; Todos los textos que se ven en pantalla viven en un bloque de idioma (herramientas/textos.py los genera desde
; textos.json): una tabla de punteros (desplazamientos de 16 bits desde el principio del bloque, 2 bytes por texto) y las
; cadenas de 0 terminado con los códigos de la fuente. El código pide cada texto por su desplazamiento en la tabla
; (T_* de textos_ids.inc): `ldx #T_RAIZ` y txt_src (o txt_ptr), que deja su dirección en `src` (o `ptr`).
;
; El bloque que se ve está en la RANURA, dentro de la imagen del OS (el OS corre en la PRG-RAM, así que se puede
; escribir): al encender es el inglés, que va en OS.BIN. Los demás idiomas, y también el inglés si se vuelve a él
; desde otro, están en EDFC/LANG.BIN (del zip de la release; formato en herramientas/textos.py). idioma_cargar lee el
; bloque a la zona de trabajo (TRABAJO), comprueba la cabecera y la suma y solo entonces lo copia a la ranura.
; `idioma_cargado` (zona de estado: llega a cero al encender, sobrevive a los resets y a la vuelta de un juego) dice
; qué idioma hay en la ranura (0 inglés, 1 español, 2 portugués) o $FF mientras se copia: un reset a mitad de la copia
; lo deja «sucio» y el arranque siguiente lo vuelve a cargar. El idioma que quiere el usuario son los bits 4-5 de
; opc_bits (N8OP +6): al arrancar, idioma_arranque carga el suyo si no es el de la ranura; si no se puede (falta
; LANG.BIN, otra versión del OS o la suma no cuadra), el idioma queda el de la ranura y el menú lo dice (L_SINLANG).
; Al cambiar de idioma desde las opciones se usa la zona de trabajo (que también guarda el índice del orden
; alfabético): principal.s vuelve a recorrer la carpeta al salir (releer_lista).

        .setcpu "6502"
        .include "os.inc"
        .include "textos_ids.inc"

        .export txt_src, txt_ptr, idioma_cargar, idioma_arranque, idioma_cargado, ranura
        .import abrir_edfc, dir_buscar, arch_abrir, arch_leer, arch_avanzar, sector
        .import opc_bits
        .importzp nombre, src, ptr

TRAB    = $D580                 ; la zona de trabajo (n8os.cfg: TRAB)

        .segment "ZEROPAGE"
idi_n:      .res 1              ; idioma que se carga
idi_k:      .res 1              ; sectores del bloque que faltan
idi_p:      .res 2              ; origen / destino de las copias
idi_q:      .res 2              ; destino de la copia a la ranura
idi_s:      .res 2              ; suma que dice la cabecera
idi_t:      .res 2              ; suma de lo leído

        .segment "ESTADO"
idioma_cargado: .res 1          ; 0 inglés, 1 español, 2 portugués; $FF = ranura a medio copiar

        .segment "CODE"

; X = desplazamiento del texto (T_*) -> src = su dirección en la ranura. No toca X ni Y.
txt_src:
        lda     ranura,x
        clc
        adc     #<ranura
        sta     src
        lda     ranura+1,x
        adc     #>ranura
        sta     src+1
        rts

; Igual, en ptr.
txt_ptr:
        lda     ranura,x
        clc
        adc     #<ranura
        sta     ptr
        lda     ranura+1,x
        adc     #>ranura
        sta     ptr+1
        rts

; Al arrancar (con la FAT montada): el idioma de opc_bits (bits 4-5) a la ranura si no está ya. Acarreo = 1 si no se
; ha podido; entonces opc_bits pasa a decir el idioma de la ranura.
idioma_arranque:
        lda     opc_bits
        lsr
        lsr
        lsr
        lsr
        and     #3
        cmp     idioma_cargado
        beq     @bien
        jsr     idioma_cargar
        bcc     @bien
        lda     idioma_cargado          ; el que hay: el guardado se cambia por él (si la ranura no está sucia)
        cmp     #3
        bcs     @mal
        asl
        asl
        asl
        asl
        sta     idi_n
        lda     opc_bits
        and     #%11001111
        ora     idi_n
        sta     opc_bits
@mal:   sec
        rts
@bien:  clc
        rts

; A = idioma (0-2): su bloque de EDFC/LANG.BIN a la ranura. Acarreo = 1 si falla (la ranura queda como estaba).
idioma_cargar:
        sta     idi_n
        jsr     abrir_edfc
        bcs     @m1
        lda     #<n_lang
        sta     nombre
        lda     #>n_lang
        sta     nombre+1
        jsr     dir_buscar
        bcs     @m1
        jsr     arch_abrir
        jsr     arch_leer               ; el sector 0: la cabecera
        bcs     @m1
        ldx     #CAB_N - 1              ; firma, formato, idiomas, huella, tamaño y sectores del bloque
@h:     lda     sector,x
        cmp     cab_ok,x
        bne     @m1
        dex
        bpl     @h
        lda     idi_n
        cmp     #3
        bcs     @m1
        asl
        tay
        lda     sector + 12,y           ; la suma de su bloque
        sta     idi_s
        lda     sector + 13,y
        sta     idi_s + 1
        jmp     @sigue
@m1:    sec                             ; (las ramas de arriba no llegan hasta el @mal del final)
        rts
@sigue:
        lda     #1                      ; sectores hasta el suyo: 1 + idioma * IDIOMA_SEC
        ldx     idi_n
@m:     beq     @ir
        clc
        adc     #IDIOMA_SEC
        dex
        jmp     @m
@ir:    sta     idi_k                   ; (arch_avanzar cambia X)
@a:     jsr     arch_avanzar
        bcs     @mal
        dec     idi_k
        bne     @a
        lda     #<TRAB
        sta     idi_p
        lda     #>TRAB
        sta     idi_p + 1
        lda     #0
        sta     idi_t
        sta     idi_t + 1
        lda     #IDIOMA_SEC
        sta     idi_k
@s:     jsr     arch_leer
        bcs     @mal
        jsr     copia_sector
        dec     idi_k
        beq     @leido
        jsr     arch_avanzar
        bcs     @mal
        bcc     @s
@leido: lda     idi_t
        cmp     idi_s
        bne     @mal
        lda     idi_t + 1
        cmp     idi_s + 1
        bne     @mal
        lda     #$FF                    ; la ranura queda sucia hasta que acabe la copia
        sta     idioma_cargado
        lda     #<TRAB
        sta     idi_p
        lda     #>TRAB
        sta     idi_p + 1
        lda     #<ranura
        sta     idi_q
        lda     #>ranura
        sta     idi_q + 1
        ldx     #>IDIOMA_TAM
        beq     @resto
@pag:   ldy     #0
@b:     lda     (idi_p),y
        sta     (idi_q),y
        iny
        bne     @b
        inc     idi_p + 1
        inc     idi_q + 1
        dex
        bne     @pag
@resto: ldy     #0
@r:     cpy     #<IDIOMA_TAM
        beq     @fin
        lda     (idi_p),y
        sta     (idi_q),y
        iny
        bne     @r
@fin:   lda     idi_n
        sta     idioma_cargado
        clc
        rts
@mal:   sec
        rts

; El sector leído (`sector`) a (idi_p) (que avanza 512 bytes), sumando sus bytes en idi_t.
copia_sector:
        ldy     #0
@a:     lda     sector,y
        sta     (idi_p),y
        clc
        adc     idi_t
        sta     idi_t
        bcc     :+
        inc     idi_t + 1
:       iny
        bne     @a
        inc     idi_p + 1
@b:     lda     sector + 256,y
        sta     (idi_p),y
        clc
        adc     idi_t
        sta     idi_t
        bcc     :+
        inc     idi_t + 1
:       iny
        bne     @b
        inc     idi_p + 1
        rts

        .segment "RODATA"
n_lang: .byte   "LANG    BIN"
; lo que tiene que decir el principio de la cabecera de LANG.BIN: firma, formato, idiomas, huella, tamaño y sectores
cab_ok: .byte   "N8LG", 1, 3, <IDIOMA_HASH, >IDIOMA_HASH, <IDIOMA_TAM, >IDIOMA_TAM, IDIOMA_SEC
CAB_N   = * - cab_ok

; La ranura: el bloque inglés (relleno hasta IDIOMA_TAM); al cambiar de idioma se escribe encima.
        .segment "IDIOMA"
ranura: .incbin "idioma_en.bin"
