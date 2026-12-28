; ss.s — save states (docs/save-states-diseno.md), parte 1 de 2: lo que se hace al lanzar un juego. GPL-3.0-or-later,
; código propio. Fases 1-3: los mappers de tools/bios/ss_mapas.py; teclas elegibles en Opciones (de fábrica Abajo+Start
; guarda, Arriba+Start carga y Arriba+Select abre el menú dentro del juego, con las ranuras 1-4); en la NES y en la Famicom.
;
; Overlay 2, junto a eeprom.s (segmento EEPOVL; overlay.s lo lee al banco 8, $7000): solo se usa al lanzar. Lo de durante el
; juego (las tablas de los mappers y ss_prog.s, incluidas aquí) es el overlay 4 (segmento SSOVL). Se llama una vez al lanzar cada .nes: gg.s lo encadena al
; final de los parches y trucos (lanzar.s: gg_aplicar) si la opción «Save states» está en Sí (N8OP +17, con +18 = suma +
; $A5). Entonces ss_preparar, si el mapper lo admite y la FPGA tiene el motor (versión 6):
;   1. busca o crea EDFC/STATES/<juego>.sst (el nombre de la partida, partida.s, con la extensión .sst; la carpeta se crea si
;      falta), contiguo, de 96 KiB = 4 ranuras de 24 KiB (con clústeres de 64 KiB, de 64 KiB: 2 ranuras). Lo apunta en el
;      banco 8 (SS_REG, ss.inc) con su número de ranuras. Si no se puede, el estado se queda solo en la PRG-RAM (zona B).
;   2. escribe en el motor las tres combinaciones de Opciones (N8OP +19..+22: opciones.s; si no cuadran, las de fábrica),
;      y escribe el programa del gancho y la salida
;      en la M4K, llena de $FF la copia de la paleta y activa los save states (reg 144 = 1) con el bit 3 del reg 9;
;   3. encadena el overlay 5 (ss_res.s), que copia el código residente y los textos a la zona de trabajo de la imagen del OS.
;      Vuelve a lanzar.s.

        .setcpu "6502"
        .include "os.inc"
        .include "ss.inc"
        .include "textos_ids.inc"

        .importzp sd_lba, sd_ptr
        .importzp nombre, dir_ent, clus, pp
        .importzp l_mapper, l_n20
        .import l_grande, mj_alta, l_cfg, l_chr8, l_cram, l_prg16
        .import pt_nom, pt_len, pt_lfn, pt_corto, pt_fin, pt_hash, corto_hash, pt_hallada, pt_col, pt_dclus, pt_eclus
        .import pt_clus, pt_tam, pt_sect_nueva, pt_ent, pt_sect, pt_eep, crear, igual_corto, igual_largo
        .import ent_carpeta, inc_lba, inc_clus4, ent_ptr
        .import lfn_val, fat_error, fat_spc, sector
        .import dir_abrir_raiz, dir_abrir, dir_abrir_c, dir_buscar, dir_siguiente, ent_clus, dir_lba
        .import arch_abrir, arch_contiguo, arch_lba, clus_a_lba
        .import dir_huecos, hc_n, hc_lba, hc_idx, lib_k, lib_ini, fat_libres, fat_fin_cadena, fat_grabar, fat_info_pista
        .import grabar_sector, leer_sector, ovl_entrada0
        .import ss_entrada

.macro copia4 destino, origen
        ldx     #3
:       lda     origen,x
        sta     destino,x
        dex
        bpl     :-
.endmacro

.macro bcs_l destino            ; bcs a un destino lejano
        bcc     :+
        jmp     destino
:
.endmacro

; ================================================================================================ al lanzar (banco 8, $7000)
        .segment "SSOVL"
        ovl_cabecera OVL_SS

; Mappers que se admiten y cómo se repone cada uno (tools/bios/ss_mapas.py; os/herramientas/ss_tablas.py): ss_mapas_num,
; ss_mapas_lo/_hi y las tablas, que interpreta ss_prog.s al cargar (este overlay se queda en el banco 8 durante el juego).
        .include "ss_tablas.inc"

        .segment "EEPOVL"               ; (detrás de eeprom.s, que lleva la cabecera y la tabla de saltos)
        .export ss_preparar
        ss_grupo2                       ; ss_admitidos (los del overlay 4 y detrás los de aquí), los números internos y las tablas
