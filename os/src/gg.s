; gg.s — trucos Game Genie: se aplican al lanzar un .nes y tienen su pantalla (Start). GPL-3.0-or-later, código propio.
;
; Overlay 3 (segmento GGOVL; overlay.s lo lee de la tarjeta al banco 8, $7000, justo antes de cada llamada). Al lanzar
; un .nes aplica siempre los parches de compatibilidad (compat: protecciones que leen $41xx, que no llega en el N8 de NES). Con la opción
; «Trucos Game Genie» en Sí (opc_bits bit 7; de fábrica No) y si existe EDFC/GG/<nombre de la ROM sin extensión>.txt, parchea la
; copia de la PRG que lanzar.s acaba de dejar en la SRAM (por la ventana $4800, reg 128 = PRG A18..A11) antes de saltar al juego.
; No toca la tarjeta (solo lee) ni el FPGA más que ese reg. Tabla de saltos en $7010:
;   0 gg_aplicar   (lanzar.s, en @copiado, solo con .nes) aplica los trucos activados. Siempre vuelve; no da error.
;   1 gg_pantalla  (Start sobre un juego, principal.s) la pantalla de trucos del juego: A activa o desactiva el elegido, B vuelve al
;                  menú (no vuelve a quien llama: salta al bucle del menú) y Start vuelve a quien llama, que lanza el juego. Si el
;                  juego no es un .nes, no tiene archivo o este no tiene ningún truco, vuelve sin tocar la pantalla.
;   2 gg_aviso     (A sobre un juego, principal.s) con trucos activados, enseña dos líneas (filas 26 y 27) durante ~2 s o hasta un
;                  botón: cuántos hay activados y cuántos no válidos. Acarreo = 0 si lo ha
;                  enseñado: sigue a la vista mientras carga el juego (lanzar.s: l_vista). (Los resultados «aplicado / no
;                  encontrado» no se pueden enseñar antes de lanzar —solo se saben con la PRG ya copiada, cuando el FPGA ya no tiene la fuente del OS—: los
;                  guarda N8GG y los enseña la pantalla de trucos.)
; El nombre del juego (pt_corto, pt_nom, pt_lfn, pt_len) lo prepara quien llama (partida_nombre).
;
; El archivo (como mucho 2 KiB, líneas con LF o CR LF; el último puede no llevar salto). Cada línea, sin distinguir
; mayúsculas y con espacios o tabuladores delante:
;   - Código Game Genie de 6 u 8 letras de APZLGITYEOXUKSVN, terminado por fin de línea, espacio, tab, «+», «,» o «#»;
;     se ignoran los «-» dentro del código (SXIO-PO). Varios códigos por línea: SXIOPO+SZXLVK, SXIOPO SZXLVK vidas.
;     El primer token que no es un código empieza el comentario.
;   - Crudo: HHHH:VV o HHHH?CC:VV (hex; con la comparación CC), con la misma terminación. HHHH tiene que ser >= $8000.
;   - Vacías y las que empiezan por «#» o «;» se ignoran sin más.
; Cada línea con códigos es UN TRUCO (con todos sus códigos juntos); su nombre es el texto que sigue a los códigos (sin el «#» ni
; espacios de delante y detrás; sin él, los códigos). Una línea que no es comentario y cuyo primer token no es un código es un
; truco no válido. Como mucho 16 trucos (las filas de la pantalla) y 32 códigos; lo que pase, se ignora.
;
; Aplicar (P = tamaño de la PRG):
;   con comparación (8 letras o ?CC): en cada página de 8 KiB, el byte de A & $1FFF; si es CC, pasa a VV. Aplicado si cambió
;     en alguna página.
;   sin comparación: P <= 32 KiB -> (A - $8000) & (P - 1); P > 32 KiB y A >= $C000 -> el último banco de 16 KiB
;     (fijo en UxROM, MMC1 modo 3, MMC3 modo 0...); P > 32 KiB y A < $C000 -> saltado (no se sabe qué banco hay).
;   Los trucos que el usuario ha desactivado (máscara de N8GT) no se tocan ni se cuentan.
;
; Banco 8 (PRG-RAM con pila):
;   $6280 N8GG, el resultado del último lanzamiento: "N8GG", +4..+7 códigos leídos, aplicados, saltados y no válidos, +8 suma
;     ($5A + los cuatro), +9..+12 la clave del juego, +13 trucos del archivo (0-16), +14..+17 el resultado de cada truco, 2 bits
;     (truco i: byte 14 + i/4, bits 2 x (i mod 4); 0 = sin resultado o desactivado, 1 aplicado, 2 no encontrado —comparación que
;     no casó o saltado—, 3 no válido) y +18 suma ($5A + los bytes +9..+17). overlay.s pone a cero la firma antes de cargar el
;     overlay: un registro viejo nunca parece de este lanzamiento.
;   $6210 N8GT, los trucos desactivados de los últimos 16 juegos: "N8GT", 16 entradas de 6 bytes (clave del juego, 4 bytes; máscara,
;     2 bytes, bit i a 1 = el truco i desactivado), la más reciente primero, y en +100 la suma ($5A + los 96 bytes de las entradas).
;     Un juego que no está tiene todos activados. Hasta $6274: el hueco libre entre N8BK ($6200, 15 bytes) y N8GG ($6280).
;   La clave es el resumen de 32 bits (h = h x 33 + c, h0 = 5381) de los 8 primeros caracteres de pt_corto: el nombre 8.3 o, con
;   nombre largo, las 8 cifras hexadecimales de su resumen (partida.s).
;
; Buscar el archivo: EDFC/GG, y en ella la entrada con el nombre de la ROM (el de partida.s, pt_nom y pt_corto) con la
; extensión cambiada a «txt» (con nombre largo, comparando el largo; si no, el 8.3). Se restaura «srm» al acabar.
;
; Pantalla de trucos: la lista se pinta con la pantalla apagada mientras se lee el archivo (no se guardan los nombres), una fila por
; truco: «[x] nombre   resultado». Las filas se cuentan desde la 6; la elegida va en rojo (REG_ROJA). Como en opciones.s, con la
; pantalla encendida solo se escribe en la PPU justo tras la NMI (el cuadrito de la casilla).

        .setcpu "6502"
        .include "os.inc"
        .include "textos_ids.inc"

        .import abrir_edfc, dir_buscar, dir_siguiente, dir_abrir, arch_abrir, arch_avanzar, arch_lba, arch_tam
        .import lfn_val, igual_largo, igual_corto, pt_lfn, pt_corto, pt_nom, pt_len, l_prg16
        .importzp l_mapper, l_n20
        .import l_cfg, pt_eep_tam, pt_sect_nueva, tz
        .import sd_leer_sector
        .import opc_bits, ppu_dir, espacio, sin_scroll, repetir, subir_filas, reencender, pintar_fijos, compon_ayuda
        .import fila_roja, fila_info
        .importzp sd_lba, sd_ptr, nombre, dir_ent
        .import ovl_entrada0, lang_sector, sector, fat_error, idioma_cargado, ucs_a_fuente, lfn_lo
        .importzp ptr, nmis, botones, antes, nuevos, fila_sub, filas_pend, sel_ant

