; opciones.s — pantalla de opciones del menú (Select+Start). GPL-3.0-or-later, código propio.
;
; Doce opciones; ▲ o ▼ eligen una (la elegida, en rojo —la FPGA sirve la fuente roja en sus filas: REG_ROJA—; da la vuelta) y ◀ ▶ la cambian:
;  - Idioma («Language / Idioma», igual en los tres): inglés, español, portugués de Brasil, alemán, francés, polaco o ruso (de fábrica, inglés). Cargar
;    un idioma lee su bloque de EDFC/LANG.BIN (idioma.s); si no se puede, se queda el de antes, la pantalla avisa
;    (L_SINLANG) y el valor no cambia. Tras cambiarlo, la pantalla se repinta entera con la pantalla apagada y, al salir de
;    las opciones, principal.s vuelve a recorrer la carpeta (releer_lista: la lectura de LANG.BIN usó la zona de trabajo).
;  - Diagnóstico: Sí o No (de fábrica, No). Con Sí, el menú enseña el arranque, los contadores, la tarjeta y el mando
;    en vivo (principal.s: pintar_fijos); sin él, esas filas quedan vacías y la lista tiene más sitio.
;  - Colores: Clásico, Azul, Verde o Ámbar (da la vuelta). Se ve al momento: al cambiarlo se escriben en la paleta de la
;    PPU sus tres colores (fondo, texto, elegido; principal.s: temas), y al arrancar los sube `paleta`.
;  - Último juego al encender: Sí o No (de fábrica, Sí). Con No, el arranque en frío abre la raíz con el cursor arriba.
;  - Último juego tras RESET: Sí o No (de fábrica, Sí). Con No, al volver de un juego con RESET el menú abre la raíz con el
;    cursor arriba (la partida se guarda igual).
;  - Volumen, Controles y Acerca de: A o ▶ enseñan una página; B, A o Start vuelven a la opción (en Volumen, solo B o Start).
;    Controles: botones del menú y de los juegos; Acerca de: autor, licencia y dirección. Volumen: el volumen del sonido de
;    expansión de cada chip (FDS, VRC6, VRC7, 5B, N163, MMC5; solo llega a la consola en la Famicom): ▲ ▼ eligen el chip y
;    ◀ ▶ cambian su paso, de -4 a +4 (vol_reg 0-8; el 0 = 4 = el volumen calibrado de ese chip, ver hdl/rtl/n8_top.v). El
;    lanzador escribe en el reg 137 del FPGA el paso del chip del mapper del juego (docs/sonido-volumen.md).
; B o Start vuelven a la lista y lo guardan en el banco 8 (PRG-RAM con pila, $6120: "N8OP", +4 paso del FDS, +5 suma $5A +
; paso, +6 opciones, +7 suma + $A5, +8..+13 pasos de FDS, VRC6, VRC7, 5B, N163 y MMC5, +14 suma $5A + los seis). +4 y +5 se
; siguen escribiendo (con el del FDS) para que un OS de la v1.0.0 los lea. Opciones (opc_bits): bit 0 = diagnóstico, bit 1 =
; 1 si NO se abre el último juego al encender (así un N8OP con 0 da «Sí»), bits 2-3 = el tema de colores, bits 4-5 = el
; idioma para un OS de antes (0 inglés, 1 español, 2 portugués; el que vale es +23, 0-5, con +24 = +23 + +7), bit 6 = 1 si NO se vuelve al juego tras RESET, bit 7 = 1 con los trucos Game Genie
; activados (de fábrica 0 = No: con No, gg.s no se carga ni al lanzar ni con Start).
;  - Ocultar carpeta EDFC: Sí o No (de fábrica, No; opc_rst bit 1, guardado en N8OP +15 con RESET reinicia el juego). Con Sí, la carpeta
;    EDFC no sale en la raíz del menú (principal.s: ent_sig; issue 39). No toca la tarjeta. El valor, en la misma fila (18).
;  - Trucos Game Genie: Sí o No (de fábrica, No); el valor va en la misma fila que la etiqueta (columna 23).
;  - RESET reinicia el juego: Sí o No (de fábrica, No; opc_rst bit 0, N8OP +15 y +16 = suma + $A5); igual que los trucos, en la fila 20.
;  - Save states (fila 21, sin valor: A o ▶ abren su página, como la de Volumen: ▲ ▼ eligen la fila, ◀ ▶ cambian, B o Start vuelven).
;    La primera fila es «Activado» o «Desactivado» (de fábrica, desactivado; opc_ss, N8OP +17 y +18 = suma + $A5): activado, al
;    lanzar un juego de un mapper admitido (tools/bios/ss_mapas.py) gg.s encadena ss.s (docs/save-states-diseno.md). La última, los
;    mensajes de «Guardado» y «Cargado» en el juego (opc_sm, N8OP +25 = 1 sin ellos y +26 = suma + $A5; los errores salen siempre). Las otras tres,
;    las combinaciones de botones que guardan,
;    cargan y abren el menú dentro del juego (ranuras 1-4). Son índices de la tabla ss_combos_tabla (os.inc, SS_COMBOS = 10); ◀ ▶
;    recorren la lista saltándose las que usan las otras dos filas (nunca dos iguales). La última, «Desactivada» (issue #32),
;    solo en guardar y cargar, y esas dos sí pueden estar las dos desactivadas: quedan solo el menú. De fábrica: Abajo+Start
;    guarda, Arriba+Start carga y Arriba+Select abre el menú. Se guardan en N8OP +19 guardar, +20 cargar, +21 menú y +22 = su
;    suma + $A5 (si no cuadra, algún índice es >= 10, el menú está desactivado o hay dos iguales: de fábrica).
;    Con Sí, el lanzador escribe 1 en el reg 136: un RESET corto reinicia el juego; RESET 3 s o tres seguidos, al menú.
;    Las cinco primeras ocupan las filas 5-18 (etiqueta y valor, y una en blanco entre ellas); los trucos en la 19, RESET en la
;    20, save states en la 21 y Volumen, Controles y Acerca de en la 22-24. El título de las cinco páginas va en la fila 3.
; opc_cargar (principal.s) lo lee al arrancar; si las opciones no cuadran (un N8OP de antes de que existieran), todo
; vuelve a fábrica (inglés) y el volumen sigue valiendo (un N8OP de la v1.0.0 vale para los seis chips).
;
; Todos los textos vienen del bloque de idioma (textos.json, por su desplazamiento T_*: idioma.s). Cada pantalla es una
; lista de registros «texto, dirección de la PPU» (opc_regs); las líneas que no se traducen (versión, autor, direcciones)
; van en registros con el texto dentro (textos_fijos de principal.s).
;
; No cabe en la ROM del OS: es el overlay 1 (segmento OPCOVL: código, listas y tablas, en la ranura de 4 KiB de la cola
; del OS.BIN; overlay.s lo lee de la tarjeta al banco 8, $7000-$7FFF, y principal.s: opciones salta a su entrada,
; $7010). Corre con el banco 8 en la ventana $6000 y no cambia el reg 129 mientras corre (releer_lista, que lo cambia,
; lo deja otra vez en el 8). Las rutinas residentes que llama (idioma_cargar, releer_lista...) no pueden cargar otro overlay.
; Ocupa las filas 3-27 de la pantalla: al salir, las rehace principal (pintar_fijos) y la lista vuelve a subir entera
; (subir_filas).
; Con la pantalla encendida solo escribe en la PPU justo tras esperar la NMI (VBlank), y solo lo que cambia (las
; etiquetas de la opción de antes y la nueva, o el valor que se toca): repintarlo todo no cabe en el VBlank. Las
; páginas enteras (al entrar, al cambiar de idioma y al entrar y salir de Controles) se pintan con la pantalla apagada.

        .setcpu "6502"
        .include "os.inc"
        .include "version.inc"
        .include "textos_ids.inc"

        .import compon_ayuda, vol_reg, opc_bits, opc_idi, ppu_dir, textos_fijos, espacio, sin_scroll, repetir, subir_filas, reencender
        .import lang_sector, arch_avanzar, arch_leer, sector, cp_tabla, idioma_cargado, sf_tiles, reg_chr
        .import opc_rst, firma_opc, pintar_fijos, temas, cadena, txt_ptr, idioma_cargar, releer_lista, fila_roja, fila_info
        .import ruta_n
        .importzp tmp2, pagina, fila_c
        .importzp ptr, nmis, botones, antes, nuevos, fila_sub, filas_pend, sel_ant

NT       = $2000
OPC      = $6120
OPCIONES = 12                   ; idioma, diagnóstico, colores, último juego (encender y RESET), ocultar EDFC, trucos Game Genie, RESET reinicia el
                                ; juego, save states, volumen, controles, acerca de
O_EDFC   = 5                    ; «Ocultar carpeta EDFC»
O_RST    = 7                    ; índices de las opciones: «RESET reinicia el juego»,
O_SS     = 8                    ; «Save states»,
O_VOL    = 9                    ; Volumen (abre la página de volumen),
O_PAG1   = 10                   ; Controles (10) y Acerca de (11): abren su página
CHIP0    = OPCIONES             ; los seis chips de la página de volumen: 12-17
CHIP_FIN = CHIP0 + 6
SSP0     = CHIP_FIN             ; las cinco filas de la página de save states (activado, guardar, cargar, menú, mensajes): 18-22
SSP_FIN  = SSP0 + 5
T_PROPIO = $E0                  ; textos que no están en el bloque de idioma (lleno: 127) sino aquí (txt_x): +0 etiqueta y
                                ; +1 descripción de «RESET reinicia el juego»; +2 y +3, los de «Save states»; +18 y +19, los de
                                ; «Ocultar carpeta EDFC» (los números de ovl_textos.py)
FILA_ENC = NT + 3 * 32 + 1      ; el título (la cabecera de la lista)
FILA_IDI = NT + 6 * 32 + 3      ; el idioma
FILA_DV  = NT + 9 * 32 + 3     ; el diagnóstico: Sí / No
FILA_COL = NT + 12 * 32 + 3     ; el tema de colores
FILA_UL  = NT + 15 * 32 + 3     ; el último juego al encender: Sí / No
FILA_UR  = NT + 17 * 32 + 3     ; el último juego tras RESET: Sí / No
FILA_EDF = NT + 18 * 32 + 23    ; ocultar la carpeta EDFC: Sí / No (a la derecha de su etiqueta)
FILA_GG  = NT + 19 * 32 + 23    ; los trucos Game Genie: Sí / No (a la derecha de su etiqueta)
FILA_RST = NT + 20 * 32 + 23    ; RESET reinicia el juego: Sí / No (igual)
FILA_SSE = NT + 5 * 32 + 2      ; en la página de save states: activado o desactivado
FILA_SSM = NT + 13 * 32 + 2     ; y los mensajes al guardar y cargar: igual
OPC_SS   = OPC + 17             ; N8OP +17: save states (0/1) y +18 su suma + $A5
FILA_D1  = NT + 25 * 32 + 3     ; la descripción de la opción elegida (una línea)

.macro en dir
        lda     #>(dir)
        ldx     #<(dir)
        jsr     ppu_dir
.endmacro

.macro texto dir, cad
        .byte   >(dir), <(dir)
        .byte   cad, 0
.endmacro

.macro reg id, dir              ; un texto del idioma (T_*) en una dirección de la PPU
        .byte   id, >(dir), <(dir)
.endmacro

        .segment "ZEROPAGE"
opc_lp:     .res 2              ; lista de registros que pinta opc_regs

        .segment "FDSBSS"
opc_sel:    .res 1              ; opción elegida: 0 = idioma, 1 = diagnóstico, 2 = colores, 3 = último juego al encender, 4 = tras
                                ; RESET, 5 = trucos Game Genie, 6 = RESET reinicia el juego, 7 = volumen, 8 = controles, 9 = acerca de
                                ; (en la página de volumen: 10-15 = el chip FDS, VRC6, VRC7, 5B, N163 o MMC5)
opc_ini:    .res 1              ; la primera y la de después de la última opción elegible (0 y 10; en la página de volumen, 10 y 16)
opc_fin:    .res 1
opc_c:      .res 1              ; la fila de volumen que se pinta (10-15) y su paso
opc_p:      .res 1
opc_ant:    .res 1              ; la elegida antes de este fotograma
opc_i:      .res 1
opc_y:      .res 1
opc_w:      .res 1              ; ancho al que rellena `rellena`
opc_tmp:    .res 1
opc_fresco: .res 1              ; lo pulsado de nuevo en este fotograma, sin las repeticiones
opc_nuevo:  .res 1              ; idioma al que se cambia
opc_idi_cambio: .res 1          ; 1 = se ha cambiado de idioma: al salir hay que volver a recorrer la carpeta
opc_edf0:   .res 1              ; opc_rst al entrar: si cambia ocultar EDFC, al salir hay que volver a recorrer la carpeta
opc_fallo:  .res 1              ; 1 = no se pudo cargar el idioma: la próxima vez que se pinta, el aviso
opc_ss:     .res 1              ; save states: 0 No, 1 Sí (N8OP +17)
opc_sm:     .res 1              ; 1 = sin los mensajes de guardar y cargar (N8OP +25)
opc_sk:     .res 3              ; las combinaciones de guardar, cargar y menú (índices de ss_combos_tabla; N8OP +19..+21)

        .segment "OPCOVL"
        ovl_cabecera OVL_OPC
        jmp     opc_pantalla            ; $7010

opc_pantalla:
        lda     opc_rst
        sta     opc_edf0
        lda     #0                      ; save states: lo guardado (+17 y su suma +18) o No
        sta     opc_ss
        lda     OPC_SS
        cmp     #2
        bcs     :+
        tax
        adc     #$A5                    ; (acarreo = 0)
        cmp     OPC_SS + 1
        bne     :+
        stx     opc_ss
:       ldx     #0                      ; los mensajes: lo guardado (+25 y su suma +26) o activados
        lda     OPC_SS_MSJ
        cmp     #1
        bne     :+
        lda     OPC_SS_MSJ + 1
        cmp     #1 + $A5
        bne     :+
        inx
:       stx     opc_sm
        lda     #SS_C_GUARDAR           ; las combinaciones de save states: las guardadas (+19..+21 y su suma +22) o de fábrica
        sta     opc_sk
        lda     #SS_C_CARGAR
        sta     opc_sk + 1
        lda     #SS_C_MENU
        sta     opc_sk + 2
        lda     OPC_SS_TECLAS
        clc
        adc     OPC_SS_TECLAS + 1
        adc     OPC_SS_TECLAS + 2
        adc     #$A5
        cmp     OPC_SS_TECLAS + 3
        bne     @sk
        ldx     #2
:       lda     OPC_SS_TECLAS,x         ; cada índice menor que SS_COMBOS
        cmp     #SS_COMBOS
        bcs     @sk
        dex
        bpl     :-
        lda     OPC_SS_TECLAS + 2       ; el menú con tecla y distinta de las otras dos
        cmp     #SS_C_NINGUNA
        beq     @sk
        cmp     OPC_SS_TECLAS
        beq     @sk
        cmp     OPC_SS_TECLAS + 1
        beq     @sk
        lda     OPC_SS_TECLAS           ; guardar y cargar distintas, salvo las dos desactivadas
        cmp     OPC_SS_TECLAS + 1
        bne     :+
        cmp     #SS_C_NINGUNA
        bne     @sk
:
        ldx     #2
:       lda     OPC_SS_TECLAS,x
        sta     opc_sk,x
        dex
        bpl     :-
@sk:    lda     idioma_cargado          ; los textos propios en el idioma del menú (los del overlay son los ingleses)
        beq     :+
        cmp     #IDIOMAS
        bcs     :+
        jsr     opc_lee
:       lda     #3                      ; el título (fila 3, las cinco páginas) en el color de la línea de información; la fila
        jsr     fila_info               ; 26 es la ayuda
        lda     #0
        sta     opc_sel
        sta     opc_idi_cambio
        sta     opc_fallo
        sta     opc_ini
        lda     #OPCIONES
        sta     opc_fin
@dibuja:                                ; (también al cambiar de idioma y al volver de Controles, con la misma opción elegida)
        lda     #0
        sta     PPUMASK
        jsr     limpiar
        lda     #<regs_opc              ; los textos fijos de las opciones o de la página de volumen
        ldx     #>regs_opc
        ldy     opc_sel
        cpy     #CHIP0
        bcc     :+
        lda     #<regs_vol
        ldx     #>regs_vol
        cpy     #SSP0
        bcc     :+
        lda     #<regs_ssp
        ldx     #>regs_ssp
:       sta     opc_lp
        stx     opc_lp+1
        jsr     opc_regs
        lda     opc_sel
        cmp     #SSP0
        bcc     :+
        jsr     ssp_fijos               ; la página de save states: el título y la nota (textos propios)
:
        ldx     opc_fin
@e:     dex
        stx     opc_i
        jsr     opc_etq
        ldx     opc_i
        jsr     opc_val
        ldx     opc_i
        cpx     opc_ini
        bne     @e
        jsr     opc_desc
        lda     opc_fallo
        beq     :+
        jsr     opc_aviso
        lda     #0
        sta     opc_fallo
:       jsr     opc_roja                ; la fila en rojo, para la pantalla encendida
        jsr     encender                ; (Select+Start, todavía pulsados, no cuentan)
@bucle: jsr     espera_pad
        lda     nuevos
        sta     opc_fresco              ; (el idioma solo cambia con una pulsación nueva: mantener ◀ o ▶ no recarga)
        jsr     repetir                 ; mantener ◀ o ▶ repite
        lda     nuevos
        and     #%01010000              ; B o Start: volver
        beq     :+
        lda     opc_sel
        cmp     #CHIP0
        bcs     @vsal
        jmp     @salir
@vsal:  ldx     #O_VOL                  ; (de la página de volumen o de save states, a las opciones con la suya elegida)
        lda     opc_sel
        cmp     #SSP0
        bcc     @vs
        ldx     #O_SS
@vs:    stx     opc_sel
        lda     #0
        sta     opc_ini
        lda     #OPCIONES
        sta     opc_fin
        jmp     @dibuja
:
        lda     opc_sel
        sta     opc_ant
        sec
        sbc     #O_SS                   ; Save states, Volumen, Controles y Acerca de (7-10): A o ▶ abren su página
        cmp     #4
        bcs     @mover
        lda     nuevos
        and     #%10000001
        beq     @mover
        jmp     @ctl
@mover: lda     nuevos
        and     #%00000100              ; abajo: la siguiente (de la última, la primera)
        beq     :+
        ldx     opc_sel
        inx
        cpx     opc_fin
        bcc     @a
        ldx     opc_ini
@a:     stx     opc_sel
:       lda     nuevos
        and     #%00001000              ; arriba: la anterior
        beq     :+
        ldx     opc_sel
        cpx     opc_ini
        bne     @b
        ldx     opc_fin
@b:     dex
        stx     opc_sel
:       lda     opc_sel                 ; la elección ha cambiado: se repintan lo de la de antes y la nueva
        cmp     opc_ant
        beq     :+
        jsr     opc_mueve
:       lda     nuevos
        and     #%00000011              ; ◀ o ▶: cambia el valor de la opción elegida y se repinta solo ese
        beq     @sin
        lda     opc_sel
        bne     @otra
        lda     opc_fresco              ; el idioma: lee la SD (varios fotogramas) y repinta la pantalla entera
        and     #%00000011
        beq     @sin
        jsr     opc_idioma
        jmp     @dibuja
@otra:  jsr     opc_cambia
        ldx     opc_sel
        jsr     opc_val
@sin:   lda     nuevos
        beq     @sig
        jsr     sin_scroll              ; (algo se ha escrito en la PPU)
@sig:   jmp     @bucle
@ctl:   lda     opc_sel
        cmp     #O_SS
        bne     :+
        lda     #SSP0                   ; la página de save states: las cinco filas (17-21), la primera elegida
        sta     opc_sel
        sta     opc_ini
        lda     #SSP_FIN
        sta     opc_fin
        jmp     @dibuja
:       cmp     #O_VOL
        bne     @pag
        lda     #CHIP0                  ; la página de volumen: los seis chips (11-16), el primero elegido
        sta     opc_sel
        sta     opc_ini
        lda     #CHIP_FIN
        sta     opc_fin
        jmp     @dibuja
@pag:   lda     #0
        sta     PPUMASK
        lda     #$FF                    ; (Controles y Acerca de no tienen fila elegida)
        jsr     fila_roja
        jsr     limpiar
        ldx     opc_sel
        lda     pag_tr_lo-O_PAG1,x
        sta     opc_lp
        lda     pag_tr_hi-O_PAG1,x
        sta     opc_lp+1
        lda     pag_fj_lo-O_PAG1,x
        sta     ptr
        lda     pag_fj_hi-O_PAG1,x
        sta     ptr+1
        jsr     textos_fijos
        jsr     opc_regs
        jsr     encender
@cw:    jsr     espera_pad              ; B, A o Start: otra vez las opciones
        lda     nuevos
        and     #%11010000
        beq     @cw
        jmp     @dibuja
@salir: jsr     opc_guardar
        lda     #0
        sta     PPUMASK
        lda     #$FF                    ; la lista vuelve sin fila en rojo (principal.s: cursor la pone)
        jsr     fila_roja
        lda     #FILA_INFO_T            ; y con la línea de información en su color
        jsr     fila_info
        lda     opc_rst                 ; ocultar EDFC ha cambiado: la lista también, y en la raíz el cursor vuelve arriba (las
        eor     opc_edf0                ; filas se mueven)
        and     #2
        beq     :+
        sta     opc_idi_cambio
        lda     ruta_n
        bne     :+
        sta     pagina
        sta     fila_c
:       lda     opc_idi_cambio          ; idioma nuevo: la carpeta otra vez (deja el banco 8 en la ventana)
        beq     :+
        jsr     releer_lista
:       jsr     pintar_fijos            ; las filas 3, 5 y 27 según el diagnóstico
        jsr     compon_ayuda            ; la fila 27 también va por la cola (con la ayuda de un error, si la hay)
        lda     #0                      ; la lista otra vez: cabecera, las filas, la información y la fila 27
        sta     fila_sub
        ldx     #FILAS + 3
        stx     filas_pend
        jsr     subir_filas
        lda     #$FF                    ; el cursor se vuelve a pintar
        sta     sel_ant
        jmp     reencender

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

; Cierra lo escrito en este VBlank (el scroll otra vez a cero) y espera al siguiente.
fin_paso:
        jsr     sin_scroll
        jmp     espera_nmi

; Cambio de opción elegida (ya estamos justo tras la NMI): la fila en rojo es solo el registro de la FPGA, y la descripción de
; la nueva (una línea, la 25).
opc_mueve:
        jsr     opc_roja
        jsr     opc_desc
        jmp     fin_paso                ; (lo pulsado entretanto se lee en el siguiente fotograma)

; REG_ROJA según la opción elegida: las cinco primeras tienen etiqueta y valor en dos filas seguidas (bit 6); Volumen, Controles y
; Acerca de, y cada chip de la página de volumen, una sola fila.
opc_roja:
        ldx     opc_sel
        lda     roja_reg,x
        jmp     fila_roja

; La descripción de la opción elegida (fila 25).
opc_desc:
        en      FILA_D1
        ldx     opc_sel
        lda     desc,x
; Una línea de descripción: A = texto ($FF = ninguno), rellena con espacios hasta las 28 columnas.
opc_una:
        ldy     #0
        cmp     #$FF
        beq     @r
        tax
        jsr     txt_x
        jsr     cadm
@r:     lda     #28
        jmp     rellena

; ptr = el texto X: los del idioma (txt_ptr) o, desde T_PROPIO, los de esta pantalla que no caben en el bloque de idioma
; (opc_textos.inc: PROP_N por idioma).
txt_x:  cpx     #T_PROPIO
        bcs     :+
        jmp     txt_ptr
:
        txa
        and     #$1F
        tax
; ptr = el texto propio X (ovl_textos.py): 0-3 y 18-19 los de T_PROPIO; 4-17, los de la página de save states; PROP_NOM, el nombre del idioma. No
; toca Y.
txt_p:  txa
        asl
        tax
        lda     opc_txt,x
        clc
        adc     #<opc_txt
        sta     ptr
        lda     opc_txt + 1,x
        adc     #>opc_txt
        sta     ptr+1
        rts

; Los textos propios del idioma A, de EDFC/LANG.BIN, encima de los que haya. Acarreo = 1 si no se puede.
opc_lee:
        clc
        adc     #LG_OPC
        jsr     lang_sector
        bcs     @r
        ldx     #0
@c:     lda     sector,x
        sta     opc_txt,x
        lda     sector + 256,x
        sta     opc_txt + 256,x
        inx
        bne     @c
        clc
@r:     rts

; Enciende la pantalla (pintada con ella apagada) en un VBlank; lo que esté pulsado ahora no cuenta.
encender:
        lda     #$FF
        sta     antes
        lda     nmis
@vb:    cmp     nmis
        beq     @vb
        jsr     sin_scroll
        lda     #%00001010
        sta     PPUMASK
        rts

; Filas 3-27 en blanco (con la pantalla apagada).
limpiar:
        en      NT + 3 * 32
        ldx     #25
@f:     ldy     #32
@c:     jsr     espacio
        dey
        bne     @c
        dex
        bne     @f
        rts

; Pinta la lista de registros (opc_lp): cada uno es el texto del idioma (T_*) y su dirección en la PPU; acaba en $FF.
opc_regs:
        ldy     #0
@r:     lda     (opc_lp),y
        cmp     #$FF
        beq     @fin
        tax
        jsr     txt_ptr
        iny
        lda     (opc_lp),y
        pha
        iny
        lda     (opc_lp),y
        tax
        pla
        jsr     ppu_dir
        sty     opc_y
        jsr     cadena
        ldy     opc_y
        iny
        bne     @r
@fin:   rts

; Rellena con espacios hasta A columnas (Y = las ya escritas).
rellena:
        sta     opc_w
@p:     cpy     opc_w
        bcs     @f
        jsr     espm
        iny
        bne     @p
@f:     rts

; Un carácter (A) o un espacio; no tocan X ni Y.
espm:   lda     #' '
pon:    sta     PPUDATA
        rts

; Escribe el texto de 0 terminado de ptr; deja en Y las letras.
cadm:   ldy     #0
@c:     lda     (ptr),y
        beq     @f
        sta     PPUDATA
        iny
        bne     @c
@f:     rts

; Tras «◀ » y el valor (Y = las letras del valor): « ▶» pegada al valor y el resto de la fila en blanco hasta 28 columnas
; (borra un valor anterior más largo).
cola:   ldx     #28
cola_w: iny
        iny                             ; («◀ »)
        jsr     espm
        lda     #C_CURSOR
        jsr     pon
        iny
        iny                             ; (« ▶»)
        txa
        jmp     rellena

; La etiqueta de la opción X, en su fila.
opc_etq:
        cpx     #CHIP0
        bcc     :+
        rts                             ; (las filas de la página de volumen llevan su nombre dentro: vol_fila)
:       lda     etq_hi,x
        pha
        lda     etq_lo,x
        pha
        lda     etq_id,x
        tax
        jsr     txt_x
        pla
        tax
        pla
        jsr     ppu_dir
        jmp     cadm

        .segment "OPCOVL"

; ◀ ▶ sobre el idioma: el siguiente o el anterior (da la vuelta). Lo carga de LANG.BIN; si no se puede, el valor no
; cambia y se pide el aviso (opc_fallo) para el repintado.
opc_idioma:
        ldx     opc_idi                 ; el idioma de ahora
        lda     opc_fresco
        lsr
        bcc     @menos
        inx                             ; ▶: el siguiente
        cpx     #IDIOMAS
        bcc     @pon
        ldx     #0
        beq     @pon
@menos: dex                             ; ◀: el anterior
        bpl     @pon
        ldx     #IDIOMAS - 1
@pon:   stx     opc_nuevo
        lda     #1                      ; con éxito o sin él, idioma_cargar pudo pisar la zona de trabajo (el índice del
        sta     opc_idi_cambio          ; orden): al salir hay que volver a recorrer la carpeta
        txa
        jsr     idioma_cargar
        bcs     @falla
        lda     opc_nuevo
        sta     opc_idi
        jsr     opc_lee
        bcs     @falla
        lda     #0                      ; la fuente del idioma, con la pantalla apagada (la vuelve a encender el repintado)
        sta     PPUMASK
        lda     opc_idi
        jsr     fuente_idi
        bcs     @falla
        rts
