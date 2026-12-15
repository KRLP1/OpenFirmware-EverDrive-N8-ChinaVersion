`timescale 1ns/1ps
// mapper_jaleco87.v — Mapper 87 (Jaleco JF-05..10 / Konami). Implementación propia (clean room).
// Escritura en $6000-$7FFF: ......LH -> CHR de 8 KB = {L, H} con los bits cruzados
//   (banco = (D0 << 1) | D1). PRG fijo de 16/32 KB.
//
// Lógica según la descripción pública (NESdev Wiki); casos límite contrastados leyendo la
// referencia MIT de Krikzz (N8 PRO) solo para entenderlos. Todas las salidas son activo-alto.

module mapper_jaleco87 (
    output wire [7:0] sst,        // save states (ss_motor.v): los registros tal como el OS los vuelve a escribir (os/src/ss_tablas.s)
    input  wire [14:0] cpu_a,
    input  wire [7:0]  cpu_d,
    input  wire        romsel_n,
    input  wire        cpu_rw,
    input  wire        m2,
    input  wire [13:0] ppu_a,
    input  wire        ppu_rd_n,   // PPU /RD (solo lo usa el MMC2/MMC4)
    input  wire        ppu_wr_n,
    input  wire [7:0]  cfg,
    input  wire        rst,
    input  wire        clk,        // reloj del sistema (sin uso en este mapper)
    input  wire [7:0]  map_id,     // número de mapper (variantes de una misma familia)

    output wire [18:10] prg_a,
    output wire        prg_rom_en,
    output wire        prg_ram_en,
    output wire        prg_wr,
    output wire [18:10] chr_a,
    output wire        chr_en,
    output wire        chr_wr,
    output wire        ciram_en,
    output wire        ciram_a10,
    output wire        irq
);

    reg [1:0] chr;
    initial chr = 0;
    wire w6000  = romsel_n && (cpu_a[14:13] == 2'b11) && !cpu_rw;
    always @(negedge m2) begin
        if (rst)        chr <= 0;
        else if (w6000) chr <= {cpu_d[0], cpu_d[1]};
    end

    // La placa real no tiene PRG-RAM (y $6000-$7FFF son registros): no se habilita.
    assign prg_rom_en = !romsel_n;
    assign prg_ram_en = 1'b0;
    assign prg_wr     = 1'b0;
    assign prg_a = romsel_n ? 9'd0 : {4'd0, cpu_a[14:10]};
    assign chr_a = cfg[7] ? {6'd0, ppu_a[12:10]} : {4'd0, chr, ppu_a[12:10]};
    assign chr_en    = !ppu_a[13];
    assign chr_wr    = cfg[7] && !ppu_wr_n && !ppu_a[13];
    assign ciram_en  = ppu_a[13];
    assign irq       = 1'b0;
    assign ciram_a10 = cfg[0] ? ppu_a[10] : ppu_a[11];   // mirroring de la cabecera

    assign sst = {6'd0, chr[0], chr[1]};

endmodule
