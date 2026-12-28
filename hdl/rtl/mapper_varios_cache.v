`timescale 1ns/1ps
// mapper_varios_cache.v — multijuegos de hasta 2 MiB de PRG y 2 MiB de CHR con dos cachés (121.RBF). GPL-3.0-or-later.
// Hecho desde NESdev (INES Mapper 045, 046, 104, 126, 215 y NES 2.0 Mapper 289). El OS los lanza con el número 256 y dice la
// placa en el submapper (reg 141, bits 7-4):
//   2 = 45 (GA23C): $6000 cuatro veces: CHR baja, PRG, CHR alta y máscara, máscara de PRG y cierre (bit 6: PRG-RAM)
//   3 = 126 (PowerJoy): $6000-$6003     4 = 215 (UNL-8237), 5 = 215 A (UNL-8237A): $5000, $5001 y el orden de $5007
//   6 = 46 (Rumble Station)     7 = 104 (Pegasus 5-in-1, CHR-RAM)     8 = 289 (BMC-60311C, CHR-RAM)
// Las cachés van como en mapper_jy_cache.v: el hueco de cada página de 8 KiB son sus 6 bits bajos y la tabla guarda los bits
// 7-6. c_info = {1 = CHR, 0000, n}: el OS carga 2^n páginas alineadas, el tamaño del juego según los registros de fuera.
module mapper_varios_cache (
    input  wire [14:0] cpu_a,
    input  wire [7:0]  cpu_d,
    input  wire        romsel_n,
    input  wire        cpu_rw,
    input  wire        m2,
    input  wire [13:0] ppu_a,
    input  wire        ppu_wr_n,
    input  wire [7:0]  cfg,
    input  wire [3:0]  placa,          // el submapper (en el modo OS es 0: aquí se guarda el del juego)
    input  wire        rst,
    input  wire        clk,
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
    input  wire        congelar,
    input  wire        c_lado,
    input  wire [7:0]  c_wa, c_wd,
    input  wire        c_wtog,
    output wire        c_miss,
    output wire        c_miss_a,
    output wire [7:0]  c_req,
    output wire [7:0]  c_info,
    output wire [7:0]  c_ref
);
    reg [3:0] pl = 4'd0;
    always @(posedge clk) if (!congelar) pl <= placa;
    wire B45 = (pl == 4'd2), B126 = (pl == 4'd3), B215 = (pl == 4'd4) || (pl == 4'd5), B215A = (pl == 4'd5);
    wire B46 = (pl == 4'd6), B104 = (pl == 4'd7), B289 = (pl == 4'd8);
    wire chrram = B104 || B289;

    // ---------------------------------------------------------------- registros (bajada de M2)
    reg [7:0] e0, e1, e2, e3;
    reg [1:0] k;                       // 45: el siguiente
    reg [2:0] sel;
    reg       ip, ic, espejo;
    reg [7:0] r0, r1, r2, r3, r4, r5, r6, r7;
    reg [7:0] irq_latch;
    reg       irq_en, reload_tgl, ack_tgl;
    initial begin
        e0 = 0; e1 = 0; e2 = 0; e3 = 0; k = 0; sel = 0; ip = 0; ic = 0; espejo = 0;
        r0 = 0; r1 = 2; r2 = 4; r3 = 5; r4 = 6; r5 = 7; r6 = 0; r7 = 1; irq_latch = 0; irq_en = 0; reload_tgl = 0; ack_tgl = 0;
    end
    wire rp = repon && romsel_n && !cpu_rw && (cpu_a[14:12] == 3'b101);      // save states: reponer
    assign sst = {8'd0, irq_latch, 6'd0, k, irq_en, espejo, ic, ip, 1'b0, sel, r7, r6, r5, r4, r3, r2, r1, r0, e3, e2, e1, e0};
    wire wr  = !cpu_rw && !congelar;
    wire w6  = wr && romsel_n && (cpu_a[14:13] == 2'b11);
    wire w5  = wr && romsel_n && (cpu_a[14:12] == 3'b101);
    wire w8  = wr && !romsel_n;
    // 215: $5007 cambia el orden de los registros del MMC3 y el de $8000 (las filas 5-7 y la 0, tal cual; la 2, las direcciones)
    reg [2:0] pa;                      // {A14, A13, A0} -> puerto
    always @(*) begin
        pa = {cpu_a[14:13], cpu_a[0]};
        if (B215) case (e2[2:0])
            3'd1: case (pa) 3'd0: pa = 3'd3; 3'd1: pa = 3'd2; 3'd2: pa = 3'd0; 3'd3: pa = 3'd4; 3'd4: pa = 3'd1; default: ; endcase
            3'd3: case (pa) 3'd0: pa = 3'd5; 3'd1: pa = 3'd0; 3'd2: pa = 3'd1; 3'd3: pa = 3'd2; 3'd4: pa = 3'd3; 3'd5: pa = 3'd7; 3'd6: pa = 3'd6; default: pa = 3'd4; endcase
            3'd4: case (pa) 3'd0: pa = 3'd3; 3'd1: pa = 3'd1; 3'd2: pa = 3'd0; 3'd3: pa = 3'd5; 3'd4: pa = 3'd2; 3'd5: pa = 3'd4; default: ; endcase
            default: ;
        endcase
    end
    reg [2:0] ds;                      // el registro que elige $8000
    always @(*) begin
        ds = cpu_d[2:0];
        if (B215) case (e2[2:0])
            3'd1: case (cpu_d[2:0]) 3'd1: ds = 3'd2; 3'd2: ds = 3'd6; 3'd3: ds = 3'd1; 3'd4: ds = 3'd7; 3'd5: ds = 3'd3; 3'd6: ds = 3'd4; 3'd7: ds = 3'd5; default: ; endcase
            3'd2: case (cpu_d[2:0]) 3'd1: ds = 3'd5; 3'd2: ds = 3'd4; 3'd3: ds = 3'd1; 3'd4: ds = 3'd7; 3'd5: ds = 3'd2; 3'd6: ds = 3'd6; 3'd7: ds = 3'd3; default: ; endcase
            3'd3: case (cpu_d[2:0]) 3'd1: ds = 3'd6; 3'd2: ds = 3'd3; 3'd3: ds = 3'd7; 3'd4: ds = 3'd5; 3'd5: ds = 3'd2; 3'd6: ds = 3'd4; 3'd7: ds = 3'd1; default: ; endcase
            3'd4: case (cpu_d[2:0]) 3'd1: ds = 3'd2; 3'd2: ds = 3'd5; 3'd3: ds = 3'd3; 3'd4: ds = 3'd6; 3'd5: ds = 3'd1; 3'd6: ds = 3'd7; 3'd7: ds = 3'd4; default: ; endcase
            default: ;
        endcase
    end
    always @(negedge m2) begin
        if (rst) begin
            e0 <= 0; e1 <= 0; e2 <= 0; e3 <= 0; k <= 0; sel <= 0; ip <= 0; ic <= 0; espejo <= 0;
            r0 <= 0; r1 <= 2; r2 <= 4; r3 <= 5; r4 <= 6; r5 <= 7; r6 <= 0; r7 <= 1; irq_latch <= 0; irq_en <= 0;
        end else if (rp) begin
            case (cpu_a[3:0])
                4'd0: e0 <= cpu_d; 4'd1: e1 <= cpu_d; 4'd2: e2 <= cpu_d; 4'd3: e3 <= cpu_d;
                4'd4: r0 <= cpu_d; 4'd5: r1 <= cpu_d; 4'd6: r2 <= cpu_d; 4'd7: r3 <= cpu_d;
                4'd8: r4 <= cpu_d; 4'd9: r5 <= cpu_d; 4'd10: r6 <= cpu_d; 4'd11: r7 <= cpu_d;
                4'd12: {irq_en, espejo, ic, ip, sel} <= {cpu_d[7:4], cpu_d[2:0]};
                4'd13: k <= cpu_d[1:0];
                4'd14: begin irq_latch <= cpu_d; reload_tgl <= ~reload_tgl; ack_tgl <= ~ack_tgl; end
                default: ;
            endcase
        end else begin
            if (w6 && B45 && !e3[6]) begin
                case (k) 2'd0: e0 <= cpu_d; 2'd1: e1 <= cpu_d; 2'd2: e2 <= cpu_d ^ 8'h0F; default: e3 <= cpu_d; endcase   // (al encender, 15)
                k <= k + 2'd1;
            end
            if (w6 && B126) case (cpu_a[1:0])
                2'd0: if (!e3[7]) e0 <= cpu_d;
                2'd1: e1 <= cpu_d;
                2'd2: e2 <= cpu_d;
                default: if (!e3[7]) e3 <= cpu_d;
            endcase
            if (w5 && B215) case (cpu_a[2:0])
                3'd0: e0 <= cpu_d;
                3'd1: e1 <= cpu_d ^ 8'h03;                  // (al encender vale 3: se guarda con esos bits al revés)
                3'd7: e2 <= cpu_d;
                default: ;
            endcase
            if (w6 && B46) e0 <= cpu_d;
            if (w6 && B289 && cpu_a[12:1] == 12'd0) begin if (cpu_a[0]) e1 <= cpu_d; else e0 <= cpu_d; end
            if (w8 && B46)  e1 <= cpu_d;
            if (w8 && B289) e2 <= cpu_d;
            if (w8 && B104) begin
                if (cpu_a[14]) e0[3:0] <= cpu_d[3:0];
                else if (!cpu_a[13] && cpu_d[3]) e0[6:4] <= cpu_d[2:0];
            end
            if (w8 && (B45 || B126 || B215)) case (pa)
                3'd0: begin ic <= cpu_d[7]; ip <= cpu_d[6]; sel <= ds; end
                3'd1: case (sel)
                    3'd0: r0 <= cpu_d; 3'd1: r1 <= cpu_d; 3'd2: r2 <= cpu_d; 3'd3: r3 <= cpu_d;
                    3'd4: r4 <= cpu_d; 3'd5: r5 <= cpu_d; 3'd6: r6 <= cpu_d; default: r7 <= cpu_d;
                endcase
                3'd2: espejo <= cpu_d[0];
                3'd4: irq_latch <= cpu_d;
                3'd5: reload_tgl <= ~reload_tgl;
                3'd6: begin irq_en <= 1'b0; ack_tgl <= ~ack_tgl; end
                3'd7: irq_en <= 1'b1;
                default: ;
            endcase
        end
    end
    wire [7:0] x1 = e1 ^ 8'h03;        // 215: $5001
    wire [7:0] x2 = e2 ^ 8'h0F;        // 45: el tercero (la CHR)
    wire       virgen = B45 ? (k != 2'd0 || {e0, e1, e2, e3} == 32'd0)   // (45: también con los cuatro a medio escribir)
                           : B126 ? ({e0, e3} == 16'd0) : 1'b0;

    // ---------------------------------------------------------------- PRG: página de 8 KiB (8 bits) de cada ventana
    reg  [1:0] ip_s = 0;
    wire [1:0] iv = {ip_s[1] ^ (ip && !ip_s[0]), ip_s[0]};
    wire [7:0] pm = (iv == 2'd0) ? r6 : (iv == 2'd1) ? r7 : {7'h7F, iv[0]};     // el MMC3
    wire [7:0] o126 = {e0[4], e0[2:1], e0[0] && e0[6], 4'd0};
    wire [7:0] m126 = {3'd0, !e0[6], 4'hF};
    wire [7:0] b126 = (r6 & m126) | o126;
    wire [6:0] b215 = {B215A && x1[3], x1[1:0], e0[6] ? x1[4] : e0[3], e0[2:0]};   // banco de 16 KiB ($5000 bit 7)
    wire [7:0] o215 = {B215A && x1[3], x1[1:0], 5'd0};
    wire [7:0] q289 = e1 | (e0[2] ? 8'd0 : {5'd0, e2[2:0]});
    reg  [7:0] pp_c;
    always @(*) begin
        pp_c = 8'd0;
        if (B45) pp_c = (pm & {2'b00, ~e3[5:0]}) | e1;
        else if (B126) pp_c = (e3[1:0] == 2'd0) ? ((pm & m126) | o126) :
                              (e3[1:0] == 2'd3) ? {b126[7:2], ip_s} : {b126[7:1], ip_s[0]};
        else if (B215) pp_c = !e0[7] ? (o215 | (e0[6] ? {3'd0, x1[4], pm[3:0]} : {3'd0, pm[4:0]})) :
                              e0[5]  ? {b215[6:1], ip_s} : {b215, ip_s[0]};
        else if (B46)  pp_c = {1'b0, e0[3:0], e1[0], ip_s};
        else if (B104) pp_c = {e0[6:4], ip_s[1] ? 4'hF : e0[3:0], ip_s[0]};
        else if (B289) pp_c = (e0[1:0] == 2'd0) ? {q289[6:0], ip_s[0]} :
                              (e0[1:0] == 2'd1) ? {q289[6:1], ip_s} : {ip_s[1] ? (e1[6:0] | 7'd7) : q289[6:0], ip_s[0]};
    end
    // ---------------------------------------------------------------- CHR: banco de 1 KiB (11 bits), dos ventanas a la vez
    reg  [1:0] ic_s = 0;
    reg  [7:0] c2, c1;
    always @(*) case (ic_s)
        2'd0: begin c2 = {r0[7:1], 1'b0}; c1 = r2; end
        2'd1: begin c2 = {r0[7:1], 1'b1}; c1 = r3; end
        2'd2: begin c2 = {r1[7:1], 1'b0}; c1 = r4; end
        default: begin c2 = {r1[7:1], 1'b1}; c1 = r5; end
    endcase
    wire [7:0] m45 = !x2[3] ? 8'd0 : (8'hFF >> ~x2[2:0]);
    // 126: bits 9-7 de la CHR: $6000 bits 4 y 5, y el 7 de $6000 bit 3 o de $6002
    wire [2:0] o126n = {e0[4], e0[5], (e0[7] && e0[3]) || (!e0[7] && e2[7])};
    function [10:0] chr_b(input [7:0] c, input a12, input [1:0] a);
        begin
            chr_b = 11'd0;
            if (B45) chr_b = {3'd0, c & m45} | {3'd0, e0} | {x2[6:4], 8'd0};
            else if (B126) chr_b = e3[4] ? ({1'b0, o126n, 7'd0} | {4'd0, e2[3:0], a12, a}) :
                                           ({1'b0, o126n, 7'd0} | {3'd0, c[7] && !e0[7], c[6:0]});
            else if (B215) chr_b = {B215A ? x1[3:1] : {1'b0, x1[3:2]}, e0[6] ? x1[5] : c[7], c[6:0]};
            else if (B46)  chr_b = {1'b0, e0[7:4], e1[6:4], a12, a};
        end
    endfunction
    wire [10:0] ca_c = chr_b(ic ? c1 : c2, 1'b0, ic_s), cb_c = chr_b(ic ? c2 : c1, 1'b1, ic_s);

    // ---------------------------------------------------------------- tablas (como en mapper_jy_cache.v, con un paso más)
    reg [2:0] tp [0:63];
    reg [2:0] ta [0:63];
    reg [2:0] tb [0:63];
    integer j;
    initial for (j = 0; j < 64; j = j + 1) begin tp[j] = 0; ta[j] = 0; tb[j] = 0; end
    reg [2:0]  wt_s = 0, tp_q = 0, ta_q = 0, tb_q = 0;
    reg [7:0]  pp = 0, pp_d = 0, ca_d = 0, cb_d = 0;
    reg [10:0] ca = 0, cb = 0;
    reg [2:0]  la_d = 0, lb_d = 0;
    reg [1:0]  ip_1 = 0, ip_d = 0, ic_1 = 0, ic_d = 0;
    reg [7:0]  gp [0:3];
    reg [7:0]  gc [0:7];
    reg [2:0]  lc [0:7];
    reg [3:0]  np = 0;
    reg [7:0]  nc = 0;
    initial begin
        for (j = 0; j < 4; j = j + 1) gp[j] = 0;
        for (j = 0; j < 8; j = j + 1) begin gc[j] = 0; lc[j] = 0; end
    end
    wire w_ya = (wt_s[2] != wt_s[1]);
    wire [2:0] w_d = {c_wd[7], c_wd[1:0]};
    always @(posedge clk) begin
        wt_s <= {wt_s[1:0], c_wtog};
        if (w_ya && !c_lado) tp[c_wa[5:0]] <= w_d;
        if (w_ya &&  c_lado) ta[c_wa[5:0]] <= w_d;
        if (w_ya &&  c_lado) tb[c_wa[5:0]] <= w_d;
        pp <= pp_c; ip_1 <= ip_s; ip_s <= ip_s + 2'd1;
        ca <= ca_c; cb <= cb_c; ic_1 <= ic_s; ic_s <= ic_s + 2'd1;
        tp_q <= tp[pp[5:0]]; pp_d <= pp; ip_d <= ip_1;
        ta_q <= ta[ca[8:3]]; ca_d <= ca[10:3]; la_d <= ca[2:0]; ic_d <= ic_1;
        tb_q <= tb[cb[8:3]]; cb_d <= cb[10:3]; lb_d <= cb[2:0];
        np[ip_d] <= !(tp_q[2] && tp_q[1:0] == pp_d[7:6]);          gp[ip_d] <= pp_d;
        nc[{1'b0, ic_d}] <= !(ta_q[2] && ta_q[1:0] == ca_d[7:6]);  gc[{1'b0, ic_d}] <= ca_d; lc[{1'b0, ic_d}] <= la_d;
        nc[{1'b1, ic_d}] <= !(tb_q[2] && tb_q[1:0] == cb_d[7:6]);  gc[{1'b1, ic_d}] <= cb_d; lc[{1'b1, ic_d}] <= lb_d;
    end
    wire fp = |np, fc = (|nc) && !chrram;
    wire [7:0] qp = np[0] ? gp[0] : np[1] ? gp[1] : np[2] ? gp[2] : gp[3];
    wire [2:0] nq = nc[0] ? 3'd0 : nc[1] ? 3'd1 : nc[2] ? 3'd2 : nc[3] ? 3'd3 : nc[4] ? 3'd4 : nc[5] ? 3'd5 : nc[6] ? 3'd6 : 3'd7;
    reg [2:0] tamp, tamc;              // cuánto se carga (2^n páginas de 8 KiB)
    always @(*) begin
        tamp = 3'd2; tamc = 3'd2;
        if (virgen) ;                                              // recién encendido o a medias: lo mínimo
        else if (B45) begin
            tamp = !e3[5] ? 3'd6 : !e3[4] ? 3'd5 : !e3[3] ? 3'd4 : !e3[2] ? 3'd3 : 3'd2;
            tamc = (x2[3:0] == 4'd15) ? 3'd5 : (x2[3:0] == 4'd14) ? 3'd4 : (x2[3:0] == 4'd13) ? 3'd3 : (x2[3:0] == 4'd12) ? 3'd2 : (x2[3:0] == 4'd11) ? 3'd1 : 3'd0;
        end else if (B126) begin
            tamp = (e3[1:0] != 2'd0) ? 3'd2 : e0[6] ? 3'd4 : 3'd5;
            tamc = e3[4] ? 3'd2 : e0[7] ? 3'd4 : 3'd5;
        end else if (B215) begin
            tamp = e0[7] ? 3'd2 : e0[6] ? 3'd4 : 3'd5;
            tamc = e0[7] ? 3'd2 : e0[6] ? 3'd4 : 3'd5;
        end else if (B46) begin tamp = 3'd3; tamc = 3'd3; end
        else if (B104) tamp = 3'd5;
        else tamp = 3'd4;
    end
    assign c_miss   = fp || fc;
    assign c_miss_a = np[cpu_a[14:13]];
    assign c_req    = fp ? qp : gc[nq];
    assign c_info   = {!fp, 4'd0, fp ? tamp : tamc};
    assign c_ref    = !cpu_a[3] ? 8'd0 : (cpu_a[1:0] == 2'd0) ? {c_miss, 7'd0} : (cpu_a[1:0] == 2'd1) ? c_req : c_info;

    // ---------------------------------------------------------------- memoria
    wire win6 = romsel_n && (cpu_a[14:13] == 2'b11);
    assign prg_a      = romsel_n ? {6'd0, cpu_a[12:10]} : {gp[cpu_a[14:13]][5:0], cpu_a[12:10]};
    assign prg_rom_en = !romsel_n;
    assign prg_ram_en = m2 && win6 && ((B45 && e3[6]) || B215);
    assign prg_wr     = prg_ram_en && !cpu_rw;
    assign chr_a      = chrram ? {6'd0, ppu_a[12:10]} : {gc[ppu_a[12:10]][5:0], lc[ppu_a[12:10]]};
    assign chr_en     = !ppu_a[13];
    assign chr_wr     = chrram && !ppu_wr_n && !ppu_a[13];
    assign ciram_en   = ppu_a[13];
    wire   horiz      = B289 ? e0[3] : (B46 || B104) ? !cfg[0] : espejo;
    assign ciram_a10  = horiz ? ppu_a[11] : ppu_a[10];

    // ---------------------------------------------------------------- la IRQ del MMC3 (como mapper_onebus_cache.v)
    wire a12_clk, m2f;
    a12_filter #(.LOW_M2(4), .W(3)) flt (.clk(clk), .m2(m2), .a12(ppu_a[12]), .a12_clk(a12_clk), .m2_fall(m2f));
    reg [2:0] rel_s = 0, ack_s = 0;
    reg [1:0] en_s = 0;
    reg [7:0] cnt = 0;
    reg       reload = 0, pend = 0;
    wire [7:0] sig = (cnt == 8'd0 || reload) ? irq_latch : cnt - 8'd1;
    always @(posedge clk) begin
        rel_s <= {rel_s[1:0], reload_tgl};
        ack_s <= {ack_s[1:0], ack_tgl};
        en_s  <= {en_s[0], irq_en};
        if (rst) begin cnt <= 0; reload <= 0; pend <= 0; end
        else begin
            if (rel_s[2] != rel_s[1]) begin cnt <= 0; reload <= 1'b1; end
            else if (a12_clk && !congelar) begin
                cnt    <= sig;
                reload <= 1'b0;
                if (sig == 8'd0 && en_s[1]) pend <= 1'b1;
            end
            if (ack_s[2] != ack_s[1]) pend <= 1'b0;
        end
    end
    assign irq = pend;
endmodule