REG_PRG  = 128
VENTANA  = $4800
BUF      = $6600                ; un sector del archivo (banco 8)
REG      = $6280                ; el registro N8GG
TAB      = $6210                ; la tabla N8GT
MAX_COD  = 32
MAX_TRU  = 16
MAX_ARCH = 2048
NT       = $2000
FILA_L0  = 6                    ; la fila de la pantalla del primer truco
; g_modo
MODO_APLICA   = 0               ; lanzando: aplica los códigos de los trucos activados
MODO_LISTA    = 1               ; pantalla de trucos: pinta una fila por truco
MODO_CUENTA   = 2               ; aviso: solo cuenta (g_on, g_inv)
MODO_SOLO_HAY = 3               ; solo mira si el archivo existe (g_hallado)

        .segment "FDSBSS"
g_rest:     .res 2              ; bytes del archivo que faltan por servir
g_pos:      .res 2              ; posición en el búfer (512 = vacío)
g_ini:      .res 1              ; 0 = aún no se ha leído el primer sector
g_len:      .res 1              ; caracteres de la línea
linea:      .res 97             ; la línea (96 caracteres como mucho, y $00)
gn:         .res 8              ; las letras del código, 0-15
g_n:        .res 1              ; letras / posición
g_addr:     .res 2
g_val:      .res 1
g_cmp:      .res 1
g_hay:      .res 1              ; 1 = lleva comparación
g_t:        .res 1
g_t2:       .res 1
g_o:        .res 3              ; desplazamiento en la PRG
g_p:        .res 1              ; página de 8 KiB
g_cambio:   .res 1
g_pags:     .res 1              ; páginas de 8 KiB de la PRG
g_pl:       .res 1              ; posición en la línea (por donde va el siguiente código)
g_modo:     .res 1
g_hallado:  .res 1              ; 1 = el archivo existe (MODO_SOLO_HAY)
g_ntr:      .res 1              ; trucos vistos (la línea de ahora es el g_ntr)
g_ncod:     .res 1              ; códigos válidos de la línea
g_res:      .res 1              ; resultado de la línea: 0 nada, 1 aplicado, 2 no encontrado, 3 no válido (el mayor de sus códigos)
g_nom:      .res 1              ; dónde empieza el nombre en la línea ($FF = no lo hay)
g_dis:      .res 1              ; 1 = el truco de la línea está desactivado
g_mask:     .res 2              ; trucos desactivados (bit i a 1). Seguidos g_mask y g_invm
g_invm:     .res 2              ; trucos no válidos
g_key:      .res 4
g_k2:       .res 4
g_pos8:     .res 1              ; N8GT: desplazamiento de la entrada del juego (6 x n), $FF = no está
g_m2:       .res 2
g_okreg:    .res 1              ; 1 = N8GG es de este juego
g_on:       .res 1              ; trucos activados y válidos
g_inv:      .res 1              ; trucos no válidos
g_sel:      .res 1              ; el truco elegido en la pantalla
g_e:        .res 1              ; fin del nombre en la línea
g_w:        .res 1              ; columnas del nombre (15 con resultado, 26 sin él)
g_w1:       .res 1              ; g_w - 1 (la del «…»)
g_rt:       .res 1              ; el texto del resultado de la fila (1-3), 0 = sin resultado
g_num:      .res 1
g_pa:       .res 2              ; dirección de la PPU de una fila del aviso
g_ce:       .res 1              ; compat: la entrada de ctab

        .segment "GGOVL"
        ovl_cabecera OVL_GG
        jmp     gg_lanzar               ; $7010
        jmp     gg_pantalla             ; $7013
        jmp     gg_aviso                ; $7016
        jmp     eep_tam_partida         ; $7019 (lanzar.s: el tamaño de la partida nueva)

.macro asl4
        asl
        asl
        asl
        asl
.endmacro

.macro cuenta n                 ; n = 4..7: contador del registro (saturado en 255)
        lda     REG + n
        cmp     #$FF
        beq     :+
        inc     REG + n
:
.endmacro

; Al lanzar un .nes (lanzar.s: gg_aplicar): los parches y los trucos y, con «Save states» en Sí (N8OP +17, con +18 = su suma
; + $A5; opciones.s), encadena el overlay de los save states (ss.s: lo lee encima de este y salta a su entrada; vuelve a
; lanzar.s). Es lo último que se carga en la ranura de los overlays antes de saltar al juego: el overlay 4 se queda ahí
; mientras dura (ss_prog.s). El de la EEPROM, lanzar.s lo carga antes.
OPC_SS = $6131
gg_lanzar:
.ifdef REG9_JUEGO
        ; Diagnóstico (make -C os N8_REG9_JUEGO=8, o 24 = $18): los bits del reg 9 del CPLD que el 1.26 pone al lanzar con
        ; save states (bit 3 con la opción, bit 4 siempre). ¿Deja que la FPGA vea el mando en la NES? Sin medir. Aquí y no
        ; en ram_lanzar porque la ROM residente está llena; después solo se escriben registros de la FPGA.
        lda     #9
        sta     REG_SEL
        lda     REG_DAT
        ora     #REG9_JUEGO
        sta     REG_DAT
.endif
        jsr     gg_aplicar
        lda     OPC_SS
        cmp     #2
        bcs     @no
        tax
        adc     #$A5                    ; (acarreo = 0)
        cmp     OPC_SS + 1
        bne     @no
        txa
        beq     @no
        lda     #OVL_EEP                ; (ss.s va en la ranura de la EEPROM: ss_preparar es su entrada 0)
        jmp     ovl_entrada0
@no:    rts

; Con la PRG ya en la SRAM: los parches de compatibilidad (siempre) y, con la opción en Sí, los trucos activados del juego,
; con el resultado en N8GG.
gg_aplicar:
        jsr     compat
        lda     opc_bits                ; bit 7: «Trucos Game Genie» en Sí
        bmi     :+
        rts
:
        ldx     #3
@f:     lda     firma,x
        sta     REG,x
        dex
        bpl     @f
        lda     #0
        ldx     #14
@z:     sta     REG + 4,x               ; +4..+18
        dex
        bpl     @z
        sta     g_modo                  ; MODO_APLICA
        sta     g_ntr
        jsr     clave
        ldx     #3
@k:     lda     g_key,x
        sta     REG + 9,x
        dex
        bpl     @k
        jsr     gt_buscar               ; los trucos que el usuario tiene desactivados
        jsr     trabajo
        lda     g_ntr
        sta     REG + 13
        lda     #$5A
        clc
        adc     REG + 4
        adc     REG + 5
        adc     REG + 6
        adc     REG + 7
        sta     REG + 8
        jsr     suma_reg
        sta     REG + 18
        rts

; A = $5A + los bytes REG+9..REG+17.
suma_reg:
        lda     #$5A
        ldx     #8
@l:     clc
        adc     REG + 9,x
        dex
        bpl     @l
        rts

; Busca el archivo y lo recorre (según g_modo: aplica sus códigos, o lo lista para la pantalla de trucos, o solo mira si está:
; g_hallado = 1). Cualquier fallo: vuelve.
trabajo:
        lda     pt_lfn
        bne     @largo
        ; ---- nombre 8.3: ZELDA.NES -> ZELDA.TXT (y de vuelta a SRM)
        lda     #'T'
        sta     pt_corto + 8
        lda     #'X'
        sta     pt_corto + 9
        lda     #'T'
        sta     pt_corto + 10
        jsr     buscar_y_aplicar
        lda     #'S'
        sta     pt_corto + 8
        lda     #'R'
        sta     pt_corto + 9
        lda     #'M'
        sta     pt_corto + 10
        rts
