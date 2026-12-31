; principal.s — OS propio del EverDrive N8 clon, etapa 6: menú ordenado, información del juego y último juego.
; GPL-3.0-or-later. La entrada y el tipo de arranque están en arranque.s; la SD en sd.s; la FAT en fat.s; el
; lanzador en lanzar.s.
;
; Con la pantalla apagada: inicializa la tarjeta, monta la FAT y recorre la carpeta actual una vez (cuenta las
; entradas y guarda dónde empieza cada bloque de 16). Después enciende la pantalla (páginas de 20 filas, nombres de
; 30 letras en las columnas 1-30; la fila elegida va en rojo, sin cursor). La información de diagnóstico (arranque,
; contadores, SD y mando en vivo) es una opción de la pantalla de opciones y de fábrica está oculta. Arriba y abajo mueven el
; cursor (al pasar del borde se cambia de página), derecha e izquierda cambian de página, A o Start abren la
; entrada (una carpeta se recorre; un juego se lanza) y B vuelve a la carpeta de arriba. Mantener una dirección la
; repite. Con Select pulsado solo valen derecha e izquierda (saltan a la letra siguiente o anterior): Select y luego
; Select+A es el reset del kit Lava. La lista va en orden alfabético (orden.s), con las carpetas primero; con el
; cursor quieto, la fila 26 muestra el mapper, los tamaños y si el juego tiene pila. Los nombres de la carpeta
; quedan además en la PRG-RAM (orden.s, bancos 9-11): las páginas ordenadas se rinden sin leer la tarjeta (leer_pagina).
; La carpeta y el juego del último
; lanzamiento se guardan en la PRG-RAM con pila (banco 8): al encender, el menú vuelve a ellos. Select+Start abre la
; pantalla de opciones: el volumen del sonido de expansión (reg 137 del FPGA al lanzar), también en el banco 8.
;
; Los nombres: el largo (LFN) si lo hay, si no el 8.3 (con las minúsculas que marca Windows en el byte 12); sin la
; extensión «.nes»; las carpetas acaban en «/»; si no cabe, «…». No se listan «.», «..», lo oculto ni lo que
; empieza por punto (archivos de macOS como «._juego.nes»).
;
; La ruta (hasta PROF carpetas), la caché de páginas y el texto de la lista viven en el segmento GRANDE, dentro de
; la imagen del OS: llegan a cero al encender y sobreviven a los resets y a la vuelta de un juego, así que al volver
; de un juego el menú abre su carpeta con el cursor sobre él.

        .setcpu "6502"
        .include "os.inc"
        .include "version.inc"
        .include "textos_ids.inc"

        .export principal, nmi, ppu_dir, cadena, info_de_ent, dec16, fila_blanca, copia_src, fuente
        .export vol_reg, textos_fijos, espacio, sin_scroll, repetir, subir_filas, releer_lista
        .export sf_tiles, reg_chr, ruta_n
        .exportzp tmp2, pagina, fila_c
        .export fila_roja, fila_info, reencender, firma_opc, opc_bits, opc_idi, opc_rst, pintar_fijos, compon_ayuda, temas
        .exportzp antes, nuevos, fila_sub, filas_pend, sel_ant
        .import txt_src, txt_ptr, idioma_arranque, ovl_localizar, ovl_cargar, fuente_alta
        .exportzp ptr, dst, src, botones, nmis, mando_on, w16
        .import banco, mj_recargar, mj_log, cargar_ultimo, guardar_ultimo
        .export ruta_n, abrir_actual
        .exportzp cur_k, cur_k_ok, sel_k, tmp
        .import tipo_arranque, arranques, resets, vueltas
        .import sd_iniciar, sd_error, sd_r1, sd_sdhc
        .import fat_montar, dir_abrir_raiz, dir_abrir_c, dir_siguiente, dir_guardar, dir_restaurar, ent_clus, n_edfc
        .import fat_error, fat_tipo, fat_spc, lfn_buf, lfn_val
        .import n_punto
        .import lanzar, l_error, nombre_rbf, ultimo_juego, ult_pagina, ult_fila
        .import partida_pendiente, pt_err, banco_marca, fds_pend, partida_nombre, gg_pantalla, gg_aviso
        .import orden_ini, orden_clave, orden_fin, orden_k, orden_letra, ord_ok, orden_nombre, orden_nom_traer
        .import orden_puesto
        .importzp ord_src, ord_k, ord_n
        .import leer_cabecera, l_prg16, l_chr8, l_cfg, arch_abrir, arch_leer
        .import fds_reconocer, fds_caras, fds_cod, fds_rev
        .importzp l_mapper, l_n20, l_vista
        .import nsf_es, sector
        .importzp dir_ent, dir_pos, clus

ESC_ESPERA = 60                 ; fotogramas quieto con el nombre al principio antes de desplazarlo: 1 s
ESC_PASO   = 8                  ; fotogramas por letra
ESC_FINAL  = 90                 ; fotogramas quieto con el final a la vista: 1,5 s
AVISO_FOT = 240                ; fotogramas que dura un aviso (M_GUARDADA, M_DISCO): 4 s
FILA_T   = 6                    ; fila de tiles de la pantalla de la primera fila de la lista (FILA_LISTA)
FILA_AYU = FILAS + 2            ; fila de filas_txt para la fila 27 de la pantalla
BLOQ    = 16                    ; entradas por bloque de la caché pag_pos (posición del recorrido al principio de cada uno)
MAX_PAG = 255                   ; páginas que se recuerdan: 4080 entradas por carpeta como mucho
LFN_MAX = 64                    ; tamaño de lfn_buf (fat.s)

; ------------------------------------------------------------------------------------------------ variables
        .segment "ZEROPAGE"
ptr:        .res 2
botones:    .res 1              ; A en el bit 7 ... Derecha en el bit 0
tmp:        .res 1
tmp2:       .res 1
msk:        .res 1
nmis:       .res 2              ; lo incrementa la NMI: un fotograma = una NMI
mando_on:   .res 1              ; 0 mientras arranca: la NMI no lee el mando (ver nmi)
cuenta:     .res 1
sd_bien:    .res 1              ; 1 = hay carpeta y se puede navegar
sel_ant:    .res 1              ; fila donde está pintado el cursor ($FF = en ninguna)
antes:      .res 1              ; botones del fotograma anterior
nuevos:     .res 1              ; botones recién pulsados
dst:        .res 2              ; texto de la fila que se escribe
src:        .res 2              ; nombre que se copia
entradas:   .res 2              ; entradas de la carpeta
paginas:    .res 1
pagina:     .res 1              ; página a la vista (de FILAS entradas)
fila_c:     .res 1              ; fila del cursor (0-19)
filas_pag:  .res 1              ; entradas en la página a la vista
filas_pend: .res 1              ; filas de texto que faltan por subir a la PPU
fila_sub:   .res 1              ; siguiente fila que se sube
resto:      .res 1
tmp3:       .res 2              ; puesto (pagina x 20 + fila): producto parcial
dig:        .res 1
impreso:    .res 1
msj_ini:    .res 1              ; mensaje al encender la pantalla (lo que pasó con la partida pendiente)
w16:        .res 2              ; puesto o k en curso
cuenta2:    .res 1
info_pag:   .res 1              ; dónde estaba el cursor la última vez (fila 26: información del juego)
info_fila:  .res 1
info_cnt:   .res 1              ; fotogramas que faltan para leer la información (0 = ya está o no toca)
info_borrar: .res 1             ; 1 = vaciar la fila 26 (el cursor se ha movido)
info_ocul:  .res 1              ; fotogramas que faltan para borrar la información ya mostrada (0 = nada que borrar)
rep_dir:    .res 1              ; dirección mantenida y fotogramas que lleva (repetición)
rep_cnt:    .res 1
pad_ant:    .res 1              ; la lectura anterior del mando, sin filtrar (NMI)
dir_min:    .res 1              ; las direcciones que han estado pulsadas en TODAS las lecturas del mando desde la última vez que repetir
                                ; miró (la NMI hace el AND; $FF = ninguna soltada). El OS puede estar bloqueado leyendo la SD varios
                                ; fotogramas sin llamar a repetir: una dirección soltada y vuelta a pulsar en ese tiempo no cuenta como mantenida.
sel_k:      .res 2              ; k (orden de la FAT) de la entrada del cursor (buscar_sel)
cur_k:      .res 2              ; k donde hay que poner el cursor después de recorrer la carpeta
cur_k_ok:   .res 1
ini_p:      .res 2              ; letra_ant: puesto de partida
pend_ini:   .res 1              ; filas pendientes al empezar el fotograma
repintar:   .res 1              ; 1 = se ha leído una página: volver a poner en rojo la fila del cursor
msg_num:    .res 1              ; mensaje que se está mostrando (L_* o M_*), mientras mensaje lo prepara
ayuda_msg:  .res 1              ; mensaje cuya ayuda está en la fila 27 (0 = la ayuda fija o el «Mando:» del diagnóstico)
aviso_cnt:  .res 1              ; fotogramas que faltan para que un aviso (M_GUARDADA, M_DISCO) se borre solo (0 = nada)
idi_fallo:  .res 1              ; L_SINLANG si al arrancar no se pudo cargar el idioma guardado
mando_lo:   .res 1              ; byte bajo de la dirección de la PPU donde van los botones del mando en vivo (diagnóstico)

        .segment "BSS"
vol_reg:    .res 6              ; volumen del sonido de expansión de cada chip: FDS, VRC6, VRC7, 5B, N163, MMC5; 0-8 (4 = calibrado),
                                ; el valor del reg 137 al lanzar un juego con ese chip (lanzar.s)
opc_rst:    .res 1              ; bit 0 = RESET reinicia el juego, bit 1 = ocultar la carpeta EDFC (de fábrica 0): N8OP +15 (y +16 = su suma + $A5); lanzar.s, reg 136
opc_idi:    .res 1              ; idioma elegido (0-6: os.inc, IDIOMAS): N8OP +23 (y +24 = su suma con +7)
opc_bits:   .res 1              ; opciones: bit 0 = diagnóstico a la vista (de fábrica, 0); bit 1 = 1: no abrir el último juego al
                                ; encender (de fábrica, 0 = sí); bits 2-3 = tema de colores (0 = clásico); bits 4-5 = idioma
                                ; (solo al guardar y al cargar; el que vale es opc_idi); bit 6 = 1: tras RESET en un juego, el menú
                                ; abre la raíz con el cursor arriba (de fábrica, 0 = vuelve al juego); bit 7 = 1: trucos Game Genie
                                ; activados (de fábrica, 0 = no) (opciones.s, idioma.s, gg.s)
diag_err:   .res 1              ; código del error de la tarjeta o de la FAT que se ve en la fila de la SD
esc_act:    .res 1              ; 1 = el nombre de la fila elegida se desplaza (esc_pinta)
esc_pos:    .res 1              ; letras que se ha desplazado ya (0 = la fila tal como está en filas_txt)
esc_max:    .res 1              ; las que se desplaza en total (el nombre menos ANCHO letras)
esc_cnt:    .res 1              ; fotogramas hasta el siguiente paso

        .segment "GRANDE"
