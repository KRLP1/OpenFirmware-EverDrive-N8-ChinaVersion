; cb_ovl.s — COOLBOY / MINDKIDS (NES 2.0 268, 111.RBF): los lanzadores de los multijuegos que leen los gráficos desde la
; RAM, arreglados en la SRAM (no en el archivo) al cargar el trozo 0. GPL-3.0-or-later, código propio.
;
; Por qué. El menú de estos multijuegos copia un lanzador a la RAM de la CPU que escribe los registros de fuera (X0-X3)
; y copia la CHR-RAM leyendo la ROM ($8000-$BFFF) desde la RAM: son lecturas de datos, y si van a otro trozo de 512 KiB
; la FPGA no puede volver al OS (solo lo hace con un opcode). Hasta la 1.3.0.46 había que convertir la ROM en el PC
; (tools/multijuego/unif_a_nes.py, la Pocket Games); ahora el OS lo hace en la SRAM con la ROM tal cual. El arreglo hace
; que el lanzador pida el trozo antes de leerlo: escribe la vuelta en $5FF2/$5FF3 y $5FF1 (la FPGA pasa al modo OS),
; salta por JMP ($FFFC) y el OS carga el trozo de $8000 y sigue en la vuelta (mj_recargar, «petición desde la RAM»).
;
; Dos lanzadores, reconocidos por sus bytes (si no coinciden, no se toca nada; una ROM ya convertida tampoco):
;   - cb_cluster: el de los multijuegos de armar de clusterrr.com (3-in-1 Mario, submapper 1 o 0). El menú copia
;     $C600-$C7FF a $0600-$07FF. Antes de cada bloque de 8 KiB de la CHR (JSR $071F en $06E0) una ayuda en $0780 (el
;     hueco a $FF del final de la copia) pide el trozo si X0/X1 cambiaron (la rutina de $071F los deja en $07D0/$07D1 en
;     vez de en los registros, y la ayuda los escribe). Antes de saltar al juego (JMP $07E0, que borra la RAM y hace
;     JMP ($FFFC): el vector también es una lectura de datos) pide el trozo del juego con la vuelta en $07E0.
;   - cb_pocket: el de la Pocket Games 150 in 1 (UNIF COOLBOY): lo mismo que unif_a_nes.py, en la SRAM.
;
; Va en su ranura (OVL_CB, la 7, en EDFC/OSX.BIN desde la 1.3.0.59; antes en la de las opciones): mj_trozo (mj_ovl.s),
; tras copiar el trozo 0, llama a mj_cb (overlay.s), que carga esta ranura, llama a cb_parche y vuelve a cargar la del
; multijuego. Corre con el banco 8 en $6000 y la SRAM PRG por la ventana $4800 (reg 128, unidades de 2 KiB): el trozo 0
; está desde 0x00000 y $C000-$FFFF del encendido son sus unidades $F8-$FF.

        .setcpu "6502"
        .include "os.inc"

        .export cb_parche, mj_cbf
        .import mj_mapper, mj_n20, sector, mj_prg16, mj_chr8, c5_pag, c5_i, pf_guarda
        .import mj_p176, mj_ven, c5_pagina, c5_hueco, c5_mano, c5_bit, c176_n, c176_lo, c176_t, c176_b, m45_mitad
        .import pt_carp, pt_eep, pt_buscar, pt_hallada, pt_col, pt_sect_nueva, crear, pt_tam, pt_clus
        .import clus_a_lba, dir_lba, leer_sector, pt_corto, pt_lfn, pt_len, pt_nom
        .importzp pp, clus, sd_lba, l_mapper, l_n20
        .import mj_ini, mj_upd, mj_ups, mj_salto, mj_n, bloque, tramo_chr, prg_rest, chr_rest, saltar, banco_prg, banco_chr, tz
        .import tramo_ini, tramo_sig, tr_lba, tr_n, tr_fin, fat_desp, arch_ini, sd_multi_ini, sd_parar, sd_base
        .importzp lz_dst, lz_bloques
        .import u_es, u_cd, u_cs
        .import ovl_entrada0, fat_spc, l_trainer, l_prg_hi, l_chr8, l_prg16, l_grande

REG_PRG = 128
REG_C_IDX = 145                 ; FPGA: la tabla de la caché (mj_ovl.s)
REG_C_VAL = 146
VENTANA = $4800

        .segment "ZEROPAGE"
cb_t:   .res 2                  ; la lista
cb_v:   .res 2                  ; la ventana del byte

        .segment "FDSBSS"
cb_base: .res 2                 ; las direcciones de la lista son relativas a esta
cb_dir:  .res 2
cb_n:    .res 1
cb_modo: .res 1                 ; 0 = comparar, 1 = escribir
cb_p:    .res 2                 ; cb_pocket: dónde se busca
cb_x:    .res 1                 ; cb_cluster: el byte alto de X0/X1 ($50 con el submapper 1, $60 con el 0)
mj_cbf:  .res 1                 ; lo que hace la entrada $7010 (mj_cb): 0 = cb_parche, 2-5 = ver cb_entrada (y vuelve a 0)
fk_t:    .res 1
fk_prg:  .res 4                 ; jy_sitio
ob_inf:  .res 1                 ; 118 (onebus_ovl.inc): lo que falta ($5FEA)
ob_lado: .res 1                 ; 0 PRG, 1 CHR
ob_n:    .res 1                 ; páginas de la ventana,
ob_h:    .res 1                 ; su primer hueco
ob_pl:   .res 1                 ; y su primera página (8 bits bajos)
ob_i:    .res 1
ob_c:    .res 1
ob_v:    .res 1

        .segment "CBOVL"
        ovl_cabecera OVL_CB
        jmp     cb_entrada              ; $7010: mj_cb (según mj_cbf)
        jmp     mjl_anotar              ; $7013: EDFC/MJLOG.TXT, el registro del 111.RBF
        jmp     mjo_validar             ; $7016: qué RBF juega una ROM grande (1.3.0.64; antes en la ranura $80)

