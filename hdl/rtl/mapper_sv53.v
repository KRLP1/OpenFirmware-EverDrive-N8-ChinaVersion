`timescale 1ns/1ps
// mapper_sv53.v — mapper 53 (placas Supervision, multijuegos «Super 8-in-1»; 113.RBF): 32 KiB de menú y 8 o 16 juegos de
// 128 KiB. GPL-3.0-or-later. Hecho desde NESdev («INES Mapper 053»). El OS lo lanza en la FPGA con el número 256.
//   $6000-$7FFF escritura (solo en el modo del menú): bits 3-0 = juego, bit 4 = modo de juego, bit 5 = espejado (1 =
//   horizontal); lectura: los últimos 8 KiB del juego. $8000-$FFFF: bits 2-0 = banco de 16 KiB de $8000; $C000, el último.
// La SRAM PRG: 0x00000-0x1FFFF = el juego elegido y 0x20000-0x27FFF = el menú (los pone el OS al lanzar y en cada parada).
// La tabla de la caché es aquí un solo dato, el de la entrada 0: {cargado, 000, juego}. Si no es el elegido, falta.
module mapper_sv53 (
    input  wire [14:0] cpu_a,
    input  wire [7:0]  cpu_d,
    input  wire        romsel_n,
    input  wire        cpu_rw,
    input  wire        m2,
    input  wire [13:0] ppu_a,
    input  wire        ppu_wr_n,
    input  wire        rst,
    input  wire        clk,
    output wire [18:10] prg_a,
    output wire        prg_rom_en,
    output wire [18:10] chr_a,
    output wire        chr_en,
    output wire        chr_wr,
    output wire        ciram_en,
    output wire        ciram_a10,
    // save states («ROM grandes», docs/save-states-diseno.md): con `repon`, $5000-$500F reponen los bytes de sst tal cual
    input  wire        repon,
    output wire [127:0] sst,
    input  wire        congelar,
    input  wire [7:0]  c_wa, c_wd,
    input  wire        c_wtog,
    output wire        c_miss,
    output wire [7:0]  c_req,
    output wire [7:0]  c_ref           // $5FE8-$5FEA (en vivo): falta, juego, 0
);
    wire rp = repon && romsel_n && !cpu_rw && (cpu_a[14:12] == 3'b101);      // save states: reponer
    reg [5:0] r0 = 6'd0;
    reg [2:0] r1 = 3'd0;
    assign sst = {117'd0, r1, 2'd0, r0};
    always @(negedge m2)
        if (rst) begin r0 <= 6'd0; r1 <= 3'd0; end
        else if (rp) begin if (cpu_a[3:0] == 4'd0) r0 <= cpu_d[5:0]; else if (cpu_a[3:0] == 4'd1) r1 <= cpu_d[2:0]; end
        else if (!cpu_rw && !congelar) begin
            if (!romsel_n) r1 <= cpu_d[2:0];
            else if (cpu_a[14:13] == 2'b11 && !r0[4]) r0 <= cpu_d[5:0];
        end
    reg [2:0] wt_s = 0;
    reg [4:0] blq = 5'd0;              // {cargado, juego}
    always @(posedge clk) begin
        wt_s <= {wt_s[1:0], c_wtog};
        if (wt_s[2] != wt_s[1] && c_wa == 8'd0) blq <= {c_wd[7], c_wd[3:0]};
    end
    assign c_miss = r0[4] && !(blq[4] && blq[3:0] == r0[3:0]);
    assign c_req  = {4'd0, r0[3:0]};
    assign c_ref  = (cpu_a[3:0] == 4'd8) ? {c_miss, 7'd0} : (cpu_a[3:0] == 4'd9) ? c_req : 8'd0;

    wire win6 = romsel_n && (cpu_a[14:13] == 2'b11);
    assign prg_rom_en = !romsel_n || (win6 && cpu_rw && m2);
    assign prg_a = romsel_n ? {2'b00, 4'hF, cpu_a[12:10]} :
                   r0[4]    ? {2'b00, cpu_a[14] ? 3'd7 : r1, cpu_a[13:10]} : {4'b0100, cpu_a[14:10]};
    assign chr_a     = {6'd0, ppu_a[12:10]};
    assign chr_en    = !ppu_a[13];
    assign chr_wr    = !ppu_wr_n && !ppu_a[13];
    assign ciram_en  = ppu_a[13];
    assign ciram_a10 = r0[5] ? ppu_a[11] : ppu_a[10];
endmodule
