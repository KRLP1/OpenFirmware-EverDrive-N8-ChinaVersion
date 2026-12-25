# Makefile del proyecto de mappers N8
#   make sim     -> simulación con iverilog (todos los testbenches)
#   make build   -> compila con Quartus II 13.0sp1 los RBF aislados out/100.RBF a out/109.RBF (del 107 al
#                   109: el reproductor NSF; el 108, con el VRC7; el 109, con el FDS; el 124, con los seis chips), out/254.RBF y out/255.RBF (el del modo OS, que la BIOS carga al encender: solo n8_os_iface
#                   y el NROM)
#                   (cada uno con su macro N8_RBF_nnn; ver rtl/n8_top.v y tools/gen_qsf.py)
#   make clean

RTL  := $(wildcard rtl/*.v)
TBS  := tb_nrom tb_fase1 tb_mmc3 tb_fase3 tb_fase3b tb_fase3c tb_sonido tb_fase3d tb_n163 tb_fase4 tb_mmc5 tb_mmc5_ext tb_mmc5_spr tb_mmc5_bus tb_snd_mmc5 tb_fase4_rest tb_misc4_direct tb_jy_direct tb_mmc3c_direct tb_fk23c_direct tb_eeprom_direct tb_vrc7_golden tb_pirate_direct tb_fds tb_nsf tb_nsf_vrc7 tb_nsf_fds tb_nsf_multi tb_fds_m tb_vrc7_m tb_nsf_niveles tb_nes20 tb_nes20_sub tb_255 tb_fila_roja tb_reset_largo tb_prueba_ss_direct tb_ss_motor tb_vuelta tb_multijuego tb_coolboy_mj tb_m45_mj tb_parada117 tb_parada117_nes tb_cache5_8k tb_cache63 tb_cache176 tb_cache162 tb_ss_cache162 tb_ss_cache117 tb_onebus tb_jy_cache tb_sv53 tb_varios tb_jimpower tb_ss_mapas tb_prueba_ss_modo00
OUT  := out
QDIR := quartus
RBFS := 100 101 102 103 104 105 106 107 108 109 111 112 113 114 115 116 117 118 119 121 122 124 254 255

# Quartus: se usa el del PATH si existe; si no, la instalación por defecto en ~/altera
QUARTUS_ROOTDIR ?= $(HOME)/altera/13.0sp1/quartus
QUARTUS_SH := $(shell command -v quartus_sh 2>/dev/null || echo $(QUARTUS_ROOTDIR)/bin/quartus_sh)
export QUARTUS_64BIT := 1

.PHONY: sim build clean mutate

sim: $(addprefix $(OUT)/,$(addsuffix .vvp,$(TBS)))
	python3 -I tools/run_sim.py $(addprefix $(OUT)/,$(addsuffix .vvp,$(TBS)))

$(OUT)/%.vvp: sim/%.v sim/tb_bus.vh $(wildcard sim/*.vh) $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -I sim -o $@ $< $(RTL)

# El 112.RBF (multijuego del 228 y prueba de la vuelta suave al OS) se simula con su macro.
$(OUT)/tb_vuelta.vvp: sim/tb_vuelta.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_112 -I sim -o $@ $< $(RTL)

$(OUT)/tb_multijuego.vvp: sim/tb_multijuego.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_112 -I sim -o $@ $< $(RTL)

# El 111.RBF (multijuego COOLBOY) con la suya.
$(OUT)/tb_coolboy_mj.vvp: sim/tb_coolboy_mj.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_111 -I sim -o $@ $< $(RTL)

# El 114.RBF (multijuego del mapper 45) con la suya.
$(OUT)/tb_m45_mj.vvp: sim/tb_m45_mj.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_114 -I sim -o $@ $< $(RTL)

# El 117.RBF (MMC5 con la caché de páginas de 8 KiB) con la suya.
$(OUT)/tb_cache5_8k.vvp: sim/tb_cache5_8k.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_117 -I sim -o $@ $< $(RTL)

$(OUT)/tb_parada117.vvp: sim/tb_parada117.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_117 -I sim -o $@ $< $(RTL)

# El mismo, con el bus de la NES: la FPGA no ve los datos de la RAM de la consola.
$(OUT)/tb_parada117_nes.vvp: sim/tb_parada117.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_117 -DTB_NES -I sim -o $@ $< $(RTL)

# El 113.RBF (mapper 63 con la caché de bancos) con la suya.
$(OUT)/tb_cache63.vvp: sim/tb_cache63.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_113 -I sim -o $@ $< $(RTL)

# El 115.RBF (mapper 176 con la caché de bancos) con la suya.
$(OUT)/tb_cache176.vvp: sim/tb_cache176.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_115 -I sim -o $@ $< $(RTL)

# El 116.RBF (mapper 162 con la caché de bancos) con la suya.
$(OUT)/tb_cache162.vvp: sim/tb_cache162.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_116 -I sim -o $@ $< $(RTL)

$(OUT)/tb_ss_cache162.vvp: sim/tb_ss_cache162.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_116 -I sim -o $@ $< $(RTL)

# El 118.RBF (mapper 256, OneBus, con dos cachés) con la suya.
$(OUT)/tb_onebus.vvp: sim/tb_onebus.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_118 -I sim -o $@ $< $(RTL)

# El 119.RBF (mapper 90 grande, con dos cachés) con la suya.
$(OUT)/tb_jy_cache.vvp: sim/tb_jy_cache.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_119 -I sim -o $@ $< $(RTL)

# Los save states del 117.RBF.
$(OUT)/tb_ss_cache117.vvp: sim/tb_ss_cache117.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_117 -I sim -o $@ $< $(RTL)

# El mapper 53 del 113.RBF.
$(OUT)/tb_sv53.vvp: sim/tb_sv53.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_113 -I sim -o $@ $< $(RTL)

# El 121.RBF (varios multijuegos con dos cachés).
$(OUT)/tb_varios.vvp: sim/tb_varios.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_121 -I sim -o $@ $< $(RTL)

# Save states en los RBF con paradas: el mismo banco para cada mapper. SSG_<nombre> = RBF, mapper, submapper, bits que exporta y macros.
SSG_63  := 113 63 0 7FFF
SSG_53  := 113 256 0 073F
SSG_162 := 116 162 0 FFFFFFFF
SSG_228 := 112 228 0 3FEF03 -DLATCH
SSG_268 := 111 268 0 FFFFFFFF0001FFFFFFFFFFFFFFFFFFFF
SSG_45  := 114 45 0 00FF03F7FFFFFFFFFFFFFFFFFFFFFFFF
SSG_176 := 115 176 0 000000000F00000000F8FEFFFFFFFF -DFK23C
SSG_256 := 118 256 0 FFFFC7FFFFFFFFFFFFFFFFFFFFFFFFFF
SSG_90  := 119 256 0 00FFFFFFFF83FFFFFFFFFFFF7F7F7F7F
SSG_121 := 121 256 2 00FF03F7FFFFFFFFFFFFFFFFFFFFFFFF
SSG     := 63 53 162 228 268 45 176 256 90 121
TBS     += $(addprefix tb_ssg_,$(SSG))
$(OUT)/tb_ssg_%.vvp: sim/tb_ss_grandes.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_$(word 1,$(SSG_$*)) "-DMAPPER=12'd$(word 2,$(SSG_$*))" "-DSUB=4'd$(word 3,$(SSG_$*))" \
	    "-DMASCARA=128'h$(word 4,$(SSG_$*))" $(word 5,$(SSG_$*)) -I sim -o $@ $< $(RTL)

# El 122.RBF (Jim Power: el 268 de 2 MiB entre la SRAM PRG y la PRG-RAM).
$(OUT)/tb_jimpower.vvp: sim/tb_jimpower.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_122 -I sim -o $@ $< $(RTL)

# Save states, fase 3: los vectores salen del modelo de tools/bios/ss_mapas.py.
$(OUT)/ss_mapas_vec.vh: tools/gen_ss_mapas.py ../tools/bios/ss_mapas.py
	@mkdir -p $(OUT)
	python3 -I tools/gen_ss_mapas.py $@
$(OUT)/tb_ss_mapas.vvp: sim/tb_ss_mapas.v sim/tb_bus.vh $(OUT)/ss_mapas_vec.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -I sim -I $(OUT) -o $@ $< $(RTL)

# El mapper 239 de prueba solo está en el 120.RBF.
$(OUT)/tb_prueba_ss_modo00.vvp: sim/tb_prueba_ss_modo00.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_120 -I sim -o $@ $< $(RTL)

# El 255.RBF se simula con su macro: solo el modo OS y el NROM.
$(OUT)/tb_255.vvp: sim/tb_255.v sim/tb_bus.vh $(RTL)
	@mkdir -p $(OUT)
	iverilog -g2005 -Wall -DN8_RBF_255 -I sim -o $@ $< $(RTL)

build: $(addprefix $(OUT)/,$(addsuffix .RBF,$(RBFS)))

# Los dos proyectos se pueden compilar a la vez (make -j2 build): cada uno en su carpeta.
$(OUT)/%.RBF: $(RTL) $(QDIR)/n8_nrom.qsf $(QDIR)/n8_nrom.sdc tools/gen_qsf.py
	python3 -I tools/gen_qsf.py $*
	cd $(QDIR)/rbf$* && $(QUARTUS_SH) --64bit --flow compile n8_$* > build.log 2>&1 || (tail -40 build.log; exit 1)
	@mkdir -p $(OUT)
	python3 -I tools/pad_rbf.py $(QDIR)/rbf$*/output_files/n8_$*.rbf $@
	@grep -E "Total logic elements|Total pins" $(QDIR)/rbf$*/output_files/n8_$*.fit.summary

clean:
	rm -rf $(OUT) $(QDIR)/db $(QDIR)/incremental_db $(QDIR)/output_files $(QDIR)/rbf1*

mutate:
	python3 -I tools/mutate.py
