; orden.s — orden alfabético de la carpeta del menú. GPL-3.0-or-later, código propio.
;
; Al recorrer una carpeta (principal.s: escanear), cada entrada listada k (0, 1, 2… en el orden de la FAT) deja su
; clave de 32 bytes en la PRG-RAM de las partidas, bancos 0-7 por la ventana $6000: 256 claves por banco, 2048 como
; mucho. Esa RAM está libre en el menú: la partida del último juego ya se guardó al arrancar (partida_pendiente) y
; al lanzar otro juego su partida se vuelve a cargar desde la SD. Si queda una partida sin guardar, la RAM no se
; toca y la carpeta sale en el orden de la FAT; también si tiene más de ORD_MAX entradas.
;
; Clave: byte 0 = 0 para las carpetas y 1 para los archivos (carpetas primero); bytes 1-31 = el nombre que se ve,
; con las minúsculas en mayúsculas, los acentos sin acento y la ñ entre la n y la o; relleno a cero (los nombres
; cortos van antes: «Final Fantasy» < «Final Fantasy II»); los números, en orden natural (1, 2, 10: ver orden_clave). Si
; dos claves son iguales manda el orden de la FAT.
;
; Además, al recorrer una carpeta cada entrada deja también su nombre visible en los bancos 9-11 (256 nombres de 32
; bytes por banco, 768 como mucho: NOM_MAX): así la página ordenada se rinde sin leer la tarjeta (antes cada fila se
; leía de la SD por su posición exacta; ahora se restaura el bloque de 16 de pag_pos y se avanza hasta la entrada:
; una lectura de más, solo al lanzar y en la información). El máximo, ORD_MAX, lo pone el tamaño del índice.
;
; El orden queda en ord_idx (2 bytes por entrada, en la imagen del OS), al revés: el puesto i está en
; ord_idx[n - 1 - i]. Se ordena con un heapsort POR PARTES (montículo de mínimos): orden_fin solo monta el montículo
; (unas 2 n comparaciones) y orden_k saca los que faltan hasta el puesto pedido. Así la primera página sale sin
; ordenar toda la carpeta y el resto se ordena al ir bajando.
;
;   orden_ini       antes de recorrer: decide si se puede ordenar (ord_on)
;   orden_clave     guarda la clave de la entrada k (ord_k) con el nombre de (ord_src) y A = 0 carpeta / 1 archivo
;   orden_fin       con n entradas (ord_n): ordena (ord_ok = 1) o deja el orden de la FAT
;   orden_k         A:X = puesto i -> k (A bajo, X alto); si no está ordenada, k = i
;   orden_nombre    guarda el nombre visible de la entrada ord_k (ord_src), con A = 0 carpeta / 1 archivo, en 9-11
;   orden_nom_traer A:X = k -> src = su nombre visible de la caché y A = el tipo; acarreo = 1 si no está (k >= NOM_MAX)
;   orden_puesto    A:X = k -> su puesto i (la inversa de orden_k; sin orden, i = k)
;   orden_letra     A = primera letra de la clave del puesto i (A:X), para saltar de letra en letra

        .setcpu "6502"
        .include "os.inc"

        .export orden_ini, orden_clave, orden_fin, orden_k, orden_letra, ord_on, ord_ok
        .export orden_nombre, orden_nom_traer, orden_puesto
        .importzp src, tmp2
        .exportzp ord_src, ord_k, ord_n
        .import partida_hay_marca

REG_RAM = 129
VENT    = $6000
ORD_MAX = 1920                  ; índice de $F00 bytes (n8os.cfg: TRAB); caben 2048 claves
NOM_BANCO = 9                   ; nombres visibles: bancos 9-11 de la PRG-RAM (la que usaban las posiciones exactas)
NOM_MAX = 768                   ; 256 nombres por banco; los puestos más allá se leen de la tarjeta, como antes
NOM_TAM = 32                    ; bytes de cada record: tipo, 30 letras y el «sigue»
CLAVE   = 32

        .import cp_tabla, idioma_cargado
        .segment "ZEROPAGE"