cb_entrada:                             ; mj_cbf: 0 = cb_parche, 2 = c5_perfil_abrir (al lanzar un 117); el 176 (115.RBF):
        lda     mj_cbf                  ; 3 = c176_parche, 4 = fk_gancho, 5 = fk_ventana
        beq     cb_parche
        ldx     #0
        stx     mj_cbf
        cmp     #3
        bcs     :+
        jmp     c5_perfil_abrir
:       bne     :+
        lda     c5_pagina
        ldx     c5_hueco
        jmp     c176_parche
:       cmp     #4
        bne     :+
        jmp     fk_gancho
:       cmp     #6
        bcs     :+
        jmp     fk_ventana
:       bne     :+
        jmp     ob_inicial              ; 6 y 7: el OneBus (118.RBF)
:       jmp     ob_falta

; Con el trozo 0 de un 268 ya en la SRAM: los dos lanzadores conocidos. Otro mapper o nada reconocido: sin cambios.
cb_parche:
        lda     mj_mapper               ; 268 = $10C: mapper 7-0 = $0C, bits 11-8 (mj_n20 3-0) = 1
        cmp     #$0C
        bne     @fin
        lda     mj_n20
        and     #$0F
        cmp     #1
        bne     @fin
        jsr     cb_cluster
        jsr     cb_pocket
@fin:   clc
        rts

; ------------------------------------------------------------------ clusterrr.com
cb_cluster:
        lda     #$00
        sta     cb_base
        lda     #$C6
        sta     cb_base+1
        lda     #0
        sta     cb_modo
        lda     #<cl_chk
        ldx     #>cl_chk
        jsr     cb_lista
        bne     @no
        lda     #$43                    ; STA X0 ($C741: 8D 00 hh) y STA X1 ($C764: 8D 01 hh), hh = $50 o $60
        ldx     #$C7
        jsr     cb_byte
        sta     cb_x
        cmp     #$50
        beq     :+
        cmp     #$60
        bne     @no
:       lda     #$66
        ldx     #$C7
        jsr     cb_byte
        cmp     cb_x
        bne     @no
        lda     #$79                    ; el hueco de la ayuda y sus datos ($0779-$07DF), a $FF
        ldx     #$C7
        ldy     #$67
        jsr     cb_ff
        bne     @no
        lda     cb_x
        sta     cl_ayu + (cl_x0 - cl_ayuda)
        sta     cl_ayu + (cl_x1 - cl_ayuda)
        sta     cl_ayu + (cl_h0 - cl_ayuda)
        sta     cl_ayu + (cl_h1 - cl_ayuda)
        sta     cl_ayu + (cl_h2 - cl_ayuda)
        sta     cl_ayu + (cl_h3 - cl_ayuda)
        inc     cb_modo
        lda     #<cl_esc
        ldx     #>cl_esc
        jsr     cb_lista
@no:    rts

; ------------------------------------------------------------------ Pocket Games
; El bucle que copia el lanzador: LDX #0 / LDA lanz,X / STA $0200,X / INX / BNE / JMP $0200, en $C000-$FFFF.
cb_pocket:
        lda     #$00
        sta     cb_p
        lda     #$C0
        sta     cb_p+1
        lda     #0
        sta     cb_modo
