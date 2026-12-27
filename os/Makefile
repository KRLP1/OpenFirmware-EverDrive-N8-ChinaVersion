# Makefile del OS propio (etapa 1). Salida: build/OS.BIN (56 KiB: 24 de overlays y 32 de imagen), build/OSX.BIN (16 KiB: las ranuras 6 a 9) y build/LANG.BIN (los idiomas, para EDFC/).
# Necesita cc65 (ca65, ld65) y Python 3.
B := build
OBJS := $(B)/arranque.o $(B)/principal.o $(B)/sd.o $(B)/fat.o $(B)/lanzar.o $(B)/partida.o $(B)/orden.o $(B)/nsf.o $(B)/nsf_ovl.o $(B)/banco.o $(B)/fds.o $(B)/fds_ovl.o $(B)/opciones.o $(B)/cb_ovl.o $(B)/eeprom.o $(B)/idioma.o $(B)/overlay.o $(B)/gg.o $(B)/ss.o $(B)/mj_ovl.o $(B)/extra_ovl.o $(B)/unif.o $(B)/ss_res.o $(B)/jp_ovl.o

all: $(B)/OS.BIN $(B)/fds_parche.bin $(B)/LANG.BIN $(B)/NSFPLAY.BIN

# La versión del título (y de «Acerca de») sale de git cada vez: última etiqueta + commits desde ella (version.py). Solo
# se reescribe si cambia, así que no recompila de más.
# make BETA=1: «(BETA TEST)» encima del título (versiones privadas de prueba).
BETA ?= 0
$(B)/version.inc: FORCE | $(B)
	N8_BETA=$(BETA) python3 -I herramientas/version.py $@

# La fuente: 224 glifos de $20-$FF (1792 bytes). La ROM del OS lleva los de $20-$7F (fuente_asc.glf, 768 bytes) y la
# ranura de overlay 2 (EEPROM) los de $80-$FF (fuente_alta.glf, 1024 bytes); nsfplay.s usa el entero.
# Las del polaco y el ruso van en LANG.BIN (textos.py). nombres.bin: la tabla de nombres de archivo de la fuente normal.
$(B)/fuente.glf: herramientas/fuente.py | $(B)
	python3 -I $< $@ --nombres $(B)/nombres.bin

$(B)/fuente_asc.glf: $(B)/fuente.glf
	head -c 768 $< > $@

$(B)/fuente_alta.glf: $(B)/fuente.glf
	tail -c 1024 $< > $@

# Diagnóstico del espía del mando en la NES: N8_REG9_JUEGO=8 (bit 3) o 24 (bits 3 y 4), en decimal, pone esos
# bits del reg 9 del CPLD antes del salto al juego (gg.s, gg_lanzar). Vacío = sin cambio. Al cambiarlo, desde limpio.
DEF_REG9 := $(if $(N8_REG9_JUEGO),-D REG9_JUEGO=$(N8_REG9_JUEGO))

# Los textos (una sola fuente: textos.json) en los siete idiomas: las constantes T_*, el bloque inglés que va dentro de
# OS.BIN (la ranura de idioma.s) y EDFC/LANG.BIN con los siete bloques y las fuentes.
$(B)/textos_ids.inc: textos.json herramientas/textos.py herramientas/fuente.py herramientas/ss_textos.py herramientas/ovl_textos.py | $(B)
	python3 -I herramientas/textos.py textos.json $(B)

# Los textos de los trucos y de parte de las Opciones, que van en sus overlays: ovl_textos.py.
$(B)/gg_textos.inc: herramientas/ovl_textos.py herramientas/textos.py herramientas/fuente.py | $(B)
	python3 -I herramientas/ovl_textos.py $(B)
$(B)/opc_textos.inc: $(B)/gg_textos.inc
$(B)/gg.o: $(B)/gg_textos.inc
$(B)/opciones.o: $(B)/opc_textos.inc

$(B)/idioma_en.bin $(B)/LANG.BIN: $(B)/textos_ids.inc

$(B)/%.o: src/%.s src/os.inc src/unif_placas.inc $(B)/version.inc src/fds_tablas.inc $(B)/fuente.glf $(B)/fuente_asc.glf $(B)/fuente_alta.glf $(B)/textos_ids.inc | $(B)
	ca65 -I src -I $(B) --bin-include-dir $(B) $(DEF_REG9) -o $@ $<

