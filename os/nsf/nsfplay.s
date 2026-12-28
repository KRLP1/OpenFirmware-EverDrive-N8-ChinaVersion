; nsfplay.s — reproductor NSF del OpenFirmware N8 (docs/reproductor-nsf.md). GPL-3.0-or-later, código propio.
;
; Corre como un juego con el mapper 31 (bancos de 4 KiB en $8000-$FFFF elegidos con $5FF8-$5FFF). El OS deja:
;   - en la SRAM PRG desde 0x00000 + (dirección de carga & $FFF): los datos del NSF (lo que sigue a la cabecera);
;   - en el banco 127 (0x7F000, que el mapper pone en $B000 y $F000 al encender): este archivo, con la cabecera del
;     NSF (128 bytes) copiada en CAB ($FE80).
;
; Mientras suena la música, $8000-$FFFF es del NSF: el reproductor deja en su RAM propia del 107.RBF ($5400-$57FF:
; en la RAM de la consola, el driver de Konami de Akumajou Densetsu lo pisaba) un núcleo que pone los bancos del NSF, llama a INIT y luego a PLAY al ritmo de la cabecera (una vez por fotograma
; a ~60 Hz; varias por fotograma, o saltando alguno, con otras velocidades; el fotograma se mide con el «sprite 0
; hit», o con el vblank si una consola no lo diera), lleva el reloj, lee el mando y hace la pausa.
;
; Pantalla en vivo (reloj, barras de los canales, avance automático, botón de pausa): después de PLAY, en el vblank, el núcleo pone un momento
; este banco en la ventana donde está PLAY (la que el NSF no puede quitarse mientras suena), llama a `vivo` (código
; que no depende de dónde está: solo saltos relativos y direcciones de la RAM y de los registros) y vuelve a poner
; el banco del NSF. Antes comprueba con una suma de los 32 primeros bytes que esa ventana sigue teniendo el banco que
; tenía tras INIT; si no, no toca nada (la música manda: solo se pierde la pantalla en vivo).
;
; Pantalla: la fuente del OS (fuente.glf: 1 plano; aquí $20-$7A y los glifos altos de `altas` en los tiles $80 + índice) en blanco y, desde $A0, los tiles que
; arma gen_pantalla.py (pantalla.inc): letras rojas, letras de los recuadros blancos, barras, botones y la banda.
; Paletas: 0 negro/rojo oscuro/blanco, 1 negro/rojo/azul oscuro (barras; la fila de arriba en rojo con el canal al
; máximo), 2 verde/gris/blanco («Auto»), 3 azul oscuro/blanco/negro (botones), sobre el gris claro. Las barras son el nivel 0-3 de cada canal que da el 107.RBF (o el 108) en $5810-$583D.

        .setcpu "6502"
        .import __NUCLEO_LOAD__, __NUCLEO_RUN__, __NUCLEO_SIZE__, __NUCLEOV_RUN__, __NUCLEOV_SIZE__

PPUCTRL   = $2000
PPUMASK   = $2001
PPUSTATUS = $2002
OAMADDR   = $2003
OAMDATA   = $2004
OAMDMA    = $4014
OAM_PAG   = $5700               ; la OAM del reproductor, en la RAM propia del 107.RBF (el núcleo usa $5400-$553F)
PPUSCROLL = $2005
PPUADDR   = $2006
PPUDATA   = $2007
JOY1      = $4016
BANCOS    = $5FF8

LIM_INI   = 3                   ; avance automático al empezar: 3 minutos
LIM_DUR   = 10                  ; y en un NSFe, detrás de los 9 minutos: lo que dura la pista

; Cabecera del NSF (copiada por el OS)
CAB       = $FE80
CAB_TIPO  = CAB + $05           ; (la versión) 0 = NSFe: el banco 125 lleva las duraciones y los nombres (en un NSF, 1 o 2)
CAB_TOTAL = CAB + $06
CAB_PRIM  = CAB + $07
CAB_CARGA = CAB + $08
CAB_INIT  = CAB + $0A
CAB_PLAY  = CAB + $0C
CAB_TIT   = CAB + $0E
CAB_AUT   = CAB + $2E
CAB_COP   = CAB + $4E
CAB_BAN   = CAB + $70
CAB_REG   = CAB + $7A
CAB_CHIP  = CAB + $7B
CAB_VMIN  = CAB + $7C           ; (el OS) la ventana más baja de PLAY con pantalla en vivo: $80, o $60 con el FDS
CAB_NFDS  = CAB + $7D           ; (el OS) FDS: bancos de 4 KiB que se reponen en cada pista; 0 = sin FDS
CAB_VEL   = CAB + $7E           ; (el OS) tiempo entre llamadas a PLAY en unidades de 2 µs (8320 = una por fotograma)
SUENA     = $FF00               ; chips que suenan (bits como CAB_CHIP; lo escribe el OS: los del 107.RBF o el VRC7 del 108)

; Posiciones en la pantalla
P_PISTA   = $2167               ; fila 11, columna 7: «1 / 60»
P_CHIPS   = $2170               ; fila 11, columna 16: los chips (blanco = suena, rojo = no) y «PAL»
P_CHIPS3  = $2185               ; fila 12, columna 5: ahí si son más de dos
P_RELOJ   = $217A               ; fila 11, columna 26
P_BARRAS  = $21A0               ; fila 13: la de arriba de las barras (+ columna)
P_NOMBRES = $2200               ; fila 16: los nombres de los canales (y la 17 si van muy juntas)
P_AUTO    = $2248               ; fila 18, columna 8
P_ICONO   = $22AF               ; filas 21-22, columnas 15-16: ▶ o ❚❚
NIVELES   = $5800               ; (107.RBF y 108.RBF) $5810-$583D: nivel 0-3 de cada canal
MAX_BAR   = 29                   ; la consola (5), VRC6 (3), VRC7 (6), FDS (1), MMC5 (3), N163 (8) y 5B (3): el 124.RBF

        .include "pantalla.inc"
        .segment "CODE"

; Variables de trabajo del banco (página cero; el arranque de cada pista la borra)
.zeropage
p:      .res 2
n:      .res 1
t:      .res 1
q:      .res 2                  ; barras: la segunda letra y cuántos canales quedan del grupo

; ---------------------------------------------------------------------------------------- núcleo en la RAM
.segment "NUCLEO"
nucleo:
n_ir:   ldx     #0                      ; ¿el RBF deja leer los bancos ($5FF6-$5FFF: los 107/108/109 nuevos)? Se escribe un valor
        lda     #$A5                    ; en un registro y se lee; un RBF viejo da el bus abierto ($5F). Sin lectura, la firma
        sta     BANCOS+1                ; de después de INIT sirve como antes (sin pantalla en vivo si INIT cambió los bancos)
        cmp     BANCOS+1
        bne     :+
        inx
:       stx     n_rb
        ldx     #9                      ; los bancos del NSF ($5FF6/$5FF7: los de $6000/$7000 del FDS; sin él,