@bus:   lda     cb_p                    ; (primero el LDX #0, rápido)
        ldx     cb_p+1
        jsr     cb_byte
        cmp     #$A2
        bne     @sig
        lda     cb_p
        sta     cb_base
        lda     cb_p+1
        sta     cb_base+1
        lda     #<pk_buc
        ldx     #>pk_buc
        jsr     cb_lista
        beq     @si
@sig:   inc     cb_p
        bne     @bus
        inc     cb_p+1
        lda     cb_p+1
        cmp     #$FF                    ; hasta $FEFF (detrás, los vectores y el sitio del arreglo)
        bne     @bus
        rts
@si:    lda     cb_p                    ; el lanzador: LDA lanz,X (+3 y +4)
        clc
        adc     #3
        ldx     cb_p+1
        bcc     :+
        inx
:       jsr     cb_byte
        sta     cb_base
        lda     cb_p
        clc
        adc     #4
        ldx     cb_p+1
        bcc     :+
        inx
:       jsr     cb_byte
        sta     cb_base+1
        cmp     #$C0                    ; el lanzador, en $C000-$FFFF
        bcc     @no
        lda     #<pk_lan
        ldx     #>pk_lan
        jsr     cb_lista
        bne     @no
        lda     #$60                    ; $FF60-$FFF9, a cero
        ldx     #$FF
        ldy     #$9A
        jsr     cb_cero
        bne     @no
        inc     cb_modo
        lda     #$60
        sta     cb_base
        lda     #$FF
        sta     cb_base+1
        lda     #<pk_esc
        ldx     #>pk_esc
        jsr     cb_lista
        lda     cb_p                    ; el JMP $0200 del menú -> JMP $FF60
        sta     cb_base
        lda     cb_p+1
        sta     cb_base+1
        lda     #<pk_jmp
        ldx     #>pk_jmp
        jsr     cb_lista
@no:    rts

; ------------------------------------------------------------------ la SRAM del trozo 0
; A/X = dirección del encendido ($C000-$FFFF): la ventana (cb_v) y el reg 128.
cb_ven:
        sta     cb_v
        txa
        and     #$07
        ora     #>VENTANA
        sta     cb_v+1
        txa
        lsr
        lsr
        lsr
        clc
        adc     #($F8 - $18)
        ldx     #REG_PRG
        stx     REG_SEL
        sta     REG_DAT
        rts

; A/X = dirección: A = el byte (Y = 0)
cb_byte:
        jsr     cb_ven
        ldy     #0
        lda     (cb_v),y
        rts

; A/X = dirección, Y = cuántos: Z = 1 si todos son $FF (cb_ff) o 0 (cb_cero)
cb_ff:  pha
        lda     #$FF
        bne     cb_rell
cb_cero:
        pha
        lda     #$00
cb_rell:
        sta     cb_modo                 ; (de paso: luego se pone otra vez)
        sty     cb_n
        pla
        sta     cb_dir
        stx     cb_dir+1
@b:     lda     cb_dir
        ldx     cb_dir+1
        jsr     cb_byte
        cmp     cb_modo
        bne     @fin
        inc     cb_dir
        bne     :+
        inc     cb_dir+1
:       dec     cb_n
        bne     @b
@fin:   php
        lda     #0
        sta     cb_modo
        plp
        rts

; A/X = una lista: entradas (desplazamiento desde cb_base, 2 bytes; n; n bytes), acaba con n = 0. cb_modo = 0:
; comparar (Z = 1 si todo coincide); 1: escribir.
cb_lista:
        sta     cb_t
        stx     cb_t+1
@ent:   ldy     #2
        lda     (cb_t),y
        beq     @ok
        sta     cb_n
        ldy     #0
        lda     (cb_t),y
        clc
        adc     cb_base
        sta     cb_dir
        iny
        lda     (cb_t),y
        adc     cb_base+1
        sta     cb_dir+1
        lda     cb_t
        clc
        adc     #3
        sta     cb_t
        bcc     @b
        inc     cb_t+1
@b:     lda     cb_dir
        ldx     cb_dir+1
        jsr     cb_ven
        ldy     #0
        lda     (cb_t),y
        ldx     cb_modo
        beq     @cmp
        sta     (cb_v),y
        jmp     @sig
@cmp:   cmp     (cb_v),y
        bne     @no
@sig:   inc     cb_t
        bne     :+
        inc     cb_t+1
:       inc     cb_dir
        bne     :+
        inc     cb_dir+1
:       dec     cb_n
        bne     @b
        beq     @ent
@ok:    lda     #0
        rts
@no:    lda     #1
        rts

; ------------------------------------------------------------------ los datos
; clusterrr.com: el lanzador (en la ROM desde $C600; corre en $0600)
cl_chk: .word   $00E0
        .byte   3, $20, $1F, $07                                ; JSR $071F (X0-X3 de un bloque de la CHR)
        .word   $011F
        .byte   9, $A9, $00, $8D, $01, $A0, $A5, $5F, $29, $38  ; la rutina de $071F
        .word   $0141
        .byte   2, $8D, $00                                     ; STA X0
        .word   $0164
        .byte   2, $8D, $01                                     ; STA X1
        .word   $00A8
        .byte   3, $4C, $E0, $07                                ; JMP $07E0 (al juego)
        .word   $0110
        .byte   4, $A9, $00, $8D, $00                           ; $0710: X0-X3 a 0 y RTS (fin de la copia de la CHR)
        .word   $011E
        .byte   1, $60
        .word   $01E0
        .byte   10, $A9, $00, $85, $00, $85, $01, $A0, $02, $A2, $07   ; $07E0: borra la RAM
        .word   $01FB
        .byte   3, $6C, $FC, $FF                                ; JMP ($FFFC)
        .word   0
        .byte   0
cl_esc: .word   $0179
        .byte   4, $FF, $FF, $FF, $FF                           ; $0779-$077C: X0, X1 y los últimos pedidos
        .word   $0180
        .byte   cl_fin - cl_ayuda
cl_ayu:
cl_ayuda:                                                       ; en $0780
        .byte   $20, $1F, $07                                   ; JSR $071F: X2, X3; X0 y X1 a $0779/$077A
        .byte   $AD, $79, $07, $8D, $00
cl_x0:  .byte   $50                                             ; X0
        .byte   $AD, $7A, $07, $8D, $01
cl_x1:  .byte   $50                                             ; X1
        .byte   $AD, $79, $07, $CD, $7B, $07, $D0, $08          ; ¿cambiaron? (los últimos pedidos: $077B/$077C)
        .byte   $AD, $7A, $07, $CD, $7C, $07, $F0, $1C
        .byte   $AD, $79, $07, $8D, $7B, $07, $AD, $7A, $07, $8D, $7C, $07
        .byte   $A9, $BB, $8D, $F2, $5F, $A9, $07, $8D, $F3, $5F ; $07AB: la vuelta en $07BB (el RTS)
        .byte   $8D, $F1, $5F, $6C, $FC, $FF                     ; $5FF1: el OS carga el trozo de $8000
        .byte   $60                                             ; $07BB: RTS
        .byte   $A9, $E0, $8D, $F2, $5F, $A9, $07, $8D, $F3, $5F ; $07BC: el trozo del juego, con la vuelta en $07E0
        .byte   $8D, $F1, $5F, $6C, $FC, $FF
        ; $07CC (desde $0710, el final de la copia de la CHR): X0-X3 a 0 como el original y, en lugar de volver al
        ; menú por una falta (en la consola la FPGA no la apunta bien tras una petición), pide el trozo del menú
        ; desde la RAM y vuelve por el RTS de $07BB. $077B = 0: el siguiente bloque vuelve a pedir su trozo.
        .byte   $A9, $00, $8D, $00
cl_h0:  .byte   $50
        .byte   $8D, $01
cl_h1:  .byte   $50
        .byte   $8D, $02
cl_h2:  .byte   $50
        .byte   $8D, $03
cl_h3:  .byte   $50
        .byte   $8D, $7B, $07, $4C, $AB, $07
cl_fin:
        .word   $0110
        .byte   3, $4C, $CC, $07                                ; $0710: JMP $07CC
        .word   $00E0
        .byte   3, $20, $80, $07                                ; JSR $0780
        .word   $0141
        .byte   3, $8D, $79, $07                                ; X0 -> $0779
        .word   $0164
        .byte   3, $8D, $7A, $07                                ; X1 -> $077A
        .word   $00A8
        .byte   3, $4C, $BC, $07                                ; JMP $07BC
        .word   0
        .byte   0
        .assert cl_fin - cl_ayuda = $60, error, "la ayuda de clusterrr: $0780-$07DF"

; Pocket Games: el bucle que copia el lanzador, y el lanzador (unif_a_nes.py)
pk_buc: .word   0
        .byte   3, $A2, $00, $BD
        .word   5
        .byte   9, $9D, $00, $02, $E8, $D0, $F7, $4C, $00, $02
        .word   0
        .byte   0
pk_lan: .word   $00
        .byte   6, $AD, $14, $01, $8D, $00, $60
        .word   $1D
        .byte   15, $A9, $06, $8D, $00, $80, $AD, $1C, $01, $18, $6D, $11, $01, $8D, $01, $80
        .word   $77
        .byte   5, $B1, $C3, $8D, $07, $20
        .word   $E3
        .byte   4, $4C, $00, $01, $60
        .word   0
        .byte   0
pk_esc: .word   0                                               ; en $FF60: `instalar` y la ayuda
        .byte   55
        .byte   $A2, $18, $BD, $7E, $FF, $9D, $E7, $02, $CA, $10, $F7   ; copia la ayuda a $02E7
        .byte   $A9, $20, $8D, $29, $02, $A9, $E7, $8D, $2A, $02, $A9, $02, $8D, $2B, $02   ; $0229 = JSR $02E7
        .byte   $4C, $00, $02, $EA                              ; JMP $0200
        .byte   $8D, $01, $80, $AD, $11, $01, $D0, $10          ; la ayuda ($02E7): STA $8001; primera vuelta?
        .byte   $A9, $FF, $8D, $F2, $5F, $A9, $02, $8D, $F3, $5F, $8D, $F1, $5F, $6C, $FC, $FF, $60
        .word   0
        .byte   0
pk_jmp: .word   12
        .byte   2, $60, $FF                                     ; JMP $0200 -> JMP $FF60
        .word   0
        .byte   0

; ================================================================== MJLOG.TXT: el registro de la FPGA (diagnóstico)
; Desde principal, antes de mj_recargar (mj_log de overlay.s carga esta ranura). Con un 268 en el 111.RBF (1.3.0.54):
; la FPGA guarda los últimos 64 ciclos de la CPU del juego antes de cada vuelta al OS (mj_log.v, $5FE0-$5FE2). Se
; escriben, junto con la ventana $5FF9-$5FFF, en el primer sector libre de EDFC/MJLOG.TXT: un archivo de tamaño fijo
; que trae el paquete (relleno de espacios; un sector libre empieza por espacio). Sin el archivo, si no es seguido en
; la tarjeta o si está lleno, no se hace nada. Solo se escriben sectores del archivo: ni la FAT ni la carpeta.
        .export mjl_anotar
        .import abrir_edfc, dir_buscar, arch_abrir, arch_leer, arch_avanzar, arch_lba, grabar_sector
        .import sector
        .importzp nombre, sd_lba

        .segment "ZEROPAGE"
lg_p:   .res 2                  ; dónde se escribe en `sector`

        .segment "FDSBSS"
lg_k:   .res 2                  ; el sector libre (su número, para la cabecera)
lg_ven: .res 7                  ; $5FF9-$5FFF
lg_i:   .res 1

        .segment "CBOVL"
lg_rts: rts
lg_no   = lg_rts                ; sin EDFC/MJLOG.TXT: nada
mjl_anotar:
        lda     mj_mapper               ; solo el 268 (el 111.RBF lleva el registro)
        cmp     #$0C
        bne     lg_rts
        lda     mj_n20
        and     #$0F
        cmp     #1
        bne     lg_rts
        ldx     #6
:       lda     $5FF9,x
        sta     lg_ven,x
        dex
        bpl     :-
        jsr     abrir_edfc
        bcs     lg_no
        lda     #<n_mjlog
        sta     nombre
        lda     #>n_mjlog
        sta     nombre+1
        jsr     dir_buscar
        bcs     lg_no
        jsr     arch_abrir              ; el primer sector libre, siguiendo la cadena (el archivo puede estar
        lda     #0                      ; partido en la tarjeta)
        sta     lg_k
        sta     lg_k+1
@busca: jsr     arch_leer
        bcs     @leer
        lda     sector
        cmp     #' '
        beq     @libre
        inc     lg_k
        bne     :+
        inc     lg_k+1
:       jsr     arch_avanzar
        bcc     @busca
@leer:  rts                             ; lleno o error de lectura: nada
@libre: lda     #<sector                ; el sector entero a espacios
        sta     lg_p
        lda     #>sector
        sta     lg_p+1
        ldy     #0
        lda     #' '
:       sta     sector,y
        sta     sector+256,y
        iny
        bne     :-
        lda     #'#'                    ; "#kkkk PETICION|FALTA    pedido=tt cargado=tt pc=hhhh"
        jsr     lg_c
        lda     lg_k+1
        jsr     lg_hex
        lda     lg_k
        jsr     lg_hex
        lda     #' '
        jsr     lg_c
        ldx     #0
        lda     lg_ven
        bpl     :+
        ldx     #(t_pet - t_falta)
:       lda     t_falta,x
        beq     :+
        jsr     lg_c
        inx
        bne     :-
:       ldx     #0
:       lda     t_ped,x
        beq     :+
        jsr     lg_c
        inx
        bne     :-
:       lda     lg_ven
        and     #$3F
        jsr     lg_hex
        ldx     #0
:       lda     t_car,x
        beq     :+
        jsr     lg_c
        inx
        bne     :-
:       lda     lg_ven+6
        jsr     lg_hex
        ldx     #0
:       lda     t_pc,x
        beq     :+
        jsr     lg_c
        inx
        bne     :-
:       lda     lg_ven+5
        jsr     lg_hex
        lda     lg_ven+4
        jsr     lg_hex
        jsr     lg_nl
        sta     $5FE0                   ; el registro desde la entrada más antigua
        lda     #0
        sta     lg_i
@ent:   lda     $5FE1                   ; "aaaaL " o "aaaaE ", 8 por línea
        jsr     lg_hex
        lda     $5FE0
        jsr     lg_hex
        lda     $5FE2                   ; (y pasa a la siguiente)
        lsr
        lda     #'L'
        bcc     :+
        lda     #'E'
:       jsr     lg_c
        lda     #' '
        jsr     lg_c
        inc     lg_i
        lda     lg_i
        and     #7
        bne     :+
        jsr     lg_nl
:       lda     lg_i
        cmp     #64
        bne     @ent
        lda     #13                     ; el final del sector: CR LF
        sta     sector+510
        lda     #10
        sta     sector+511
        ldx     #3                      ; al sector libre del archivo
:       lda     arch_lba,x
        sta     sd_lba,x
        dex
        bpl     :-
        jmp     grabar_sector

lg_nl:  lda     #13
        jsr     lg_c
        lda     #10
lg_c:   ldy     #0                      ; un carácter en `sector` (conserva X)
        sta     (lg_p),y
        inc     lg_p
        bne     :+
        inc     lg_p+1
:       rts

lg_hex: pha
        lsr
        lsr
        lsr
        lsr
        jsr     :+
        pla
        and     #$0F
:       cmp     #10
        bcc     :+
        adc     #('A' - 10 - 1)         ; (acarreo = 1)
        jmp     lg_c
:       adc     #'0'
        jmp     lg_c

n_mjlog: .byte  "MJLOG   TXT"
t_falta: .byte  "FALTA   ", 0
t_pet:   .byte  "PETICION", 0
t_ped:   .byte  " pedido=", 0
t_car:   .byte  " cargado=", 0
t_pc:    .byte  " pc=", 0


; ---------------------------------------------------------------------------------------------------- 117: el perfil
; (Desde la 1.3.0.62 aquí, en la ranura $81: solo se usa al lanzar, y así c5_listas cabe en la del multijuego y las paradas
; no cargan otra ranura.) Lo llama c5_inicial5 (mj_ovl.s) por mj_cb con mj_cbf = 2. Ver mj_ovl.s («117: el perfil»).
PERFIL    = $6278
PF_GUARDA = 24
; 117 (1.3.0.71): la PRG-RAM de una partida recién creada (los 8 KiB a $FF), a ceros, como la dan los emuladores: el «TMNT
; Return to New York» se queda en negro con $FF. Desde la zona de trabajo: el overlay está en la misma ventana de $6000.
        .import lfn_crudo
RAM_RUT = lfn_crudo             ; (en $D600, los save states)
c5_ram_cero:
        ldx     #(RAM_FIN - ram_ini - 1)
:       lda     ram_ini,x
        sta     RAM_RUT,x
        dex
        bpl     :-
        jmp     RAM_RUT
ram_ini:
        lda     #129                    ; el banco 0
        sta     REG_SEL
        ldy     #0
        sty     REG_DAT
        sty     pp
        lda     #$60
        sta     pp+1
:       lda     (pp),y
        cmp     #$FF
        bne     :++
        iny
        bne     :-
        inc     pp+1
        bpl     :-
        lda     #$60
        sta     pp+1
        tya
:       sta     (pp),y
        iny
        bne     :-
        inc     pp+1
        bpl     :-
:       lda     #8                      ; el del OS
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
        rts
RAM_FIN:

c5_perfil_abrir:
        jsr     c5_ram_cero
        lda     #0
        sta     PERFIL
        sta     pt_eep
        ldx     #PF_GUARDA - 1
:       lda     pt_carp,x
        sta     pf_guarda,x
        dex
        bpl     :-
        lda     #<n_cache               ; 1.3.0.44: el perfil, en EDFC/CACHE (EDFC/SAVE es de las partidas)
        sta     pt_carp
        lda     #>n_cache
        sta     pt_carp+1
        ldy     #'C'
        ldx     #'5'
        jsr     pf_ext
        jsr     pt_buscar
        bcc     :+
        jmp     @fin
:
        lda     pt_hallada
        bne     @hay
        lda     pt_col                  ; el 8.3 inventado es de otro: sin perfil
        beq     :+
        jmp     @fin
:
        lda     #1
        sta     pt_sect_nueva
        jsr     crear
        bcs     @fin
        jmp     @pc                     ; (crear deja el primer clúster en pt_clus; clus ya es otro)
@hay:   lda     pt_tam+3                ; al menos un sector
        ora     pt_tam+2
        bne     :+
        lda     pt_tam+1
        cmp     #2
        bcc     @fin
:
@pc:    ldx     #3
:       lda     pt_clus,x
        sta     clus,x
        dex
        bpl     :-
@lba:   lda     clus                    ; un clúster de verdad (no el 0 de un archivo vacío)
        ora     clus+1
        ora     clus+2
        ora     clus+3
        beq     @fin
        jsr     clus_a_lba
        ldx     #3
:       lda     dir_lba,x
        sta     PERFIL+1,x
        sta     sd_lba,x
        dex
        bpl     :-
        lda     #$C5
        sta     PERFIL
        jsr     pf_ok                   ; el perfil: si es de esta ROM (firma y tamaños), a c5_pag
        bcs     @fin
        lda     fat_spc                 ; las listas (+8 = 'T', mj_ovl.s) van en los sectores que siguen: tienen que estar
        cmp     #8                      ; en el mismo clúster (4 KiB o más; las tarjetas normales, 32 KiB)
        bcs     :+
        lda     sector+8
        cmp     #'T'
        bne     :+
        lda     #0                      ; no: sin perfil
        sta     PERFIL
:
        jsr     c5_ultima               ; la última página siempre en el hueco 63 (los vectores no paran)
        sta     c5_i
        ldx     #127
@c:     lda     sector+16,x
        cpx     #63
        bcs     :+
        cmp     c5_i
        bne     :+
        lda     #$FF
:       cpx     #64                     ; un hueco vacío de CHR: $7F (c5_vacio, mj_ovl.s)
        bcc     :+
        cmp     #$FF
        bne     :+
        lda     #$7F
:       sta     c5_pag,x
        dex
        bpl     @c
        lda     c5_i
        sta     c5_pag+63
@fin:   ldx     #PF_GUARDA - 1          ; la partida del juego y la carpeta (EDFC/SAVE), como estaban
:       lda     pf_guarda,x
        sta     pt_carp,x
        dex
        bpl     :-
        ldy     #'R'
        ldx     #'M'
; pt_corto y pt_nom con la extensión .sY X («srm» de partida_nombre, o «sc5»)
pf_ext: sty     pt_corto+9
        stx     pt_corto+10
        lda     pt_lfn
        beq     @r
        txa
        pha
        tya
        ora     #$20                    ; en minúsculas
        pha
        lda     pt_len                  ; los dos últimos caracteres del nombre largo
        sec
        sbc     #2
        asl
        tax                             ; (pt_nom < 512 bytes: X = 2 x carácter, con el acarreo al byte alto)
        lda     #0
        rol
        tay
        txa
        clc
        adc     #<pt_nom
        sta     pp
        tya
        adc     #>pt_nom
        sta     pp+1
        ldy     #0
        pla
        sta     (pp),y
        ldy     #2
        pla
        cmp     #'A'
        bcc     :+
        ora     #$20
:       sta     (pp),y
@r:     rts


; Lee el sector sd_lba y mira si es un perfil de esta ROM (firma y tamaños). Acarreo = 0 si lo es. (Copia de mj_ovl.s.)
pf_ok:  jsr     leer_sector
        bcs     @r
        ldx     #3
:       lda     sector,x
        cmp     pf_firma,x
        bne     @no
        dex
        bpl     :-
        lda     sector+4
        cmp     mj_prg16
        bne     @no
        lda     sector+5
        cmp     mj_chr8
        bne     @no
        clc
        rts
@no:    sec
@r:     rts
pf_firma:   .byte "N8C5"
c5_ultima:                              ; A = la última página de PRG de 8 KiB (prg16 x 2 - 1) (copia de mj_ovl.s)
        lda     mj_prg16
        asl
        sec
        sbc     #1
        rts
n_cache: .byte "CACHE      "    ; EDFC/CACHE: los perfiles de la caché del 117 (<juego>.sc5)

; ---------------------------------------------------------------------------------------------------- 115: el 176
; (desde mj_ovl.s, por mj_cb con mj_cbf = 3; hasta la 1.3.0.65, en la ranura $80)
; A = página y X = hueco recién copiados (176): el arreglo en memoria del Super Mario 160-in-1. En la página $7F, si la
; rutina del lanzador está en $E11E (banco $FF) y el hueco de $E613 está libre ($FF): la rutina a $E613 y en $E11E un
; JMP $E613. En la $FF (banco $1FF, el $E000 con A21), si la $7F se arregló: la rutina a $E613. Los dos sitios caen en el
; banco de 2 KiB 4 de la página ($2000-$27FF).
P176_RUT  = VENTANA + $011E
P176_STUB = VENTANA + $0613
c176_parche:
        cmp     #$FF
        bne     :+
        ldy     mj_p176
        bne     @si
        rts
:       cmp     #$7F
        bne     @no
@si:    sta     c5_bit
        txa                             ; banco de 2 KiB: hueco x 8 + 4
        asl
        asl
        asl
        ora     #4
        ldx     #REG_PRG
        stx     REG_SEL
        sta     REG_DAT
        ldy     #32
@v:     lda     P176_STUB,y             ; el hueco, libre
        cmp     #$FF
        bne     @no
        dey
        bpl     @v
        lda     c5_bit
        bmi     @w                      ; la $FF: solo la copia
        ldy     #32
@c:     lda     P176_RUT,y              ; la $7F: la rutina tiene que ser la del 160-in-1
        cmp     p176_rut,y
        bne     @no
        dey
        bpl     @c
        lda     #$4C                    ; JMP $E613
        sta     P176_RUT
        lda     #<$E613
        sta     P176_RUT+1
        lda     #>$E613
        sta     P176_RUT+2
        sta     mj_p176                 ; (<> 0)
@w:     ldy     #32
@s:     lda     p176_rut,y
        sta     P176_STUB,y
        dey
        bpl     @s
@no:    rts
; La rutina $0300 del lanzador (cambia A21, R6 y R7 según $C1)
p176_rut:
        .byte   $8A, $48, $A5, $C1, $2A, $2A, $8D, $F5, $5F, $A5, $C1, $0A, $AA, $A9, $06, $8D
        .byte   $00, $80, $8E, $01, $80, $A9, $07, $8D, $00, $80, $E8, $8E, $01, $80, $68, $AA, $60

; Los multijuegos FK23C que no son el 160-in-1 (1.3.0.66; el «23 plus 222-in-1» de 16 MiB). Su lanzador, en la RAM, elige
; los bancos y copia 8 KiB de gráficos con un bucle, sin pasar por la ROM: la FPGA no tiene dónde parar. Con la página 31
; (la del encendido) recién puesta en el hueco 31, busca en ella esa rutina y cambia su espera del VBlank (LDA $2002 /
; BPL; la pantalla está apagada) por JSR $5FF4 / NOP / NOP: el gancho del 115.RBF (n8_os_iface.v, c_gan), que para si
; falta algo y, si no, hace el LDA $2002. Si no está, no cambia nada.
fk_gancho:
        lda     mj_chr8                 ; con CHR-ROM, la CHR entera (acarreo del fallo, en c5_bit); no lleva el gancho
        beq     @ram
        jsr     jy_sitio                ; (c5_pag no: aquí es la tabla de los huecos) mj_upd = donde empieza la CHR
        lda     #0
        sta     mj_salto
        sta     mj_salto+1
        jsr     mj_nada
        lda     mj_chr8                 ; x 8192
        lsr
        ror     chr_rest+1
        lsr
        ror     chr_rest+1
        lsr
        ror     chr_rest+1
        sta     chr_rest+2
        lda     #1
        sta     banco_chr
        jsr     tramo_chr
        jsr     mj_copiar
        lda     #0
        rol
        sta     c5_bit
        ldx     #3                      ; y otra vez la PRG
:       lda     fk_prg,x
        sta     mj_upd,x
        dex
        bpl     :-
        ldx     #31
        lda     #0
        beq     @blq
@ram:   lda     #0                      ; lo cargado al lanzar es del bloque 0
        sta     c5_bit
        ldx     #31
@blq:   sta     FK_BLQ,x
        dex
        bpl     @blq
        lda     mj_chr8
        beq     :+
        rts
:       lda     #31 * 8                 ; bancos de 2 KiB del hueco 31
        sta     fk_t
@b:     ldx     #REG_PRG
        stx     REG_SEL
        lda     fk_t
        sta     REG_DAT
        lda     #<VENTANA
        sta     pp
        lda     #>VENTANA
        sta     pp+1
@p:     ldy     #0
@c:     lda     (pp),y
        cmp     fk_firma,y
        bne     @n
        iny
        cpy     #FK_LEN
        bne     @c
        ldy     #4
@w:     lda     fk_nuevo,y
        sta     (pp),y
        dey
        bpl     @w
@n:     inc     pp
        bne     @p
        inc     pp+1
        lda     pp+1
        cmp     #>VENTANA + 8
        bne     @p
        inc     fk_t
        bne     @b
        rts
jy_sitio:                               ; mj_upd y mj_ups = el principio de la CHR en el archivo; los de la PRG, en fk_prg
        ldx     #3
:       lda     mj_upd,x
        sta     fk_prg,x
        dex
        bpl     :-
        lda     u_es
        beq     @nes
        lda     u_cd
        sta     mj_upd
        lda     u_cd+1
        sta     mj_upd+1
        lda     u_cs
        sta     mj_ups
        lda     u_cs+1
        sta     mj_ups+1
        rts
@nes:   lda     mj_prg16                ; un .nes: tras la PRG, prg16 x 32 sectores
        ldx     #5
:       asl
        rol     mj_ups+1
        dex
        bne     :-
        sta     mj_ups
        rts
fk_firma: .byte $AD, $02, $20, $10, $FB, $A9, $80, $85, $09, $A9, $00, $85, $08
FK_LEN  = * - fk_firma
fk_nuevo: .byte $20, $F4, $5F, $EA, $EA

; En cada parada de esos multijuegos: $5FFC (mj_ven+3) = {1, bloque de 4 MiB, 00, modo de PRG}. El modo dice la ventana del
; juego (c176_n páginas desde c176_lo; 0 en el modo 0, de 512 KiB, y en los que no son un juego: de una en una). La
; ventana va seguida a los huecos 8-15 (0-15 si es de 16 páginas): mj_ovl.s la copia de una vez (m45_mitad = cuántas; la
; FAT de una ROM de 16 MiB se recorre una sola vez) y el reloj no la saca; en los demás huecos se queda el menú, al que
; el lanzador vuelve antes de saltar al juego. c5_pag + 32 = el bloque de la página de cada hueco (bits 6-5, como en la
; tabla). La tabla va por los 8 bits bajos de la página: no puede haber dos huecos con los mismos (fk_echa).
FK_BLQ  = c5_pag + 32
fk_ventana:
        lda     mj_ven+3
        and     #7
        tax
        bne     :+                      ; modo 0 (512 KiB) con CHR-ROM: el juego entero, en los 32 huecos
        lda     mj_chr8
        beq     :+
        lda     #32
        bne     @n
:       lda     fk_tam,x
@n:     sta     c176_n
        sta     m45_mitad
        sec                             ; la primera: página & ~(n - 1)
        sbc     #1
        eor     #$FF
        and     mj_ven
        sta     c176_lo
        lda     mj_ven+3
        and     #$60
        sta     c176_t
        lsr                             ; el bloque dentro de la ROM (prg_hi = 1, 2 o 4: 1, 2 o 4 bloques)
        lsr
        lsr
        lsr
        lsr
        ldx     mj_prg16+1
        beq     :+
        dex
:       stx     fk_t
        and     fk_t
        sta     c176_b
        ldy     c176_n
        bne     @v
        lda     mj_ven                  ; una sola página (c5_meter): fuera la del mismo número de otro bloque
        jmp     fk_echa
@v:     lda     #0                      ; el primer hueco
        cpy     #16
        bcs     :+
        lda     #8
:       sta     c5_hueco
        tax
@s:     lda     c5_pag,x                ; lo que había en esos huecos, fuera
        cmp     #$FF
        beq     :+
        jsr     fk_fuera
:       inx
        dey
        bne     @s
        lda     #0
        sta     fk_t
@p:     lda     fk_t                    ; y cada página de la ventana, a su hueco
        clc
        adc     c176_lo
        pha
        jsr     fk_echa
        lda     fk_t
        clc
        adc     c5_hueco
        tax
        pla
        sta     c5_pag,x
        lda     c176_t
        sta     FK_BLQ,x
        txa
        tay
        lda     c5_pag,x
        jsr     fk_ind
        tya
        ora     #$80
        ora     c176_t
        sta     REG_DAT
        inc     fk_t
        lda     fk_t
        cmp     c176_n
        bcc     @p
        rts

; La página A (sus 8 bits bajos), fuera del hueco donde esté
fk_echa:
        cmp     #$FF
        beq     @r                      ; ($FF en c5_pag es un hueco vacío: esa página se vuelve a cargar y ya está)
        ldx     #31
@b:     cmp     c5_pag,x
        beq     fk_fuera
        dex
        bpl     @b
@r:     rts
; El hueco X, vacío y su página fuera de la tabla. Conserva X e Y.
fk_fuera:
        lda     c5_pag,x
        pha
        lda     #$FF
        sta     c5_pag,x
        pla
        stx     c5_bit
        jsr     fk_ind
        lda     #0
        sta     REG_DAT
        ldx     c5_bit
        rts
fk_ind: ldx     #REG_C_IDX              ; índice A de la tabla, y el registro de los datos elegido
        stx     REG_SEL
        sta     REG_DAT
        ldx     #REG_C_VAL
        stx     REG_SEL
        rts
fk_tam: .byte 0, 16, 8, 1, 2, 0, 0, 0

        .include "onebus_ovl.inc"

; ---------------------------------------------------------------------------------------------------- mj_validar
; Desde leer_cabecera con una ROM grande (l_grande <> 0: PRG de más de 512 KiB o de más de 8 bits, o CHR de más de
; 512 KiB). Acarreo = 0 y l_grande = el RBF que la juega; acarreo = 1 y A = L_TAM si ninguno.
;   117: el MMC5 (iNES o NES 2.0 sin mapper alto) de hasta 1 MiB de PRG y 1 MiB de CHR
;   112: el 228 (iNES); 111: el 268 (NES 2.0); 114: el 45 (iNES; el menú del multijuego parcheado para pedir el trozo
;   desde la RAM, como el COOLBOY: en el archivo o, el Mario Party, en la SRAM con m45_parche); los tres con 512 KiB de
;   CHR como mucho, salvo el 45 (1 MiB: se copian 512 KiB)
;   121: el 45 de más de 512 KiB de CHR (con 1 MiB de PRG), el 46, el 104, el 126, el 215 y el 289, hasta 2 + 2 MiB, con
;   dos cachés (mapper_varios_cache.v)
;   118: el 256 (NES 2.0 o UNIF OneBus), de 1 a 8 MiB, con dos cachés (PRG y CHR)
;   119: el 90 (UNIF TEK90, el 45-in-1 JY-120A) de más de 512 KiB, de hasta 2 MiB de PRG y 2 MiB de CHR, con dos cachés
;   113: también el 53 (Supervision, los «Super 8-in-1»), de 1056 o 2080 KiB
;   113: el 63, 115: el 176 (FK23C) y 116: el 162 (FS304), con CHR-RAM y la caché de bancos
mjo_validar:
        lda     l_trainer               ; ninguno con «trainer»
        beq     :+
@tam0:  jmp     @tam
:       jsr     v121_busca              ; los del 121.RBF, también con la cabecera equivocada de algunos volcados
        bmi     @no121
        lda     l_prg_hi
        bne     @no121
        lda     l_mapper
        bne     :+
        ldy     l_prg16                 ; «0» de 1 MiB (el Super HIK 8-in-1 [b2]): es un 45, con 2 MiB de CHR detrás
        cpy     #64
        bne     @no121
        ldy     l_chr8
        bne     @no121
        dec     l_chr8                  ; 255
:       cmp     #45                     ; el 45 de menos CHR o de 2 MiB de PRG (el Mario Party), al 114
        bne     @g121
        ldy     l_prg16
        cpy     #65
        bcs     @no121
        ldy     l_chr8
        cpy     #65
        bcc     @no121
@g121:  ldx     #121
        bne     @g0
@no121: ldx     #118                    ; el 256 (OneBus): 1, 2, 4 u 8 MiB justos y sin CHR aparte
        lda     l_mapper
        cmp     #220                    ; (el «Street Dance + Hit Mouse» viene con el 220)
        beq     @s220
        cmp     #0
        bne     @no256
        lda     l_n20
        and     #$0F
        cmp     #1
        bne     @tam1
@s220:  lda     l_chr8
        bne     @tam1
        lda     l_prg_hi
        beq     @peq
        cmp     #3
        bcs     @tam1
        lda     l_prg16
        bne     @tam1
        beq     @g0
@peq:   lda     l_prg16
        cmp     #64
        beq     @g0
        cmp     #128
        bne     @tam1
@g0:    jmp     @g
@tam1:  jmp     @tam
@no256: cmp     #90                     ; el 90 (J.Y. Company): PRG y CHR de 512 KiB, 1 o 2 MiB (255 = 2 MiB de CHR)
        bne     @no90
        inx                             ; 119
        lda     l_n20
        and     #$0F
        ora     l_prg_hi
        bne     @tam1
        lda     l_prg16
        jsr     @pot
        bne     @tam1
        lda     l_chr8
        cmp     #255
        beq     @g0
        jsr     @pot
        bne     @tam1
        beq     @g0
@pot:   cmp     #32                     ; Z = 1 si A es 32, 64 o 128
        beq     :+
        cmp     #64
        beq     :+
        cmp     #128
:       rts
@no90:
        ldx     #113                    ; el 63 (Powerful 250-in-1): hasta 255 páginas de 16 KiB, CHR-RAM, con la caché
        lda     l_mapper
        cmp     #63
        beq     @sin
        cmp     #53
        beq     @s53
        ldx     #116                    ; el 162 (FS304, el Zelda en chino): igual, hasta 255 páginas
        cmp     #162
        bne     @m176
@sin:   lda     l_n20
        and     #$0F
        ora     l_prg_hi
        ora     l_chr8
        bne     @tamc
        jmp     @g
@s53:   lda     l_n20                   ; el 53 (Supervision): el menú (2 bancos) y 8 o 16 juegos de 8, sin CHR-ROM
        and     #$0F
        ora     l_prg_hi
        ora     l_chr8
        bne     @tamc
        lda     l_prg16
        cmp     #66
        beq     :+
        cmp     #130
        bne     @tamc
:       jmp     @g
@tamc:  jmp     @tam
@m176:  ldx     #115                    ; el 176 (FK23C): CHR-RAM y hasta 1024 páginas de 16 KiB (16 MiB), con la caché
        cmp     #176
        bne     @m5
        lda     l_n20
        and     #$0F
        bne     @tamc
        lda     l_chr8                  ; con CHR-ROM (1.3.0.69), hasta 512 KiB y 2 MiB de PRG
        beq     :+
        cmp     #65
        bcs     @tamc
        lda     l_prg_hi
        beq     @g
        bne     @tamc
:       lda     l_prg_hi                ; 4, 8 o 16 MiB justos: prg_hi = 1, 2 o 4 y prg16 = 0 (8 y 16, desde la 1.3.0.66)
        beq     @g
        cmp     #3
        beq     @tamc
        cmp     #5
        bcs     @tamc
        lda     l_prg16
        bne     @tamc
        beq     @g
@m5:    ldx     #117                    ; el MMC5 grande: 117.RBF (páginas de PRG de 8 KiB)
        cmp     #5
        bne     @mj
        lda     l_n20
        and     #$0F
        ora     l_prg_hi
        bne     @tam
        lda     l_prg16
        cmp     #65
        bcs     @tam
        lda     l_chr8
        cmp     #129
        bcc     @g
        bcs     @tam
@mj:    lda     l_chr8
        cmp     #65
        bcc     :+
        lda     l_mapper                ; el 45: hasta 1 MiB de CHR (el Mario Party sin convertir: m45_parche)
        cmp     #45
        bne     @tam
        lda     l_chr8
        cmp     #129
        bcs     @tam
:
        ldx     #112
        lda     l_mapper
        cmp     #228
        beq     @g8
        ldx     #114                    ; el 45 (GA23C: Mario Party de 2 MiB y similares)
        cmp     #45
        beq     @g8
        ldx     #111
        cmp     #12
        bne     @tam
        lda     l_n20
        and     #$0F
        cmp     #1                      ; 268 = $10C
        bne     @tam
        ldy     #7              ; ¿el Jim Power? (los primeros bytes de su ROM): 122.RBF
:       lda     sector+16,y
        cmp     jp_firma,y
        bne     @g
        dey
        bpl     :-
        ldx     #122
        bne     @g
@g8:    lda     l_n20
        and     #$0F
        bne     @tam
@g:     stx     l_grande
        clc
        rts
@tam:   lda     #L_TAM
        sec
        rts
jp_firma: .byte $04, $80, $C6, $80, $88, $81, $02, $83

