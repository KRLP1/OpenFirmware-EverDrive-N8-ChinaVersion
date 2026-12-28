`timescale 1ns/1ps
// mapper_jy_cache.v — mapper 90 (J.Y. Company, UNIF UNL-TEK90) de hasta 2 MiB de PRG y 2 MiB de CHR (119.RBF), para los
// multijuegos como el «45-in-1 JY-120A». GPL-3.0-or-later. Hecho desde NESdev («J.Y. Company ASIC») y desde mapper_jy.v.
// El OS lo lanza con el número 256 (el de los RBF con dos cachés: 118 y 119), no con el 90.
//
// $D003 (banco exterior): bits 2-1 = bloque de 512 KiB de la PRG; bits 4, 3 y 0 = bloque de 256 KiB de la CHR (con el bit 5
// a 1, de 512 KiB: bits 4 y 3). Un juego no sale de su bloque, y un bloque cabe entero en la SRAM: cada página de 8 KiB
// tiene un sitio fijo (sus 6 bits bajos) y la tabla (64 entradas para la PRG y 64 para la CHR) dice de qué bloque es lo que
// hay ahora en él: {cargada, 00000, bits 7-6 de la página}. No hace falta elegir hueco ni bits de uso.
// c_info = {1 = CHR, 00, páginas que se cargan juntas}: 4 de PRG (32 KiB) o 2 de CHR; 16 = un juego grande (los que usan
// bancos de CHR de 1 KiB): el OS carga su bloque entero.
module mapper_jy_cache (
    input  wire [14:0] cpu_a,
    input  wire [7:0]  cpu_d,
    input  wire        romsel_n,
    input  wire        cpu_rw,
    input  wire        m2,
    input  wire [13:0] ppu_a,
    input  wire        ppu_rd_n,
    input  wire [7:0]  cfg,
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
    output reg  [7:0]  cpu_dout,
    output reg  [7:0]  cpu_doe,
    // save states («ROM grandes», docs/save-states-diseno.md): con `repon`, $5000-$500F reponen los bytes de sst tal cual,
    // y $5010-$5017, los bancos de CHR bajos (de la copia del espía: snd_we, snd_i)
    input  wire        repon,
    output wire [127:0] sst,
    output wire        snd_we,
    output wire [7:0]  snd_i,
    input  wire        congelar,       // modo OS: nada cambia
    input  wire        c_lado,         // la tabla que escribe el OS: 0 PRG, 1 CHR
    input  wire [7:0]  c_wa, c_wd,
    input  wire        c_wtog,
    output wire        c_miss,
    output wire        c_miss_a,
    output wire [7:0]  c_req,
    output wire [7:0]  c_info,
    output wire [7:0]  c_ref           // $5FE8-$5FEA: falta, c_req y c_info (en vivo)
);
    // ---------------------------------------------------------------- registros de bancos (bajada de M2)
    reg [6:0] pb0, pb1, pb2, pb3;
    reg [7:0] cl0, cl1, cl2, cl3, cl4, cl5, cl6, cl7;
    reg       ch0, ch1, ch2, ch3, ch4, ch5, ch6, ch7;       // bit 8 del banco (solo con bloques de 512 KiB)
    reg [7:0] mode, outer, mul0, mul1, scratch;
    reg [1:0] mirror;
    task cero;
        begin
            pb0 <= 0; pb1 <= 0; pb2 <= 0; pb3 <= 0;
            cl0 <= 0; cl1 <= 0; cl2 <= 0; cl3 <= 0; cl4 <= 0; cl5 <= 0; cl6 <= 0; cl7 <= 0;
            ch0 <= 0; ch1 <= 0; ch2 <= 0; ch3 <= 0; ch4 <= 0; ch5 <= 0; ch6 <= 0; ch7 <= 0;
            mode <= 0; outer <= 0; mul0 <= 0; mul1 <= 0; scratch <= 0; mirror <= 0;
        end
    endtask
    initial begin
        pb0 = 0; pb1 = 0; pb2 = 0; pb3 = 0;
        cl0 = 0; cl1 = 0; cl2 = 0; cl3 = 0; cl4 = 0; cl5 = 0; cl6 = 0; cl7 = 0;
        ch0 = 0; ch1 = 0; ch2 = 0; ch3 = 0; ch4 = 0; ch5 = 0; ch6 = 0; ch7 = 0;
        mode = 0; outer = 0; mul0 = 0; mul1 = 0; scratch = 0; mirror = 0;
    end
    wire rp = repon && romsel_n && !cpu_rw && (cpu_a[14:12] == 3'b101);      // save states: reponer
    wire wr = !cpu_rw && !congelar;
    assign snd_we = wr && !romsel_n && (cpu_a[14:12] == 3'd1);
    assign snd_i  = {5'b01000, cpu_a[2:0]};
    always @(negedge m2) begin
        if (rst) cero;
        else if (rp) case (cpu_a[4:0])
            5'd0: pb0 <= cpu_d[6:0]; 5'd1: pb1 <= cpu_d[6:0]; 5'd2: pb2 <= cpu_d[6:0]; 5'd3: pb3 <= cpu_d[6:0];
            5'd4: {ch7, ch6, ch5, ch4, ch3, ch2, ch1, ch0} <= cpu_d;
            5'd5: mode <= cpu_d; 5'd6: outer <= cpu_d; 5'd7: mul0 <= cpu_d; 5'd8: mul1 <= cpu_d; 5'd9: scratch <= cpu_d;
            5'd10: mirror <= cpu_d[1:0];                                 // (el bit 7, la IRQ activa: abajo, con 11-14)
            5'd16: cl0 <= cpu_d; 5'd17: cl1 <= cpu_d; 5'd18: cl2 <= cpu_d; 5'd19: cl3 <= cpu_d;
            5'd20: cl4 <= cpu_d; 5'd21: cl5 <= cpu_d; 5'd22: cl6 <= cpu_d; 5'd23: cl7 <= cpu_d;
            default: ;
        endcase
        else if (wr && !romsel_n) case (cpu_a[14:12])
            3'd0: case (cpu_a[1:0])
                2'd0: pb0 <= cpu_d[6:0];
                2'd1: pb1 <= cpu_d[6:0];
                2'd2: pb2 <= cpu_d[6:0];
                default: pb3 <= cpu_d[6:0];
            endcase
            3'd1: case (cpu_a[2:0])
                3'd0: cl0 <= cpu_d;
                3'd1: cl1 <= cpu_d;
                3'd2: cl2 <= cpu_d;
                3'd3: cl3 <= cpu_d;
                3'd4: cl4 <= cpu_d;
                3'd5: cl5 <= cpu_d;
                3'd6: cl6 <= cpu_d;
                default: cl7 <= cpu_d;
            endcase
            3'd2: case (cpu_a[2:0])
                3'd0: ch0 <= cpu_d[0];
                3'd1: ch1 <= cpu_d[0];
                3'd2: ch2 <= cpu_d[0];
                3'd3: ch3 <= cpu_d[0];
                3'd4: ch4 <= cpu_d[0];
                3'd5: ch5 <= cpu_d[0];
                3'd6: ch6 <= cpu_d[0];
                default: ch7 <= cpu_d[0];
            endcase
            3'd5: if (!cpu_a[2]) case (cpu_a[1:0])
                2'd0: mode   <= cpu_d;
                2'd1: mirror <= cpu_d[1:0];
                2'd3: outer  <= cpu_d;
                default: ;
            endcase
            default: ;
        endcase
        else if (wr && romsel_n && cpu_a[14:11] == 4'b1011) case (cpu_a[1:0])    // $5800-$5FFF
            2'd0: mul0 <= cpu_d;
            2'd1: mul1 <= cpu_d;
            2'd3: scratch <= cpu_d;
            default: ;
        endcase
    end

    // ---------------------------------------------------------------- páginas lógicas (8 bits: 2 MiB)
    function [6:0] invp(input [6:0] b); invp = {b[0], b[1], b[2], 1'b0, b[4], b[5], b[6]}; endfunction
    wire inv = (mode[1:0] == 2'b11);
    wire [6:0] p0 = inv ? invp(pb0) : pb0, p1 = inv ? invp(pb1) : pb1, p2 = inv ? invp(pb2) : pb2, p3 = inv ? invp(pb3) : pb3;
    reg  [1:0] ip = 0;
    reg  [5:0] q;
    always @(*) case (mode[1:0])
        2'd0: q = {mode[2] ? p3[3:0] : 4'hF, ip};
        2'd1: q = ip[1] ? {mode[2] ? p3[4:0] : 5'h1F, ip[0]} : {p1[4:0], ip[0]};
        default: case (ip)
            2'd0: q = p0[5:0];
            2'd1: q = p1[5:0];
            2'd2: q = p2[5:0];
            default: q = mode[2] ? p3[5:0] : 6'h3F;
        endcase
    endcase
    wire [5:0] q6 = (mode[1:0] == 2'd0) ? {p3[3:0], 2'b11} : (mode[1:0] == 2'd1) ? {p3[4:0], 1'b1} : p3[5:0];
    wire [7:0] pp = {outer[2:1], q}, pp6 = {outer[2:1], q6};            // $6000: ROM con $D000 bit 7

    reg  [1:0] ic = 0;                                                  // la CHR, de dos en dos ventanas
    reg  [2:0] ia, ib;
    always @(*) begin
        case (mode[4:3])
            2'd0:    begin ia = 3'd0; ib = 3'd0; end
            2'd1:    begin ia = 3'd0; ib = 3'd4; end
            2'd2:    begin ia = {1'b0, ic[1], 1'b0}; ib = {1'b1, ic[1], 1'b0}; end
            default: begin ia = {1'b0, ic}; ib = {1'b1, ic}; end
        endcase
        if (mode[4] && outer[7]) ia[1] = 1'b0;                          // espejo de la CHR: 2 y 3 = 0 y 1
    end
    function [8:0] reg_c(input [2:0] i, input [71:0] t); reg_c = t[{i, 3'b000} + {4'd0, i} +: 9]; endfunction
    wire [71:0] tc = {ch7, cl7, ch6, cl6, ch5, cl5, ch4, cl4, ch3, cl3, ch2, cl2, ch1, cl1, ch0, cl0};
    wire [8:0]  ra = reg_c(ia, tc), rb = reg_c(ib, tc);
    // el banco de 1 KiB dentro del bloque de 512 KiB (9 bits), y el bloque de 256 KiB por encima con el bit 5 a 0
    function [8:0] banco(input [8:0] r, input [1:0] m, input a12, input [1:0] a);
        case (m)
            2'd0:    banco = {r[5:0], a12, a};
            2'd1:    banco = {r[6:0], a};
            2'd2:    banco = {r[7:0], a[0]};
            default: banco = r;
        endcase
    endfunction
    wire [8:0] ba = banco(ra, mode[4:3], 1'b0, ic), bb = banco(rb, mode[4:3], 1'b1, ic);
    wire [10:0] ca = {outer[4:3], outer[5] ? ba[8] : outer[0], ba[7:0]};
    wire [10:0] cb = {outer[4:3], outer[5] ? bb[8] : outer[0], bb[7:0]};

    // ---------------------------------------------------------------- tablas
    reg [2:0] tp [0:63];
    reg [2:0] t6 [0:63];               // copias: la ventana de $6000 y la otra mitad de la CHR
    reg [2:0] ta [0:63];
    reg [2:0] tb [0:63];
    integer k;
    initial for (k = 0; k < 64; k = k + 1) begin tp[k] = 0; t6[k] = 0; ta[k] = 0; tb[k] = 0; end
    reg [2:0] wt_s = 0;
    reg [2:0] tp_q = 0, t6_q = 0, ta_q = 0, tb_q = 0;
    reg [7:0] pp_d = 0, p6_d = 0, ca_d = 0, cb_d = 0;
    reg [2:0] la_d = 0, lb_d = 0;
    reg [1:0] ip_d = 0, ic_d = 0;
    reg       v6_d = 0;
    reg [7:0] gp [0:3];
    reg [7:0] gc [0:7];
    reg [2:0] lc [0:7];
    reg [7:0] g6 = 0;
    reg [3:0] np = 0;
    reg [7:0] nc = 0;
    reg       n6 = 0;
    initial begin
        for (k = 0; k < 4; k = k + 1) gp[k] = 0;
        for (k = 0; k < 8; k = k + 1) begin gc[k] = 0; lc[k] = 0; end
    end
    wire w_ya = (wt_s[2] != wt_s[1]);
    wire [2:0] w_d = {c_wd[7], c_wd[1:0]};
    always @(posedge clk) begin
        wt_s <= {wt_s[1:0], c_wtog};
        if (w_ya && !c_lado) tp[c_wa[5:0]] <= w_d;
        if (w_ya && !c_lado) t6[c_wa[5:0]] <= w_d;
        if (w_ya &&  c_lado) ta[c_wa[5:0]] <= w_d;
        if (w_ya &&  c_lado) tb[c_wa[5:0]] <= w_d;
        tp_q <= tp[pp[5:0]];   pp_d <= pp;  ip_d <= ip; ip <= ip + 2'd1;
        t6_q <= t6[pp6[5:0]];  p6_d <= pp6; v6_d <= mode[7];
        ta_q <= ta[ca[8:3]];   ca_d <= ca[10:3]; la_d <= ca[2:0]; ic_d <= ic; ic <= ic + 2'd1;
        tb_q <= tb[cb[8:3]];   cb_d <= cb[10:3]; lb_d <= cb[2:0];
        np[ip_d] <= !(tp_q[2] && tp_q[1:0] == pp_d[7:6]);          gp[ip_d] <= pp_d;
        n6       <= v6_d && !(t6_q[2] && t6_q[1:0] == p6_d[7:6]);  g6       <= p6_d;
        nc[{1'b0, ic_d}] <= !(ta_q[2] && ta_q[1:0] == ca_d[7:6]);  gc[{1'b0, ic_d}] <= ca_d; lc[{1'b0, ic_d}] <= la_d;
        nc[{1'b1, ic_d}] <= !(tb_q[2] && tb_q[1:0] == cb_d[7:6]);  gc[{1'b1, ic_d}] <= cb_d; lc[{1'b1, ic_d}] <= lb_d;
    end
    wire fp = (|np) || n6;
    wire [7:0] qp = np[0] ? gp[0] : np[1] ? gp[1] : np[2] ? gp[2] : np[3] ? gp[3] : g6;
    wire [2:0] nq = nc[0] ? 3'd0 : nc[1] ? 3'd1 : nc[2] ? 3'd2 : nc[3] ? 3'd3 : nc[4] ? 3'd4 : nc[5] ? 3'd5 : nc[6] ? 3'd6 : 3'd7;
    wire grande = (mode[4:3] == 2'b11);
    assign c_miss   = fp || (|nc);
    assign c_miss_a = np[cpu_a[14:13]];
    assign c_req    = fp ? qp : gc[nq];
    assign c_info   = {!fp, 2'b00, grande ? 5'd16 : fp ? 5'd4 : 5'd2};
    assign c_ref    = !cpu_a[3] ? 8'd0 : (cpu_a[1:0] == 2'd0) ? {c_miss, 7'd0} : (cpu_a[1:0] == 2'd1) ? c_req : c_info;

    // ---------------------------------------------------------------- memoria
    wire win6 = romsel_n && (cpu_a[14:13] == 2'b11);
    assign prg_a      = !romsel_n ? {gp[cpu_a[14:13]][5:0], cpu_a[12:10]} : mode[7] ? {g6[5:0], cpu_a[12:10]} : {6'd0, cpu_a[12:10]};
    assign prg_rom_en = !romsel_n || (win6 && mode[7] && m2 && cpu_rw);
    assign prg_ram_en = win6 && !mode[7] && cfg[1] && m2;
    assign prg_wr     = prg_ram_en && !cpu_rw;
    assign chr_a      = {gc[ppu_a[12:10]][5:0], lc[ppu_a[12:10]]};
    assign chr_en     = !ppu_a[13];
    assign ciram_en   = ppu_a[13];
    assign ciram_a10  = mirror[1] ? mirror[0] : mirror[0] ? ppu_a[11] : ppu_a[10];
    wire [15:0] product = mul0 * mul1;
    always @(*) begin                                                   // $5000-$57FF: los interruptores, a 0
        case ({cpu_a[11], cpu_a[1:0]})
            3'd4: cpu_dout = product[7:0];
            3'd5: cpu_dout = product[15:8];
            3'd7: cpu_dout = scratch;
            default: cpu_dout = 8'd0;
        endcase
        cpu_doe = (!congelar && romsel_n && cpu_a[14:12] == 3'b101 && cpu_rw && m2 &&
                   !(cpu_a[11] && cpu_a[1:0] == 2'd2)) ? 8'hFF : 8'd0;
    end

    // ---------------------------------------------------------------- la IRQ (como mapper_jy.v; parada en el modo OS)
    reg [14:0] wa_q;
    reg [7:0]  wd_q;
    reg        ws_q, wr_q, rp_q;
    always @(negedge m2) begin rp_q <= rp; wa_q <= cpu_a; wd_q <= cpu_d; ws_q <= romsel_n; wr_q <= !cpu_rw && !congelar; end
    reg [1:0] ms = 0, rs = 2'b11, as = 0;
    reg [7:0] imode = 0, pre = 0, count = 0, ixor = 0;
    reg       en = 0, pend = 0;
    wire rise_m = (ms == 2'b01), fall_m = (ms == 2'b10);
    wire [7:0] pmask = imode[2] ? 8'h07 : 8'hFF;
    wire tick = !congelar && ((imode[1:0] == 2'd0 && rise_m) || (imode[1:0] == 2'd1 && as == 2'b01) ||
                              (imode[1:0] == 2'd2 && rs == 2'b10) || (imode[1:0] == 2'd3 && fall_m && wr_q));
    wire sube = (imode[7:6] == 2'd1), baja = (imode[7:6] == 2'd2);
    wire [7:0] npre = sube ? pre + 8'd1 : pre - 8'd1;
    wire salta = sube ? (pre & pmask) == pmask : (pre & pmask) == 8'd1;
    always @(posedge clk) begin
        ms <= {ms[0], m2}; rs <= {rs[0], ppu_rd_n}; as <= {as[0], ppu_a[12]};
        if (rst) begin
            imode <= 0; pre <= 0; count <= 0; ixor <= 0; en <= 0; pend <= 0;
        end else begin
            if (tick && (sube || baja)) begin
                pre <= (pre & ~pmask) | (npre & pmask);
                if (salta) begin
                    count <= sube ? count + 8'd1 : count - 8'd1;
                    if (en && count == (sube ? 8'hFF : 8'h00)) pend <= 1'b1;
                end
            end
            if (fall_m && rp_q) case (wa_q[4:0])
                5'd10: begin en <= wd_q[7]; pend <= 1'b0; end
                5'd11: imode <= wd_q;
                5'd12: pre <= wd_q;
                5'd13: count <= wd_q;
                5'd14: ixor <= wd_q;
                default: ;
            endcase
            else if (fall_m && wr_q && !ws_q && wa_q[14:12] == 3'd4) case (wa_q[2:0])
                3'd0: begin en <= wd_q[0]; if (!wd_q[0]) begin pend <= 0; pre <= 0; end end
                3'd1: imode <= wd_q;
                3'd2: begin en <= 0; pend <= 0; pre <= 0; end
                3'd3: en <= 1'b1;
                3'd4: pre <= wd_q ^ ixor;
                3'd5: count <= wd_q ^ ixor;
                3'd6: ixor <= wd_q;
                default: ;
            endcase
        end
    end
    assign irq = pend;
    assign sst = {8'd0, ixor, count, pre, imode, en, 5'd0, mirror, scratch, mul1, mul0, outer, mode,
                  ch7, ch6, ch5, ch4, ch3, ch2, ch1, ch0, 1'b0, pb3, 1'b0, pb2, 1'b0, pb1, 1'b0, pb0};
endmodule