ord_src:    .res 2              ; nombre (códigos de la fuente, terminado en 0)
ord_k:      .res 2
ord_n:      .res 2
op:         .res 2              ; puntero a una clave en la ventana
oi:         .res 2              ; puntero a ord_idx[...]
h_raiz:     .res 2
h_hijo:     .res 2
h_fin:      .res 2              ; tamaño del montículo
h_a:        .res 2              ; k de las dos entradas que se comparan
h_b:        .res 2
h_p:        .res 2              ; sacar: posición de ord_idx que hace falta (quedan ordenadas h_fin .. n-1)
h_i:        .res 2              ; contador (orden_fin, orden_puesto)
h_bus:      .res 2              ; orden_puesto: el k buscado

        .segment "TRABAJO"
ord_idx:    .res 2 * ORD_MAX

        .segment "GRANDE"
ord_on:     .res 1              ; 1 = se están guardando claves
ord_ok:     .res 1              ; 1 = la carpeta actual está ordenada
clave_a:    .res CLAVE

        .segment "CODE"

orden_ini:
        lda     #0
        sta     ord_ok
        sta     ord_on
        jsr     partida_hay_marca       ; acarreo = 1: hay una partida sin guardar en la RAM
        bcs     @no
        inc     ord_on
@no:    rts

; op = clave de la entrada ord_k en la ventana (y el banco puesto). Acarreo = 1 si k >= 2048 (8 bancos).
clave_ptr:
        lda     ord_k+1
        cmp     #8
        bcs     @fuera
        lda     #0
        jsr     banco_k                 ; A = banco
        lda     ord_k
        and     #7
        asl
        asl
        asl
        asl
        asl
        sta     op
        lda     ord_k
        lsr
        lsr
        lsr
        clc
        adc     #>VENT
        sta     op+1
        clc
@fuera: rts

; Pone en la ventana el banco de ord_k + A (claves: 0; nombres: NOM_BANCO).
banco_k:
        clc
        adc     ord_k+1
        ldx     #REG_RAM
        stx     REG_SEL
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
        rts

; Guarda la clave de la entrada ord_k: A = 0 carpeta / 1 archivo, nombre en (ord_src). Orden natural de los números:
; cada racha de cifras se guarda como su número de cifras ('1'-'9') seguido de las cifras sin ceros a la izquierda, así
; «2» ('1','2') va antes que «10» ('2','1','0') y «007» queda como «7» (con claves iguales manda el orden de la FAT).
orden_clave:
        ldx     ord_on
        bne     :+
        rts
:       pha
        jsr     clave_ptr
        pla
        bcc     :+
        rts
:       ldy     #0
        sta     (op),y
        sty     o_s
        iny
        sty     o_d
@c:     ldy     o_s
        lda     (ord_src),y
        beq     @cero
        cmp     #'0'
        bcc     @letra
        cmp     #'9' + 1
        bcs     @letra
        ; racha de cifras: sin los ceros de la izquierda (salvo el último), número de cifras y luego las cifras
@z:     lda     (ord_src),y
        cmp     #'0'
        bne     @sig
        iny
        lda     (ord_src),y
        cmp     #'0'
        bcc     @ult
        cmp     #'9' + 1
        bcc     @z                      ; sigue otra cifra: el cero era de la izquierda
@ult:   dey                             ; el cero es la última cifra: se queda
@sig:   sty     o_s
        ldx     #0
@n:     lda     (ord_src),y
        cmp     #'0'
        bcc     @nf
        cmp     #'9' + 1
        bcs     @nf
        inx
        iny
        bne     @n
@nf:    txa
        cmp     #10
        bcc     :+
        lda     #9                      ; 10 cifras o más: como 9 (no hay nombres así)
:       ora     #'0'
        jsr     poner
@d:     ldy     o_s
        lda     (ord_src),y
        cmp     #'0'
        bcc     @c
        cmp     #'9' + 1
        bcs     @c
        jsr     poner
        inc     o_s
        jmp     @d