@b:     lda     n_bancos,x              ; nadie los mira)
        sta     BANCOS-2,x
        dex
        bpl     @b
        jsr     n_suma                  ; firma de la ventana de PLAY antes de INIT
        sta     n_firma
        lda     n_pista
        ldx     #0                      ; NTSC
        ldy     #0                      ; Y a 0: algunos drivers (The Jungle Book) lo usan como índice en INIT
n_init: jsr     $0000                   ; INIT (dirección puesta por el reproductor)
        jsr     n_arrgl                 ; los NSF del FDS cambian sus bancos en INIT: firma nueva de la
n_bucle:                                ; ventana de PLAY y banco real, para que `vivo` la restaure bien

@s0:    bit     PPUSTATUS               ; fin del fotograma anterior: el sprite 0 se borra en la línea previa
        bvs     @s0
@s1:    bit     PPUSTATUS               ; este fotograma: el sprite 0 (o el vblank, si la consola no lo da)
        bvs     @ya
        bpl     @s1
@ya:    lda     n_pausa
        bne     n_esp
        inc     n_cuadros               ; para el reloj de `vivo` (fotogramas, no llamadas a PLAY)
; La velocidad de la cabecera (el OS la deja en CAB_VEL en unidades de 2 µs; 8320 = un fotograma si es 0 o está a
; ±1,5 % de 60 Hz). n_resto = lo que falta para la siguiente llamada: cada fotograma resta 8320 (16640 µs) y, mientras
; quede por debajo de 0, se llama a PLAY y se suma la velocidad (3 o 4 llamadas por fotograma con 4464 µs; ninguna en
; algunos fotogramas si es más lenta que 60 Hz; justo una con ~60 Hz). Cabe en 16 bits con signo: de -8320 a 32767.
        sec
        lda     n_resto
        sbc     #<8320
        sta     n_resto
        lda     n_resto+1
        sbc     #>8320
n_otra: sta     n_resto+1
        bpl     n_esp
n_play: jsr     $0000                   ; PLAY (dirección puesta por el reproductor)
        clc
        lda     n_resto
n_vlo:  adc     #0                      ; la velocidad (la pone el reproductor)
        sta     n_resto
        lda     n_resto+1
n_vhi:  adc     #0
        jmp     n_otra