ss_4p:      .byte 78, 154, 137, 30, 77
ss_4p_fin:
ss_num:     .byte 0                     ; el mapper: l_mapper o, de 256 en adelante, su número interno

ss_preparar:
        ldx     l_grande                ; una ROM grande: el número interno va por el RBF
        beq     @peq
        lda     mj_alta                 ; (el 45 con dos mitades de CHR en la ROM: el estado no sabe cuál tocaba)
        bne     @no
        lda     ss_grandes - 111,x
        cpx     #113
        bne     @num
        ldy     l_n20                   ; (el 53 va como el 256)
        beq     @num
        lda     #53
        bne     @num
@peq:   lda     l_n20
        and     #$0F
        beq     @bajo
        cmp     #1                      ; de 256 a 511, los de ss_alias; de 512 en adelante, ninguno
        bne     @no
        lda     l_mapper
        ldx     #SS_ALIAS_N
        beq     @no
@al:    cmp     ss_alias_de - 1,x
        beq     @es
        dex
        bne     @al
@no:    rts
@es:    lda     ss_alias_a - 1,x
        bne     @num
@bajo:  lda     l_mapper
@num:   sta     ss_num
        lda     l_cfg                   ; 4 pantallas: no (las nametables no están en la CIRAM)
        and     #$08
        beq     :+
        lda     ss_num
        ldx     #ss_4p_fin - ss_4p      ; (en el 78 ese bit es el espejo de Holy Diver; en el 154, la marca de «espejo del mapper» de
@4p:    cmp     ss_4p - 1,x             ; Devil Man; en el 137, la de The Great Wall; en el 30 y el 77 las cuatro se guardan: ss_res.s, nt_extra)
        beq     :+
        dex
        bne     @4p
        rts
:
                                        ; (con 512 KiB de CHR-ROM, lo más que carga lanzar.s, la fuente va en su CHR: ss_res.s, prestada)
        lda     ss_num
        ldx     #SS_TODOS_N             ; (1..N: son más de 128)
@m:     cmp     ss_admitidos - 1,x
        beq     @si
        dex
        bne     @m
        rts
@si:    cmp     #5                      ; el MMC5 con CHR-RAM (ningún juego comercial): no, ese sitio de la ranura es de su banco 4
        bne     :+                      ; (con 512 KiB de CHR-ROM, Metal Slader Glory, es de la CHR prestada: ss_res.s, con_b_alto)
        lda     l_chr8
        beq     @no
        lda     l_grande                ; el 117: el residente usa los bancos 4-7 de la PRG-RAM; un juego de 64 KiB, sin save states
        beq     @motor
        lda     pt_sect_nueva
        bpl     @motor
        rts
:       cmp     #176                    ; el 176 (102 si es grande) y el 268 (62), con más de 8 KiB de CHR-RAM o sin declararla: no (el bloque guarda 8)
        beq     :+
        cmp     #62
        beq     :+
        cmp     #102
        bne     @motor
        lda     l_chr8                  ; (el 102 con CHR-ROM tiene además CHR-RAM, en otra página de la SRAM: no se guarda)
        bne     @no
:       lda     l_chr8
        bne     @motor
        lda     l_cram
        cmp     #$80
        bne     @no
@motor: ; ¿la FPGA tiene el motor? (en el modo OS conduce sus lecturas)
        lda     SS_FIRMA
        cmp     #$A5
        bne     @no
        lda     SS_VER
        cmp     #MOTOR_VER
        bne     @no
        cpx     #SS_MAPAS_N + 1         ; la tabla de reposición: las del grupo 1 están en el overlay 4; las otras, al banco 8
        bcc     @reg
        lda     ss_g2_lo - SS_MAPAS_N - 1,x
        sta     sd_ptr
        lda     ss_g2_hi - SS_MAPAS_N - 1,x
        sta     sd_ptr+1
        ldy     #SS_TABLA_N - 1         ; (el largo de la mayor: lo que sobre no se lee)
@t:     lda     (sd_ptr),y
        sta     SS_TABLA,y
        dey
        bpl     @t                      ; (SS_TABLA_N <= 128: ss_tablas.py lo comprueba)
@reg:
        ; el registro del banco 8: juego, sesión nueva, sin archivo (de momento)
        lda     SS_REG
        cmp     #'N'
        bne     :+
        lda     SS_REG+1
        cmp     #'8'
        bne     :+
        inc     SS_REG+14               ; (si no hay registro, la sesión empieza donde esté)
