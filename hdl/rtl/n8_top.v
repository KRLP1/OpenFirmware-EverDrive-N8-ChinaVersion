`timescale 1ns/1ps
// n8_top.v — Top-level para el EverDrive N8 (original / clon). Implementación propia.
// Pines y polaridades: docs/hardware-fpga.md.
//
// Selecciona entre el mapa del OS (mapper_id = 0xFF) y el del juego, aplica las
// máscaras de tamaño y genera las señales de las memorias.
// El bus de datos de la CPU solo se conduce en lecturas de registros de mapper (fase 3d, ver abajo).
// MMC5 conduce la PPU para ExRAM/fill/atributos; el resto queda en Z. Los pines ppu_d llevan
// pull-up débil (QSF): cuando nadie conduce el bus (CHR desactivada en los mappers 93 y 185) la
// PPU lee $FF.

// N8_C5: el MMC5 con la caché de bancos (117.RBF, mapper_mmc5 CACHE = 2: la PRG en páginas de 8 KiB). Hasta la 1.3.0.62
// el 117.RBF era la versión anterior (CACHE = 1, páginas de 16 KiB), sin uso desde la 1.3.0.43; desde la 1.3.0.63 el
// 117.RBF es el multijuego del mapper 228 (Action 52), que antes era el 110 (número que el autor usa en una prueba suya).
`ifdef N8_RBF_117
`define N8_C5
`endif

// N8_RBF_255: el RBF del modo OS (el que la BIOS carga al encender, en lugar del 255.RBF de fábrica). Solo lleva
// la interfaz del OS (n8_os_iface) y el NROM, que va siempre; ningún otro mapper.
`ifndef N8_RBF_255
`ifndef N8_RBF_100
`ifndef N8_RBF_101
`ifndef N8_RBF_102
`ifndef N8_RBF_103
`ifndef N8_RBF_104
`ifndef N8_RBF_105
`ifndef N8_RBF_106
`ifndef N8_RBF_254
`ifndef N8_RBF_107
`ifndef N8_RBF_108
`ifndef N8_RBF_109
`ifndef N8_RBF_112
`ifndef N8_RBF_111
`ifndef N8_C5
`ifndef N8_RBF_113
`ifndef N8_RBF_114
`ifndef N8_RBF_115
`ifndef N8_RBF_116
`ifndef N8_RBF_118
`ifndef N8_RBF_119
`ifndef N8_RBF_121
`ifndef N8_RBF_122
`ifndef N8_RBF_120
`ifndef N8_RBF_124
`define N8_RBF_100
`define N8_RBF_101
`define N8_RBF_102
`define N8_RBF_103
`define N8_RBF_104
`define N8_RBF_105
`define N8_RBF_106
`define N8_RBF_254
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif
`endif

// N8_SS: el motor de los save states (ss_motor.v) va en los RBF de juegos (100-106) y en el del FDS (254); no en los del
// reproductor NSF (107-109 y 124), el 122 (Jim Power), el de prueba de los save states (120; el 110 del autor) ni el
// del OS (255). Sin macro de RBF (simulación) va también.
`ifdef N8_RBF_100
`define N8_SS
`endif
`ifdef N8_RBF_101
`define N8_SS
`endif
`ifdef N8_RBF_102
`define N8_SS
`endif
`ifdef N8_RBF_103
`define N8_SS
`endif
`ifdef N8_RBF_104
`define N8_SS
`endif
`ifdef N8_RBF_105
`define N8_SS
`endif
`ifdef N8_RBF_106
`define N8_SS
`endif
`ifdef N8_RBF_254
`define N8_SS
`endif
// y en los de ROM grandes que ya lo tienen (docs/save-states-diseno.md, «ROM grandes»)
`ifdef N8_RBF_111
`define N8_SS
`endif
`ifdef N8_RBF_112
`define N8_SS
`endif
`ifdef N8_RBF_113
`define N8_SS
`endif
`ifdef N8_RBF_114
`define N8_SS
`endif
`ifdef N8_RBF_115
`define N8_SS
`endif
`ifdef N8_RBF_116
`define N8_SS
`endif
`ifdef N8_RBF_117
`define N8_SS
`endif
`ifdef N8_RBF_118
`define N8_SS
`endif
`ifdef N8_RBF_119
`define N8_SS
`endif
`ifdef N8_RBF_121
`define N8_SS
`endif
// 117.RBF: el MMC5 del 103 con la caché de bancos (docs/cache-bancos.md)
`ifdef N8_C5
`define N8_RBF_103
`endif

module n8_top (
    // bus CPU
    inout  wire [7:0]  cpu_d,
    input  wire [14:0] cpu_a,
    input  wire        cpu_romsel_n,
    input  wire        cpu_rw,
    input  wire        cpu_m2,        // pin 27 (no usado en la lógica)
    input  wire        cpu_m2_gclk,   // pin 21: M2 en entrada de reloj global
    output wire        cpu_irq_n,
    output wire        cpu_exp,

    // bus PPU
    inout  wire [7:0]  ppu_d,
    input  wire [13:0] ppu_a,
    input  wire        ppu_rd_n,
    input  wire        ppu_wr_n,
    output wire        ciram_ce_n,
    output wire        ciram_a10,
    output wire        ppu_dir,
    output wire        ppu_ex,

    // SRAM PRG (juego)
    output wire [8:0]  prg_map,       // A10..A18
    output wire        prg_ce_n,
    output wire        prg_oe_n,
    output wire        prg_we_n,

    // SRAM CHR
    output wire [8:0]  chr_map,       // A10..A18
    output wire        chr_ce_n,
    output wire        chr_oe_n,
    output wire        chr_we_n,

    // PRG-RAM (batería)
    output wire        ram_ce,        // activo-alto
    output wire        ram_oe_n,
    output wire        ram_we_n,

    // sistema / CPLD
    input  wire        clk,
    input  wire        cpld_bios_off,
    output wire        cpld_mode0,
    output wire        cpld_mode1
);

    wire m2 = cpu_m2_gclk;

    // ------------------------------------------------------------ interfaz OS
    wire [7:0]  mapper_os, cfg;
    wire [3:0]  mapper_hi, submapper;   // bits 11-8 del mapper y submapper NES 2.0 (reg 141)
    wire [4:0]  prg_size;
    wire [5:0]  chr_size;
    wire [3:0]  vol_paso;
    wire [7:0]  ss_cfg;
    wire        os_mode, m2_ok, mem_off, map_reset;
    wire        ss_os;              // save states: modo SS (ss_motor.v): mapa de la CPU del OS en mitad del juego
    wire        os_map = os_mode || ss_os;
    wire [1:0]  ss_chr_b;           // save states: banco de CHR-RAM en el modo SS
    wire        ss_repon;           // save states: un programa de la M4K repone los registros del mapper
    wire        ss_parada;          // ROM grandes: una parada pendiente (n8_os_iface.v)
    wire        ss_vec;             // save states: la FPGA conduce el vector del NMI
    wire        ss_gancho;          // save states: el NMI enganchado, hasta que vuelve el juego
    wire        ss_presta;          // save states: la fuente, en la CHR-ROM del juego (512 KiB)
    wire        ss_vista, ss_al_os; // save states: modo SS con la fuente del OS en la CHR; volver al menú del OS
    // Los mappers del juego no ven las escrituras de la CPU en el modo SS (fase 2): el OS corre ahí con su zona de trabajo en
    // $D580 (variables y código automodificable), que tocaría los registros del mapper (el serie del MMC1, el latch del MMC3).
    // Fase 3: tampoco ven, en el gancho, las escrituras en $4200-$43FF (la M4K del motor): el programa escribe $43F0-$43F6, que
    // NINA-03/06 (79, 146), HES (113), 115 y 189 tomarían por su registro de $4100/$4120. Las del juego sí las ven (fase 6a: el
    // 36 tiene su registro de CHR en $4200; hasta entonces se le ocultaban siempre).
    // El FDS (254) sí las ve: tiene ahí sus registros privados y no hay nada suyo en $4300-$43FF, lo único que escribe el
    // programa del gancho.
    wire        ss_m4k_w = ss_gancho && cpu_romsel_n && (cpu_a[14:9] == 6'b100001) && mapper_os != 8'd254;
    wire        map_rw = cpu_rw | ss_os | ss_m4k_w;

    // Vuelta suave al OS (112.RBF, prueba F0 del multijuego): ver n8_os_iface.v. Solo con el mapper 766 (NES 2.0,
    // número sin juegos), el de la ROM de prueba; en los demás RBF queda apagada.
    wire        vs_doe;
    wire [7:0]  vs_dout;
    // Multijuego (112.RBF): ROMs de más de 512 KiB de PRG en trozos de 512 KiB. El mapper da en mj_hi el trozo al que
    // va cada lectura; si no es el cargado, la FPGA vuelve al OS (como la vuelta suave $A5) y el OS carga el trozo.
    // 111.RBF: lo mismo para el COOLBOY (NES 2.0 268, hasta 32 MiB de PRG): trozos de 6 bits y la petición desde la
    // RAM del lanzador (mj_ext, mj_hi8000); los registros del mapper se mantienen en el modo OS (solo los borra RESET).
    wire        mj_on, mj_rbf, mj_ext;
`ifdef N8_RBF_111
    wire        mj_6c = 1'b1;                // la vuelta por JMP ($6C6C) (n8_os_iface.v)
`else
    wire        mj_6c = 1'b0;
`endif
    wire [5:0]  mj_hi, mj_hi8000;