pag_pos:    .res 12 * MAX_PAG   ; posición del recorrido al principio de cada página (fat.s: dir_guardar)
filas_txt:  .res (FILAS + 3) * ANCHO    ; fila 0: cabecera (carpeta y página); 1-20: la lista; 21: información; 22: fila 27 de la pantalla
filas_dir:  .res FILAS          ; $10 = la fila es una carpeta
esc_buf:    .res LFN_MAX + 1    ; el nombre entero de la fila elegida (con extensión, y «/» si es carpeta), para desplazarlo
corto_buf:  .res 14             ; nombre 8.3 como texto
num_buf:    .res 8
ruta_n:     .res 1              ; profundidad (0 = raíz)
ruta_clus:  .res 4 * PROF       ; clúster de cada carpeta de la ruta
ruta_pag:   .res PROF           ; página y fila del cursor en la carpeta de arriba (para volver con B)
ruta_fila:  .res PROF
ruta_nom:   .res NOM * PROF     ; nombre de cada carpeta (para la cabecera)
; (RUTA_TAM, en os.inc: ruta_n ... ruta_nom, seguidos)

; ------------------------------------------------------------------------------------------------ código
        .segment "CODE"

.macro en dir                   ; coloca la escritura de la PPU en una dirección de la pantalla
        lda     #>(dir)
        ldx     #<(dir)
        jsr     ppu_dir
.endmacro

.macro escribe txt              ; escribe una cadena fija
        lda     #<txt
        sta     ptr
        lda     #>txt
        sta     ptr+1
        jsr     cadena
.endmacro

principal:
        lda     $5FF8                   ; multijuego (112.RBF): ¿vuelta para cargar otro trozo? (si no, bus abierto: $5F)
        cmp     #$4D
        bne     @no_mj
        jsr     sd_iniciar
        bcs     @no_mj
        jsr     fat_montar
        bcs     @no_mj
        jsr     ovl_localizar
        jsr     mj_log                  ; 111.RBF: EDFC/MJLOG.TXT (si está) y mj_recargar: carga el trozo y vuelve al juego; solo vuelve aquí si algo falla
@no_mj:
        lda     #$FF
        sta     dir_min
        jsr     opc_cargar              ; el volumen guardado (también para el modo banco)
        lda     #REG_CHR
        sta     REG_SEL
        lda     #0
        sta     REG_DAT

        jsr     subir_fuente
        jsr     paleta
        jsr     borrar_pantalla
        lda     #<textos
        sta     ptr
        lda     #>textos
        sta     ptr+1
        jsr     textos_fijos            ; el título; el diagnóstico se pinta al final (pintar_fijos)

        lda     #$80                    ; NMI activa con la pantalla apagada: cuenta fotogramas y lee el mando
        sta     PPUCTRL

        lda     tipo_arranque           ; al encender, la raíz (GRANDE ya llega a cero; por si acaso)
        bne     @no_frio
        sta     ruta_n
@no_frio:
        jsr     sd_iniciar
        bcc     :+
        jmp     @error_sd
:       jsr     fat_montar
        bcc     :+
        jmp     @error_fat
:       jsr     ovl_localizar           ; EDFC/OS.BIN: de ahí se leen los overlays (overlay.s)
        lda     #0                      ; el idioma guardado a la ranura (si no está ya); si falla, su aviso va el último
        sta     idi_fallo
        jsr     idioma_arranque
        bcc     :+
        lda     #L_SINLANG
        sta     idi_fallo
:       jsr     fuente_alta             ; la mitad alta de la fuente ($80-$FF), la del idioma
        jsr     partida_pendiente       ; la partida del último juego (vuelta de juego o encendido con pila)
        sta     msj_ini
        jsr     fds_pend                ; y su disco FDS (solo al volver: la SRAM PRG no tiene pila)
        cmp     #0
        beq     :+
        sta     msj_ini
:       lda     msj_ini
        bne     :+
        lda     idi_fallo
        sta     msj_ini
:
        jsr     banco                   ; con EDFC/BANCO.TXT: la pantalla del modo banco (no vuelve)
        lda     #0
        sta     pagina
        sta     fila_c
        lda     tipo_arranque           ; al encender: la carpeta y el juego del último lanzamiento (si la opción lo quiere)
        bne     @no_frio2
        lda     #0
        sta     cur_k_ok
        lda     opc_bits
        and     #2
        bne     @abrir                  ; «Último juego al encender: No»: la raíz con el cursor arriba
        jsr     cargar_ultimo
        jmp     @abrir
@no_frio2:
        lda     tipo_arranque           ; al volver de un juego: el cursor sobre él (su k en la carpeta)
        cmp     #TIPO_VUELTA
        beq     @vuelta
        lda     ult_pagina              ; un RESET en el menú: la carpeta (ruta_n) y la página y la fila del cursor que había
        sta     pagina                  ; (leer_pagina deja la página y el cursor dentro de la carpeta si ya no caben)
        lda     ult_fila
        sta     fila_c
        jmp     @abrir
@vuelta:
        lda     opc_bits
        and     #%01000000
        beq     @vuelve
        lda     #0                      ; «Último juego tras RESET: No»: la raíz con el cursor arriba
        sta     ruta_n
        sta     cur_k_ok
        beq     @abrir
@vuelve:
        lda     ultimo_juego
        sta     cur_k
        lda     ultimo_juego+1
        sta     cur_k+1
        lda     #1
        sta     cur_k_ok
@abrir: jsr     escanear
        bcc     @bien
        lda     #0
        sta     cur_k_ok
        lda     ruta_n                  ; la carpeta guardada no se lee: a la raíz
        beq     @error_fat
        lda     #0
        sta     ruta_n
        sta     pagina
        sta     fila_c
        jsr     escanear
        bcs     @error_fat
@bien:  lda     cur_k_ok                ; k -> su puesto en el orden de ahora: página y fila
        beq     @sin_k
        lda     cur_k
        ldx     cur_k+1
        jsr     orden_puesto
        sta     w16
        stx     w16+1
        lda     w16
        cmp     entradas
        lda     w16+1
        sbc     entradas+1
        bcs     @sin_k                  ; ya no está (otra tarjeta): al principio
        jsr     div20                   ; puesto -> página y fila
        sta     pagina
        stx     fila_c
@sin_k: lda     #1
        sta     sd_bien
        jsr     leer_pagina
        ldx     #FILAS + 1
        jsr     subir_filas
        jmp     @pantalla
@error_sd:
        lda     sd_error
        jmp     @error
@error_fat:
        lda     fat_error
@error: sta     diag_err

@pantalla:
        jsr     pintar_fijos            ; (con la pantalla todavía apagada) diagnóstico o ayuda, y el error de la SD si lo hay
        lda     #$FF
        sta     sel_ant
        jsr     fila_roja               ; ninguna fila en rojo todavía (un RESET dentro del OS no apaga el registro)
        lda     #FILA_INFO_T            ; la línea de información (mapper, tamaños) en el color 3 (issue #16)
        jsr     fila_info
        lda     #$FF
        sta     antes                   ; lo que esté pulsado al encender la pantalla no cuenta
        sta     info_pag                ; ($FF) la información del juego, cuando el cursor se quede quieto
        lda     msj_ini
        beq     encender
        jmp     mensaje
encender:
        lda     #$80
        sta     PPUCTRL
        lda     #1
        sta     mando_on
        lda     nmis
@vb:    cmp     nmis
        beq     @vb
        jsr     sin_scroll
        lda     #%00001010              ; fondo visible, también en la columna izquierda
        sta     PPUMASK

; Un paso por fotograma, sincronizado con la NMI. Lo que escribe en la PPU va al principio (VBlank): dos filas de
; texto pendientes como mucho (unas 600 ciclos cada una), el mando (solo con el diagnóstico) y el cursor (dos filas).
; Con la pantalla encendida, nada más escribe en la PPU: todo pasa por aquí (filas_pend / subir_filas).
bucle:
        lda     nmis
@vb:    cmp     nmis
        beq     @vb
        lda     filas_pend              ; ¿hay filas que subir en este fotograma? (el cursor espera)
        sta     pend_ini
        lda     pagina                  ; dónde está el cursor, por si llega un RESET en el menú (principal: @no_frio2)
        sta     ult_pagina
        lda     fila_c
        sta     ult_fila
        ldx     #2
        jsr     subir_filas
        lda     opc_bits                ; el mando en vivo, solo con el diagnóstico
        and     #1
        beq     :+
        lda     ayuda_msg               ; con la ayuda de un error en la fila 27, el mando en vivo espera
        bne     :+
        jsr     valores_vivos
:       jsr     esc_pinta               ; (el nombre largo de la fila elegida; el cursor solo escribe si se ha movido)
        jsr     cursor
        jsr     sin_scroll
        jsr     entrada
        jsr     info_tick
        jmp     bucle

; Cursor y fila seleccionada en rojo: la FPGA sirve la fuente roja (tabla $1000) en la fila de tiles que dice su registro 142
; (REG_ROJA), así que mover el cursor es escribir ese registro: la fila no se reescribe. sel_ant = la fila de la lista que
; está en rojo ($FF = ninguna). Solo en un fotograma sin filas de texto pendientes. Después de leer una página (`repintar`)
; se vuelve a poner. Sin entradas, no hay cursor.
cursor: lda     sd_bien
        beq     @fin
        lda     pend_ini
        bne     @fin
        lda     repintar
        bne     @rep
        lda     filas_pag
        beq     @sin
        lda     fila_c
        cmp     sel_ant
        beq     @fin
        ldx     sel_ant                 ; la de antes, con su texto de siempre: si su nombre se estaba desplazando,
        bmi     @pon                    ; vuelve a su «…» (el color lo pone la FPGA, pero el texto no se arregla solo)
        jsr     fila_ppu
        lda     fila_c
@pon:   sta     sel_ant
        clc
        adc     #FILA_T                 ; la fila de tiles de la pantalla
        bne     fila_roja
@rep:   lda     #0
        sta     repintar
        lda     filas_pag
        bne     @c
@nada:  lda     #$FF
        sta     sel_ant
        bne     fila_roja
@c:     lda     fila_c
        jmp     @pon
@sin:   lda     sel_ant
        bpl     @nada
@fin:   rts

; REG_ROJA = A (la fila de tiles en rojo; bit 6 = también la siguiente; $FF = ninguna). Cambia X.
fila_info:                              ; REG_INFO = A (la fila de tiles en el color 3; $FF = ninguna). Cambia X.
        ldx     #REG_INFO
        bne     fila_reg
fila_roja:
        ldx     #REG_ROJA
fila_reg:
        stx     REG_SEL
        sta     REG_DAT
        rts

; Escribe en la PPU la fila X de la lista (su texto de filas_txt).
fila_ppu:
        inx                             ; filas_txt: la fila 0 es la cabecera
        lda     txt_lo,x
        sta     ptr
        lda     txt_hi,x
        sta     ptr+1
; Lo mismo con las 30 letras de (ptr) (X = la fila + 1).
fila_ptr:
        lda     sub_hi,x
        pha
        lda     sub_lo,x
        tax
        pla
        jsr     ppu_dir
        ldy     #0