@letra: jsr     plegar
        jsr     poner
        inc     o_s
        jmp     @c
@cero:  ldy     o_d                     ; relleno a cero (A = 0)
@z0:    cpy     #CLAVE
        bcs     @fin
        sta     (op),y
        iny
        bne     @z0
@fin:   rts

; A -> byte o_d de la clave (si cabe). Usa Y; no toca X.
poner:  ldy     o_d
        cpy     #CLAVE
        bcs     :+
        sta     (op),y
        inc     o_d
:       rts

; Carácter de la fuente -> carácter de la clave. No toca X ni Y.
plegar: cmp     #'a'
        bcc     @mayus
        cmp     #'z' + 1
        bcs     @mayus
        and     #$DF                    ; a-z -> A-Z
@mayus: cmp     #$80
        bcc     @asc
        sty     op_y
        ldy     cp_tabla + 1            ; con la fuente rusa, $C0-$FF son А-я: solo pasar a mayúscula
        bne     @ruso
        ldy     idioma_cargado          ; con la polaca, sus letras están entre los signos
        cpy     #IDI_POLACO
        bne     @lat
        ldy     #PL_N - 1
@p:     cmp     pl_cod,y
        beq     @pl
        dey
        bpl     @p
@lat:   ldy     op_y
        cmp     #$C0                    ; $C0-$FF (Latin-1): letras con acento -> la letra sin acento (tabla)
        bcc     @asc
        sty     op_y
        tay
        lda     sin_acento - $C0,y
        ldy     op_y
        cmp     #'N' + $80              ; marca de la ñ
        beq     @enie
        bne     @asc
@pl:    tya
        and     #7
        tay
        lda     pl_let,y
        ldy     op_y
        jmp     @asc
@ruso:  ldy     op_y
        cmp     #$A8                    ; Ё, ё: con la Е
        beq     @io
        cmp     #$B8
        beq     @io
        cmp     #$E0
        bcc     @ya
        and     #$DF
        rts
@io:    lda     #$C5
        rts
@asc:   cmp     #'O'                    ; O-Z (y [\]^_`) un puesto más arriba: la ñ va entre N y O
        bcc     @ya
        cmp     #'`' + 1
        bcs     @ya
        clc
        adc     #1
@ya:    rts
@enie:  lda     #'O'
        rts

; Prepara el orden de las ord_n entradas si se guardaron todas sus claves: monta el montículo (no saca nada).
orden_fin:
        lda     #0
        sta     ord_ok
        lda     ord_on
        beq     @fin
        lda     ord_n                   ; ord_n <= ORD_MAX
        cmp     #<(ORD_MAX + 1)
        lda     ord_n+1
        sbc     #>(ORD_MAX + 1)
        bcs     @fin
        lda     ord_n                   ; vacía: nada que ordenar
        ora     ord_n+1
        beq     @fin
        ; ord_idx[i] = i
        lda     #<ord_idx
        sta     oi
        lda     #>ord_idx
        sta     oi+1
        lda     #0
        sta     h_i
        sta     h_i+1
@ini:   ldy     #0
        lda     h_i
        sta     (oi),y
        iny
        lda     h_i+1
        sta     (oi),y
        clc
        lda     oi
        adc     #2
        sta     oi
        bcc     :+
        inc     oi+1
:       inc     h_i
        bne     :+
        inc     h_i+1
:       lda     h_i
        cmp     ord_n
        bne     @ini
        lda     h_i+1
        cmp     ord_n+1
        bne     @ini
        ; montículo: raíz desde n/2 - 1 hasta 0
        lda     ord_n
        sta     h_fin
        lda     ord_n+1
        sta     h_fin+1
        lsr
        sta     h_i+1
        lda     ord_n
        ror
        sta     h_i                     ; h_i = n / 2
@monta: lda     h_i
        ora     h_i+1
        beq     @hecho
        lda     h_i
        bne     :+
        dec     h_i+1