@falla: lda     #1
        sta     opc_fallo
        rts

; El aviso de que no se pudo cargar el idioma, en el lugar de la descripción (el idioma no tiene) y de la ayuda de la fila 26.
opc_aviso:
        en      FILA_D1
        ldx     #T_M0 + 2 * L_SINLANG
        jsr     txt_ptr
        jsr     cadena
        lda     #28
        jsr     rellena
        en      NT + 26 * 32 + 1
        ldx     #T_A0 + 2 * L_SINLANG
        jsr     txt_ptr
        jsr     cadena
        lda     #30
        jsr     rellena
        rts

        .segment "OPCOVL"

; ◀ o ▶ sobre la opción elegida (no el idioma: opc_idioma). Las de dos valores cambian al otro con cualquiera de las dos, solo con una
; pulsación nueva (mantenida no va y viene): dos_bit dice su bit de opc_bits; RESET reinicia el juego va en opc_rst. Los colores (bits 2-3), al
; siguiente (▶) o al anterior (◀).
opc_cambia:
        lda     opc_sel
        cmp     #SSP0
        bcc     :+
        jmp     ssp_cambia
:       cmp     #CHIP0
        bcs     @vol
        cmp     #2
        beq     @col
        tax
        jsr     dos_valores
        beq     @fin
        cpx     #O_EDFC
        beq     @edf
        cpx     #O_RST
        beq     @rst
        bcs     @fin
        lda     dos_bit,x
        eor     opc_bits
