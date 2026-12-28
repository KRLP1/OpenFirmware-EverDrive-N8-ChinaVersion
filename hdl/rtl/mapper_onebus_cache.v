`timescale 1ns/1ps
// mapper_onebus_cache.v — NES 2.0 mapper 256 (UNIF UNL-OneBus: las consolas VT02/VT03) con caché (118.RBF). GPL-3.0-or-later.
// Hecho desde NESdev: «VT02+ PRG-ROM Bankswitching», «VT02+ CHR-ROM Bankswitching», «VT02+ MMC3 Compatibility Registers» y
// «NES 2.0 Mapper 256».
//
// La PRG y la CHR salen de la misma ROM (hasta 8 MiB aquí). Registros (la FPGA los ve pasar por el bus):
//   $4100 bits 7-4 = bloque de 2 MiB de la PRG, bits 3-0 = de la CHR; $4105 = $8000 del MMC3 (bit 6: $8000 <-> $C000; bit 7:
//   A12 de la CHR); $4106 bit 0 espejado (1 = horizontal); $4107-$410A = bancos de 8 KiB de $8000, $A000, $C000 y el medio;
//   $410B bits 2-0 = tamaño del banco interior, bit 3 = sin registros del MMC3, bit 6 = $C000 por $4109.
//   $2012-$2015 = CHR de 1 KiB en $1000-$1FFF, $2016/$2017 de 2 KiB en $0000/$0800; $2018 bits 6-4 = bits 10-8 del banco de
//   1 KiB; $201A = tamaño interior (2-0) y banco medio (7-3).
//   $4101-$4104 y $C000-$E001: la IRQ del MMC3. $8000/$8001/$A000, los del MMC3, van a los mismos registros.
// En la NES las escrituras de $2010-$201F llegan también a la PPU ($2000-$2007): los multijuegos probados solo usan $2018 y
// $201A al lanzar un juego, con la pantalla apagada. No hay aquí nada de lo propio de esas consolas: gráficos de 4 bits,
// segunda APU ($4020-$403F) ni DMA de vídeo.
//
// Caché: dos tablas de 256 (la PRG y la CHR, las dos en páginas de 8 KiB) por los 8 bits bajos de la página; cada entrada
// = {cargada, bloque de 2 MiB (2 bits), hueco (5 bits)}: 32 huecos de la SRAM PRG y 32 de la SRAM CHR (256 KiB cada una; un
// juego usa como mucho 128 + 128 KiB). c_info = {1 = CHR, bloque (2 bits), 00, tamaño interior del lado que falta}.
module mapper_onebus_cache (
    input  wire [14:0] cpu_a,
    input  wire [7:0]  cpu_d,
    input  wire        romsel_n,
    input  wire        cpu_rw,
    input  wire        m2,
    input  wire [13:0] ppu_a,
    input  wire        rst,
    input  wire        clk,
    output wire [18:10] prg_a,
    output wire        prg_rom_en,
    output wire        prg_ram_en,
    output wire        prg_wr,
    output wire [18:10] chr_a,
    output wire        chr_en,
    output wire        ciram_en,
    output wire        ciram_a10,
    output wire        irq,
    // save states («ROM grandes», docs/save-states-diseno.md): con `repon`, $5000-$500F reponen los bytes de sst tal cual
    input  wire        repon,
    output wire [127:0] sst,
    input  wire        congelar,       // modo OS: los registros no cambian
    input  wire        c_lado,         // la tabla que escribe el OS: 0 PRG, 1 CHR
    input  wire [7:0]  c_wa, c_wd,
    input  wire        c_wtog,
    input  wire        c_clrtog,
    output wire        c_miss,
    output wire        c_miss_a,       // la ventana de cpu_a tiene su página fuera
    output wire [7:0]  c_req,
    output wire [7:0]  c_info,
    output wire [7:0]  c_ref           // $5FE0-$5FE7: bits de uso (0-3 PRG, 4-7 CHR); $5FE8-$5FEA: falta, c_req y c_info
);
    reg [7:0] r4100, r4105, r4107, r4108, r4109, r410a, r410b;
    reg [7:0] r2012, r2013, r2014, r2015, r2016, r2017, r201a;
    reg [2:0] r2018;
    reg       espejo;
    reg [7:0] irq_latch;
    reg       irq_en, reload_tgl, ack_tgl;
    task cero;
        begin
            r4100 <= 0; r4105 <= 0; r4107 <= 0; r4108 <= 8'd1; r4109 <= 0; r410a <= 0; r410b <= 0;
            r2012 <= 0; r2013 <= 0; r2014 <= 0; r2015 <= 0; r2016 <= 0; r2017 <= 0; r201a <= 0; r2018 <= 0;
            espejo <= 0; irq_latch <= 0; irq_en <= 0;
        end
    endtask
    initial begin
        r4100 = 0; r4105 = 0; r4107 = 0; r4108 = 8'd1; r4109 = 0; r410a = 0; r410b = 0;
        r2012 = 0; r2013 = 0; r2014 = 0; r2015 = 0; r2016 = 0; r2017 = 0; r201a = 0; r2018 = 0;
        espejo = 0; irq_latch = 0; irq_en = 0; reload_tgl = 0; ack_tgl = 0;
    end
    wire rp = repon && romsel_n && !cpu_rw && (cpu_a[14:12] == 3'b101);      // save states: reponer
    assign sst = {irq_latch, r201a, irq_en, espejo, 3'd0, r2018, r2017, r2016, r2015, r2014, r2013, r2012, r410b, r410a, r4109, r4108, r4107, r4105, r4100};
    wire wr   = !cpu_rw && !congelar;
    wire w41  = wr && romsel_n && (cpu_a[14:4] == 11'h410);          // $4100-$410F
    wire w20  = wr && romsel_n && (cpu_a[14:4] == 11'h201);          // $2010-$201F
    wire wm   = wr && !romsel_n && !r410b[3];                         // $8000-$FFFF: el MMC3
    wire [7:0] d = cpu_d;

    always @(negedge m2) begin
        if (rst) cero;
        else if (rp) case (cpu_a[3:0])
            4'd0: r4100 <= cpu_d;
            4'd1: r4105 <= cpu_d;
            4'd2: r4107 <= cpu_d;
            4'd3: r4108 <= cpu_d;
            4'd4: r4109 <= cpu_d;
            4'd5: r410a <= cpu_d;
            4'd6: r410b <= cpu_d;
            4'd7: r2012 <= cpu_d;
            4'd8: r2013 <= cpu_d;
            4'd9: r2014 <= cpu_d;
            4'd10: r2015 <= cpu_d;
            4'd11: r2016 <= cpu_d;
            4'd12: r2017 <= cpu_d;
            4'd13: {irq_en, espejo, r2018} <= {cpu_d[7:6], cpu_d[2:0]};
            4'd14: r201a <= cpu_d;
            default: begin irq_latch <= cpu_d; reload_tgl <= ~reload_tgl; ack_tgl <= ~ack_tgl; end
        endcase
        else begin
            if (w41) case (cpu_a[3:0])
                4'h0: r4100 <= d;
                4'h1: irq_latch <= d;
                4'h2: reload_tgl <= ~reload_tgl;
                4'h3: begin irq_en <= 1'b0; ack_tgl <= ~ack_tgl; end
                4'h4: irq_en <= 1'b1;
                4'h5: r4105 <= d;
                4'h6: espejo <= d[0];
                4'h7: r4107 <= d;
                4'h8: r4108 <= d;
                4'h9: r4109 <= d;
                4'hA: r410a <= d;
                4'hB: r410b <= d;
                default: ;
            endcase
            if (w20) case (cpu_a[3:0])
                4'h2: r2012 <= d;
                4'h3: r2013 <= d;
                4'h4: r2014 <= d;
                4'h5: r2015 <= d;
                4'h6: r2016 <= d;
                4'h7: r2017 <= d;
                4'h8: r2018 <= d[6:4];
                4'hA: r201a <= d;
                default: ;
            endcase
            if (wm) case ({cpu_a[14:13], cpu_a[0]})
                3'b000: r4105 <= {d[7:6], r4105[5], d[4:0]};
                3'b001: case (r4105[2:0])
                    3'd0: r2016 <= d;
                    3'd1: r2017 <= d;
                    3'd2: r2012 <= d;
                    3'd3: r2013 <= d;
                    3'd4: r2014 <= d;
                    3'd5: r2015 <= d;
                    3'd6: r4107 <= d;
                    default: r4108 <= d;
                endcase
                3'b010: espejo <= d[0];
                3'b100: irq_latch <= d;
                3'b101: reload_tgl <= ~reload_tgl;
                3'b110: begin irq_en <= 1'b0; ack_tgl <= ~ack_tgl; end
                3'b111: irq_en <= 1'b1;
                default: ;
            endcase
        end
    end

    // ---------------------------------------------------------------- páginas lógicas (10 bits: 8 MiB)
    reg [7:0] pm;                      // máscara del banco interior de la PRG
    always @(*) case (r410b[2:0])
        3'd0: pm = 8'h3F; 3'd1: pm = 8'h1F; 3'd2: pm = 8'h0F; 3'd3: pm = 8'h07;
        3'd4: pm = 8'h03; 3'd5: pm = 8'h01; 3'd6: pm = 8'h00; default: pm = 8'hFF;
    endcase
    reg [7:0] cm;                      // y de la CHR (bancos de 1 KiB)
    always @(*) case (r201a[2:0])
        3'd1: cm = 8'h7F; 3'd2: cm = 8'h3F; 3'd4: cm = 8'h1F; 3'd5: cm = 8'h0F; 3'd6: cm = 8'h07;
        default: cm = 8'hFF;
    endcase
    reg [7:0] pr;                      // el registro de una ventana de la PRG
    reg [1:0] ip = 0;
    wire [1:0] ipx = {ip[1] ^ (r4105[6] && !ip[0]), ip[0]};
    always @(*) case (ipx)
        2'd0: pr = r4107;
        2'd1: pr = r4108;
        2'd2: pr = r410b[6] ? r4109 : 8'hFE;
        default: pr = 8'hFF;
    endcase
    wire [9:0] pp = {r4100[5:4], (pr & pm) | (r410a & ~pm)};
    // La CHR, de dos en dos ventanas ($0000-$0FFF y $1000-$1FFF a la vez): las 8 en 4 ciclos, como la PRG, para que una
    // falta esté a tiempo en el opcode que sigue a la escritura.
    reg [1:0] ic = 0;
    reg [7:0] cr2, cr1;                // banco de los registros de 2 KiB ($2016/$2017) y de los de 1 KiB ($2012-$2015)
    always @(*) case (ic)
        2'd0: begin cr2 = {r2016[7:1], 1'b0}; cr1 = r2012; end
        2'd1: begin cr2 = {r2016[7:1], 1'b1}; cr1 = r2013; end
        2'd2: begin cr2 = {r2017[7:1], 1'b0}; cr1 = r2014; end
        default: begin cr2 = {r2017[7:1], 1'b1}; cr1 = r2015; end
    endcase
    wire [7:0] cra = r4105[7] ? cr1 : cr2;                              // $0000-$0FFF
    wire [7:0] crb = r4105[7] ? cr2 : cr1;                              // $1000-$1FFF
    wire [7:0] cm0 = {r201a[7:3], 3'b000} & ~cm;
    wire [12:0] ca = {r4100[1:0], r2018, (cra & cm) | cm0};             // bancos de 1 KiB
    wire [12:0] cb = {r4100[1:0], r2018, (crb & cm) | cm0};

    // ---------------------------------------------------------------- caché
    reg [7:0] tp [0:255];
    reg [7:0] ta [0:255];              // la de la CHR, dos veces (una por mitad)
    reg [7:0] tb [0:255];
    integer k;
    initial for (k = 0; k < 256; k = k + 1) begin tp[k] = 8'd0; ta[k] = 8'd0; tb[k] = 8'd0; end
    reg [2:0] wt_s = 0, wl_s = 0;
    reg [7:0] tp_q = 0, ta_q = 0, tb_q = 0;
    reg [9:0] pp_d = 0, ca_d = 0, cb_d = 0;
    reg [1:0] ip_d = 0, ic_d = 0;
    reg [2:0] la_d = 0, lb_d = 0;
    reg [4:0] fp [0:3];
    reg [7:0] fc [0:7];                // {hueco, A12-A10}
    reg [9:0] gp [0:3];
    reg [9:0] gc [0:7];
    reg [3:0] np = 4'd0;
    reg [7:0] nc = 8'd0;
    reg [31:0] up = 32'd0, uc = 32'd0;
    initial begin
        for (k = 0; k < 4; k = k + 1) begin fp[k] = 5'd0; gp[k] = 10'd0; end
        for (k = 0; k < 8; k = k + 1) begin fc[k] = 8'd0; gc[k] = 10'd0; end
    end
    wire op = tp_q[7] && (tp_q[6:5] == pp_d[9:8]);
    wire oa = ta_q[7] && (ta_q[6:5] == ca_d[9:8]);
    wire ob = tb_q[7] && (tb_q[6:5] == cb_d[9:8]);
    wire w_ya = (wt_s[2] != wt_s[1]);
    always @(posedge clk) begin
        wt_s <= {wt_s[1:0], c_wtog};
        wl_s <= {wl_s[1:0], c_clrtog};
        if (w_ya && !c_lado) tp[c_wa] <= c_wd;
        if (w_ya &&  c_lado) ta[c_wa] <= c_wd;
        if (w_ya &&  c_lado) tb[c_wa] <= c_wd;
        tp_q <= tp[pp[7:0]];
        ta_q <= ta[ca[10:3]];
        tb_q <= tb[cb[10:3]];
        pp_d <= pp;       ip_d <= ip; ip <= ip + 2'd1;
        ca_d <= ca[12:3]; la_d <= ca[2:0]; ic_d <= ic; ic <= ic + 2'd1;
        cb_d <= cb[12:3]; lb_d <= cb[2:0];
        np[ip_d] <= !op;  gp[ip_d] <= pp_d;
        nc[{1'b0, ic_d}] <= !oa;  gc[{1'b0, ic_d}] <= ca_d;
        nc[{1'b1, ic_d}] <= !ob;  gc[{1'b1, ic_d}] <= cb_d;
        if (op) fp[ip_d] <= tp_q[4:0];
        if (oa) fc[{1'b0, ic_d}] <= {ta_q[4:0], la_d};
        if (ob) fc[{1'b1, ic_d}] <= {tb_q[4:0], lb_d};
        if (wl_s[2] != wl_s[1]) begin up <= 32'd0; uc <= 32'd0; end
        else begin
            if (op) up[tp_q[4:0]] <= 1'b1;
            if (oa) uc[ta_q[4:0]] <= 1'b1;
            if (ob) uc[tb_q[4:0]] <= 1'b1;
        end
    end
    wire [9:0] qp = np[0] ? gp[0] : np[1] ? gp[1] : np[2] ? gp[2] : gp[3];
    wire [2:0] nq = nc[0] ? 3'd0 : nc[1] ? 3'd1 : nc[2] ? 3'd2 : nc[3] ? 3'd3 : nc[4] ? 3'd4 : nc[5] ? 3'd5 : nc[6] ? 3'd6 : 3'd7;
    wire [9:0] qc = gc[nq];
    assign c_miss   = (|np) || (|nc);
    assign c_miss_a = np[cpu_a[14:13]];
    assign c_req    = (|np) ? qp[7:0] : qc[7:0];
    assign c_info   = (|np) ? {1'b0, qp[9:8], 2'b00, r410b[2:0]} : {1'b1, qc[9:8], 2'b00, r201a[2:0]};
    wire [63:0] usos = {uc, up};
    // $5FE8-$5FEA (modo OS): lo que falta en este momento: el OS carga la PRG y la CHR del juego en una sola parada.
    assign c_ref    = !cpu_a[3] ? usos[{cpu_a[2:0], 3'b000} +: 8] :
                      (cpu_a[1:0] == 2'd0) ? {c_miss, 7'd0} : (cpu_a[1:0] == 2'd1) ? c_req : c_info;

    // ---------------------------------------------------------------- memoria
    wire win6 = romsel_n && (cpu_a[14:13] == 2'b11);                  // $6000-$7FFF: 8 KiB de PRG-RAM
    assign prg_a      = romsel_n ? {6'd0, cpu_a[12:10]} : {1'b0, fp[cpu_a[14:13]], cpu_a[12:10]};
    assign prg_rom_en = !romsel_n;
    assign prg_ram_en = m2 && win6;
    assign prg_wr     = prg_ram_en && !cpu_rw;
    assign chr_a      = {1'b0, fc[ppu_a[12:10]]};
    assign chr_en     = !ppu_a[13];
    assign ciram_en   = ppu_a[13];
    assign ciram_a10  = espejo ? ppu_a[11] : ppu_a[10];

    // ---------------------------------------------------------------- la IRQ del MMC3 (como mapper_fk23c.v, sin retraso)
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