n_esp:  jsr     n_leer                  ; el mando, aquí y no en el vblank (`vivo` usa n_bot): con la doble lectura y la
        ora     n_bot                   ; (lo pulsado en un fotograma sin `vivo` espera al siguiente: si no, B se perdía)
        sta     n_bot                   ; DMA del DMC, `vivo` no cabía en el vblank y escribía en la PPU dibujando
        lda     n_pausa                 ; en pausa no hay PLAY detrás: el vblank en curso también vale (con el hit
        bne     @pau                    ; del sprite 0 ya leído al salir de @s1, `vivo` no volvía a correr nunca:
        bit     PPUSTATUS               ; ¿PLAY acabó ya dentro del vblank? no se sabe cuánto queda: este fotograma
        bmi     n_mando                 ; sin pantalla (el reloj no se atrasa: n_cuadros lleva la cuenta)
@pau:   lda     n_vivo
        beq     n_mando
        jsr     n_suma                  ; ¿la ventana de PLAY sigue con su banco? (antes del vblank: no le quita tiempo)
        cmp     n_firma
        bne     n_mando
@vb:    bit     PPUSTATUS               ; el vblank de este fotograma (si ya pasó, sin pantalla esta vez)
        bmi     @vv
        bvs     @vb
        lda     n_pausa                 ; en pausa, sin el «ya pasó, sin pantalla esta vez»: no hay música a la que
        beq     n_mando                 ; no retrasar; el botón de pausa y el «PAUSA» del reloj viven de esto
@vbp:   bit     PPUSTATUS
        bmi     @vv
        bpl     @vbp
@vv:    php                             ; hay NSF con interrupciones (las voces por el DMC, con CLI en INIT): esperan a que su
        sei                             ; banco esté otra vez en su sitio
        lda     #127                    ; el reproductor en la ventana de PLAY: `vivo` (reloj, mando, pantalla)
n_v1:   sta     BANCOS
n_vpic: jsr     $0000
        lda     n_vbank                 ; y el banco del NSF otra vez
n_v2:   sta     BANCOS
        plp
n_otro: jmp     n_bucle
; Sin pantalla en vivo: solo el mando (A, Start, Izquierda o Derecha van al reproductor; la pausa necesita `vivo`).
n_mando:
        lda     n_bot
        and     #$93
        beq     n_otro
n_salir:                                ; A = botones: el reproductor en $F000
        sei
        ldx     #127
        stx     BANCOS + 7
        jmp     boton
; A = botones recién pulsados (Z = 1 si ninguno). Bits: A B Select Start Arriba Abajo Izquierda Derecha.
; Se lee hasta que dos lecturas seguidas coinciden: la DMA del DMC (NSF con muestras) puede comerse un bit de $4016
; y dar botones falsos (con «Derecha», la pista volvía a empezar a los pocos segundos; visto en la NES).
n_leer: jsr     n_lee1
@o:     sta     n_ult
        jsr     n_lee1
        cmp     n_ult
        bne     @o
        tax
        eor     n_antes
        stx     n_antes
        and     n_antes
        rts
n_lee1: lda     #1                      ; n_tmp hace de contador: el 1 sale por el acarreo tras 8 lecturas
        sta     JOY1
        sta     n_tmp
        lsr
        sta     JOY1
@r:     lda     JOY1
        and     #3                      ; mando 1 o el de la Famicom
        cmp     #1
        rol     n_tmp
        bcc     @r
        lda     n_tmp
        rts
; A = suma de los 32 primeros bytes de la ventana de PLAY
n_suma: lda     #0
        ldy     #31
        clc
n_sl:   adc     $0000,y
        dey
        bpl     n_sl
        rts
; Ajuste tras INIT (llamado con el PLAY todavía en su ventana): la firma nueva de la
; ventana (los NSF del FDS cambian sus bancos en INIT) y el banco real de esa ventana
; ($5FF6-$5FFF, que el 109.RBF deja leer), para que `vivo` la restaure bien.
n_arrgl:
        lda     n_rb
        beq     n_viejo
        jsr     n_suma
        sta     n_firma
n_vld:  lda     $5FFD
        sta     n_vbank
        rts
n_viejo: jsr     n_suma                  ; RBF sin lectura de bancos: como antes
        cmp     n_firma
        beq     n_vr
        lda     #0
        sta     n_vivo
n_vr:    rts
.segment "NUCLEOV"                      ; las variables del núcleo (en la RAM, sin copia en la ROM; se ponen a 0)
n_bancos: .res 10                       ; $5FF6-$5FFF
n_pista:  .res 1
n_antes:  .res 1
n_tmp:    .res 1
n_ult:    .res 1                        ; la lectura anterior del mando (n_leer)
n_bot:    .res 1                        ; botones recién pulsados en este fotograma (los lee el núcleo antes del vblank)
n_cero:                                 ; de aquí a n_vez, a 0 al empezar cada pista (n_vivo a 1)
n_pausa:  .res 1
n_cuadros: .res 1                       ; fotogramas tocados desde la última vez que corrió `vivo`
n_resto:  .res 2                        ; lo que falta para llamar a PLAY (unidades de 2 µs; < 0: ya toca)
n_fr:     .res 1                        ; reloj: fotogramas, segundos, minutos
n_s:      .res 1
n_m:      .res 1
n_vez:    .res 1                        ; `vivo` en 4 fotogramas (n_vez & 3): 0 reloj, botón y avance; 1-3 una fila de barras (y prepara la siguiente)
n_vivo:   .res 1
n_vbank:  .res 1
n_rb:     .res 1                        ; 1 = el RBF deja leer $5FF6-$5FFF (lo pone n_ir en cada pista)
n_firma:  .res 1
n_lim:    .res 1                        ; avance automático en minutos (0 = no)
n_t1:     .res 1                        ; de `vivo`
n_t2:     .res 1
n_t3:     .res 1
n_max:    .res 1                        ; lo más que sube n_lim: 9, o LIM_DUR en un NSFe
n_dm:     .res 1                        ; NSFe: lo que dura la pista: minutos, segundos, los segundos de cada tramo de la
n_ds:     .res 1                        ; barra del avance y sus cinco casillas («12:34»)
n_dtr:    .res 1
n_dtx:    .res 5
n_nb:     .res 1                        ; barras (canales) en la pantalla
n_bx0:    .res 1                        ; columna de la primera
n_bw:     .res 1                        ; ancho de cada barra (1, 2 o 3 tiles)
n_bsep:   .res 1                        ; 1 = un tile de separación
n_breg:   .res MAX_BAR                  ; registro de nivel de cada una ($58xx)
n_bl:     .res MAX_BAR                  ; su nivel en este fotograma
n_blen:   .res 1                        ; bytes de cada fila de barras
n_buf:    .res 96                       ; las tres filas de las barras, listas para la PPU
nucleo_fin:

; ---------------------------------------------------------------------------------------- pantalla en vivo
; Corre en cualquier ventana (solo saltos relativos; nada absoluto dentro del banco salvo `boton`, que se usa con
; el banco ya en $F000) y sin tocar la página cero del NSF. Hace el reloj, el avance automático y el mando.
.segment "VIVO"
vivo:   lda     n_cuadros               ; el reloj: los fotogramas tocados desde la última vez
        beq     @mando
        dec     n_cuadros
        inc     n_fr
        lda     n_fr
        cmp     #60
        bcc     vivo
        lda     #0
        sta     n_fr
        inc     n_s
        lda     n_s
        cmp     #60
        bcc     @auto
        lda     #0
        sta     n_s
        inc     n_m
@auto:  lda     n_lim                   ; ¿se cumplió el tiempo del avance automático? como pulsar «derecha»
        beq     vivo
        cmp     #LIM_DUR
        beq     @dur
        cmp     n_m
        bne     vivo
        lda     n_s
@cumple: bne    vivo
        lda     #$01
        bne     @boton
@dur:   lda     n_m                     ; (NSFe) la duración de la pista
        eor     n_dm
        bne     @cumple
        lda     n_s
        eor     n_ds
        clc
        bcc     @cumple
@mando: lda     n_bot                   ; (leído por el núcleo antes del vblank)
        beq     @reloj
        tay
        ldx     #0                      ; atendido
        stx     n_bot
        and     #$40                    ; B: pausa
        beq     @no_b
        lda     n_pausa
        eor     #1
        sta     n_pausa
        sta     $5804                   ; y los chips de expansión (el mapper: D0 = silencio, sin perder su estado)
        lsr
        lda     #$0F
        bcc     :+
        lda     #0
:       sta     $4015
@no_b:  tya
        and     #$08                    ; arriba / abajo: el avance automático (0 = no, hasta 9 minutos)
        beq     @ab
        lda     n_lim
        cmp     n_max
        bcs     @ab
        inc     n_lim
@ab:    tya
        and     #$04
        beq     @otros
        lda     n_lim
        beq     @otros
        dec     n_lim
@otros: tya
        and     #$93                    ; A, Start, Izquierda, Derecha: al reproductor
        beq     @reloj
@boton: ldx     #127
        stx     BANCOS + 7
        jmp     boton
@reloj: lda     n_vez                   ; en 4 fotogramas: el texto y una fila de barras (y prepara la siguiente) en
        inc     n_vez                   ; cada uno de los otros tres: así cada vblank escribe como mucho unos 32
        and     #3                      ; bytes y no se pasa del vblank (con las tres filas a la vez, casi lo llenaba)
        beq     @tr
        tay                             ; ---- la fila Y (1-3) de las barras, ya preparadas en n_buf
        lda     n_bx0
        clc
        adc     #<(P_BARRAS - 32)
        ldx     #0                      ; X = la fila en n_buf (n_blen bytes cada una)
@fy:    adc     #32                     ; (C = 0: la dirección no pasa de $FF ni X de 96)
        dey
        beq     @fw
        pha
        txa
        adc     n_blen
        tax
        pla
        bne     @fy
@fw:    ldy     #>P_BARRAS
        sty     PPUADDR
        sta     PPUADDR
        ldy     n_blen
:       lda     n_buf,x
        sta     PPUDATA
        inx
        dey
        bne     :-
        lda     #0
        sta     PPUSCROLL
        sta     PPUSCROLL
        sta     PPUCTRL
        txa                             ; ---- fuera del vblank: la fila siguiente de n_buf (X = donde empieza)
        tay
        lda     n_vez                   ; (ya sumado) 2 o 3: la fila 2 o la 3; 0: tras la fila 3, los niveles y la 1
        and     #3                      ; (una fila en cada fotograma de barras: las tres juntas, en el fotograma del
        bne     @una                    ; texto, alargaban `vivo` hasta pasada la línea del sprite 0, y con 13 barras
        lda     #1                      ; se perdía un fotograma: la música iba más lenta)
        bne     @una
@tr:    beq     @texto                  ; (Z = 1) el texto queda lejos para un salto relativo
; A = 1, 2 o 3: prepara esa fila de las barras en n_buf desde Y (la 1, desde 0, con los niveles de este fotograma)
@una:   sta     n_t1
        cmp     #1
        bne     :+
        ldx     n_nb                    ; los niveles, para las tres filas
        dex
@lee:   ldy     n_breg,x
        lda     NIVELES,y
        sta     n_bl,x
        dex
        bpl     @lee
        ldy     #0                      ; Y = posición en n_buf
:       lda     #4                      ; n_t1 = 3 la fila de arriba (llena si el nivel es 3), 2, 1 la de abajo (llena
        sec                             ; si es 1 o más)
        sbc     n_t1
        sta     n_t1
        ldx     #0
@bar:   lda     n_bl,x
        cmp     n_t1
        bcc     @vac
        lda     n_bw                    ; llena: (ancho - 1) x LLENO y LLENOD
        sta     n_t3
        lda     n_t1                    ; (C = 1) la fila de arriba (n_t1 = 3): las rojas, LLENO + 4 y LLENOD + 4
        adc     #0
        and     #4
        ora     #T_LLENO