:       ldx     #3
@f:     lda     firma_reg,x
        sta     SS_REG,x
        dex
        bpl     @f
        inx                             ; (0)
        stx     SS_REG+4
        stx     SS_REG+16               ; la ranura 1
        inx
        stx     SS_REG+17
        lda     ss_num  
        sta     SS_REG+9
        lda     l_n20
        sta     SS_REG+10
        lda     l_cfg
        sta     SS_REG+11
        lda     l_chr8
        ldx     l_grande
        cpx     #117                    ; (el MMC5: 512 KiB de caché, y sin el banco alto de la PRG-RAM, con_b_alto)
        beq     @64
        cpx     #118                    ; (el OneBus: la CHR sale de la PRG y ocupa la SRAM entera, como 512 KiB)
        bne     :+
@64:
        lda     #64
:       sta     SS_REG+12
        lda     l_prg16
        sta     SS_REG+13
        ; el archivo (con pt_* de la partida guardados: lanzar.s los usa después para la marca de la partida)
        lda     #<pt_nom
        sta     pp
        lda     #>pt_nom
        sta     pp+1
        lda     #<GUARDA
        sta     sd_ptr
        lda     #>GUARDA
        sta     sd_ptr+1
        jsr     mover_pt
        jsr     archivo
        lda     #<GUARDA
        sta     pp
        lda     #>GUARDA
        sta     pp+1
        lda     #<pt_nom
        sta     sd_ptr
        lda     #>pt_nom
        sta     sd_ptr+1
        jsr     mover_pt
        jsr     teclas                  ; las combinaciones al motor
        jsr     motor                   ; el programa del gancho, la salida, la copia de la paleta y el reg 144
        lda     #OVL_SS2                ; el overlay 5: el residente y los textos (vuelve a lanzar.s)
        jmp     ovl_entrada0

; ---- El motor (ss_motor.v, versión 6): lee el mando en las lecturas del propio juego y solo engancha el NMI cuando hay
; acción: sin retraso en los demás fotogramas (issues #32, #34, #36). (SS_REG+15: si llegó el dato de la APU en el modo OS.
; Medido el 23-12-2026: las escrituras de la APU llegan a la FPGA también en la NES, con o sin el bit 3 del reg 9: lo que no
; llega sin el modo 00 son las lecturas de $4016. Así que en las dos consolas vale 1 y la APU se restaura.) Escribe el programa del gancho y el principio de la salida en la
; M4K, llena de $FF la copia de la paleta y activa los save states.
motor:
        lda     #0                      ; ($4009 no se usa: no suena)
        sta     SS_REG+15
        lda     #$A5
        sta     $4009
        cmp     SS_APU + 9
        bne     :+
        inc     SS_REG+15
:       ldx     #sondeo_fin - sondeo_ini - 1
@s:     lda     sondeo_ini,x
        sta     SS_SONDEO,x
        dex
        bpl     @s
        ldx     #2
@o:     lda     salida_ini,x
        sta     SS_SALIDA,x
        dex
        bpl     @o
        ldx     #sondeo_fin - sondeo_ini - 1   ; ¿llegó?
@v:     lda     SS_SONDEO,x
        cmp     sondeo_ini,x
        bne     @mal
        dex
        bpl     @v
        ldx     #31
        lda     #$FF
@p:     sta     SS_PAL,x
        dex
        bpl     @p
        ldx     #SS_COPIA_N             ; la copia del espía, a ceros
        lda     #0
@z:     sta     SS_COPIA - 1,x
        dex
        bne     @z
        lda     SS_REG+9                ; y, en el MMC5, los valores con que se enciende el chip (el juego puede no escribirlos)
        cmp     #5
        bne     :+
        ldx     #3                      ; $5100 = 3, $5102 = 1, $5103 = 2, $5104 = 3; $5117 = $FF
        stx     SS_COPIA + $10
        stx     SS_COPIA + $14
        dex
        stx     SS_COPIA + $13
        dex
        stx     SS_COPIA + $12
        lda     #$FF
        sta     SS_COPIA + $27
:       lda     SS_REG+9                ; y en el FDS, $408A = $E8 (la velocidad de las envolventes)
        cmp     #254
        bne     :+
        lda     #$E8
        sta     SS_COPIA + $7A
