`timescale 1ns/1ps
// mapper_fs304_cache.v — Mapper 162 (Waixing FS304, como el «Zelda III» en chino) con la caché de bancos (116.RBF).
// Implementación propia (clean room) según la descripción pública (NESdev Wiki, «INES Mapper 162») y contrastada con
// Mesen2 (Fs304) y con el Zelda en un emulador (cuadros y posiciones como en la ejecución sin caché).
//
// Registros: escrituras en $5000-$5FFF, índice A9-A8 (los ocho bits se guardan):
//   $5000: bit 7 = CHR automática (CHR A12 = el PPU A9 de la última lectura de la tabla de nombres, la mitad de
//          arriba o de abajo de la pantalla); bits 3-2 = PRG A18-A17; bit 1 = A16 y bit 0 = A15 según el modo
//   $5100: bit 1 = A15 (modo con $5300.0 = 0)        $5200: bits 1-0 = PRG A20-A19
//   $5300: modo: A16 = $5300.2 ? $5000.1 : 1;  A15 = $5300.0 ? ($5300.2 ? $5000.0 : 1) : $5100.1
// Banco de 32 KiB = {$5200[1:0], $5000[3:2], A16, A15} (6 bits, 2 MiB). Al encender, todo a cero (banco 2).
// PRG-RAM de 8 KiB en $6000-$7FFF (con pila: la PRG-RAM del N8); CHR: 8 KiB de RAM.
//
// La caché (docs/cache-bancos.md), como mapper_bmc63.v: la ROM va por páginas de 16 KiB en los 32 huecos de la SRAM
// PRG; la tabla (256 x 8) la escribe el OS; las cuatro ventanas de 8 KiB se buscan sin parar; una ventana sin su página
// da c_miss. En el modo OS (congelar) los registros no cambian; solo RESET (rst) los vuelve a cero.
module mapper_fs304_cache (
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
    // save states («ROM grandes», docs/save-states-diseno.md): con `repon`, $5000-$500F reponen los bytes de sst tal cual
    input  wire        repon,
    output wire [127:0] sst,
    // caché de bancos
    input  wire        congelar,
    input  wire [7:0]  c_wa, c_wd,
    input  wire        c_wtog,
    input  wire        c_clrtog,
    output wire        c_miss,
    output wire        c_miss_a,
    output wire [7:0]  c_req,
    output wire [7:0]  c_ref
);
    reg [7:0] r0 = 8'd0, r1 = 8'd0, r2 = 8'd0, r3 = 8'd0;
    wire rp = repon && romsel_n && !cpu_rw && (cpu_a[14:12] == 3'b101);      // save states: reponer
    wire in5 = romsel_n && cpu_a[14:12] == 3'b101;                    // $5000-$5FFF
    always @(negedge m2) begin
        if (rst) begin r0 <= 8'd0; r1 <= 8'd0; r2 <= 8'd0; r3 <= 8'd0; end
        else if (rp) case (cpu_a[3:0])
            4'd0: r0 <= cpu_d; 4'd1: r1 <= cpu_d; 4'd2: r2 <= cpu_d; 4'd3: r3 <= cpu_d;
            default: ;
        endcase
        else if (in5 && !cpu_rw && !congelar) case (cpu_a[9:8])
            2'd0: r0 <= cpu_d;
            2'd1: r1 <= cpu_d;
            2'd2: r2 <= cpu_d;
            default: r3 <= cpu_d;
        endcase
    end

    assign     sst = {96'd0, r3, r2, r1, r0};

    wire       a16 = r3[2] ? r0[1] : 1'b1;
    wire       a15 = r3[0] ? (r3[2] ? r0[0] : 1'b1) : r1[1];
    wire [5:0] b32 = {r2[1:0], r0[3:2], a16, a15};

    // ------------------------------------------------------------ caché (como mapper_bmc63.v)
    reg [7:0] tabla [0:255];
    integer k;
    initial for (k = 0; k < 256; k = k + 1) tabla[k] = 8'd0;
    reg [5:0] fis [0:3];               // banco físico de 8 KiB de cada ventana: {hueco, bit 0}
    reg [7:0] pag [0:3];
    reg [3:0] falta = 4'd0;
    reg [31:0] refs = 32'd0;
    initial for (k = 0; k < 4; k = k + 1) begin fis[k] = 6'd0; pag[k] = 8'd0; end
    reg [2:0] wt_s = 0, wl_s = 0;
    reg [1:0] idx = 0, idx_d = 0;
    reg [7:0] t_q = 0, pa_d = 0;
    reg       lo_d = 0;
    wire [8:0] bn = {1'b0, b32, idx};  // banco de 8 KiB de la ventana idx
    always @(posedge clk) begin
        wt_s <= {wt_s[1:0], c_wtog};
        wl_s <= {wl_s[1:0], c_clrtog};
        if (wt_s[2] != wt_s[1]) tabla[c_wa] <= c_wd;
        t_q   <= tabla[bn[8:1]];
        pa_d  <= bn[8:1];
        lo_d  <= bn[0];
        idx_d <= idx;
        idx   <= idx + 2'd1;
        falta[idx_d] <= !t_q[7];
        pag[idx_d]   <= pa_d;
        if (t_q[7]) fis[idx_d] <= {t_q[4:0], lo_d};
        if (wl_s[2] != wl_s[1]) refs <= 32'd0;
        else if (t_q[7]) refs[t_q[4:0]] <= 1'b1;
    end
    assign c_miss   = |falta;
    assign c_miss_a = falta[cpu_a[14:13]];
    assign c_req    = falta[0] ? pag[0] : falta[1] ? pag[1] : falta[2] ? pag[2] : pag[3];
    assign c_ref    = refs[{cpu_a[1:0], 3'b000} +: 8];

    // ------------------------------------------------------------ PRG
    wire win6 = romsel_n && (cpu_a[14:13] == 2'b11);                  // $6000-$7FFF
    assign prg_rom_en = !romsel_n;
    assign prg_ram_en = win6 && m2;
    assign prg_wr     = !cpu_rw && prg_ram_en;
    assign prg_a = romsel_n ? {6'd0, cpu_a[12:10]} : {fis[cpu_a[14:13]], cpu_a[12:10]};

    // ------------------------------------------------------------ CHR: 8 KiB de RAM
    // CHR automática: el A9 de la última lectura de la tabla de nombres ($2000-$2FFF sin los atributos, A9-A6 = 1111):
    // en la pantalla, la fila (la mitad de arriba o la de abajo). Las escrituras de la CPU ($2007) no lo cambian.
    // Se toma al bajar /RD (dos ciclos de clk después, con la dirección ya estable desde antes de la bajada).
    reg [2:0] rd_s = 3'b111;
    reg       lat = 1'b0;
    always @(posedge clk) begin
        rd_s <= {rd_s[1:0], ppu_rd_n};
        if (rd_s[2] && !rd_s[1] && ppu_a[13] && ppu_a[9:6] != 4'hF) lat <= ppu_a[9];
    end
    wire c12 = r0[7] ? lat : ppu_a[12];
    assign chr_a     = {6'd0, c12, ppu_a[11:10]};
    assign chr_en    = !ppu_a[13];
    assign chr_wr    = cfg[7] && !ppu_wr_n && !ppu_a[13];
    assign ciram_en  = ppu_a[13];
    assign ciram_a10 = cfg[0] ? ppu_a[10] : ppu_a[11];
    assign irq = 1'b0;
endmodule