@ll:    dec     n_t3
        beq     :+
        sta     n_buf,y
        iny
        bne     @ll
:       ora     #1                      ; LLENOD = LLENO + 1
@ult:   sta     n_buf,y
        iny
        bne     @sep
@vac:   lda     n_bw                    ; vacía: VACIOI, (VACIOM), VACIOD; si es de un tile, VACIO1
        lsr                             ; (C = 1 con 3 tiles)
        beq     @uno1
        lda     #T_VACIOI
        sta     n_buf,y
        iny
        bcc     :+
        lda     #T_VACIOM
        sta     n_buf,y
        iny
:       lda     #T_VACIOD
        bne     @ult
@uno1:  lda     #T_VACIO1
        bne     @ult
@sep:   lda     n_bsep
        beq     :+
        lda     #' '
        sta     n_buf,y
        iny
:       inx
        cpx     n_nb
        bne     @bar
        rts                             ; (Y = donde empieza la fila siguiente)
@texto: lda     #>OAM_PAG               ; la OAM otra vez desde OAM_PAG (513 ciclos: cabe en los fotogramas sin barras; OAMADDR ya
                                        ; es 0, la PPU lo pone al dibujar): un NSF que escribe en la OAM dejaba sprites basura (#17)
        sta     OAMDMA
        lda     #>P_RELOJ
        sta     PPUADDR
        lda     #<P_RELOJ
        sta     PPUADDR
        lda     n_pausa
        beq     @hora
        lda     #PAUSA_1                ; la palabra del reloj en pausa («PAUSE»/«PAUSA», según el idioma del
        sta     PPUDATA                 ; banco): inmediatos de pantalla.inc (no una tabla de la RODATA: en el
        lda     #PAUSA_2                ; vblank la ventana $F000 ya no es el banco del reproductor)
        sta     PPUDATA
        lda     #PAUSA_3
        sta     PPUDATA
        lda     #PAUSA_4
        sta     PPUDATA
        lda     #PAUSA_5
        sta     PPUDATA
        bne     @icono
@hora:  lda     n_m
        ldx     #'0'
@m10:   cmp     #10
        bcc     @m1
        sbc     #10
        inx
        bne     @m10
@m1:    stx     PPUDATA
        ora     #'0'
        sta     PPUDATA
        lda     #':'
        sta     PPUDATA
        lda     n_s
        ldx     #'0'
@s10:   cmp     #10
        bcc     @s1
        sbc     #10
        inx
        bne     @s10
@s1:    stx     PPUDATA
        ora     #'0'
        sta     PPUDATA
@icono:
        lda     #>P_ICONO               ; el botón central enseña lo que hará: ❚❚ mientras suena, ▶ en pausa
        sta     PPUADDR
        lda     #<P_ICONO
        sta     PPUADDR
        ldx     #T_PAUSA
        lda     n_pausa
        beq     :+
        ldx     #T_PLAY
:       stx     PPUDATA
        inx
        stx     PPUDATA
        lda     #>(P_ICONO + 32)
        sta     PPUADDR
        lda     #<(P_ICONO + 32)
        sta     PPUADDR
        inx
        stx     PPUDATA
        inx
        stx     PPUDATA
        lda     #>P_AUTO                ; «3 min» o «no»
        sta     PPUADDR
        lda     #<P_AUTO
        sta     PPUADDR
        lda     n_lim
        beq     @no
        cmp     #LIM_DUR
        bcc     @mins
        ldx     #0
:       lda     n_dtx,x
        sta     PPUDATA
        inx
        cpx     #5
        bne     :-
        beq     @barra
@mins:
        adc     #T_CIFRA
        sta     PPUDATA
        lda     #T_NEGRO
        sta     PPUDATA
        lda     #T_MIN_M
        sta     PPUDATA
        lda     #T_MIN_I
        sta     PPUDATA
        lda     #T_MIN_N
        sta     PPUDATA
        bne     @barra
@no:    lda     #T_NO_1                 ; «no» / «off» / «não» (3 casillas, del idioma del banco)
        sta     PPUDATA
        lda     #T_NO_2
        sta     PPUDATA
        lda     #T_NO_3
        sta     PPUDATA
        lda     #T_NEGRO
        sta     PPUDATA
        sta     PPUDATA
@barra: lda     #T_NEGRO
        sta     PPUDATA
        sta     PPUDATA
        lda     n_s                     ; t = minutos * 60 + segundos
        sta     n_t1
        lda     #0
        sta     n_t2
        ldx     n_m
        beq     @div
@x60:   clc
        lda     n_t1
        adc     #60
        sta     n_t1
        bcc     :+
        inc     n_t2
:       dex
        bne     @x60
@div:   lda     n_lim                   ; un tramo de la barra (12) = minutos * 5 segundos
        asl
        asl
        adc     n_lim
        ldx     n_lim
        cpx     #LIM_DUR
        bne     :+
        lda     n_dtr
:       sta     n_t3
        ldy     #0
        lda     n_lim
        beq     @pinta
@dv:    cpy     #12
        bcs     @pinta
        sec
        lda     n_t1
        sbc     n_t3
        tax
        lda     n_t2
        sbc     #0
        bcc     @pinta
        sta     n_t2
        stx     n_t1
        iny
        bne     @dv
@pinta: ldx     #12
@p:     lda     #T_BLQ_G
        cpy     #0
        beq     :+
        dey
        lda     #T_BLQ_V
:       sta     PPUDATA
        dex
        bne     @p
@scroll:
        lda     #0
        sta     PPUSCROLL
        sta     PPUSCROLL
        sta     PPUCTRL
        rts
vivo_fila = @una                        ; para `empezar` (con el banco en $F000): A = la fila de n_buf, Y = donde empieza

; ---------------------------------------------------------------------------------------- reproductor
.segment "CODE"

reset:  sei
        cld
        ldx     #PILA
        txs
        lda     #0
        sta     PPUCTRL
        sta     PPUMASK                 ; (el sonido se pone a cero al empezar la pista)
        bit     PPUSTATUS
@v1:    bit     PPUSTATUS
        bpl     @v1
@v2:    bit     PPUSTATUS
        bpl     @v2
        ldx     #0                      ; el núcleo a la RAM
@c:     lda     __NUCLEO_LOAD__,x       ; (el núcleo pasa de 256 bytes: dos vueltas; la segunda, hasta el final)
        sta     __NUCLEO_RUN__,x
        inx
        bne     @c
@c2:    lda     __NUCLEO_LOAD__+$100,x
        sta     __NUCLEO_RUN__+$100,x
        inx
        cpx     #<__NUCLEO_SIZE__
        bne     @c2
        lda     #0                      ; y sus variables a 0
        tax
@z:     sta     __NUCLEOV_RUN__,x
        inx
        cpx     #<__NUCLEOV_SIZE__
        bne     @z
        lda     CAB_PRIM                ; la primera pista (1 = la primera)
        sec
        sbc     #1
        cmp     CAB_TOTAL
        bcc     :+
        lda     #0
:       sta     n_pista
        lda     #$FF                    ; lo que ya esté pulsado no cuenta hasta soltarlo
        sta     n_antes
        lda     #9
        ldx     #LIM_INI
        ldy     CAB_TIPO
        bne     :+
        lda     #LIM_DUR
        tax
:       sta     n_max
        stx     n_lim
        lda     #126                    ; la fuente, en el banco 126 ($E100): en $E000 hasta que suene el NSF
        sta     BANCOS + 6
        jsr     subir_fuente
        jsr     paleta
        jsr     pantalla
        jmp     empezar

; A = botones nuevos (del núcleo). El banco ya está en $F000.
boton:  ldx     #PILA
        txs
        sta     t
        and     #$01                    ; derecha: siguiente
        beq     @izq
        ldx     n_pista
        inx
        cpx     CAB_TOTAL
        bcc     :+
        ldx     #0
:       stx     n_pista
@izq:   lda     t
        and     #$02                    ; izquierda: anterior
        beq     @ya
        ldx     n_pista
        bne     :+
        ldx     CAB_TOTAL
:       dex
        stx     n_pista
@ya:    jmp     empezar                 ; A / Start: la misma pista desde el principio

; Arranca la pista n_pista: pantalla, sonido y RAM a cero, bancos, INIT y PLAY (en el núcleo).
empezar:
        ldx     #PILA
        txs
        jsr     esperar_vbl
        lda     #0
        sta     PPUMASK
        ldx     #n_vivo - n_cero - 1    ; pausa, reloj, n_vez y el tiempo de PLAY a cero (el primer fotograma ya
:       sta     n_cero,x                ; llama a PLAY si es de ~60 Hz o más rápida) y pantalla en vivo, de momento, sí
        dex
        bpl     :-
        sta     n_bot                   ; (A = 0; el botón que trajo aquí ya está atendido: `vivo` lo vería otra vez)
        lda     CAB_VEL
        sta     n_vlo+1
        lda     CAB_VEL+1
        sta     n_vhi+1
        lda     #1
        sta     n_vivo
        jsr     pinta_pista
        lda     CAB_TIPO
        bne     :+
        lda     #126
        sta     BANCOS + 6
        jsr     nsfe_pista