:       cmp     #116                    ; y en el 116 y el 176, los registros del MMC3 (R6 y R7 del 116, los dos últimos)
        beq     :+
        cmp     #176
        bne     @sin_r
:       ldx     #13
@r:     lda     ini_mmc3,x
        sta     SS_COPIA + $10,x
        dex
        bpl     @r
@sin_r:
        ; Motor v5: lee el mando en las lecturas del propio juego en las dos consolas. En la NES el CPLD deja pasar el dato
        ; de $4016 a la FPGA con el bit 3 del reg 9 (como el v13 de fábrica con save states) y el modo 00 que el motor
        ; pide en esas lecturas (medido en la NES y la Famicom el 21-12-2026). El reg 9 vuelve a $01 al volver al OS
        ; (arranque.s). Reg 144 = 1: save states activos.
        lda     #9
        sta     REG_SEL
        lda     REG_DAT
        ora     #%00001000
        sta     REG_DAT
        ldx     #144                    ; (en los RBF con paradas el 144 es el trozo cargado, y los save states van en el 149)
        lda     l_grande
        beq     :+
        ldx     #149
:       lda     #1
        stx     REG_SEL
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
@mal:   rts

; El programa del gancho ($4200 en la M4K). El motor solo engancha el NMI cuando ya vio una combinación en las lecturas
; del mando del juego, así que lo normal es entrar; sin acción (por si acaso) sigue al NMI del juego.
sondeo_ini:
        .org    SS_SONDEO
        sta     SS_A                    ; (A del juego; X e Y no se tocan si no hay acción)
        lda     SS_ACCION               ; 0 nada, 1 guardar, 2 cargar, 3 menú
        bne     @entra
        lda     SS_A
        jmp     ($FFFA)                 ; el NMI del juego (esta vez sin gancho)
@entra: stx     SS_X
        sty     SS_Y
        sta     SS_ENTRA                ; modo SS: mapa del OS, CPLD en 11
        jmp     ss_entrada
        .reloc
sondeo_fin:

salida_ini:
        .org    SS_SALIDA
        sta     SS_SALE                 ; fuera del modo SS: el mapa del juego (la M4K sigue hasta el jmp); detrás, SS_LISTA
        .reloc

; N8OP +19..+22 (opciones.s): las tres combinaciones (índices de ss_combos_tabla, distintos salvo «desactivada», con su suma +
; $A5) a $43F9-$43FB;
; si no cuadran, las de fábrica.
teclas:
        lda     OPC_SS_TECLAS
        clc
        adc     OPC_SS_TECLAS+1
        clc
        adc     OPC_SS_TECLAS+2
        clc
        adc     #$A5
        cmp     OPC_SS_TECLAS+3
        bne     @fabrica
        ldx     #2
@r:     lda     OPC_SS_TECLAS,x
        cmp     #SS_COMBOS
        bcs     @fabrica
        dex
        bpl     @r
        lda     OPC_SS_TECLAS+2         ; el menú no puede estar desactivado
        cmp     #SS_C_NINGUNA
        beq     @fabrica
        cmp     OPC_SS_TECLAS
        beq     @fabrica
        cmp     OPC_SS_TECLAS+1
        beq     @fabrica
        lda     OPC_SS_TECLAS           ; guardar y cargar: distintas, salvo las dos desactivadas
        cmp     OPC_SS_TECLAS+1
        bne     :+
        cmp     #SS_C_NINGUNA
        bne     @fabrica
:       ldx     #2
@c:     ldy     OPC_SS_TECLAS,x
        lda     combos,y
        sta     SS_COMBO,x
        dex
        bpl     @c
        rts
@fabrica:
        ldx     #2
@f:     ldy     fabrica,x
        lda     combos,y
        sta     SS_COMBO,x
        dex
        bpl     @f
        rts
combos: ss_combos_tabla
fabrica: .byte  SS_C_GUARDAR, SS_C_CARGAR, SS_C_MENU

; Copia pt_nom..pt_fin (partida.s) de (pp) a (sd_ptr).
TAM_PT = pt_fin - pt_nom
mover_pt:
        ldy     #0
        ldx     #>TAM_PT
        beq     @resto
@pag:   lda     (pp),y
        sta     (sd_ptr),y
        iny
        bne     @pag
        inc     pp+1
        inc     sd_ptr+1
        dex
        bne     @pag
@resto: ldx     #<TAM_PT
        beq     @fin
@b:     lda     (pp),y
        sta     (sd_ptr),y
        iny
        dex
        bne     @b