@t:     lda     (ptr),y
        sta     PPUDATA
        iny
        cpy     #ANCHO
        bne     @t
        rts

; Nombre largo de la fila elegida (en rojo): si pasa de ANCHO letras, tras 1 s quieto se desplaza una letra cada 8 fotogramas
; hasta ver el final, se queda 1,5 s y vuelve al principio (la fila tal como está en filas_txt, con su «…»), y así mientras el
; cursor siga ahí. esc_preparar (mostrar_info) lo arma; mover el cursor (info_tick), leer_pagina y las opciones lo paran. Solo escribe en un
; fotograma sin filas pendientes ni cambio del cursor (el cursor y esta rutina no escriben a la vez), antes de `cursor`.
esc_pinta:
        lda     esc_act
        beq     @fin
        lda     pend_ini
        ora     repintar
        bne     @fin
        lda     fila_c
        cmp     sel_ant                 ; el cursor se acaba de mover: primero lo pinta él
        bne     @fin
        dec     esc_cnt
        bne     @fin
        ldy     #ESC_PASO
        lda     esc_pos
        cmp     esc_max
        bcs     @vuelta
        inc     esc_pos
        lda     esc_pos
        cmp     esc_max
        bne     :+
        ldy     #ESC_FINAL
:       sty     esc_cnt
        clc
        lda     #<esc_buf
        adc     esc_pos
        sta     ptr
        lda     #>esc_buf
        adc     #0
        sta     ptr+1
        ldx     fila_c
        inx
        jmp     fila_ptr
@vuelta:
        lda     #0
        sta     esc_pos
        lda     #ESC_ESPERA
        sta     esc_cnt
        ldx     fila_c
        jmp     fila_ppu
@fin:   rts

; dir_ent = la entrada del cursor: si su nombre (con extensión, y «/» si es carpeta) pasa de ANCHO letras, lo copia a
; esc_buf y arma el desplazamiento. Si ya se desplaza (cualquier cambio de fila o de página lo para), lo deja como está.
esc_preparar:
        lda     esc_act
        bne     @fin
        jsr     nombre_src
        ldy     #0
@c:     lda     (src),y
        beq     @n
        sta     esc_buf,y
        iny
        cpy     #LFN_MAX
        bne     @c
@n:     tya
        tax                             ; X = las letras
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        beq     @sin
        lda     #'/'
        sta     esc_buf,x
        inx
@sin:   cpx     #ANCHO + 1
        bcc     @fin                    ; cabe entero: no hay nada que desplazar
        txa
        sec
        sbc     #ANCHO
        sta     esc_max
        lda     #0
        sta     esc_pos
        lda     #ESC_ESPERA
        sta     esc_cnt
        lda     #1
        sta     esc_act
@fin:   rts

; Sube a la PPU hasta X filas de texto pendientes (filas_txt -> pantalla).
subir_filas:
        stx     cuenta
@b:     lda     filas_pend
        beq     @fin
        ldx     fila_sub
        lda     sub_hi,x
        pha
        lda     sub_lo,x
        tax
        pla
        jsr     ppu_dir
        ldx     fila_sub
        lda     txt_lo,x
        sta     ptr
        lda     txt_hi,x
        sta     ptr+1
        ldy     #0
@c:     lda     (ptr),y
        sta     PPUDATA
        iny
        cpy     #ANCHO
        bne     @c
        inc     fila_sub
        dec     filas_pend
        dec     cuenta
        bne     @b
@fin:   rts

; Mando: con Select pulsado, solo Select+Start (opciones) y Select+derecha/izquierda (letra). Abajo/arriba: cursor
; (cambia de página en el borde); derecha/izquierda: página; A o Start solos: abrir; B solo: volver.
entrada:
        lda     antes
        eor     #$FF
        and     botones
        sta     nuevos
        lda     botones
        sta     antes
        jsr     repetir
        lda     sd_bien
        beq     @fin
        lda     botones
        and     #%00100000
        beq     @sin_sel
        lda     nuevos                  ; Select + Start: opciones
        and     #%00010000
        beq     :+
        jmp     opciones
:       lda     nuevos                  ; Select + derecha / izquierda: letra siguiente / anterior
        and     #%00000001
        beq     :+
        jmp     letra_sig
:       lda     nuevos
        and     #%00000010
        beq     @fin
        jmp     letra_ant
@sin_sel:
        lda     nuevos
        and     #%00000100
        beq     @n1
        jsr     abajo
@n1:    lda     nuevos
        and     #%00001000
        beq     @n2
        jsr     arriba
@n2:    lda     nuevos
        and     #%00000001
        beq     @n3
        jsr     pag_der
@n3:    lda     nuevos
        and     #%00000010
        beq     @n4
        jsr     pag_izq
@n4:    lda     nuevos
        and     #%10010000              ; A o Start recién pulsados...
        beq     @n5
        lda     botones
        cmp     #%10000000              ; ...y solos
        beq     @abrir
        cmp     #%00010000
        bne     @n5
        jmp     abrir_start             ; Start solo: con los trucos activados, la pantalla de trucos del juego
@n5:    lda     nuevos
        and     #%01000000
        beq     @fin
        lda     botones
        cmp     #%01000000
        bne     @fin
        jmp     volver
@abrir: jmp     abrir_sel
@fin:   rts

; Mantener una dirección: a los 20 fotogramas se repite cada 4 (como si se volviera a pulsar).
repetir:
        lda     dir_min                 ; ¿la dirección que se repetía se soltó en algún momento (aunque ahora esté pulsada)?
        ldx     #$FF
        stx     dir_min
        and     rep_dir
        cmp     rep_dir
        beq     @sigue
        lda     #0                      ; sí: una pulsación nueva (con sus 20 fotogramas de espera)
        sta     rep_dir
        lda     botones
        and     #%00001111
        ora     nuevos
        sta     nuevos
@sigue: lda     botones
        and     #%00001111
        beq     @cero
        cmp     rep_dir
        beq     @mismo
        sta     rep_dir
        lda     #0
        sta     rep_cnt
        rts
@mismo: inc     rep_cnt
        lda     rep_cnt
        cmp     #20
        bcc     @fin
        lda     #16
        sta     rep_cnt
        lda     rep_dir
        ora     nuevos
        sta     nuevos
@fin:   rts
@cero:  sta     rep_dir
        sta     rep_cnt
        rts

; Abajo en la última fila pasa a la página siguiente con el cursor en la primera fila; arriba en la primera, a la anterior con el
; cursor en la última (leer_pagina deja fila_c en la última si la página tiene menos filas). Da la vuelta como derecha e
; izquierda; con una sola página, abajo en la última fila va a la primera y arriba en la primera, a la última.
abajo:  ldx     fila_c
        inx
        cpx     filas_pag
        bcs     @sig
        stx     fila_c
        rts
@sig:   ldx     #0
        stx     fila_c
        lda     paginas
        cmp     #2
        bcc     @fin
        jmp     pag_mas
@fin:   rts

arriba: lda     fila_c
        beq     @ini
        dec     fila_c
        rts
@ini:   lda     paginas
        cmp     #2
        bcc     @una
        lda     #FILAS - 1
        sta     fila_c
        jmp     pag_menos
@una:   ldx     filas_pag
        beq     @fin
        dex
        stx     fila_c
@fin:   rts

pag_der:
        lda     paginas
        cmp     #2
        bcc     pag_fin
pag_mas:
        ldx     pagina
        inx
        cpx     paginas
        bcc     @p
        ldx     #0
@p:     stx     pagina
        jmp     leer_pagina
pag_izq:
        lda     paginas
        cmp     #2
        bcc     pag_fin
pag_menos:
        ldx     pagina
        bne     @p
        ldx     paginas
@p:     dex
        stx     pagina
        jmp     leer_pagina
pag_fin:
        rts

; A sobre la fila del cursor: entra en la carpeta o lanza el juego (con los trucos activados, tras avisar de los suyos).
abrir_sel:
        lda     filas_pag
        beq     @fin
        ldx     fila_c
        lda     filas_dir,x
        bne     entrar
        lda     opc_bits
        bpl     @lanza                  ; trucos Game Genie en «No»
        jsr     gg_prep
        bcs     @lanza
        jsr     gg_aviso                ; (un fallo del overlay no impide lanzar)
        bcs     @lanza
        lda     #%00001010              ; acarreo = 0: el aviso está en pantalla y sigue a la vista mientras carga
        jmp     lanzar_vista
@lanza: jmp     lanzar_sel
@fin:   rts

; Start sobre un juego con los trucos activados (gg.s): si tiene EDFC/GG/<nombre>.txt, su pantalla de trucos; B vuelve al menú
; (la pantalla no vuelve) y Start lanza. Sin archivo, con otra cosa que un .nes o sin el overlay, lanza como siempre.
abrir_start:
        lda     opc_bits
        bpl     abrir_sel
        lda     filas_pag
        beq     @fin
        ldx     fila_c
        lda     filas_dir,x
        bne     abrir_sel
        jsr     gg_prep
        bcs     @lanza
        jsr     gg_pantalla
@lanza: jmp     lanzar_sel
@fin:   rts

; Deja listo el nombre del juego del cursor para el overlay de los trucos (dir_ent y pt_*, como al lanzar). Acarreo = 1 si falla.
gg_prep:
        jsr     buscar_sel
        bcs     @fin
        jsr     partida_nombre
        clc
@fin:   rts

entrar: lda     ruta_n
        cmp     #PROF
        bcc     @cabe
        lda     #M_PROF
        jmp     mensaje
@cabe:  jsr     buscar_sel
        bcc     @ok
        lda     #L_SD
        jmp     mensaje
@ok:    ldx     ruta_n
        lda     pagina
        sta     ruta_pag,x
        lda     fila_c
        sta     ruta_fila,x
        jsr     ent_clus
        lda     ruta_n
        asl
        asl
        tax
        ldy     #0
@c:     lda     clus,y
        sta     ruta_clus,x
        inx
        iny
        cpy     #4
        bne     @c
        ldx     fila_c                  ; el nombre, del texto de la fila (sin la «/» final)
        inx
        jsr     fila_dst
        ldx     ruta_n
        lda     nom_desp,x
        tax
        ldy     #0
@n:     lda     (dst),y
        cmp     #'/'
        beq     @fin_n
        sta     ruta_nom,x
        inx
        iny
        cpy     #NOM
        bne     @n
        beq     @sube
@fin_n: lda     #0
        sta     ruta_nom,x
@sube:  inc     ruta_n
        lda     #0
        sta     pagina
        sta     fila_c
        jmp     cambiar_carpeta

; B: a la carpeta de arriba, con el cursor donde estaba.
volver: lda     ruta_n
        beq     @fin
        dec     ruta_n
        ldx     ruta_n
        lda     ruta_pag,x
        sta     pagina
        lda     ruta_fila,x
        sta     fila_c
        jmp     cambiar_carpeta
@fin:   rts