@largo: ldx     #0                      ; nombre largo: .srm -> .txt
        jsr     ext
        jsr     buscar_y_aplicar
        ldx     #3
; Los tres últimos caracteres del nombre largo (pt_nom, UCS-2, pt_len caracteres) = ext_tab[X..X+2].
ext:    lda     pt_len
        sec
        sbc     #3
        sta     nombre
        lda     #0
        sta     nombre + 1
        asl     nombre
        rol     nombre + 1
        clc
        lda     nombre
        adc     #<pt_nom
        sta     nombre
        lda     nombre + 1
        adc     #>pt_nom
        sta     nombre + 1
        ldy     #0
@l:     lda     ext_tab,x
        sta     (nombre),y
        iny
        iny
        inx
        cpy     #6
        bne     @l
        rts

buscar_y_aplicar:
        jsr     abrir_edfc
        bcc     :+
@nf:    rts
:       lda     #<n_gg
        sta     nombre
        lda     #>n_gg
        sta     nombre + 1
        jsr     dir_buscar
        bcs     @nf
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        beq     @nf                     ; no es una carpeta
        jsr     dir_abrir
@sig:   jsr     dir_siguiente
        bcs     @nf
        ldy     #11
        lda     (dir_ent),y
        and     #$18                    ; carpetas y etiqueta: no
        bne     @sig
        lda     pt_lfn
        bne     @largo
        jsr     igual_corto
        bne     @sig
        beq     @hay
@largo: lda     lfn_val
        beq     @sig
        jsr     igual_largo
        bne     @sig
@hay:   jsr     arch_abrir
        lda     g_modo
        cmp     #MODO_SOLO_HAY
        bne     :+
        inc     g_hallado
        rts
:
        ; ---- bytes que se leen: como mucho 2 KiB
        lda     arch_tam + 2
        ora     arch_tam + 3
        bne     @tope
        lda     arch_tam + 1
        cmp     #>MAX_ARCH
        bcc     @tam
@tope:  lda     #<MAX_ARCH
        sta     g_rest
        lda     #>MAX_ARCH
        sta     g_rest + 1
        bne     @ini
@tam:   lda     arch_tam
        sta     g_rest
        lda     arch_tam + 1
        sta     g_rest + 1
@ini:   lda     #0
        sta     g_ini
        sta     g_pos
        lda     #2
        sta     g_pos + 1               ; búfer vacío
        lda     l_prg16
        asl
        sta     g_pags                  ; páginas de 8 KiB
@lin:   lda     g_ntr
        cmp     #MAX_TRU
        bcs     @no                     ; ya hay 16 trucos: los demás se ignoran
        lda     g_modo
        bne     @leer                   ; (al listar, REG no cuenta)
        lda     REG + 4
        cmp     #MAX_COD
        bcs     @no
@leer:  jsr     leer_linea
        bcs     @no
        jsr     parsear
        jmp     @lin
@no:    rts

; ---------------------------------------------------------------------------------------------- lectura
; A = el siguiente byte del archivo; acarreo = 1 si no hay más (o falla la tarjeta).
getc:   lda     g_rest
        ora     g_rest + 1
        beq     @eof
        lda     g_pos + 1
        cmp     #2
        bcc     @ok
        lda     g_ini
        beq     @leer
        jsr     arch_avanzar
        bcs     @eof
@leer:  inc     g_ini
        ldx     #3
@c:      lda    arch_lba,x
        sta     sd_lba,x
        dex
        bpl     @c
        lda     #<BUF
        sta     sd_ptr
        lda     #>BUF
        sta     sd_ptr + 1
        jsr     sd_leer_sector
        bcs     @eof
        lda     #0
        sta     g_pos
        sta     g_pos + 1
@ok:    ldx     g_pos
        lda     g_pos + 1
        bne     @alto
        lda     BUF,x
        jmp     @sirve
@alto:  lda     BUF + 256,x
@sirve: inc     g_pos
        bne     :+
        inc     g_pos + 1
:       ldx     g_rest
        bne     :+
        dec     g_rest + 1
:       dec     g_rest
        clc
        rts
@eof:   sec
        rts

; Una línea en `linea` (96 caracteres como mucho, acabada en $00; sin CR). Acarreo = 1 si no queda nada.
leer_linea:
        lda     #0
        sta     g_len
@c:     jsr     getc
        bcs     @eof
        cmp     #10
        beq     @fin
        cmp     #13
        beq     @c
        ldx     g_len
        cpx     #96
        bcs     @c                      ; lo que sobra se descarta
        sta     linea,x
        inc     g_len
        bne     @c
@eof:   lda     g_len
        beq     @nada
@fin:   ldx     g_len
        lda     #0
        sta     linea,x
        clc
        rts
@nada:  sec
        rts

; ---------------------------------------------------------------------------------------------- interpretar
; A = carácter -> mayúscula si es letra minúscula.
mayus:  cmp     #'a'
        bcc     @ya
        cmp     #'z' + 1
        bcs     @ya
        and     #$DF
@ya:    rts