`ifdef N8_RBF_112
    assign      mj_rbf = 1'b1;
    assign      mj_ext = 1'b0;
    wire        vs_on = ({mapper_hi, mapper_os} == 12'd766);
    assign      mj_on = ({mapper_hi, mapper_os} == 12'd228);
`elsif N8_RBF_111
    assign      mj_rbf = 1'b1;
    assign      mj_ext = 1'b1;
    wire        vs_on = 1'b0;
    assign      mj_on = ({mapper_hi, mapper_os} == 12'd268);
`elsif N8_C5
    assign      mj_rbf = 1'b1;
    assign      mj_ext = 1'b0;
    wire        vs_on = 1'b0;
    assign      mj_on = ({mapper_hi, mapper_os} == 12'd5);
`elsif N8_RBF_113
    assign      mj_rbf = 1'b1;
    assign      mj_ext = 1'b0;
    wire        vs_on = 1'b0;
    wire        es53  = ({mapper_hi, mapper_os} == 12'd256);   // el mapper 53, que el OS lanza como 256 (mapper_sv53.v)
    assign      mj_on = ({mapper_hi, mapper_os} == 12'd63) || es53;
`elsif N8_RBF_114
    // 114.RBF: el mapper 45 (GA23C, multijuegos MMC3 como el Mario Party de 2 MiB) de más de 512 KiB, como el 111: la
    // petición desde la RAM (el menú salta a los juegos por JMP ($FFFC) desde la RAM) y los registros congelados.
    assign      mj_rbf = 1'b1;
    assign      mj_ext = 1'b1;
    wire        vs_on = 1'b0;
    assign      mj_on = ({mapper_hi, mapper_os} == 12'd45);
`elsif N8_RBF_115
    // 115.RBF: el mapper 176 (FK23C) de más de 512 KiB con la caché de bancos, como el 113 (docs/cache-bancos.md).
    assign      mj_rbf = 1'b1;
    assign      mj_ext = 1'b0;
    wire        vs_on = 1'b0;
    assign      mj_on = ({mapper_hi, mapper_os} == 12'd176);
`elsif N8_RBF_116
    // 116.RBF: el mapper 162 (Waixing FS304, el Zelda en chino de 2 MiB) con la caché de bancos, como el 115.
    assign      mj_rbf = 1'b1;
    assign      mj_ext = 1'b0;
    wire        vs_on = 1'b0;
    assign      mj_on = ({mapper_hi, mapper_os} == 12'd162);
`elsif N8_RBF_118
    // 118.RBF: el mapper 256 (OneBus, VT02/VT03, multijuegos de hasta 8 MiB) con dos cachés (docs/multijuego.md).
    assign      mj_rbf = 1'b1;
    assign      mj_ext = 1'b0;
    wire        vs_on = 1'b0;
    assign      mj_on = ({mapper_hi, mapper_os} == 12'd256);
`elsif N8_RBF_119
    // 119.RBF: el mapper 90 (J.Y. Company) de hasta 2 + 2 MiB con dos cachés; el OS lo lanza con el número 256.
    assign      mj_rbf = 1'b1;
    assign      mj_ext = 1'b0;
    wire        vs_on = 1'b0;
    assign      mj_on = ({mapper_hi, mapper_os} == 12'd256);
`elsif N8_RBF_121
    // 121.RBF: multijuegos de hasta 2 + 2 MiB de los mappers 45, 46, 104, 126, 215 y 289 con dos cachés; el OS los lanza con
    // el número 256 y la placa en el submapper (mapper_varios_cache.v).
    assign      mj_rbf = 1'b1;
    assign      mj_ext = 1'b0;
    wire        vs_on = 1'b0;
    assign      mj_on = ({mapper_hi, mapper_os} == 12'd256);
`else
    assign      mj_ext = 1'b0;
    wire        vs_on = 1'b0;
    assign      mj_on = 1'b0;
    assign      mj_rbf = 1'b0;
`endif
    // Caché de bancos (117.RBF, MMC5; 113.RBF, mapper 63): el mapper dice si a un registro de banco en uso le falta su página (c_miss, c_req) y el OS
    // escribe la tabla (c_wa/c_wd/c_wtog) y lee los bits de uso (c_ref) en el modo OS.
    wire        mj_cache, c_miss, c_miss_a, c_wtog, c_clrtog;
    wire [7:0]  c_req, c_ref, c_wa, c_wd;
    wire        c_lado;
`ifdef N8_C5
    assign      mj_cache = 1'b1;
    assign      c_miss_a = 1'b0;
`elsif N8_RBF_113
    assign      mj_cache = 1'b1;
`elsif N8_RBF_115
    assign      mj_cache = 1'b1;
    wire [7:0]  c_info;
`elsif N8_RBF_116
    assign      mj_cache = 1'b1;
`elsif N8_RBF_118
    assign      mj_cache = 1'b1;
    wire [7:0]  c_info;
`elsif N8_RBF_119
    assign      mj_cache = 1'b1;
    wire [7:0]  c_info;
`elsif N8_RBF_121
    assign      mj_cache = 1'b1;
    wire [7:0]  c_info;
`else
    assign      mj_cache = 1'b0;
    assign      c_miss_a = 1'b0;
    assign      c_miss = 1'b0;
    assign      c_req = 8'd0;
    assign      c_ref = 8'd0;
`endif

    wire [18:10] os_prg_a, os_chr_a;
    wire        os_prg_rom_en, os_prg_ram_en, os_prg_wr;
    wire        os_chr_en, os_chr_wr, os_ciram_en, os_ciram_a10;

    n8_os_iface os (
        .clk(clk), .m2(m2), .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n),
        .cpu_rw(cpu_rw), .bios_off(cpld_bios_off), .ppu_a(ppu_a), .ppu_wr_n(ppu_wr_n), .ppu_rd_n(ppu_rd_n),
        .ss_os(ss_os), .ss_al_os(ss_al_os), .ss_presta(ss_presta), .ss_cfg(ss_cfg),
        .ss_gan(ss_gancho || ss_vec), .ss_rep(ss_repon), .parada(ss_parada),
        .mapper_id(mapper_os), .mapper_hi(mapper_hi), .submapper(submapper), .os_mode(os_mode), .cfg(cfg),
        .prg_size(prg_size), .chr_size(chr_size), .vol_paso(vol_paso),
        .m2_ok(m2_ok), .mem_off(mem_off), .map_reset(map_reset),
        .prg_a(os_prg_a), .prg_rom_en(os_prg_rom_en), .prg_ram_en(os_prg_ram_en),
        .prg_wr(os_prg_wr), .chr_a(os_chr_a), .chr_en(os_chr_en), .chr_wr(os_chr_wr),
        .ciram_en(os_ciram_en), .ciram_a10(os_ciram_a10),
        .vs_on(vs_on), .vs_doe(vs_doe), .vs_dout(vs_dout),
        .mj_rbf(mj_rbf), .mj_on(mj_on), .mj_hi(mj_hi), .mj_ext(mj_ext), .mj_hi8000(mj_hi8000), .mj_6c(mj_6c),
`ifdef N8_RBF_113
        .c_ram(1'b1), .c_ram5(1'b0), .c_miss_a(c_miss_a),
`elsif N8_RBF_115
        .c_ram(1'b1), .c_ram5(1'b1), .c_miss_a(c_miss_a),
`elsif N8_RBF_116
        .c_ram(1'b1), .c_ram5(1'b1), .c_miss_a(c_miss_a),
`elsif N8_RBF_118
        .c_ram(1'b1), .c_ram5(1'b0), .c_miss_a(c_miss_a),
`elsif N8_RBF_119
        .c_ram(1'b1), .c_ram5(1'b0), .c_miss_a(c_miss_a),
`elsif N8_RBF_121
        .c_ram(1'b1), .c_ram5(1'b0), .c_miss_a(c_miss_a),
`else
        .c_ram(1'b0), .c_ram5(1'b0), .c_miss_a(1'b0),
`endif
`ifdef N8_C5
        .c_op(1'b1),                                        // 117.RBF: la parada, solo al empezar una instrucción
`else
        .c_op(1'b0),
`endif
`ifdef N8_RBF_113
        .c_gan(es53), .c_vj(es53), .c_info(8'd0),            // 113.RBF: solo el 53, como el 118; el 63, como siempre
`elsif N8_RBF_115
        .c_gan(1'b1), .c_vj(1'b1), .c_info(c_info),         // 115.RBF: el gancho de $5FF4, el bloque y el modo en $5FFC y (1.3.0.69) los vectores por $5FF8
`elsif N8_RBF_118
        .c_gan(1'b1), .c_vj(1'b1), .c_info(c_info),         // 118.RBF: además, los vectores por $5FF8
`elsif N8_RBF_119
        .c_gan(1'b1), .c_vj(1'b1), .c_info(c_info),         // 119.RBF: igual
`elsif N8_RBF_121
        .c_gan(1'b1), .c_vj(1'b1), .c_info(c_info),         // 121.RBF: igual
`else
        .c_gan(1'b0), .c_vj(1'b0), .c_info(8'd0),
`endif
        .c_lado(c_lado), .mj_cache(mj_cache), .c_miss(c_miss), .c_req(c_req), .c_ref(c_ref),
        .c_wa(c_wa), .c_wd(c_wd), .c_wtog(c_wtog), .c_clrtog(c_clrtog)
    );

    // El número de mapper llega tal cual de la cabecera de la ROM (reg 131). El OS v13 de fábrica cambia el 219
    // por 0 y el 220 por 4 antes de escribirlo (OS.BIN $B182), así que con él el 219 no funciona; hasta el
    // 2026-11-16 aquí se deshacía ese cambio ("0 con PRG > 32 KiB" = 219). El OS propio (os/) no traduce nada.
    // Con 12 bits (NES 2.0): los mappers 256-4095 no coinciden con los de 8 bits. Los módulos reciben solo los 8
    // bajos; con mapper_hi != 0 el case de abajo no elige ninguno de los actuales (cae en el NROM).
    wire [11:0] mapper_id = {mapper_hi, mapper_os};

    // ------------------------------------------------------------ mappers del juego
    // Cada mapper entrega un bus de 26 bits:
    //   {prg_a[18:10], chr_a[18:10], prg_rom_en, prg_ram_en, prg_wr,
    //    chr_en, chr_wr, ciram_en, ciram_a10, irq}
    // Los registros de los mappers se mantienen en reset mientras el OS está activo.
`define N8_MAPPER(MOD, INST, BUS) \
    wire [26:0] BUS; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]) );

    // Igual que N8_MAPPER, con la exportación de los registros para los save states (sst: ss_motor.v, $43E8; el cable SST
    // se declara antes) y, la variante _TP, con la pausa del modo SS (contadores y latches quietos mientras el OS lee la VRAM).
`define N8_MAPPER_T(MOD, INST, BUS, SST) \
    wire [26:0] BUS; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .sst(SST) );
`define N8_MAPPER_TP(MOD, INST, BUS, SST) \
    wire [26:0] BUS; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .pausa(ss_os), .sst(SST) );

    // Variantes con la exportación y la pausa de los save states (fase 3b): VRC2/4 (submapper y chr_raw), FME-7 (sonido) y
    // Bandai FCG (lecturas: las EEPROM).
`define N8_MAPPER_XSM_TP(MOD, INST, BUS, SST) \
    wire [26:0] BUS; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .submapper(submapper), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .chr_raw(BUS[26]), .pausa(ss_os), .sst(SST) );
`define N8_MAPPER_S_TP(MOD, INST, BUS, SND, SST) \
    wire [26:0] BUS; \
    wire [9:0]  SND; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .snd(SND), .pausa(ss_os), .sst(SST) );
`define N8_MAPPER_D_TP(MOD, INST, BUS, DO, DOE, SST) \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .chr_size(chr_size), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .cpu_dout(DO), .cpu_doe(DOE), .pausa(ss_os), .sst(SST) );

    // Igual que N8_MAPPER, con el submapper NES 2.0 (reg 141, bits 7-4).
`define N8_MAPPER_SM(MOD, INST, BUS) \
    wire [26:0] BUS; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .submapper(submapper), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]) );
`define N8_MAPPER_SM_T(MOD, INST, BUS, SST) \
    wire [26:0] BUS; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .submapper(submapper), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .sst(SST) );
    // (fase 6b: el 268; y el 116 y el 176, con el espía de lo que no cabe en la exportación)
`define N8_MAPPER_SM_PR(MOD, INST, BUS, SST) \
    wire [26:0] BUS; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .submapper(submapper), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .pausa(ss_os), .repon(ss_repon), .sst(SST) );
`define N8_MAPPER_X_SR(MOD, INST, BUS, SST, SWE, SI) \
    wire [26:0] BUS; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .chr_raw(BUS[26]), .chr_size(chr_size), \
        .pausa(ss_os), .repon(ss_repon), .sst(SST), .snd_we(SWE), .snd_i(SI) );

    // Con la salida prg_hi (112.RBF, multijuego: el trozo de 512 KiB al que va la lectura).
`define N8_MAPPER_MJ(MOD, INST, BUS, HI, SST) \
    wire [26:0] BUS; \
    wire [2:0]  HI; \
    wire [23:0] SST; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .sst(SST), .prg_hi(HI) );

    // Con el submapper y chr_raw (VRC2/4).
`define N8_MAPPER_XSM(MOD, INST, BUS) \
    wire [26:0] BUS; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .submapper(submapper), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .chr_raw(BUS[26]) );

    // Con el submapper, lectura de registros y chr_raw (MMC3).
`define N8_MAPPER_XDSM(MOD, INST, BUS, DO, DOE) \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .chr_size(chr_size), .submapper(submapper), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .chr_raw(BUS[26]), .cpu_dout(DO), .cpu_doe(DOE) );

    // Igual, para módulos con sonido de expansión: salida snd (nivel 0-1023 para audio_dac.v).
// Con sonido, exportación y pausa de los save states y el espía de los registros de sonido (fase 4a: VRC6, VRC7).
`define N8_MAPPER_S_SS(MOD, INST, BUS, SND, SST, SWE, SI) \
    wire [26:0] BUS; \
    wire [9:0]  SND; \
    wire [127:0] SST; \
    wire        SWE; \
    wire [5:0]  SI; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .snd(SND), .pausa(ss_os), .sst(SST), .snd_we(SWE), .snd_i(SI) );
`define N8_MAPPER_S(MOD, INST, BUS, SND) \
    wire [26:0] BUS; \
    wire [9:0]  SND; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .snd(SND) );

    // Igual, para módulos que responden lecturas de la CPU (fase 3d): salidas cpu_dout y cpu_doe (bits que
    // conduce el chip real; el resto queda en bus abierto) y entrada chr_size (máscara CHR del OS).
`define N8_MAPPER_D(MOD, INST, BUS, DO, DOE) \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .chr_size(chr_size), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .cpu_dout(DO), .cpu_doe(DOE) );

    // Lectura + sonido (Namco 163).
`define N8_MAPPER_DS(MOD, INST, BUS, DO, DOE, SND) \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE; \
    wire [9:0]  SND; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .chr_size(chr_size), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .cpu_dout(DO), .cpu_doe(DOE), .snd(SND) );

    // Lo mismo, con la exportación, la pausa y el espía de los save states (fase 4b: Namco 163, FDS).
`define N8_MAPPER_DS_SS(MOD, INST, BUS, DO, DOE, SND, SST, SWE, SI) \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE; \
    wire [9:0]  SND; \
    wire [127:0] SST; \
    wire        SWE; \
    wire [7:0]  SI; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .chr_size(chr_size), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .cpu_dout(DO), .cpu_doe(DOE), .snd(SND), \
        .pausa(ss_os), .sst(SST), .snd_we(SWE), .snd_i(SI) );

    // Lectura + chr_raw (MMC3: CHR-RAM del TQROM y protección del 115).
`define N8_MAPPER_XD(MOD, INST, BUS, DO, DOE) \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .chr_size(chr_size), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .chr_raw(BUS[26]), .cpu_dout(DO), .cpu_doe(DOE) );

    // Igual, para módulos con la salida chr_raw (dirección CHR sin la máscara del OS).
`define N8_MAPPER_X(MOD, INST, BUS) \
    wire [26:0] BUS; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .chr_raw(BUS[26]) );

    // Lectura + chr_raw + bus de datos de la PPU (CHR-RAM interna del 253).
`define N8_MAPPER_XDP(MOD, INST, BUS, DO, DOE, PDO, PDOE) \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE, PDO, PDOE; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .chr_size(chr_size), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .chr_raw(BUS[26]), .cpu_dout(DO), .cpu_doe(DOE), \
        .ppu_din(ppu_d), .ppu_dout(PDO), .ppu_doe(PDOE) );

    // Fase 6a de los save states: la exportación (SST) y, en las _TR, `repon` (un programa de la M4K escribe en el mapper) y
    // `gancho` (dentro del gancho o del modo SS: las lecturas no son del juego).
`define N8_MAPPER_TR(MOD, INST, BUS, SST) \
    wire [26:0] BUS; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .repon(ss_repon), .gancho(ss_gancho), .sst(SST) );
`define N8_MAPPER_D_TR(MOD, INST, BUS, DO, DOE, SST) \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE; \
    assign BUS[26] = 1'b0; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .chr_size(chr_size), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .cpu_dout(DO), .cpu_doe(DOE), .repon(ss_repon), .gancho(ss_gancho), .sst(SST) );