; Recorre la carpeta nueva y deja su primera página en filas_txt para que el bucle la suba en el VBlank (sin apagar la
; pantalla: mientras se recorre, y hasta que llegan las filas, se sigue viendo la carpeta de antes). Si no se puede
; leer, vuelve a la raíz y lo dice.
cambiar_carpeta:
        jsr     escanear
        bcc     @ok
        lda     #0
        sta     ruta_n
        sta     pagina
        sta     fila_c
        lda     fat_error
        pha
        jsr     escanear
        jsr     leer_pagina
        pla
        sta     fat_error
        lda     #L_SD
        jmp     mensaje
@ok:    jsr     leer_pagina
        jsr     borrar_msj
        lda     #$FF                    ; carpeta nueva: información del juego cuando el cursor se quede quieto
        sta     info_pag
        jmp     reencender

; Tras cambiar de idioma en las opciones: la zona de trabajo (el índice del orden alfabético) se pisó al leer LANG.BIN.
; Se vuelve a recorrer la carpeta (con la pantalla apagada: llama opciones.s), se rehace la página a la vista
; (cabecera y «carpeta vacía» en el idioma nuevo) y se borra el mensaje de antes, que estaba en el idioma anterior.
releer_lista:
        jsr     escanear
        bcc     @ok
        lda     #0                      ; la carpeta no se lee: la raíz
        sta     ruta_n
        sta     pagina
        sta     fila_c
        jsr     escanear
@ok:    jsr     leer_pagina
        jsr     borrar_msj
        lda     #$FF                    ; la información del juego, otra vez cuando el cursor se quede quieto
        sta     info_pag
        jmp     banco_marca             ; escanear y leer_pagina dejan la ventana en los bancos 0-11: el overlay de las
                                        ; opciones, que nos llama, corre en el banco 8 y lo necesita al volver

; dir_ent = entrada de la fila del cursor. Acarreo = 1 si falla.
buscar_sel:
        lda     fila_c
        jsr     puesto
        jsr     orden_k
        sta     sel_k
        stx     sel_k+1
; dir_ent = entrada k (A bajo, X alto) en el orden de la FAT: vuelve al principio de su bloque de 16 (pag_pos) y
; avanza. Acarreo = 1 si falla. (La carpeta ordenada guardaba antes la posición exacta de cada entrada en los bancos
; 9-11; ahora ahí están los nombres visibles y el bloque de 16 le basta: una lectura de más, al lanzar y en la fila de
; información.)
traer_k:
        sta     w16
        stx     w16+1
        lda     w16+1                   ; bloque = k / 16
        asl
        asl
        asl
        asl
        sta     tmp
        lda     w16
        lsr
        lsr
        lsr
        lsr
        ora     tmp
        jsr     pos_pagina
        jsr     dir_restaurar
        lda     w16
        and     #BLOQ - 1
        tax
@b:     stx     cuenta2
        jsr     ent_sig
        bcs     @fin
        ldx     cuenta2
        dex
        bpl     @b
        clc
@fin:   rts

; A:X = puesto de la fila A de la página a la vista (pagina x 20 + A); también en w16.
puesto: sta     tmp
        lda     pagina
        sta     w16
        lda     #0
        sta     w16+1
        asl     w16
        rol     w16+1
        asl     w16
        rol     w16+1                   ; 4 x página
        lda     w16
        sta     tmp3
        lda     w16+1
        sta     tmp3+1
        asl     w16
        rol     w16+1
        asl     w16
        rol     w16+1                   ; 16 x página
        lda     w16
        clc
        adc     tmp3
        sta     w16
        lda     w16+1
        adc     tmp3+1
        sta     w16+1                   ; 20 x página
        lda     w16
        clc
        adc     tmp
        sta     w16
        bcc     :+
        inc     w16+1
:       ldx     w16+1
        rts

; w16 / 20: A = cociente, X = resto (w16 queda destruido). Por restas: solo para puestos (como mucho 4095).
div20:  ldx     #0
@m:     lda     w16+1
        bne     @r
        lda     w16
        cmp     #20
        bcc     @fin
@r:     lda     w16
        sec
        sbc     #20
        sta     w16
        bcs     :+
        dec     w16+1
:       inx
        bne     @m
@fin:   txa
        ldx     w16
        rts

; Lanza la entrada de la fila del cursor. Si no se puede, muestra por qué y vuelve al menú.
lanzar_sel:
        lda     #0
lanzar_vista:                           ; A = PPUMASK durante la carga (lanzar.s: l_vista)
        sta     l_vista
        sta     PPUMASK
        lda     #0
        sta     mando_on
        sta     PPUCTRL
        jsr     buscar_sel
        bcs     @error_sd
        lda     sel_k
        sta     ultimo_juego
        lda     sel_k+1
        sta     ultimo_juego+1
        jsr     guardar_ultimo
        jsr     lanzar                  ; solo vuelve si falla
        lda     l_error
        pha
        lda     fat_error               ; (el código de «SD read error: xx»: escanear lo borra)
        pha
        jsr     escanear                ; la partida pudo pisar las claves del orden (PRG-RAM): se rehacen
        jsr     subir_fuente            ; y la CHR del juego, la fuente (el multijuego falla tras copiarla): sin esto, el
        jsr     fuente_alta             ; mensaje sale con los gráficos de la ROM (pantalla apagada desde `falla`)
        pla
        sta     fat_error
        pla
        bne     mensaje
@error_sd:
        lda     #L_SD
; Muestra el mensaje A (L_* o M_*) en la fila de información y vuelve al bucle. No apaga la pantalla: compone el texto
; en filas_txt y lo sube por la cola (subir_filas), en el VBlank. (Con la pantalla ya apagada —el lanzador falló o es
; el arranque— reencender la enciende y la cola sube el texto.)
mensaje:
        sta     msg_num
        pha
        lda     #0
        sta     ayuda_msg               ; (se decide al final: errores con ayuda, avisos con plazo)
        sta     aviso_cnt
        lda     pagina                  ; que la información del juego no tape el mensaje hasta que se mueva el cursor
        sta     info_pag
        lda     fila_c
        sta     info_fila
        lda     #0
        sta     info_cnt
        sta     info_borrar
        sta     info_ocul               ; (el mensaje se queda: no es información que se borre a los 3 s)
        lda     #REG_CHR                ; la fuente: el lanzador puede haber movido el banco de la CHR
        sta     REG_SEL
        lda     #0
        sta     REG_DAT
        ldx     #FILA_INFO
        jsr     fila_dst
        jsr     fila_blanca
        pla
        pha
        asl                             ; el texto del mensaje n está en la tabla en 2 * n
        tax
        jsr     txt_src
        ldy     #0
        jsr     copia_src
        pla
        cmp     #L_SINMAPPER
        bne     @m5
        lda     l_mapper                ; en decimal, con los bits 11-8 de NES 2.0
        sta     w16
        lda     l_n20
        and     #$0F
        sta     w16+1
        jsr     dec16
        jmp     @sube
@m5:    cmp     #L_SINRBF
        bne     @m7
        ldx     #0
@n:     lda     nombre_rbf,x
        sta     (dst),y
        iny
        inx
        cpx     #3
        bne     @n
        jmp     @sube
@m7:    cmp     #L_SD
        bne     @m12
        lda     fat_error
        jsr     hex_dst
        jmp     @sube
@m12:   cmp     #L_ESCRIBIR
        beq     @err
        cmp     #L_PENDIENTE
        beq     @err
        cmp     #M_NOGUARDADA
        bne     @sube
@err:   lda     pt_err
        jsr     hex_dst
@sube:  jsr     subir_info
        ldx     msg_num
        cpx     #M_GUARDADA             ; avisos: sin ayuda, se borran solos
        beq     @aviso
        cpx     #M_DISCO
        beq     @aviso
        stx     ayuda_msg               ; error: su ayuda en la fila 27 hasta que se mueva el cursor
        jmp     @ayuda
@aviso: lda     #AVISO_FOT
        sta     aviso_cnt
@ayuda: jsr     compon_ayuda            ; (la fila 27 es la ayuda del error o, si no, la de siempre)
        lda     #FILA_AYU
        jsr     marca_fila
reencender:
        ldx     #$FF
        txs
        stx     antes
        jmp     encender

; A en hexadecimal en (dst) desde la columna Y (Y avanza 2; sin comprobar el ancho: los mensajes son más cortos).
hex_dst:
        pha
        lsr
        lsr
        lsr
        lsr
        tax
        lda     cifras,x
        sta     (dst),y
        iny
        pla
        and     #$0F
        tax
        lda     cifras,x
        sta     (dst),y
        iny
        rts

; Vacía la fila de información (que desaparezca un mensaje o la información del juego de antes).
borrar_msj:
        jsr     quitar_ayuda
        ldx     #FILA_INFO
        jsr     fila_dst
        jsr     fila_blanca
        jmp     subir_info

; La ayuda de un error (fila 27) vuelve a la de siempre (o al «Mando:» del diagnóstico) y el aviso deja de contar.
quitar_ayuda:
        lda     #0
        sta     aviso_cnt
        lda     ayuda_msg
        beq     @fin
        lda     #0
        sta     ayuda_msg
        jsr     compon_ayuda
        lda     #FILA_AYU
        jmp     marca_fila
@fin:   rts

; Compone en filas_txt (fila FILA_AYU, la 27 de la pantalla) la ayuda del error `ayuda_msg`; sin error, la ayuda fija
; o el rótulo «Mando:» (diagnóstico a la vista; los botones los escribe valores_vivos).
compon_ayuda:
        ldx     #FILA_AYU
        jsr     fila_dst
        jsr     fila_blanca
        lda     ayuda_msg
        beq     @fija
        asl                             ; la ayuda del mensaje n: T_A0 + 2 * n
        clc
        adc     #T_A0
        tax
        jmp     @copia
@fija:  ldx     #T_AYUDA
        lda     opc_bits
        and     #1
        beq     @copia
        ldx     #T_MANDO
@copia: jsr     txt_src
        ldy     #0
        jmp     copia_src

; ------------------------------------------------------------------------------------------------ carpetas
; Abre la carpeta actual de la ruta.
abrir_actual:
        ldx     ruta_n
        bne     @sub
        jmp     dir_abrir_raiz
@sub:   dex
        txa
        asl
        asl
        tax
        ldy     #0
@c:     lda     ruta_clus,x
        sta     clus,y
        inx
        iny
        cpy     #4
        bne     @c
        jmp     dir_abrir_c

; Siguiente entrada que se lista (salta «.», «..», lo oculto, lo que empieza por punto y, si se pide en las opciones, EDFC en la raíz: issue 39). Acarreo = 1 al final.
ent_sig:
@otra:  jsr     dir_siguiente
        bcs     @fin
        ldy     #11
        lda     (dir_ent),y
        and     #$02
        bne     @otra
        ldy     #0
        lda     (dir_ent),y
        cmp     #'.'
        beq     @otra
        lda     lfn_val
        beq     @ok
        lda     lfn_buf
        cmp     #'.'
        beq     @otra
@ok:    lda     opc_rst                 ; (bit 1: «Ocultar carpeta EDFC»)
        and     #2
        beq     @si
        lda     ruta_n
        bne     @si
        ldy     #10