@st:    sta     opc_bits
@fin:   rts
@rst:   lda     #1
        .byte   $2C                     ; (BIT abs: se salta el lda siguiente)
@edf:   lda     #2
        eor     opc_rst
        sta     opc_rst
        rts
@vol:   tax                             ; página de volumen: el paso del chip (10-15), 0-8
        lda     nuevos
        lsr
        bcc     @vi
        lda     vol_reg-CHIP0,x             ; ▶ sube (tope en +4)
        cmp     #8
        bcs     @vi
        inc     vol_reg-CHIP0,x
@vi:    lda     nuevos
        and     #%00000010              ; ◀ baja (tope en -4)
        beq     @fin
        lda     vol_reg-CHIP0,x
        beq     @fin
        dec     vol_reg-CHIP0,x
        rts
@col:   lda     nuevos                  ; el tema (bits 2-3) da la vuelta: ▶ el siguiente, ◀ el anterior
        lsr
        lda     opc_bits
        bcc     @ci
        clc
        adc     #4
        jmp     @cm
@ci:    sec
        sbc     #4
@cm:    and     #%1100
        sta     opc_tmp
        lda     opc_bits
        and     #%1110011
        ora     opc_tmp
        jmp     @st

; El valor de la opción X; Save states, Volumen, Controles y Acerca de no tienen. X = 10-15: la fila de un chip de
; la página de volumen.
opc_val:
        cpx     #CHIP0
        bcc     :+
        cpx     #SSP0
        bcc     @vf
        jmp     ssp_fila
