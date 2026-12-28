; mj_ovl.s — multijuego: ROMs de más de 512 KiB de PRG por trozos de 512 KiB: el mapper 228 (Action 52) con el 112.RBF
; y el COOLBOY (NES 2.0 268, hasta 32 MiB) con el 111.RBF: la Pocket Games 150 in 1 y los multijuegos de clusterrr.com
; tal cual (sus lanzadores se arreglan en la SRAM al copiar el trozo 0: cb_ovl.s) o convertidos con unif_a_nes.py.
; GPL-3.0-or-later, código propio. Ver docs/multijuego.md y hdl/rtl/n8_os_iface.v («multijuego»).
;
; Va en su propia ranura de overlay (la 5, MJOVL, desde la 1.3.0.38; antes, tras las opciones): entradas 0 (mj_inicial), 1
; (mj_recargar) de su tabla.
;
; mj_inicial (desde lanzar, con el 112.RBF ya configurado): guarda en ESTADO lo que hace falta para volver a leer la
; ROM (su primer clúster y los tamaños), copia la CHR entera y el trozo 0 de la PRG, escribe el reg 144 = 0 y deja
; l_prg16 = 32 (el reg 132 tapa 512 KiB). Acarreo = 1 y A = L_SD si falla.
;
; mj_recargar (desde principal, al volver de un juego con un trozo pendiente; la tarjeta y la FAT ya montadas): lee
; la ventana $5FF8-$5FFF de la FPGA, copia el trozo pedido a la SRAM PRG, escribe el reg 144 y vuelve al juego: reg 141 y
; reg 131 (el mapper del juego), en el 228 la escritura que eligió el banco otra vez (el 268 conserva sus registros en la
; FPGA), y salto a donde seguía (en la ROM, o en la RAM si el juego pidió el trozo desde ella: bit 7 de $5FF9) con la
; RAM de la CPU, A, X, Y, P y S como estaban (arranque.s guarda la RAM en el banco 9 de la PRG-RAM y los registros en
; e_*). Lo último corre desde la zona de trabajo (TRAB, $D600: no usa la RAM ni la pila, que se están devolviendo) y
; un trozo de 31 bytes en la pila del juego, por debajo de S (lo que hay ahí ya no lo usa el juego). Solo vuelve si algo
; falla (y entonces el OS enseña su menú como en cualquier vuelta).
;
; 117.RBF (MMC5 de más de 512 KiB de PRG o de CHR, hasta 1 MiB + 1 MiB): en lugar de trozos, una caché de bancos
; (docs/cache-bancos.md, mapper_mmc5.v con CACHE = 1). La SRAM tiene 32 huecos de 16 KiB de PRG y 64 de 8 KiB de CHR; la
; tabla de la FPGA (regs 145/146) dice en qué hueco está cada página. mj_inicial (c5_inicial) copia los primeros 512 KiB
; de cada una y la página 63 de la PRG (la de $5117 = $FF al encender) en el hueco 31. Cuando al juego le falta una
; página, la FPGA lo para y mj_recargar (c5_falta) elige un hueco con un reloj (se salta los que tienen el bit de uso
; encendido: $5FE0-$5FEB), saca de la tabla la página que había, copia la nueva y sigue el juego con su PPUCTRL ($5FFA).
; Desde la 1.3.0.43 el MMC5 grande va al 117.RBF (CACHE = 2): la PRG en páginas de 8 KiB (64 huecos), y el contenido de la
; caché se guarda en EDFC/CACHE/<juego>.sc5 (hasta la 1.3.0.43, en EDFC/SAVE) para empezar con él la vez siguiente
; (c5_inicial5, c5_perfil_abrir/grabar).
; mj_validar (desde leer_cabecera; en cb_ovl.s, ranura $81, desde la 1.3.0.64) dice qué RBF juega una ROM grande: del 111 al 119 (l_grande), o L_TAM.
;
; 115.RBF (el 176, FK23C, de más de 512 KiB, hasta 4 MiB, con CHR-RAM): la caché del 113 (c176_inicial). El Super Mario
; 160-in-1 (submapper 3, JX9003B) copia sus gráficos desde un lanzador en la RAM que cambia de banco (rutina $0300) y lee
; la ROM con lecturas de datos: ahí la FPGA no puede parar para cargar la página. Al cargar la página $7F (banco $FF) el
; OS cambia en la SRAM (no en el archivo) la fuente de esa rutina por un JMP a una copia en un hueco libre del banco $FF
; (y del $1FF, que se ve en $E000 cuando el lanzador cambia A21): el cambio de banco pasa a la ROM y la caché para con
; normalidad antes de la copia. Solo si los bytes son los del 160-in-1 (c176_parche); entonces también submapper 3.
; Al lanzar un juego del 160-in-1, su ventana (c176_ventana) se carga entera y el reloj no la saca (1.3.0.41).
;
; El trozo k empieza en el byte 16 + k x 512 KiB del archivo (sector k x 1024, tras los 16 de la cabecera) y la CHR en
; el 16 + PRG (sector PRG / 512): se busca el sector recorriendo los tramos de clústeres y se copia con `bloque` de
; lanzar.s, que salta los 16 primeros bytes (saltar = 16) y lleva la cuenta de lo que falta.

        .setcpu "6502"
        .include "os.inc"

        .export mjo_inicial, mjo_recargar, m45_pp
        .export mj_ok, mj_mapper, mj_n20, mj_alta
        .import bloque, tramo_chr, prg_rest, chr_rest, saltar, banco_prg, banco_chr, l_prg16, l_chr8, r_ini, l_prg_hi
        .import l_grande, l_trainer, l_cfg, mj_cb, mj_cbf
        .export mj_p176, mj_ven, c5_pagina, c5_hueco, c5_mano, c5_bit, c176_n, c176_lo, c176_t, c176_b, m45_mitad
        .export mj_ini, mj_upd, mj_ups, mj_salto, mj_n
        .export mj_prg16, mj_chr8, c5_pag, c5_i, pf_guarda
        .import pt_buscar, crear, pt_carp, pt_lba, pt_corto, pt_nom, pt_len, pt_lfn, pt_hallada, pt_col, pt_tam, pt_clus
        .import pt_sect_nueva, pt_eep, clus_a_lba, dir_lba, leer_sector, grabar_sector, sector
        .importzp clus, sd_lba, pp
        .import u_es, u_pd, u_ps, tz, ovl_entrada0
        .import nada, e_a, e_x, e_y, e_s, e_p
        .importzp lz_dst, lz_bloques, l_mapper, l_n20
        .import tramo_ini, tramo_sig, tr_lba, tr_n, tr_fin, fat_desp, arch_ini
        .import sd_multi_ini, sd_parar, sd_base, en_juego
        .importzp sd_lba

REG_PRG   = 128
REG_SS    = 149                 ; FPGA: los save states en los RBF con paradas
REG_TROZO = 144                 ; FPGA (112.RBF): trozo de 512 KiB cargado; borra lo pendiente
VENTANA   = $4800
MJ_VEN    = $5FF8               ; FPGA (112.RBF), modo OS: lo pendiente (n8_os_iface.v)
REG_MAPPER    = 131
REG_MAPPER_HI = 141
REG_RAM_BANCO = 129
        .import lfn_crudo
T_RUT     = lfn_crudo           ; (el búfer de los nombres largos, 520 bytes: en $D600 está el residente de los save states): la rutina final,
T_STUB    = T_RUT + $80               ; el trozo que va a la pila del juego,
T_DEST    = T_RUT + $B0               ; su sitio (S - ST_LEN - 4, en la página $0100)
T_VEC     = T_RUT + $B2               ; y su dirección
REG_C_IDX = 145                 ; FPGA (117.RBF): índice de la tabla de la caché
REG_C_VAL = 146                 ; dato (bit 7 = cargada, bits 5-0 = hueco); el índice avanza solo
REG_C_REF = 147                 ; borrar los bits de uso
C5_REF    = $5FE0               ; los bits de uso (16 bytes; 117: 8 de PRG y 8 de CHR), modo OS

        .segment "ESTADO"
mj_ok:      .res 1              ; 1 = lo de abajo es del último multijuego lanzado
mj_ini:     .res 4              ; primer clúster de la ROM
mj_prg16:   .res 2              ; PRG de la cabecera, en bancos de 16 KiB (hasta 4095)
mj_chr8:    .res 1              ; CHR, en bancos de 8 KiB (0 = CHR-RAM)
mj_mapper:  .res 1              ; reg 131 y reg 141 del juego (cabecera: mapper 7-0; byte 8 de NES 2.0)
mj_n20:     .res 1
mj_p176:    .res 1              ; 115: 1 = la página $7F era la del Super Mario 160-in-1 (arreglo en memoria hecho)
mj_alta:    .res 1              ; 114: 1 = la cabecera trae más de 512 KiB de CHR (el Mario Party, o un lanzador con R2 en la RAM)
mj_upd:     .res 2              ; dónde empieza la PRG en el archivo: byte dentro del sector (16 con un .nes; UNIF: unif.s)
mj_ups:     .res 2              ; y sectores enteros antes (0 con un .nes)

; Lo de la caché, en el banco 8 de la PRG-RAM ($6E00, el búfer de la EEPROM, que los multijuegos no usan): en ESTADO no cabe desde que
; lleva la tabla de nombres de la fuente (beta 6). Solo vale con mj_ok = 1 y solo lo usan los overlays, que corren con ese banco puesto.
        .segment "CACHE8"
m45_chr8:   .res 1              ; 114: la CHR de la cabecera (bancos de 8 KiB; con mj_alta, de 65 a 128)
m45_mitad:  .res 1              ; (115: páginas de la ventana que se copia) 114: la mitad de la CHR que está en la SRAM CHR (0 = la de abajo, 1 = la de encima)
m45_r2:     .res 1              ; 114 (lanzador general): dirección de R2 en la RAM del juego (0 = no se sabe)
m45_pp:     .res 1              ; 114 (lanzador general): página de la RAM del lanzador (0 = no hay arreglo general)
c5_pag:     .res 128            ; la página de cada hueco: 63, 162, 176, 0-31 PRG; 117 (MMC5), 0-63 PRG y 64-127 CHR con el
                                ; bit 7 ($FF = ninguna que sacar)
