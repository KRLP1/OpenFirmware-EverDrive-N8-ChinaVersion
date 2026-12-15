; ss.s — save states (docs/save-states-diseno.md), parte 1 de 2: lo que se hace al lanzar un juego. GPL-3.0-or-later,
; código propio. Fases 1-3: los mappers de tools/bios/ss_mapas.py; teclas elegibles en Opciones (de fábrica Abajo+Start
; guarda, Arriba+Start carga y Arriba+Select abre el menú dentro del juego, con las ranuras 1-4); en la NES y en la Famicom.
;
; Overlay 4 (segmento SSOVL; overlay.s lo lee al banco 8, $7000). Se llama una vez al lanzar cada .nes: gg.s lo encadena al
; final de los parches y trucos (lanzar.s: gg_aplicar) si la opción «Save states» está en Sí (N8OP +17, con +18 = suma +
; $A5). Entonces ss_preparar, si el mapper lo admite y la FPGA tiene el motor (versión 3):
;   1. busca o crea EDFC/STATES/<juego>.sst (el nombre de la partida, partida.s, con la extensión .sst; la carpeta se crea si
;      falta), contiguo, de 96 KiB = 4 ranuras de 24 KiB (con clústeres de 64 KiB, de 64 KiB: 2 ranuras). Lo apunta en el
;      banco 8 (SS_REG, ss.inc) con su número de ranuras. Si no se puede, el estado se queda solo en la PRG-RAM (zona B).
;   2. escribe en el motor las tres combinaciones de Opciones (N8OP +19..+22: opciones.s; si no cuadran, las de fábrica),
;      copia la tabla de reposición del mapper a ss_tabla, y escribe el sondeo (el de la NES o el de la Famicom) y la salida
;      en la M4K, llena de $FF la copia de la paleta y activa el gancho (reg 144 = 1, o 3 en la Famicom: modo espía);
;   3. encadena el overlay 5 (ss_res.s), que copia el código residente y los textos a la zona de trabajo de la imagen del OS.
;      Vuelve a lanzar.s.

        .setcpu "6502"
        .include "os.inc"
        .include "ss.inc"

        .importzp sd_lba, sd_ptr
        .importzp nombre, dir_ent, clus, pp
        .importzp l_mapper, l_n20
        .import l_cfg, l_chr8, l_prg16
        .import pt_nom, pt_len, pt_lfn, pt_corto, pt_fin, pt_hash, corto_hash, pt_hallada, pt_col, pt_dclus, pt_eclus
        .import pt_clus, pt_tam, pt_sect_nueva, pt_ent, pt_sect, pt_eep, crear, igual_corto, igual_largo
        .import ent_carpeta, inc_lba, inc_clus4, ent_ptr
        .import lfn_val, fat_error, fat_spc, sector
        .import dir_abrir_raiz, dir_abrir, dir_abrir_c, dir_buscar, dir_siguiente, ent_clus, dir_lba
        .import arch_abrir, arch_contiguo, arch_lba, clus_a_lba
        .import dir_huecos, hc_n, hc_lba, hc_idx, lib_k, lib_ini, fat_libres, fat_fin_cadena, fat_grabar, fat_info_pista
        .import grabar_sector, leer_sector, ovl_entrada0
        .import ss_tabla, ss_entrada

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
        jmp     ss_preparar             ; $7010

; Mappers que se admiten y cómo se repone cada uno (tools/bios/ss_mapas.py; os/herramientas/ss_tablas.py): ss_mapas_num,
; ss_mapas_lo/_hi y las tablas (especial, número de entradas, 3 bytes por entrada). La del juego se copia a ss_tabla, en la
; zona de trabajo (ss_res.s), que el residente lee al cargar (programa_salida).
        .include "ss_tablas.inc"

ss_preparar:
        lda     l_n20                   ; mappers de 256 en adelante: no
        and     #$0F
        bne     @no
        lda     l_cfg                   ; 4 pantallas: no (las nametables no están en la CIRAM)
        and     #$08
        bne     @no
        lda     l_chr8                  ; CHR de 512 KiB: no (pisaría el banco 127, la fuente del menú dentro del juego)
        cmp     #64
        bcs     @no
        lda     l_mapper
        ldx     #SS_MAPAS_N - 1
@m:     cmp     ss_mapas_num,x
        beq     @si
        dex
        bpl     @m
@no:    rts
@si:    ; ¿la FPGA tiene el motor? (en el modo OS conduce sus lecturas)
        lda     SS_FIRMA
        cmp     #$A5
        bne     @no
        lda     SS_VER
        cmp     #MOTOR_VER
        bne     @no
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
        lda     #0
        sta     SS_REG+4
        sta     SS_REG+16               ; la ranura 1
        lda     #1
        sta     SS_REG+17
        lda     l_mapper
        sta     SS_REG+9
        lda     l_n20
        sta     SS_REG+10
        lda     l_cfg
        sta     SS_REG+11
        lda     l_chr8
        sta     SS_REG+12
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
        jsr     tabla                   ; (después de mover_pt: GUARDA pisa ss_tabla)
        jsr     teclas                  ; las combinaciones al motor
        jsr     motor                   ; el sondeo, la salida, la copia de la paleta y el gancho
        lda     #OVL_SS2                ; el overlay 5: el residente, los textos, el sondeo y el gancho (vuelve a lanzar.s)
        jmp     ovl_entrada0

