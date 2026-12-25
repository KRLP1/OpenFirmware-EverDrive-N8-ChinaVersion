`timescale 1ns/1ps
// mapper_nsf_multi.v — El reproductor NSF del 124.RBF: mapper_nsf.v con los seis chips de expansión a la vez (VRC6,
// VRC7, FDS, MMC5, N163 y 5B) y la memoria del 107. El VRC7 y el FDS van en su versión de RAM (vrc7_fm_m.v y
// snd_fds_m.v), que suena igual y ocupa mucho menos. El OS lo carga para los NSF que declaran el VRC7 o el FDS junto a
// otro chip (docs/reproductor-nsf.md). GPL-3.0-or-later.
module mapper_nsf_multi (
    input  wire [14:0] cpu_a,
    input  wire [7:0]  cpu_d,
    input  wire        romsel_n,
    input  wire        cpu_rw,
    input  wire        m2,
    input  wire [13:0] ppu_a,
    input  wire        ppu_rd_n,
    input  wire        ppu_wr_n,
    input  wire [7:0]  cfg,
    input  wire        rst,
    input  wire        clk,
    input  wire [7:0]  map_id,
    input  wire [5:0]  chr_size,

    output wire [18:10] prg_a,
    output wire        prg_rom_en,
    output wire        prg_ram_en,
    output wire        prg_wr,
    output wire [18:10] chr_a,
    output wire        chr_en,
    output wire        chr_wr,
    output wire        ciram_en,
    output wire        ciram_a10,
    output wire        irq,
    output wire [7:0]  cpu_dout,
    output wire [7:0]  cpu_doe,
    output wire [9:0]  snd
);
    mapper_nsf #(.MULTI(1)) nsf (
        .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw), .m2(m2), .ppu_a(ppu_a),
        .ppu_rd_n(ppu_rd_n), .ppu_wr_n(ppu_wr_n), .cfg(cfg), .rst(rst), .clk(clk), .map_id(map_id),
        .chr_size(chr_size), .prg_a(prg_a), .prg_rom_en(prg_rom_en), .prg_ram_en(prg_ram_en), .prg_wr(prg_wr),
        .chr_a(chr_a), .chr_en(chr_en), .chr_wr(chr_wr), .ciram_en(ciram_en), .ciram_a10(ciram_a10), .irq(irq),
        .cpu_dout(cpu_dout), .cpu_doe(cpu_doe), .snd(snd));
endmodule