c5_mano:    .res 2              ; 117: el siguiente hueco del reloj (PRG, CHR)
c176_lo:    .res 1              ; 115, el 160-in-1: la primera página de la ventana del juego elegido
c176_n:     .res 1              ; y cuántas (0 = aún no se sabe: el reloj puede sacar cualquiera)
c176_t:     .res 1              ; 115, más de 4 MiB: el bloque de 4 MiB que hay en la caché, como va en la tabla (bits 6-5)
c176_b:     .res 1              ; y su número dentro de la ROM (0 en los demás mappers)

        .segment "FDSBSS"
mj_salto:   .res 2              ; sectores del archivo que faltan por saltar hasta el primero que se copia
mj_n:       .res 3              ; sectores del tramo actual (24 bits: una ROM de 32 MiB seguida pasa de 65535)
mj_pedido:  .res 1
mj_ven:     .res 7              ; copia de $5FF9-$5FFF
c5_ref:     .res 16             ; copia de los bits de uso
c5_k:       .res 1              ; c5_meter: c5_y, más 2 con el MMC5
pf_guarda:  .res 24             ; c5_perfil_abrir: pt_carp .. pt_sect_nueva
c5_pagina:  .res 1
c5_hueco:   .res 1
c5_bit:     .res 1
c5_vueltas: .res 1
c5_i:       .res 1
m45_tam:    .res 1              ; 114: 1 = la ROM no se puede jugar (m45_parche)
c5_pide:    .res 1              ; c5_meter: la página
c5_y:       .res 1              ; y 0 PRG / 1 CHR
c176_k:     .res 1
c5_g:       .res 1              ; 117 (1.3.0.45): c5_grupo, el grupo de la página que faltaba
cn_k:       .res 1              ; c5_listas: la lista de la última clave ($FF = ninguna)
cn_y:       .res 1              ; dónde empieza una lista en su sector
cn_alta:    .res 1
cn_sig:     .res 1              ; las listas que tocan ahora (una suma) y las de la parada de antes
cn_ant:     .res 1
cn_n:       .res 2              ; cuántas páginas de PRG y de CHR hay en ellas
cn_fl:      .res 2              ; bit 7 = casi no caben (PRG, CHR): no se recarga lo que falte de ellas
cn_vez:     .res 1              ; cuenta de paradas con las mismas listas
c5_gi:      .res 1              ; y la página que se mira
c5_rx:      .res 1              ; c5_meter: el byte de c5_ref del hueco candidato
m45_u:      .res 1              ; 114: m45_gen
m45_n:      .res 1
m45_y:      .res 1

        .segment "MJOVL"
        ovl_cabecera OVL_MJ
        jmp     mjo_inicial             ; $7010
        jmp     mjo_recargar            ; $7013

; ---------------------------------------------------------------------------------------------------- mj_inicial
mjo_inicial:
        ldx     #3
@c:     lda     r_ini,x
        sta     mj_ini,x
        dex
        bpl     @c
        lda     u_es                    ; UNIF: dónde empieza la PRG (unif.s)
        beq     @ines
        ldx     #1
@u:     lda     u_pd,x
        sta     mj_upd,x
        lda     u_ps,x
        sta     mj_ups,x
        dex
        bpl     @u
        lda     l_grande
        bne     @mj
        lda     #OVL_JP                 ; UNIF de 512 KiB o menos: la PRG y la CHR enteras, sin multijuego (u_copiar, jp_ovl.s)
        jmp     ovl_entrada0
@ines:  lda     #16
        sta     mj_upd
        lda     #0
        sta     mj_upd+1
        sta     mj_ups
        sta     mj_ups+1
@mj:
        lda     #REG_SS                 ; sin save states hasta que ss.s los active (una parada los conserva)
        sta     REG_SEL
        lda     #0
        sta     REG_DAT
        lda     l_prg16
        sta     mj_prg16
        lda     l_prg_hi
        sta     mj_prg16+1
        lda     #0
        sta     mj_alta
        sta     m45_tam
        sta     m45_mitad
        sta     m45_r2
        sta     m45_pp
        sta     c176_n
        sta     c176_t
        sta     c176_b
        lda     l_chr8
        sta     m45_chr8
        ldx     l_grande
        ldy     l_mapper                ; 114 (el 45): CHR de hasta 1 MiB; el 114.RBF ve 512 KiB: se copian esos y la
        cpy     #45                     ; máscara de CHR es la de 512 KiB (como en la ROM convertida). En el 121, entera
        bne     :+
        cmp     #65
        bcc     :+
        cpx     #118
        bcs     :+
        inc     mj_alta
        lda     #64
        sta     l_chr8
:       sta     mj_chr8
        tya
        cpx     #118                    ; los del 118, 119 y 121 y el 53 (113.RBF) van por el camino del 256 (ob_inicial)
        bcs     @z
        cmp     #53
        bne     :+
@z:     lda     #0
:       sta     mj_mapper
        lda     l_n20
        sta     mj_n20
        lda     #1
        sta     mj_ok
        jsr     c5_es                   ; con la caché (117, 113)
        bne     :+
        jmp     c5_inicial
:       lda     mj_chr8                 ; CHR-RAM (el COOLBOY): nada que copiar
        beq     @prg
        jsr     mj_chr                  ; la CHR (con el 45 de más de 512 KiB, su mitad de abajo)
        bcs     mj_err
@prg:   lda     #0
        jsr     mj_trozo                ; el trozo 0 de la PRG
        bcc     :+
        lda     m45_tam                 ; 114: ni el Mario Party ni un lanzador conocido, y la CHR pasa de 512 KiB
        beq     mj_err
        lda     #L_TAM
        sec
        rts
:       lda     #32
        sta     l_prg16
        clc
        lda     m45_pp                  ; 114, lanzador general: su ayuda en la PRG-RAM del juego (m45_ayuda, jp_ovl.s)
        beq     :+
        lda     #OVL_JP
        jmp     ovl_entrada0
:       rts
mj_err: lda     #L_SD
        sec
        rts

; A = bancos de 8 KiB de CHR que se copian a la SRAM CHR (desde 0x00000): desde el principio de la CHR del archivo o, con
; m45_mitad = 1 (el 45 de más de 512 KiB), desde su mitad de encima (1024 sectores más allá). Acarreo = 1 si falla.
mj_chr:
        pha
        lda     mj_prg16+1              ; sector PRG / 512 = prg16 x 32 (16 bits: con CHR-ROM, PRG de menos de 32 MiB)
        sta     mj_salto+1
        lda     mj_prg16
        ldx     #5
@x32:   asl
        rol     mj_salto+1
        bcs     @mal
        dex
        bne     @x32
        sta     mj_salto
        lda     m45_mitad               ; (0 o 1) x 4 en el byte alto = 1024 sectores
        asl
        asl
        adc     mj_salto+1
        sta     mj_salto+1
        jsr     mj_nada
        pla                             ; x 8192
        lsr
        ror     chr_rest+1
        lsr
        ror     chr_rest+1
        lsr
        ror     chr_rest+1
        sta     chr_rest+2
        lda     #1                      ; como lanzar: $0000-$0FFF = banco 0 y $1000-$1FFF = banco 1
        sta     banco_chr
        jsr     tramo_chr
        jmp     mj_copiar
@mal:   pla
        sec
        rts

; A = trozo: lo copia a la SRAM PRG (desde 0x00000) y escribe el reg 144. Acarreo = 1 si falla.
mj_trozo:
        sta     mj_pedido
        asl                             ; sector = trozo x 1024
        asl
        sta     mj_salto+1
        lda     #0
        sta     mj_salto
        jsr     mj_nada
        lda     #0                      ; bancos de 16 KiB que quedan desde este trozo (32 como mucho)
        sta     mj_n+1
        lda     mj_pedido
        ldx     #5
@x:     asl
        rol     mj_n+1
        dex
        bne     @x
        sta     mj_n                    ; (trozo x 32)
        lda     mj_prg16
        sec
        sbc     mj_n
        tax
        lda     mj_prg16+1
        sbc     mj_n+1
        bcc     @mal                    ; el trozo no existe
        bne     @32
        txa
        beq     @mal
        cmp     #33
        bcc     :+
@32:    lda     #32
:       tax                             ; prg_rest = bancos x 16384
        lsr
        lsr
        sta     prg_rest+2
        txa
        and     #3
        asl
        asl
        asl
        asl
        asl
        asl
        sta     prg_rest+1
        lda     #0
        sta     banco_prg               ; a la SRAM PRG desde 0x00000, por la ventana $4800
        sta     lz_dst
        lda     #>VENTANA
        sta     lz_dst+1
        ldx     #REG_PRG
        stx     REG_SEL
        lda     #0
        sta     REG_DAT
        jsr     mj_copiar
        bcs     @fin
        lda     mj_pedido               ; el trozo 0: el menú
        bne     :+
        jsr     mj_cb                   ; 111 (el 268): los lanzadores de la RAM se arreglan en la SRAM (cb_ovl.s)
        lda     mj_mapper               ; 114 (el 45): el menú del Mario Party sin convertir se arregla en la SRAM
        cmp     #45
        bne     :+
        jsr     m45_parche
        bcs     @fin
:       ldx     #REG_TROZO
        stx     REG_SEL
        lda     mj_pedido
        sta     REG_DAT
        clc
@fin:   rts
@mal:   sec
        rts

        .include "mj_copia.inc"         ; mj_nada, mj_tz, mj_copiar