$(B)/idioma.o: $(B)/idioma_en.bin
$(B)/eeprom.o $(B)/opciones.o: src/fuente_idi.inc

# Los textos de los save states dentro del juego (el bloque de idioma está lleno): ss_textos.py.
$(B)/ss_textos.inc: herramientas/ss_textos.py herramientas/fuente.py | $(B)
	python3 -I herramientas/ss_textos.py $@ $(B)/ss_glifos.inc
$(B)/ss_glifos.inc: $(B)/ss_textos.inc

$(B)/ss.o $(B)/ss_res.o: src/ss.inc
# Las tablas de reposición de cada mapper (save states, fase 3): ss_tablas.py desde tools/bios/ss_mapas.py.
# N8_SS_TODOS=1 mete también los que esperan su prueba en consola (EN_ESPERA).
$(B)/ss_tablas.inc: herramientas/ss_tablas.py ../tools/bios/ss_mapas.py FORCE | $(B)
	python3 -I herramientas/ss_tablas.py $@
$(B)/cb_ovl.o: src/onebus_ovl.inc src/mj_copia.inc
$(B)/mj_ovl.o $(B)/jp_ovl.o: src/mj_copia.inc
$(B)/ss.o: $(B)/ss_tablas.inc $(B)/ss_glifos.inc src/ss_prog.s
$(B)/ss_res.o: $(B)/ss_textos.inc

# Bloque del parche FDS (corre en $5000): lo incluye fds.s y lo usa tools/fds/probar_parche.py.
$(B)/fds_parche.bin: src/fds_parche.s fds_parche.cfg | $(B)
	ca65 -o $(B)/fds_parche.o src/fds_parche.s
	ld65 -C fds_parche.cfg -o $@ -Ln $(B)/fds_parche.lbl $(B)/fds_parche.o

$(B)/fds_ovl.o: $(B)/fds_parche.bin

$(B)/OS.BIN: $(OBJS) n8os.cfg
	ld65 -C n8os.cfg -o $@ -m $(B)/os.map -Ln $(B)/os.lbl $(OBJS)
	python3 -I herramientas/sellar_os.py $@ $(B)/os.lbl $(B)/OSX.BIN
	python3 -I herramientas/comprobar_os.py $@ $(B)/os.map

# EDFC/NSFPLAY.BIN: el lanzador de NSF que no cabe en la ROM del OS (nsf_ovl.s: ld65 lo deja en build/NSFOVL.BIN al
# enlazar el OS, 1 KiB) y detrás el reproductor (nsf/nsfplay.s) en los siete idiomas: 8 KiB cada uno (banco
# 126, la fuente; banco 127, el reproductor), de los que el OS copia el del idioma del menú a los bancos 126 y 127 de la
# SRAM PRG. Ver docs/reproductor-nsf.md.
NSF_IDIOMAS := en es pt de fr pl ru

$(B)/nsf_%/pantalla.inc: nsf/gen_pantalla.py | $(B)
	mkdir -p $(@D)
	python3 -I nsf/gen_pantalla.py $@ $*
	python3 -I herramientas/fuente.py $(@D)/fuente.glf --idioma $*

$(B)/nsf_%/banco.bin: nsf/nsfplay.s nsf/nsfplay.cfg $(B)/fuente.glf $(B)/nsf_%/pantalla.inc
	ca65 -I $(B)/nsf_$* -I $(B) --bin-include-dir $(B)/nsf_$* -o $(B)/nsf_$*/nsfplay.o nsf/nsfplay.s
	ld65 -C nsf/nsfplay.cfg -o $@ -m $(B)/nsf_$*/nsfplay.map $(B)/nsf_$*/nsfplay.o

$(B)/NSFPLAY.BIN: $(B)/OS.BIN $(foreach l,$(NSF_IDIOMAS),$(B)/nsf_$(l)/banco.bin)
	cat $(B)/NSFOVL.BIN $(foreach l,$(NSF_IDIOMAS),$(B)/nsf_$(l)/banco.bin) > $@
	@test $$(stat -c %s $@) -eq 58368 || (echo "NSFPLAY.BIN no mide 58368 bytes"; rm -f $@; exit 1)

$(B):
	mkdir -p $@

clean:
	rm -rf $(B)

FORCE:

.PHONY: all clean FORCE
