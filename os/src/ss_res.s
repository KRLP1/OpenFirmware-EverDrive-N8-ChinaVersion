; ss_res.s — save states (docs/save-states-diseno.md), parte 2 de 2: instalar al lanzar y el código residente que corre en
; mitad del juego. GPL-3.0-or-later, código propio.
;
; Overlay 5 (segmentos SSOVL2 y, para copiar, SSRES): ss.s (overlay 2) lo encadena al acabar de preparar. `instalar`:
;   1. copia el código residente (SSRES) a la zona de trabajo de la imagen del OS ($D600; la rehace el menú al volver): así
;      puede cambiar el banco de la ventana $6000 mientras corre; y detrás los textos del idioma del menú (ss_textos.py; los que no son en inglés, de EDFC/LANG.BIN);
;   2. invalida la copia sin archivo de la zona B (es de otro lanzamiento).
; (El programa del gancho, la salida y el reg 144 los pone ss.s antes.)
;
; En el juego el motor (v5) lee el mando en las lecturas del propio juego y solo engancha el NMI con acción. Con una de las
; tres combinaciones (segunda lectura seguida)
; entra en el modo SS (mapa del OS, CPLD en 11, el mapper del juego no ve las escrituras, CHR y nametables lineales) y salta a
; ss_entrada. Con la pantalla apagada:
;   - captura el estado de ahora en la zona A (bancos 9-11; sin usar la RAM de la consola hasta tenerla copiada): RAM, OAM,
;     registros (A X Y S, PPU, paleta, APU espiada, 16 bytes del mapper), nametables, CHR-RAM y la PRG-RAM del juego;
;   - acción 1 (guardar): escribe A en la ranura actual del .sst (sin archivo: la copia a la zona B, «solo en memoria»);
;   - acción 2 (cargar): lee la ranura actual a la zona B y la comprueba (firma, versión, juego); sin archivo, B si es de este
;     lanzamiento;
;   - acción 3 (menú): el menú dentro del juego (texto con la fuente del OS: la FPGA la sirve del banco 127 con $43F7 bit 0):
;     guardar en la ranura N, cargar la ranura N, volver al juego, volver al menú del OS (FPGA al modo OS y el vector RESET);
;   - un mensaje de una línea ~0,7 s, espera (hasta 2 s) a que se suelten los botones y restaura entero: la zona B si se cargó (con las escrituras del mapper en el programa de
;     salida) o la A (el mapper no se toca: no vio nada). Al final, sin usar ya la RAM, escribe $2000 y el
;     scroll, espera el NMI siguiente (sin leer $2002: issue #44), escribe $2001, pone S y salta al programa de salida de la M4K: sale del modo SS, las escrituras del mapper, A, X, Y y
;     jmp ($FFFA): el NMI del juego, que acaba con el RTI al punto guardado.
;
; Bloque (= sectores 0-47 de la ranura en el archivo; en la PRG-RAM, banco base + sector / 16; base 9 = A, 5 = B):
;   base   $6000 cabecera (sector 0): +0 "N8ST", +4 versión (2), +5 mapper, +6 byte 8 NES 2.0, +7 cfg (reg 134), +8 CHR de
;                8 KiB (0 = CHR-RAM), +9 PRG de 16 KiB, +10 sesión, +11 1 = la APU espiada vale, +16 A, +17 X, +18 Y, +19 S,
;                +20/+21 t de la PPU, +22 w (bit 7) y x, +23 $2000, +24 $2001, +32 paleta (32), +64 APU $4000-$401F (32,
;                espiada), +96 registros del mapper (16), +112 la copia del espía (144: $4230-$42BF de la M4K;
;                VRC6, VRC7, N163, MMC5 y FDS)
;          $6100 OAM (256)   $6200 RAM de la consola (2 KiB)   $6A00 nametables (2 KiB, las dos páginas de la CIRAM)
;          $7200 ExRAM del MMC5 (1 KiB) o la EEPROM del Bandai (16, 157 y 159: 512 bytes, ss_prog.s); otros: nada
;   base+1 CHR-RAM (8 KiB; en el MMC5, el banco alto de la PRG-RAM, 4-7)   base+2 PRG-RAM del juego (8 KiB, la del banco 0)

        .setcpu "6502"
        .include "os.inc"
        .include "ss.inc"
        .include "textos_ids.inc"

        .import sd_iniciar, sd_leer_sector, sd_escribir_sector
        .importzp sd_lba, sd_ptr, pp, nombre
        .import sector, fat_error
        .import ovl_cargar, prog_poner, prog_exram, prog_fuente
        .import lang_sector, prog_final
        .import idioma_cargado, opc_bits, temas
        .import __SSRES_LOAD__, __SSRES_RUN__, __SSRES_SIZE__

HDR       = $6000
H_REGS    = HDR + 16            ; A, X, Y, S, t, w|x, $2000, $2001 (16), paleta (32), APU (32), mapper (16)
REGS_TAM  = 96
OAMB      = $6100
RAMB      = $6200
NTB       = $6A00
EXB       = $7200               ; la ExRAM del MMC5 (1 KiB)
VAL       = $7E00               ; banco 9 (sector 15 de A, sin uso): el sector 0 de una ranura, para comprobarlo
ESPERA    = 42                  ; fotogramas con el mensaje (~0,7 s)
NT0       = $2000
F_TITULO  = NT0 + 4 * 32 + 3
F_OPC     = NT0 + 8 * 32 + 3    ; las cuatro opciones, cada dos filas (el cursor en la columna 3, el texto en la 5)
F_RANURAS = NT0 + 18 * 32 + 5   ; el estado de las ranuras, una por fila
F_AVISO   = NT0 + 23 * 32 + 3   ; sin archivo
F_AYUDA   = NT0 + 26 * 32 + 2
F_MENSAJE = NT0 + 14 * 32 + 2
CURSOR    = $81                 ; ▶ (fuente.py)
P_ARRIBA  = $08                 ; el mando (A B Select Start Arriba Abajo Izquierda Derecha, bit 7-0)
P_ABAJO   = $04
P_IZQ     = $02
P_DER     = $01
P_A       = $80
P_B       = $40
P_START   = $10

.macro banco b                  ; la ventana $6000 en el banco b (y REG_SEL otra vez en el dato SPI)
        lda     #b
        jsr     poner_banco
.endmacro

.macro banco_a                  ; la ventana $6000 en el banco A (registro)
        ldy     #REG_RAM
        sty     REG_SEL
        sta     REG_DAT
        ldy     #0
        sty     REG_SEL
.endmacro

; ================================================================================================ al lanzar (banco 8, $7000)
        .segment "SSOVL2"
        ovl_cabecera OVL_SS2
        jmp     instalar                ; $7010

        .include "ss_textos.inc"

instalar:
        ; el código residente a la zona de trabajo
        lda     #<__SSRES_LOAD__
        sta     pp
        lda     #>__SSRES_LOAD__
        sta     pp+1
        lda     #<__SSRES_RUN__
        sta     sd_ptr
        lda     #>__SSRES_RUN__
        sta     sd_ptr+1
        ldx     #>(__SSRES_SIZE__ + 255)
        ldy     #0
@c:     lda     (pp),y
        sta     (sd_ptr),y
        iny
        bne     @c
        inc     pp+1
        inc     sd_ptr+1
        dex
        bne     @c
        ; los textos en inglés; con otro idioma en el menú, detrás, los suyos de LANG.BIN
        lda     #<ss_txt_en
        sta     pp
        lda     #>ss_txt_en
        sta     pp+1
        ldy     #0
@t:     lda     (pp),y
        sta     textos,y
        iny
        bne     @t
        inc     pp+1
@t2:    lda     (pp),y
        sta     textos+256,y
        iny
        cpy     #SS_TXT_MAX - 256
        bcc     @t2
        jsr     otro_idioma
        ; los cuatro colores del tema del menú del OS (principal.s: temas; opc_bits bits 2-3)
        lda     opc_bits
        and     #%1100
        tax
        ldy     #0
@tm:    lda     temas,x
        sta     tema,y
        inx
        iny
        cpy     #4
        bne     @tm
        ldx     #0                      ; ¿sin los mensajes de guardar y cargar? (opciones.s)
        lda     OPC_SS_MSJ
        cmp     #1
        bne     :+
        lda     OPC_SS_MSJ + 1
        cmp     #1 + $A5
        bne     :+
        inx
:       stx     sin_msj
        ; la copia de la zona B no vale (es de otro lanzamiento): desde el residente (el overlay corre en el banco 8)
        jsr     r_invalidar
        ; el overlay 4 en el banco 8: ahí se quedan durante el juego los programas de reposición (ss_prog.s). Si no se
        ; puede leer, este lanzamiento va sin save states.
        jmp     r_programas             ; (el programa del gancho, la salida y el reg 144 los pone ss.s, overlay 2)

; Los textos del idioma del menú, si no es el inglés: un sector por idioma en EDFC/LANG.BIN, detrás de los bloques (textos.py). Si no
; se pueden leer, se quedan en inglés.
otro_idioma:
        lda     idioma_cargado
        beq     @r                      ; (0: inglés; $FF: a medio copiar)
        cmp     #IDIOMAS
        bcs     @r
        adc     #LG_SS                  ; (acarreo = 0) su sector
        jsr     lang_sector
        bcs     @mal
        lda     sector                  ; (el primer texto va justo detrás de la tabla: el sector es de verdad el de los textos)
        cmp     #2 * SS_TXT_N
        bne     @r
        ldy     #0
@c:     lda     sector,y
        sta     textos,y
        iny
        bne     @c
@c2:    lda     sector+256,y
        sta     textos+256,y
        iny
        cpy     #SS_TXT_MAX - 256
        bcc     @c2
@r:     rts
@mal:   lda     #0                      ; (que no quede como un error de la tarjeta)
        sta     fat_error
        rts

; ================================================================================================ residente ($D600)
        .segment "SSRES"

r_invalidar:
        banco   B_B
        sta     HDR
        jsr     r_banco8
        rts

        .export r_banco8, poner_banco, copiar, cp_db, cp_dp
; La ventana en el banco 8, el de SS_REG y ss_prog.s. En las ROM grandes las paradas usan ese banco: prog_final (ss_prog.s) lo
; copia al lanzar al 4 y cambia aquí el número.
r_banco8:
        lda     #8
poner_banco:                            ; la ventana $6000 en el banco A (X e Y no cambian; A = 0)
        pha
        lda     #REG_RAM
        sta     REG_SEL
        pla
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
        rts

r_programas:                            ; (en el residente: pisa el overlay 5, desde donde se llama)
        lda     #OVL_SS
        jsr     ovl_cargar
        bcs     :+
        jmp     prog_final              ; los glifos altos de los textos del idioma y el banco 4 (ss_prog.s)
:       lda     #149                    ; (en los RBF sin paradas, el mismo que el 144)
        sta     REG_SEL
        lda     #0
        sta     REG_DAT
        sta     REG_SEL
        rts

; Z = 1: mapper con la RAM grande (MMC5, FDS, 176, 30, 28 y 96): ranuras de 96 sectores, con los bancos 1-3 de la PRG-RAM detrás. (Los
; tres últimos no tienen PRG-RAM: por ahí pasan los otros 24 KiB de su CHR-RAM, chr_extra.)
es_grande:
        jsr     es_chr32
        beq     :+
        cmp     #5
        beq     :+
        cmp     #176
        beq     :+
        cmp     #254
:       rts

; Z = 1: mapper con 32 KiB de CHR-RAM. Deja A = el mapper.
es_chr32:
        lda     r_reg+9
        cmp     #30
        beq     :+
        cmp     #28
        beq     :+
        cmp     #96
:       rts

; ---- entrada desde el programa del gancho: modo SS, la pila del juego con el NMI dentro, X e Y en la M4K, A en $43F0
ss_entrada:
        .export ss_entrada
        tsx
        stx     SS_S
        lda     #0
        sta     PPUCTRL                 ; sin NMI
        sta     PPUMASK                 ; pantalla apagada
        sta     APU_EST                 ; sin sonido: el NMI del juego (su música) no corre mientras tanto y la última nota
                                        ; se quedaría sonando fija (el espía no ve esta escritura: estamos en el modo SS)
        bit     PPUSTATUS               ; w = 0: el juego puede estar a mitad de un par $2005/$2006 (Battletoads); si no, la
                                        ; primera escritura de $2006 haría de segunda y todo se leería corrido (el espía
                                        ; guardó w y la salida lo repone)
        lda     #REG_RAM                ; (sin RAM: solo A y X) la OAM y la RAM a la zona A
        sta     REG_SEL
        lda     #B_A
        sta     REG_DAT
        ldx     #0
@oam:   stx     $2003
        lda     $2004
        sta     OAMB,x
        inx
        bne     @oam
@ram:   lda     a:$0000,x
        sta     RAMB,x
        lda     $0100,x
        sta     RAMB+$100,x
        lda     $0200,x
        sta     RAMB+$200,x
        lda     $0300,x
        sta     RAMB+$300,x
        lda     $0400,x
        sta     RAMB+$400,x
        lda     $0500,x
        sta     RAMB+$500,x
        lda     $0600,x
        sta     RAMB+$600,x
        lda     $0700,x
        sta     RAMB+$700,x
        inx
        bne     @ram
        lda     #0
        sta     REG_SEL
        ldx     #$FF                    ; desde aquí la RAM de la consola es nuestra
        txs
        jsr     leer_reg
        lda     SS_ACCION               ; (antes de capturar: el programa que saca la ExRAM del MMC5 sale del modo SS y la borra)
        sta     msg
        jsr     capturar
        lda     msg
        cmp     #2
        beq     @cargar
        bcs     @menu
        jsr     guardar
        jmp     mensaje_a
@cargar:
        jsr     cargar
        jmp     mensaje_x
@menu:  jmp     menu

; ---- la captura: el estado de ahora en la zona A (la OAM y la RAM ya están)
capturar:
        lda     #0
        sta     pon_mapa
        banco   B_A
        bit     SS_OAM+1                ; fase 3: la OAM de la página de su última DMA (en la RAM ya copiada): $2004 no se
        bpl     @sin_oam                ; puede leer antes de la PPU G (Famicom antigua, clónicas)
        lda     SS_OAM
        cmp     #$20                    ; (solo si la página es de la RAM de la consola)
        bcs     @sin_oam
        and     #7
        clc
        adc     #>RAMB
        sta     pp+1
        lda     #0
        sta     pp
        tay
@oc:    lda     (pp),y
        sta     OAMB,y
        iny
        bne     @oc
@sin_oam:
        lda     #0                      ; la cabecera, sin firma hasta el final
        ldx     #15
@c:     sta     HDR,x
        dex
        bpl     @c
        lda     #VERSION
        sta     HDR+4
        ldx     #5
@m:     lda     r_reg+9,x               ; mapper, byte 8, cfg, CHR, PRG, sesión
        sta     HDR+5,x
        dex
        bpl     @m
        lda     r_reg+15                ; ¿la APU espiada vale?
        sta     HDR+11
        ldx     #3                      ; A, X, Y, S
@cpu:   lda     SS_A,x
        sta     H_REGS,x
        dex
        bpl     @cpu
        ldx     #4                      ; t, w|x, $2000, $2001
@ppu:   lda     SS_PPU,x
        sta     H_REGS+4,x
        dex
        bpl     @ppu
        ldx     #31
@apu:   lda     SS_APU,x                ; (sus ocho últimos, $43D8-$43DF, son los bytes 8-15 del mapper: no importa)
        sta     H_REGS+48,x
        dex
        bpl     @apu
        ldx     #SS_COPIA_N             ; la copia del espía (la FPGA la llena con las escrituras del juego)
@snd:   lda     SS_COPIA - 1,x
        sta     HDR+112 - 1,x
        dex
        bne     @snd
        ldx     #7
@map:   lda     SS_MAP,x
        sta     H_REGS+80,x
        lda     SS_MAP2,x
        sta     H_REGS+88,x
        dex
        bpl     @map
        lda     #$3F
        sta     PPUADDR
        lda     #$00
        sta     PPUADDR
        ldx     #0
@pal:   lda     PPUDATA                 ; (la paleta se lee sin el búfer de $2007)
        sta     H_REGS+16,x
        lda     SS_PAL,x                ; fase 3: mejor la copia que lleva la FPGA de lo que escribió el juego ($FF = nada):
        bmi     :+                      ; la PPU E de la Famicom y las clónicas no siempre devuelven bien la paleta
        sta     H_REGS+16,x
:       inx
        cpx     #32
        bne     @pal
        ; la PRG-RAM del juego: banco 0 -> A + 2
        lda     #B_A + 2
        sta     cp_db
        lda     #$60
        sta     cp_dp
        lda     #0
        ldx     #$60
        ldy     #32
        jsr     copiar
        ; las nametables (las dos páginas: el modo SS las ve lineales en $2000-$27FF) y la CHR-RAM (lineal)
        banco   B_A
        lda     #$20
        ldx     #>NTB
        ldy     #8
        jsr     vram_leer
        lda     #B_A + 2
        clc
        jsr     nt_extra
        jsr     hay_chr_ram
        bne     @sin_chr
        banco   B_A + 1
        lda     #$00
        ldx     #$60
        ldy     #32
        jsr     vram_leer
@sin_chr:
        jsr     r_banco8                       ; la memoria del cartucho (la ExRAM del MMC5, la EEPROM del Bandai), por la RAM de la
        jsr     prog_exram              ; consola (ya copiada), a los sectores 9 y 10 (en los demás mappers no significan nada)
        banco   B_A
        ldx     #0
@ex:    lda     $0300,x
        sta     EXB,x
        lda     $0400,x
        sta     EXB+$100,x
        lda     $0500,x
        sta     EXB+$200,x
        lda     $0600,x
        sta     EXB+$300,x
        inx
        bne     @ex
        jsr     con_b_alto
        bne     @sin_ex
        lda     #B_A + 1                ; y en el MMC5 el banco alto de la PRG-RAM (el segundo chip de las ETROM: Uncharted Waters) al sitio de
        sta     cp_db                   ; la CHR-RAM, que con el MMC5 no hay (ss.s; con 512 KiB de CHR-ROM va ahí la prestada)
        lda     #$60
        sta     cp_dp
        lda     #<(SS_COPIA + $23)      ; $5113
        sta     pp
        lda     #>(SS_COPIA + $23)
        sta     pp+1
        jsr     banco_alto
        ldx     #$60
        ldy     #32
        jsr     copiar
@sin_ex:
        banco   B_A
        ldx     #3
@f:     lda     firma_bloque,x
        sta     HDR,x
        dex
        bpl     @f
        rts

; ---- guardar la zona A en la ranura actual (r_reg+16). Deja el mensaje en msg/msg_n.
guardar:
        lda     r_reg+16
        sta     msg_n
        lda     r_reg+4                 ; ¿hay archivo?
        bne     :+
        jsr     es_grande               ; (la RAM grande no cabe en la zona B)
        beq     @err
        bne     @solo_ram
:
        clc
        jsr     chr_extra
        lda     #B_A
        sta     area
        jsr     sd_iniciar
        bcs     @err
        ldx     #0
@e:     stx     s_i
        jsr     sector_ptr
        jsr     sd_escribir_sector
        bcs     @err
        ldx     s_i
        inx
        cpx     #SECTORES
        bne     :+
        jsr     es_grande               ; detrás, los bancos 1-3 (sector 48 = 3 x 16: banco 3 + $FE = 1)
        bne     @hecho
        ldx     #$FE
        stx     area
        ldx     #SECTORES
:       cpx     #SECT_GRANDE
        bne     @e
@hecho: lda     #ST_GUARDADO
        bne     @msg
@err:   lda     #ST_ERROR_SD
        ldx     #$FF
        stx     msg_n
        bne     @msg
@solo_ram:                              ; la zona A a la B: 24 KiB
        lda     #B_A
        ldx     #B_B
        jsr     copiar_zona
        lda     #$FF
        sta     msg_n
        lda     #ST_SOLO_RAM
@msg:   sta     msg
        rts

; Una zona entera (24 KiB) del banco A al banco X.
copiar_zona:
        sta     cp_sb2
        stx     cp_db
        ldy     #3
        sty     cp_z
@b:     lda     #$60
        sta     cp_dp
        lda     cp_sb2
        ldx     #$60
        ldy     #32
        jsr     copiar
        inc     cp_sb2
        inc     cp_db
        dec     cp_z
        bne     @b
        rts

; Z = 1: MMC5 con su banco alto en el bloque. Con 512 KiB de CHR-ROM no: ese sitio es de la CHR prestada. El único juego comercial así, Metal
; Slader Glory, solo tiene los 8 KiB del banco 0 (medido en Mesen2: nunca pone RAM en $8000-$DFFF y $5113 es siempre $80).
con_b_alto:
        lda     r_reg+12
        cmp     #64
        beq     @no
        lda     r_reg+9
        cmp     #5
        rts
@no:    lsr                             ; (64 / 2: Z = 0)
        rts

; MMC5: el banco alto (4-7) de la PRG-RAM que el juego tiene puesto, según $5113-$5116 (en pp: la copia del espía o la del
; bloque). En las placas ETROM es el segundo chip, de 8 KiB, repetido del 4 al 7: Uncharted Waters usa el 5. Si no hay, el 4.
banco_alto:
        ldy     #0
@b:     lda     (pp),y
        tax
        and     #4
        beq     @no
        cpy     #0                      ; ($5113 es siempre RAM; $5114-$5116, solo con el bit 7 a 0)
        beq     @si
        txa
        bpl     @si
@no:    iny
        cpy     #4
        bne     @b
        lda     #4
        rts
@si:    txa
        and     #7
        rts

; ---- cargar la ranura actual a la zona B. Deja el mensaje y area = la zona que se restaura (B si se cargó; si no, A).
cargar:
        lda     r_reg+16
        sta     msg_n
        lda     #B_A
        sta     area_rest
        lda     r_reg+4
        bne     @archivo
        jsr     es_grande
        bne     :+
        jmp     @err
:       jmp     @sin_archivo
@archivo:       jsr     sd_iniciar
        bcs     @err
        lda     #B_B
        sta     area
        ldx     #0                      ; el sector 0: ¿un bloque de este juego?
        jsr     sector_ptr
        jsr     sd_leer_sector
        bcs     @err
        lda     #B_B
        jsr     bloque_vale
        bcs     @vacia
        ldx     #1
@l:     stx     s_i
        jsr     sector_ptr
        jsr     sd_leer_sector
        bcs     @err
        ldx     s_i
        inx
        cpx     #SECTORES
        bne     @l
        jsr     es_grande               ; los bancos 1-3: primero, todos al 4 (restaurar lo repone), para ver que se leen; luego, a su sitio
        bne     @cargado
        lda     r_banco8 + 1            ; (en una ROM grande, la 117, el 4 es el del residente (r_banco8 = 4) y va el 6: con 64 en
        lsr                             ; r_reg+12 ese sitio de la zona B no se usa)
        ora     #4
        jsr     leer_bancos
        bcs     @err
        lda     #0
        jsr     leer_bancos
        bcs     @err
        jsr     con_b_alto              ; MMC5: la zona B (bancos 5-7) es también el segundo chip del juego: se restaura desde la A
        bne     @cargado
        lda     #B_B
        ldx     #B_A
        jsr     copiar_zona
        ldx     #B_A
        lda     #ST_CARGADO
        bne     @bien_a
@cargado:
        lda     #ST_CARGADO
@bien:  ldx     #B_B
@bien_a:
        stx     area_rest
        sta     msg
        inc     pon_mapa
        rts
@vacia: lda     #ST_NADA
        sta     msg
        rts
@err:   banco   B_B                     ; a medias: B no vale (banco deja A = 0)
        sta     HDR
        lda     #$FF
        sta     msg_n
        lda     #ST_ERROR_SD
        sta     msg
        rts
@sin_archivo:                           ; la copia de la zona B: de este juego y de esta sesión
        lda     #$FF
        sta     msg_n
        lda     #B_B
        jsr     bloque_vale
        bcs     @nada
        banco   B_B
        lda     HDR+10
        cmp     r_reg+14
        bne     @nada
        lda     #ST_DE_RAM
        bne     @bien
@nada:  lda     #ST_NADA_RAM
        sta     msg
        rts

; Los sectores 48-95 de la ranura a los bancos 1-3 (A = 0) o todos al banco A. Acarreo = 1: error.
leer_bancos:
        sta     m_i
        lda     #$FE
        sta     area
        ldx     #SECTORES
@l:     stx     s_i
        jsr     sector_ptr
        lda     m_i
        beq     :+
        banco_a
:       jsr     sd_leer_sector
        bcs     @r
        ldx     s_i
        inx
        cpx     #SECT_GRANDE
        bcc     @l
        clc
@r:     rts

; A = banco de una cabecera en $6000 (VAL con A = $80 + 9: en $7E00 del banco 9). Acarreo = 0 si es un bloque de la versión 2
; de este juego (firma, mapper, byte 8, cfg, CHR y PRG). Deja la ventana en ese banco.
bloque_vale:
        ldx     #>HDR
        cmp     #$80
        bcc     :+
        and     #$7F
        ldx     #>VAL
:       stx     pp+1
        banco_a
        lda     #0
        sta     pp
        ldy     #3
@f:     lda     (pp),y
        cmp     firma_bloque,y
        bne     @no
        dey
        bpl     @f
        ldy     #4
        lda     (pp),y
        cmp     #VERSION
        bne     @no
        ldy     #5
@m:     lda     (pp),y
        cmp     r_reg+4,y               ; (+5..+9 = r_reg+9..+13: mapper, byte 8, cfg, CHR, PRG)
        bne     @no
        iny
        cpy     #10
        bne     @m
        clc
        rts
@no:    sec
        rts

; SS_REG (banco 8) a r_reg y la ventana en el banco 8.
leer_reg:
        jsr     r_banco8
        ldx     #SS_REG_TAM - 1
@c:     lda     SS_REG,x
        sta     r_reg,x
        dex
        bpl     @c
        rts

; Sector X del bloque de la ranura r_reg+16 en la zona `area`: sd_lba = primer sector del archivo + ranura x 48 + X, la ventana
; en area + X / 16 y sd_ptr = $6000 + (X mod 16) x 512.
sector_ptr:
        stx     s_x
        lda     r_reg+16
        asl
        asl
        asl
        asl                             ; ranura x 16
        sta     s_t
        asl                             ; x 32
        adc     s_t                     ; x 48 (acarreo = 0: como mucho 3 x 48 = 144)
        sta     s_t
        jsr     es_grande
        bne     :+
        asl     s_t                     ; x 96 (como mucho, la ranura 1)
:       lda     s_t
        clc
        adc     s_x
        sta     s_t                     ; (hasta 144 + 47 = 191: un byte)
        clc
        adc     r_reg+5
        sta     sd_lba
        lda     r_reg+6
        adc     #0
        sta     sd_lba+1
        lda     r_reg+7
        adc     #0
        sta     sd_lba+2
        lda     r_reg+8
        adc     #0
        sta     sd_lba+3
        lda     s_x
        lsr
        lsr
        lsr
        lsr
        clc
        adc     area
        banco_a
        sty     sd_ptr                  ; (Y = 0)
        lda     s_x
        and     #$0F
        asl
        adc     #$60                    ; (acarreo = 0)
        sta     sd_ptr+1
        rts

; Copia Y páginas del banco A desde la página X al banco cp_db desde la página cp_dp (por el búfer de la imagen).
copiar:
        sta     cp_sb
        stx     cp_sp
        sty     cp_n
@p:     lda     #REG_RAM
        sta     REG_SEL
        lda     cp_sb
        sta     REG_DAT
        lda     cp_sp
        sta     @lee+2
        ldx     #0
@lee:   lda     $6000,x
        sta     bufer,x
        inx
        bne     @lee
        lda     cp_db
        sta     REG_DAT
        lda     cp_dp
        sta     @dst+2
@esc:   lda     bufer,x
@dst:   sta     $6000,x
        inx
        bne     @esc
        lda     #0
        sta     REG_SEL
        inc     cp_sp
        inc     cp_dp
        dec     cp_n
        bne     @p
        rts

; De la PPU (desde la dirección A x 256) a la ventana (página X), Y páginas. La pantalla está apagada.
vram_leer:
        stx     @st+2
        sta     PPUADDR
        lda     #0
        sta     PPUADDR
        lda     PPUDATA                 ; (la primera lectura es la del búfer)
        ldx     #0
@esc:   lda     PPUDATA
@st:    sta     $6000,x
        inx
        bne     @esc
        inc     @st+2
        dey
        bne     @esc
        rts

; De la ventana (página X) a la PPU (desde la dirección A x 256), Y páginas.
vram_escribir:
        stx     @lee+2
        sta     PPUADDR
        lda     #0
        sta     PPUADDR
        ldx     #0
@lee:   lda     $6000,x
        sta     PPUDATA
        inx
        bne     @lee
        inc     @lee+2
        dey
        bne     @lee
        rts

; ================================================================ texto (con la vista de la fuente)
; La pantalla en negro con texto: nametable 0 en blanco (tile $20, atributos 0), paleta negro/blanco. Pantalla apagada.
pantalla_limpia:
        jsr     r_banco8                       ; con 512 KiB de CHR-ROM, la fuente, en su CHR (ya capturada; restaurar la repone)
        jsr     prog_fuente
        lda     #>NT0
        sta     PPUADDR
        lda     #<NT0
        sta     PPUADDR
        lda     #' '
        ldx     #0
        ldy     #4
@n:     sta     PPUDATA                 ; 1024 bytes: los atributos ($23C0-$23FF) se ponen luego a 0
        inx
        bne     @n
        dey
        bne     @n
        lda     #$23
        sta     PPUADDR
        lda     #$C0
        sta     PPUADDR
        lda     #0
        ldx     #64
@a:     sta     PPUDATA
        dex
        bne     @a
        lda     #$3F                    ; las paletas del fondo con el tema del OS (la fuente es de color 1): 0 el texto,
        sta     PPUADDR                 ; 1 el color de la fila elegida, 2 el de la línea de información, 3 el texto
        lda     #$00
        sta     PPUADDR
        ldx     #0
@p:     lda     tema
        sta     PPUDATA
        ldy     pal_col,x
        lda     tema,y
        sta     PPUDATA
        sta     PPUDATA
        sta     PPUDATA
        inx
        cpx     #4
        bne     @p
        rts
pal_col: .byte  1, 2, 3, 1

; Dirección de la PPU: A = alto, X = bajo.
ppu_en:
        sta     PPUADDR
        stx     PPUADDR
        rts

; Escribe el texto A (ST_*) donde esté la PPU.
texto:
        tax
        lda     textos,x
        clc
        adc     #<textos
        sta     pp
        lda     textos+1,x
        adc     #>textos
        sta     pp+1
        ldy     #0
@c:     lda     (pp),y
        beq     @f
        sta     PPUDATA
        iny
        bne     @c
@f:     rts

; El texto A y, si msg_n < 4, la cifra msg_n + 1 detrás.
texto_n:
        jsr     texto
        lda     msg_n
        cmp     #4
        bcs     :+
        adc     #'1'
        sta     PPUDATA
:       rts

; Encender la pantalla con la vista de la fuente (scroll a 0, nametable 0, fondo sí, sprites no) y apagarla.
encender:
        jsr     prestada
        bne     :+
        lda     #1
:       sta     SS_CTL
        bit     PPUSTATUS
:       bit     PPUSTATUS               ; en el VBlank
        bpl     :-
        lda     #0
        sta     PPUCTRL
        sta     PPUADDR
        sta     PPUADDR
        sta     PPUSCROLL
        sta     PPUSCROLL
        lda     #$0A
        sta     PPUMASK
        rts
apagar:
        bit     PPUSTATUS
:       bit     PPUSTATUS
        bpl     :-
        lda     #0
        sta     PPUMASK
        jsr     prestada                ; (la CHR prestada sigue así hasta reponerla)
        sta     SS_CTL
        rts

; Antes de volver al juego, hasta 2 s esperando a que se suelten los botones: si no, el juego ve el Start o el Select de
; la combinación o del menú y abre su pausa (Cobra Command acababa en su menú de Select al cargar, issue #32).
soltar:
        lda     #120
        sta     espera
@s:     jsr     leer_mando
        beq     @f
        jsr     fotograma
        dec     espera
        bne     @s
@f:     rts

; Un fotograma: espera el VBlank (la bandera de $2002).
fotograma:
:       bit     PPUSTATUS
        bpl     :-
        rts

; ---- el mensaje (msg, msg_n) ~0,7 s y la restauración: mensaje_a restaura la zona A; mensaje_x, la de area_rest.
mensaje_a:
        lda     #B_A
        sta     area_rest
mensaje_x:
        lda     sin_msj                 ; sin mensajes (Opciones): «Guardado» y «Cargado» no salen; los errores y avisos, sí
        beq     @sale
        lda     msg
        cmp     #ST_GUARDADO
        beq     @nada
        cmp     #ST_CARGADO
        bne     @sale
@nada:  jmp     restaurar
@sale:  jsr     pantalla_limpia
        lda     #>F_MENSAJE
        ldx     #<F_MENSAJE
        jsr     ppu_en
        lda     msg
        jsr     texto_n
        jsr     encender
        ldx     #ESPERA
@e:     jsr     fotograma
        dex
        bne     @e
        jsr     apagar
        jmp     restaurar

; ================================================================ el menú dentro del juego
menu:
        lda     #0
        sta     m_sel
        jsr     ocupadas
        jsr     pantalla_limpia
        lda     #>F_TITULO
        ldx     #<F_TITULO
        jsr     ppu_en
        lda     #ST_TITULO
        jsr     texto
        lda     #$23                    ; el título (filas 4-5: mitad de arriba de la fila de atributos 1) en la paleta 2
        ldx     #$C8
        jsr     ppu_en
        lda     #$0A
        ldx     #8
:       sta     PPUDATA
        dex
        bne     :-
        ldx     #0                      ; las cuatro opciones
@o:     stx     m_i
        lda     opc_lo,x                ; (el texto en la columna 5: dos más que el cursor)
        clc
        adc     #2
        tay
        lda     opc_hi,x
        adc     #0
        sta     PPUADDR
        sty     PPUADDR
        lda     opc_txt,x
        jsr     texto
        ldx     m_i
        inx
        cpx     #4
        bne     @o
        jsr     cifras
        lda     #0                      ; el estado de las ranuras
        sta     m_i
@r:     lda     m_i
        cmp     r_reg+17
        bcs     @r_fin
        asl
        asl
        asl
        asl
        asl                             ; x 32: una fila
        adc     #<F_RANURAS
        tax
        lda     #>F_RANURAS
        adc     #0
        jsr     ppu_en
        lda     #ST_RANURA
        jsr     texto
        lda     m_i
        clc
        adc     #'1'
        sta     PPUDATA
        ldx     m_i
        lda     m_ocup,x
        beq     :+
        lda     #ST_OCUPADA
        bne     :++
:       lda     #ST_VACIA
:       jsr     texto
        inc     m_i
        bne     @r
@r_fin: lda     r_reg+4
        bne     :+
        lda     #>F_AVISO
        ldx     #<F_AVISO
        jsr     ppu_en
        lda     #ST_SIN_SD
        jsr     texto
:       lda     #>F_AYUDA
        ldx     #<F_AYUDA
        jsr     ppu_en
        lda     #ST_AYUDA
        jsr     texto
        jsr     cursores
        jsr     leer_mando              ; lo que se mantiene al entrar no cuenta como pulsado
        sta     m_antes
        jsr     encender
@bucle: jsr     fotograma
        jsr     cursores                ; (en el VBlank: unas pocas escrituras)
        jsr     cifras
        lda     #0
        sta     PPUADDR
        sta     PPUADDR
        sta     PPUSCROLL
        sta     PPUSCROLL
        jsr     leer_mando
        tax
        eor     m_antes
        stx     m_antes
        and     m_antes                 ; lo pulsado de nuevo
        beq     @bucle
        sta     m_nuevo
        and     #P_ARRIBA
        beq     :+
        dec     m_sel
:       lda     m_nuevo
        and     #P_ABAJO
        beq     :+
        inc     m_sel
:       lda     m_sel
        and     #3
        sta     m_sel
        lda     m_nuevo
        and     #P_IZQ
        beq     :+
        dec     r_reg+16
        bpl     :+
        ldx     r_reg+17
        dex
        stx     r_reg+16
:       lda     m_nuevo
        and     #P_DER
        beq     :+
        inc     r_reg+16
        lda     r_reg+16
        cmp     r_reg+17
        bcc     :+
        lda     #0
        sta     r_reg+16
:       lda     m_nuevo
        and     #P_B | P_START
        bne     @juego
        lda     m_nuevo
        and     #P_A
        beq     @bucle
        lda     m_sel
        beq     @guardar
        cmp     #2
        beq     @juego
        bcs     @al_os
        jsr     apagar                  ; cargar
        jsr     poner_ranura
        jsr     cargar
        jmp     mensaje_x
@guardar:
        jsr     apagar
        jsr     poner_ranura
        jsr     guardar
        jmp     mensaje_a
@juego: jsr     apagar
        jsr     poner_ranura
        lda     #B_A
        sta     area_rest
        jmp     restaurar
@al_os: jsr     apagar
        jsr     poner_ranura
        lda     #$80                    ; la FPGA vuelve al modo OS (como el RESET largo): el OS entra por su RESET
        sta     SS_CTL                  ; (VUELTA: guarda la partida de la PRG-RAM, que no se ha tocado)
        jmp     ($FFFC)

opc_txt: .byte  ST_GUARDAR, ST_CARGAR, ST_JUEGO, ST_MENU_OS
opc_lo:  .byte  <(F_OPC), <(F_OPC + 64), <(F_OPC + 128), <(F_OPC + 192)
opc_hi:  .byte  >(F_OPC), >(F_OPC + 64), >(F_OPC + 128), >(F_OPC + 192)

; La ranura actual a SS_REG+16 (banco 8: la siguen las teclas rápidas hasta el próximo lanzamiento).
poner_ranura:
        jsr     r_banco8
        lda     r_reg+16
        sta     SS_REG+16
        rts

; El cursor (▶ o espacio) delante de cada opción, y la opción elegida en la paleta 1 (el color de la fila elegida del OS):
; las opciones van en las filas 8, 10, 12 y 14 = mitades de arriba y de abajo de las filas de atributos 2 y 3.
cursores:
        lda     #$23
        ldx     #$D0
        jsr     ppu_en
        ldy     #0                      ; fila de atributos 2 (opciones 0 y 1) y 3 (2 y 3)
@f:     lda     #0
        cpy     m_sel
        bne     :+
        lda     #$05                    ; mitad de arriba
:       sta     m_i
        iny
        cpy     m_sel
        bne     :+
        lda     #$50                    ; mitad de abajo
        sta     m_i
:       iny
        lda     m_i
        ldx     #8
:       sta     PPUDATA
        dex
        bne     :-
        cpy     #4
        bne     @f
        ldx     #0
@c:     stx     m_i
        lda     opc_hi,x
        pha
        lda     opc_lo,x
        tax
        pla
        jsr     ppu_en
        ldx     m_i
        lda     #' '
        cpx     m_sel
        bne     :+
        lda     #CURSOR
:       sta     PPUDATA
        inx
        cpx     #4
        bne     @c
        rts

; La ranura actual al final de «Guardar en la ranura ◀N▶» y «Cargar la ranura ◀N▶»; sin flechas si solo hay una.
cifras:
        ldx     #0
@c:     stx     m_i
        lda     opc_txt,x
        tax
        lda     textos,x                ; el final del texto: su desplazamiento + su largo
        clc
        adc     #<textos
        sta     pp
        lda     textos+1,x
        adc     #>textos
        sta     pp+1
        ldy     #0
:       lda     (pp),y
        beq     :+
        iny
        bne     :-
:       tya
        clc
        adc     #2                      ; (el texto empieza en la columna 5)
        ldx     m_i
        adc     opc_lo,x
        tay
        lda     opc_hi,x
        adc     #0
        sta     PPUADDR
        sty     PPUADDR
        ldx     r_reg+17
        dex                             ; X = 0: una sola ranura
        beq     :+
        lda     #C_IZQ
        sta     PPUDATA
:       lda     r_reg+16
        clc
        adc     #'1'
        sta     PPUDATA
        txa
        beq     :+
        lda     #CURSOR
        sta     PPUDATA
:       ldx     m_i
        inx
        cpx     #2
        bne     @c
        rts

; Las ranuras ocupadas (m_ocup, 1 = un bloque de este juego): lee el sector 0 de cada una a VAL (banco 9, $7E00). Sin archivo,
; una «ranura» (la copia de la zona B, si es de esta sesión).
ocupadas:
        ldx     #3
        lda     #0
:       sta     m_ocup,x
        dex
        bpl     :-
        lda     r_reg+4
        bne     @sd
        lda     #B_B
        jsr     bloque_vale
        bcs     @fin
        banco   B_B
        lda     HDR+10
        cmp     r_reg+14
        bne     @fin
        inc     m_ocup
@fin:   rts
@sd:    jsr     sd_iniciar
        bcs     @fin
        lda     r_reg+16
        pha
        lda     #0
        sta     m_i
@r:     lda     m_i
        cmp     r_reg+17
        bcs     @r_fin
        sta     r_reg+16
        lda     #B_A
        sta     area
        ldx     #0
        jsr     sector_ptr
        lda     #<VAL
        sta     sd_ptr
        lda     #>VAL
        sta     sd_ptr+1
        banco   B_A
        jsr     sd_leer_sector
        bcs     :+
        lda     #$80 + B_A
        jsr     bloque_vale
        bcs     :+
        ldx     m_i
        inc     m_ocup,x
:       inc     m_i
        bne     @r
@r_fin: pla
        sta     r_reg+16
        rts

; El mando 1 en A (A B Select Start Arriba Abajo Izquierda Derecha, bit 7-0; bits 0 y 1 de cada lectura: también el mando
; de expansión de la Famicom).
leer_mando:
        lda     #1
        sta     MANDO1
        lsr
        sta     MANDO1
        ldx     #8
@b:     lda     MANDO1
        and     #3
        cmp     #1                      ; acarreo = el botón
        rol     m_pad
        dex
        bne     @b
        lda     m_pad
        rts

; ¿Hay CHR que guardar? Z = 1 si la cabecera no trae CHR-ROM; si el mapper tiene las dos (el TQROM, el 77, y desde la fase 6b los
; Waixing, el 165 y el 176: la FPGA enseña su RAM en el modo SS; el 51 solo lleva CHR-RAM, diga lo que diga la cabecera: mapper_latch.v);
; o si trae 512 KiB de CHR-ROM: sus primeros 8 KiB dejan sitio a la fuente (prestada).
hay_chr_ram:
        lda     r_reg+12
        beq     @si
        cmp     #64
        beq     @si
        lda     r_reg+9
        ldx     #con_chr_fin - con_chr
@m:     cmp     con_chr - 1,x
        beq     @si
        dex
        bne     @m
        inx                             ; (Z = 0)
@si:    rts
con_chr: .byte  119, 51, 77, 74, 165, 191, 192, 194, 195, 199, 176
con_chr_fin:

; Juegos con 512 KiB de CHR-ROM: ocupan el banco 127, el de la fuente. La fuente va entonces en sus primeros 8 KiB, que capturar guarda
; en la zona A y restaurar repone. A = 8 (el bit 3 de SS_CTL: la CHR se puede escribir y un RESET va al menú del OS, que carga
; el juego otra vez) y Z = 0; en los demás, A = 0 y Z = 1.
prestada:
        lda     r_reg+12                ; (0-64 bancos de 8 KiB: ss.s)
        lsr
        lsr
        lsr
        and     #%00001000
        rts

; 30 y 77: las otras dos nametables de las 4 pantallas ($2800-$2FFF; sin ellas, un espejo) en el tercer banco de la zona, el de
; la PRG-RAM, que estos dos no tienen. En el 13 van ahí los otros 8 KiB de su CHR-RAM. A = ese banco, acarreo = 0 leer de la PPU, 1 escribir.
nt_extra:
        rol     s_x                     ; (bit 0 = el sentido)
        ldx     r_reg+9
        cpx     #30
        beq     :+
        cpx     #77
        beq     :+
        cpx     #13
        bne     vram_nada
        jsr     poner_banco
        ldx     #2                      ; (el banco 1)
        stx     SS_CTL
        ldy     #32                     ; (A = 0: desde $0000)
        jsr     vram_mover
        stx     SS_CTL                  ; (X = 0)
        rts
:       jsr     poner_banco
        lda     #$28
        ldy     #8
; Entre la ventana ($6000) y la PPU (desde A x 256), Y páginas, en el sentido del bit 0 de s_x.
vram_mover:
        pha
        lda     s_x
        lsr
        pla
        ldx     #$60
        bcs     :+
        jmp     vram_leer
:       jmp     vram_escribir

; 30, 28 y 96: los bancos de 8 KiB 1-3 de su CHR-RAM, de la PPU a los bancos 1-3 de la PRG-RAM (acarreo = 0) o al revés (1).
chr_extra:
        rol     s_x
        jsr     es_chr32
        bne     vram_nada
        ldx     #3
@b:     stx     s_i
        txa
        jsr     poner_banco
        lda     s_i
        asl
        sta     SS_CTL                  ; el banco que enseña la FPGA
        lda     #0
        ldy     #32
        jsr     vram_mover
        ldx     s_i
        dex
        bne     @b
        stx     SS_CTL
vram_nada:
        rts

; ================================================================ restaurar
; Restaura entera la zona area_rest (A: el estado de ahora; B: lo cargado, con las escrituras del mapper): nametables,
; CHR-RAM, PRG-RAM, paleta, OAM, APU, RAM y lo demás; al final, el programa de salida.
restaurar:
        jsr     soltar
        lda     area_rest
        banco_a
        ldy     #REGS_TAM - 1
@o:     lda     H_REGS,y
        sta     obj,y
        dey
        bpl     @o
        lda     HDR+11
        sta     apu_ok
        lda     area_rest
        banco_a
        lda     #$20
        ldx     #>NTB
        ldy     #8
        jsr     vram_escribir
        lda     area_rest
        clc
        adc     #2
        sec
        jsr     nt_extra
        lda     pon_mapa                ; (los bancos 1-3 solo valen tras cargar; el resto del juego no se ha tocado)
        lsr
        bcc     :+
        jsr     chr_extra
:       jsr     hay_chr_ram
        bne     @chr_rom
        jsr     prestada                ; (la prestada, siempre la de este juego: la zona A)
        beq     :+
        lda     #B_A
        bne     :++
:       lda     area_rest
:       clc
        adc     #1
        banco_a
        lda     #$00
        ldx     #$60
        ldy     #32
        jsr     vram_escribir
@chr_rom:
        jsr     con_b_alto              ; MMC5: area + 1 -> el banco alto de la PRG-RAM (siempre: cargar lo ha podido pisar)
        bne     @sin_b4
        lda     area_rest
        banco_a
        lda     #<(HDR + 112 + $23)     ; $5113 en la copia del bloque
        sta     pp
        lda     #>(HDR + 112 + $23)
        sta     pp+1
        jsr     banco_alto
        sta     cp_db
        lda     #$60
        sta     cp_dp
        lda     area_rest
        clc
        adc     #1
        ldx     #$60
        ldy     #32
        jsr     copiar
@sin_b4:
        lda     #0                      ; la PRG-RAM: area + 2 -> banco 0
        sta     cp_db
        lda     #$60
        sta     cp_dp
        lda     area_rest
        clc
        adc     #2
        ldx     #$60
        ldy     #32
        jsr     copiar
        lda     area_rest
        banco_a
        ldx     #SS_COPIA_N             ; la copia del espía a la M4K (para ss_prog.s y para el siguiente guardado)
@snd:   lda     HDR+112 - 1,x
        sta     SS_COPIA - 1,x
        dex
        bne     @snd
        ; la paleta
        lda     #$3F
        sta     PPUADDR
        lda     #$00
        sta     PPUADDR
        ldx     #0                      ; $3F10/14/18/1C son espejo de $3F00/04/08/0C: se escriben con su valor, no con el
@pal:   txa                             ; leído (una PPU que no los refleja al leer devolvía otro color y, escrito el último,
        and     #$13                    ; pisaba el fondo: SMB en 1-2 con el cielo azul en vez de negro, issue #32)
        cmp     #$10
        bne     :+
        txa
        and     #$0F
        tay
        lda     obj+16,y
        jmp     :++
:       lda     obj+16,x
:       sta     PPUDATA
        sta     SS_PAL,x                ; (y en la copia de la FPGA: lo que tiene ahora la PPU)
        inx
        cpx     #32
        bne     @pal
        lda     #0                      ; (la PPU fuera de la paleta)
        sta     PPUADDR
        sta     PPUADDR
        ; la APU: $4015, $4000-$4013 (sin $4014, el DMA de la OAM) y $4017; solo si lo espiado vale (también en la NES)
        lda     apu_ok
        beq     @sin_apu
        lda     obj+48+$15
        sta     APU_EST
        ldx     #0
@apu:   lda     obj+48,x
        sta     $4000,x
        inx
        cpx     #$14
        bne     @apu
        lda     obj+48+$17
        sta     APU_CONT
        jmp     @con_apu
@sin_apu:                               ; (si no llegó el dato) los cuatro canales otra vez: suenan con la siguiente nota que escriba el juego
        lda     #$0F
        sta     APU_EST
@con_apu:
        ldx     #0                      ; la ExRAM o la EEPROM guardada, a la RAM de la consola (de ahí la coge ss_prog.s)
@ex:    lda     EXB,x
        sta     $0300,x
        lda     EXB+$100,x
        sta     $0400,x
        lda     EXB+$200,x
        sta     $0500,x
        lda     EXB+$300,x
        sta     $0600,x
        inx
        bne     @ex
        jsr     r_banco8                       ; el mapper (ss_prog.s, en el banco 8)
        jsr     prog_poner
        lda     area_rest
        banco_a
        lda     ss_especial             ; 96 (especial 4): igual, con las A9-A8 con que la PPU entró en las nametables: se
        cmp     #4                      ; entra otra vez leyendo $2xD8 o $2xE8 (el bus de la PPU sigue en $0000, de antes de la OAM)
        bne     :+
        bit     PPUSTATUS
        lda     obj+80+1
        ora     #$20
        tax
        jsr     latch
:       lda     ss_especial             ; MMC2/MMC4 (especial 3): las lecturas de la PPU del modo SS movieron los latches;
        cmp     #3                      ; se dejan como estaban leyendo $0FD8/$0FE8 y $1FD8/$1FE8 (antes del scroll)
        bne     @sin_l
        bit     PPUSTATUS
        lda     obj+80+6                ; bit 0 el izquierdo, bit 1 el derecho (1 = FE)
        ldx     #$0F
        jsr     latch
        lda     obj+80+6
        lsr
        ldx     #$1F
        jsr     latch
@sin_l:
        ; el scroll: t, x y w como estaban
        lda     obj+5                   ; $2006 = t alto (bits 13-8)
        and     #$3F
        sta     sc_6a
        lda     obj+4                   ; $2006 = t bajo
        sta     sc_6b
        lda     obj+4                   ; $2005 = t[4:0] << 3 | x
        asl
        asl
        asl
        sta     sc_5a
        lda     obj+6
        and     #$07
        ora     sc_5a
        sta     sc_5a
        lda     obj+5                   ; $2005 = t[9:5] << 3 | t[14:12]: t[9:8] (alto 1-0) y t[7:5] (bajo 7-5)
        and     #$03
        sta     sc_5b
        lda     obj+4
        lsr
        lsr
        lsr
        lsr
        lsr
        asl     sc_5b
        asl     sc_5b
        asl     sc_5b
        ora     sc_5b                   ; t[9:5]
        asl
        asl
        asl
        sta     sc_5b
        lda     obj+5
        lsr
        lsr
        lsr
        lsr
        and     #$07                    ; t[14:12]
        ora     sc_5b
        sta     sc_5b
        ; la RAM de la consola (desde aquí, nada en la RAM: ni jsr). La ventana ya está en area_rest.
        ldx     #0
@r0:    lda     RAMB,x
        sta     a:$0000,x
        lda     RAMB+$100,x
        sta     $0100,x
        lda     RAMB+$200,x
        sta     $0200,x
        lda     RAMB+$300,x
        sta     $0300,x
        lda     RAMB+$400,x
        sta     $0400,x
        lda     RAMB+$500,x
        sta     $0500,x
        lda     RAMB+$600,x
        sta     $0600,x
        lda     RAMB+$700,x
        sta     $0700,x
        inx
        bne     @r0
        ; El VBlank y los registros de la PPU. La última espera es un NMI de verdad (salir), sin leer $2002: así el NMI del juego
        ; se encuentra la bandera de VBlank a 1, como siempre. Hay juegos que la miran y, si no está, se quedan colgados (Mahou no
        ; Princess Minky Momo, issue #44).
        lda     #<salir                 ; (el vector del mapa del OS es RAM: arranque.s lo rehace al volver al menú)
        sta     $FFFA
        lda     #>salir
        sta     $FFFB
        ldx     obj+3                   ; (lo que apile ese NMI cae debajo de la pila del juego)
        txs
@v1:    bit     PPUSTATUS               ; (la lectura pone w a 0 y la bandera de VBlank a 0: el NMI que se enciende no salta ya)
        bpl     @v1
        lda     obj+7
        ora     #$80                    ; (siempre está: se entró por un NMI)
        sta     PPUCTRL
        lda     sc_6a
        sta     PPUADDR
        lda     sc_6b
        sta     PPUADDR
        lda     sc_5a
        sta     PPUSCROLL
        lda     sc_5b
        sta     PPUSCROLL
        lda     obj+6                   ; w = 1: otra primera escritura de $2005 con lo mismo
        bpl     :+
        lda     sc_5a
        sta     PPUSCROLL
:
        ; la OAM (al final: con la pantalla apagada se borra sola con el tiempo); cabe de sobra antes del NMI
        lda     #0
        sta     $2003
        tax
@oam:   lda     OAMB,x
        sta     $2004
        inx
        bne     @oam
@nmi:   jmp     @nmi
salir:  lda     obj+8
        sta     PPUMASK
        ldx     obj+3
        txs
        jmp     SS_SALIDA

; Un latch del MMC2/MMC4: X = $0F (izquierdo) o $1F (derecho), bit 0 de A = 1 FE ($xFE8), 0 FD ($xFD8).
latch:  stx     PPUADDR
        lsr
        lda     #$D8
        bcc     :+
        lda     #$E8
:       sta     PPUADDR
        lda     PPUDATA                 ; (la PPU lee esa dirección: el latch la ve)
        rts

firma_bloque: .byte "N8ST"

        .segment "SSBSS"
obj:        .res REGS_TAM       ; lo que se restaura
r_reg:      .res SS_REG_TAM     ; SS_REG
bufer:      .res 256            ; copiar
textos:     .res SS_TXT_MAX     ; los del idioma del menú (instalar)
msg:        .res 1              ; el mensaje (ST_*) y su ranura (0-3; $FF = sin cifra)
msg_n:      .res 1
sin_msj:    .res 1              ; 1 = sin los mensajes de guardar y cargar (instalar)
area:       .res 1              ; la zona de sector_ptr (B_A o B_B)
area_rest:  .res 1              ; la que se restaura
pon_mapa:   .res 1              ; 1 = es una ranura cargada: con las escrituras del mapper (0: el estado de ahora)
apu_ok:     .res 1
s_i:        .res 1
s_x:        .res 1
s_t:        .res 1
cp_sb:      .res 1
cp_sb2:     .res 1
cp_z:       .res 1
cp_sp:      .res 1
cp_db:      .res 1
cp_dp:      .res 1
cp_n:       .res 1
sc_6a:      .res 1
sc_6b:      .res 1
sc_5a:      .res 1
sc_5b:      .res 1
e_lo:       .res 1
e_hi:       .res 1
m_sel:      .res 1              ; menú: la opción elegida (0-3)
m_i:        .res 1
m_pad:      .res 1
m_antes:    .res 1
m_nuevo:    .res 1
m_ocup:     .res 4
tema:       .res 4              ; fondo, texto, fila elegida, línea de información (el tema del OS)
espera:     .res 1              ; soltar: fotogramas que quedan
e_modo:     .res 1              ; ss_prog.s: 0 los previos, 1 la salida
ss_especial: .res 1             ; lo especial del mapper (ss_mapas.py)
        .export prestada, obj, r_reg, pon_mapa, m_i, m_pad, m_nuevo, e_lo, e_hi, e_modo, ss_especial