;
; ---------------------------------------------------------------------------------------------------- 114: m45_parche
; Con el trozo 0 ya en la SRAM (desde 0x00000): si es el menú del Mario Party Unl sin convertir, le hace en la SRAM (no
; en el archivo) lo mismo que tools/multijuego/m45_a_nes.py: el bucle que copia el lanzador a $0600 (LDA $DCF1,X en
; 0x7DCC5) pasa a leer una copia (en 0x7D800, que está a cero) que antes de saltar al juego pide su trozo desde la RAM
; ($5FF2/$5FF3 = $0648 y $5FF1); en la tabla de juegos (0x7DF10, 8 bytes por juego), R1 pierde los bits de página que no
; caben en la PRG; la CHR se queda en 512 KiB (mj_inicial) si ningún juego usa la de encima (R2 D5). Así la SRAM queda
; igual que con la ROM convertida. Una ROM ya convertida (o cualquier otra) se queda como está. Acarreo = 1 (y m45_tam)
; si la ROM no se puede jugar: la CHR pasa de 512 KiB y el menú no es este, o algún juego usa la CHR de encima.
M45_U     = $FB                 ; la unidad de 2 KiB de la ventana con 0x7D800-0x7DFFF
M45_COP   = VENTANA + $000      ; 0x7D800: la copia del lanzador
M45_BUC   = VENTANA + $4C5      ; 0x7DCC5: el bucle
M45_LAN   = VENTANA + $4F1      ; 0x7DCF1: el lanzador original
M45_TAB   = VENTANA + $710      ; 0x7DF10: la tabla de juegos (30 como mucho: hasta el final de la unidad)
M45_LEN   = 86
m45_parche:
        ldx     #REG_PRG
        stx     REG_SEL
        lda     #M45_U
        sta     REG_DAT
        ldx     #8                      ; el bucle, sin convertir
@b:     lda     M45_BUC,x
        cmp     m45_buc,x
        bne     @no
        dex
        bpl     @b
        ldx     #$30                    ; el lanzador: lo que la copia conserva
@l:     lda     M45_LAN,x
        cmp     m45_cop,x
        bne     @no
        dex
        bpl     @l
        ldx     #13
@l2:    lda     M45_LAN+$31,x
        cmp     m45_cop+$48,x
        bne     @no
        dex
        bpl     @l2
        ldx     #0                      ; el sitio de la copia, a cero
@z:     lda     M45_COP,x
        bne     @no
        inx
        bne     @z
        ldx     #0                      ; la tabla: ¿algún juego usa la CHR de encima de 512 KiB?
@t:     jsr     m45_vacia
        beq     @mask
        lda     mj_alta
        beq     :+
        lda     M45_TAB+3,x             ; (R2 D5: la página 9 de la CHR, la mitad de encima con 1 MiB, el máximo aquí)
        and     #$20
        bne     @tam
:       txa
        clc
        adc     #8
        tax
        cpx     #$F0
        bcc     @t
@mask:  lda     mj_prg16                ; R1 & (páginas de 8 KiB - 1); con 2 MiB, nada que quitar
        asl
        beq     @cop
        sec
        sbc     #1
        sta     c5_bit
        ldx     #0
@r1:    jsr     m45_vacia
        beq     @cop
        lda     M45_TAB+2,x
        and     c5_bit
        sta     M45_TAB+2,x
        txa
        clc
        adc     #8
        tax
        cpx     #$F0
        bcc     @r1
@cop:   ldx     #(M45_LEN - 1)          ; la copia parcheada y el bucle que la lee ($D800)
@c:     lda     m45_cop,x
        sta     M45_COP,x
        dex
        bpl     @c
        lda     #$00
        sta     M45_BUC+1
        lda     #$D8
        sta     M45_BUC+2
        clc
        rts
@no:    jsr     m45_gen                 ; no es el Mario Party sin convertir: ¿un lanzador que se reconoce por su forma?
        bcc     @si
        lda     mj_alta                 ; ninguno: con 512 KiB de CHR, tal cual
        bne     @tam
@si:    clc
        rts
@tam:   lda     #1
        sta     m45_tam
        sec
        rts

; Z = 1 si los 8 bytes de la entrada X de la tabla son cero (el final).
m45_vacia:
        ldy     #8
        lda     #0
:       ora     M45_TAB,x
        inx
        dey
        bne     :-
        tay                             ; (el OR de los 8)
        txa
        sec
        sbc     #8
        tax
        tya
        rts

m45_buc: .byte  $BD, $F1, $DC, $9D, $00, $06, $E8, $D0, $F7
m45_cop:                                ; los 86 bytes de m45_a_nes.py para el Mario Party (lanzador en $0600)
        .byte   $A2, $00, $8E, $00, $80, $B5, $1E, $8D, $01, $80, $E8, $E0, $08, $D0, $F3, $A2
        .byte   $00, $B5, $16, $8D, $00, $A0, $A0, $64, $A2, $01, $B5, $16, $8D, $00, $60, $E8
        .byte   $E0, $05, $D0, $F6, $88, $D0, $F1, $B5, $16, $85, $02, $E8, $B5, $16, $85, $01
        .byte   $E8, $4C, $38, $06, $00, $00, $00, $00, $A9, $48, $8D, $F2, $5F, $A9, $06, $8D
        .byte   $F3, $5F, $8D, $F1, $5F, $6C, $FC, $FF, $B5, $16, $D0, $03, $6C, $01, $00, $A9
        .byte   $6C, $85, $00, $4C, $00, $00

; ---------------------------------------------------------------------------------------------------- 114: m45_gen
; Lanzador general, reconocido por su forma (los menús de Hummer Team como el Super New Year Cart 15-in-1): en los últimos
; 16 KiB del trozo 0 (lo que se ve en $C000-$FFFF al encender) un bucle LDA src,X / STA $pp00,X / INX / CPX #n / BCC (o
; BNE) que copia a la RAM ($0200-$07FF) una rutina de n bytes (src en $C000-$FFFF, en la misma unidad de 2 KiB) que escribe
; R0-R3 (LDA zz,Y o LDA zz,X y STA $6000) y acaba en JMP ($FFFC). Ese JMP ($FFFC) lee el vector con una lectura de
; datos desde la RAM: la FPGA no puede parar ahí para cargar el trozo del juego. Se cambia en la SRAM (no en el archivo)
; por JMP M45_AYU: la ayuda que m45_ayuda deja en la PRG-RAM del juego (con el 45, $6000-$7FFF se lee siempre) pide el
; trozo desde la RAM ($5FF2/$5FF3 y $5FF1, como el Mario Party convertido) y luego salta por $FFFC. m45_r2 = zz + 2 (R2
; en la RAM: su bit 5 dice qué mitad de una CHR de más de 512 KiB usa el juego). Acarreo = 0 si lo hace. No con pila:
; la PRG-RAM es la partida.
M45_AYU   = $7F80               ; la ayuda, en la PRG-RAM del juego (banco 0)
m45_gen:
        lda     #0
        sta     m45_pp
        sta     m45_r2
        lda     l_cfg
        and     #$02
        bne     @no
        lda     #$F8                    ; unidades $F8-$FF: 0x7C000-0x7FFFF
        sta     m45_u
@unidad:
        jsr     m45_ven
        lda     #<VENTANA
        sta     lz_dst
        lda     #>VENTANA
        sta     lz_dst+1
@pos:   ldx     #5
@c:     ldy     m45_off,x
        lda     (lz_dst),y
        cmp     m45_val,x
        bne     @sig
        dex
        bpl     @c
        ldy     #9
        lda     (lz_dst),y
        cmp     #$90                    ; BCC
        beq     :+
        cmp     #$D0                    ; BNE
        bne     @sig
:       ldy     #5                      ; la página de la RAM
        lda     (lz_dst),y
        cmp     #2
        bcc     @sig
        cmp     #8
        bcs     @sig
        sta     m45_pp
        jsr     m45_rutina
        bcc     @si
        lda     #0
        sta     m45_pp
        jsr     m45_ven
@sig:   inc     lz_dst
        bne     :+
        inc     lz_dst+1
:       lda     lz_dst+1                ; hasta $4FF5: el patrón (11 bytes) entero en la ventana
        cmp     #>(VENTANA + $7F6)
        bcc     @pos
        lda     lz_dst
        cmp     #<(VENTANA + $7F6)
        bcc     @pos
        inc     m45_u
        bne     @unidad
@no:    sec
        rts
@si:    clc
        rts

m45_ven:                                ; la unidad m45_u en la ventana
        ldx     #REG_PRG
        stx     REG_SEL
        lda     m45_u
        sta     REG_DAT
        rts

; La rutina que copia el bucle de (lz_dst): ¿escribe R0-R3 y acaba en JMP ($FFFC)? Si sí, ese JMP pasa a JMP M45_AYU y
; acarreo = 0. Deja en la ventana la unidad de la rutina.
m45_rutina:
        jmp     @ini
@no0:   lda     #0
        sta     m45_r2
        sec
        rts
@ini:
        ldy     #8                      ; n: de 6 a 64 bytes
        lda     (lz_dst),y
        cmp     #6
        bcc     @no0
        cmp     #65
        bcs     @no0
        sta     m45_n
        ldy     #1
        lda     (lz_dst),y
        sta     lz_bloques
        iny
        lda     (lz_dst),y              ; src en $C000-$FFFF
        cmp     #$C0
        bcc     @no0
        pha
        lsr
        lsr
        lsr
        ora     #$F8
        tax                             ; su unidad
        pla
        and     #$07
        ora     #>VENTANA
        sta     lz_bloques+1
        lda     lz_bloques              ; la rutina (y 6 bytes más que se leen) dentro de la ventana
        clc
        adc     m45_n
        lda     lz_bloques+1
        adc     #0
        cmp     #>(VENTANA + $800)
        bcs     @no0
        lda     lz_bloques
        clc
        adc     m45_n
        bcc     :+
        cmp     #$FA
        bcs     @no0
