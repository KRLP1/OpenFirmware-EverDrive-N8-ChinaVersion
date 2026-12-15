; ss.s — save states, fase 1 (docs/save-states-diseno.md): una ranura, mappers 0, 2, 3 y 7, Abajo+Start guarda y
; Arriba+Start carga, en la NES y en la Famicom. GPL-3.0-or-later, código propio.
;
; Overlay 4 (segmento SSOVL; overlay.s lo lee al banco 8, $7000). Se llama una vez al lanzar cada .nes: gg.s lo encadena al
; final de los parches y trucos (lanzar.s: gg_aplicar) si la opción «Save states» está en Sí (N8OP +17, con +18 = suma +
; $A5). Entonces ss_preparar, si el mapper lo admite:
;   1. busca o crea EDFC/STATES/<juego>.sst (el nombre de la partida, partida.s, con la extensión .sst; la carpeta se crea si
;      falta), contiguo, de 96 KiB = 4 ranuras de 24 KiB (la fase 1 usa la primera); con clústeres de 64 KiB, de 64 KiB. Lo
;      apunta en el banco 8 (SS_REG). Si no se puede, el estado se queda solo en la PRG-RAM (bancos 9-11) hasta volver al menú.
;   2. copia el código residente (segmento SSRES) a la zona de trabajo de la imagen del OS ($D580; la rehace el menú al
;      volver): así puede cambiar el banco de la ventana $6000 mientras corre;
;   3. escribe el sondeo y el programa de salida en la M4K de la FPGA ($4200, $4300) y activa el gancho (reg 144 = 1). Si la
;      FPGA no tiene el motor (hdl/rtl/ss_motor.v: firma $A5 en $43E7), no se activa nada.
;
; En el juego, en cada NMI, el sondeo (en la M4K) lee el mando; con Abajo+Start o Arriba+Start (segundo fotograma seguido)
; entra en el modo SS (mapa del OS, CPLD en 11) y salta a ss_entrada (residente). Con la pantalla apagada:
;   - guarda en $43F0-$43F3 A, X, Y y S; lee la OAM (banco 8 $6700) y la RAM de la consola entera (banco 8 $6800-$6FFF:
;     las variables de los overlays y el sector de la EEPROM, libres durante un juego de estos mappers), sin usar la RAM;
;   - guardar: monta el bloque en los bancos 9-11 (abajo) y lo escribe en la SD; cargar: lo lee de la SD (o, sin archivo,
;     usa el de la PRG-RAM si es de este lanzamiento) y comprueba firma, versión y juego;
;   - un color de fondo un momento: verde = hecho, amarillo = guardado solo en la PRG-RAM, rojo = no se pudo;
;   - restaura (al cargar, todo; al guardar, lo que tocó: OAM, paleta, RAM) y, sin usar ya la RAM, espera el VBlank, escribe
;     $2000, el scroll y $2001, pone S y salta al programa de salida de la M4K: sale del modo SS, escribe el registro del
;     mapper, pone A, X e Y y salta a ($FFFA): el NMI del juego, que acaba con el RTI al punto guardado.
;
; Bloque (= sectores 0-47 de la ranura en el archivo; en la PRG-RAM, banco 9 + sector / 16):
;   banco 9  $6000 cabecera (sector 0): +0 "N8ST", +4 versión (1), +5 mapper, +6 byte 8 NES 2.0, +7 cfg (reg 134),
;                 +8 CHR de 8 KiB (0 = CHR-RAM), +9 PRG de 16 KiB, +11 1 = la APU espiada vale, +10 sesión (SS_REG+14: la copia de la PRG-RAM solo vale en el
;                 lanzamiento que la hizo), +16 A, +17 X, +18 Y, +19 S, +20/+21 t de la PPU, +22 w (bit 7) y x, +23 $2000,
;                 +24 $2001, +32 paleta (32), +64 APU $4000-$401F (32, espiada), +96 registros del mapper (8)
;            $6100 OAM (256)   $6200 RAM de la consola (2 KiB)   $6A00 nametables (2 KiB, las dos páginas de la CIRAM)
;   banco 10 CHR-RAM (8 KiB)   banco 11 PRG-RAM del juego (8 KiB, la del banco 0)

        .setcpu "6502"
        .include "os.inc"

        .import sd_iniciar, sd_leer_sector, sd_escribir_sector
        .importzp sd_lba, sd_ptr, nombre, dir_ent, clus, pp
        .importzp l_mapper, l_n20
        .import l_cfg, l_chr8, l_prg16
        .import pt_nom, pt_len, pt_lfn, pt_corto, pt_fin, pt_hash, corto_hash, pt_hallada, pt_col, pt_dclus, pt_eclus
        .import pt_clus, pt_tam, pt_sect_nueva, pt_ent, pt_sect, pt_eep, crear, igual_corto, igual_largo
        .import ent_carpeta, inc_lba, inc_clus4, ent_ptr
        .import lfn_val, fat_error, fat_spc, sector
        .import dir_abrir_raiz, dir_abrir, dir_abrir_c, dir_buscar, dir_siguiente, ent_clus, dir_lba
        .import arch_abrir, arch_contiguo, arch_lba, clus_a_lba
        .import dir_huecos, hc_n, hc_lba, hc_idx, lib_k, lib_ini, fat_libres, fat_fin_cadena, fat_grabar, fat_info_pista
        .import grabar_sector, leer_sector
        .import __SSRES_LOAD__, __SSRES_RUN__, __SSRES_SIZE__