@edfc:  lda     (dir_ent),y
        cmp     n_edfc,y
        bne     @si
        dey
        bpl     @edfc
        bmi     @otra
@si:    clc
@fin:   rts

; Recorre la carpeta actual: cuenta las entradas y guarda dónde empieza cada bloque de 16. Acarreo = 1 si falla.
escanear:
        jsr     orden_ini
        lda     #0
        sta     fat_error
        sta     entradas
        sta     entradas+1
        jsr     abrir_actual
@sig:   lda     entradas
        and     #BLOQ - 1
        bne     @leer
        lda     entradas+1              ; bloque = entradas / 16
        asl
        asl
        asl
        asl
        sta     tmp
        lda     entradas
        lsr
        lsr
        lsr
        lsr
        ora     tmp
        cmp     #MAX_PAG
        bcs     @fin
        jsr     pos_pagina
        jsr     dir_guardar
@leer:  jsr     ent_sig
        bcs     @fin
        jsr     clave_ent
        inc     entradas
        bne     @sig
        inc     entradas+1
        jmp     @sig
@fin:   lda     entradas
        sta     ord_n
        lda     entradas+1
        sta     ord_n+1
        jsr     orden_fin
        clc                             ; páginas = (entradas + FILAS - 1) / FILAS
        lda     entradas
        adc     #FILAS - 1
        sta     w16
        lda     entradas+1
        adc     #0
        sta     w16+1
        jsr     div20
        sta     paginas
        lda     fat_error
        cmp     #1                      ; acarreo = 1 si hubo error
        rts

; Clave del orden de la entrada dir_ent, que es la número `entradas` de la carpeta, y su nombre visible en la caché
; (bancos 9-11: la página ordenada se rinde sin leer la tarjeta). El nombre entero, con la extensión; la clave,
; sin «.nes» / «.fds» (lo que se ve en la lista lo lleva).
clave_ent:
        lda     entradas
        sta     ord_k
        lda     entradas+1
        sta     ord_k+1
        jsr     nombre_src
        lda     src
        sta     ord_src
        lda     src+1
        sta     ord_src+1
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        beq     @arch
        lda     #$10
        jsr     orden_nombre            ; carpeta: el nombre entero (la «/» la pone la fila al rendirlo)
        lda     #0
        jmp     orden_clave
@arch:  lda     #0
        jsr     orden_nombre            ; archivo: el nombre entero, con la extensión
        jsr     quitar_nes              ; la clave compara el nombre sin «.nes» / «.fds»
        lda     #1
        jmp     orden_clave

; dir_pos = pag_pos + 12 * A (A = bloque)
pos_pagina:
        ldx     #0
        stx     tmp2
        asl
        rol     tmp2
        asl
        rol     tmp2                    ; tmp2:A = 4 * página
        sta     dir_pos
        ldx     tmp2
        stx     dir_pos+1
        asl
        rol     tmp2                    ; tmp2:A = 8 * página
        clc
        adc     dir_pos
        sta     dir_pos
        lda     tmp2
        adc     dir_pos+1
        sta     dir_pos+1
        clc
        lda     dir_pos
        adc     #<pag_pos
        sta     dir_pos
        lda     dir_pos+1
        adc     #>pag_pos
        sta     dir_pos+1
        rts

; Prepara el texto de la página `pagina` (filas_txt: cabecera y las 20 filas) y lo marca para subirlo. Deja el cursor dentro de la página.
leer_pagina:
        lda     #0
        sta     esc_act
        lda     pagina
        cmp     paginas
        bcc     @pag
        lda     #0
        sta     pagina
@pag:   lda     #0
        sta     filas_pag
        lda     ord_ok
        beq     @fat
        ldx     #0                      ; en orden: cada fila es la entrada k = ord_idx[puesto]
@ro:    stx     cuenta
        txa
        jsr     puesto
        cpx     entradas+1              ; puesto >= entradas: filas vacías
        bcc     @dentro
        bne     @vac
        cmp     entradas
        bcs     @vac
@dentro:
        jsr     orden_k
        jsr     orden_nom_traer         ; la caché de nombres: la fila se rinde sin leer la tarjeta
        bcs     @sd
        jsr     @poner_nom
        jmp     @ro_sig
@sd:    lda     ord_k                   ; k >= NOM_MAX: se lee de la tarjeta, como antes
        ldx     ord_k+1
        jsr     traer_k
        bcs     @vac
        jsr     @poner
@ro_sig:
        ldx     cuenta
        inx
        cpx     #FILAS
        bne     @ro
        beq     @vacia
@vac:   jmp     @vacias
@fat:   lda     #0                      ; sin orden: la primera fila es la entrada puesto(0) (traer_k) y las demás, las siguientes
        jsr     puesto
        jsr     traer_k
        ldx     #0
        stx     cuenta                  ; (no cambia el acarreo)
        bcs     @vacias
@r:     stx     cuenta
        jsr     @poner
        ldx     cuenta
        inx
        cpx     #FILAS
        beq     @vacia
        stx     cuenta
        jsr     ent_sig
        ldx     cuenta                  ; (no cambia el acarreo)
        bcc     @r
        bcs     @vacias
; Texto y tipo de la fila `cuenta` con la entrada dir_ent.
@poner:
        jsr     nombre_src              ; (corto puede usar tmp2: antes de leer el tipo)
        ldx     cuenta
        inx
        jsr     fila_dst
        ldy     #11
        lda     (dir_ent),y
        and     #$10
        ldx     cuenta
        sta     filas_dir,x
        sta     tmp2
        jsr     nombre_en_fila
        inc     filas_pag
        rts

; Lo mismo con el nombre de la caché: orden_nom_traer dejó src = el nombre y tmp2 = el tipo.
@poner_nom:
        ldx     cuenta
        inx
        jsr     fila_dst
        ldx     cuenta
        lda     tmp2
        sta     filas_dir,x
        jsr     nombre_en_fila
        inc     filas_pag
        rts
@vacias:
        ldx     cuenta
@v:     stx     cuenta
        inx
        jsr     fila_dst
        jsr     fila_blanca
        ldx     cuenta
        inx
        cpx     #FILAS
        bne     @v
@vacia: lda     entradas
        ora     entradas+1
        bne     @cab
        ldx     #1
        jsr     fila_dst
        ldx     #T_VACIA
        jsr     txt_src
        ldy     #0
        jsr     copia_src
@cab:   jsr     cabecera
        lda     fila_c
        cmp     filas_pag
        bcc     @ok
        ldx     filas_pag
        beq     @cero
        dex
        stx     fila_c
        jmp     @ok
@cero:  lda     #0
        sta     fila_c
@ok:    lda     #FILAS + 1
        sta     filas_pend
        lda     #0
        sta     fila_sub
        lda     #1
        sta     repintar
        rts

; dst = texto de la fila X (0 = cabecera)
fila_dst:
        lda     txt_lo,x
        sta     dst
        lda     txt_hi,x
        sta     dst+1
        rts

fila_blanca:
        ldy     #ANCHO - 1
        lda     #' '
@b:     sta     (dst),y
        dey
        bpl     @b
        rts

; Cabecera: nombre de la carpeta (o «Raíz») y, a la derecha, página/páginas.
cabecera:
        ldx     #0
        jsr     fila_dst
        jsr     fila_blanca
        ldx     ruta_n
        bne     @sub
        ldx     #T_RAIZ
        jsr     txt_src
        ldy     #0
        jsr     copia_src
        jmp     @pag
@sub:   lda     nom_desp-1,x
        tax
        ldy     #0
@n:     lda     ruta_nom,x
        beq     @pag
        sta     (dst),y
        inx
        iny
        cpy     #NOM
        bne     @n
@pag:   lda     paginas
        beq     @fin
        ldx     #0
        lda     pagina
        clc
        adc     #1
        jsr     dec_a
        lda     #'/'
        sta     num_buf,x
        inx
        lda     paginas
        jsr     dec_a
        stx     tmp
        lda     #ANCHO
        sec
        sbc     tmp
        tay
        ldx     #0
@cp:    lda     num_buf,x
        sta     (dst),y
        inx
        iny
        cpx     tmp
        bne     @cp
@fin:   rts

; A (0-255) en decimal, sin ceros delante, en num_buf a partir de X (X avanza).
dec_a:  sta     resto
        lda     #0
        sta     impreso
        ldy     #2
@d:     lda     #'0'
        sta     dig
@s:     lda     resto
        cmp     pot10,y
        bcc     @pon
        sbc     pot10,y
        sta     resto
        inc     dig
        jmp     @s
@pon:   lda     dig
        cmp     #'0'
        bne     @si
        lda     impreso
        bne     @si
        cpy     #0
        bne     @sig
@si:    lda     dig
        sta     num_buf,x
        inx
        lda     #1
        sta     impreso
@sig:   dey
        bpl     @d
        rts

; Escribe en (dst) el nombre de la entrada dir_ent (o el de la caché: src), ANCHO caracteres con relleno. El tipo
; ($10 = carpeta) llega en tmp2: lo pone el llamador (de dir_ent o del record de la caché).
nombre_en_fila:
        ldy     #0
@c:     lda     (src),y
        beq     @fin_nom
        sta     (dst),y
        iny
        cpy     #ANCHO
        bne     @c
        lda     (src),y                 ; no cabe: «…» al final
        beq     @fin_nom
        lda     #C_PUNTOS
        ldy     #ANCHO - 1
        sta     (dst),y
        ldy     #ANCHO
@fin_nom:
        sty     tmp
        lda     tmp2                    ; carpeta: «/» al final (en la última columna si no cabe)
        lsr
        lsr
        lsr
        lsr
        beq     @rell
        ldy     tmp                     ; carpeta: «/» al final (en la última columna si no cabe)
        cpy     #ANCHO
        bcc     @barra
        ldy     #ANCHO - 1
@barra: lda     #'/'
        sta     (dst),y
        iny
        jmp     @rell2
@rell:  ldy     tmp
@rell2: cpy     #ANCHO
        bcs     @fin
        lda     #' '
@r:     sta     (dst),y
        iny
        cpy     #ANCHO
        bne     @r
@fin:   rts

; src = el nombre que se ve de la entrada dir_ent: el largo o el 8.3, entero (con su extensión).
nombre_src:
        lda     lfn_val
        beq     @corto
        lda     #<lfn_buf
        sta     src
        lda     #>lfn_buf
        sta     src+1
        rts
@corto: jmp     corto

; Nombre 8.3 de dir_ent como texto en corto_buf (src apunta a él). Bits 3 y 4 del byte 12: base y extensión en
; minúsculas (así guarda Windows nombres como «zelda.nes» sin entrada larga).
corto:  ldy     #12
        lda     (dir_ent),y
        sta     tmp2
        lda     #$08
        sta     msk
        ldx     #0
        ldy     #0
@b:     lda     (dir_ent),y
        cmp     #' '
        beq     @e0
        jsr     car83
        sta     corto_buf,x
        inx
        iny
        cpy     #8
        bne     @b
