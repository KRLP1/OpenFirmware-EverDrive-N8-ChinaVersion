; nsf.s — abrir archivos NSF con el reproductor (docs/reproductor-nsf.md): la parte que va en la ROM del OS.
; GPL-3.0-or-later, código propio.
;
; La ROM del OS no tiene sitio para todo el lanzador de NSF: aquí solo va lo mínimo y el resto (nsf_ovl.s) viaja al
; principio de EDFC/NSFPLAY.BIN (los NSFOVL_SEC primeros sectores; detrás va el reproductor, 4 KiB). Al lanzar un
; NSF, nsf_prep y nsf_carga leen ese trozo a la zona de trabajo ($D600, la del índice del orden alfabético: después
; de un lanzamiento fallido principal.s vuelve a recorrer la carpeta, que lo rehace) y saltan a él.
;
;   nsf_es      con el primer sector del archivo en `sector`: acarreo = 0 si parece un NSF ("NESM") o un NSFe ("NSFE").
;               Mira solo la primera letra y la cuarta (la ROM está llena); nsf_ovl.s comprueba la firma entera.
;   nsf_prep    (lanzar.s, con el archivo recién abierto) comprueba el NSF y deja listo el lanzamiento: l_mapper = 31,
;               l_cfg = los chips, l_nsf = el RBF (107, 108 o 109) y nsf_volv. Acarreo = 1 si no se puede: A = L_*.
;   nsf_carga   (lanzar.s, con el 107.RBF o el 108.RBF ya en el FPGA) el reproductor, la cabecera y los datos a la SRAM PRG.
;               Acarreo = 1 si falla: A = L_*.

        .setcpu "6502"
        .include "os.inc"

        .export nsf_es, nsf_prep, nsf_carga, n_nsfplay
        .exportzp l_nsf, nsf_volv, ns_atam, ns_e
        .import sector, arch_tam, arch_abrir, arch_leer, arch_avanzar, dir_buscar, fat_error, abrir_edfc
        .import __NSFOVL_RUN__
        .importzp nombre

NSFOVL_SEC = 4                  ; sectores del trozo del lanzador al principio de NSFPLAY.BIN (n8os.cfg: NSFO)

        .segment "ZEROPAGE"
l_nsf:      .res 1              ; distinto de 0 = se lanza un NSF: el RBF (107, 108 o 109)
nsf_volv:   .res 1              ; el valor del reg de volumen para el NSF (lo calcula nsf_prep)
ns_atam:    .res 4              ; tamaño del NSF (arch_tam: abrir NSFPLAY.BIN lo cambia)
ns_e:       .res 1              ; 0 = nsf_prep, 1 = nsf_carga
ns_q:       .res 2              ; destino de la copia del trozo
ns_k:       .res 1              ; sectores que faltan

        .segment "CODE"

nsf_es: lda     sector
        eor     #'N'
        bne     @f
        lda     sector+3                ; 'M' o 'E'
        and     #$F7
        eor     #'E'
@f:     cmp     #1                      ; acarreo = 0 si es 0
        rts

nsf_prep:
        ldx     #3
@t:     lda     arch_tam,x
        sta     ns_atam,x
        dex
        bpl     @t
        lda     #0
        beq     nsf_ovl
nsf_carga:
        lda     #1
; El trozo del lanzador de EDFC/NSFPLAY.BIN a la zona de trabajo y a él (ns_e = la entrada).
nsf_ovl:
        sta     ns_e
        jsr     abrir_edfc
        bcs     @sd
        lda     #<n_nsfplay
        sta     nombre
        lda     #>n_nsfplay
        sta     nombre+1
        jsr     dir_buscar
        bcc     @hay
        lda     fat_error
        bne     @sd
        lda     #L_NSFPLAY
        sec
        rts
@hay:   jsr     arch_abrir
        lda     #<__NSFOVL_RUN__
        sta     ns_q
        lda     #>__NSFOVL_RUN__
        sta     ns_q+1
        lda     #NSFOVL_SEC
        sta     ns_k
@s:     jsr     arch_leer
        bcs     @sd
        ldy     #0
@c:     lda     sector,y
        sta     (ns_q),y
        iny
        bne     @c
        inc     ns_q+1
@d:     lda     sector+256,y
        sta     (ns_q),y
        iny
        bne     @d
        inc     ns_q+1
        dec     ns_k
        beq     @ya
        jsr     arch_avanzar
        bcc     @s
@sd:    lda     #L_SD
        sec
        rts
@ya:    jmp     __NSFOVL_RUN__

        .segment "RODATA"
n_nsfplay:  .byte "NSFPLAY BIN"