:       lda     #1                      ; las tres filas de las barras (luego `vivo` hace una en cada fotograma)
        jsr     vivo_fila
        lda     #2
        jsr     vivo_fila
        lda     #3
        jsr     vivo_fila
        jsr     vivo                    ; reloj, canales y avance tal como empiezan
        lda     #>P_RELOJ               ; el reloj, «--:--» hasta que llegue el primer fotograma en vivo
        ldx     #<P_RELOJ
        jsr     ppu_dir
        ldx     #4
:       lda     guiones,x
        sta     PPUDATA
        dex
        bpl     :-
        jsr     sprites
        jsr     esperar_vbl
        lda     #0
        sta     PPUSCROLL
        sta     PPUSCROLL
        sta     PPUCTRL
        lda     #$1E
        sta     PPUMASK
        ; sonido a cero
        lda     #0
        ldx     #$13
@apu:   sta     $4000,x
        dex
        bpl     @apu
        sta     $4015
        sta     $5804                   ; sin el silencio de la pausa (mapper_nsf.v)
        lda     #$80                    ; FDS (109 y 124.RBF): volumen 0
        sta     $4080
        lda     #$0F
        sta     $4015
        lda     #$40
        sta     $4017
        ; los chips de expansión que suenan, a cero (solo esos: con otro RBF, $5000-$5FFF serían los bancos)
        lda     SUENA
        and     CAB_CHIP
        sta     n
        lsr                             ; VRC6: pulsos y sierra apagados
        bcc     @nv6
        lda     #0
        sta     $9002
        sta     $A002
        sta     $B002
        sta     $9003
@nv6:   lda     n
        and     #$08                    ; MMC5: pulsos con volumen 0 y los dos activos, como $4015
        beq     @nm5
        lda     #$30
        sta     $5000
        sta     $5004
        lda     #$03
        sta     $5015
@nm5:   lda     n
        and     #$10                    ; N163: los 128 bytes de su RAM a cero (un canal, volumen 0)
        beq     @nn1
        lda     #$80
        sta     $F800
        lda     #0
        ldx     #$80
:       sta     $4800
        dex
        bne     :-
@nn1:   lda     n
        and     #$20                    ; 5B: tonos y ruido apagados, volúmenes a 0
        beq     @n5b
        ldx     #7
        stx     $C000
        lda     #$3F
        sta     $E000
:       inx
        stx     $C000
        lda     #0
        sta     $E000
        cpx     #10
        bne     :-
@n5b:   lda     n
        and     #$02                    ; VRC7 (108.RBF): las teclas de los 6 canales, soltadas
        beq     @nv7
        ldx     #5
:       txa
        ora     #$20
        sta     $9010
        lda     #0
        sta     $9030
        dex
        bpl     :-
@nv7:
        lda     CAB_NFDS                ; FDS (109.RBF): el NSF limpio otra vez (el NSF se escribe a sí mismo); la
        beq     @nfds                   ; rutina la deja el OS en el banco 126 (nsf_ovl.s: `ayuda`)
        lda     #126
        sta     BANCOS+6
        jsr     $E000
@nfds:
        ; los bancos del NSF (y los de $6000/$7000, que el OS deja en $6E/$6F de la cabecera)
        ldx     #7
        lda     #0
@hay:   ora     CAB_BAN,x
        dex
        bpl     @hay
        tax
        beq     @fijo
        ldx     #9
@cb:    lda     CAB_BAN-2,x
        sta     n_bancos,x
        dex
        bpl     @cb
        bmi     @dirs
@fijo:  lda     CAB_CARGA+1             ; sin bancos: ventana de la carga = banco 0, las siguientes seguidas
        lsr                             ; (ventanas de $6000 a $F000: con el FDS, el OS pone los datos desde
        lsr                             ; $6000 = banco 0)
        lsr
        lsr
        sec
        sbc     #6
        sta     t                       ; primera ventana con datos
        ldx     #9
@cf:    txa
        sec
        sbc     t
        bcs     :+
        lda     #0
:       sta     n_bancos,x
        dex
        bpl     @cf
@dirs:  lda     CAB_INIT
        sta     n_init+1
        lda     CAB_INIT+1
        sta     n_init+2
        lda     CAB_PLAY
        sta     n_play+1
        lda     CAB_PLAY+1
        sta     n_play+2
        ; la ventana de PLAY: ahí se pone el reproductor un momento en cada vblank
        lda     CAB_PLAY+1
        cmp     CAB_VMIN
        bcs     :+
        lda     #0                      ; PLAY fuera de $8000-$FFFF (FDS: $6000-$FFFF): sin pantalla en vivo
        sta     n_vivo
        lda     #$F0