@e0:    ldy     #8
        lda     (dir_ent),y
        cmp     #' '
        beq     @fin
        lda     #'.'
        sta     corto_buf,x
        inx
        lda     #$10
        sta     msk
@e:     lda     (dir_ent),y
        cmp     #' '
        beq     @fin
        jsr     car83
        sta     corto_buf,x
        inx
        iny
        cpy     #11
        bne     @e
@fin:   lda     #0
        sta     corto_buf,x
        lda     #<corto_buf
        sta     src
        lda     #>corto_buf
        sta     src+1
        rts

car83:  cmp     #$20
        bcc     @raro
        cmp     #$7F
        bcs     @raro
        cmp     #'A'
        bcc     @ya
        cmp     #'Z' + 1
        bcs     @ya
        pha
        lda     tmp2
        and     msk
        beq     @may
        pla
        ora     #$20
        rts
@may:   pla
        rts
@raro:  lda     #'?'
@ya:    rts

; Quita «.nes» o «.fds» (en mayúsculas o minúsculas) del final del nombre de (src) (solo para la clave del orden: la lista
; enseña el nombre entero).
quitar_nes:
        ldy     #0
@l:     lda     (src),y
        beq     @hay
        iny
        cpy     #LFN_MAX
        bne     @l
        rts
@hay:   cpy     #5
        bcc     @no
        dey
        lda     (src),y
        ora     #$20
        cmp     #'s'
        bne     @no
        dey
        lda     (src),y
        ora     #$20
        sta     tmp2
        dey
        lda     (src),y
        ora     #$20
        cmp     #'n'
        bne     @f
        lda     tmp2
        cmp     #'e'
        bne     @no
        beq     @p
@f:     cmp     #'f'
        bne     @no
        lda     tmp2
        cmp     #'d'
        bne     @no
@p:     dey
        lda     (src),y
        cmp     #'.'
        bne     @no
        lda     #0
        sta     (src),y
@no:    rts

; ------------------------------------------------------------------------------------------------ información
; Con el cursor quieto 12 fotogramas (y la página ya subida), la fila 26 dice el mapper, los tamaños y si tiene pila.
info_tick:
        lda     sd_bien
        beq     @fin
        lda     aviso_cnt               ; un aviso se borra solo: como si el cursor se hubiera movido (sin moverse)
        beq     @sin_aviso
        dec     aviso_cnt
        bne     @sin_aviso
        lda     #12
        sta     info_cnt
        lda     #1
        sta     info_borrar
@sin_aviso:
        lda     pagina
        cmp     info_pag
        bne     @mov
        lda     fila_c
        cmp     info_fila
        bne     @mov
        lda     filas_pend
        bne     @fin
        lda     info_borrar             ; primero, vaciar la fila (que no se vea la información de otro juego)
        beq     @cuenta
        lda     #0
        sta     info_borrar
        sta     info_ocul
@vac:   ldx     #FILA_INFO
        jsr     fila_dst
        jsr     fila_blanca
        jmp     subir_info
@cuenta:
        lda     info_ocul               ; la información lleva 3 s (180 fotogramas) a la vista: se borra
        beq     @cnt2
        dec     info_ocul
        beq     @vac
        rts
@cnt2:  lda     info_cnt
        beq     @fin
        dec     info_cnt
        bne     @fin
        jmp     mostrar_info
@mov:   lda     #0
        sta     esc_act                 ; (y el nombre deja de desplazarse; info_ocul se pone a 0 al vaciar la fila: info_borrar)
        jsr     quitar_ayuda            ; el error (y su ayuda) se van al mover el cursor
        lda     pagina
        sta     info_pag
        lda     fila_c
        sta     info_fila
        lda     #12
        sta     info_cnt
        lda     #1
        sta     info_borrar
@fin:   rts

; Prepara la fila de información (filas_txt 21) de la entrada del cursor y la marca para subirla.
FILA_INFO = FILAS + 1
mostrar_info:
        ldx     #FILA_INFO
        jsr     fila_dst
        jsr     fila_blanca
        lda     filas_pag
        beq     @nada
        jsr     buscar_sel              ; (la entrada también da el nombre entero para esc_preparar)
        bcs     @nada
        jsr     esc_preparar
        ldx     fila_c
        lda     filas_dir,x
        bne     @nada                   ; carpeta: nada más
        jsr     info_de_ent
@nada:  lda     #180
        sta     info_ocul
        jmp     subir_info

; Escribe en (dst), desde la columna 0, la información del archivo de la entrada dir_ent (la fila ya en blanco).
info_de_ent:
        jsr     arch_abrir
        jsr     arch_leer
        bcc     :+
        rts
:       jsr     leer_cabecera
        bcc     @rom
        cmp     #L_NOINES
        bne     @msj
        jsr     nsf_es                  ; ¿un NSF? (nsf.s)
        bcs     @no_nsf
        jmp     info_nsf
@no_nsf:
        jsr     fds_reconocer           ; ¿un disco FDS?
        bcs     @noines
        tax
        bne     @msj
        jmp     info_fds
@noines: lda    #L_NOINES
@msj:   asl                             ; no se puede lanzar: el mismo texto que al intentarlo
        tax
        jsr     txt_src
        ldy     #0
        jmp     copia_src
@rom:   ldy     #0                      ; «Mapper N  PRGK+CHRK  pila»
        lda     #<t_mapper
        sta     src
        lda     #>t_mapper
        sta     src+1
        jsr     copia_src
        lda     l_mapper
        sta     w16
        lda     l_n20
        and     #$0F
        sta     w16+1
        jsr     dec16
        lda     #' '
        sta     (dst),y
        iny
        sta     (dst),y
        iny
        lda     l_prg16                 ; x 16 KiB
        sta     w16
        lda     #0
        sta     w16+1
        ldx     #4
@p:     asl     w16
        rol     w16+1
        dex
        bne     @p
        jsr     dec16
        lda     #'K'
        sta     (dst),y
        iny
        lda     #'+'
        sta     (dst),y
        iny
        lda     l_chr8
        bne     @chr
        lda     #<t_ram
        sta     src
        lda     #>t_ram
        sta     src+1
        jsr     copia_src
        jmp     @pila
@chr:   sta     w16                     ; x 8 KiB
        lda     #0
        sta     w16+1
        ldx     #3
@c:     asl     w16
        rol     w16+1
        dex
        bne     @c
        jsr     dec16
        lda     #'K'
        sta     (dst),y
        iny
@pila:  lda     l_cfg
        and     #$02
        beq     @fin
        lda     #' '
        sta     (dst),y
        iny
        sta     (dst),y
        iny
        ldx     #T_PILA
        jsr     txt_src
        jmp     copia_src
@fin:   rts

; Un NSF: su título (el de la cabecera; las demás comprobaciones, al lanzarlo).
; Un NSFe lo lleva en un bloque que puede estar en cualquier sitio: «NSFE».
info_nsf:
        ldy     #0
        lda     #<(sector + $0E)
        ldx     sector+3
        cpx     #'E'
        bne     :+
        sty     sector+4                ; (detrás de las cuatro letras)
        lda     #<sector
:       sta     src
        lda     #>sector
        sta     src+1
        jmp     copia_src

; «Disco FDS  2 caras  SMB r0» (el código y la revisión del bloque 1, si el código son letras o cifras).
info_fds:
        ldy     #0
        ldx     #T_FDS
        jsr     txt_src
        jsr     copia_src
        lda     #' '
        sta     (dst),y
        iny
        sta     (dst),y
        iny
        lda     fds_caras
        ora     #'0'
        sta     (dst),y
        iny
        lda     #' '
        sta     (dst),y
        iny
        ldx     #T_CARAS
        lda     fds_caras
        cmp     #1
        bne     :+
        ldx     #T_CARA
:       jsr     txt_src
        jsr     copia_src
        ldx     #2                      ; ¿código legible?
@l:     lda     fds_cod,x
        cmp     #'0'
        bcc     @fin
        cmp     #'Z' + 1
        bcs     @fin
        dex
        bpl     @l
        lda     #' '
        sta     (dst),y
        iny
        sta     (dst),y
        iny
        ldx     #0
@c:     lda     fds_cod,x
        sta     (dst),y
        iny
        inx
        cpx     #3
        bne     @c
        lda     #' '
        sta     (dst),y
        iny
        lda     #'r'
        sta     (dst),y
        iny
        lda     fds_rev
        sta     w16
        lda     #0
        sta     w16+1
        jsr     dec16
@fin:   rts

; Marca la fila de información (filas_txt 21) para subirla.
subir_info:
        lda     #FILA_INFO
; Marca la fila A de filas_txt (21: información, 22: ayuda) para subirla. Si ya hay filas pendientes (una página que
; se está subiendo), la cola se amplía hasta incluirla: así no se pierde ninguna.
marca_fila:
        ldx     filas_pend
        bne     @une
        sta     fila_sub
        lda     #1
        sta     filas_pend
        rts
@une:   sta     tmp
        lda     fila_sub                ; fin de la cola (exclusivo)
        clc
        adc     filas_pend
        sta     tmp2
        ldx     tmp
        inx
        cpx     tmp2
        bcc     :+
        stx     tmp2                    ; la fila nueva queda más allá del fin
:       lda     tmp
        cmp     fila_sub
        bcs     :+
        sta     fila_sub                ; o antes del principio
:       lda     tmp2
        sec
        sbc     fila_sub
        sta     filas_pend
        rts

; Copia la cadena (src) a (dst) desde la columna Y (Y avanza; como mucho hasta ANCHO).
copia_src:
        sty     tmp
        ldy     #0
@c:     lda     (src),y
        beq     @fin
        sty     tmp2
        ldy     tmp
        cpy     #ANCHO
        bcs     @fin
        sta     (dst),y
        inc     tmp
        ldy     tmp2
        iny
        bne     @c
@fin:   ldy     tmp
        rts

; w16 (0-999) en decimal, sin ceros delante, en (dst) desde la columna Y (Y avanza).
dec16:  lda     #0
        sta     impreso
        ldx     #3
@d:     lda     #'0'
        sta     dig
@s:     lda     w16                     ; ¿w16 >= 10^x?
        cmp     pot10,x
        lda     w16+1
        sbc     pot10_hi,x
        bcc     @pon
        lda     w16
        sbc     pot10,x                 ; acarreo = 1
        sta     w16
        lda     w16+1
        sbc     pot10_hi,x
        sta     w16+1
        inc     dig
        jmp     @s
@pon:   lda     dig
        cmp     #'0'
        bne     @si
        lda     impreso
        bne     @si
        cpx     #0
        bne     @sig
@si:    lda     dig
        sta     (dst),y
        iny
        lda     #1
        sta     impreso
@sig:   dex
        bpl     @d
        rts

; ------------------------------------------------------------------------------------------------ saltos por letra
; Select + derecha: al primer puesto con otra letra (o al principio, desde la última). Solo con la carpeta ordenada.
letra_sig:
        lda     ord_ok
        beq     @fin
        lda     filas_pag
        beq     @fin
        lda     fila_c
        jsr     puesto
        sta     w16
        stx     w16+1
        jsr     orden_letra
        sta     tmp2                    ; letra actual
