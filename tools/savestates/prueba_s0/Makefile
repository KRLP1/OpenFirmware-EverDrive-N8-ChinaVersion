# Makefile de la ROM de la prueba S0 de los save states. Salida: PRUEBA_S0.nes (necesita cc65 y la fuente del OS:
# make -C ../../../os).
OS     := ../../../os
FUENTE := $(OS)/build/fuente.glf

PRUEBA_S0.nes: s0.s s0.cfg glf_a_chr.py $(FUENTE) $(OS)/src/sd.s $(OS)/src/os.inc
	python3 -I glf_a_chr.py $(FUENTE) fuente.chr
	ca65 -o s0.o s0.s
	ca65 -I $(OS)/src -o sd.o $(OS)/src/sd.s
	ld65 -C s0.cfg -o $@ s0.o sd.o
	rm -f s0.o sd.o fuente.chr

clean:
	rm -f PRUEBA_S0.nes s0.o sd.o fuente.chr