:       and     #$F0
        sta     n_vpic+2                ; JSR a vivo = el principio de esa ventana
        sta     n_sl+2                  ; y la suma lee de ahí
        lda     #0
        sta     n_vpic+1
        sta     n_sl+1
        lda     CAB_PLAY+1
        lsr
        lsr
        lsr
        lsr
        ora     #$F0                    ; $5FF6-$5FFF
        sta     n_v1+1
        sta     n_v2+1
        sta     n_vld+1                 ; y la lectura del banco real tras INIT (109.RBF: $5FF6-$5FFF lee)
        tax
        lda     n_bancos-$F6,x
        sta     n_vbank
        ; la RAM del NSF a cero ($0000 hasta la pila y $0200-$07FF); el núcleo y la pila del reproductor ya no se usan
        lda     #0
        tax
@z0:    sta     $00,x
        sta     $0200,x
        sta     $0300,x
        sta     $0400,x
        sta     $0500,x
        sta     $0600,x
        sta     $0700,x
        inx
        bne     @z0
        ldx     #PILA
@z1:    sta     $0100,x
        dex
        cpx     #$FF
        bne     @z1
        jmp     n_ir

; ---------------------------------------------------------------------------------------- pantalla
ppu_dir:                                ; PPUADDR = A (alto), X (bajo)
        sta     PPUADDR
        stx     PPUADDR
        rts
esperar_vbl:
        bit     PPUSTATUS
@v:     bit     PPUSTATUS
        bpl     @v
        rts

; Tiles: $20-$7F (y los de `altas`) la fuente en el color 1; desde $A0 los de pantalla.inc (estilo y glifo o dibujo de cada uno).
subir_fuente:
        lda     #$02                    ; tile $20
        ldx     #$00
        jsr     ppu_dir
        lda     #$20
        sta     n
@f:     lda     n
        cmp     #$7B                    ; ` { | } ~ no van en el banco (sitio): un espacio
        bcc     :+
        lda     #$20
:       jsr     glifo
        jsr     glifo_plano
        lda     #0
        jsr     ocho
        inc     n
        lda     n
        cmp     #$80
        bne     @f
        ldx     #0                      ; los glifos altos que se usan (altas: códigos $80-$FF de la fuente) van en los tiles $80 + X
@al:    txa
        ora     #$80
        jsr     dir_tile
        lda     altas,x
        jsr     glifo
        jsr     glifo_plano
        lda     #0
        jsr     ocho
        inx
        cpx     #ALTAS_N
        bne     @al
        ldx     #0
@t:     txa                             ; código: $A0 + X (luego $10-$1F; $02-$0F son repeticiones en los textos)
        clc
        adc     #$A0
        bcc     :+
        adc     #$0F
:       jsr     dir_tile
        lda     tiles_est,x
        sta     n
        lda     tiles_src,x
        bit     n
        bmi     @graf
        jsr     glifo
        jmp     @planos
@graf:  clc                             ; p = graficos + src (src: el índice del dibujo x 8)
        adc     #<graficos
        sta     p
        lda     #>graficos
        adc     #0
        sta     p+1
@planos:
        lda     n
        and     #7
        tay
        lda     modo0,y
        jsr     plano
        lda     n
        and     #7
        tay
        lda     modo1,y
        jsr     plano
        inx
        cpx     #TILES_N
        bne     @t
        rts
; Un plano de 8 bytes desde (p): A = 0 ceros, 1 el glifo, 2 unos, 3 el glifo invertido; + 8: el dibujo siguiente
; (p + 8). No toca X.
plano:  pha
        and     #8
        tay
        pla
        and     #3
        sta     t
@b:     lda     t
        cmp     #2
        beq     @unos
        bcs     @inv
        cmp     #1
        beq     @gl
        lda     #0
        beq     @w
@unos:  lda     #$FF
        bne     @w
@inv:   lda     (p),y
        eor     #$FF
        jmp     @w
@gl:    lda     (p),y
@w:     sta     PPUDATA
        iny
        tya
        and     #7
        bne     @b
        rts
modo0:  .byte 1, 0, 2, 3, 1, 3, 1       ; plano 0 según el estilo
modo1:  .byte 0, 1, 3, 2, 1, 1, 9       ; plano 1
dir_tile:                               ; PPUADDR = A * 16
        sta     t
        lda     #0
        asl     t
        rol
        asl     t
        rol
        asl     t
        rol
        asl     t
        rol
        sta     PPUADDR
        lda     t
        sta     PPUADDR
        rts
; p = fuente + (A - $20) * 8; los de $80-$FF van tras $7A en el orden de `altas`
glifo:  cmp     #$80
        bcc     @f
        ldy     #0
:       cmp     altas,y
        beq     :+
        iny
        bne     :-
:       tya
        adc     #$7A                    ; (acarreo = 1 por el cmp igual) -> $7B + Y: van tras $7A en `fuente`
@f:     sec
        sbc     #$20
        sta     p
        lda     #0
        asl     p
        rol
        asl     p
        rol
        asl     p
        rol
        sta     p+1
        clc
        lda     p
        adc     #<fuente
        sta     p
        lda     p+1
        adc     #>fuente
        sta     p+1
        rts
glifo_plano:
        ldy     #0
@g:     lda     (p),y
        sta     PPUDATA
        iny
        cpy     #8
        bne     @g
        rts
ocho:   ldy     #8
@o:     sta     PPUDATA
        dey
        bne     @o
        rts

paleta: lda     #$3F
        ldx     #$00
        jsr     ppu_dir
        ldx     #0
@p:     lda     colores,x
        sta     PPUDATA
        inx
        cpx     #16                     ; (los sprites: el 0 va detrás del fondo)
        bne     @p
        rts

; Pantalla fija: borra la tabla de nombres 0, atributos, textos fijos, cabecera, chips y las barras.
pantalla:
        lda     #$20
        ldx     #$00
        jsr     ppu_dir
        lda     #' '
        ldx     #4
        ldy     #0
@b:     sta     PPUDATA
        iny
        bne     @b
        dex
        bne     @b
        lda     #$23
        ldx     #$C0
        jsr     ppu_dir
        ldx     #0                      ; (pares: cuántos y cuál; 0 = fin)
@a:     ldy     atributos,x
        beq     @at
        lda     atributos+1,x
:       sta     PPUDATA
        dey
        bne     :-
        inx
        inx
        bne     @a
@at:
        lda     #$20                    ; la banda (fila 2): 32 tiles iguales, más corta en código que en los textos
        ldx     #$40
        jsr     ppu_dir
        lda     #T_BANDA
        ldx     #32
:       sta     PPUDATA
        dex
        bne     :-
        lda     #<textos                ; los textos fijos: dirección de la PPU (2 bytes) y bytes hasta el 0
        sta     p
        lda     #>textos
        sta     p+1
        ldy     #0
@t:     lda     (p),y
        beq     @cab
        sta     PPUADDR
        jsr     avanza
        lda     (p),y
        sta     PPUADDR
        jsr     avanza
@l:     lda     (p),y
        jsr     avanza
        cmp     #0
        beq     @t
        cmp     #2                      ; $02-$0F: el anterior otras tantas veces
        bcc     @w
        cmp     #$10
        bcs     @w
        tax
        lda     t