`define N8_MAPPER_XD_TR(MOD, INST, BUS, DO, DOE, SST) \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .chr_size(chr_size), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .chr_raw(BUS[26]), .cpu_dout(DO), .cpu_doe(DOE), .repon(ss_repon), .gancho(ss_gancho), .sst(SST) );
    // (fase 6b: los MMC3 de los grupos 1 y 2, con `pausa`: en el modo SS no ven la PPU)
`define N8_MAPPER_XD_PR(MOD, INST, BUS, DO, DOE, SST) \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .chr_size(chr_size), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .chr_raw(BUS[26]), .cpu_dout(DO), .cpu_doe(DOE), .pausa(ss_os), .repon(ss_repon), .sst(SST) );
`define N8_MAPPER_XDP_T(MOD, INST, BUS, DO, DOE, PDO, PDOE, SST) \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE, PDO, PDOE; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]), \
        .chr_size(chr_size), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .chr_raw(BUS[26]), .cpu_dout(DO), .cpu_doe(DOE), \
        .ppu_din(ppu_d), .ppu_dout(PDO), .ppu_doe(PDOE), .sst(SST) );

    // MMC5 (RBF 103): lectura de registros (DO/DOE) + sonido (SND) + conducción futura del bus PPU (PDO/PDOE).
`define N8_MAPPER_M5(MOD, INST, BUS, DO, DOE, SND, PDO, PDOE, SST, SWE, SI) \
    wire [127:0] SST; \
    wire        SWE; \
    wire [7:0]  SI; \
    wire [7:0] PDO, PDOE; \
    wire [26:0] BUS; \
    wire [7:0]  DO, DOE; \
    wire [9:0]  SND; \
    MOD INST ( \
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2), \
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), \
        .map_id(mapper_id[7:0]), .chr_size(chr_size), \
        .prg_a(BUS[25:17]), .chr_a(BUS[16:8]), .prg_rom_en(BUS[7]), .prg_ram_en(BUS[6]), \
        .prg_wr(BUS[5]), .chr_en(BUS[4]), .chr_wr(BUS[3]), .ciram_en(BUS[2]), \
        .ciram_a10(BUS[1]), .irq(BUS[0]), .chr_raw(BUS[26]), \
        .cpu_dout(DO), .cpu_doe(DOE), .snd(SND), .ppu_din(ppu_d), .ppu_dout(PDO), .ppu_doe(PDOE), \
        .pausa(ss_os), .sst(SST), .snd_we(SWE), .snd_i(SI) );

    // Reparto en dos RBF (el EP2C5 no admite todos con holgura). La macro la pone el proyecto de
    // Quartus de cada RBF; sin ninguna (simulación y banco de pruebas) se incluyen los dos.
    //   N8_RBF_100: fases 1-3b y las variantes de esas mismas instancias (fase 3c)
    //   N8_RBF_101: chips nuevos de la fase 3c y lecturas sencillas de la 3d
    //   N8_RBF_102: Namco 163 (con sonido) y, desde la fase 4, mapper_latch y mapper_mmc3b
    //   N8_RBF_104: mapper_irqcpu (40, 42, 50, 73, 106, 142; en el 102 hasta el 2026-11-24), Kaiser 56, 91/117/222,
    //               NWC 105 y misc4. Reparto: ningún RBF por encima del 85 % del EP2C5.
    // MAPROUT.BIN dirige cada número de mapper a su RBF.
    `N8_MAPPER(mapper_nrom,  m000, bus_000)
`ifdef N8_RBF_100
    // 1, 2, 3, 4 y 7 con la exportación de sus registros para los save states (sst: ss_motor.v, $43E8)
    wire [26:0] bus_001;
    wire [47:0] sst_001;
    assign bus_001[26] = 1'b0;
    mapper_mmc1 m001 (      // también 155
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]),
        .prg_a(bus_001[25:17]), .chr_a(bus_001[16:8]), .prg_rom_en(bus_001[7]), .prg_ram_en(bus_001[6]),
        .prg_wr(bus_001[5]), .chr_en(bus_001[4]), .chr_wr(bus_001[3]), .ciram_en(bus_001[2]),
        .ciram_a10(bus_001[1]), .irq(bus_001[0]), .sst(sst_001) );
    wire [26:0] bus_002, bus_003, bus_007;
    wire [7:0]  sst_002, sst_003, sst_007;
    assign bus_002[26] = 1'b0;
    assign bus_003[26] = 1'b0;
    assign bus_007[26] = 1'b0;
    mapper_uxrom m002 (     // también 180
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]),
        .prg_a(bus_002[25:17]), .chr_a(bus_002[16:8]), .prg_rom_en(bus_002[7]), .prg_ram_en(bus_002[6]),
        .prg_wr(bus_002[5]), .chr_en(bus_002[4]), .chr_wr(bus_002[3]), .ciram_en(bus_002[2]),
        .ciram_a10(bus_002[1]), .irq(bus_002[0]), .sst(sst_002) );
    mapper_cnrom m003 (     // también 185
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]),
        .submapper(submapper),
        .prg_a(bus_003[25:17]), .chr_a(bus_003[16:8]), .prg_rom_en(bus_003[7]), .prg_ram_en(bus_003[6]),
        .prg_wr(bus_003[5]), .chr_en(bus_003[4]), .chr_wr(bus_003[3]), .ciram_en(bus_003[2]),
        .ciram_a10(bus_003[1]), .irq(bus_003[0]), .sst(sst_003) );
    mapper_axrom m007 (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]),
        .prg_a(bus_007[25:17]), .chr_a(bus_007[16:8]), .prg_rom_en(bus_007[7]), .prg_ram_en(bus_007[6]),
        .prg_wr(bus_007[5]), .chr_en(bus_007[4]), .chr_wr(bus_007[3]), .ciram_en(bus_007[2]),
        .ciram_a10(bus_007[1]), .irq(bus_007[0]), .sst(sst_007) );
    wire [26:0]  bus_004;
    wire [7:0]   do_004, doe_004;
    wire [127:0] sst_004;
    mapper_mmc3 m004 (      // también 37, 47, 115, 118, 119, 189
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]),
        .chr_size(chr_size), .submapper(submapper),
        .prg_a(bus_004[25:17]), .chr_a(bus_004[16:8]), .prg_rom_en(bus_004[7]), .prg_ram_en(bus_004[6]),
        .prg_wr(bus_004[5]), .chr_en(bus_004[4]), .chr_wr(bus_004[3]), .ciram_en(bus_004[2]),
        .ciram_a10(bus_004[1]), .irq(bus_004[0]), .chr_raw(bus_004[26]), .cpu_dout(do_004), .cpu_doe(doe_004),
        .pausa(ss_os), .repon(1'b0), .sst(sst_004) );
    // fase 3a: discretos y similares (con la exportación de los save states: fase 3 de los save states)
    wire [7:0]  sst_011, sst_066, sst_079, sst_086, sst_087, sst_113, sst_140, sst_148, sst_152, sst_184;
    wire [15:0] sst_070, sst_071, sst_232;
    wire [31:0] sst_034;
    wire [79:0] sst_206;
    wire [87:0] sst_033;
    `N8_MAPPER_T(mapper_colordreams, m011, bus_011, sst_011)
    `N8_MAPPER_TP(mapper_taito33,    m033, bus_033, sst_033)   // también 48
    `N8_MAPPER_T(mapper_bnrom,       m034, bus_034, sst_034)
    `N8_MAPPER_T(mapper_gxrom,       m066, bus_066, sst_066)
    `N8_MAPPER_T(mapper_bandai70,    m070, bus_070, sst_070)
    `N8_MAPPER_T(mapper_camerica,    m071, bus_071, sst_071)
    `N8_MAPPER_T(mapper_nina03,      m079, bus_079, sst_079)   // también 146
    `N8_MAPPER_T(mapper_jaleco86,    m086, bus_086, sst_086)
    `N8_MAPPER_T(mapper_jaleco87,    m087, bus_087, sst_087)
    `N8_MAPPER_T(mapper_hes,         m113, bus_113, sst_113)
    `N8_MAPPER_T(mapper_jaleco140,   m140, bus_140, sst_140)
    `N8_MAPPER_T(mapper_sachen148,   m148, bus_148, sst_148)
    `N8_MAPPER_T(mapper_bandai152,   m152, bus_152, sst_152)
    `N8_MAPPER_T(mapper_sunsoft1,    m184, bus_184, sst_184)
    `N8_MAPPER_T(mapper_namco108,    m206, bus_206, sst_206)   // también 76, 88, 95, 154
    `N8_MAPPER_T(mapper_quattro,     m232, bus_232, sst_232)
    // fase 3b: complejos (solo escrituras). Una instancia por familia: la variante sale de map_id. El Bandai FCG (16, 153,
    // 157, 159) pasó al 103.RBF con la fase 3 de los save states (el 100 pasaba del 85 %).
    wire [55:0]  sst_009;
    wire [103:0] sst_210;
    wire [127:0] sst_021, sst_018, sst_069;
    `N8_MAPPER_T(mapper_mmc2,         m009, bus_009, sst_009)   // 9 y 10
    `N8_MAPPER_XSM_TP(mapper_vrc24,   m021, bus_021, sst_021)   // 21, 22, 23, 25; 27, 183, 252
    `N8_MAPPER_TP(mapper_ss88006,     m018, bus_018, sst_018)
    `N8_MAPPER_S_TP(mapper_fme7,      m069, bus_069, snd_069, sst_069)   // con el sonido Sunsoft 5B
    `N8_MAPPER_T(mapper_namco210,     m210, bus_210, sst_210)
`endif
`ifdef N8_RBF_101
    // fase 3c: chips nuevos
    wire [127:0] sst_064;
    // save states, fase 5a
    wire [47:0] sst_075;
    wire [87:0] sst_032;
    wire [119:0] sst_065;
    wire [87:0] sst_080;
    wire [103:0] sst_082;
    wire [63:0] sst_068;
    wire [71:0] sst_067;
    wire [15:0] sst_089;
    wire [23:0] sst_072;
    wire [7:0] sst_078;
    // fase 6a
    wire [87:0] sst_112;
    wire [39:0] sst_141;
    wire [87:0] sst_156;
    wire [47:0] sst_132;
    wire [7:0]  sst_133;
    wire [31:0] sst_193;
    wire [23:0] sst_041;
    `N8_MAPPER_TP(mapper_rambo1,   m064, bus_064, sst_064)   // 64 y 158
    `N8_MAPPER_T(mapper_taitox1005, m080, bus_080, sst_080)   // 80 y 207
    `N8_MAPPER_T(mapper_taitox1017, m082, bus_082, sst_082)
    `N8_MAPPER_T(mapper_sunsoft4, m068, bus_068, sst_068)
    `N8_MAPPER_T(mapper_iremg101, m032, bus_032, sst_032)
    `N8_MAPPER_T(mapper_ntdec112,  m112, bus_112, sst_112)
    `N8_MAPPER_T(mapper_vrc1, m075, bus_075, sst_075)   // 75 y 151
    `N8_MAPPER_T(mapper_sachen8259, m141, bus_141, sst_141)   // 137, 138, 139, 141
    `N8_MAPPER_TR(mapper_daou156,  m156, bus_156, sst_156)
    `N8_MAPPER_S_SS(mapper_vrc6,   m024, bus_024, snd_024, sst_024, swe_024, si_024)   // 24 y 26, con su sonido
    `N8_MAPPER_TP(mapper_iremh3001, m065, bus_065, sst_065)
    `N8_MAPPER_T(mapper_sunsoft2, m089, bus_089, sst_089)   // 89 y 93
    `N8_MAPPER_D(mapper_sachen243, m243, bus_243, do_243, doe_243)   // 243 y 150
    `N8_MAPPER_D_TR(mapper_txc,    m132, bus_132, do_132, doe_132, sst_132)   // 36, 132, 136, 143, 147, 172, 173
    `N8_MAPPER_T(mapper_jaleco72, m072, bus_072, sst_072)   // 72 y 92
    `N8_MAPPER_T(mapper_sachen133, m133, bus_133, sst_133)
    `N8_MAPPER_TP(mapper_sunsoft3, m067, bus_067, sst_067)
    `N8_MAPPER_SM_T(mapper_jaleco78, m078, bus_078, sst_078)
    `N8_MAPPER_T(mapper_ntdec193,  m193, bus_193, sst_193)
    `N8_MAPPER_T(mapper_multi_b,   m041, bus_041, sst_041)   // 41, 46, 228, 241
`endif
`ifdef N8_RBF_102
    `N8_MAPPER_DS_SS(mapper_n163, m019, bus_019, do_019, doe_019, snd_019, sst_019, swe_019, si_019)
    // fase 4, lote 1: mappers de un solo registro (mapper_latch.v)
    // (como N8_MAPPER_XD, con la exportación de los save states)
    wire [26:0] bus_400;
    wire [7:0]  do_400, doe_400;
    wire [63:0] sst_400;
    mapper_latch m400 (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]),
        .chr_size(chr_size),
        .prg_a(bus_400[25:17]), .chr_a(bus_400[16:8]), .prg_rom_en(bus_400[7]), .prg_ram_en(bus_400[6]),
        .prg_wr(bus_400[5]), .chr_en(bus_400[4]), .chr_wr(bus_400[3]), .ciram_en(bus_400[2]),
        .ciram_a10(bus_400[1]), .irq(bus_400[0]), .chr_raw(bus_400[26]), .cpu_dout(do_400), .cpu_doe(doe_400),
        .repon(ss_repon), .sst(sst_400) );
    // 116 (SOMARI-P). En el 105 hasta la fase 6b de los save states (lo dejaba al 85 %).
    wire [26:0]  bus_116;
    wire [127:0] sst_116;
    wire         swe_116;
    wire [7:0]   si_116;
    assign bus_116[26] = 1'b0;
    mapper116 m116 (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]),
        .prg_a(bus_116[25:17]), .chr_a(bus_116[16:8]), .prg_rom_en(bus_116[7]), .prg_ram_en(bus_116[6]),
        .prg_wr(bus_116[5]), .chr_en(bus_116[4]), .chr_wr(bus_116[3]), .ciram_en(bus_116[2]),
        .ciram_a10(bus_116[1]), .irq(bus_116[0]),
        .pausa(ss_os), .repon(ss_repon), .sst(sst_116), .snd_we(swe_116), .snd_i(si_116) );
