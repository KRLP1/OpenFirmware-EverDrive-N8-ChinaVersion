# ROM de prueba de las ROM grandes (117.RBF y mapper 53 del 113.RBF). Necesita cc65 y la fuente del OS (make -C ../../../os).
FUENTE := ../../../os/build/fuente.glf

all: pg.s pg.cfg hacer.py $(FUENTE)
	python3 -I ../prueba_s0/glf_a_chr.py $(FUENTE) fuente.chr
	for m in 5 53; do ca65 -D MAPA=$$m -o pg$$m.o pg.s && ld65 -C pg.cfg -o pg$$m.bin pg$$m.o || exit 1; done
	python3 -I hacer.py fuente.chr pg5.bin pg53.bin
	rm -f pg*.o pg*.bin fuente.chr

clean:
	rm -f *.nes pg*.o pg*.bin fuente.chr