:       sta     PPUDATA
        dex
        bne     :-
        beq     @l
@w:     sta     PPUDATA
        sta     t
        jmp     @l                      ; (el espacio deja Z = 1 tras el cmp)
@cab:   ldx     #<CAB_TIT               ; título, autor y derechos
        ldy     #$20
        lda     #$A1
        jsr     cadena32
        ldx     #<CAB_AUT
        ldy     #$20
        lda     #$E1
        jsr     cadena32
        ldx     #<CAB_COP
        ldy     #$21
        lda     #$21
        jsr     cadena32
        ldy     #0                      ; los chips: blanco = suena, rojo = no suena; y «PAL». Con más de dos no caben
        lda     CAB_CHIP                ; delante del reloj: van en la fila de abajo
        and     #$3F
        sta     n
:       lsr
        bcc     :+
        iny
:       bne     :--
        ldx     #<P_CHIPS
        cpy     #3
        bcc     :+
        ldx     #<P_CHIPS3
:       lda     #>P_CHIPS
        jsr     ppu_dir
        ldx     #0
@ch:    lsr     n
        bcc     @chs
        lda     SUENA
        and     bits,x
        beq     @chr
        ldy     ch_ini,x                ; blanco
:       lda     ch_nom,y
        beq     @che
        sta     PPUDATA
        iny
        bne     :-
@chr:   ldy     ch_rojo_ini,x           ; rojo
:       lda     ch_rojo,y
        beq     @che
        sta     PPUDATA
        iny
        bne     :-
@che:   lda     #' '
        sta     PPUDATA
@chs:   inx
        cpx     #6
        bne     @ch
        lda     CAB_REG
        and     #3
        cmp     #1
        bne     @bar
        ldx     #0
:       lda     txt_pal,x
        beq     @bar
        sta     PPUDATA
        inx
        bne     :-
@bar:   jmp     barras

avanza: inc     p                       ; p++ (no toca A ni Y)
        bne     :+
        inc     p+1
:       rts

; Las barras: los 5 canales de la consola y los de los chips que suenan (hasta MAX_BAR), con su ancho y nombres.
; Nombres en $0700 mientras tanto (primeras letras y segundas; la RAM del NSF se borra al empezar la pista).
NOMBRES_T = $0700
barras: lda     #0
        sta     n_nb
        lda     CAB_CHIP
        and     SUENA
        ora     #$80                    ; $80: la consola, siempre
        sta     t
        ldy     #0
@cc:    lda     canales,y               ; bit del chip; 0 = fin
        beq     @fin
        and     t
        beq     @sig
        lda     canales+1,y             ; registro de nivel del primer canal del grupo
        sta     n
        lda     canales+3,y             ; su segunda letra
        sta     q
        lda     canales+4,y             ; canales del grupo
        sta     q+1
@uno:   ldx     n_nb
        cpx     #MAX_BAR
        bcs     @fin
        lda     n
        sta     n_breg,x
        lda     canales+2,y
        sta     NOMBRES_T,x
        lda     q
        sta     NOMBRES_T+MAX_BAR,x
        inc     n_nb
        inc     n                       ; el siguiente: registro y segunda letra + 1
        inc     q
        dec     q+1
        bne     @uno
@sig:   tya
        clc
        adc     #5
        tay
        bne     @cc
@fin:   lda     #3                      ; ancho: hasta 8 canales 3 + 1; hasta 10, 2 + 1; hasta 15, 2 + 0; más, 1 + 0
        ldx     #1
        ldy     n_nb
        cpy     #9
        bcc     @anc
        lda     #2
        cpy     #11
        bcc     @anc
        dex
        cpy     #16
        bcc     @anc
        lda     #1
@anc:   sta     n_bw
        stx     n_bsep
        clc                             ; paso = ancho + separación; x0 = (32 - n * paso + separación) / 2
        adc     n_bsep
        sta     n                       ; n = paso
        lda     #32
        clc
        adc     n_bsep
        ldx     n_nb
:       sec
        sbc     n
        dex
        bne     :-
        lsr
        bne     :+
        lda     #1
:       sta     n_bx0
        sta     t
        lda     #0                      ; bytes de cada fila: n * paso
        ldx     n_nb
:       clc
        adc     n
        dex
        bne     :-
        sta     n_blen
        ldx     #0                      ; los nombres: fila 16 (o 17 los impares, si van muy juntas)
@nom:   lda     #>P_NOMBRES
        sta     PPUADDR
        lda     #<P_NOMBRES
        ldy     n_bsep
        bne     :+
        ldy     n_bw                    ; (barras de un tile: todos en la 16, con la segunda letra debajo)
        dey
        beq     :+
        txa
        and     #1
        beq     :+
        lda     #<(P_NOMBRES + 32)
        bne     :++
:       lda     #<P_NOMBRES
:       clc
        adc     t
        sta     PPUADDR
        lda     NOMBRES_T,x
        sta     PPUDATA
        ldy     n_bw
        dey
        bne     :+
        lda     #>P_NOMBRES
        sta     PPUADDR
        lda     #<(P_NOMBRES + 32)
        clc
        adc     t
        sta     PPUADDR
:       lda     NOMBRES_T+MAX_BAR,x
        sta     PPUDATA
        lda     t
        clc
        adc     n
        sta     t
        inx
        cpx     n_nb
        bne     @nom
        rts

; Cadena de la cabecera (hasta 30 letras, terminada en 0) en $FExx: X = byte bajo; Y:A = dirección de la PPU.
cadena32:
        sty     PPUADDR
        sta     PPUADDR
        stx     p
        lda     #>CAB
        sta     p+1
cadena_p:
        ldy     #0
@c:     lda     (p),y
        beq     @f
        cmp     #$20
        bcc     @raro
        cmp     #$7F
        bcc     :+
@raro:  lda     #'?'
:       sta     PPUDATA
        iny
        cpy     #30
        bne     @c
@f:     rts

; NSFe: el nombre y la duración de la pista n_pista (banco 125: 256 duraciones de 4 bytes, en ms, y desde $400 los
; nombres, cada uno acabado en 0). Corre en el banco 126, en $E000, con la pantalla apagada.
.segment "MAS"
nsfe_pista:
        lda     #125
        sta     BANCOS + 5              ; en $D000
        lda     CAB_CHIP                ; el nombre, en la fila 12; con más de dos chips esa es la suya: en la 10
        and     #$3F
        ldx     #0
:       lsr
        bcc     :+
        inx
:       bne     :--
        lda     #>$2141
        ldy     #<$2141
        cpx     #3
        bcs     :+
        ldy     #<$2181
:       sta     t
        sta     PPUADDR
        sty     PPUADDR
        ldx     #30
        lda     #' '
:       sta     PPUDATA
        dex
        bne     :-
        lda     t
        sta     PPUADDR
        sty     PPUADDR
        lda     #<$D400                 ; se saltan n_pista nombres
        sta     p
        lda     #>$D400
        sta     p+1
        ldx     n_pista
        beq     @aqui