; ---- El motor (ss_motor.v, versión 3): ¿la FPGA ve el dato de la APU (y del mando)? En la Famicom sí: modo espía (el motor
; lee el mando en las lecturas del propio juego y solo engancha el NMI cuando hay acción: sin retraso en los demás
; fotogramas, issue #34) y su sondeo mínimo; en la NES, el sondeo que lee el mando en cada NMI (63 ciclos sin Select ni
; Start). Escribe el sondeo y el principio de la salida en la M4K, llena de $FF la copia de la paleta y activa el gancho.
motor:
        lda     #0                      ; ($4009 no se usa: no suena)
        sta     SS_REG+15
        lda     #$A5
        sta     $4009
        cmp     SS_APU + 9
        bne     :+
        inc     SS_REG+15
:       ldx     SS_REG+15
        lda     sondeo_lo,x
        sta     pp
        lda     sondeo_hi,x
        sta     pp+1
        ldy     sondeo_n,x
        dey
@s:     lda     (pp),y
        sta     SS_SONDEO,y
        dey
        bpl     @s
        ldx     #2
@o:     lda     salida_ini,x
        sta     SS_SALIDA,x
        dex
        bpl     @o
        ldx     SS_REG+15               ; ¿llegó?
        ldy     sondeo_n,x
        dey
@v:     lda     (pp),y
        cmp     SS_SONDEO,y
        bne     @mal
        dey
        bpl     @v
        ldx     #31
        lda     #$FF
@p:     sta     SS_PAL,x
        dex
        bpl     @p
        lda     SS_REG+15               ; el gancho: bit 0, y bit 1 = espía (Famicom)
        asl
        ora     #1
        ldx     #144
        stx     REG_SEL
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
@mal:   rts

sondeo_lo: .byte <sondeo_nes, <sondeo_esp
sondeo_hi: .byte >sondeo_nes, >sondeo_esp
sondeo_n:  .byte sondeo_nes_fin - sondeo_nes, sondeo_esp_fin - sondeo_esp

; El sondeo de la NES ($4200 en la M4K): lee A, B, Select y Start; sin Select ni Start (la FPGA devuelve 0 en vez de $80) se
; va al NMI del juego; si no, lee los otros cuatro y la acción.
sondeo_nes:
        .org    SS_SONDEO
        sta     SS_A                    ; (A del juego; X e Y no se tocan si no hay acción)
        lda     #1
        sta     MANDO1                  ; strobe
        lsr
        sta     MANDO1
        .repeat 4
        lda     MANDO1                  ; cada lectura del mando a la FPGA, que arma el byte (bits 0 y 1)
        sta     SS_PAD
        .endrepeat
        lda     SS_ACCION               ; $80: hay Select o Start
        bmi     @mas
@sale:  lda     SS_A
        jmp     ($FFFA)                 ; el NMI del juego (esta vez sin gancho)
@mas:
        .repeat 4
        lda     MANDO1
        sta     SS_PAD
        .endrepeat
        lda     SS_ACCION               ; 0 nada, 1 guardar, 2 cargar, 3 menú
        beq     @sale
        stx     SS_X
        sty     SS_Y
        sta     SS_ENTRA                ; modo SS: mapa del OS, CPLD en 11
        jmp     ss_entrada
        .reloc
sondeo_nes_fin:

; El de la Famicom: el motor ya vio la combinación en las lecturas del juego (solo engancha con acción).
sondeo_esp:
        .org    SS_SONDEO
        sta     SS_A
        lda     SS_ACCION
        bne     @entra
        lda     SS_A
        jmp     ($FFFA)
@entra: stx     SS_X
        sty     SS_Y
        sta     SS_ENTRA
        jmp     ss_entrada
        .reloc
sondeo_esp_fin:

salida_ini:
        .org    SS_SALIDA
        sta     SS_SALE                 ; fuera del modo SS: el mapa del juego (la M4K sigue hasta el jmp); detrás, SS_LISTA
        .reloc

; La tabla de reposición del mapper (l_mapper, admitido) a ss_tabla: especial, n y 3 x n bytes.
tabla:
        lda     l_mapper
        ldx     #SS_MAPAS_N - 1
@m:     cmp     ss_mapas_num,x
        beq     @si
        dex
        bpl     @m
        rts
@si:    lda     ss_mapas_lo,x
        sta     pp
        lda     ss_mapas_hi,x
        sta     pp+1
        ldy     #1
        lda     (pp),y
        sta     ss_tabla+1
        asl
        adc     ss_tabla+1              ; 3 x n (n <= 35: sin acarreo); se copian n y las entradas
        tax
@tb:    lda     (pp),y
        sta     ss_tabla,y
        iny
        dex
        bpl     @tb
        ldy     #0
        lda     (pp),y
        sta     ss_tabla
        rts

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
@ok:    lda     #1
        sta     SS_REG+4
@no:    rts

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
GUARDA = $D580 + $0F80 - $300