@b:     inc     w16
        bne     :+
        inc     w16+1
:       lda     w16                     ; ¿al final? al principio
        cmp     entradas
        lda     w16+1
        sbc     entradas+1
        bcs     @cero
        lda     w16
        ldx     w16+1
        jsr     orden_letra
        cmp     tmp2
        beq     @b
        jmp     ir_puesto
@cero:  lda     #0
        sta     w16
        sta     w16+1
        jmp     ir_puesto
@fin:   rts

; Select + izquierda: al principio de la letra actual o, si ya se está en él, al de la anterior.
letra_ant:
        lda     ord_ok
        beq     @fin
        lda     filas_pag
        beq     @fin
        lda     fila_c
        jsr     puesto
        sta     w16
        stx     w16+1
        jsr     inicio_letra
        lda     w16                     ; ¿se ha movido?
        cmp     ini_p                   ; (ini_p guarda el puesto de partida)
        bne     @ir
        lda     w16+1
        cmp     ini_p+1
        bne     @ir
        lda     w16                     ; ya al principio: la letra anterior (o la última, desde el 0)
        ora     w16+1
        bne     @atras
        lda     entradas
        sta     w16
        lda     entradas+1
        sta     w16+1
@atras: lda     w16
        bne     :+
        dec     w16+1
:       dec     w16
        jsr     inicio_letra
@ir:    jmp     ir_puesto
@fin:   rts

; w16 = primer puesto de la racha de letras de w16 (hacia atrás). Deja en ini_p el puesto de partida.
inicio_letra:
        lda     w16
        sta     ini_p
        lda     w16+1
        sta     ini_p+1
        lda     w16
        ldx     w16+1
        jsr     orden_letra
        sta     tmp2
@b:     lda     w16
        ora     w16+1
        beq     @fin
        lda     w16                     ; ¿la de antes tiene la misma letra?
        sec
        sbc     #1
        pha
        lda     w16+1
        sbc     #0
        tax
        pla
        pha
        stx     tmp
        jsr     orden_letra
        cmp     tmp2
        bne     @fin2
        pla
        sta     w16
        lda     tmp
        sta     w16+1
        jmp     @b
@fin2:  pla
@fin:   rts

; Lleva el cursor al puesto w16 (página y fila) y pide la página.
ir_puesto:
        jsr     div20
        sta     pagina
        stx     fila_c
        jmp     leer_pagina

; ------------------------------------------------------------------------------------------------ último juego
; guardar_ultimo y cargar_ultimo están en el overlay 2 (eeprom.s; desde el 2026-12-12, para hacer sitio en la ROM del OS).

; ------------------------------------------------------------------------------------------------ opciones
; Select+Start: la pantalla de opciones (opciones.s, el overlay 1) corre en el banco 8: ovl_cargar lo lee de la tarjeta y deja
; el banco 8 en la ventana. Si no se puede (OS.BIN no encontrado o de otra compilación...), el mensaje L_SD con su código.
OPC = $6120                     ; banco 8: "N8OP", +4 paso del FDS (0-8), +5 suma, +6 opciones, +7 suma + $A5, +8..+13 pasos de FDS, VRC6, VRC7, 5B, N163 y MMC5, +14 $5A + su suma, +15 RESET reinicia el juego (bit 0) y ocultar EDFC (bit 1), +16 suma + $A5, +23 idioma, +24 su suma con +7
opciones:
        lda     #0
        sta     esc_act
        lda     #OVL_OPC
        jsr     ovl_cargar
        bcc     :+
        jmp     mensaje                 ; A = L_SD (fat_error = OVL_E_*)
:       jmp     OVL_TAB

; Al arrancar: los pasos guardados en el banco 8 si la firma y la suma valen; si no, el calibrado (4). Los seis pasos
; (+8..+13, con +14 = $5A + su suma) valen si cuadra su suma; si no, pero +4 y +5 sí (un N8OP de la v1.0.0, con un solo
; paso para todos), los seis chips toman el de +4. Las opciones (+6, con +7 = +6 + $A5) solo valen si cuadra su suma: un
; N8OP viejo, de antes de las opciones, sigue valiendo para el volumen y deja el diagnóstico apagado.
opc_cargar:
        lda     #4
        ldx     #5
@d:     sta     vol_reg,x
        dex
        bpl     @d
        lda     #0
        sta     opc_bits
        sta     opc_rst
        sta     opc_idi
        jsr     banco_marca
        ldx     #3
@f:     lda     OPC,x
        cmp     firma_opc,x
        beq     :+
        rts
:
        dex
        bpl     @f
        lda     OPC+4                   ; el paso del FDS (de la v1.0.0, el de todos los chips)
        cmp     #9
        bcs     @no
        tax
        adc     #$5A                    ; (acarreo = 0)
        cmp     OPC+5
        bne     @no
        txa
        ldx     #5
@m:     sta     vol_reg,x
        dex
        bpl     @m
        ldy     #$5A                    ; los seis pasos (+8..+13, cada uno 0-8) y su suma (+14 = $5A + los seis)
        ldx     #5
@s:     lda     OPC+8,x
        cmp     #9
        bcs     @op
        sta     tmp
        tya
        adc     tmp                     ; (acarreo = 0)
        tay
        dex
        bpl     @s
        cpy     OPC+14
        bne     @op
        ldx     #5
@v:     lda     OPC+8,x
        sta     vol_reg,x
        dex
        bpl     @v
@op:    lda     OPC+15                  ; RESET reinicia el juego (bit 0) y ocultar EDFC (bit 1), con su suma (un N8OP de antes: 0)
        cmp     #4
        bcs     @o6
        tax
        adc     #$A5                    ; (acarreo = 0)
        cmp     OPC+16
        bne     @o6
        stx     opc_rst
@o6:    lda     OPC+6
        clc
        adc     #$A5
        cmp     OPC+7
        bne     @no
        lda     OPC+6
        sta     opc_bits
        lsr                             ; el idioma: en los bits 4-5 (los tres primeros: lo que escribía un OS de antes)
        lsr
        lsr
        lsr
        and     #3
        cmp     #3
        beq     :+
        sta     opc_idi
:       lda     OPC+23                  ; o en +23, si cuadra con +7 (un OS de antes que cambie las opciones lo invalida)
        cmp     #IDIOMAS
        bcs     @no
        tax
        adc     OPC+7                   ; (acarreo = 0)
        cmp     OPC+24
        bne     @no
        stx     opc_idi
@no:    rts

; NMI: lee el mando una vez por fotograma, como el v13 (puerto 1 y el de expansión de la Famicom: bits 0 y 1 de
; $4016 y $4017). El kit Lava ve las mismas lecturas para su reset (Select ~2 s y luego Select+A).
; No toca $4400/$4401: puede caer en mitad de una lectura de la SD.
; Mientras el OS arranca (mando_on = 0), los primeros ARR_SILENCIO fotogramas no lee el mando: así cada reset deja un
; silencio sin LATCH que el Nano del banco cuenta como un reset (con la lectura activa desde el principio el silencio
; era de 54 ms, menos que su umbral de 60 ms; medido en la NES). Después sí lo lee, aunque siga arrancando: el kit Lava
; solo ve el mando cuando el programa lo lee, y si el arranque pasa segundos sin leerlo (al volver de un disco FDS,
; fds_pendiente compara el disco entero con la SD) sigue viendo Select+A pulsados y resetea una y otra vez, cortando
; cada vez la lectura de la SD, hasta que la tarjeta deja de contestar (2026-11-24, en la Famicom: «SD: error 01»).
ARR_SILENCIO = 6                ; ~100 ms desde que se activa la NMI
nmi:    pha
        txa
        pha
        lda     mando_on
        bne     @leer
        lda     nmis+1
        bne     @leer
        lda     nmis
        cmp     #ARR_SILENCIO
        bcc     @sin_mando
@leer:  lda     #1
        sta     MANDO1
        lda     #0
        sta     MANDO1
        ldx     #8
@b:     lda     MANDO2
        ora     MANDO1
        and     #%00000011
        cmp     #1                      ; acarreo = algún bit a 1
        rol     botones
        dex
        bne     @b
        lda     pad_ant                 ; una dirección solo se suelta si falta en dos lecturas seguidas: una lectura suelta sin
        and     #%00001111              ; ella (contacto sucio, mando de famiclón) no es soltar y volver a pulsar (issue #3)
        ldx     botones
        stx     pad_ant
        ora     botones
        sta     botones
        and     dir_min                 ; (repetir: ¿se soltó alguna dirección desde que miró?)
        sta     dir_min
@sin_mando:
        inc     nmis
        bne     @fin
        inc     nmis+1
@fin:   pla
        tax
        pla
        rti

; ------------------------------------------------------------------------------------------------ diagnóstico
; Pinta, con la pantalla apagada (al arrancar y al volver de las opciones), lo que depende de las opciones y de la
; tarjeta: la fila 3 (arranque y contadores), la 5 (la SD) y la 27 (el mando en vivo o la ayuda). Sin diagnóstico solo
; queda la ayuda, y la fila de la SD si la tarjeta o la FAT fallaron (si no, no se sabría por qué la lista está vacía).
pintar_fijos:
        en      FILA_ARR
        jsr     limpia_fila
        en      FILA_SD
        jsr     limpia_fila
        en      FILA_AYUDA
        jsr     limpia_fila
        lda     opc_bits
        and     #1
        bne     @diag
        lda     sd_bien
        bne     @ayuda
        jsr     fila_sd
@ayuda: en      FILA_AYUDA
        ldx     #T_AYUDA
        jsr     txt_ptr
        jmp     cadena
@diag:  jsr     fila_arr
        en      FILA_MANDO              ; el rótulo del mando; los botones los escribe valores_vivos desde la columna siguiente
        ldx     #T_MANDO
        jsr     txt_ptr
        jsr     cadena
        tya
        sec                             ; (Y = letras del rótulo: la columna de los botones es la que sigue a un espacio)
        adc     #<FILA_MANDO
        sta     mando_lo
        jmp     fila_sd

; ANCHO espacios desde la dirección de la PPU en A:X (ya puesta con `en`).
limpia_fila:
        ldx     #ANCHO
@b:     jsr     espacio
        dex
        bne     @b
        rts

; «SD: SDHC FAT32 cluster 40» o «SD: error 01 R1=82» (cluster y error en el idioma de la ranura).
fila_sd:
        en      FILA_SD
        escribe t_sd
        lda     sd_bien
        beq     @error
        lda     sd_sdhc
        beq     @sdsc
        escribe t_sdhc
        jmp     @fat
@sdsc:  escribe t_sdsc
@fat:   lda     fat_tipo
        cmp     #32
        beq     @f32
        escribe t_fat16
        jmp     @spc
@f32:   escribe t_fat32
@spc:   ldx     #T_CLUSTER
        jsr     txt_ptr
        jsr     cadena
        jsr     espacio
        lda     fat_spc
        jmp     hex
@error: ldx     #T_ERROR
        jsr     txt_ptr
        jsr     cadena
        jsr     espacio
        lda     diag_err
        jsr     hex
        escribe t_r1
        lda     sd_r1
        jmp     hex