@s:     ldy     #0
        lda     (p),y
        inc     p
        bne     :+
        inc     p+1
        ldy     p+1
        cpy     #$E0
        bcs     @dura                   ; no hay tantos
:       cmp     #0
        bne     @s
        dex
        bne     @s
@aqui:  jsr     cadena_p
@dura:  lda     n_pista                 ; la duración: n_pista x 4
        sta     p
        lda     #0
        asl     p
        rol
        asl     p
        rol
        ora     #$D0
        sta     p+1
        ldy     #3
        lda     (p),y                   ; (negativa o más de 4 horas: sin duración)
        bne     @no
        dey
        lda     (p),y
        sta     t
        dey
        lda     (p),y
        sta     q+1
        dey
        lda     (p),y
        sta     q
        ldx     #0                      ; X segundos, A minutos (hasta 99)
        stx     n_dm
@m:     sec                             ; - 1000
        lda     q
        sbc     #<1000
        tay
        lda     q+1
        sbc     #>1000
        pha
        lda     t
        sbc     #0
        bcc     @fin
        sta     t
        pla
        sta     q+1
        sty     q
        inx
        cpx     #60
        bne     @m
        ldx     #0
        inc     n_dm
        lda     n_dm
        cmp     #99
        bcc     @m
        bcs     @ya
@fin:   pla
@ya:    stx     n_ds
        txa
        ora     n_dm
        bne     @si
@no:    lda     #LIM_INI                ; sin duración: tres minutos
        sta     n_dm
        lda     #0
        sta     n_ds
@si:    lda     n_ds                    ; cada tramo de la barra (12): m x 5 + s / 12, por arriba, hasta 255
        clc
        adc     #11
        ldx     #0
        sec
:       sbc     #12
        bcc     :+
        inx
        bne     :-
:       stx     n_dtr
        ldy     n_dm
        beq     @cas
:       lda     n_dtr
        clc
        adc     #5
        bcc     :+
        lda     #255
:       sta     n_dtr
        dey
        bne     :--
@cas:   lda     n_dm                    ; «m:ss» o «mm:ss»
        jsr     dos
        cpx     #T_CIFRA
        bne     :+
        ldx     #T_NEGRO
:       stx     n_dtx
        sta     n_dtx+1
        lda     #T_DOSP
        sta     n_dtx+2
        lda     n_ds
        jsr     dos
        stx     n_dtx+3
        sta     n_dtx+4
        rts
; A (0-99) en dos cifras del recuadro: X y A.
dos:    ldx     #T_CIFRA
        sec
:       sbc     #10
        bcc     :+
        inx
        bne     :-
:       adc     #10 + T_CIFRA           ; (acarreo = 0)
        rts
.segment "CODE"

; «n / total» en la fila 11: primero en blanco sus 9 columnas (hasta «255 / 255»; la 16 ya es la de los chips, P_CHIPS, que
; solo se pintan al abrir el NSF: borrar de más se comía el «5» de «5B» con las pistas de dos cifras).
pinta_pista:
        jsr     pista_dir
        ldx     #9
        lda     #' '
:       sta     PPUDATA
        dex
        bne     :-
        jsr     pista_dir
        ldx     n_pista
        inx
        txa
        jsr     dec3
        lda     #' '
        sta     PPUDATA
        lda     #'/'
        sta     PPUDATA
        lda     #' '
        sta     PPUDATA
        lda     CAB_TOTAL
        jmp     dec3
pista_dir:
        lda     #>P_PISTA
        ldx     #<P_PISTA
        jmp     ppu_dir

; A en decimal, sin ceros a la izquierda.
dec3:   ldx     #0
@c:     cmp     #100
        bcc     @c2
        sbc     #100
        inx
        bne     @c
@c2:    sta     t
        stx     n                       ; n = centenas (si no es 0, las decenas se escriben aunque sean 0)
        txa
        beq     :+
        ora     #'0'
        sta     PPUDATA
:       lda     t
        ldx     #0
@d:     cmp     #10
        bcc     @d2
        sbc     #10
        inx
        bne     @d
@d2:    sta     t
        txa
        ora     n
        beq     :+
        txa
        ora     #'0'
        sta     PPUDATA
:       lda     t
        ora     #'0'
        sta     PPUDATA
        rts

; OAM: todos los sprites fuera de la pantalla y el sprite 0, el tile de la banda detrás de ella (no se ve).
sprites:
        lda     #$FF                    ; en OAM_PAG (vivo la vuelve a copiar cada dos fotogramas) y de ahí a la OAM
        ldx     #0
@s:     sta     OAM_PAG,x
        inx
        bne     @s
        ldx     #3                      ; el sprite 0 (spr0)
:       lda     spr0,x
        sta     OAM_PAG,x
        dex
        bpl     :-
        lda     #0
        sta     OAMADDR
        lda     #>OAM_PAG
        sta     OAMDMA
        rts

spr0:   .byte   $0F, T_BANDA, $20, $40  ; Y = 15 (se ve en la línea 16, fila 2), el tile de la banda (sus píxeles caen
                                        ; sobre las rayas: no se ve), detrás del fondo, X

PILA = $FF                              ; la pila: la página 1 entera (el NSF tiene toda la RAM de la consola)

.segment "RODATA"
colores:
        .byte $10, $0F, $06, $30, $10, $0F, $16, $02, $10, $1A, $00, $30, $10, $02, $30, $0F
; atributos: filas 12-17 paleta 1 (barras), 18-19 paleta 2 («Auto»), 20-23 paleta 3 (botones), el resto la 0
atributos:
        .byte 24, $00, 8, $55, 8, $A5, 8, $FF, 16, $00, 0
.segment "TEXTOS"
guiones: .byte "--:--"
.segment "RODATA"
bits:    .byte $01, $02, $04, $08, $10, $20
; Canales, en grupos: bit del chip en CAB_CHIP ($80: la consola), registro de nivel ($58xx) y dos letras del primero y
; cuántos son (los siguientes: registro y segunda letra + 1). Orden: la consola, VRC6, VRC7 (solo con el 108.RBF), FDS (109),
; MMC5, N163, 5B.
canales:
        .byte $80, $10, "P1", 2,  $80, $12, "TR", 1,  $80, $13, "NS", 1,  $80, $14, "DM", 1
        .byte $01, $20, "V1", 2,  $01, $22, "VS", 1
        .byte $02, $38, "F1", 6
        .byte $04, $3E, "FD", 1
        .byte $08, $23, "M1", 2,  $08, $25, "MP", 1
        .byte $10, $30, "N1", 8
        .byte $20, $26, "SA", 3
        .byte 0
; Nombres de los chips de expansión (bits 0-5 del byte $7B de la cabecera)
ch_nom: .byte "VRC6", 0, "VRC7", 0, "FDS", 0, "MMC5", 0, "N163", 0, "5B", 0
ch_ini: .byte 0, 5, 10, 14, 19, 24

.segment "FUENTE"

.segment "CABECERA"
        .res 128, 0

.segment "VECTORES"
        .word rti_, reset, rti_
.segment "CODE"
rti_:   rti