@vf:    jmp     vol_fila
:       cpx     #O_SS
        bcs     @n
        lda     val_hi,x
        pha
        lda     val_lo,x
        pha
@n:     rts                             ; (con valor: salta a su rutina con este rts; sus -1 están en las tablas)

; El idioma: «◀ English ▶» (la flecha pegada al nombre).
opc_idiv:
        en      FILA_IDI
        lda     #C_IZQ
        jsr     pon
        jsr     espm
        ldx     #PROP_NOM
        jsr     txt_p
        jsr     cadm
        jsr     cola
        rts

; El diagnóstico y el último juego (al encender y tras RESET), «◀ No ▶» o «◀ Sí ▶».
opc_diag:
        en      FILA_DV
        lda     opc_bits
        and     #1
        jmp     si_no
opc_ult:
        en      FILA_UL
        lda     opc_bits
        and     #2                      ; (bit 1 a 1 = No)
        eor     #2
        jmp     si_no
opc_ulr:
        en      FILA_UR
        lda     opc_bits
        and     #$40                    ; (bit 6 a 1 = No)
        eor     #$40
        jmp     si_no

; Los trucos Game Genie y RESET reinicia el juego: «◀ No ▶» a la derecha de su etiqueta (la misma fila), en 8 columnas.
opc_gg:
        en      FILA_GG
        lda     opc_bits
        and     #$80
        jmp     sino8