@fin:   rts

ini_mmc3:   .byte $00, $02, $04, $05, $06, $07, $00, $01, $FE, $FF, $FF, $FF, $FC, $FD
firma_reg:  .byte "N8SS"
n_edfc:     .byte "EDFC       "
n_states:   .byte "STATES     "
n_punto:    .byte ".          "
n_puntos:   .byte "..         "

; ---- el archivo EDFC/STATES/<juego>.sst: SS_REG+4 = 1 y +5..+8 = su primer sector si se puede usar
archivo:
        lda     #0                      ; no es una partida de EEPROM (crear usaría su tamaño)
        sta     pt_eep
        jsr     a_sst
        lda     #SECT_ARCH
        ldx     fat_spc
        bpl     :+                      ; clústeres de 64 KiB (128 sectores): (192 + 127) no cabe en un byte (partida.s: crear)
        lda     #128
:       sta     pt_sect_nueva
        lda     #8
        sta     SS_REG+15               ; (intentos; luego se pone bien en el overlay 5)
@busca: jsr     buscar
        bcs_l   @no
        lda     pt_hallada
        bne     @hay
        lda     pt_col                  ; el 8.3 inventado está cogido: otro resumen (como partida.s)
        beq     @nuevo
        dec     SS_REG+15
        bne     :+
        jmp     @no
:
        inc     pt_hash
        jsr     corto_hash
        jsr     a_sst
        jmp     @busca
@nuevo: jsr     crear
        bcs_l   @no
        copia4  clus, pt_clus           ; contiguo por construcción
        jsr     clus_a_lba
        copia4  SS_REG+5, dir_lba
        lda     pt_sect_nueva           ; 192 sectores: 4 ranuras; 128: 2
        cmp     #SECT_ARCH
        lda     #2
        bcc     :+
        lda     #4
:       sta     SS_REG+17
        jmp     @ok
@hay:   lda     pt_tam+3                ; al menos una ranura (24 KiB)
        ora     pt_tam+2
        bne     :+
        lda     pt_tam+1
        cmp     #>(SECTORES * 512)
        bcc     @no
:       jsr     arch_abrir              ; (dir_ent: la entrada hallada)
        jsr     arch_contiguo
        bcs     @no
        copia4  SS_REG+5, arch_lba
        ldx     #4                      ; las ranuras que caben: (tamaño >> 8) frente a $180, $120, $C0 (y $60, ya visto)
        lda     pt_tam+3
        bne     @n
        lda     pt_tam+1
        cmp     #$80
        lda     pt_tam+2
        sbc     #$01
        bcs     @n
        dex
        lda     pt_tam+1
        cmp     #$20
        lda     pt_tam+2
        sbc     #$01
        bcs     @n
        dex
        lda     pt_tam+1
        cmp     #$C0
        lda     pt_tam+2
        sbc     #$00
        bcs     @n
        dex
@n:     stx     SS_REG+17
@ok:    lda     SS_REG+9                ; con la RAM grande caben la mitad de las ranuras (con una sola, ninguna: sin archivo)
        ldx     #ss_ram32_fin - ss_ram32 ; (los de es_grande, ss_res.s)
@32:    cmp     ss_ram32 - 1,x
        beq     :+
        dex
        bne     @32
        beq     @si
:       lsr     SS_REG+17
        beq     @no
@si:    lda     #1
        sta     SS_REG+4
@no:    rts
ss_ram32: .byte 5, 30, 28, 96, 176, 102, 254
ss_ram32_fin:

; pt_corto y pt_nom con la extensión .sst en lugar de .srm (partida_nombre y corto_hash ponen «srm»).
a_sst:  lda     #'S'
        sta     pt_corto+8
        sta     pt_corto+9
        lda     #'T'
        sta     pt_corto+10
        lda     pt_lfn
        beq     @r
        lda     pt_len                  ; los dos últimos caracteres del nombre largo: «st»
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
        lda     #'s'
        sta     (pp),y
        ldy     #2
        lda     #'t'
        sta     (pp),y
@r:     rts