`endif
`ifdef N8_RBF_103
    // MMC5 (RBF propio). PPU-data (fill/ExRAM) y split/audio: iteraciones posteriores.
`ifdef N8_C5
    // 117.RBF: los registros solo vuelven a cero con RESET (map_reset) y se congelan en el modo OS; la caché.
    wire [7:0] ppudo_005, ppudoe_005;
    wire [26:0] bus_005;
    wire [7:0]  do_005, doe_005;
    wire [9:0]  snd_005;
    wire [127:0] sst_005;
    wire        swe_005;
    wire [7:0]  si_005;
    mapper_mmc5 #(.CACHE(2)) m005 (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(map_reset), .clk(clk),
        .map_id(mapper_id[7:0]), .chr_size(chr_size),
        .prg_a(bus_005[25:17]), .chr_a(bus_005[16:8]), .prg_rom_en(bus_005[7]), .prg_ram_en(bus_005[6]),
        .prg_wr(bus_005[5]), .chr_en(bus_005[4]), .chr_wr(bus_005[3]), .ciram_en(bus_005[2]),
        .ciram_a10(bus_005[1]), .irq(bus_005[0]), .chr_raw(bus_005[26]),
        .cpu_dout(do_005), .cpu_doe(doe_005), .snd(snd_005), .ppu_din(ppu_d), .ppu_dout(ppudo_005), .ppu_doe(ppudoe_005),
        .pausa(ss_os), .sst(sst_005), .snd_we(swe_005), .snd_i(si_005), .congelar(os_mode), .c_wa(c_wa), .c_wd(c_wd), .c_wtog(c_wtog), .c_clrtog(c_clrtog),
        .c_miss(c_miss), .c_req(c_req), .c_ref(c_ref) );
`else
    `N8_MAPPER_M5(mapper_mmc5, m005, bus_005, do_005, doe_005, snd_005, ppudo_005, ppudoe_005, sst_005, swe_005, si_005)
`endif
    // Bandai FCG (16, 153, 157, 159; con las EEPROM serie), desde el 100.RBF (fase 3 de los save states)
    wire [127:0] sst_016;
    // (como N8_MAPPER_D_TP, con el R/W de verdad: en el modo SS el OS lee y escribe las EEPROM por su ventana)
    wire [26:0] bus_016;
    wire [7:0]  do_016, doe_016;
    assign bus_016[26] = 1'b0;
    mapper_bandaifcg m016 (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .cpu_rw_os(cpu_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk), .map_id(mapper_id[7:0]),
        .chr_size(chr_size),
        .prg_a(bus_016[25:17]), .chr_a(bus_016[16:8]), .prg_rom_en(bus_016[7]), .prg_ram_en(bus_016[6]),
        .prg_wr(bus_016[5]), .chr_en(bus_016[4]), .chr_wr(bus_016[3]), .ciram_en(bus_016[2]),
        .ciram_a10(bus_016[1]), .irq(bus_016[0]), .cpu_dout(do_016), .cpu_doe(doe_016), .pausa(ss_os), .sst(sst_016) );
`endif

    // Un número de mapper no implementado (o de otro RBF) se comporta como NROM.
`ifdef N8_RBF_104
    // fase 4, lote 4: IRQ por ciclos de CPU (mapper_irqcpu.v). En el 102 hasta el 2026-11-24 (lo llenaba al 94 %).
    wire [47:0] sst_408;
    `N8_MAPPER_TP(mapper_irqcpu, m408, bus_408, sst_408)
    `N8_MAPPER(mapper_kaiser56, m456, bus_456)
    `N8_MAPPER(mapper_scan4, m491, bus_491)
    `N8_MAPPER(mapper_nwc105, m405, bus_405)
    wire [15:0] sst_499, sst_319;           // fase 6a
    wire [63:0] sst_286;
    `N8_MAPPER_XD_TR(mapper_misc4, m499, bus_499, do_499, doe_499, sst_499)
    `N8_MAPPER_T(mapper_hp898f, m319, bus_319, sst_319)   // NES 2.0 319 (HP-898F)
    `N8_MAPPER_TR(mapper_bs5, m286, bus_286, sst_286)      // NES 2.0 286 (Waixing BS-5)
    wire [127:0] sst_268;
    `N8_MAPPER_SM_PR(mapper_coolboy, m268, bus_268, sst_268)   // NES 2.0 268 (Coolboy; submapper: PRG-RAM)
    // fase 4, lote 2: variantes del MMC3 (segunda instancia, GRUPO 1). En el 102 hasta la fase 6b de los save states (lo llenaba).
    wire [127:0] sst_404;
    `N8_MAPPER_XD_PR(mapper_mmc3b, m404, bus_404, do_404, doe_404, sst_404)
`endif
`ifdef N8_RBF_105
    `N8_MAPPER_XD(mapper_jy, m590, bus_590, do_590, doe_590)
    wire [127:0] sst_504;                   // fase 6b
    `N8_MAPPER_XD_PR(mapper_mmc3c, m504, bus_504, do_504, doe_504, sst_504)
    `N8_MAPPER(mapper35, m535, bus_535)
    wire [127:0] sst_176;                   // fase 6b
    wire         swe_176;
    wire [7:0]   si_176;
    `N8_MAPPER_X_SR(mapper_fk23c, m176, bus_176, sst_176, swe_176, si_176)
    wire [23:0] sst_559;                    // fase 6a (el 59)
    `N8_MAPPER_XDP_T(mapper_pirate, m559, bus_559, do_559, doe_559, ppudo_559, ppudoe_559, sst_559)   // 59, 83, 253
`endif
`ifdef N8_RBF_106
    `N8_MAPPER_S_SS(mapper_vrc7,   m085, bus_085, snd_085, sst_085, swe_085, si_085)   // VRC7 con su sonido FM (vrc7_fm.v)
`endif
`ifdef N8_RBF_107
    // 107.RBF: el reproductor NSF (mapper 31) con los chips de sonido VRC6, MMC5, Namco 163 y Sunsoft 5B (los que
    // declare el NSF: el OS los pasa en cfg[2], [4], [5] y [6]), 1 KiB de RAM para el reproductor en $5400-$57FF y
    // el nivel de cada canal en $5800-$5837 (nsf_niveles.v). El OS lo carga para todos los NSF (docs/reproductor-nsf.md).
    `N8_MAPPER_DS(mapper_nsf, m031, bus_031, do_031, doe_031, snd_031)
`endif
`ifdef N8_RBF_108
    // 108.RBF: el mismo reproductor NSF con el chip VRC7 (vrc7_fm.v) en lugar de los otros cuatro, que no caben con él.
    // El OS lo carga para los NSF que declaran el VRC7 y ningún otro chip (docs/reproductor-nsf.md).
    `N8_MAPPER_DS(mapper_nsf_vrc7, m031, bus_031, do_031, doe_031, snd_031)
`endif
`ifdef N8_RBF_109
    // 109.RBF: el reproductor NSF con el chip del FDS (snd_fds.v), RAM en $6000-$DFFF (la SRAM PRG) y bancos en
    // $5FF6/$5FF7. El OS lo carga para los NSF que declaran el FDS (docs/reproductor-nsf.md).
    `N8_MAPPER_DS(mapper_nsf_fds, m031, bus_031, do_031, doe_031, snd_031)