opc_rstv:
        en      FILA_RST
        lda     opc_rst
        and     #1
        jmp     sino8
opc_edv:
        en      FILA_EDF
        lda     opc_rst
        and     #2
sino8:  sta     opc_tmp
        lda     #C_IZQ
        jsr     pon
        jsr     espm
        ldx     #T_O_NO
        lda     opc_tmp
        beq     :+
        ldx     #T_O_SI
:       jsr     txt_ptr
        jsr     cadm
        ldx     #8
        jmp     cola_w
si_no:  pha
        lda     #C_IZQ
        jsr     pon
        jsr     espm
        pla
        ldx     #T_O_NO
        cmp     #0
        beq     :+
        ldx     #T_O_SI
:       jsr     txt_ptr
        jsr     cadm
        jsr     cola
        rts

        .segment "OPCOVL"

; El tema: «◀ Clásico ▶» y sus tres colores en la paleta de la PPU (la vista previa).
opc_color:
        en      FILA_COL
        lda     #C_IZQ
        jsr     pon
        jsr     espm
        lda     opc_bits
        and     #%1100
        lsr                             ; 2 x tema: el nombre está en T_O_T0 + 2 x tema
        clc
        adc     #T_O_T0
        tax
        jsr     txt_ptr
        jsr     cadm
        jsr     cola
        en      $3F00
        lda     opc_bits
        and     #%1100
        tax
        ldy     #4                      ; los cuatro colores (el 4.º: la línea de información, color 3)