:       dec     h_i
        lda     h_i
        sta     h_raiz
        lda     h_i+1
        sta     h_raiz+1
        jsr     hundir
        jmp     @monta
@hecho: inc     ord_ok
@fin:   rts

; Saca mínimos del montículo (cada uno al final) hasta que la posición h_p de ord_idx esté en su sitio (h_fin <= h_p).
sacar:  lda     h_p
        cmp     h_fin
        lda     h_p+1
        sbc     h_fin+1
        bcs     @ya
        lda     h_fin
        bne     :+
        dec     h_fin+1
:       dec     h_fin
        lda     h_fin
        sta     h_hijo
        lda     h_fin+1
        sta     h_hijo+1
        ora     h_fin
        beq     @ya                     ; quedaba uno
        lda     #0
        sta     h_raiz
        sta     h_raiz+1
        jsr     cambiar                 ; ord_idx[0] <-> ord_idx[fin]
        jsr     hundir
        jmp     sacar
@ya:    rts

; Hunde ord_idx[h_raiz] en el montículo de h_fin elementos.
hundir:
@b:     lda     h_raiz                  ; hijo = 2 x raíz + 1
        asl
        sta     h_hijo
        lda     h_raiz+1
        rol
        sta     h_hijo+1
        inc     h_hijo
        bne     :+
        inc     h_hijo+1
:       lda     h_hijo                  ; ¿hijo >= fin?
        cmp     h_fin
        lda     h_hijo+1
        sbc     h_fin+1
        bcs     @fin
        ; si hijo + 1 < fin y clave(hijo + 1) > clave(hijo): hijo + 1
        lda     h_hijo
        clc
        adc     #1
        tax
        lda     h_hijo+1
        adc     #0
        tay
        txa
        cmp     h_fin
        tya
        sbc     h_fin+1
        bcs     @uno
        lda     h_hijo
        ldx     h_hijo+1
        jsr     leer_idx
        sta     h_b
        stx     h_b+1
        txa
        pha
        lda     h_hijo
        clc
        adc     #1
        pha
        lda     h_hijo+1
        adc     #0
        tax
        pla
        jsr     leer_idx
        sta     h_a
        stx     h_a+1
        pla
        jsr     mayor                   ; ¿clave(h_a) > clave(h_b)?
        bcc     @uno
        inc     h_hijo
        bne     @uno
        inc     h_hijo+1
@uno:   ; si clave(hijo) > clave(raíz): cambiar y seguir
        lda     h_hijo
        ldx     h_hijo+1
        jsr     leer_idx
        sta     h_a
        stx     h_a+1
        lda     h_raiz
        ldx     h_raiz+1
        jsr     leer_idx
        sta     h_b
        stx     h_b+1
        jsr     mayor
        bcc     @fin
        jsr     cambiar
        lda     h_hijo
        sta     h_raiz
        lda     h_hijo+1
        sta     h_raiz+1
        jmp     @b
@fin:   rts

; oi = &ord_idx[A:X]
oi_de:  sta     oi
        stx     oi+1
        asl     oi
        rol     oi+1
        clc
        lda     oi
        adc     #<ord_idx
        sta     oi
        lda     oi+1
        adc     #>ord_idx
        sta     oi+1
        rts

; A:X = ord_idx[A:X]
leer_idx:
        jsr     oi_de
        ldy     #1
        lda     (oi),y
        tax
        dey
        lda     (oi),y
        rts

; ord_idx[h_raiz] <-> ord_idx[h_hijo]
cambiar:
        lda     h_hijo
        ldx     h_hijo+1
        jsr     oi_de
        lda     oi
        sta     op
        lda     oi+1
        sta     op+1
        lda     h_raiz
        ldx     h_raiz+1
        jsr     oi_de
        ldy     #1
@c:     lda     (oi),y
        tax
        lda     (op),y
        sta     (oi),y
        txa
        sta     (op),y
        dey
        bpl     @c
        rts