`endif
`ifdef N8_RBF_112
    // 112.RBF: multijuego (ROMs de más de 512 KiB de PRG por trozos; el 228 = Action 52) y la vuelta suave de la
    // prueba F0 (mapper 766, con el NROM). El 228 normal (hasta 512 KiB) sigue en el 101.RBF.
    `N8_MAPPER_MJ(mapper_multi_b, m228mj, bus_228mj, hi_228mj, sst_228mj)
    assign mj_hi = {3'd0, hi_228mj};
    assign mj_hi8000 = 6'd0;
`elsif N8_RBF_111
    // 111.RBF: multijuego COOLBOY (NES 2.0 268 de más de 512 KiB; el 268 normal sigue en el 104.RBF). Los registros
    // solo vuelven a cero con RESET (map_reset) y se congelan en el modo OS (docs/multijuego.md).
    wire [26:0] bus_268mj;
    wire [5:0]  hi_268mj, hi8000_268mj;
    assign bus_268mj[26] = 1'b0;
    wire [127:0] sst_268mj;
    mapper_coolboy #(.MJ(1)) m268mj (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(map_reset), .clk(clk), .map_id(mapper_id[7:0]),
        .submapper(submapper),
        .prg_a(bus_268mj[25:17]), .chr_a(bus_268mj[16:8]), .prg_rom_en(bus_268mj[7]), .prg_ram_en(bus_268mj[6]),
        .prg_wr(bus_268mj[5]), .chr_en(bus_268mj[4]), .chr_wr(bus_268mj[3]), .ciram_en(bus_268mj[2]),
        .ciram_a10(bus_268mj[1]), .irq(bus_268mj[0]),
        .repon(ss_repon), .sst(sst_268mj), .pausa(1'b0), .congelar(os_mode || ss_os), .prg_hi(hi_268mj), .prg_hi8000(hi8000_268mj) );
    assign mj_hi = hi_268mj;
    assign mj_hi8000 = hi8000_268mj;
`elsif N8_RBF_114
    // 114.RBF: multijuego del mapper 45 de más de 512 KiB (el 45 normal sigue en el 102.RBF). Los registros solo vuelven
    // a su valor de encendido con RESET (map_reset) y se congelan en el modo OS (docs/multijuego.md).
    wire [26:0] bus_045mj;
    wire [5:0]  hi_045mj, hi8000_045mj;
    assign bus_045mj[26] = 1'b0;
    wire [127:0] sst_045mj;
    mapper_45mj m045mj (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(map_reset), .clk(clk), .map_id(mapper_id[7:0]),
        .prg_a(bus_045mj[25:17]), .chr_a(bus_045mj[16:8]), .prg_rom_en(bus_045mj[7]), .prg_ram_en(bus_045mj[6]),
        .prg_wr(bus_045mj[5]), .chr_en(bus_045mj[4]), .chr_wr(bus_045mj[3]), .ciram_en(bus_045mj[2]),
        .ciram_a10(bus_045mj[1]), .irq(bus_045mj[0]),
        .repon(ss_repon), .sst(sst_045mj), .congelar(os_mode || ss_gancho), .prg_hi(hi_045mj), .prg_hi8000(hi8000_045mj) );
    assign mj_hi = hi_045mj;
    assign mj_hi8000 = hi8000_045mj;
`else
    assign mj_hi = 6'd0;
    assign mj_hi8000 = 6'd0;
`endif
`ifdef N8_RBF_113
    // 113.RBF: el mapper 63 (Powerful 250-in-1, hasta 4 MiB de PRG) con la caché de bancos (docs/cache-bancos.md).
    // El latch solo vuelve a cero con RESET (map_reset) y se congela en el modo OS.
    wire       miss63, miss_a63, miss53;
    wire [7:0] req63, ref63, req53, ref53;
    wire [26:0] bus_063;
    assign bus_063[26] = 1'b0;
    wire [127:0] sst_063;
    mapper_bmc63 m063 (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(map_reset), .clk(clk), .map_id(mapper_id[7:0]),
        .prg_a(bus_063[25:17]), .chr_a(bus_063[16:8]), .prg_rom_en(bus_063[7]), .prg_ram_en(bus_063[6]),
        .prg_wr(bus_063[5]), .chr_en(bus_063[4]), .chr_wr(bus_063[3]), .ciram_en(bus_063[2]),
        .ciram_a10(bus_063[1]), .irq(bus_063[0]),
        .repon(ss_repon), .sst(sst_063), .congelar(os_mode || ss_os), .c_wa(c_wa), .c_wd(c_wd), .c_wtog(c_wtog), .c_clrtog(c_clrtog),
        .c_miss(miss63), .c_miss_a(miss_a63), .c_req(req63), .c_ref(ref63) );
    // Y el mapper 53 (Supervision, los «Super 8-in-1»; 1.3.0.70): el menú fijo en la SRAM y el juego elegido, entero.
    wire [26:0] bus_053;
    assign bus_053[26] = 1'b0;
    assign bus_053[6]  = 1'b0;
    assign bus_053[5]  = 1'b0;
    assign bus_053[0]  = 1'b0;
    wire [127:0] sst_053;
    mapper_sv53 m053 (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_wr_n(ppu_wr_n), .rst(map_reset), .clk(clk),
        .prg_a(bus_053[25:17]), .chr_a(bus_053[16:8]), .prg_rom_en(bus_053[7]),
        .chr_en(bus_053[4]), .chr_wr(bus_053[3]), .ciram_en(bus_053[2]), .ciram_a10(bus_053[1]),
        .repon(ss_repon), .sst(sst_053), .congelar(os_mode || ss_os), .c_wa(c_wa), .c_wd(c_wd), .c_wtog(c_wtog), .c_miss(miss53), .c_req(req53), .c_ref(ref53) );
    // en el modo OS el mapper es el $FF: se ve cuál estaba por el que se paró (es53_u)
    reg es53_u = 1'b0;
    always @(posedge clk) if (!os_mode) es53_u <= es53;
    assign c_miss   = es53 ? miss53 : miss63;
    assign c_miss_a = es53 ? miss53 : miss_a63;
    assign c_req    = es53 ? req53 : req63;
    assign c_ref    = es53_u ? ref53 : ref63;
`endif
`ifdef N8_RBF_115
    // 115.RBF: el mapper 176 (FK23C, hasta 16 MiB de PRG; submapper 3 = Super Mario 160-in-1) con la caché de bancos.
    // Los registros solo vuelven al encendido con RESET (map_reset) y se congelan en el modo OS.
    wire [26:0] bus_176c;
    wire [127:0] sst_176c;
    wire         swe_176c;
    wire [7:0]   si_176c;
    mapper_fk23c_cache m176c (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(map_reset), .clk(clk), .map_id(mapper_id[7:0]),
        .submapper(submapper), .chr_size(chr_size),
        .prg_a(bus_176c[25:17]), .chr_a(bus_176c[16:8]), .prg_rom_en(bus_176c[7]), .prg_ram_en(bus_176c[6]),
        .prg_wr(bus_176c[5]), .chr_en(bus_176c[4]), .chr_wr(bus_176c[3]), .ciram_en(bus_176c[2]),
        .ciram_a10(bus_176c[1]), .irq(bus_176c[0]), .chr_raw(bus_176c[26]),
        .repon(ss_repon), .sst(sst_176c), .snd_we(swe_176c), .snd_i(si_176c), .congelar(os_mode || ss_gancho), .c_wa(c_wa), .c_wd(c_wd), .c_wtog(c_wtog), .c_clrtog(c_clrtog),
        .c_miss(c_miss), .c_miss_a(c_miss_a), .c_req(c_req), .c_info(c_info), .c_ref(c_ref) );
`endif
`ifdef N8_RBF_116
    // 116.RBF: el mapper 162 (FS304, hasta 2 MiB de PRG, CHR-RAM y PRG-RAM con pila) con la caché de bancos.
    // Los registros solo vuelven a cero con RESET (map_reset) y se congelan en el modo OS.
    wire [26:0] bus_162c;
    wire [127:0] sst_162c;
    assign bus_162c[26] = 1'b0;
    mapper_fs304_cache m162c (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(map_reset), .clk(clk), .map_id(mapper_id[7:0]),
        .prg_a(bus_162c[25:17]), .chr_a(bus_162c[16:8]), .prg_rom_en(bus_162c[7]), .prg_ram_en(bus_162c[6]),
        .prg_wr(bus_162c[5]), .chr_en(bus_162c[4]), .chr_wr(bus_162c[3]), .ciram_en(bus_162c[2]),
        .ciram_a10(bus_162c[1]), .irq(bus_162c[0]),
        .repon(ss_repon), .sst(sst_162c), .congelar(os_mode || ss_os), .c_wa(c_wa), .c_wd(c_wd), .c_wtog(c_wtog), .c_clrtog(c_clrtog),
        .c_miss(c_miss), .c_miss_a(c_miss_a), .c_req(c_req), .c_ref(c_ref) );
`endif
`ifdef N8_RBF_118
    // 118.RBF: el mapper 256 (OneBus) con la caché de la PRG y de la CHR. Los registros solo vuelven al encendido con RESET
    // (map_reset) y se congelan en el modo OS.
    wire [26:0] bus_256c;
    assign bus_256c[26] = 1'b1;
    assign bus_256c[3]  = 1'b0;
    wire [127:0] sst_256c;
    mapper_onebus_cache m256c (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .rst(map_reset), .clk(clk),
        .prg_a(bus_256c[25:17]), .chr_a(bus_256c[16:8]), .prg_rom_en(bus_256c[7]), .prg_ram_en(bus_256c[6]),
        .prg_wr(bus_256c[5]), .chr_en(bus_256c[4]), .ciram_en(bus_256c[2]), .ciram_a10(bus_256c[1]), .irq(bus_256c[0]),
        .repon(ss_repon), .sst(sst_256c), .congelar(os_mode || ss_gancho), .c_lado(c_lado), .c_wa(c_wa), .c_wd(c_wd), .c_wtog(c_wtog), .c_clrtog(c_clrtog),
        .c_miss(c_miss), .c_miss_a(c_miss_a), .c_req(c_req), .c_info(c_info), .c_ref(c_ref) );
`endif
`ifdef N8_RBF_119
    // 119.RBF: el mapper 90 (45-in-1 JY-120A). Los registros solo vuelven al encendido con RESET (map_reset).
    wire [26:0] bus_090c;
    wire [7:0]  do_090c, doe_090c;
    assign bus_090c[26] = 1'b1;
    assign bus_090c[3]  = 1'b0;
    wire [127:0] sst_090c;
    wire         swe_090c;
    wire [7:0]   si_090c;
    mapper_jy_cache m090c (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .cfg(cfg), .rst(map_reset), .clk(clk),
        .prg_a(bus_090c[25:17]), .chr_a(bus_090c[16:8]), .prg_rom_en(bus_090c[7]), .prg_ram_en(bus_090c[6]),
        .prg_wr(bus_090c[5]), .chr_en(bus_090c[4]), .ciram_en(bus_090c[2]), .ciram_a10(bus_090c[1]), .irq(bus_090c[0]),
        .cpu_dout(do_090c), .cpu_doe(doe_090c),
        .repon(ss_repon), .sst(sst_090c), .snd_we(swe_090c), .snd_i(si_090c), .congelar(os_mode || ss_gancho), .c_lado(c_lado), .c_wa(c_wa), .c_wd(c_wd), .c_wtog(c_wtog),
        .c_miss(c_miss), .c_miss_a(c_miss_a), .c_req(c_req), .c_info(c_info), .c_ref(c_ref) );
`endif
`ifdef N8_RBF_122
    // 122.RBF: un MINDKIDS (268, submapper 1) de 2 MiB que cabe entero entre la SRAM PRG y la PRG-RAM (Jim Power). No es
    // un multijuego: nada de trozos ni paradas; los registros vuelven a cero en el modo OS y con cualquier RESET.
    wire [26:0] bus_122;
    assign bus_122[26] = 1'b0;
    mapper_coolboy #(.MJ(2)) m122 (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(cpu_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode || map_reset), .clk(clk),
        .map_id(mapper_id[7:0]), .submapper(submapper),
        .prg_a(bus_122[25:17]), .chr_a(bus_122[16:8]), .prg_rom_en(bus_122[7]), .prg_ram_en(bus_122[6]),
        .prg_wr(bus_122[5]), .chr_en(bus_122[4]), .chr_wr(bus_122[3]), .ciram_en(bus_122[2]), .ciram_a10(bus_122[1]), .irq(bus_122[0]),
        .pausa(1'b0), .repon(1'b0), .congelar(1'b0), .prg_hi(), .prg_hi8000() );
`endif
`ifdef N8_RBF_121
    // 121.RBF: los registros solo vuelven al encendido con RESET (map_reset) y se congelan en el modo OS.
    wire [26:0] bus_121;
    assign bus_121[26] = 1'b1;
    wire [127:0] sst_121;
    mapper_varios_cache m121 (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(map_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .placa(submapper), .rst(map_reset), .clk(clk),
        .prg_a(bus_121[25:17]), .chr_a(bus_121[16:8]), .prg_rom_en(bus_121[7]), .prg_ram_en(bus_121[6]),
        .prg_wr(bus_121[5]), .chr_en(bus_121[4]), .chr_wr(bus_121[3]), .ciram_en(bus_121[2]), .ciram_a10(bus_121[1]), .irq(bus_121[0]),
        .repon(ss_repon), .sst(sst_121), .congelar(os_mode || ss_gancho), .c_lado(c_lado), .c_wa(c_wa), .c_wd(c_wd), .c_wtog(c_wtog),
        .c_miss(c_miss), .c_miss_a(c_miss_a), .c_req(c_req), .c_info(c_info), .c_ref(c_ref) );
`endif
`ifdef N8_RBF_124
    // 124.RBF: el reproductor NSF con los seis chips a la vez (VRC6, VRC7, FDS, MMC5, N163 y 5B) y la memoria del 107. El
    // OS lo carga para los NSF que declaran varios chips que no caben juntos en los otros (docs/reproductor-nsf.md).
    `N8_MAPPER_DS(mapper_nsf_multi, m031, bus_031, do_031, doe_031, snd_031)
`endif
`ifdef N8_RBF_254
    // 254.RBF: Famicom Disk System (BIOS del usuario parcheada por el OS; docs/fds-diseno.md)
    `N8_MAPPER_DS_SS(mapper_fds, m254, bus_254, do_254, doe_254, snd_254, sst_254, swe_254, si_254)   // con el sonido del FDS (snd_fds.v)
`endif
`ifdef N8_RBF_120
    // RBF 120 de PRUEBA (el 110 del autor) (fase 0 de los save states): mapper 239 = NROM + espía del mando, gancho del vector NMI y
    // modo 11 del CPLD a petición (mapper_prueba_ss.v, docs/save-states-diseno.md).
    wire [26:0] bus_239;
    wire [7:0]  do_239, doe_239;
    wire        os_bus_239, os_bus00_239, os_bus00l_239, os_bus00w_239;
    assign bus_239[26] = 1'b0;
    mapper_prueba_ss m239 (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(cpu_rw), .m2(m2),
        .ppu_a(ppu_a), .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(os_mode), .clk(clk),
        .map_id(mapper_id[7:0]), .bios_off(cpld_bios_off),
        .prg_a(bus_239[25:17]), .chr_a(bus_239[16:8]), .prg_rom_en(bus_239[7]), .prg_ram_en(bus_239[6]),
        .prg_wr(bus_239[5]), .chr_en(bus_239[4]), .chr_wr(bus_239[3]), .ciram_en(bus_239[2]),
        .ciram_a10(bus_239[1]), .irq(bus_239[0]), .cpu_dout(do_239), .cpu_doe(doe_239), .os_bus(os_bus_239),
        .os_bus00(os_bus00_239), .os_bus00_4016(os_bus00l_239), .os_bus00_apu(os_bus00w_239) );
`endif
    reg [26:0] g;
    always @(*) begin
        case (mapper_id)
`ifdef N8_RBF_100
            8'd1, 8'd155:                     g = bus_001;
            8'd2, 8'd180:                     g = bus_002;
            8'd3, 8'd185:                     g = bus_003;
            8'd4, 8'd37, 8'd47, 8'd115,
            8'd118, 8'd119, 8'd189, 8'd220:   g = bus_004; // 220: legacy N8 debug alias, not a new chip
            8'd7:                             g = bus_007;
            8'd9, 8'd10:                      g = bus_009;
            8'd11, 8'd144:                    g = bus_011;
            8'd18:                            g = bus_018;
            8'd21, 8'd22, 8'd23, 8'd25,
            8'd27, 8'd183, 8'd252:            g = bus_021;
            8'd33, 8'd48:                     g = bus_033;
            8'd34:                            g = bus_034;
            8'd66:                            g = bus_066;
            8'd69:                            g = bus_069;
            8'd70:                            g = bus_070;
            8'd71:                            g = bus_071;
            8'd79, 8'd146:                    g = bus_079;
            8'd86:                            g = bus_086;
            8'd87:                            g = bus_087;
            8'd113:                           g = bus_113;
            8'd140:                           g = bus_140;
            8'd148:                           g = bus_148;
            8'd152:                           g = bus_152;
            8'd184:                           g = bus_184;
            8'd206, 8'd76, 8'd88, 8'd95,
            8'd154:                           g = bus_206;
            8'd210:                           g = bus_210;
            8'd232:                           g = bus_232;
`endif
`ifdef N8_RBF_101
            8'd24, 8'd26:                     g = bus_024;
            8'd32:                            g = bus_032;
            8'd41, 8'd46, 8'd228, 8'd241:     g = bus_041;
            8'd64, 8'd158:                    g = bus_064;
            8'd65:                            g = bus_065;
            8'd67:                            g = bus_067;
            8'd68:                            g = bus_068;
            8'd72, 8'd92:                     g = bus_072;
            8'd75, 8'd151:                    g = bus_075;   // 151 = VRC1 (versión VS)
            8'd78:                            g = bus_078;
            8'd80, 8'd207:                    g = bus_080;
            8'd82:                            g = bus_082;
            8'd89, 8'd93:                     g = bus_089;
            8'd112:                           g = bus_112;
            8'd133:                           g = bus_133;
            8'd137, 8'd138, 8'd139, 8'd141:   g = bus_141;
            8'd156:                           g = bus_156;
            8'd193:                           g = bus_193;
            8'd243, 8'd150:                   g = bus_243;
            8'd36, 8'd132, 8'd136, 8'd143,
            8'd147, 8'd172, 8'd173:           g = bus_132;
`endif
`ifdef N8_RBF_102
            8'd19:                            g = bus_019;
            8'd13, 8'd15, 8'd38, 8'd57, 8'd58, 8'd61, 8'd94, 8'd97,
            8'd101, 8'd107, 8'd145, 8'd149, 8'd177, 8'd200, 8'd201,
            8'd202, 8'd203, 8'd212, 8'd213, 8'd214, 8'd216, 8'd227,
            8'd229, 8'd231, 8'd240, 8'd242, 8'd244, 8'd246,
            8'd28, 8'd30, 8'd31, 8'd51, 8'd60, 8'd77, 8'd96, 8'd103,
            8'd108, 8'd164, 8'd168, 8'd171, 8'd175, 8'd178, 8'd188,
            8'd190, 8'd221:                   g = bus_400;
            8'd116:                           g = bus_116;
`endif
`ifdef N8_RBF_103
            8'd5:                             g = bus_005;
            8'd16, 8'd153, 8'd157, 8'd159:   g = bus_016;
`endif
`ifdef N8_RBF_104
            8'd40, 8'd42, 8'd50, 8'd73, 8'd106,
            8'd142:                           g = bus_408;
            8'd56:                            g = bus_456;
            8'd91,8'd117,8'd222:               g = bus_491;
            8'd105:                           g = bus_405;
            8'd99,8'd111,8'd186,8'd234:        g = bus_499;
            12'd319:                           g = bus_319;
            12'd286:                           g = bus_286;
            12'd268:                           g = bus_268;
            8'd12, 8'd44, 8'd45, 8'd49, 8'd52, 8'd74, 8'd134, 8'd182,
            8'd187, 8'd191, 8'd196, 8'd197, 8'd198, 8'd199, 8'd205,
            8'd238, 8'd245, 8'd249, 8'd250:   g = bus_404;
`endif
`ifdef N8_RBF_105
            8'd90,8'd209,8'd211:               g = bus_590;
            8'd35:                             g = bus_535;
            8'd176:                            g = bus_176;
            8'd59,8'd83,8'd253:                g = bus_559;
            8'd114,8'd121,8'd165,8'd192,8'd194,
            8'd195,8'd208,8'd215,8'd219,8'd248: g = bus_504;
`endif
`ifdef N8_RBF_106
            8'd85:                             g = bus_085;
`endif
`ifdef N8_RBF_107
            8'd31:                             g = bus_031;
`endif
`ifdef N8_RBF_108
            8'd31:                             g = bus_031;
`endif
`ifdef N8_RBF_109
            8'd31:                             g = bus_031;
`endif
`ifdef N8_RBF_112
            8'd228:                            g = bus_228mj;
`endif
`ifdef N8_RBF_111
            12'd268:                           g = bus_268mj;
`endif
`ifdef N8_RBF_114
            12'd45:                            g = bus_045mj;
`endif
`ifdef N8_RBF_113
            8'd63:                             g = bus_063;
            12'd256:                           g = bus_053;
`endif
`ifdef N8_RBF_115
            12'd176:                           g = bus_176c;
`endif
`ifdef N8_RBF_116
            12'd162:                           g = bus_162c;
`endif
`ifdef N8_RBF_118
            12'd256:                           g = bus_256c;
`endif
`ifdef N8_RBF_119
            12'd256:                           g = bus_090c;
`endif
`ifdef N8_RBF_121
            12'd256:                           g = bus_121;
`endif
`ifdef N8_RBF_122
            12'd268:                           g = bus_122;
`endif
`ifdef N8_RBF_124
            8'd31:                             g = bus_031;
`endif
`ifdef N8_RBF_254
            8'd254:                            g = bus_254;
`endif
`ifdef N8_RBF_120
            8'd239:                            g = bus_239;
`endif
            default:                          g = bus_000;
        endcase
    end

    // Lecturas de registros (fase 3d): dato y bits que conduce cada mapper. 0 = no conduce.
`ifdef N8_RBF_111
    // 111.RBF: registro de los últimos 64 ciclos del juego antes de cada vuelta al OS (diagnóstico, mj_log.v)
    wire       log_doe;
    wire [7:0] log_dout;
    mj_log mjlog (.clk(clk), .m2(m2), .cpu_a(cpu_a), .romsel_n(cpu_romsel_n), .cpu_rw(cpu_rw), .os_mode(os_mode),
                  .on(mj_on), .doe(log_doe), .dout(log_dout));
`endif
    reg [7:0] g_dout, g_doe;
    always @(*) begin
        g_dout = 8'd0; g_doe = 8'd0;
        case (mapper_id)
`ifdef N8_RBF_100
            8'd115:                                 begin g_dout = do_004; g_doe = doe_004; end
`endif
`ifdef N8_RBF_101
            8'd243, 8'd150:                         begin g_dout = do_243; g_doe = doe_243; end
            8'd36, 8'd132, 8'd136, 8'd143,
            8'd147, 8'd172, 8'd173:                 begin g_dout = do_132; g_doe = doe_132; end
`endif
`ifdef N8_RBF_102
            8'd19:                                  begin g_dout = do_019; g_doe = doe_019; end
            8'd212, 8'd188:                         begin g_dout = do_400; g_doe = doe_400; end
`endif
`ifdef N8_RBF_103
            8'd5:                                   begin g_dout = do_005; g_doe = doe_005; end
            8'd16, 8'd157, 8'd159:                  begin g_dout = do_016; g_doe = doe_016; end
            // modo OS: la ventana $5400-$55FF de las EEPROM del Bandai (el único módulo que conduce en el OS)
            8'hFF:                                  begin g_dout = do_016; g_doe = doe_016; end
`endif
`ifdef N8_RBF_104
            8'd186: begin g_dout=do_499; g_doe=doe_499; end
            8'd187, 8'd238:                         begin g_dout = do_404; g_doe = doe_404; end
`endif
`ifdef N8_RBF_105
            8'd90,8'd209,8'd211: begin g_dout=do_590; g_doe=doe_590; end
            8'd121,8'd165,8'd208,8'd219,8'd248: begin g_dout=do_504; g_doe=doe_504; end
            8'd59,8'd83: begin g_dout=do_559; g_doe=doe_559; end
`endif
`ifdef N8_RBF_107
            8'd31: begin g_dout=do_031; g_doe=doe_031; end
`endif
`ifdef N8_RBF_108
            8'd31: begin g_dout=do_031; g_doe=doe_031; end
`endif
`ifdef N8_RBF_109
            8'd31: begin g_dout=do_031; g_doe=doe_031; end
`endif
`ifdef N8_RBF_124
            8'd31: begin g_dout=do_031; g_doe=doe_031; end
`endif
`ifdef N8_RBF_254
            8'd254: begin g_dout=do_254; g_doe=doe_254; end
`endif
`ifdef N8_RBF_120
            8'd239: begin g_dout=do_239; g_doe=doe_239; end
`endif
`ifdef N8_RBF_119
            12'd256: begin g_dout=do_090c; g_doe=doe_090c; end
`endif
            default: ;
        endcase
        // vuelta suave y multijuego (112.RBF): las lecturas del JMP ($FFFC) que la FPGA pone en lugar de la ROM y, en el
        // modo OS, la ventana $5FF8-$5FFF con lo que necesita el OS para cargar el trozo y seguir (n8_os_iface.v)
        if (vs_doe) begin g_dout = vs_dout; g_doe = 8'hFF; end
`ifdef N8_RBF_111
        if (log_doe) begin g_dout = log_dout; g_doe = 8'hFF; end
`endif
    end

    wire [18:10] g_prg_a = g[25:17];
    wire [18:10] g_chr_a = g[16:8];
    wire g_prg_rom_en = g[7], g_prg_ram_en = g[6], g_prg_wr = g[5];
    wire g_chr_en = g[4], g_chr_wr = g[3], g_ciram_en = g[2], g_ciram_a10 = g[1], g_irq = g[0];
    wire g_chr_raw = g[26];

    // ------------------------------------------------------------ 4 pantallas
    // MAP_CFG bit 3 = 4 pantallas (mismo bit que el byte 6 de la cabecera iNES; el OS v13
    // guarda cabecera[6] & $1B, que lo conserva). Vale para cualquier mapper: $2000-$3EFF
    // deja de ir a la CIRAM de la consola (2 KB) y va a 4 KB de la SRAM CHR, como la RAM extra
    // de los cartuchos TVROM/TR1ROM (Rad Racer II). $3000-$3EFF es espejo de $2000-$2EFF.
    // Zona: CHR 0x7E000-0x7EFFF, fuera de la CHR de cualquier juego de <= 504 KB y sin tocar
    // 0x7F000-0x7FFFF, que el menú del OS usa (registro 130 = 0 -> ventana $0000 = banco 127).
    // Nuestro OS futuro debe poner este bit cuando la cabecera lo pida.
    localparam [18:12] NT_RAM_BANK = 7'b1111110;
    // Excepción: 78 (Holy Diver), 137 (The Great Wall) y 154 (Devil Man) llevan el bit 3 como marca
    // de "mirroring controlado por el mapper" (convención iNES de NESdev), no como RAM extra.
    // 30 (UNROM 512) con los bits 3 y 0 = 1 y 0: pantalla única elegida por el mapper, no 4 pantallas.
    wire mir_flag = (mapper_id == 8'd78) || (mapper_id == 8'd137) || (mapper_id == 8'd154) ||
                    (mapper_id == 8'd30 && !cfg[0]);
    wire nt_ram = !os_mode && cfg[3] && !mir_flag && ppu_a[13];
    // Modo SS (save states): las nametables lineales, $2000-$27FF = las dos páginas de la CIRAM (y $2800-$2FFF, otra vez),
    // sea cual sea el espejo del mapper: el OS las lee y escribe enteras. Con 4 pantallas (30 y 77), las cuatro de la RAM extra en $2000-$2FFF.
    wire ss_nt  = ss_os && ppu_a[13] && !nt_ram;
    // Y los patrones (fase 2): $0000-$1FFF = los 8 KiB de CHR del juego tal cual (la CHR-RAM, que el MMC1 y el MMC3 ponen en
    // bancos: por el mapa del juego se leería desordenada o incompleta), escribibles solo si son RAM (cfg[7]); con la vista
    // de la fuente (menú y mensajes dentro del juego), el banco 127 de 4 KiB, donde el menú del OS deja su fuente de color 1
    // (principal.s: subir_fuente, con REG_CHR = 0), en las dos tablas y sin escribir.
    // Con 512 KiB de CHR-ROM ese banco es del juego: el OS pone la fuente en los primeros 8 KiB (ss_presta) y luego los repone.
    wire ss_chr = ss_os && !ppu_a[13];
    // El TQROM (119) tiene CHR-ROM y, aparte, 8 KiB de CHR-RAM en 0x7C000 (mapper_mmc3.v): el modo SS ve esa RAM.
    // Igual los Waixing y el 165 (fase 6b: 74, 165, 191, 192, 194, 195 y 199) y el 77, con 6 KiB en 0x7C800-0x7DFFF (mapper_latch.v). En el 30, el 28 y el 96 (32 KiB de CHR-RAM) y el 13 (16 KiB), el
    // OS elige el banco de 8 KiB; con los demás mappers lo deja siempre en el 0.
    // (en la simulación están todos los RBF a la vez)
    wire ss_tq  = 1'b0
`ifdef N8_RBF_100
                  || (mapper_id == 12'd119)
`endif
`ifdef N8_RBF_102
                  || (mapper_id == 12'd77)
`endif
`ifdef N8_RBF_104
                  || (mapper_id == 12'd74) || (mapper_id == 12'd191) || (mapper_id == 12'd199)
`endif
`ifdef N8_RBF_105
                  || (mapper_id == 12'd165) || (mapper_id == 12'd192) || (mapper_id == 12'd194) || (mapper_id == 12'd195)
`endif
                  ;
    // La CHR-RAM del 176 está en la mitad alta de la SRAM CHR (mapper_fk23c.v y mapper_fk23c_cache.v): sus 8 KiB, en 0x40000.
`ifdef N8_RBF_105
    wire ss_fk = (mapper_id == 12'd176);
`elsif N8_RBF_115
    wire ss_fk = 1'b1;                      // solo lleva el 176 (el OS no le activa los save states con CHR-ROM)
`else
    wire ss_fk = 1'b0;
`endif
`ifdef N8_RBF_102
    wire ss_51 = (mapper_id == 12'd51);     // solo lleva CHR-RAM, diga lo que diga la cabecera (mapper_latch.v)
    wire [1:0] ss_ch = ss_chr_b;
`else
    wire ss_51 = 1'b0;
    wire [1:0] ss_ch = 2'd0;
`endif

    // ------------------------------------------------------------ selección
    // PRG A12-A10 van siempre directos de la CPU en el juego: ningún mapper tiene bancos de PRG de menos de
    // 8 KB (comprobado en todos los módulos el 2026-11-05). Así el selector no los multiplexa (en el OS no:
    // su ventana de $4800 es de 2 KB).
    // Excepciones: 31 (bancos de 4 KB), 103 (página de RAM en $B800-$D7FF, desplazada) y 254 (ventana de 2 KB a la
    // SRAM PRG en $4800) dan A12-A10 ellos mismos.
    wire prg_low_map = (mapper_id == 8'd31) || (mapper_id == 8'd103) || (mapper_id == 8'd254);
    wire [18:10] s_prg_a  = os_map  ? os_prg_a      : prg_low_map ? g_prg_a : {g_prg_a[18:13], cpu_a[12:10]};
    wire [18:10] s_chr_a  = os_mode ? os_chr_a      :
                            nt_ram  ? {NT_RAM_BANK, ppu_a[11:10]} :
                            ss_chr  ? (ss_vista ? {7'h7F, ppu_a[11:10]} : {ss_tq | ss_fk, {3{ss_tq}}, ss_tq | ss_ch[1], ss_ch[0], ppu_a[12:10]}) : g_chr_a;
    // 188 (Karaoke Studio): con la ROM del casete elegida ($8000-$BFFF en los bancos 8-15) y una PRG de menos de
    // 256 KB no hay casete: bus abierto (si no, la ROM interna repetida parece un casete y el juego lista canciones
    // de más).
    wire no_cas188 = (mapper_id == 8'd188) && !prg_size[3] && !cpu_romsel_n && !cpu_a[14] && g_prg_a[17];
    wire s_prg_rom_en     = os_map  ? os_prg_rom_en : (g_prg_rom_en && !no_cas188);
    wire s_prg_ram_en     = os_map  ? os_prg_ram_en : g_prg_ram_en;
    wire s_prg_wr         = os_map  ? os_prg_wr     : g_prg_wr;
    wire s_chr_en         = os_mode ? os_chr_en     : nt_ram ? 1'b1       : ss_nt ? 1'b0      : ss_chr ? 1'b1 : g_chr_en;
    wire s_chr_wr         = os_mode ? os_chr_wr     : nt_ram ? !ppu_wr_n  : ss_nt ? 1'b0      :
                            ss_chr  ? ((cfg[7] || ss_tq || ss_51 || ss_fk || ss_presta) && !ss_vista && !ppu_wr_n) : g_chr_wr;
    wire s_ciram_en       = os_mode ? os_ciram_en   : nt_ram ? 1'b0       : ss_nt ? 1'b1      : ss_chr ? 1'b0 : g_ciram_en;
    wire s_ciram_a10      = os_mode ? os_ciram_a10  : ss_nt  ? ppu_a[10]  : g_ciram_a10;
    wire s_irq            = os_map  ? 1'b0          : g_irq;

    // 254 (FDS): la SRAM PRG entera (BIOS y caras del disco), sin la máscara PRG_SIZE del OS. 109.RBF (NSF del FDS):
    // la SRAM PRG es la RAM de $6000-$DFFF del NSF (el 109 solo tiene el mapper 31, el del reproductor).
`ifdef N8_RBF_109
    wire prg_raw = (mapper_id == 8'd254) || (mapper_id == 8'd31);
`else
    wire prg_raw = (mapper_id == 8'd254);
`endif
    wire [4:0] prg_mask = (os_map || prg_raw) ? 5'b11111 : prg_size;
    wire [5:0] chr_mask = (os_mode || nt_ram || g_chr_raw || ss_os) ? 6'b111111 : chr_size;   // RAM de 4 pantallas y CHR-RAM extra: sin máscara

    // ------------------------------------------------------------ pines
    assign prg_map = {s_prg_a[18:14] & prg_mask, s_prg_a[13:10]};
    assign chr_map = {s_chr_a[18:13] & chr_mask, s_chr_a[12:10]};

    wire cpu_mem_on = !mem_off && m2_ok;

    assign prg_ce_n = !(cpu_mem_on && s_prg_rom_en);
    assign ram_ce   =   cpu_mem_on && s_prg_ram_en && !s_prg_rom_en;
    // ------------------------------------------------------------ la FPGA conduce el bus de datos de la CPU
    // Solo en lecturas, con M2 alto, fuera del OS (salvo la ventana de las EEPROM), y con la habilitación estable dos ciclos de clk (40 ns).
    // /ROMSEL baja 15-30 ns después de subir M2: en ese hueco una lectura de ROM en $C101 o $D000 se parece
    // a una de $4101 o $5000; con 40 ns de espera ese instante nunca conduce. Quedan > 200 ns de M2 alto
    // para el dato. Se suelta en cuanto baja M2. Mientras tanto
    // las SRAM no sacan datos (prg_oe/ram_oe apagados). Solo los bits que conduce el chip real; los demás
    // quedan en Z y la CPU ve el bus abierto. Mismo esquema que el MMC5 del kit de Krikzz (hecho leído).
    // En el N8 de Famicom no hay transceptores: la FPGA llega al bus por 100 ohmios.
    // En el modo OS solo conduce la ventana de las EEPROM (mapper_bandaifcg.v, RBF 103), que el OS lee tras un RESET.
    // ------------------------------------------------------------ save states (ss_motor.v)
`ifdef N8_SS
    reg [127:0] ss_map;             // los registros que exporta el mapper del juego ($43E8-$43EF y $43D8-$43DF)
    always @(*) case (mapper_id)
`ifdef N8_RBF_100
        8'd1, 8'd155: ss_map = {80'd0, sst_001};
        8'd2, 8'd180: ss_map = {120'd0, sst_002};
        8'd3, 8'd185: ss_map = {120'd0, sst_003};
        8'd4, 8'd118, 8'd37, 8'd47,
        8'd115, 8'd189, 8'd119, 8'd220: ss_map = sst_004;    // (119: fase 5c; 220: 6b)
        8'd7:         ss_map = {120'd0, sst_007};
        // fase 3a
        8'd11, 8'd144: ss_map = {120'd0, sst_011};
        8'd33, 8'd48: ss_map = {40'd0, sst_033};
        8'd34:        ss_map = {96'd0, sst_034};
        8'd66:        ss_map = {120'd0, sst_066};
        8'd70:        ss_map = {112'd0, sst_070};
        8'd71:        ss_map = {112'd0, sst_071};
        8'd79, 8'd146: ss_map = {120'd0, sst_079};
        8'd86:        ss_map = {120'd0, sst_086};
        8'd87:        ss_map = {120'd0, sst_087};
        8'd113:       ss_map = {120'd0, sst_113};
        8'd140:       ss_map = {120'd0, sst_140};
        8'd148:       ss_map = {120'd0, sst_148};
        8'd152:       ss_map = {120'd0, sst_152};
        8'd184:       ss_map = {120'd0, sst_184};
        8'd206, 8'd76, 8'd88, 8'd95, 8'd154: ss_map = {48'd0, sst_206};    // (154: fase 5c)
        8'd232:       ss_map = {112'd0, sst_232};
        // fase 3b
        8'd9, 8'd10:  ss_map = {72'd0, sst_009};
        8'd21, 8'd22, 8'd23, 8'd25: ss_map = sst_021;
        8'd18:        ss_map = sst_018;
        8'd69:        ss_map = sst_069;
        8'd210:       ss_map = {24'd0, sst_210};
`endif
`ifdef N8_RBF_101
        8'd64, 8'd158: ss_map = sst_064;
        8'd24, 8'd26: ss_map = sst_024;     // fase 4a
        // fase 5a
        8'd75, 8'd151: ss_map = {80'd0, sst_075};    // (151: fase 6a)
        8'd32:        ss_map = {40'd0, sst_032};
        8'd65:        ss_map = {8'd0, sst_065};
        8'd80, 8'd207: ss_map = {40'd0, sst_080};
        8'd82:        ss_map = {24'd0, sst_082};
        8'd68:        ss_map = {64'd0, sst_068};
        8'd67:        ss_map = {56'd0, sst_067};
        8'd89, 8'd93: ss_map = {112'd0, sst_089};
        8'd72, 8'd92: ss_map = {104'd0, sst_072};
        8'd78:        ss_map = {120'd0, sst_078};
        // fase 6a. (Los registros del 243 y el 150 son los mismos que los del 8259, con las mismas escrituras: salen del otro módulo.)
        8'd137, 8'd138, 8'd139, 8'd141,
        8'd150, 8'd243: ss_map = {88'd0, sst_141};
        8'd36, 8'd132, 8'd136, 8'd143, 8'd147,
        8'd172, 8'd173: ss_map = {80'd0, sst_132};
        8'd133:       ss_map = {120'd0, sst_133};
        8'd112:       ss_map = {40'd0, sst_112};
        8'd156:       ss_map = {40'd0, sst_156};
        8'd193:       ss_map = {96'd0, sst_193};
        8'd41, 8'd46, 8'd228, 8'd241: ss_map = {104'd0, sst_041};
`endif
`ifdef N8_RBF_106
        8'd85:        ss_map = sst_085;     // fase 4a
`endif
`ifdef N8_RBF_103
        8'd16, 8'd153,
        8'd157, 8'd159: ss_map = sst_016;   // (157 y 159: fase 5b)
        8'd5:         ss_map = sst_005;     // fase 4b
`endif
`ifdef N8_RBF_102
        8'd19:        ss_map = sst_019;     // fase 4b
        8'd116:       ss_map = sst_116;     // fase 6b
        8'd94, 8'd97, 8'd188,
        8'd77, 8'd30,
        8'd13, 8'd28, 8'd96,                // fase 5c (77 y 30: 5d; 13, 28 y 96: 5e)
        8'd15, 8'd31, 8'd38, 8'd51, 8'd57, 8'd58, 8'd60, 8'd61, 8'd101, 8'd107, 8'd108, 8'd145, 8'd149,   // fase 6a
        8'd164, 8'd171, 8'd175, 8'd177, 8'd190, 8'd200, 8'd201, 8'd202, 8'd203, 8'd212, 8'd213, 8'd214,
        8'd216, 8'd221, 8'd227, 8'd229, 8'd231, 8'd240, 8'd242, 8'd244, 8'd246: ss_map = {64'd0, sst_400};
`endif
`ifdef N8_RBF_104
        8'd73:        ss_map = {80'd0, sst_408};    // fase 5c
        8'd234:       ss_map = {112'd0, sst_499};   // fase 6a
        12'd286:      ss_map = {64'd0, sst_286};
        12'd319:      ss_map = {112'd0, sst_319};
        12'd268:      ss_map = sst_268;     // fase 6b
        8'd12, 8'd44, 8'd45, 8'd49, 8'd52, 8'd74, 8'd134, 8'd182, 8'd187, 8'd191, 8'd196, 8'd197, 8'd198,   // fase 6b
        8'd199, 8'd205, 8'd238, 8'd245, 8'd249, 8'd250: ss_map = sst_404;
`endif
`ifdef N8_RBF_105
        8'd59:        ss_map = {104'd0, sst_559};   // fase 6a
        8'd176:       ss_map = sst_176;     // fase 6b
        8'd114, 8'd121, 8'd165, 8'd192, 8'd194, 8'd195, 8'd208, 8'd215, 8'd219, 8'd248: ss_map = sst_504;   // fase 6b
`endif
        // ROM grandes, con paradas
`ifdef N8_RBF_111
        12'd268:      ss_map = sst_268mj;
`endif
`ifdef N8_RBF_112
        8'd228:       ss_map = {104'd0, sst_228mj};
`endif
`ifdef N8_RBF_113
        8'd63:        ss_map = sst_063;
        12'd256:      ss_map = sst_053;
`endif
`ifdef N8_RBF_114
        12'd45:       ss_map = sst_045mj;
`endif
`ifdef N8_RBF_115
        12'd176:      ss_map = sst_176c;
`endif
`ifdef N8_RBF_116
        8'd162:       ss_map = sst_162c;
`endif
`ifdef N8_RBF_118
        12'd256:      ss_map = sst_256c;
`endif
`ifdef N8_RBF_119
        12'd256:      ss_map = sst_090c;
`endif
`ifdef N8_RBF_121
        12'd256:      ss_map = sst_121;
`endif
`ifdef N8_RBF_254
        8'd254:       ss_map = sst_254;     // fase 4b
`endif
        default:      ss_map = 128'd0;
    endcase
    // el espía de los registros de sonido de expansión y otros que no se exportan: ss_snd_i = su sitio en la copia
    // ($4200 + ss_snd_i, $30-$BF). VRC6 y VRC7 (fase 4a), en $4240 + su índice de 6 bits.
    reg        ss_snd_we;
    reg  [7:0] ss_snd_i;
    always @(*) begin
        ss_snd_we = 1'b0; ss_snd_i = 8'd0;
        case (mapper_id)
`ifdef N8_RBF_101
            8'd24, 8'd26: begin ss_snd_we = swe_024; ss_snd_i = {2'b01, si_024}; end
`endif
`ifdef N8_RBF_106
            8'd85:        begin ss_snd_we = swe_085; ss_snd_i = {2'b01, si_085}; end
`endif
`ifdef N8_RBF_102
            8'd19:        begin ss_snd_we = swe_019; ss_snd_i = si_019; end
            8'd116:       begin ss_snd_we = swe_116; ss_snd_i = si_116; end    // fase 6b
`endif
`ifdef N8_RBF_103
            8'd5:         begin ss_snd_we = swe_005; ss_snd_i = si_005; end
`endif
`ifdef N8_RBF_105
            8'd176:       begin ss_snd_we = swe_176; ss_snd_i = si_176; end    // fase 6b
`endif
`ifdef N8_RBF_115
            12'd176:      begin ss_snd_we = swe_176c; ss_snd_i = si_176c; end
`endif
`ifdef N8_RBF_119
            12'd256:      begin ss_snd_we = swe_090c; ss_snd_i = si_090c; end
`endif
`ifdef N8_RBF_254
            8'd254:       begin ss_snd_we = swe_254; ss_snd_i = si_254; end
`endif
            default: ;
        endcase
    end
    wire [7:0] ss_dout;
    wire       ss_drive, ss_espia00;
    ss_motor ss (
        .clk(clk), .m2(m2), .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(cpu_romsel_n), .cpu_rw(cpu_rw),
        .os_mode(os_mode), .mem_off(mem_off), .parada(ss_parada), .ss_cfg(ss_cfg), .map_exp(ss_map), .snd_we(ss_snd_we), .snd_i(ss_snd_i),
        .ss_os(ss_os), .dout(ss_dout), .drive(ss_drive), .vec_now(ss_vec),
        .ss_vista(ss_vista), .ss_al_os(ss_al_os), .ss_chr_b(ss_chr_b), .ss_presta(ss_presta), .repon(ss_repon), .gancho(ss_gancho), .espia00(ss_espia00) );
`else
    assign ss_os = 1'b0;
    assign ss_repon = 1'b0;
    assign ss_gancho = 1'b0;
    assign ss_vista = 1'b0, ss_al_os = 1'b0, ss_chr_b = 2'd0, ss_presta = 1'b0;
    wire [7:0] ss_dout = 8'd0;
    wire       ss_drive = 1'b0, ss_espia00 = 1'b0;
    assign ss_vec = 1'b0;
`endif
    // lo que conduce la FPGA: el motor de los save states manda; en el modo SS, nada del mapper del juego, salvo la ventana
    // de las EEPROM del Bandai ($5400-$55FF: en el modo SS su módulo solo conduce ahí)
`ifdef N8_RBF_103
    wire ss_eep = mapper_id == 12'd16 || mapper_id == 12'd157 || mapper_id == 12'd159;
`else
    wire ss_eep = 1'b0;
`endif
    wire [7:0] f_dout = ss_drive ? ss_dout : g_dout;
    wire [7:0] f_doe  = ss_drive ? 8'hFF   : (ss_os && !ss_eep) ? 8'h00 : g_doe;

    wire cpu_oe_now = cpu_rw && m2 && (f_doe != 8'd0);
    reg  cpu_oe_q1 = 1'b0, cpu_oe_q2 = 1'b0;
    always @(posedge clk) begin cpu_oe_q1 <= cpu_oe_now; cpu_oe_q2 <= cpu_oe_q1 && cpu_oe_now; end
    wire cpu_drive = cpu_oe_now && cpu_oe_q1 && cpu_oe_q2;

    assign prg_oe_n = !cpu_rw || cpu_drive;
    assign ram_oe_n = !cpu_rw || cpu_drive;
    // La ROM del juego solo se escribe desde el OS, salvo en el 254 (FDS): el disco vive en la SRAM PRG y el juego
    // lo escribe por la ventana de $4800 (el mapper pide prg_rom_en y prg_wr a la vez); y en el 109 (NSF del FDS).
    assign prg_we_n = !(os_map ? s_prg_wr : (prg_raw && s_prg_wr && s_prg_rom_en));
    assign ram_we_n = !s_prg_wr;

    assign chr_ce_n = !(!mem_off && s_chr_en);
    // Conducción del bus de datos de la PPU: MMC5 (ExRAM, RBF 103) y 253 (CHR-RAM interna, RBF 105).
`ifdef N8_RBF_255
    // 255.RBF: nadie conduce la PPU. Constantes (un always sin entradas no se evalúa nunca en la simulación).
    wire [7:0] g_ppudo = 8'd0, g_ppudoe = 8'd0;
`else
    reg [7:0] g_ppudo,g_ppudoe;
    always @(*) begin
        g_ppudo = 8'd0; g_ppudoe = 8'd0;
`ifdef N8_RBF_103
        if (!os_mode && mapper_id==5)   begin g_ppudo = ppudo_005; g_ppudoe = ppudoe_005; end
`endif
`ifdef N8_RBF_105
        if (!os_mode && mapper_id==253) begin g_ppudo = ppudo_559; g_ppudoe = ppudoe_559; end
`endif
    end
`endif
    wire ppu_drive=!mem_off && !ss_os && !ppu_rd_n && ppu_wr_n && (|g_ppudoe);
    assign chr_oe_n = ppu_rd_n || ppu_drive;
    assign chr_we_n = !s_chr_wr;

    assign ciram_ce_n = !s_ciram_en || ppu_drive;
    assign ciram_a10  = s_ciram_a10;
    assign ppu_ex     = s_ciram_en;
    assign ppu_dir    = ppu_rd_n;

    assign cpu_irq_n = s_irq ? 1'b0 : 1'bz;
    // ------------------------------------------------------------ sonido de expansión (pin 97)
    // En la Famicom el cartucho devuelve audio a la consola; el N8 lo saca de la FPGA como señal de
    // 1 bit por este pin (en el NES va al pin EXP, que no está conectado a nada sin modificar).
    // Cada chip de sonido da un nivel 0-1023 (escala común: el VRC6 llega a 488 y el 5B a 531, ~50 %);
    // audio_dac.v lo convierte. Con un mapper sin sonido el pin queda en Z, como hasta ahora.
    // Mapper 247 (número sin juegos ni uso oficial): NROM + tono de prueba (audio_tono.v), en 100.RBF. Hasta el
    // 2026-11-08 era el 250, que es oficial (Time Diver Avenger, MMC3 de Nitra) y ahora va al RBF 102.
    reg  [9:0] snd_level;
    reg        snd_on;
    reg  [2:0] snd_chip;     // fila de la tabla de ganancias: 0 tono, 1 FDS, 2 VRC6, 3 5B, 4 N163, 5 VRC7, 6 MMC5
`ifdef N8_RBF_100
    wire [9:0] tono_level;
    audio_tono tono (.clk(clk), .en(!os_mode && mapper_id == 8'd247), .level(tono_level));
`endif
    always @(*) begin
        snd_on = 1'b0; snd_level = 10'd0; snd_chip = 3'd0;
        if (!os_mode) case (mapper_id)
`ifdef N8_RBF_100
            8'd69:        begin snd_on = 1'b1; snd_level = snd_069; snd_chip = 3'd3;    end
            8'd247:       begin snd_on = 1'b1; snd_level = tono_level; snd_chip = 3'd0; end
`endif
`ifdef N8_RBF_101
            8'd24, 8'd26: begin snd_on = 1'b1; snd_level = snd_024; snd_chip = 3'd2;    end
`endif
`ifdef N8_RBF_102
            8'd19:        begin snd_on = 1'b1; snd_level = snd_019; snd_chip = 3'd4;    end
`endif
`ifdef N8_RBF_103
            8'd5:         begin snd_on = 1'b1; snd_level = snd_005; snd_chip = 3'd6;    end
`endif
`ifdef N8_RBF_106
            8'd85:        begin snd_on = 1'b1; snd_level = snd_085; snd_chip = 3'd5;    end
`endif
`ifdef N8_RBF_107
            8'd31:        begin snd_on = 1'b1; snd_level = snd_031; snd_chip = 3'd0;    end   // mezcla del NSF
`endif
`ifdef N8_RBF_108
            8'd31:        begin snd_on = 1'b1; snd_level = snd_031; snd_chip = 3'd5;    end   // NSF con VRC7
`endif
`ifdef N8_RBF_109
            8'd31:        begin snd_on = 1'b1; snd_level = snd_031; snd_chip = 3'd1;    end   // NSF con el FDS
`endif
`ifdef N8_RBF_124
            8'd31:        begin snd_on = 1'b1; snd_level = snd_031; snd_chip = 3'd0;    end   // mezcla del NSF
`endif
`ifdef N8_RBF_254
            8'd254:       begin snd_on = 1'b1; snd_level = snd_254; snd_chip = 3'd1;    end
`endif
            default: ;
        endcase
    end

    // Volumen (reg 137, docs/sonido-volumen.md): ganancia = base del chip x 2^((paso-4)/2), en 1/256. Tabla
    // generada por hdl/tools/gen_ganancia.py: bases de la mezcla de Mesen2, calibradas en la Famicom el 2026-11-24
    // (tools/calibracion). Constante por juego: el paso solo cambia en el modo OS.
    function [12:0] ganancia(input [2:0] chip, input [3:0] paso);
        case ({chip, paso})
            // tono  base  256
            {3'd0, 4'd0}: ganancia = 13'd64;
            {3'd0, 4'd1}: ganancia = 13'd91;
            {3'd0, 4'd2}: ganancia = 13'd128;
            {3'd0, 4'd3}: ganancia = 13'd181;
            {3'd0, 4'd4}: ganancia = 13'd256;
            {3'd0, 4'd5}: ganancia = 13'd362;
            {3'd0, 4'd6}: ganancia = 13'd512;
            {3'd0, 4'd7}: ganancia = 13'd724;
            {3'd0, 4'd8}: ganancia = 13'd1024;
            // fds   base   43
            {3'd1, 4'd0}: ganancia = 13'd11;
            {3'd1, 4'd1}: ganancia = 13'd15;
            {3'd1, 4'd2}: ganancia = 13'd22;
            {3'd1, 4'd3}: ganancia = 13'd30;
            {3'd1, 4'd4}: ganancia = 13'd43;
            {3'd1, 4'd5}: ganancia = 13'd61;
            {3'd1, 4'd6}: ganancia = 13'd86;
            {3'd1, 4'd7}: ganancia = 13'd122;
            {3'd1, 4'd8}: ganancia = 13'd172;
            // vrc6  base  339
            {3'd2, 4'd0}: ganancia = 13'd85;
            {3'd2, 4'd1}: ganancia = 13'd121;
            {3'd2, 4'd2}: ganancia = 13'd170;
            {3'd2, 4'd3}: ganancia = 13'd240;
            {3'd2, 4'd4}: ganancia = 13'd339;
            {3'd2, 4'd5}: ganancia = 13'd479;
            {3'd2, 4'd6}: ganancia = 13'd678;
            {3'd2, 4'd7}: ganancia = 13'd959;
            {3'd2, 4'd8}: ganancia = 13'd1356;
            // 5b    base  537
            {3'd3, 4'd0}: ganancia = 13'd134;
            {3'd3, 4'd1}: ganancia = 13'd191;
            {3'd3, 4'd2}: ganancia = 13'd269;
            {3'd3, 4'd3}: ganancia = 13'd380;
            {3'd3, 4'd4}: ganancia = 13'd537;
            {3'd3, 4'd5}: ganancia = 13'd759;
            {3'd3, 4'd6}: ganancia = 13'd1074;
            {3'd3, 4'd7}: ganancia = 13'd1519;
            {3'd3, 4'd8}: ganancia = 13'd2148;
            // n163  base  341
            {3'd4, 4'd0}: ganancia = 13'd85;
            {3'd4, 4'd1}: ganancia = 13'd121;
            {3'd4, 4'd2}: ganancia = 13'd171;
            {3'd4, 4'd3}: ganancia = 13'd241;
            {3'd4, 4'd4}: ganancia = 13'd341;
            {3'd4, 4'd5}: ganancia = 13'd482;
            {3'd4, 4'd6}: ganancia = 13'd682;
            {3'd4, 4'd7}: ganancia = 13'd964;
            {3'd4, 4'd8}: ganancia = 13'd1364;
            // vrc7  base  547
            {3'd5, 4'd0}: ganancia = 13'd137;
            {3'd5, 4'd1}: ganancia = 13'd194;
            {3'd5, 4'd2}: ganancia = 13'd274;
            {3'd5, 4'd3}: ganancia = 13'd387;
            {3'd5, 4'd4}: ganancia = 13'd547;
            {3'd5, 4'd5}: ganancia = 13'd773;
            {3'd5, 4'd6}: ganancia = 13'd1094;
            {3'd5, 4'd7}: ganancia = 13'd1547;
            {3'd5, 4'd8}: ganancia = 13'd2188;
            // mmc5  base  760
            {3'd6, 4'd0}: ganancia = 13'd190;
            {3'd6, 4'd1}: ganancia = 13'd270;
            {3'd6, 4'd2}: ganancia = 13'd380;
            {3'd6, 4'd3}: ganancia = 13'd537;
            {3'd6, 4'd4}: ganancia = 13'd760;
            {3'd6, 4'd5}: ganancia = 13'd1075;
            {3'd6, 4'd6}: ganancia = 13'd1520;
            {3'd6, 4'd7}: ganancia = 13'd2149;
            {3'd6, 4'd8}: ganancia = 13'd3040;
            default: ganancia = 13'd256;
        endcase
    endfunction
    wire [12:0] snd_gain = ganancia(snd_chip, vol_paso);
    // N163 (reposo 240) y VRC7 (reposo 512) son bipolares: la ganancia se aplica alrededor del reposo.
    wire [9:0]  snd_cin  = (snd_chip == 3'd4) ? 10'd240 : (snd_chip == 3'd5) ? 10'd512 : 10'd0;
    wire [9:0]  snd_cout = (snd_chip == 3'd4 || snd_chip == 3'd5) ? 10'd512 : 10'd0;
    // Save states (23-12-2026): mientras dura el modo SS (guardar, cargar, el menú o un mensaje dentro del juego) el nivel se
    // queda en el último valor del juego: el OS calla la APU de la consola, pero el chip del cartucho seguía sonando con la
    // última nota (un pitido en Akumajou Densetsu, VRC6). Un nivel fijo no suena; al salir el chip sigue como estaba o con lo
    // que se cargó.
    reg  [9:0] snd_level_q = 10'd0;
    always @(posedge clk) if (!ss_os) snd_level_q <= snd_level;
    wire [9:0] snd_level_d = ss_os ? snd_level_q : snd_level;
    wire snd_pwm;
    audio_dac dac (.clk(clk), .level(snd_level_d), .gain(snd_gain), .c_in(snd_cin), .c_out(snd_cout), .pwm(snd_pwm));
    assign cpu_exp   = snd_on ? snd_pwm : 1'bz;
    genvar gi;
    generate
        for (gi = 0; gi < 8; gi = gi + 1) begin : dbus
            assign cpu_d[gi] = (cpu_drive && f_doe[gi]) ? f_dout[gi] : 1'bz;
        end
    endgenerate
    generate for(gi=0;gi<8;gi=gi+1) begin : ppudbus
        assign ppu_d[gi]=(ppu_drive && g_ppudoe[gi]) ? g_ppudo[gi] : 1'bz;
    end endgenerate

`ifdef N8_RBF_120
    wire os_bus_juego = !os_mode && mapper_id == 8'd239 && os_bus_239;   // prueba: modo 11 en mitad del juego
    // prueba: modo 00 («espía de bus»), fijo o solo en la fase alta de M2 de las lecturas de $4016. Lo segundo es lo que
    // hace el 252.RBF del clon (decompilado el 21-12-2026, docs/save-states-diseno.md): combinacional con la pata de M2,
    // sin pasar por clk, para que el CPLD cambie al subir M2 y siga en 00 en la bajada, cuando se toma el bit del mando.
    wire os_bus_00    = !os_mode && mapper_id == 8'd239 &&
                        (os_bus00_239 || (os_bus00l_239 && cpu_romsel_n && cpu_a == 15'h4016 && cpu_rw && m2) ||
                         (os_bus00w_239 && cpu_romsel_n && cpu_a[14:5] == 10'b1000000000 && cpu_a[4:0] <= 5'h17 && !cpu_rw && m2));
`else
    wire os_bus_juego = 1'b0;
    wire os_bus_00    = 1'b0;
`endif
    // Save states (motor v5): modo 00 en la fase alta de M2 de las lecturas de $4016 del juego, sin pasar por clk (como el
    // 252.RBF del clon): con el bit 3 del reg 9 del CPLD, la FPGA ve el dato del mando también en la NES.
    wire ss_00 = ss_espia00 && cpu_romsel_n && cpu_a == 15'h4016 && cpu_rw && m2;
    assign {cpld_mode1, cpld_mode0} = (os_mode || os_bus_juego || ss_os) ? 2'b11 : (os_bus_00 || ss_00) ? 2'b00 : 2'b01;

endmodule