; Abre EDFC/STATES (la crea si falta) y busca el archivo (como partida.s: buscar, en otra carpeta). Acarreo = 1: error.
; Si no: pt_hallada = 1 con pt_tam y dir_ent; pt_col = 1 si el nombre 8.3 inventado ya es de otro archivo.
buscar:
        lda     #0
        sta     pt_hallada
        sta     pt_col
        jsr     dir_abrir_raiz
        lda     #<n_edfc
        sta     nombre
        lda     #>n_edfc
        sta     nombre+1
        jsr     dir_buscar
        bcs_l   @err
        jsr     ent_clus
        copia4  pt_eclus, clus
        jsr     dir_abrir
        lda     #<n_states
        sta     nombre
        lda     #>n_states
        sta     nombre+1
        jsr     dir_buscar
        bcc     @hay
        lda     fat_error
        bne     @err
        jmp     crear_states            ; no está: se crea (vacía; el archivo tampoco está)
@hay:   ldy     #11
        lda     (dir_ent),y
        and     #$10
        beq     @err                    ; un archivo que se llama STATES
        jsr     ent_clus
        copia4  pt_dclus, clus
        jsr     dir_abrir
@sig:   jsr     dir_siguiente
        bcs     @fin
        ldy     #11
        lda     (dir_ent),y
        and     #$18
        bne     @sig
        jsr     igual_corto
        bne     @largo
        lda     pt_lfn
        beq     @hallada
        lda     #1
        sta     pt_col
@largo: lda     pt_lfn
        beq     @sig
        lda     lfn_val
        beq     @sig
        jsr     igual_largo
        bne     @sig
@hallada:
        lda     #1
        sta     pt_hallada
        lda     #0
        sta     pt_col
        ldy     #28
        ldx     #0
@t:     lda     (dir_ent),y
        sta     pt_tam,x
        iny
        inx
        cpx     #4
        bne     @t
        clc
        rts
@fin:   lda     fat_error
        bne     @err
        clc
        rts
@err:   sec
        rts

; Crea la carpeta EDFC/STATES (pt_eclus = EDFC): un clúster a cero con «.» y «..», fin de cadena en la FAT y su entrada en
; EDFC, en ese orden (como partida.s: crear_save). Deja pt_dclus. Acarreo = 1: error.
crear_states:
        copia4  clus, pt_eclus
        jsr     dir_abrir_c
        lda     #1
        sta     hc_n
        jsr     dir_huecos
        bcs_l   @err
        lda     #1
        sta     lib_k
        jsr     fat_libres
        bcs_l   @err
        ldx     #0
        txa
@z:     sta     sector,x
        sta     sector+256,x
        inx
        bne     @z
        copia4  clus, lib_ini
        lda     #<n_punto
        ldx     #>n_punto
        jsr     ent_carpeta
        ldx     #31
@p1:    lda     pt_ent,x
        sta     sector,x
        dex
        bpl     @p1
        copia4  clus, pt_eclus
        lda     #<n_puntos
        ldx     #>n_puntos
        jsr     ent_carpeta
        ldx     #31
@p2:    lda     pt_ent,x
        sta     sector+32,x
        dex
        bpl     @p2
        copia4  clus, lib_ini
        jsr     clus_a_lba
        copia4  sd_lba, dir_lba
        lda     fat_spc
        sta     pt_sect
@s:     jsr     grabar_sector
        bcs_l   @err
        jsr     inc_lba
        ldx     #63
        lda     #0
@zz:    sta     sector,x
        dex
        bpl     @zz
        dec     pt_sect
        bne     @s
        copia4  clus, lib_ini
        jsr     fat_fin_cadena
        bcs     @err
        jsr     fat_grabar
        bcs     @err
        copia4  clus, lib_ini
        jsr     inc_clus4
        jsr     fat_info_pista
        bcs     @err
        copia4  sd_lba, hc_lba
        jsr     leer_sector
        bcs     @err
        copia4  clus, lib_ini
        lda     #<n_states
        ldx     #>n_states
        jsr     ent_carpeta
        lda     hc_idx
        jsr     ent_ptr
        ldy     #31
@e:     lda     pt_ent,y
        sta     (pp),y
        dey
        bpl     @e
        copia4  sd_lba, hc_lba
        jsr     grabar_sector
        bcs     @err
        copia4  pt_dclus, lib_ini
        clc
        rts
@err:   sec
        rts

; Al lanzar, aquí se guardan pt_nom..pt_fin (partida.s), que la búsqueda del archivo pisa (la zona de trabajo: el residente
; se copia después, en el overlay 5).
GUARDA = $D600 + $0F00 - $300

        .segment "SSOVL"
        .include "ss_prog.s"