@p:     lda     temas,x
        sta     PPUDATA
        inx
        dey
        bne     @p
        rts

        .segment "OPCOVL"

; La fila de la página de volumen del chip X (10-15: FDS, VRC6, VRC7, 5B, N163, MMC5; las filas 7, 9, ... 17, desde la columna 2):
; «FDS   ◀ -2 ▶  ===------» (el nombre, el paso con su signo y una barra de 9, cada uno en su columna fija).
vol_fila:
        stx     opc_c
        lda     vol_hi-CHIP0,x
        pha
        lda     vol_lo-CHIP0,x
        tax
        pla
        jsr     ppu_dir
        ldx     opc_c
        lda     vol_reg-CHIP0,x
        sta     opc_p
        txa
        asl
        sta     opc_tmp
        asl
        adc     opc_tmp
        tay                             ; 6 x X: su nombre (seis letras, con espacios)
        ldx     #6
@n:     lda     vol_nom-6*CHIP0,y
        jsr     pon
        iny
        dex
        bne     @n
        lda     #C_IZQ
        jsr     pon
        jsr     espm
        ldx     #'+'
        lda     opc_p
        sec
        sbc     #4
        bcs     @pos
        eor     #$FF                    ; negativo: el valor absoluto (acarreo = 0: +1)
        adc     #1
        ldx     #'-'
@pos:   bne     @sig
        ldx     #0                      ; el 0, sin signo
@sig:   ora     #'0'
        pha
        ldy     #8                      ; (letras escritas en la fila: el nombre y «◀ »)
        txa
        beq     @s0
        jsr     pon
        iny
@s0:    pla
        jsr     pon
        iny
        jsr     espm
        lda     #C_CURSOR
        jsr     pon
        iny
        iny
        lda     #14                     ; la barra siempre en la misma columna
        jsr     rellena
        ldx     #0
@b:     lda     #C_BLOQUE
        cpx     opc_p
        bcc     @p
        beq     @p
        lda     #'-'
@p:     jsr     pon
        inx
        cpx     #9
        bne     @b
        tya
        clc
        adc     #9
        tay
        lda     #28
        jmp     rellena

; ------------------------------------------------------------------------------------------------ página de save states
; ◀ ▶ sobre una fila de la página (opc_sel 17-21). La primera activa o desactiva los save states y la última los
; mensajes, con cualquiera de las dos. Las otras: la combinación siguiente (▶) o la anterior (◀) de las SS_COMBOS, dando la
; vuelta y saltándose las que ya usan las otras dos filas. «Desactivada» (la última) solo en guardar y cargar.
; Z = 0 si se acaba de pulsar ◀ o ▶ (las repeticiones no cuentan). No toca X.
dos_valores:
        lda     opc_fresco
        and     #%00000011
        rts
dos_bit:    .byte   0, %00000001, 0, %00000010, %01000000, 0, %10000000   ; diagnóstico, (colores), último juego al encender y tras RESET, (EDFC), trucos

ssp_cambia:
        sec
        sbc     #SSP0
        beq     @act
        cmp     #4
        bcc     @combo
        jsr     dos_valores             ; los mensajes
        beq     @nada
        lda     opc_sm
        eor     #1
        sta     opc_sm
@nada:  rts
@act:   jsr     dos_valores
        beq     @nada
        lda     opc_ss
        eor     #1
        sta     opc_ss
        rts
@combo: sbc     #0                      ; (acarreo = 0: uno menos)
        sta     opc_c                   ; la fila: 0 guardar, 1 cargar, 2 menú
        tax
        lda     opc_sk,x
        sta     opc_p
@paso:  lda     nuevos
        lsr                             ; acarreo = ▶
        lda     opc_p
        bcc     @menos
        clc
        adc     #1
        cmp     #SS_COMBOS
        bcc     @pon
        lda     #0
        beq     @pon
@menos: sec
        sbc     #1
        bpl     @pon
        lda     #SS_COMBOS - 1
@pon:   sta     opc_p
        cmp     #SS_C_NINGUNA           ; «Desactivada»: solo guardar y cargar (las dos pueden estarlo)
        bne     :+
        ldx     opc_c
        cpx     #2
        beq     @paso
        bne     @ok
:       ldx     #2
@c:     cpx     opc_c
        beq     @sig
        lda     opc_sk,x
        cmp     opc_p
        beq     @paso                   ; la usa otra fila: una más
@sig:   dex
        bpl     @c
@ok:    ldx     opc_c
        lda     opc_p
        sta     opc_sk,x
        rts