REG_RAM   = 129
OPC_SS    = $6131               ; N8OP +17: save states (0/1) y +18 su suma + $A5 (opciones.s)
SS_REG    = $6160               ; banco 8: "N8SS", +4 1 = archivo usable, +5..+8 su primer sector, +9 mapper, +10 byte 8,
                                ; +11 cfg, +12 CHR, +13 PRG, +14 sesión (sube en cada lanzamiento), +15 1 = la FPGA ve
                                ; el dato de las escrituras de la APU (Famicom; en el N8 de NES no llega: la APU no se
                                ; restaura con lo espiado)
SS_SONDEO = $4200               ; la M4K de la FPGA (ss_motor.v)
SS_SALIDA = $4300
SS_MAPV   = SS_SALIDA + 4       ; el valor del registro del mapper en el programa de salida (lda #v)
SS_APU    = $43C0
SS_PPU    = $43E0               ; t bajo, t alto, w|x, $2000, $2001
SS_VER    = $43E6
SS_FIRMA  = $43E7
SS_MAP    = $43E8
SS_A      = $43F0
SS_X      = $43F1
SS_Y      = $43F2
SS_S      = $43F3
SS_PAD    = $43F4
SS_ENTRA  = $43F5
SS_SALE   = $43F6
SS_ACCION = $43F8
SECTORES  = 48                  ; una ranura
SECT_ARCH = 192                 ; el archivo: 4 ranuras (128 con clústeres de 64 KiB)
VERSION   = 1
B_HDR     = 9                   ; bancos del bloque
B_CHR     = 10
B_PRG     = 11
HDR       = $6000
H_REGS    = HDR + 16            ; A, X, Y, S, t, w|x, $2000, $2001 (16), paleta (32), APU (32), mapper (8)
REGS_TAM  = 88
OAMB      = $6100
RAMB      = $6200
NTB       = $6A00
VAL       = $7E00               ; banco 9: el sector 0 del archivo, para comprobarlo antes de leer el resto
OAM_ACT   = $6700               ; banco 8: la OAM y la RAM de la consola tal como estaban al entrar
RAM_ACT   = $6800
C_VERDE   = $2A
C_AMARILLO = $28
C_ROJO    = $16
ESPERA    = 20                  ; fotogramas con el color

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

.macro banco b                  ; la ventana $6000 en el banco b (y REG_SEL otra vez en el dato SPI)
        lda     #REG_RAM
        sta     REG_SEL
        lda     #b
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
.endmacro

; ================================================================================================ al lanzar (banco 8, $7000)
        .segment "SSOVL"
        ovl_cabecera OVL_SS
        jmp     ss_preparar             ; $7010

; Mappers que admite la fase 1.
admite: .byte   0, 2, 3, 7
ADMITE_N = 4

ss_preparar:
        lda     l_n20                   ; mappers de 256 en adelante: no
        and     #$0F
        bne     @no
        lda     l_cfg                   ; 4 pantallas: no (las nametables no están en la CIRAM)
        and     #$08
        bne     @no
        lda     l_mapper
        ldx     #ADMITE_N - 1
@m:     cmp     admite,x
        beq     @si
        dex
        bpl     @m
@no:    rts
@si:    ; ¿la FPGA tiene el motor? (en el modo OS conduce sus lecturas)
        lda     SS_FIRMA
        cmp     #$A5
        bne     @no
        lda     SS_VER
        cmp     #1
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
        ; el código residente a la zona de trabajo (después: pisa GUARDA)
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
        ; la copia del bloque en la PRG-RAM no vale (es de otro lanzamiento); la cambia el residente, desde la imagen
        jsr     invalidar
        ; el sondeo y la salida a la M4K
        ldx     #sondeo_fin - sondeo_ini - 1
@s:     lda     sondeo_ini,x
        sta     SS_SONDEO,x
        dex
        bpl     @s
        ldx     #salida_fin - salida_ini - 1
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
        lda     #0                      ; ¿la FPGA ve el dato de la APU? ($4009 no se usa: no suena)
        sta     SS_REG+15
        lda     #$A5
        sta     $4009
        cmp     SS_APU + 9
        bne     :+
        inc     SS_REG+15
:       lda     #144                    ; el gancho, activo
        sta     REG_SEL
        lda     #1
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
@mal:   rts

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
        sta     SS_REG+15               ; (intentos)
@busca: jsr     buscar
        bcs     @no
        lda     pt_hallada
        bne     @hay
        lda     pt_col                  ; el 8.3 inventado está cogido: otro resumen (como partida.s)
        beq     @nuevo
        dec     SS_REG+15
        beq     @no
        inc     pt_hash
        jsr     corto_hash
        jsr     a_sst
        jmp     @busca
@nuevo: jsr     crear
        bcs     @no
        copia4  clus, pt_clus           ; contiguo por construcción
        jsr     clus_a_lba
        copia4  SS_REG+5, dir_lba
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

; ---- el sondeo ($4200) y el programa de salida ($4300), que se copian a la M4K (ss_motor.v)
sondeo_ini:
        .org    SS_SONDEO
        sta     SS_A                    ; (A del juego; X e Y no se tocan si no hay acción)
        lda     #1
        sta     MANDO1                  ; strobe
        lsr
        sta     MANDO1
        .repeat 8
        lda     MANDO1                  ; cada lectura del mando a la FPGA, que arma el byte (bits 0 y 1)
        sta     SS_PAD
        .endrepeat
        lda     SS_ACCION               ; 0 nada, 1 guardar, 2 cargar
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
        sta     SS_SALE                 ; fuera del modo SS: el mapa del juego (la M4K sigue hasta el jmp)
        lda     #0                      ; SS_MAPV: el registro del mapper (0, 2, 3 y 7: un byte en $8000)
        sta     $8000
        ldy     SS_Y
        ldx     SS_X
        lda     SS_A
        jmp     ($FFFA)
        .reloc
salida_fin:

; La copia del bloque en la PRG-RAM, sin validez (banco 9: el residente cambia de banco desde la zona de trabajo).
invalidar:
        jmp     r_invalidar

; ================================================================================================ residente ($D580)
        .segment "SSRES"

r_invalidar:
        banco   B_HDR
        lda     #0
        sta     HDR
        banco   8
        rts

; ---- entrada desde el sondeo: modo SS, la pila del juego con el NMI dentro, X e Y en la M4K, A en $43F0
ss_entrada:
        tsx
        stx     SS_S
        lda     #0
        sta     PPUCTRL                 ; sin NMI
        sta     PPUMASK                 ; pantalla apagada
        bit     PPUSTATUS               ; w = 0: el juego puede estar a mitad de un par $2005/$2006 (Battletoads); si no, la
                                        ; primera escritura de $2006 haría de segunda y todo se leería corrido (el espía
                                        ; guardó w y la salida lo repone)
        lda     #REG_RAM                ; (sin RAM: solo A y X)
        sta     REG_SEL
        lda     #8
        sta     REG_DAT
        ldx     #0
@oam:   stx     $2003
        lda     $2004
        sta     OAM_ACT,x
        inx
        bne     @oam
@ram:   lda     a:$0000,x
        sta     RAM_ACT,x
        lda     $0100,x
        sta     RAM_ACT+$100,x
        lda     $0200,x
        sta     RAM_ACT+$200,x
        lda     $0300,x
        sta     RAM_ACT+$300,x
        lda     $0400,x
        sta     RAM_ACT+$400,x
        lda     $0500,x
        sta     RAM_ACT+$500,x
        lda     $0600,x
        sta     RAM_ACT+$600,x
        lda     $0700,x
        sta     RAM_ACT+$700,x
        inx
        bne     @ram
        lda     #0
        sta     REG_SEL
        ldx     #$FF                    ; desde aquí la RAM de la consola es nuestra
        txs
        ; lo de ahora (registros de la M4K y paleta) en `actual`
        ldx     #3
@cpu:   lda     SS_A,x
        sta     actual,x
        dex
        bpl     @cpu
        ldx     #4
@ppu:   lda     SS_PPU,x
        sta     actual+4,x
        dex
        bpl     @ppu
        ldx     #31
@apu:   lda     SS_APU,x
        sta     actual+48,x
        dex
        bpl     @apu
        ldx     #7
@map:   lda     SS_MAP,x
        sta     actual+80,x
        dex
        bpl     @map
        lda     #$3F
        sta     PPUADDR
        lda     #$00
        sta     PPUADDR
        ldx     #0
@pal:   lda     PPUDATA                 ; (la paleta se lee sin el búfer de $2007)
        sta     actual+16,x
        inx
        cpx     #32
        bne     @pal
        lda     SS_ACCION
        cmp     #2
        bne     guardar
        jmp     cargar

; ---- guardar
guardar:
        jsr     leer_reg                ; SS_REG (banco 8) a r_reg
        banco   B_HDR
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
        ldx     #REGS_TAM - 1
@r:     lda     actual,x
        sta     H_REGS,x
        dex
        bpl     @r
        ; la paleta, de nuevo en el bloque desde actual (ya está); la OAM: banco 8 -> banco 9
        lda     #8
        ldx     #>OAM_ACT
        ldy     #B_HDR
        sty     cp_db
        ldy     #>OAMB
        sty     cp_dp
        ldy     #1
        jsr     copiar
        ; la RAM: banco 8 $6800 -> banco 9 $6200
        lda     #8
        ldx     #>RAM_ACT
        ldy     #B_HDR
        sty     cp_db
        ldy     #>RAMB
        sty     cp_dp
        ldy     #8
        jsr     copiar
        ; la PRG-RAM del juego: banco 0 -> banco 11
        lda     #B_PRG
        sta     cp_db
        lda     #$60
        sta     cp_dp
        lda     #0
        ldx     #$60
        ldy     #32
        jsr     copiar
        ; las nametables (las dos páginas: el modo SS las ve lineales en $2000-$27FF) y la CHR-RAM
        banco   B_HDR
        lda     #$20
        ldx     #>NTB
        ldy     #8
        jsr     vram_leer
        lda     r_reg+12                ; CHR de 8 KiB = 0: CHR-RAM
        bne     @sin_chr
        banco   B_CHR
        lda     #$00
        ldx     #$60
        ldy     #32
        jsr     vram_leer
@sin_chr:
        banco   B_HDR                   ; la firma, al final: el bloque ya vale (en esta sesión) aunque falle la SD
        ldx     #3
@f:     lda     firma_bloque,x
        sta     HDR,x
        dex
        bpl     @f
        lda     r_reg+4                 ; ¿hay archivo?
        beq     @solo_ram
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
        bne     @e
        lda     #C_VERDE
        bne     @col
@solo_ram:
        lda     #C_AMARILLO
        bne     @col
@err:   lda     #C_ROJO
@col:   sta     color
        lda     r_reg+15
        sta     apu_ok
        lda     #0
        sta     completo
        lda     #<actual                ; los registros, la RAM y la OAM de ahora
        ldx     #>actual
        jmp     restaurar

; ---- cargar
cargar:
        jsr     leer_reg
        lda     r_reg+4
        beq     @ram                    ; sin archivo: la copia de la PRG-RAM
        jsr     sd_iniciar
        bcs     @ram
        ldx     #0                      ; el sector 0 a VAL (banco 9 $7E00): ¿un bloque de este juego?
        jsr     sector_ptr
        lda     #<VAL
        sta     sd_ptr
        lda     #>VAL
        sta     sd_ptr+1
        jsr     sd_leer_sector
        bcs     @ram
        lda     #>VAL
        jsr     bloque_vale
        bcs     @ram
        ldx     #0
@l:     stx     s_i
        jsr     sector_ptr
        jsr     sd_leer_sector
        bcs     @mal                    ; a medias: el bloque de la PRG-RAM ya no vale
        ldx     s_i
        inx
        cpx     #SECTORES
        bne     @l
        beq     @bien
@ram:   banco   B_HDR                   ; la copia de la PRG-RAM: de este juego y de esta sesión
        lda     #>HDR
        jsr     bloque_vale
        bcs     @no
        lda     HDR+10
        cmp     r_reg+14
        bne     @no
@bien:  banco   B_HDR
        lda     HDR+11
        sta     apu_ok
        lda     #C_VERDE
        sta     color
        lda     #1
        sta     completo
        lda     #<H_REGS
        ldx     #>H_REGS
        jmp     restaurar
@mal:   banco   B_HDR
        lda     #0
        sta     HDR
@no:    lda     r_reg+15
        sta     apu_ok
        lda     #C_ROJO
        sta     color
        lda     #0
        sta     completo
        lda     #<actual
        ldx     #>actual
        jmp     restaurar

; A = byte alto de una cabecera en el banco 9 (ya puesto). Acarreo = 0 si es un bloque de la versión 1 de este juego
; (firma, mapper, byte 8, cfg, CHR y PRG).
bloque_vale:
        sta     pp+1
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

; SS_REG (banco 8) a r_reg (16 bytes) y la ventana en el banco 8.
leer_reg:
        banco   8
        ldx     #15
@c:     lda     SS_REG,x
        sta     r_reg,x
        dex
        bpl     @c
        rts

; Sector X del bloque: sd_lba = primer sector del archivo + X, banco 9 + X / 16 en la ventana y sd_ptr = $6000 + (X mod 16) x 512.
sector_ptr:
        txa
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
        txa
        lsr
        lsr
        lsr
        lsr
        clc
        adc     #B_HDR
        ldy     #REG_RAM
        sty     REG_SEL
        sta     REG_DAT
        ldy     #0
        sty     REG_SEL
        sty     sd_ptr
        txa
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

; ---- restaurar: A/X = los registros que se ponen (actual o H_REGS del banco 9, ya en la ventana); completo = 1: también
; nametables, CHR-RAM, PRG-RAM y la RAM y la OAM del bloque (si no, la RAM y la OAM de ahora, del banco 8)
restaurar:
        sta     pp
        stx     pp+1
        ldy     #REGS_TAM - 1
@o:     lda     (pp),y
        sta     obj,y
        dey
        bpl     @o
        ; el color un momento (con la pantalla apagada se ve el color 0 de la paleta; la PPU fuera de la paleta)
        lda     #$3F
        sta     PPUADDR
        lda     #$00
        sta     PPUADDR
        lda     color
        sta     PPUDATA
        lda     #0
        sta     PPUADDR
        sta     PPUADDR
        ldx     #ESPERA
@vb:    bit     PPUSTATUS
        bpl     @vb
        dex
        bne     @vb
        lda     completo
        beq     @parcial
        banco   B_HDR
        lda     #$20
        ldx     #>NTB
        ldy     #8
        jsr     vram_escribir
        lda     r_reg+12
        bne     :+
        banco   B_CHR
        lda     #$00
        ldx     #$60
        ldy     #32
        jsr     vram_escribir
:       lda     #0                      ; la PRG-RAM: banco 11 -> banco 0
        sta     cp_db
        lda     #$60
        sta     cp_dp
        lda     #B_PRG
        ldx     #$60
        ldy     #32
        jsr     copiar
        banco   B_HDR
        lda     #>OAMB                  ; la OAM y la RAM del bloque
        sta     @oam+2
        lda     #>RAMB
        ldx     #B_HDR
        bne     @fuente
@parcial:
        banco   8
        lda     #>OAM_ACT               ; las de ahora
        sta     @oam+2
        lda     #>RAM_ACT
        ldx     #8
@fuente:
        sta     r_ram
        stx     r_ramb
        ; la paleta
        lda     #$3F
        sta     PPUADDR
        lda     #$00
        sta     PPUADDR
        ldx     #0
@pal:   lda     obj+16,x
        sta     PPUDATA
        inx
        cpx     #32
        bne     @pal
        ; la OAM
        lda     #0
        sta     $2003
        tax
@oam:   lda     $6000,x
        sta     $2004
        inx
        bne     @oam
        ; la APU: $4015, $4000-$4013 (sin $4014, el DMA de la OAM) y $4017; solo si lo espiado vale (en la NES no)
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
@sin_apu:
        ; el programa de salida: el registro del mapper, A, X e Y
        lda     obj+80
        sta     SS_MAPV
        ldx     #2
@axy:   lda     obj,x
        sta     SS_A,x
        dex
        bpl     @axy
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
        ; la RAM de la consola (desde aquí, nada en la RAM: ni jsr)
        lda     #REG_RAM
        sta     REG_SEL
        lda     r_ramb
        sta     REG_DAT
        lda     #0
        sta     REG_SEL
        lda     r_ram                   ; las ocho páginas de la fuente en los operandos
        ldx     #0
@pg:    sta     @r0+2,x
        clc
        adc     #1
        inx
        inx
        inx
        inx
        inx
        inx
        cpx     #48
        bne     @pg
        ldx     #0
@r0:    lda     $6000,x
        sta     a:$0000,x               ; (absoluto: seis bytes por página, como cuenta @pg)
        lda     $6000,x
        sta     $0100,x
        lda     $6000,x
        sta     $0200,x
        lda     $6000,x
        sta     $0300,x
        lda     $6000,x
        sta     $0400,x
        lda     $6000,x
        sta     $0500,x
        lda     $6000,x
        sta     $0600,x
        lda     $6000,x
        sta     $0700,x
        inx
        bne     @r0
        ; el VBlank y los registros de la PPU
@v1:    bit     PPUSTATUS               ; (la lectura pone w a 0 y la bandera de VBlank a 0: el NMI que se enciende no salta ya)
        bpl     @v1
        lda     obj+7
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
:       lda     obj+8
        sta     PPUMASK
        ldx     obj+3
        txs
        jmp     SS_SALIDA

firma_bloque: .byte "N8ST"

        .segment "SSBSS"
actual:     .res REGS_TAM       ; lo de ahora: A, X, Y, S, t bajo, t alto, w|x, $2000, $2001 (+16 paleta, +48 APU, +80 mapper)
obj:        .res REGS_TAM       ; lo que se restaura
r_reg:      .res 16             ; SS_REG
bufer:      .res 256            ; copiar
color:      .res 1
completo:   .res 1
apu_ok:     .res 1
s_i:        .res 1
cp_sb:      .res 1
cp_sp:      .res 1
cp_db:      .res 1
cp_dp:      .res 1
cp_n:       .res 1
r_ram:      .res 1
r_ramb:     .res 1
sc_6a:      .res 1
sc_6b:      .res 1
sc_5a:      .res 1
sc_5b:      .res 1

; Al lanzar, antes de copiar el residente, aquí se guardan pt_nom..pt_fin (partida.s), que la búsqueda del archivo pisa.
GUARDA = $D580 + $0F80 - $300