; Acarreo = 1 si clave(h_a) < clave(h_b) (con claves iguales, si h_a < h_b: orden de la FAT).
mayor:  lda     h_b                     ; clave de b -> clave_a
        sta     ord_k
        lda     h_b+1
        sta     ord_k+1
        jsr     clave_ptr
        ldy     #CLAVE - 1
@c:     lda     (op),y
        sta     clave_a,y
        dey
        bpl     @c
        lda     h_a
        sta     ord_k
        lda     h_a+1
        sta     ord_k+1
        jsr     clave_ptr
        ldy     #0
@m:     lda     clave_a,y
        cmp     (op),y
        bne     @dif                    ; acarreo = 1: clave(b) > clave(a)
        iny
        cpy     #CLAVE
        bne     @m
        lda     h_b                     ; iguales: por k (acarreo = 1 si b > a)
        cmp     h_a
        lda     h_b+1
        sbc     h_a+1
@dif:   rts

; ------------------------------------------------------------------------------------------------ nombres visibles
; Caché de los nombres en los bancos 9-11 (256 records de NOM_TAM bytes por banco): [0-29] = el nombre tal como se
; ve (con la extensión, relleno a 0); [30] = $80 si sigue (la fila rinde «…»); [31] = $10 carpeta / $00 archivo (como
; el bit del directorio). Con ella la página ordenada se rinde sin leer la tarjeta (leer_pagina); al lanzar y en la
; información se restaura el bloque de 16 (pag_pos) y se avanza (traer_k).

; op = el record de la entrada ord_k en la ventana (y su banco puesto). Acarreo = 1 si k >= NOM_MAX.
nom_ptr:
        lda     ord_k+1
        cmp     #>NOM_MAX
        bcs     @fuera
        lda     #NOM_BANCO
        jsr     banco_k
        lda     ord_k
        and     #7
        asl
        asl
        asl
        asl
        asl
        sta     op
        lda     ord_k
        lsr
        lsr
        lsr
        clc
        adc     #>VENT
        sta     op+1
        clc
@fuera: rts

; Guarda el nombre visible de la entrada ord_k: A = $10 carpeta / $00 archivo (como el bit del directorio), el
; nombre en (ord_src). Solo si hay orden (ord_on); acarreo = 1 si k >= NOM_MAX (no se guarda).
orden_nombre:
        ldx     ord_on
        bne     :+
        rts
:       pha
        jsr     nom_ptr                 ; op = el record de ord_k y su banco en la ventana
        pla
        bcs     @fin
        ldy     #NOM_TAM - 1
        sta     (op),y                  ; [31] = tipo ($10 carpeta / $00 archivo)
        lda     #0
        sta     o_d                     ; [0] = la primera letra
        ldx     #0                      ; índice en el nombre
@c:     txa
        tay
        lda     (ord_src),y
        beq     @cero
        ldy     o_d
        sta     (op),y
        iny
        sty     o_d
        cpy     #NOM_TAM - 2            ; 30 letras guardadas ([0-29])
        bcc     @mas
        inx
        txa
        tay
        lda     (ord_src),y             ; ¿sigue el nombre (la letra 31)?
        beq     @nada
        lda     #$80
@nada:  ldy     #NOM_TAM - 2
        sta     (op),y                  ; [30]: $80 si el nombre sigue
        rts
@mas:   inx
        bne     @c
@cero:  lda     #0                      ; relleno a 0 hasta el flag (con él a 0)
        ldy     o_d
@z:     cpy     #NOM_TAM - 1
        bcs     @fin
        sta     (op),y
        iny
        bne     @z
@fin:   rts

; A:X = k -> src = el nombre visible de la caché (con su banco en la ventana) y tmp2 = el tipo ($10 carpeta /
; $00 archivo). Acarreo = 1 si no está (k >= NOM_MAX; ord_k queda con k). Solo con ord_ok (leer_pagina).
orden_nom_traer:
        sta     ord_k
        stx     ord_k+1
        jsr     nom_ptr
        bcs     @no
        lda     op
        sta     src
        lda     op+1
        sta     src+1
        ldy     #NOM_TAM - 1
        lda     (op),y                  ; tipo
        sta     tmp2
        rts