; ptr = el texto propio X de la página de save states, en el idioma actual: 0-3 Abajo, Arriba, Izquierda, Derecha; 4-6 las
; etiquetas de guardar, cargar y menú; 7-8 las dos líneas de la nota; 10 y 11, activado y desactivado; 12 y 13, los mensajes (etiqueta y nota).
txt_s:  inx
        inx
        inx
        inx
        jmp     txt_p

; El título y la nota de la página (con la pantalla apagada).
ssp_fijos:
        en      FILA_ENC
        ldx     #T_PROPIO + 2
        jsr     txt_x
        jsr     cadm
        en      NT + 21 * 32 + 1
        ldx     #7
        jsr     txt_s
        jsr     cadm
        en      NT + 22 * 32 + 1
        ldx     #8
        jsr     txt_s
        jsr     cadm
        en      NT + 20 * 32 + 1
        ldx     #13
        jsr     txt_s
        jmp     cadm

; La fila X (17-21) de la página: «Save states  ◀ Activado ▶» o «Guardar  ◀ Abajo+Start ▶» (etiqueta en 9 columnas, la combinación y el resto en blanco).
ssp_fila:
        txa
        sec
        sbc     #SSP0
        beq     @act
        cmp     #4
        bcc     @combo
        en      FILA_SSM
        ldx     #12
        jsr     txt_s
        lda     opc_sm
        eor     #1
        bpl     @si                     ; (siempre)
@act:   en      FILA_SSE
        ldx     #T_PROPIO + 2
        jsr     txt_x
        lda     opc_ss
@si:    sta     opc_tmp
        jsr     cadm
        lda     #13
        jsr     rellena
        lda     #C_IZQ
        jsr     pon
        jsr     espm
        sty     opc_y
        ldx     #10
        lda     opc_tmp
        bne     :+
        inx
:       jsr     txt_s
        jsr     cadm
        jmp     @cola
@combo: sbc     #0                      ; (acarreo = 0: uno menos)
        sta     opc_c
        tax
        lda     vol_hi,x                ; (las mismas filas 7, 9 y 11 que los tres primeros chips de volumen)
        pha
        lda     vol_lo,x
        tax
        pla
        jsr     ppu_dir
        ldx     opc_c
        lda     opc_sk,x
        sta     opc_p
        txa
        clc
        adc     #4
        tax
        jsr     txt_s
        jsr     cadm
        lda     #9
        jsr     rellena
        lda     #C_IZQ
        jsr     pon
        jsr     espm
        sty     opc_y
        lda     opc_p
        jsr     ssp_nombre
@cola:  tya
        clc
        adc     opc_y
        tay
        ldx     #30                     ; (hasta la columna 31: «Izquierda+Select» llega a la 30)
        jmp     cola_w

; Escribe el nombre de la combinación A («Abajo+Start»...); Y = las letras.
ssp_nombre:
        sta     opc_tmp
        ldy     #0
        cmp     #SS_C_NINGUNA
        bne     :+
        ldx     #9                      ; «Desactivada»
        jsr     txt_s
        jmp     cadm
:       cmp     #8
        beq     @suf
        and     #3
        tax
        jsr     txt_s
        jsr     cadm
@suf:   lda     opc_tmp
        ldx     #15                     ; 8: «Select+B»
        cmp     #8
        beq     @l
        ldx     #7                      ; 4-7: «+Select»
        cmp     #4
        bcs     @l
        ldx     #0                      ; 0-3: «+Start»
@l:     lda     ssp_suf,x
        beq     @f
        jsr     pon
        inx
        iny
        bne     @l
@f:     rts

opc_guardar:
        ldx     #3
@f:     lda     firma_opc,x
        sta     OPC,x
        dex
        bpl     @f
        lda     vol_reg
        sta     OPC+4
        clc
        adc     #$5A
        sta     OPC+5
        ldx     opc_idi
        lda     opc_bits
        and     #%11001111
        ora     idi_bits,x              ; (bits 4-5: el idioma para un OS de antes, que solo conoce los tres primeros)
        sta     OPC+6
        clc
        adc     #$A5
        sta     OPC+7
        stx     OPC+23                  ; +23 el idioma y +24 su suma con +7 (principal.s: opc_cargar)
        txa
        clc
        adc     OPC+7
        sta     OPC+24
        lda     #$5A                    ; los seis pasos y su suma
        sta     opc_tmp
        ldx     #5
@v:     lda     vol_reg,x
        sta     OPC+8,x
        clc
        adc     opc_tmp
        sta     opc_tmp
        dex
        bpl     @v
        sta     OPC+14
        lda     opc_rst                 ; +15 RESET reinicia el juego (0 o 1) y +16 su suma + $A5
        sta     OPC+15
        clc
        adc     #$A5
        sta     OPC+16
        lda     opc_ss                  ; +17 save states (0 o 1) y +18 su suma + $A5
        sta     OPC_SS
        clc
        adc     #$A5
        sta     OPC_SS + 1
        lda     opc_sm                  ; +25 sin mensajes (0 o 1) y +26 su suma + $A5
        sta     OPC_SS_MSJ
        clc
        adc     #$A5
        sta     OPC_SS_MSJ + 1
        lda     opc_sk                  ; +19 guardar, +20 cargar, +21 menú (índices) y +22 su suma + $A5
        sta     OPC_SS_TECLAS
        clc
        adc     opc_sk + 1
        adc     opc_sk + 2
        adc     #$A5
        sta     OPC_SS_TECLAS + 3
        lda     opc_sk + 1
        sta     OPC_SS_TECLAS + 1
        lda     opc_sk + 2
        sta     OPC_SS_TECLAS + 2
        rts

; ------------------------------------------------------------------------------------------------ listas y tablas (en la ROM)
        .segment "OPCOVL"

; Etiquetas de las opciones: texto y dirección de la PPU (columna 1)
etq_id:     .byte   T_O_IDI, T_O_DIA, T_O_COL, T_O_ULE, T_O_ULR, T_PROPIO + 18, T_O_GG, T_PROPIO, T_PROPIO + 2, T_O_VOL, T_O_CTL, T_O_ACD
etq_hi:     .byte   >(NT + 5 * 32 + 1), >(NT + 8 * 32 + 1), >(NT + 11 * 32 + 1), >(NT + 14 * 32 + 1), >(NT + 16 * 32 + 1), >(NT + 18 * 32 + 1)
            .byte   >(NT + 19 * 32 + 1), >(NT + 20 * 32 + 1), >(NT + 21 * 32 + 1), >(NT + 22 * 32 + 1), >(NT + 23 * 32 + 1)
            .byte   >(NT + 24 * 32 + 1)