; ------------------------------------------------------------------------------------------------ rutinas
sin_scroll:
        lda     #0
        sta     PPUSCROLL
        sta     PPUSCROLL
        lda     #$80
        sta     PPUCTRL                 ; NMI activa, nametable 0, patrones del fondo en $0000
        rts

; ppu_dir: A = byte alto, X = byte bajo
ppu_dir:
        bit     PPUSTATUS
        sta     PPUADDR
        stx     PPUADDR
        rts

; Escribe A en hexadecimal en PPUDATA. Usa Y.
hex:
        pha
        lsr
        lsr
        lsr
        lsr
        tay
        lda     cifras,y
        sta     PPUDATA
        pla
        and     #$0F
        tay
        lda     cifras,y
        sta     PPUDATA
        rts

espacio:
        lda     #' '
        sta     PPUDATA
        rts

; Escribe en PPUDATA el texto de 0 terminado que apunta ptr.
cadena:
        ldy     #0
@c:     lda     (ptr),y
        beq     @fin
        sta     PPUDATA
        iny
        bne     @c
@fin:   rts

; La fuente (fuente.py): 224 glifos de $20-$FF, un plano, 8 bytes cada uno. La PPU lleva dos tablas de patrones iguales salvo
; el plano: la $0000 (el color 1 de la paleta: plano 0 = glifo) para todo el texto y la $1000 (el color 2, el rojo: plano 1 =
; glifo) que la FPGA sirve en la fila elegida (REG_ROJA). El tile t es el carácter t; los tiles $00-$1F quedan vacíos.
; Los glifos $20-$7F van en la ROM (`fuente`: siempre están, también para los errores de la tarjeta); los de $80-$FF, en
; la ranura 2 de overlays (OVL_FUENTE, eeprom.s) y los sube fuente_alta una vez montada la tarjeta; sin ellos esos tiles
; quedan vacíos. Pantalla apagada.
subir_fuente:
        lda     #0                      ; REG_CHR = 0 (tras copiar una CHR puede quedar en otro banco)
        jsr     reg_chr
        lda     #0                      ; (reg_chr deja Z = 0: sf_tabla lo mira)
        jsr     sf_tabla
        lda     #1
        jsr     sf_tabla
        lda     #1                      ; la tercera copia (color 3: los dos planos) en el banco siguiente: con REG_CHR = 1
        jsr     reg_chr                 ; la tabla $1000 es ese banco
        lda     #2
        jsr     sf_tabla
        lda     #0
reg_chr:
        ldx     #REG_CHR
        stx     REG_SEL
        sta     REG_DAT
        rts
sf_tabla:
        sta     tmp2                    ; 0 = tabla $0000 (plano 0), 1 = tabla $1000 (plano 1), 2 = $1000 (los dos planos)
        beq     :+
        lda     #$10
:       ldx     #0
        jsr     ppu_dir
        ldx     #32                     ; tiles $00-$1F: vacíos
        jsr     sf_vacios
        lda     #<fuente
        sta     ptr
        lda     #>fuente
        sta     ptr+1
        ldx     #96                     ; $20-$7F
        jsr     sf_tiles
        ldx     #128                    ; $80-$FF: vacíos hasta que llegue fuente_alta
sf_vacios:
        jsr     sf_ceros
        jsr     sf_ceros
        dex
        bne     sf_vacios
        rts
; X tiles con los glifos de (ptr) (avanza), en el plano de tmp2.
sf_tiles:
        lda     tmp2
        bne     @rojo
        jsr     sf_glifo
        jsr     sf_ceros
        jmp     @sig
@rojo:  lsr
        bcs     @r1
        jsr     sf_plano                ; color 3: el glifo en los dos planos
        jmp     @r2
@r1:    jsr     sf_ceros
@r2:    jsr     sf_glifo
@sig:   dex
        bne     sf_tiles
        rts
sf_plano:                               ; los 8 bytes del glifo de (ptr), sin avanzar
        ldy     #0
@g:     lda     (ptr),y
        sta     PPUDATA
        iny
        cpy     #8
        bne     @g
        rts
sf_glifo:
        jsr     sf_plano
        lda     ptr
        clc
        adc     #8
        sta     ptr
        bcc     :+
        inc     ptr+1
:       rts
sf_ceros:
        ldy     #8
        lda     #0
@c:     sta     PPUDATA
        dey
        bne     @c
        rts

; La paleta entera con el tema guardado (bits 2-3 de opc_bits): las 8 paletas (fondo y sprites) iguales.
paleta:
        lda     #$3F
        ldx     #$00
        jsr     ppu_dir
        lda     opc_bits
        and     #%1100                  ; 4 bytes por tema
        sta     tmp
        ldx     #8
@g:     ldy     tmp
        lda     temas,y
        sta     PPUDATA
        lda     temas+1,y
        sta     PPUDATA
        lda     temas+2,y
        sta     PPUDATA
        lda     temas+3,y               ; el color 3: la línea de información
        sta     PPUDATA
        dex
        bne     @g
        rts

borrar_pantalla:
        lda     #$20
        ldx     #$00
        jsr     ppu_dir
        lda     #' '
        ldx     #0
        ldy     #4                      ; 1024 bytes: 960 de tiles + 64 de atributos (ver abajo)
@b:     sta     PPUDATA
        inx
        bne     @b
        dey
        bne     @b
        lda     #$23                    ; atributos a 0 (paleta 0)
        ldx     #$C0
        jsr     ppu_dir
        lda     #0
        ldx     #64
@a:     sta     PPUDATA
        dex
        bne     @a
        rts

; Registros con formato: dirección alta, baja, texto, 0. Termina con un byte alto $FF.
textos_fijos:
        ldy     #0
@r:     lda     (ptr),y
        cmp     #$FF
        beq     @fin
        pha
        iny
        lda     (ptr),y
        tax
        pla
        jsr     ppu_dir
        iny
@c:     lda     (ptr),y
        beq     @fin_texto
        sta     PPUDATA
        iny
        bne     @c
@fin_texto:
        iny
        tya                             ; avanzar ptr para no depender de Y < 256
        clc
        adc     ptr
        sta     ptr
        bcc     @sin
        inc     ptr+1
@sin:   ldy     #0
        jmp     @r
@fin:   rts

; Fila 3: «Boot: power-on» y, en las columnas 25-30, los contadores (entradas, resets y vueltas) en hexadecimal.
fila_arr:
        en      FILA_ARR
        ldx     #T_ARR
        jsr     txt_ptr
        jsr     cadena
        jsr     espacio
        lda     tipo_arranque           ; frio, reset y vuelta van seguidos en la tabla
        asl
        clc
        adc     #T_FRIO
        tax
        jsr     txt_ptr
        jsr     cadena
        en      FILA_ARR + 24
        lda     arranques
        jsr     hex
        lda     resets
        jsr     hex
        lda     vueltas
        jmp     hex

valores_vivos:
        lda     #>FILA_MANDO
        ldx     mando_lo
        jsr     ppu_dir
        lda     botones
        sta     tmp
        ldx     #0
@m:     asl     tmp
        lda     #'-'
        bcc     @no
        lda     letras_mando,x
@no:    sta     PPUDATA
        lda     #' '
        sta     PPUDATA
        inx
        cpx     #8
        bne     @m
        rts

; ------------------------------------------------------------------------------------------------ datos
        .segment "RODATA"

; Pantalla (nametable 0), todo desde la columna 1 (30 columnas: 1-30):
;   2 título   3 arranque y contadores (diagnóstico)   4 cabecera: carpeta y página   5 SD (diagnóstico)
;   6-25 la lista (20 filas)   26 información del juego y mensajes   27 ayuda (o el mando en vivo, con diagnóstico)
NT = $2000
FILA_TIT   = NT + 2 * 32 + 1
FILA_ARR   = NT + 3 * 32 + 1
FILA_RUTA  = NT + 4 * 32 + 1
FILA_SD    = NT + 5 * 32 + 1
FILA_LISTA = NT + 6 * 32 + 1
FILA_MSJ   = NT + 26 * 32 + 1
FILA_AYUDA = NT + 27 * 32 + 1
FILA_MANDO = NT + 27 * 32 + 1

.macro texto dir, cad
        .byte   >(dir), <(dir)
        .byte   cad, 0
.endmacro

textos:
        texto   FILA_TIT,           {"OpenFirmware N8 v", VERSION_OS}
.if BETA_OS
        texto   FILA_TIT - 32,      "(BETA TEST)"   ; versión privada de pruebas (make BETA=1)
.endif
        .byte   $FF

t_sd:       .byte "SD: ", 0
t_sdhc:     .byte "SDHC ", 0
t_sdsc:     .byte "SDSC ", 0
t_fat16:    .byte "FAT16 ", 0
t_fat32:    .byte "FAT32 ", 0
t_r1:       .byte " R1=", 0
t_mapper:   .byte "Mapper ", 0
t_ram:      .byte "RAM", 0
firma_opc:  .byte "N8OP"

; fila de texto (0 = cabecera) -> dónde va en la pantalla y dónde está en filas_txt
sub_lo:
        .byte   <FILA_RUTA
        .repeat FILAS, i
        .byte   <(FILA_LISTA + 32 * i)
        .endrepeat
        .byte   <FILA_MSJ
        .byte   <FILA_AYUDA
sub_hi:
        .byte   >FILA_RUTA
        .repeat FILAS, i
        .byte   >(FILA_LISTA + 32 * i)
        .endrepeat
        .byte   >FILA_MSJ
        .byte   >FILA_AYUDA
txt_lo:
        .repeat FILAS + 3, i
        .byte   <(filas_txt + ANCHO * i)
        .endrepeat
txt_hi:
        .repeat FILAS + 3, i
        .byte   >(filas_txt + ANCHO * i)
        .endrepeat
nom_desp:
        .repeat PROF, i
        .byte   NOM * i
        .endrepeat
pot10:  .byte   1, 10, 100, 1000 & $FF
pot10_hi: .byte 0, 0, 0, 1000 >> 8

; mensajes del lanzador (L_* de lanzar.s): sus textos y ayudas están en el bloque de idioma (textos.json: m1-m27, a1-a27)
M_PROF = 9

cifras:
        .byte   "0123456789ABCDEF"
letras_mando:
        .byte   "ABSTUDLR"              ; A, B, Select, sTart, arriba (Up), abajo (Down), izquierda (Left), derecha (Right)
; Los temas de colores de la pantalla de opciones (opciones.s; mismo orden que sus nombres): fondo, texto (color 1),
; elegido (color 2, rojo en el clásico) y la línea de información (color 3, issue #16). Sin $0D (negro «más negro que negro»).
temas:
        .byte   $0F, $30, $16, $28      ; clásico: blanco, rojo y amarillo
        .byte   $01, $30, $28, $27      ; azul: blanco, amarillo y naranja (el celeste no se distinguía sobre el azul)
        .byte   $0F, $2A, $30, $28      ; verde: verde, blanco y amarillo
        .byte   $0F, $27, $30, $3C      ; ámbar: ámbar, blanco y celeste
fuente:
        .incbin "fuente_asc.glf"