:       lda     #REG_PRG
        sta     REG_SEL
        stx     REG_DAT
        lda     #0
        sta     m45_r2
        tay
@b:     sty     m45_y
        lda     (lz_bloques),y
        cmp     #$B9                    ; LDA zz,Y (absoluto, zz < $100) y STA $6000
        bne     @b5
        iny
        lda     (lz_bloques),y
        tax
        iny
        lda     (lz_bloques),y
        bne     @sig
        iny
        jsr     m45_sta
        bne     @sig
        beq     @zz
@b5:    cmp     #$B5                    ; LDA zz,X y STA $6000
        bne     @jmp
        iny
        lda     (lz_bloques),y
        tax
        iny
        jsr     m45_sta
        bne     @sig
@zz:    inx                             ; R2 = zz + 2
        inx
        stx     m45_r2
        jmp     @sig
@jmp:   cmp     #$6C                    ; JMP ($FFFC), después de las escrituras de R0-R3
        bne     @sig
        iny
        lda     (lz_bloques),y
        cmp     #$FC
        bne     @sig
        iny
        lda     (lz_bloques),y
        cmp     #$FF
        bne     @sig
        lda     m45_r2
        beq     @no
        ldy     m45_y
        lda     #$4C
        sta     (lz_bloques),y
        iny
        lda     #<M45_AYU
        sta     (lz_bloques),y
        iny
        lda     #>M45_AYU
        sta     (lz_bloques),y
        clc
        rts
@sig:   ldy     m45_y                   ; mientras quepa un JMP: y + 3 <= n
        iny
        tya
        clc
        adc     #3
        cmp     m45_n
        bcc     @b
        beq     @b
@no:    lda     #0
        sta     m45_r2
        sec
        rts

m45_sta:                                ; Z = 1 si desde (lz_bloques),y hay STA $6000
        lda     (lz_bloques),y
        cmp     #$8D
        bne     :+
        iny
        lda     (lz_bloques),y
        bne     :+
        iny
        lda     (lz_bloques),y
        cmp     #$60
:       rts

m45_off: .byte  0, 3, 4, 6, 7, 10       ; el bucle: BD lo hi 9D 00 pp E8 E0 n 90/D0 F5
m45_val: .byte  $BD, $9D, $00, $E8, $E0, $F5

; La ayuda en la PRG-RAM del juego (banco 0, M45_AYU) si m45_gen arregló el lanzador. Corre en el juego tras las
; escrituras de R0-R3, desde el JMP M45_AYU de la rutina de la RAM: pone en $pp00 STA $5FF1 / JMP ($FFFC) / JMP ($FFFC),
; la vuelta en $pp06 y salta a $pp00. El JMP ($FFFC) de $pp03 entra en el OS (modo OS desde $5FF1), que carga el trozo
; (y la mitad de la CHR) y vuelve a $pp06 con la RAM como estaba: el JMP ($FFFC) de allí lee el vector del juego.
; El overlay corre en el banco 8 de la PRG-RAM ($7000): el cambio de banco se hace desde la zona de trabajo (T_RUT).
m45_tr_r2:                              ; (en T_RUT) A = el byte X de la RAM del juego guardada (banco 9)
        lda     #REG_RAM_BANCO
        sta     REG_SEL
        lda     #9
        sta     REG_DAT
tr_r2_lda:
        lda     $6000,x
        ldy     #8
        sty     REG_DAT
        ldy     #0
        sty     REG_SEL
        rts
TR_R2_LEN = * - m45_tr_r2
TR_R2_HI  = tr_r2_lda + 2 - m45_tr_r2   ; el byte alto de la dirección que lee

; Con el 114, en cada petición: si la CHR pasa de 512 KiB y se sabe dónde está R2 (lanzador general), la mitad de la CHR
; que dice su bit 5 (R2 en la RAM del juego, guardada en el banco 9 de la PRG-RAM), si no es la que hay. Acarreo = 1 si
; falla.
m45_chr:
        lda     mj_alta
        beq     @ok
        ldx     #(TR_R2_LEN - 1)
:       lda     m45_tr_r2,x
        sta     T_RUT,x
        dex
        bpl     :-
        ldx     m45_r2
        beq     @ok
        jsr     T_RUT
        and     #$20
        beq     :+
        lda     #1
:       cmp     m45_mitad
        beq     @ok
        sta     m45_mitad
        tax
        lda     #64                     ; la de abajo: 512 KiB; la de encima: lo que haya
        cpx     #0
        beq     :+
        lda     m45_chr8
        sec
        sbc     #64
:       jmp     mj_chr
@ok:    clc
        rts

; ---------------------------------------------------------------------------------------------------- 113: el 63
; La PRG (CHR-RAM): los primeros 512 KiB (páginas 0-31) en los huecos 0-31; la tabla, 0-31 en su hueco y el resto fuera.
c63_inicial:
        lda     #0
        sta     c5_mano
        sta     c5_mano+1
        jsr     mj_trozo
        bcc     :+
        jmp     mj_err
:       lda     #0
        jsr     c5_indice
        sta     c5_i
@t:     lda     c5_i
        cmp     #32
        bcs     @f
        ora     #$80
        bne     @w
@f:     lda     #0
@w:     ldx     c5_i
        cpx     #32
        bcs     :+
        pha
        txa
        sta     c5_pag,x
        pla
:       jsr     c5_tabla
        inc     c5_i
        bne     @t
        lda     #REG_C_REF              ; sin bits de uso
        sta     REG_SEL
        sta     REG_DAT
        lda     #32                     ; el reg 132 tapa lo que cabe en la SRAM
        sta     l_prg16
        clc
        rts

; ---------------------------------------------------------------------------------------------------- 115: el 176
; Como el 63 (páginas 0-31), y la $7F (bancos $FE-$FF: los del encendido en $C000/$E000) en el hueco 31 en lugar de la 31,
; con el arreglo del 160-in-1 si es él (y entonces el submapper 3 para la FPGA).
c176_inicial:
        lda     #0
        sta     mj_p176
        jsr     c63_inicial
        bcs     @f
        lda     #31                     ; la 31 fuera de la tabla
        jsr     c5_indice
        lda     #0
        jsr     c5_tabla
        lda     #$7F
        sta     c5_pag+31
        ldx     #31
        jsr     c5_cargar
        bcs     @f
        lda     #$7F
        jsr     c5_indice
        lda     #$9F
        jsr     c5_tabla
        lda     mj_p176
        beq     @otro
        lda     mj_n20                  ; el 160-in-1 lleva submapper 1 en la cabecera; la FPGA lo juega como el 3
        and     #$0F
        ora     #$30
        sta     mj_n20
        sta     l_n20
@ok:    clc
@f:     rts
@otro:  lda     #$7F                    ; no es el 160-in-1: la $7F fuera y la 31 (los bancos del encendido) en su hueco, con el
        jsr     c5_indice               ; gancho en su lanzador si es de los conocidos (fk_gancho, cb_ovl.s; 1.3.0.66)
        lda     #0
        jsr     c5_tabla
        lda     #31
        sta     c5_pag+31
        tax
        jsr     c5_cargar
        bcs     @f
        lda     #31
        jsr     c5_indice
        lda     #$9F
        jsr     c5_tabla
        lda     #4                      ; (con CHR-ROM, la copia; el fallo, en c5_bit)
        jmp     ob_ir

c5_cb:  sta     mj_cbf                  ; la función A de cb_ovl.s (ranura $81)
        jmp     mj_cb

; ---------------------------------------------------------------------------------------------------- 117: caché
; A = valor de la tabla, al índice siguiente (el índice avanza solo)
c5_tabla:
        ldx     #REG_C_VAL
        stx     REG_SEL
        sta     REG_DAT
        rts
c5_indice:
        ldx     #REG_C_IDX
        stx     REG_SEL
        sta     REG_DAT
        rts

; Z = 1 si el juego va con la caché: el MMC5 (117.RBF), el 63 (113.RBF), el 176 (115.RBF) o el 162 (116.RBF)
c5_es:  lda     mj_mapper               ; (0: el 256, OneBus, 118.RBF)
        beq     :+
        cmp     #5
        beq     :+
        cmp     #162
        beq     :+
        cmp     #176
        beq     :+
        cmp     #63
:       rts

ob_ir:  jsr     c5_cb                   ; 118.RBF (OneBus): todo en cb_ovl.s; el fallo, en c5_bit
        lda     c5_bit
        lsr
        rts

c5_inicial:
        lda     mj_mapper
        bne     :+
        lda     #6                      ; ob_inicial
        bne     ob_ir
:       cmp     #176                    ; el 63 y el 176: solo PRG (aparte)
        bne     :+
        jmp     c176_inicial
:       cmp     #5
        beq     c5_inicial5
        jmp     c63_inicial             ; el 63 y el 162 (páginas 0-31; el encendido del 162 es el banco 2, páginas 4-5)

; ---- 117.RBF (el MMC5 de más de 512 KiB de PRG o de CHR): páginas de PRG de 8 KiB (64 huecos) y de CHR de 8 KiB (64).
; c5_pag: 0-63 = la página de PRG de cada hueco, 64-127 = la de CHR con el bit 7 ($FF = ninguna). Sin perfil, la PRG
; 0-62 y la última (la de $5117 = $FF al encender) en el hueco 63, y la CHR 0-63; con perfil (EDFC/CACHE/<juego>.sc5, el
; contenido de la caché la última vez: c5_perfil_abrir), lo que diga. Una PRG o una CHR que cabe entera (512 KiB o
; menos) se copia de una vez y su tabla la refleja con máscara; lo que no cabe se copia hueco a hueco.
c5_inicial5:
        lda     #0
        sta     c5_mano
        sta     c5_mano+1
        sta     cn_ant
        ldx     #63                     ; c5_pag por defecto