@no:    sec
        rts

; ------------------------------------------------------------------------------------------------ consultas
; A:X (puesto i) -> A:X (k). Sin orden, k = i. Ordena lo que falte hasta ese puesto (cambia la ventana y ord_k).
orden_k:
        ldy     ord_ok
        beq     @igual
        sta     h_p
        stx     h_p+1
        clc                             ; h_p = n - 1 - i
        lda     ord_n
        sbc     h_p
        sta     h_p
        lda     ord_n+1
        sbc     h_p+1
        sta     h_p+1
        jsr     sacar
        lda     h_p
        ldx     h_p+1
        jmp     leer_idx
@igual: rts

; A:X (k) -> A:X (puesto i cuya entrada es k). Sin orden, o si no está, i = k. Ordena solo hasta encontrarla.
orden_puesto:
        sta     h_bus
        stx     h_bus+1
        ldy     ord_ok
        beq     @igual
        lda     #0
        sta     h_i
        sta     h_i+1
@b:     lda     h_i                     ; ¿i = n?
        cmp     ord_n
        bne     :+
        lda     h_i+1
        cmp     ord_n+1
        beq     @igual
:       lda     h_i
        ldx     h_i+1
        jsr     orden_k
        cmp     h_bus
        bne     @sig
        cpx     h_bus+1
        beq     @hay
@sig:   inc     h_i
        bne     @b
        inc     h_i+1
        bne     @b
@hay:   lda     h_i
        ldx     h_i+1
        rts
@igual: lda     h_bus
        ldx     h_bus+1
        rts

; A = primera letra de la clave del puesto A:X (con el tipo delante: carpetas < archivos). Solo con ord_ok.
orden_letra:
        jsr     orden_k
        sta     ord_k
        stx     ord_k+1
        jsr     clave_ptr
        ldy     #0
        lda     (op),y                  ; 0 carpeta / 1 archivo
        asl
        asl
        asl
        asl
        asl
        asl
        asl
        sta     op_y
        iny
        lda     (op),y
        cmp     #'0'                    ; los que empiezan por un número ('1'-'9': número de cifras), un solo grupo
        bcc     :+
        cmp     #'9' + 1
        bcs     :+
        lda     #'0'
:       ora     op_y                    ; bit 7 = archivo
        rts

        .segment "RODATA"
; $C0-$FF de la fuente (Latin-1): cada letra con acento, la letra sin acento (la ñ lleva la marca N + $80; Ø y ø, O; Æ, Ð, Þ, ß, ×
; y ÷ se quedan como están: caen detrás de la Z)
PL_N = 16                       ; ĄĆĘŁŃŚŹŻ y las minúsculas: sus códigos están seguidos en la tabla de nombres de la fuente polaca, desde la 21
pl_cod = cp_tabla + 2 + 2 * CP_MAX + 21     ; (fuente.py: PL_INI)
pl_let: .byte   "ACELNSZZ"
        .export sin_acento
sin_acento:
        .byte   'A', 'A', 'A', 'A', 'A', 'A', $C6, 'C', 'E', 'E', 'E', 'E', 'I', 'I', 'I', 'I'
        .byte   $D0, 'N' + $80, 'O', 'O', 'O', 'O', 'O', $D7, 'O', 'U', 'U', 'U', 'U', 'Y', $DE, $DF
        .byte   'A', 'A', 'A', 'A', 'A', 'A', $C6, 'C', 'E', 'E', 'E', 'E', 'I', 'I', 'I', 'I'
        .byte   $D0, 'N' + $80, 'O', 'O', 'O', 'O', 'O', $F7, 'O', 'U', 'U', 'U', 'U', 'Y', $DE, 'Y'

        .segment "GRANDE"
op_y:       .res 1
o_s:        .res 1              ; orden_clave: índice en el nombre
o_d:        .res 1              ; orden_clave: índice en la clave