; Z = 1 si el carácter A cierra un código (fin de línea, espacio, tab, «+», «,» o «#»).
es_fin: cmp     #0
        beq     @si
        cmp     #' '
        beq     @si
        cmp     #9
        beq     @si
        cmp     #'+'
        beq     @si
        cmp     #','
        beq     @si
        cmp     #'#'
@si:    rts

; A = letra (mayúscula) -> A = su valor 0-15 con acarreo = 0, o acarreo = 1 si no es de APZLGITYEOXUKSVN.
valor_letra:
        ldy     #15
@b:     cmp     letras,y
        beq     @si
        dey
        bpl     @b
        sec
        rts
@si:    tya
        clc
        rts

; A = cifra hexadecimal (mayúscula) -> A = valor y acarreo = 0, o acarreo = 1.
hex:    cmp     #'0'
        bcc     @no
        cmp     #'9' + 1
        bcc     @num
        cmp     #'A'
        bcc     @no
        cmp     #'F' + 1
        bcs     @no
        sbc     #'A' - 11               ; (acarreo = 0 aquí: A - 'A' + 10)
        clc
        rts
@num:   sec
        sbc     #'0'
        clc
        rts
@no:    sec
        rts

; Dos cifras en linea[X], linea[X+1] -> A (X avanza 2). Acarreo = 1 si no son hexadecimales.
hex2:   lda     linea,x
        jsr     mayus
        jsr     hex
        bcs     @no
        asl4
        sta     g_t
        inx
        lda     linea,x
        jsr     mayus
        jsr     hex
        bcs     @no
        ora     g_t
        inx
        clc
        rts
@no:    sec
        rts

; Una línea: códigos seguidos, separados por espacios, tabs, «+» o «,» (en las letras se ignoran los «-»). Se leen tokens
; mientras cada uno sea un código válido; el primero que no lo es empieza el comentario (y, si es el primero de la línea, hace
; de ella un truco no válido). Un token de solo letras Game Genie de otra longitud, o un crudo con la dirección < $8000, cuenta
; como no válido (y acaba la línea). Al acabar: fin_linea.
parsear:
        lda     #0
        sta     g_pl
        sta     g_ncod
        sta     g_res
        lda     #$FF
        sta     g_nom
        ldx     g_ntr                   ; ¿el truco de esta línea está desactivado?
        jsr     dis_test
        beq     :+
        lda     #1
:       sta     g_dis
@tok:   ldx     g_pl
@b:     lda     linea,x
        beq     @fe
        cmp     #' '
        beq     @sp
        cmp     #9
        beq     @sp
        cmp     #'+'
        beq     @sp
        cmp     #','
        bne     @t
@sp:    inx
        bne     @b
@t:     cmp     #'#'
        beq     @cm
        cmp     #';'
        beq     @cm
        stx     g_t2                    ; el principio del código
        lda     #0
        sta     g_n
@g:     lda     linea,x
        jsr     mayus
        cmp     #'-'
        beq     @gui
        jsr     valor_letra
        bcs     @fing
        ldy     g_n
        cpy     #8
        bcs     @mas                    ; más de 8 letras: no vale (se sigue contando)
        sta     gn,y
@mas:   inc     g_n
@gui:   inx
        bne     @g
@fing:  lda     linea,x
        jsr     es_fin
        bne     @crudo
        lda     g_n
        beq     @crudo                  ; ni una letra (solo guiones): no es un código
        cmp     #6
        beq     @g6
        cmp     #8
        beq     @g6
        jsr     inval                   ; solo letras, de otra longitud
@fe:    jmp     fin_linea
@cm:    inx                             ; el comentario: el nombre del truco
        stx     g_nom
        jmp     fin_linea
@g6:    stx     g_pl
        jsr     gg_decodificar
        jmp     @tok
@crudo: ldx     g_t2
        jsr     hex2
        bcs     @fin
        sta     g_addr + 1
        jsr     hex2
        bcs     @fin
        sta     g_addr
        lda     #0
        sta     g_hay
        lda     linea,x
        cmp     #'?'
        bne     @dp
        inx
        jsr     hex2
        bcs     @fin
        sta     g_cmp
        inc     g_hay
        lda     linea,x
@dp:    cmp     #':'
        bne     @fin
        inx
        jsr     hex2
        bcs     @fin
        sta     g_val
        lda     linea,x
        jsr     es_fin
        bne     @fin
        stx     g_pl
        lda     g_addr + 1
        bpl     @bajo
        jsr     aplicar                 ; >= $8000
        jmp     @tok
@bajo:  jsr     inval
        jmp     fin_linea
@fin:   lda     g_t2                    ; no es un código: aquí empieza el comentario (el nombre)
        sta     g_nom
        lda     g_ncod
        bne     @fe
        lda     #3                      ; y es la primera cosa de la línea: truco no válido
        sta     g_res
        bne     @fe

; Un código no válido: la línea queda no válida (y se cuenta, salvo al listar).
inval:  lda     #3
        sta     g_res
        lda     g_modo
        bne     @r
        cuenta  7
@r:     rts

; Al acabar de leer una línea. Una línea sin códigos ni errores (vacía o comentario) no es un truco.
fin_linea:
        lda     g_ncod
        ora     g_res
        beq     @r
        lda     g_modo
        bne     @lista
        lda     g_dis                   ; lanzando: el resultado del truco a N8GG (los desactivados, sin resultado)
        beq     :+
        lda     #0
        sta     g_res
:       jsr     res_poner
        jmp     @sig
@lista: lda     g_res
        cmp     #3
        bne     @val
        ldx     g_ntr
        jsr     inv_set
        inc     g_inv
        bne     @dib
@val:   lda     g_dis
        bne     @dib
        inc     g_on
@dib:   lda     g_modo
        cmp     #MODO_LISTA
        bne     @sig
        jsr     fila_truco
@sig:   inc     g_ntr
@r:     rts

; REG+14+(g_ntr/4) |= g_res << 2 x (g_ntr mod 4)
res_poner:
        lda     g_ntr
        lsr
        lsr
        tay
        lda     g_ntr
        and     #3
        tax
        lda     g_res
@l:     cpx     #0
        beq     @d
        asl
        asl
        dex
        jmp     @l
@d:     ora     REG + 14,y
        sta     REG + 14,y
        rts

; A = truco (0-15) -> A = su resultado (0-3) del N8GG.
res_get:
        pha
        lsr
        lsr
        tay
        pla
        and     #3
        tax
        lda     REG + 14,y
@l:     cpx     #0
        beq     @d
        lsr
        lsr
        dex
        jmp     @l
@d:     and     #3
        rts

; El bit de X (0-15) en g_mask / g_invm: bitop masc, operación, guardar.
.macro bitop masc, op, guarda
        txa
        and     #7
        tay
        lda     bits,y
        cpx     #8
        bcs     :+
        op      masc
.if guarda
        sta     masc
.endif
        rts
:       op      masc + 1
.if guarda
        sta     masc + 1
.endif
        rts
.endmacro
dis_test: bitop g_mask, and, 0          ; Z = 1 si el truco X está activado
inv_test: bitop g_invm, and, 0          ; Z = 1 si es válido
inv_set:  bitop g_invm, ora, 1
dis_flip: bitop g_mask, eor, 1
bits:   .byte   1, 2, 4, 8, 16, 32, 64, 128

; Letras (gn[0..g_n-1]) -> dirección, valor y comparación.
gg_decodificar:
        ; dirección alta = $80 | (n3 & 7) << 4 | (n5 & 7) | (n4 & 8)
        lda     gn + 3
        and     #7
        asl4
        sta     g_t
        lda     gn + 5
        and     #7
        ora     g_t
        sta     g_t
        lda     gn + 4
        and     #8
        ora     g_t
        ora     #$80
        sta     g_addr + 1
        ; dirección baja = (n2 & 7) << 4 | (n1 & 8) << 4 | (n4 & 7) | (n3 & 8)
        lda     gn + 2
        and     #7
        asl4
        sta     g_t
        lda     gn + 1
        and     #8
        asl4
        ora     g_t
        sta     g_t
        lda     gn + 4
        and     #7
        ora     g_t
        sta     g_t
        lda     gn + 3
        and     #8
        ora     g_t
        sta     g_addr
        ; valor = (n1 & 7) << 4 | (n0 & 8) << 4 | (n0 & 7) | (n5 o n7 & 8)
        lda     #5
        ldy     g_n
        cpy     #8
        bne     :+
        lda     #7
:       ldx     #1
        ldy     #0
        jsr     mezcla
        sta     g_val
        lda     #0
        sta     g_hay
        lda     g_n
        cmp     #8
        beq     :+
        jmp     aplicar
:       inc     g_hay
        ; comparación = (n7 & 7) << 4 | (n6 & 8) << 4 | (n6 & 7) | (n5 & 8)
        ldx     #7
        ldy     #6
        lda     #5
        jsr     mezcla
        sta     g_cmp
        jmp     aplicar

; ((gn[X] & 7) << 4) | ((gn[Y] & 8) << 4) | (gn[Y] & 7) | (gn[A] & 8)
mezcla: sta     g_t2
        lda     gn,x
        and     #7
        asl4
        sta     g_t
        lda     gn,y
        and     #8
        asl4
        ora     g_t
        sta     g_t
        lda     gn,y
        and     #7
        ora     g_t
        sta     g_t
        ldx     g_t2
        lda     gn,x
        and     #8
        ora     g_t
        rts

; ---------------------------------------------------------------------------------------------- aplicar
; g_addr ($8000-$FFFF), g_val, g_hay y g_cmp.
aplicar:
        inc     g_ncod                  ; (códigos válidos de la línea)
        lda     g_modo
        bne     @ret                    ; listando: no se toca la PRG
        lda     g_dis
        bne     @ret                    ; truco desactivado: no se aplica ni se cuenta
        lda     REG + 4
        cmp     #MAX_COD
        bcc     :+
@ret:   rts                             ; ya hay 32: los demás se ignoran
:       cuenta  4                       ; leídos
        lda     g_hay
        bne     @cmp
        ; ---- sin comparación
        lda     l_prg16
        cmp     #3
        bcs     @grande
        ; PRG de 16 o 32 KiB: (A - $8000) & (P - 1)
        lda     g_addr + 1
        and     #$7F
        ldx     l_prg16
        cpx     #2
        beq     :+
        and     #$3F
:       sta     g_o + 1
        lda     g_addr
        sta     g_o
        lda     #0
        sta     g_o + 2
        bpl     @poke
@grande:
        lda     g_addr + 1
        cmp     #$C0
        bcs     :+
        jmp     saltado                 ; en $8000-$BFFF: no se sabe qué banco hay
:       lda     l_prg16                 ; último banco de 16 KiB: ((P16 - 1) << 14) | (A & $3FFF)
        sec
        sbc     #1
        pha
        lsr
        lsr
        sta     g_o + 2
        pla
        and     #3
        asl
        asl
        asl
        asl
        asl
        asl
        sta     g_t
        lda     g_addr + 1
        and     #$3F
        ora     g_t
        sta     g_o + 1
        lda     g_addr
        sta     g_o
@poke:  jsr     acceso
        lda     g_val
        sta     (nombre),y
        cuenta  5
        lda     #1
        jmp     res_max
        ; ---- con comparación: cada página de 8 KiB
@cmp:   lda     #0
        sta     g_p
        sta     g_cambio
@pag:   lda     g_p                     ; desplazamiento = p << 13 | (A & $1FFF)
        lsr
        lsr
        lsr
        sta     g_o + 2
        lda     g_p
        and     #7
        asl
        asl
        asl
        asl
        asl
        sta     g_t
        lda     g_addr + 1
        and     #$1F
        ora     g_t
        sta     g_o + 1
        lda     g_addr
        sta     g_o
        jsr     acceso
        lda     (nombre),y
        cmp     g_cmp
        bne     @sig
        lda     g_val
        sta     (nombre),y
        inc     g_cambio
@sig:   inc     g_p
        lda     g_p
        cmp     g_pags
        bne     @pag
        lda     g_cambio
        beq     saltado
        cuenta  5
        lda     #1
        jmp     res_max
saltado:
        cuenta  6
        lda     #2
; g_res = max(g_res, A): aplicado (1) < no encontrado (2) < no válido (3)
res_max:
        cmp     g_res
        bcc     :+
        sta     g_res
:       rts

; Pone el reg 128 y `nombre` (zp) en la ventana para el desplazamiento g_o (24 bits); Y = 0.
acceso: lda     g_o + 1
        lsr
        lsr
        lsr
        sta     g_t
        lda     g_o + 2
        asl
        asl
        asl
        asl
        asl
        ora     g_t
        ldx     #REG_PRG
        stx     REG_SEL
        sta     REG_DAT
        ldx     #0
        stx     REG_SEL                 ; el dato SPI otra vez en $4401
        lda     g_o + 1
        and     #7
        ora     #>VENTANA
        sta     nombre + 1
        lda     g_o
        sta     nombre
        ldy     #0
        rts

; ---------------------------------------------------------------------------------------------- parches de compatibilidad
; Juegos con una protección que lee registros del mapper en $4000-$41FF: en el N8 de NES esas lecturas no llegan a la CPU
; (ve el bus abierto, docs/hardware-fpga.md) y el juego se cuelga. Se anula la comprobación en la copia de la PRG. Cada
; entrada de ctab (9 bytes): mapper (de 8 bits, sin NES 2.0 alto), banco de 2 KiB de la PRG (reg 128), dirección en la
; ventana, 4 bytes que tiene que haber ahí (si no, es otra versión: no se toca) y el byte nuevo para la posición +2.
compat:
        lda     l_n20
        and     #$0F
        bne     @fin                    ; mapper de más de 8 bits
        ldx     #0
@e:     stx     g_ce
        lda     ctab,x
        beq     @fin
        cmp     l_mapper
        bne     @sig
        lda     ctab+1,x
        ldy     #REG_PRG
        sty     REG_SEL
        sta     REG_DAT
        ldy     #0
        sty     REG_SEL                 ; el dato SPI otra vez en $4401
        lda     ctab+2,x
        sta     ptr
        lda     ctab+3,x
        sta     ptr+1
@c:     lda     ctab+4,x
        cmp     (ptr),y
        bne     @sig
        inx
        iny
        cpy     #4
        bne     @c
        ldx     g_ce
        lda     ctab+8,x
        ldy     #2
        sta     (ptr),y
@sig:   lda     g_ce
        clc
        adc     #9
        tax
        bne     @e
@fin:   rts

        .macro  parche mp, en_prg, b0, b1, b2, b3, nuevo        ; en_prg = posición en la PRG del primero de los cuatro bytes
        .byte   mp, <((en_prg) >> 11)
        .word   VENTANA + ((en_prg) & $7FF)
        .byte   b0, b1, b2, b3, nuevo
        .endmacro
ctab:   ; Creatom (TXC, 132): LDA $4100 / AND #7 / CMP $04D1 / BEQ +3 / JMP $A353: JMP -> BIT
        parche  132, $8026, $F0, $03, $4C, $53, $2C
        ; F-15 City War (Idea-Tek, 173): ... CMP $F7 / BEQ +1 / RTI / JSR $FDD5: el RTI (sin interrupción: se cuelga) -> NOP
        parche  173, $08BB, $F0, $01, $40, $20, $EA
        ; y su segunda copia, escondida en la CHR ($5E70), que el juego pasa a la RAM ($0300) y llama al pulsar Start: en la tabla de
        ; saltos de $D6B2, $0300 -> $034A (justo tras la comparación)
        parche  173, $56B8, $94, $FB, $00, $03, $4A
        ; Venice Beach Volleyball (Super Mega, 172): dos comprobaciones, ... CMP $06A5 / BEQ +3 / JMP $8001 (o $8002): JMP -> BIT
        parche  172, $01DD, $F0, $03, $4C, $01, $2C
        parche  172, $036B, $F0, $03, $4C, $02, $2C
        ; Strike Wolf (TXC, 36): ... CMP $FF95,X / BNE -12 (espera para siempre), dos en cada banco de 32 KiB: BNE -> BIT zp
        .repeat 4, B
        parche  36, B * $8000 + $3703, $95, $FF, $D0, $F4, $24
        parche  36, B * $8000 + $43AD, $95, $FF, $D0, $F4, $24
        .endrepeat
        .byte   0

; ---------------------------------------------------------------------------------------------- clave y tabla N8GT
; g_key = resumen de 32 bits (h = h x 33 + c, h0 = 5381) de pt_corto[0..7].
clave:  lda     #<5381
        sta     g_key
        lda     #>5381
        sta     g_key + 1
        lda     #0
        sta     g_key + 2
        sta     g_key + 3
        ldy     #0
@c:     ldx     #3
@a:     lda     g_key,x
        sta     g_k2,x
        dex
        bpl     @a
        ldx     #5
@s:     asl     g_key                   ; h x 32
        rol     g_key + 1
        rol     g_key + 2
        rol     g_key + 3
        dex
        bne     @s
        clc                             ; + h
        lda     g_key
        adc     g_k2
        sta     g_key
        lda     g_key + 1
        adc     g_k2 + 1
        sta     g_key + 1
        lda     g_key + 2
        adc     g_k2 + 2
        sta     g_key + 2
        lda     g_key + 3
        adc     g_k2 + 3
        sta     g_key + 3
        clc
        lda     pt_corto,y              ; + c
        adc     g_key
        sta     g_key
        bcc     @n
        inc     g_key + 1
        bne     @n
        inc     g_key + 2
        bne     @n
        inc     g_key + 3
@n:     iny
        cpy     #8
        bne     @c
        rts

; A = $5A + las 16 entradas (96 bytes).
gt_suma:
        lda     #$5A
        ldx     #95
@l:     clc
        adc     TAB + 4,x
        dex
        bpl     @l
        rts

; La tabla N8GT: si no es válida (firma y suma), se rehace vacía.
gt_valida:
        ldx     #3
@f:     lda     gt_firma,x
        cmp     TAB,x
        bne     @mal
        dex
        bpl     @f
        jsr     gt_suma
        cmp     TAB + 100
        beq     @bien
@mal:   ldx     #3
@g:     lda     gt_firma,x
        sta     TAB,x
        dex
        bpl     @g
        lda     #0
        ldx     #95
@z:     sta     TAB + 4,x
        dex
        bpl     @z
        lda     #$5A
        sta     TAB + 100
@bien:  rts

; g_mask = la máscara de g_key (0 si el juego no está) y g_pos8 = el desplazamiento de su entrada ($FF si no está).
gt_buscar:
        jsr     gt_valida
        lda     #0
        sta     g_mask
        sta     g_mask + 1
        ldx     #0
@e:     lda     TAB + 4,x
        cmp     g_key
        bne     @n
        lda     TAB + 5,x
        cmp     g_key + 1
        bne     @n
        lda     TAB + 6,x
        cmp     g_key + 2
        bne     @n
        lda     TAB + 7,x
        cmp     g_key + 3
        bne     @n
        lda     TAB + 8,x
        sta     g_mask
        lda     TAB + 9,x
        sta     g_mask + 1
        stx     g_pos8
        rts
@n:     txa
        clc
        adc     #6
        tax
        cpx     #96
        bne     @e
        lda     #$FF
        sta     g_pos8
        rts

; Guarda g_mask para g_key y lo pone el primero de la tabla (los 16 últimos juegos; el más antiguo se pierde).
gt_guardar:
        lda     g_mask
        sta     g_m2
        lda     g_mask + 1
        sta     g_m2 + 1
        jsr     gt_buscar
        lda     g_m2
        sta     g_mask
        lda     g_m2 + 1
        sta     g_mask + 1
        ldy     g_pos8
        cpy     #$FF
        bne     @m
        lda     g_mask                  ; sin entrada y con todo activado: nada que guardar
        ora     g_mask + 1
        beq     @fin
        ldy     #90                     ; (la última entrada se pierde)
@m:     beq     @e
@l:     dey                             ; las anteriores, un puesto más abajo
        lda     TAB + 4,y
        sta     TAB + 10,y
        cpy     #0
        bne     @l
@e:     ldx     #3
@k:     lda     g_key,x
        sta     TAB + 4,x
        dex
        bpl     @k
        lda     g_mask
        sta     TAB + 8
        lda     g_mask + 1
        sta     TAB + 9
        jsr     gt_suma
        sta     TAB + 100
@fin:   rts

; ---------------------------------------------------------------------------------------------- pantalla de trucos
; Z = 1 si la entrada dir_ent es un .nes.
es_nes: ldy     #8
@l:     lda     (dir_ent),y
        cmp     nes_t - 8,y
        bne     @r
        iny
        cpy     #11
        bne     @l
@r:     rts

; A = texto -> ptr. (Y no cambia)
gtxt:   asl
        tax
        lda     gg_txt,x
        clc
        adc     #<gg_txt
        sta     ptr
        lda     gg_txt + 1,x
        adc     #>gg_txt
        sta     ptr + 1
        rts

; Los textos del idioma del menú (EDFC/LANG.BIN) encima de los ingleses. Si no se pueden leer, se quedan esos.
gg_idioma:
        lda     idioma_cargado
        beq     @r
        cmp     #IDIOMAS
        bcs     @r
        adc     #LG_GG                  ; (acarreo = 0)
        jsr     lang_sector
        bcs     @mal
        ldx     #0
@c:     lda     sector,x
        sta     gg_txt,x
        inx
        bne     @c
@r:     rts
@mal:   lda     #0                      ; (que no quede como un error de la tarjeta)
        sta     fat_error
        rts

; La clave, la máscara y si N8GG es de este juego (g_okreg).
prepara_clave:
        jsr     clave
        jsr     gt_buscar
        lda     #0
        sta     g_okreg
        ldx     #3
@f:     lda     REG,x
        cmp     firma,x
        bne     @r
        dex
        bpl     @f
        ldx     #3
@k:     lda     REG + 9,x
        cmp     g_key,x
        bne     @r
        dex
        bpl     @k
        jsr     suma_reg
        cmp     REG + 18
        bne     @r
        inc     g_okreg
@r:     rts

.macro ini_lista modo
        lda     #modo
        sta     g_modo
        lda     #0
        sta     g_ntr
        sta     g_on
        sta     g_inv
        sta     g_invm
        sta     g_invm + 1
.endmacro

gg_pantalla:
        jsr     es_nes
        bne     @nada
        lda     #MODO_SOLO_HAY
        sta     g_modo
        lda     #0
        sta     g_hallado
        jsr     trabajo
        lda     g_hallado
        bne     @hallado
@nada:  clc
        rts
@hallado:
        jsr     gg_idioma
        jsr     prepara_clave
        lda     #0
        sta     PPUMASK
        lda     #$FF                    ; aquí la fila 26 es la ayuda: sin el color de la línea de información
        jsr     fila_info
        jsr     limpiar
        jsr     titulo
        ini_lista MODO_LISTA
        sta     g_sel
        jsr     trabajo                 ; pinta las filas al leer el archivo
        lda     g_ntr
        bne     @hay
        ldx     #FILA_L0 * 32 + 1       ; sin ningún truco: el aviso en lugar de la lista
        lda     #>(NT + FILA_L0 * 32)
        jsr     ppu_dir
        lda     #8
        jsr     gtxt
        jsr     cadm
@hay:   ldx     #<(NT + 26 * 32 + 1)
        lda     #>(NT + 26 * 32 + 1)
        jsr     ppu_dir
        lda     #4
        jsr     gtxt
        jsr     cadm
        lda     #30
        jsr     rellena
        ldx     #<(NT + 27 * 32 + 1)
        lda     #>(NT + 27 * 32 + 1)
        jsr     ppu_dir
        lda     #5
        jsr     gtxt
        jsr     cadm
        lda     #30
        jsr     rellena
        jsr     roja
        jsr     encender
@bucle: jsr     espera_pad
        jsr     repetir                 ; mantener ▲ o ▼ repite
        lda     nuevos
        and     #%01000000              ; B: al menú
        bne     @volver
        lda     nuevos
        and     #%00010000              ; Start: lanzar
        bne     @lanza
        lda     g_ntr
        beq     @bucle
        lda     nuevos
        and     #%10000000              ; A: activa o desactiva el truco elegido
        beq     @n1
        jsr     conmuta
@n1:    lda     nuevos
        and     #%00000100              ; abajo (da la vuelta)
        beq     @n2
        ldx     g_sel
        inx
        cpx     g_ntr
        bcc     @a
        ldx     #0
@a:     stx     g_sel
        jsr     roja
@n2:    lda     nuevos
        and     #%00001000              ; arriba
        beq     @n3
        ldx     g_sel
        bne     @b
        ldx     g_ntr
@b:     dex
        stx     g_sel
        jsr     roja
@n3:    lda     nuevos
        beq     @bucle
        jsr     sin_scroll
        jmp     @bucle
@lanza: jsr     restaura                ; el menú otra vez en la PPU (si el lanzamiento falla, el menú sigue ahí)
        clc
@fuera: rts
@volver:
        jsr     restaura
        jmp     reencender

; Deja la pantalla del menú como estaba (como al salir de las opciones, con la pantalla apagada).
restaura:
        lda     #0
        sta     PPUMASK
        lda     #$FF
        jsr     fila_roja
        lda     #FILA_INFO_T
        jsr     fila_info
        jsr     pintar_fijos
        jsr     compon_ayuda
        lda     #0
        sta     fila_sub
        ldx     #FILAS + 3
        stx     filas_pend
        jsr     subir_filas
        lda     #$FF
        sta     sel_ant
        rts

; La fila del truco elegido en rojo.
roja:   lda     g_sel
        clc
        adc     #FILA_L0
        jmp     fila_roja

; A sobre el truco elegido: lo activa o desactiva (si es válido), lo guarda y repinta su casilla.
conmuta:
        ldx     g_sel
        jsr     inv_test
        bne     @r
        ldx     g_sel
        jsr     dis_flip
        lda     g_sel                   ; primero la casilla (estamos justo tras la NMI), después guardar (tarda más que un VBlank)
        ldx     #2
        jsr     dir_fila
        ldx     g_sel
        jsr     casilla
        sta     PPUDATA
        jsr     sin_scroll
        jmp     gt_guardar
@r:     rts

; X = truco -> A = el carácter de su casilla: «-» no válido, «x» activado, espacio desactivado.
casilla:
        jsr     inv_test
        beq     @v
        lda     #'-'
        rts
@v:     jsr     dis_test
        beq     @x
        lda     #' '
        rts
@x:     lda     #'x'
        rts

; PPUADDR = la fila del truco A (0-15) en la columna X.
dir_fila:
        stx     g_t
        pha
        lsr
        lsr
        lsr
        sta     g_t2
        pla
        and     #7
        asl4
        asl
        clc
        adc     g_t
        adc     #<(NT + FILA_L0 * 32)
        tax
        lda     g_t2
        adc     #>(NT + FILA_L0 * 32)
        jmp     ppu_dir

; El título: «Trucos: » y el nombre del juego (20 letras como mucho).
titulo: ldx     #<(NT + 4 * 32 + 1)
        lda     #>(NT + 4 * 32 + 1)
        jsr     ppu_dir
        lda     #0
        jsr     gtxt
        jsr     cadm
        lda     pt_lfn
        beq     @corto
        lda     pt_len                  ; sin «.srm»
        sec
        sbc     #4
        cmp     #21
        bcc     :+
        lda     #20
:       sta     g_t
        ldx     #0
@l:     cpx     g_t
        bcs     @fin
        txa
        asl
        tay
        lda     pt_nom,y
        sta     lfn_lo
        lda     pt_nom + 1,y
        jsr     ucs_a_fuente            ; (X no cambia)
        sta     PPUDATA
        inx
        bne     @l
@corto: ldx     #0
@c:     lda     pt_corto,x
        cmp     #' '
        beq     @fin
        sta     PPUDATA
        inx
        cpx     #8
        bne     @c
@fin:   rts

; La fila del truco g_ntr: «[x] nombre            resultado». Sin resultado, el nombre usa también su columna (26 en vez de 15).
fila_truco:
        lda     g_ntr
        ldx     #1
        jsr     dir_fila
        lda     #'['
        sta     PPUDATA
        ldx     g_ntr
        jsr     casilla
        sta     PPUDATA
        lda     #']'
        sta     PPUDATA
        jsr     espacio
        lda     g_res                   ; no válido: siempre; si no, el resultado del último lanzamiento de este juego
        cmp     #3
        beq     @t
        lda     g_dis
        bne     @v
        lda     g_okreg
        beq     @v
        lda     g_ntr
        jsr     res_get
        bne     @t
@v:     lda     #0
@t:     sta     g_rt
        ldx     #14
        cmp     #0
        bne     :+
        ldx     #25
:       stx     g_w1
        inx
        stx     g_w
        jsr     pon_nombre
        lda     g_rt
        beq     @r
        jsr     espacio
        lda     g_rt                    ; (textos 1, 2 y 3: aplicado, no encontrado, no válido)
        jsr     gtxt
        jsr     cadm
        lda     #10
        jmp     rellena
@r:     rts

; El nombre del truco (g_w columnas, con «…» si no cabe): lo que sigue a los códigos; sin él, los códigos. En una línea no
; válida, lo que sigue a su primer «#» (si lo tiene y hay algo detrás); si no, la línea tal cual.
pon_nombre:
        ldx     g_nom
        lda     g_res
        cmp     #3
        bne     @nom
        ldy     #$FF
@bus:   iny
        lda     linea,y
        beq     @nom
        cmp     #'#'
        bne     @bus
        iny
        tya
        tax
@nom:   cpx     #$FF
        bne     :+
        ldx     #0
:       jsr     salta
        lda     linea,x
        bne     @ini
        ldx     #0
        jsr     salta
@ini:   stx     g_t
        txa
        tay
        sty     g_e
@e:     lda     linea,y                 ; g_e = el final sin los espacios de detrás
        beq     @fe
        iny
        cmp     #' '
        beq     @e
        cmp     #9
        beq     @e
        sty     g_e
        bne     @e
@fe:    lda     g_e
        sec
        sbc     g_t
        sta     g_t2                    ; letras
        ldx     g_t
        ldy     #0
@w:     cpy     g_w
        bcs     @fin
        cpx     g_e
        bcs     @pad
        lda     linea,x
        cmp     #' '
        bcs     :+
        lda     #' '
:       cpy     g_w1
        bne     @p
        pha
        lda     g_w
        cmp     g_t2                    ; caben todas: sin «…»
        pla
        bcs     @p
        lda     #C_PUNTOS
@p:     sta     PPUDATA
        inx
        iny
        bne     @w
@pad:   cpy     g_w
        bcs     @fin
        jsr     espacio
        iny
        bne     @pad
@fin:   rts

salta:  lda     linea,x
        beq     @r
        cmp     #' '
        beq     @n
        cmp     #9
        bne     @r
@n:     inx
        bne     salta
@r:     rts

; ---------------------------------------------------------------------------------------------- aviso (A sobre el juego)
gg_aviso:
        jsr     es_nes
        bne     @no
        jsr     prepara_clave
        ini_lista MODO_CUENTA
        jsr     trabajo
        lda     g_on
        beq     @no                     ; ninguno activado: nada que decir
        sta     g_num
        jsr     gg_idioma
        lda     #<(NT + 26 * 32 + 1)
        sta     g_pa
        lda     #>(NT + 26 * 32 + 1)
        sta     g_pa + 1
        lda     #6
        jsr     gtxt
        jsr     aviso_fila
        lda     #<(NT + 27 * 32 + 1)
        sta     g_pa
        lda     #>(NT + 27 * 32 + 1)
        sta     g_pa + 1
        lda     g_inv
        sta     g_num
        beq     @sin
        lda     #7
        jsr     gtxt
        jmp     @pon
@sin:   lda     #<cero
        sta     ptr
        lda     #>cero
        sta     ptr + 1
@pon:   jsr     aviso_fila
        lda     botones                 ; ~2 s, o hasta que se pulse un botón
        sta     antes
        ldx     #120
@w:     stx     g_t
        jsr     espera_pad
        lda     nuevos
        and     #%11010000
        bne     @fuera
        ldx     g_t
        dex
        bne     @w
@fuera: clc                             ; acarreo = 0: el aviso está en pantalla (sigue a la vista mientras carga)
        rts
@no:    sec
        rts

; La plantilla de ptr (con «#» = g_num) en la fila de g_pa, tras la NMI; el resto de la fila en blanco.
aviso_fila:
        jsr     espera_nmi
        lda     g_pa + 1
        ldx     g_pa
        jsr     ppu_dir
        ldx     #30
@b:     jsr     espacio
        dex
        bne     @b
        lda     g_pa + 1
        ldx     g_pa
        jsr     ppu_dir
        ldy     #0
@c:     lda     (ptr),y
        beq     @f
        cmp     #'#'
        bne     @p
        lda     g_num
        cmp     #10
        bcc     @u
        pha
        lda     #'1'
        sta     PPUDATA
        pla
        sbc     #10
@u:     ora     #'0'
@p:     sta     PPUDATA
        iny
        bne     @c
@f:     jmp     sin_scroll

; ---------------------------------------------------------------------------------------------- utilidades de pantalla (como opciones.s)
; Una pulsación nueva (sin repetir) cada fotograma: espera la NMI y deja en `nuevos` lo que se ha pulsado desde antes.
espera_pad:
        jsr     espera_nmi
        lda     antes
        eor     #$FF
        and     botones
        sta     nuevos
        lda     botones
        sta     antes
        rts

espera_nmi:
        lda     nmis
@vb:    cmp     nmis
        beq     @vb
        rts

; Enciende la pantalla (pintada con ella apagada) en un VBlank; lo que esté pulsado ahora no cuenta.
encender:
        lda     #$FF
        sta     antes
        jsr     espera_nmi
        jsr     sin_scroll
        lda     #%00001010
        sta     PPUMASK
        rts

; Filas 3-27 en blanco (con la pantalla apagada).
limpiar:
        ldx     #<(NT + 3 * 32)
        lda     #>(NT + 3 * 32)
        jsr     ppu_dir
        ldx     #25
@f:     ldy     #32
@c:     jsr     espacio
        dey
        bne     @c
        dex
        bne     @f
        rts

; El texto de 0 terminado de ptr a la PPU; deja en Y las letras.
cadm:   ldy     #0
@c:     lda     (ptr),y
        beq     @f
        sta     PPUDATA
        iny
        bne     @c
@f:     rts

; Rellena con espacios hasta A columnas (Y = las ya escritas).
rellena:
        sta     g_t
@p:     cpy     g_t
        bcs     @f
        jsr     espacio
        iny
        bne     @p
@f:     rts

; ------------------------------------------------------------------------------------------------ tam_partida
; (desde lanzar.s, por el trampolín tam_partida de overlay.s). Va en OS.BIN y no en OSX.BIN: lo necesita cualquier .nes.
; Además repone los trozos de `bloque` (tz, lanzar.s): un RESET a mitad de copiar una ROM UNIF los dejaba cambiados en la
; imagen del OS y todos los juegos siguientes se copiaban mal (error 09).
; EEPROM serie del Bandai (eeprom.s): 159 = 24C01 (128 bytes), 16 con pila = 24C02 (256), 157 (Datach) = 24C02 de la
; base (256) y, con pila, la 24C01 del cartucho detrás (384). La partida es un sector. Sin EEPROM, pt_eep_tam = 0.
eep_tam_partida:
        lda     #16
        sta     tz
        lda     #240
        sta     tz+2
        lda     #0
        sta     tz+1
        sta     pt_eep_tam
        sta     pt_eep_tam+1
        lda     l_n20                   ; los mappers 256 en adelante (NES 2.0) no son los de 8 bits con el mismo nombre
        and     #$0F
        bne     @tam
        lda     l_mapper
        cmp     #159
        bne     @n16
        lda     #$80
        sta     pt_eep_tam
        bne     @eep
@n16:   cmp     #16
        bne     @n157
        lda     l_cfg
        and     #$02
        beq     @tam
@e256:  inc     pt_eep_tam+1
@eep:   lda     #1
        sta     pt_sect_nueva
        clc
        rts
@n157:  cmp     #157
        bne     @tam
        lda     l_cfg
        and     #$02
        beq     @e256
        lda     #$80
        sta     pt_eep_tam
        bne     @e256
@tam:   lda     #16
        sta     pt_sect_nueva
        lda     sector+7
        and     #$0C
        cmp     #$08
        bne     @ines
        lda     sector+10
        lsr
        lsr
        lsr
        lsr
        beq     @ines
        sec
        sbc     #7                      ; 64 << 7 = 8 KiB
        bcc     @ya
        cmp     #3
        bcc     :+
        lda     #3                      ; 64 KiB como mucho
:       tax
        lda     #16
@d:     cpx     #0
        beq     @fin
        asl
        dex
        jmp     @d
@ines:  lda     l_n20
        and     #$0F
        bne     @ya
        lda     l_mapper
        cmp     #5
        bne     @ya
        lda     #64
@fin:   sta     pt_sect_nueva
@ya:    clc
        rts

; ---------------------------------------------------------------------------------------------- datos
        .segment "GGOVL"
firma:  .byte   "N8GG"
gt_firma: .byte "N8GT"
n_gg:   .byte   "GG         "
letras: .byte   "APZLGITYEOXUKSVN"
ext_tab: .byte   "txtsrm"
nes_t:  .byte   "NES"
cero:   .byte   0

; Los textos de la pantalla de trucos (ovl_textos.py; no caben en el bloque de idioma del OS: 127 textos como mucho): el inglés; los demás los pone
; encima gg_idioma
gg_txt:
        .include "gg_textos.inc"