@d:     txa
        sta     c5_pag,x
        ora     #$80
        sta     c5_pag+64,x
        dex
        bpl     @d
        jsr     c5_ultima
        sta     c5_pag+63
        lda     #2                      ; c5_perfil_abrir (cb_ovl.s, ranura $81; 1.3.0.62): si falla, sin perfil
        jsr     c5_cb
        ; ---- CHR que cabe: de una vez (en los huecos 0-63)
        lda     mj_chr8
        beq     @prg                    ; CHR-RAM
        cmp     #65
        bcs     @prg
        sta     c5_i                    ; bancos de 8 KiB que se copian
        lda     mj_prg16                ; desde el sector PRG / 512 = prg16 x 32
        jsr     c5_x32
        jsr     mj_nada
        lda     c5_i                    ; x 8192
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
        bcc     :+
        jmp     mj_err
:
        ; ---- PRG que cabe: el trozo 0
@prg:   lda     mj_prg16
        cmp     #33
        bcs     @hueco
        lda     #0
        jsr     mj_trozo
        bcc     :+
        jmp     mj_err
:
        ; ---- lo que no cabe, hueco a hueco: la PRG (0-63) si no cabe, la CHR (64-127) si no cabe
@hueco: lda     #0
        sta     c5_i
@h:     ldx     c5_i
        jsr     c5_grande_h             ; Z = 0 si la mitad de c5_i no cabe
        beq     @hs
        ldx     c5_i
        jsr     c5_vacio
        beq     @hs
        pha
        txa
        and     #63
        tax
        pla
        jsr     c5_cargar
        bcc     :+
        jmp     mj_err
:
@hs:    inc     c5_i
        bpl     @h
        ; ---- la tabla: 0-127 PRG, 128-255 CHR; lo que cabe, con máscara; lo que no, solo lo cargado (abajo)
        lda     #0
        jsr     c5_indice
        sta     c5_i
@t:     ldx     c5_i
        jsr     c5_grande
        bne     @t0                     ; no cabe: fuera (abajo se ponen las que hay)
        lda     mj_chr8                 ; CHR-RAM: los huecos 0-63
        ldx     c5_i
        bpl     :+
        tay
        bne     :++
        lda     #64
        bne     :++
:       lda     mj_prg16                ; PRG: bancos de 8 KiB = prg16 x 2
        asl
:       sec                             ; cabe entera: página & (bancos - 1), siempre cargada
        sbc     #1
        and     c5_i
        ora     #$80
        bne     @tw
@t0:    lda     #0
@tw:    jsr     c5_tabla
        inc     c5_i
        bne     @t
        ldx     #0                      ; las cargadas hueco a hueco: tabla[página] = $80 + hueco
@tc:    stx     c5_i
        jsr     c5_grande_h
        beq     @tn
        ldx     c5_i
        jsr     c5_vacio
        beq     @tn
        jsr     c5_indice
        lda     c5_i
        and     #63
        ora     #$80
        jsr     c5_tabla
@tn:    ldx     c5_i
        inx
        bpl     @tc
        lda     #REG_C_REF              ; sin bits de uso
        sta     REG_SEL
        sta     REG_DAT
        lda     mj_prg16                ; los regs 132 y 133 tapan lo que cabe en la SRAM
        cmp     #33
        bcc     :+
        lda     #32
        sta     l_prg16
:       lda     mj_chr8
        cmp     #65
        bcc     :+
        lda     #64
        sta     l_chr8
:       clc
        rts
@err:   jmp     mj_err

; X = página de la tabla (c5_grande: 0-127 PRG, 128-255 CHR) o sitio en c5_pag (c5_grande_h: 0-63 PRG, 64-127 CHR): Z = 0
; si es de la mitad que no cabe en la SRAM (PRG de más de 512 KiB, o CHR-ROM de más). Hasta la 1.3.0.64 los sitios se
; miraban como páginas: con la PRG que cabe y la CHR que no (Super Street Fighter 3), el juego paraba sin fin.
c5_grande_h:
        txa
        asl
        bmi     c5_gr_c
        bpl     c5_gr_p
c5_grande:
        txa
        bmi     c5_gr_c
c5_gr_p:
        lda     mj_prg16
        cmp     #33
        bcs     c5_gr_no
c5_gr_si:    lda     #0
        rts
c5_gr_c:
        lda     mj_chr8
        cmp     #65
        bcc     c5_gr_si
c5_gr_no:    lda     #1
        rts

; X = hueco (0-127, como en c5_pag): A = su página; Z = 1 si está vacío: $FF y, en los de CHR del 117 (64-127), $7F (la
; $FF es ahí la página 127).
c5_vacio:
        lda     c5_pag,x
        cpx     #64
        bcs     :+
        cmp     #$FF
        rts
:       cmp     #$7F
        rts

; A = la última página de PRG de 8 KiB (prg16 x 2 - 1)
c5_ultima:
        lda     mj_prg16
        asl
        sec
        sbc     #1
        rts

; ---------------------------------------------------------------------------------------------------- 117: el perfil
; EDFC/CACHE/<juego>.sc5 (la carpeta se crea si falta; hasta la 1.3.0.43, EDFC/SAVE; el nombre de la partida, partida.s,
; con la extensión .sc5), un sector: +0 "N8C5", +4 prg16,
; +5 chr8, +16 c5_pag (128). Lo abre (o lo crea) c5_perfil_abrir al lanzar y deja su sector en el banco 8 (PERFIL); cada
; página que falta (c5_falta) lo reescribe con lo que hay ahora en la caché (c5_perfil_grabar). Al volver a lanzar el
; juego, la caché empieza con lo que tenía (sin las paradas del principio). Los datos de la partida del juego (pt_lba ..
; pt_sect_nueva) y la extensión se guardan y se reponen: la partida con pila sigue siendo la suya.
PERFIL    = $6278               ; banco 8 (con pila, en el hueco libre entre N8GT y N8GG): +0 = $C5 si +1..+4 = el sector
PF_GUARDA = 24                  ; pt_carp (2), pt_dclus (4), pt_eclus (4), pt_lba (4), pt_idx (1), pt_clus (4), pt_tam (4) y
                                ; pt_sect_nueva (1), seguidos (partida.s)

; Escribe el perfil (si se abrió al lanzar) con la caché de ahora. Usa `sector`.
c5_perfil_grabar:
        lda     PERFIL
        cmp     #$C5
        bne     @r
        bit     sector+402              ; +402 bit 6: la caché del principio es siempre la del archivo
        bvs     @r
        ldx     #3                      ; (`sector` ya es el perfil o ceros: c5_gleer; los grupos de +144 se quedan)
:       lda     pf_firma,x
        sta     sector,x
        lda     PERFIL+1,x
        sta     sd_lba,x
        dex
        bpl     :-
        lda     mj_prg16
        sta     sector+4
        lda     mj_chr8
        sta     sector+5
        ldx     #127
:       jsr     c5_vacio                ; en el archivo, vacío = $FF en los dos lados
        bne     :+
        lda     #$FF
:       sta     sector+16,x
        dex
        bpl     :--
        jsr     grabar_sector
@r:     rts

pf_firma:   .byte "N8C5"

; 117 (1.3.0.45): `sector` = el perfil de esta ROM (firma y tamaños), con sus grupos en +144; si no hay, ceros (sin
; grupos ni páginas fijas), y c5_g = el grupo de la página que falta (mj_ven). Al empezar cada parada: el reloj de
; c5_meter no saca las páginas fijas ni las del grupo c5_g (ni las que ya están ni las que se van cargando).
c5_gleer:
        lda     #0
        sta     cn_fl
        sta     cn_fl+1
        sta     cn_sig
        inc     cn_vez
        lda     PERFIL
        cmp     #$C5
        bne     @cero
        lda     #0
        jsr     pf_lba
        jsr     pf_ok
        bcc     c5_listas
@cero:  ldx     #0
        txa
:       sta     sector,x
        sta     sector+256,x
        inx
        bne     :-
; ---------------------------------------------------------------------------------------------------- 117: listas
; (1.3.0.64; sustituye a los niveles de la 1.3.0.60) c5_g = el grupo de la página que falta (+144 del perfil, $FF =
; ninguno) o, con un perfil con listas (+8 = 'T'), 1 = todas las páginas de las listas que tocan ahora: +144 se rehace en
; cada parada. Una lista son 32 bytes, un bit por página (0-127 PRG, 128-255 CHR), 16 por sector, desde el sector 1 del
; archivo (seguido: generarlo con tools/multijuego/listas_a_sc5.py). En +400 del sector 0 (PL_*):
;   +0 cuántas claves; +1 la lista común (siempre entra); +2 bit 7 = aprender; +3/+4 una variable de la RAM del juego y
;   +5/+6 los dos valores con los que se usan las listas (dirección 0 = siempre); +7 bit 7 = la primera clave que da una lista es la única;
;   +2 bit 6 = no guardar la caché de ahora en el archivo; y en +8, 5 bytes por clave:
;   dirección (2), máscara, primera lista y cuántas hay (un valor de más no pone nada).
; Mortal Kombat 4: el jugador 1 ($59), el rival ($5A) y el escenario ($465), solo en el «VS» y en la pelea ($46).
; Aprender: la página que faltaba y no estaba en ninguna lista se apunta en la de la última clave (Mega Man 7: el nivel).
CN_RAM_BANCO = 129
CN_APR   = 56                   ; aprender: hasta tantas páginas por lado (la lista y la común)
CN_JUSTO = 59                   ; con tantas, las listas solo mandan en la primera parada (cn_fl)
T_PL     = T_RUT + $100                ; zona de trabajo: copia de +400 (28 bytes) y el conjunto de páginas (32)
T_BM     = T_RUT + $120
c5_listas:
        ldx     mj_ven
        lda     sector+144,x
        and     #$7F
        bne     :+
        lda     #$FF
:       sta     c5_g
        lda     sector+8
        cmp     #'T'
        beq     :+
@r0:    lda     #1
        sta     cn_vez
        rts