etq_lo:     .byte   <(NT + 5 * 32 + 1), <(NT + 8 * 32 + 1), <(NT + 11 * 32 + 1), <(NT + 14 * 32 + 1), <(NT + 16 * 32 + 1), <(NT + 18 * 32 + 1)
            .byte   <(NT + 19 * 32 + 1), <(NT + 20 * 32 + 1), <(NT + 21 * 32 + 1), <(NT + 22 * 32 + 1), <(NT + 23 * 32 + 1)
            .byte   <(NT + 24 * 32 + 1)
; REG_ROJA de cada opción elegida (18: las doce y los seis chips): la fila de tiles de su etiqueta (más la siguiente: el valor) o
; la fila del chip (los trucos Game Genie y RESET reinicia el juego llevan el valor en la misma fila que la etiqueta)
roja_reg:   .byte   5 | $40, 8 | $40, 11 | $40, 14 | $40, 16 | $40, 18, 19, 20, 21, 22, 23, 24
            .byte   7, 9, 11, 13, 15, 17
            .byte   5, 7, 9, 11, 13                           ; las cinco filas de la página de save states
; Rutinas que pintan el valor de las ocho primeras (menos 1: opc_val salta a ellas con un RTS)
val_lo:     .byte   <(opc_idiv - 1), <(opc_diag - 1), <(opc_color - 1), <(opc_ult - 1), <(opc_ulr - 1), <(opc_edv - 1), <(opc_gg - 1), <(opc_rstv - 1)
val_hi:     .byte   >(opc_idiv - 1), >(opc_diag - 1), >(opc_color - 1), >(opc_ult - 1), >(opc_ulr - 1), >(opc_edv - 1), >(opc_gg - 1), >(opc_rstv - 1)
; Descripción de la opción elegida ($FF = ninguna; una línea, la 25), de cada opción (18: las doce y los seis chips)
desc:       .byte   $FF, T_O_DN, $FF, T_O_UN, T_O_URN, T_PROPIO + 19, T_O_GGN, T_PROPIO + 1, T_PROPIO + 3, T_O_VD1, T_O_PAG, T_O_PAG
            .byte   $FF, $FF, $FF, $FF, $FF, $FF
            .byte   $FF, $FF, $FF, $FF, $FF
idi_bits:   .byte   $00, $10, $20, $00, $00, $00, $00
; Los textos propios (txt_x, txt_s) y el nombre del idioma: ovl_textos.py. El inglés; los demás los pone encima opc_lee
opc_txt:
        .include "opc_textos.inc"
ssp_suf:    .byte   "+Start", 0, "+Select", 0, "Select+B", 0
; Página de volumen: dónde está la fila de cada chip (7, 9, ... 17, desde la columna 2) y su nombre (seis letras)
vol_hi:     .byte   >(NT + 7 * 32 + 2), >(NT + 9 * 32 + 2), >(NT + 11 * 32 + 2), >(NT + 13 * 32 + 2), >(NT + 15 * 32 + 2), >(NT + 17 * 32 + 2)
vol_lo:     .byte   <(NT + 7 * 32 + 2), <(NT + 9 * 32 + 2), <(NT + 11 * 32 + 2), <(NT + 13 * 32 + 2), <(NT + 15 * 32 + 2), <(NT + 17 * 32 + 2)
vol_nom:    .byte   "FDS   VRC6  VRC7  5B    N163  MMC5  "
; Páginas de Controles y Acerca de: lista de textos del idioma y lista de textos fijos
pag_tr_lo:  .byte   <regs_ctl, <regs_acd
pag_tr_hi:  .byte   >regs_ctl, >regs_acd
pag_fj_lo:  .byte   <fijos_ctl, <fijos_acd
pag_fj_hi:  .byte   >fijos_ctl, >fijos_acd

        .include "fuente_idi.inc"
        .segment "OPCOVL"

; Los textos de la pantalla de opciones que no cambian con la opción elegida
regs_opc:
        reg     T_O_TIT, FILA_ENC
        reg     T_O_A1,  NT + 26 * 32 + 1
        reg     T_O_A2,  NT + 27 * 32 + 1
        .byte   $FF

regs_vol:
        reg     T_O_VOL, FILA_ENC
        reg     T_O_VP1, NT + 21 * 32 + 1
        reg     T_O_VP2, NT + 22 * 32 + 1
        reg     T_O_A1,  NT + 26 * 32 + 1
        reg     T_O_A2,  NT + 27 * 32 + 1
        .byte   $FF

regs_ssp:
        reg     T_O_A1,  NT + 26 * 32 + 1
        reg     T_O_A2,  NT + 27 * 32 + 1
        .byte   $FF

regs_ctl:
        reg     T_O_CTL, FILA_ENC
        reg     T_C_L,   NT + 6 * 32 + 1
        reg     T_C1,    NT + 7 * 32 + 2
        reg     T_C2,    NT + 8 * 32 + 2
        reg     T_C3,    NT + 9 * 32 + 2
        reg     T_C4,    NT + 10 * 32 + 2
        reg     T_C5,    NT + 11 * 32 + 2
        reg     T_C6,    NT + 12 * 32 + 2
        reg     T_C11,   NT + 13 * 32 + 2
        reg     T_C_J,   NT + 14 * 32 + 1
        reg     T_C7,    NT + 15 * 32 + 2
        reg     T_C8,    NT + 16 * 32 + 2
        reg     T_C9,    NT + 17 * 32 + 2
        reg     T_C10,   NT + 18 * 32 + 2
        reg     T_C_V,   NT + 27 * 32 + 1
        .byte   $FF
fijos_ctl:
        .byte   $FF

regs_acd:
        reg     T_D_TIT, FILA_ENC
        reg     T_D1,    NT + 7 * 32 + 1
        reg     T_D2,    NT + 8 * 32 + 1
        reg     T_D3,    NT + 10 * 32 + 1
        reg     T_D4,    NT + 12 * 32 + 1
        reg     T_D5,    NT + 14 * 32 + 1
        reg     T_D6,    NT + 19 * 32 + 1
        reg     T_C_V,   NT + 27 * 32 + 1
        .byte   $FF
fijos_acd:
        texto   NT + 6 * 32 + 1,        {"OpenFirmware N8 v", VERSION_OS}
        texto   NT + 11 * 32 + 2,       "Luisk Aycardi"
        texto   NT + 15 * 32 + 2,       "github.com/LuiskAycardi/"
        texto   NT + 16 * 32 + 2,       "OpenFirmware-EverDrive-N8-"
        texto   NT + 17 * 32 + 2,       "ChinaVersion"
        texto   NT + 20 * 32 + 2,       "ko-fi.com/luiskaycardi"
        .byte   $FF
