`timescale 1ns/1ps
// mapper_bmc63.v — Mapper 63 (NTDEC «Powerful 250-in-1» y parecidos) con la caché de bancos (113.RBF).
// Implementación propia (clean room) según la descripción pública (NESdev Wiki) y contrastada con Mesen2 (Bmc63).
//
// Una escritura en $8000-$FFFF guarda su dirección (el latch, A14-A0); el dato no cuenta. Con la dirección a:
//   pg = a[9:3] << 2 (banco de 8 KiB, 9 bits), m = a[1] (1 = 32 KiB seguidos; 0 = 16 KiB repetido, a[2] = cuál)
//   $8000 = pg | (m ? 0 : a[2] << 1)        $A000 = pg | (m ? 1 : a[2] << 1 | 1)
//   $C000 = pg | (m ? 2 : a[2] << 1)        $E000 = a[11] ? a[6:2] << 2 | (a[2:1] ? 3 : 1) : pg | (m ? 3 : a[2] << 1 | 1)
//   a[9:8] = 3: $8000-$BFFF sin ROM (bus abierto). a[0] = 1: espejado horizontal. CHR: 8 KiB de RAM.
//
// La caché (docs/cache-bancos.md): la ROM (hasta 4 MiB) va por páginas de 16 KiB (banco de 8 KiB >> 1, 8 bits) y la
// SRAM PRG de 512 KiB tiene 32 huecos. La tabla (M4K, 256 x 8) dice el hueco de cada página (bit 7 = cargada); el OS
// la escribe en el modo OS (c_wa/c_wd/c_wtog). Las cuatro ventanas se buscan en la tabla sin parar (una por ciclo de
// clk); una ventana en uso con su página fuera da c_miss y c_req (la página) y n8_os_iface.v para al juego en la
// siguiente lectura de la ROM. Bits de uso: un bit por hueco (c_ref, bytes 0-3), que se borran con c_clrtog. En el modo
// OS (congelar) el latch no cambia; solo RESET (rst) lo vuelve a cero.

module mapper_bmc63 (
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
    input  wire        congelar,       // modo OS: el latch no cambia
    input  wire [7:0]  c_wa, c_wd,     // escritura de la tabla (modo OS)
    input  wire        c_wtog,         // cambia en cada escritura de la tabla
    input  wire        c_clrtog,       // cambia para borrar los bits de uso
    output wire        c_miss,         // una ventana en uso con su página fuera de la SRAM
    output wire        c_miss_a,       // la ventana de cpu_a (A14-A13) tiene su página fuera
    output wire [7:0]  c_req,          // esa página (de 16 KiB)
    output wire [7:0]  c_ref           // bits de uso: byte cpu_a[1:0] (huecos 0-31)
);
    wire rp = repon && romsel_n && !cpu_rw && (cpu_a[14:12] == 3'b101);      // save states: reponer
    reg [14:0] la;
    assign sst = {113'd0, la};
    initial la = 15'd0;
    always @(negedge m2) begin
        if (rst) la <= 15'd0;
        else if (rp) begin if (cpu_a[3:0] == 4'd0) la[7:0] <= cpu_d; else if (cpu_a[3:0] == 4'd1) la[14:8] <= cpu_d[6:0]; end
        else if (!romsel_n && !cpu_rw && !congelar) la <= cpu_a;
    end

    wire       ob = (la[9:8] == 2'b11);                 // $8000-$BFFF sin ROM
    wire [8:0] pg = {la[9:3], 2'b00};
    wire       m  = la[1];
    wire [8:0] b0 = pg | (m ? 9'd0 : {7'd0, la[2], 1'b0});
    wire [8:0] b1 = pg | (m ? 9'd1 : {7'd0, la[2], 1'b1});
    wire [8:0] b2 = pg | (m ? 9'd2 : {7'd0, la[2], 1'b0});
    wire [8:0] b3 = la[11] ? {2'd0, la[6:2], (la[2] | la[1]), 1'b1} : (pg | (m ? 9'd3 : {7'd0, la[2], 1'b1}));

    // ------------------------------------------------------------ caché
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
    reg [8:0] bn;
    always @(*) case (idx)
        2'd0: bn = b0;
        2'd1: bn = b1;
        2'd2: bn = b2;
        default: bn = b3;
    endcase
    wire [3:0] usado = {2'b11, !ob, !ob};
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
        else if (t_q[7] && usado[idx_d]) refs[t_q[4:0]] <= 1'b1;
    end
    wire [3:0] faltan = falta & usado;
    assign c_miss = |faltan;
    assign c_miss_a = faltan[cpu_a[14:13]];
    assign c_req = faltan[0] ? pag[0] : faltan[1] ? pag[1] : faltan[2] ? pag[2] : pag[3];
    assign c_ref = refs[{cpu_a[1:0], 3'b000} +: 8];

    // ------------------------------------------------------------ PRG
    wire win_6000 = romsel_n && (cpu_a[14:13] == 2'b11);
    assign prg_rom_en = !romsel_n && !(ob && !cpu_a[14]);
    assign prg_ram_en = win_6000 && m2;
    assign prg_wr     = !cpu_rw && prg_ram_en;
    assign prg_a = romsel_n ? {6'd0, cpu_a[12:10]} : {fis[cpu_a[14:13]], cpu_a[12:10]};
    // ------------------------------------------------------------ CHR: 8 KiB de RAM
    assign chr_a     = {6'd0, ppu_a[12:10]};
    assign chr_en    = !ppu_a[13];
    assign chr_wr    = cfg[7] && !ppu_wr_n && !ppu_a[13];
    assign ciram_en  = ppu_a[13];
    assign ciram_a10 = la[0] ? ppu_a[11] : ppu_a[10];
    assign irq = 1'b0;
endmodule