:       ldx     #31
:       lda     sector+400,x
        sta     T_PL,x
        lda     #0
        sta     T_BM,x
        lda     cn_leer,x               ; (la lectura de la RAM del juego, a T_RUT: cambia el banco de $6000-$7FFF)
        sta     T_RUT,x
        dex
        bpl     :-
        stx     c5_g                    ; $FF
        stx     cn_k                    ; la última lista
        lda     T_PL+4
        ora     T_PL+3
        beq     @si
        ldy     #3
        jsr     cn_ram
        cmp     T_PL+5
        beq     @si
        cmp     T_PL+6
        bne     @r0
@si:    lda     T_PL+1
        jsr     cn_junta
        lda     #8
        sta     c5_gi
@k:     dec     T_PL
        bmi     @ya
        ldy     c5_gi
        jsr     cn_ram
        ldy     c5_gi
        and     T_PL+2,y
        cmp     T_PL+4,y
        bcs     :+
        adc     T_PL+3,y
        sta     cn_k
        jsr     cn_junta
        bit     T_PL+7                  ; la primera clave que da una lista y ya está
        bmi     @ya
:       lda     c5_gi
        adc     #4                      ; (acarreo = 1 o la suma se queda en 4: cn_junta y bcs lo dejan a 1)
        sta     c5_gi
        bne     @k
@ya:    ldx     mj_ven                  ; ¿la que falta estaba?
        jsr     cn_bit
        bne     @esta
        lda     cn_k                    ; no: apuntarla en la última lista
        bmi     @esta                   ; (ninguna)
        bit     T_PL+2
        bpl     @esta
        lda     mj_ven                  ; si queda sitio para que el reloj gire (CN_APR; las de la parada de antes)
        asl
        lda     #0
        rol
        tax
        lda     cn_n,x
        cmp     #CN_APR
        bcs     @esta
        lda     cn_k
        jsr     cn_sector
        bcs     @esta
        ldx     mj_ven
        jsr     cn_bit                  ; Y = byte, A = 0; el bit, en c5_bit
        tya
        ora     cn_y
        tay
        lda     c5_bit
        ldx     cn_k
        jsr     cn_pone
@esta:  lda     #0
        jsr     pf_lba
        jsr     pf_ok                   ; otra vez el sector 0
        bcs     @mal
        ldx     #0
        stx     cn_n
        stx     cn_n+1
:       jsr     cn_bit
        beq     :+
        txa                             ; (y cuántas hay de cada lado)
        asl
        lda     #0
        rol
        tay
        lda     cn_n,y
        adc     #1
        sta     cn_n,y
        lda     #1
:       sta     sector+144,x
        inx
        bne     :--
        lda     cn_sig                  ; ¿otras listas? (otro nivel, otro personaje): lo que se usó antes ya no cuenta
        cmp     cn_ant
        beq     @igual
        sta     cn_ant
        ldx     #15
        lda     #0
:       sta     c5_ref,x
        dex
        bpl     :-
        lda     #$80                    ; (la última página de PRG, la del hueco 63, no sale nunca)
        sta     c5_ref+7
        ldx     #1
        stx     cn_vez
        bne     @g
@igual: ldx     #1                      ; las mismas, y casi no caben: sin recargar en cada parada lo que falte de ellas, que
:       lda     cn_n,x                  ; el juego pararía sin fin (Mega Man 7, Shade Man, 1.3.0.73)
        cmp     #CN_JUSTO
        ror     cn_fl,x
        dex
        bpl     :-
@g:
        lda     #1
        sta     c5_g
        ldx     mj_ven
        sta     sector+144,x
@r:     rts
@mal:   lda     #0                      ; no se leyó: sin perfil desde ahora (c5_perfil_grabar pisaría el bueno)
        sta     PERFIL
        jmp     c5_gleer

; La lista A, al conjunto. Acarreo = 1 al salir.
cn_junta:
        pha
        asl     cn_sig
        adc     cn_sig
        sta     cn_sig
        pla
        jsr     cn_sector
        bcs     @r
        lda     #0
        sta     c5_i
@l:     ldy     cn_y
        lda     sector,y
        bit     cn_alta
        bpl     :+
        lda     sector+256,y
:       ldx     c5_i
        ora     T_BM,x
        sta     T_BM,x
        inc     cn_y
        inx
        stx     c5_i
        cpx     #32
        bne     @l                      ; (cpx con X = 32: acarreo = 1)
@r:     rts

; Lee el sector de la lista A: cn_y = dónde empieza (byte bajo) y cn_alta bit 7 = en la mitad alta. Acarreo = 1 si falla.
cn_sector:
        pha
        asl
        asl
        asl
        asl
        sta     cn_alta                 ; bit 3 de la lista, al 7
        asl
        sta     cn_y
        pla
        lsr
        lsr
        lsr
        lsr
        clc
        adc     #1
        jsr     pf_lba
        jmp     leer_sector

; X = página: A (y Z) = su bit en el conjunto; Y = su byte, c5_bit = el bit. Conserva X.
cn_bit: txa
        and     #7
        tay
        lda     bits,y
        sta     c5_bit
        txa
        lsr
        lsr
        lsr
        tay
        lda     T_BM,y
        and     c5_bit
        rts

; sd_lba = el primer sector del perfil + A
pf_lba: clc
        adc     PERFIL+1
        sta     sd_lba
        ldx     #0
:       lda     PERFIL+2,x
        adc     #0
        sta     sd_lba+1,x
        inx
        txa
        eor     #3                      ; (no toca el acarreo)
        bne     :-
        rts

cn_pone:                                ; el bit A en el byte Y del sector (mitad cn_alta) y a la SD
        bit     cn_alta
        bmi     :+
        ora     sector,y
        sta     sector,y
        jmp     grabar_sector
:       ora     sector+256,y
        sta     sector+256,y
        jmp     grabar_sector

cn_ram: ldx     T_PL,y                  ; A = la variable del juego cuya dirección está en T_PL+Y: su RAM ($0001-$07FF,
        lda     T_PL+1,y                ; guardada en el banco 9) o el primer banco de su WRAM ($6000-$7FFF, el banco 0)
        ldy     #0
        cmp     #$60
        bcs     :+
        ora     #$60
        ldy     #9
:       sta     T_RUT + CN_HI
        sty     T_RUT + CN_BK
        jmp     T_RUT
cn_leer:                                ; (en T_RUT) A = el byte X de la RAM del juego guardada (banco 9, $6000 + dirección)
        lda     #CN_RAM_BANCO
        sta     REG_SEL
cn_bk:  lda     #9
        sta     REG_DAT
cn_lda: lda     $6000,x
        ldy     #8                      ; el banco del OS
        sty     REG_DAT
        ldy     #0
        sty     REG_SEL
        rts
CN_LEN = * - cn_leer
        .assert CN_LEN <= 32, error, "cn_leer se copia con 32 bytes"
CN_HI  = cn_lda + 2 - cn_leer
CN_BK  = cn_bk + 1 - cn_leer

; Lee el sector sd_lba y mira si es un perfil de esta ROM (firma y tamaños). Acarreo = 0 si lo es.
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

; 117 (1.3.0.45): las demás páginas del grupo de la que faltaba (mj_ven), en la misma parada. +144 del perfil: un byte
; por página (0-127 PRG, 128-255 CHR, como $5FF9): bits 6-0 = grupo (0 = ninguno), bit 7 = fija (el reloj no la saca).
; Los grupos salen de las mediciones de EmuDrive (tools/multijuego/bancos_a_sc5.py): un luchador, un escenario, el menú.
; Acarreo = 1 si falla.
c5_grupo:
        lda     c5_g
        bmi     @fin
        lda     cn_vez
        and     #3
        beq     @fin
        lda     #0
        sta     c5_gi
@l:     ldx     c5_gi
        lda     sector+144,x
        and     #$7F
        cmp     c5_g
        bne     @s
        ldy     #0
        txa
        bpl     :+
        iny
:       lda     cn_fl,y
        bmi     @s
        txa
        jsr     c5_meter
        bcs     @r
@s:     inc     c5_gi
        bne     @l
@fin:   clc
@r:     rts

; mj_salto = A x 16 (c5_x16) o A x 32 (c5_x32) (A < 128)
c5_x16: ldx     #4
        .byte   $2C                     ; (BIT abs: se salta el ldx #5)
c5_x32: ldx     #5
        pha
        lda     #0
        sta     mj_salto+1
        pla
@x:     asl
        rol     mj_salto+1
        dex
        bne     @x
        sta     mj_salto
        rts

; A = página (bit 7 = CHR), X = hueco: la copia de la ROM a ese hueco. Una página más allá de la ROM es la que se repite
; (bancos & (tamaño - 1)). Acarreo = 1 si falla.
c5_cargar:
        stx     c5_hueco
        ldx     mj_mapper               ; el 63 y el 176: todo PRG (páginas 0-255)
        cpx     #5
        bne     @prg
        cmp     #$80                    ; ¿CHR? (bit 7 de la página; stx no toca los indicadores)
        bcc     @prg
        jmp     @chr
@prg:   sta     c5_pagina               ; página mod prg16 (el 63: 192 páginas, no es potencia de 2; 4 MiB: 256, todas)
        ldx     mj_mapper               ; el MMC5 (117): páginas de 8 KiB
        cpx     #5
        beq     @p8
        ldx     mj_prg16+1
        bne     :+
@mod:   cmp     mj_prg16
        bcc     :+
        sbc     mj_prg16
        bcs     @mod
:       jsr     c5_x32                  ; sector = página x 32
        jsr     mj_nada
        lda     m45_mitad               ; 115: páginas seguidas (fk_ventana; 0 = una)
        bne     :+
        lda     #1
:       lsr                             ; x 16 KiB (prg_rest+1 = 0)
        ror     prg_rest+1
        lsr
        ror     prg_rest+1
        sta     prg_rest+2
        lda     c5_hueco                ; bancos de 2 KiB: hueco x 8
        asl
@x4:    asl
        asl
        sta     banco_prg
        ldx     #REG_PRG
        stx     REG_SEL
        sta     REG_DAT
        lda     #0
        sta     lz_dst
        lda     #>VENTANA
        sta     lz_dst+1
        lda     c176_b                  ; el 176 de más de 4 MiB: su bloque (8192 sectores cada uno; 0 en los demás)
        asl
        asl
        asl
        asl
        asl
        adc     mj_salto+1
        sta     mj_salto+1
        lda     mj_mapper
        cmp     #176
        beq     :+
        jmp     mj_copiar
:       jsr     mj_copiar               ; el 176: el arreglo del 160-in-1 en la página recién copiada
        bcs     @cf
        lda     c5_pagina               ; (solo la $7F y la $FF; c176_parche está en cb_ovl.s, ranura $81, desde la 1.3.0.66)
        cmp     #$FF
        beq     @arr
        cmp     #$7F
        bne     :+
@arr:   lda     #3
        jsr     c5_cb
:       clc
@cf:    rts
@p8:    lda     mj_prg16                ; página mod prg8 (prg16 x 2: hasta 128)
        asl
        sta     mj_n
        lda     c5_pagina
:       cmp     mj_n
        bcc     :+
        sbc     mj_n
        bcs     :-
:       jsr     c5_x16                  ; sector = página x 16
        jsr     mj_nada
        lda     #$20                    ; 8 KiB
        sta     prg_rest+1
        lda     c5_hueco                ; bancos de 2 KiB: hueco x 4
        jmp     @x4
@chr:   and     #$7F                    ; sector = prg16 x 32 + página x 16
        sta     c5_pagina
        ldx     mj_chr8
        dex
        txa
        and     c5_pagina
        ldx     #0                      ; página x 16 (11 bits)
        stx     mj_n+1
        ldx     #4
@x16:   asl
        rol     mj_n+1
        dex
        bne     @x16
        sta     mj_n
        lda     mj_prg16
        jsr     c5_x32
        clc
        lda     mj_salto
        adc     mj_n
        sta     mj_salto
        lda     mj_salto+1
        adc     mj_n+1
        sta     mj_salto+1
        jsr     mj_nada
        lda     #$20                    ; 8 KiB
        sta     chr_rest+1
        lda     c5_hueco                ; bancos de 4 KiB de la PPU: hueco x 2 + 1 (tramo_chr: el anterior y este)
        asl
        ora     #1
        sta     banco_chr
        jsr     tramo_chr
        jmp     mj_copiar

; La página que falta ($5FF9, ya en mj_ven): un hueco con el reloj, fuera de la tabla lo que había, la copia y la tabla.
; Acarreo = 1 si falla.
c5_falta:
        lda     mj_mapper
        bne     :+
        lda     #7                      ; ob_falta
        jmp     ob_ir
:       ldx     #15                     ; los bits de uso
@r:     lda     C5_REF,x
        sta     c5_ref,x
        dex
        bpl     @r
        lda     mj_mapper
        cmp     #5                      ; el MMC5 (117): `sector` = el perfil con sus grupos, y el grupo (c5_gleer)
        bne     :+
        jsr     c5_gleer
:
        ldy     #0                      ; Y = 0 PRG, 1 CHR (el 63 y el 176: siempre PRG)
        lda     mj_mapper
        cmp     #176
        bne     :+
        jsr     c176_ventana            ; el 160-in-1: la ventana del juego, al lanzarlo
        bcs     @fin
        ldy     #0
        beq     @prg
:       cmp     #5                      ; el 63 y el 162: también siempre PRG
        bne     @prg
        lda     mj_ven
        bpl     @prg
        iny
@prg:   lda     mj_ven
        jsr     c5_meter
        bcs     @fin
        lda     mj_mapper               ; el MMC5 (117): el resto de su grupo y el perfil con la caché de ahora
        cmp     #5
        bne     :+
        jsr     c5_grupo
        bcs     @fin
        jsr     c5_perfil_grabar        ; (si falla, da igual)
:
        lda     #REG_C_REF              ; bits de uso a cero
        sta     REG_SEL
        sta     REG_DAT
        ldx     #REG_TROZO              ; nada pendiente
        stx     REG_SEL
        sta     REG_DAT
        clc
@fin:   rts

; A = página, Y = 0 PRG / 1 CHR: si no está ya, un hueco con el reloj (ni con el bit de uso ni, en el 160-in-1, con una
; página de la ventana del juego), fuera de la tabla lo que había, la copia y la tabla. Acarreo = 1 si falla.
c5_meter:
        sta     c5_pide
        sty     c5_y
        tya                             ; c5_k: Y, más 2 con el MMC5 (117: 64 huecos de PRG; tablas c5_mask/roff/poff)
        ldx     mj_mapper
        cpx     #5
        bne     :+
        ora     #2
:       sta     c5_k
        tay                             ; ¿ya está? (el 160-in-1, al cargar su ventana; el 117, al cargar un grupo):
        lda     c5_pide                 ; los huecos c5_poff .. c5_poff + c5_mask de c5_pag (63, 162 y 176: $FF es,
        cmp     #$FF                    ; como un hueco vacío: no se mira)
        bne     :+
        cpy     #2
        bcc     @no
:
        lda     c5_poff,y
        sta     c5_i
        clc
        adc     c5_mask,y
        tax
@ya:    lda     c5_pag,x
        cmp     c5_pide
        bne     :+
        clc
        rts
:       cpx     c5_i
        beq     @no
        dex
        bpl     @ya
@no:    lda     #128                    ; como mucho dos vueltas del reloj
        sta     c5_vueltas
@busca: ldy     c5_y
        lda     c5_mano,y               ; el hueco candidato
        sta     c5_hueco
        clc                             ; la manecilla avanza
        adc     #1
        ldx     c5_k
        and     c5_mask,x
        sta     c5_mano,y
        ldy     c5_k                    ; (desde aquí, Y = c5_k)
        lda     c5_hueco                ; su bit de uso: byte c5_roff + hueco / 8, bit hueco & 7
        and     #7
        tax
        lda     bits,x
        sta     c5_bit
        lda     c5_hueco
        lsr
        lsr
        lsr
        clc
        adc     c5_roff,y
        tax
        stx     c5_rx
        lda     c5_ref,x
        and     c5_bit
        bne     @otro
        tya                             ; la ventana del juego (160-in-1; c176_n = 0 en los demás): se queda (c5_k = 0: la PRG de 32 huecos)
        bne     @k
        ldx     c5_hueco
        lda     c5_pag,x
        sec
        sbc     c176_lo
        cmp     c176_n
        bcs     @libre
        bcc     @otro
@k:     cpy     #2                      ; el MMC5 (117): se quedan las páginas fijas del perfil (bit 7) y las del grupo
        bcc     @libre                  ; que se está cargando (c5_g)
        lda     c5_hueco
        ora     c5_poff,y
        tax
        jsr     c5_vacio                ; vacío (hasta la 1.3.0.73, un hueco vacío de CHR pasaba por la página 127: con ella
        beq     @libre                  ; en la lista, no se usaba y las demás se echaban unas a otras sin fin)
        tax
        lda     cn_vez                  ; una de cada cuatro paradas, el reloj sin listas: si no, con pocos huecos fuera de
        and     #3                      ; ellas, las páginas que no están en ninguna se echarían unas a otras sin fin
        beq     @libre
        lda     sector+144,x
        bmi     @otro
        cmp     c5_g
        bne     @libre
@otro:  dec     c5_vueltas
        bne     @busca
        lda     c5_pide                 ; (1.3.0.61) sin hueco libre: solo la página que faltaba saca una que se usa; las
        cmp     mj_ven                  ; demás (las de un grupo o un nivel) se quedan sin cargar, para no echar la que
        bne     @nada                   ; faltaba ni una fija (y que el juego no vuelva a parar sin fin)
@libre: ldx     c5_rx                   ; su bit de uso, ya en la copia: lo siguiente de esta parada no lo saca
        lda     c5_ref,x
        ora     c5_bit
        sta     c5_ref,x
        lda     c5_hueco                ; X = sitio en c5_pag (hueco < c5_poff o c5_poff = 0)
        ora     c5_poff,y
        sta     c5_i
        tax
        jsr     c5_vacio                ; la página de antes, fuera de la tabla
        beq     :+
        jsr     c5_indice
        lda     #0
        jsr     c5_tabla
:       lda     c5_pide
        ldx     c5_hueco
        jsr     c5_cargar
        bcs     @fin
        lda     c5_pide                 ; la nueva, en la tabla
        jsr     c5_indice
        lda     c5_hueco
        ora     #$80
        ora     c176_t
        jsr     c5_tabla
        ldx     c5_i
        lda     c5_k                    ; el 176: el bloque de 4 MiB de la página de cada hueco, en c5_pag + 32 (cb_ovl.s)
        bne     :+
        lda     c176_t
        sta     c5_pag+32,x
:       lda     c5_pide
        sta     c5_pag,x
@nada:  clc
@fin:   rts

; El 176 con el arreglo del 160-in-1: en la primera parada desde la rutina del lanzador (su copia en $E613-$E633, cuando
; copia los gráficos), la ventana del juego elegido según su descriptor ($0200-$0209 en la RAM guardada: +3 modo,
; +4 página de 16 KiB). Se cargan las páginas de la ventana que falten y el reloj ya no las saca: si no, la copia de los
; gráficos las echa y el juego para a cargarlas al entrar en cada nivel. Acarreo = 1 si falla.
; Los demás 176 (1.3.0.66): fk_ventana (cb_ovl.s) saca la ventana del modo y del bloque que da la FPGA en $5FFC.
c176_ventana:
        lda     mj_p176
        bne     @160
        lda     #5
        jsr     c5_cb
        clc
        lda     m45_mitad               ; la ventana entera, con una sola lectura de la tarjeta, a huecos seguidos
        beq     :+
        lda     c176_lo
        ldx     c5_hueco
        jsr     c5_cargar
        lda     #0
        sta     m45_mitad
:       rts
@160:
        lda     c176_n
        bne     @sal
        lda     mj_ven+5                ; por donde iba el juego
        cmp     #$E6
        bne     @sal
        lda     mj_ven+4
        cmp     #$13
        bcc     @sal
        cmp     #$34
        bcc     @si
@sal:   clc
        rts
@si:
        ldx     #(TR_R2_LEN - 1)        ; lectura de la RAM guardada, de la página $0200
:       lda     m45_tr_r2,x
        sta     T_RUT,x
        dex
        bpl     :-
        lda     #$62
        sta     T_RUT + TR_R2_HI
        ldx     #6                      ; el descriptor, de los suyos: +6 $FF, +7 $07, modo 1-4
        jsr     T_RUT
        cmp     #$FF
        bne     @nada
        ldx     #7
        jsr     T_RUT
        cmp     #$07
        bne     @nada
        ldx     #3
        jsr     T_RUT
        and     #7
        beq     @nada
        cmp     #5
        bcs     @nada
        tax
        lda     c176_tam - 1,x
        sta     c176_n
        ldx     #4
        jsr     T_RUT
        sta     c176_k
        ldx     c176_n                  ; la primera: la página & ~(n - 1)
        dex
        txa
        eor     #$FF
        and     c176_k
        sta     c176_lo
        lda     #0
        sta     c176_k
@p:     lda     c176_lo
        clc
        adc     c176_k
        ldy     #0
        jsr     c5_meter
        bcs     @f
        inc     c176_k
        lda     c176_k
        cmp     c176_n
        bcc     @p
@nada:  clc
@f:     rts
c176_tam: .byte 16, 8, 1, 2             ; páginas de la ventana en los modos 1-4 (256, 128, 16 y 32 KiB)

c5_mask: .byte 31, 63, 63, 63           ; por c5_k: PRG y CHR (63, 162, 176) y PRG y CHR del MMC5 (117)
c5_roff: .byte 0, 4, 0, 8
c5_poff: .byte 0, 32, 0, 64
bits:    .byte 1, 2, 4, 8, 16, 32, 64, 128

; ---------------------------------------------------------------------------------------------------- mj_recargar
mjo_recargar:
        lda     mj_ok
        beq     @mal
        ldx     #6                      ; la ventana de la FPGA ($5FF9-$5FFF) antes de tocar nada
@v:     lda     MJ_VEN+1,x
        sta     mj_ven,x
        dex
        bpl     @v
        jsr     c5_es
        bne     @trozo
        jsr     c5_falta                ; 117 y 113: la página que falta
        bcc     @sigue
        rts
@trozo: lda     mj_mapper               ; 114: la mitad de la CHR que pide R2 (lanzador general)
        cmp     #45
        bne     :+
        jsr     m45_chr
        bcs     @mal
:       lda     mj_ven                  ; el trozo pedido (bit 7: pedido desde la RAM)
        and     #$3F
        cmp     mj_ven+6                ; el trozo que ya está en la SRAM ($5FFF; el 45 y el 268 lo piden desde la RAM:
        bne     @copia                  ; los menús parcheados): solo el reg 144 (borra lo pendiente), sin copiarlo
        sta     mj_pedido
        ldx     #REG_TROZO
        stx     REG_SEL
        sta     REG_DAT
        jmp     @sigue
@copia: jsr     mj_trozo
        bcc     @sigue
@mal:   rts
@sigue: ldx     #REG_MAPPER_HI          ; el submapper y el mapper alto (la vuelta los borra); el reg 131, al final
        stx     REG_SEL
        lda     mj_n20
        sta     REG_DAT
        lda     $5FF7                   ; save states activos: el bit 3 del reg 9 (ss.s), que arranque.s ha quitado
        lsr
        bcc     :+
        lda     #9                      ; (reg 9 = 9)
        sta     REG_SEL
        sta     REG_DAT
:       ldx     #(ST_LEN - 1)           ; el trozo de la pila, completo
@s:     lda     stub,x
        sta     T_STUB,x
        dex
        bpl     @s
        lda     mj_mapper
        sta     T_STUB + (st_map - stub) ; (A = mj_mapper) el 228 (112.RBF): la escritura que eligió el banco; los demás no la
        cmp     #228                    ; necesitan (se queda el BIT $0000 de la plantilla)
        bne     @ctrl
        lda     mj_ven+1
        sta     T_STUB + (st_dir - stub)
        lda     mj_ven+2
        sta     T_STUB + (st_dir - stub) + 1
        lda     mj_ven+3
        sta     T_STUB + (st_dato - stub)
        lda     #$8D                    ; STA
        sta     T_STUB + (st_op - stub)
@ctrl:  jsr     c5_es                   ; con la caché (117, 113, 115): su PPUCTRL ($5FFA; con la NMI) y su PPUMASK; los
        beq     @con                    ; demás, 0 como hasta ahora, salvo en la parada de la salida de un save state (bit 7
        bit     $5FF7                   ; de $5FF7): el juego sigue donde estaba y nadie más le encendería la NMI
        bpl     :+
@con:   lda     $5FF0
        sta     T_STUB + (st_ctrl - stub)
        lda     $5FF1
        sta     T_STUB + (st_mask - stub)
        lda     #<(st_vb - (st_esp + 1))
        sta     T_STUB + (st_esp - stub)
:       lda     mj_ven+4                ; por donde seguía el juego ($8000-$FFFF; en la RAM, tal cual)
        sta     T_STUB + (st_pc - stub)
        lda     mj_ven+5
        sta     T_STUB + (st_pc - stub) + 1
        lda     e_s                     ; los registros del juego
        sta     T_STUB + (st_s - stub)
        lda     e_p
        sta     T_STUB + (st_p - stub)
        lda     e_a
        sta     T_STUB + (st_a - stub)
        lda     e_x
        sta     T_STUB + (st_x - stub)
        lda     e_y
        sta     T_STUB + (st_y - stub)
        lda     e_s                     ; el trozo acaba en $0100 + S - 5: el pha de dentro escribe en $0100 + S y una NMI
        sec                             ; justo tras el PPUCTRL guarda 3 bytes por debajo sin pisarlo
        sbc     #(ST_LEN + 4)
        bcs     :+
        lda     #0                      ; (pila casi llena: no pasa en los juegos medidos)
:       sta     T_DEST
        sta     T_VEC
        lda     #$01
        sta     T_VEC+1
        ldx     #(RUT_LEN - 1)          ; la rutina final, a la zona de trabajo
@r:     lda     rutina,x
        sta     T_RUT,x
        dex
        bpl     @r
        lda     #1
        sta     en_juego                ; un RESET en el juego vuelve al menú como siempre
        lda     #<nada                  ; la NMI del OS, a un RTI (lanzar.s, @salto)
        sta     $FFFA
        lda     #>nada
        sta     $FFFB
        jmp     T_RUT

; Corre en T_RUT (solo direcciones fijas: se puede copiar): la RAM del juego desde el banco 9, el trozo a su pila y salto.
rutina: lda     #REG_RAM_BANCO
        sta     REG_SEL
        lda     #9
        sta     REG_DAT
        ldx     #0
@r:     lda     $6000,x
        sta     a:$0000,x
        lda     $6100,x
        sta     $0100,x
        lda     $6200,x
        sta     $0200,x
        lda     $6300,x
        sta     $0300,x
        lda     $6400,x
        sta     $0400,x
        lda     $6500,x
        sta     $0500,x
        lda     $6600,x
        sta     $0600,x
        lda     $6700,x
        sta     $0700,x
        inx
        bne     @r
        ldx     T_DEST
        ldy     #0
@s:     lda     T_STUB,y
        sta     $0100,x
        inx
        iny
        cpy     #ST_LEN
        bne     @s
        lda     #REG_MAPPER
        sta     REG_SEL
        jmp     (T_VEC)
rutina_fin:
RUT_LEN = rutina_fin - rutina

; Plantilla del trozo que va a la pila del juego (T_STUB): reg 131 = el mapper (desde aquí $8000-$FFFF es el juego), la
; escritura del 228, los registros y el salto.
stub:
st_map = * + 1
        lda     #0
        sta     REG_DAT
st_dato = * + 1                         ; el 228: la escritura que eligió el banco (st_op = STA); los demás, nada: BIT $0000
        lda     #$FF                    ; (hasta la 1.3.0.43 aquí se escribía $FF en $4017, la secuencia de la APU: desde la
st_op:                                  ; 1.3.0.44 una parada no toca el sonido del juego, arranque.s)
st_dir = * + 1
        bit     a:$0000
st_s = * + 1
        ldx     #$FD
        txs
st_p = * + 1
        lda     #0
        pha
st_vb:  bit     PPUSTATUS               ; sin VBlank pendiente: la NMI (si el PPUCTRL la enciende) no entra ya; el MMC5
st_esp = * + 1                          ; espera además al comienzo del VBlank (bpl st_vb): el juego sigue con un
        bpl     * + 2                   ; fotograma entero por delante y sin otra NMI encima (los demás: bpl +0)
st_mask = * + 1                         ; el MMC5: su PPUMASK ($5FFB); los demás, 0 como hasta ahora
        lda     #0
        sta     PPUMASK
st_ctrl = * + 1
        lda     #0
        sta     PPUCTRL
st_a = * + 1
        lda     #0
st_x = * + 1
        ldx     #0
st_y = * + 1
        ldy     #0
        plp
st_pc = * + 1
        jmp     $8000
stub_fin:
ST_LEN = stub_fin - stub
.assert T_STUB + ST_LEN <= T_DEST, lderror, "T_STUB pisa T_DEST"
.assert T_RUT + RUT_LEN <= T_STUB, lderror, "la rutina pisa T_STUB"
