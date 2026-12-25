`timescale 1ns/1ps
// vrc7_fm_m.v — vrc7_fm.v (YM2413/VRC7, 6 canales de 2 operadores) con el estado en bloques M4K en lugar de registros, para
// el 124.RBF, donde va con todos los demás chips de sonido. Da las mismas muestras que vrc7_fm.v (sim/tb_vrc7_m.v), en unos
// 300 ciclos de clk en lugar de 130 (hay unos 1000 por muestra). GPL-3.0-or-later.
//
// Qué cambia:
//   - la fase, la envolvente y el estado de los 12 operadores, las dos últimas salidas de los moduladores, los registros
//     de cada canal, los instrumentos (los del chip y el del usuario) y la cola de escrituras van en RAM; se trabaja con
//     una copia del canal en curso;
//   - lo que vrc7_fm.v recalcula solo cuando algo cambia (nivel, velocidades, forma) se recalcula en cada muestra: sale
//     lo mismo, porque solo depende de los registros y del estado, y no hay que guardarlo ni que avisar de los cambios;
//   - la tecla (kst) deja apuntado qué canales cambiaron desde la última muestra (kcam, kon) y el estado se cambia al
//     cargar cada operador.
//
module vrc7_fm_m (
    input  wire        clk,
    input  wire        rst,
    input  wire        wr,
    input  wire [7:0]  wreg,
    input  wire [7:0]  wdata,
    input  wire        tick,
    output reg  signed [15:0] sample = 16'sd0,
    output reg         valid = 1'b0
);
    localparam ATTACK = 3'd0, DECAY = 3'd1, SUSTAIN = 3'd2, RELEASE = 3'd3, DAMP = 3'd4;

    // ------------------------------------------------------------------ registros
    reg [7:0] test = 8'd0;
    reg [5:0] kst  = 6'd0;                      // tecla de cada canal
    reg [5:0] kcam = 6'd0, kon = 6'd0;          // cambió desde la última muestra / se pulsó
    reg [2:0] ch = 3'd0;
    reg       sl = 1'b0;                        // 0 modulador, 1 portadora
    // cola de escrituras (8), registros de cada canal, instrumentos, operadores y salidas de los moduladores
    reg  [2:0]  fw = 3'd0, fr = 3'd0;
    wire        push;
    wire [15:0] fq;
    ram_sdp #(.A(3), .W(16)) rfifo (.clk(clk), .we(push), .wa(fw), .wd({wreg, wdata}), .ra(fr), .q(fq));
    reg         w1 = 0, w2 = 0, w3 = 0, wp = 0;
    reg  [2:0]  wch = 3'd0;
    reg  [7:0]  wd = 8'd0;
    wire [7:0]  r10_q, r30_q;  wire [5:0] r20_q;
    ram_sdp #(.A(3), .W(8)) rr10 (.clk(clk), .we(w1), .wa(wch), .wd(wd), .ra(ch), .q(r10_q));
    ram_sdp #(.A(3), .W(6)) rr20 (.clk(clk), .we(w2), .wa(wch), .wd(wd[5:0]), .ra(ch), .q(r20_q));
    ram_sdp #(.A(3), .W(8)) rr30 (.clk(clk), .we(w3), .wa(wch), .wd(wd), .ra(ch), .q(r30_q));
    reg  [2:0]  pi = 3'd0;                      // byte del instrumento
    wire [7:0]  pq;
    vrc7_patch_ram rpat (.clk(clk), .we(wp), .wa(wch), .wd(wd), .ra({r30_q[7:4], pi}), .q(pq));
    reg         s_we = 0;
    reg  [3:0]  s_wa = 4'd0;
    reg  [28:0] s_wd = 29'd0;
    wire [28:0] sq;
    ram_sdp #(.A(4), .W(29)) rslot (.clk(clk), .we(s_we), .wa(s_wa), .wd(s_wd), .ra({ch, sl}), .q(sq));
    reg         o_we = 0;
    reg  [2:0]  o_wa = 3'd0;
    wire [27:0] oq;
    wire signed [13:0] o1c = oq[27:14], o0c = oq[13:0];                     // las dos últimas salidas del modulador
    reg  signed [13:0] o0c_r = 0;
    reg         o_we_ini = 0;
    reg  signed [13:0] o0n = 0;                                             // la nueva
    ram_sdp #(.A(3), .W(28)) rout (.clk(clk), .we(o_we), .wa(o_wa), .wd(o_we_ini ? 28'd0 : {o0c_r, o0n}), .ra(ch), .q(oq));

    // ------------------------------------------------------------------ LFOs and envelope counter
    reg [12:0] pmph  = 13'd0;
    reg [5:0]  amsub = 6'd0;
    reg [7:0]  amidx = 8'd0;
    reg [15:0] egcnt = 16'd0;
    wire [3:0] lfo_am;
    vrc7_am_rom u_am (.clk(clk), .a(amidx), .q(lfo_am));

    // ------------------------------------------------------------------ canal en curso
    reg [7:0] b0 = 0, b1 = 0, b2 = 0, b3 = 0, b4 = 0, b5 = 0, b6 = 0, b7 = 0;    // su instrumento
    wire [8:0] fnum = {r20_q[0], r10_q};
    wire [2:0] blk  = r20_q[3:1];
    // fields of the current slot
    wire [7:0] bs = sl ? b1 : b0;
    wire       f_am = bs[7], f_pm = bs[6], f_eg = bs[5], f_kr = bs[4];
    wire [3:0] f_ml = bs[3:0];
    wire [1:0] f_kl = sl ? b3[7:6] : b2[7:6];
    wire [5:0] f_tl = sl ? {r30_q[3:0], 2'b00} : b2[5:0];        // carrier: volume << 2
    wire       f_ws = sl ? b3[4] : b3[3];
    wire [2:0] m_fb = b3[2:0];
    wire [3:0] f_ar = sl ? b5[7:4] : b4[7:4], f_dr = sl ? b5[3:0] : b4[3:0];
    wire [3:0] f_sl = sl ? b7[7:4] : b6[7:4], f_rr = sl ? b7[3:0] : b6[3:0];
    wire       c_am = b1[7];

    wire [6:0] klp;
    vrc7_kl_rom u_kl (.clk(clk), .a({fnum[8:5], blk, f_kl}), .q(klp));

    function [4:0] ml_val;                      // frequency multiplier x2
        input [3:0] ml;
        case (ml)
            4'd0: ml_val = 1;   4'd1: ml_val = 2;   4'd2: ml_val = 4;   4'd3: ml_val = 6;
            4'd4: ml_val = 8;   4'd5: ml_val = 10;  4'd6: ml_val = 12;  4'd7: ml_val = 14;
            4'd8: ml_val = 16;  4'd9: ml_val = 18;  4'd10: ml_val = 20; 4'd11: ml_val = 20;
            4'd12: ml_val = 24; 4'd13: ml_val = 24; default: ml_val = 30;
        endcase
    endfunction
    function step_bit;                          // envelope step pattern [rate_l][i]
        input [1:0] l; input [2:0] i;
        case (l)
            2'd0: step_bit = i[0];
            2'd1: step_bit = i[0] | (i == 3'd4);
            2'd2: step_bit = i[0] | i[1];
            default: step_bit = (i != 3'd0);
        endcase
    endfunction
    function signed [3:0] pm_off;               // vibrato offset added to fnum*2
        input [2:0] row; input [2:0] col;
        reg [3:0] a;
        begin
            a = {2'b00, row[2:1]};
            case (col)
                3'd1, 3'd3: pm_off = a;
                3'd2:       pm_off = {1'b0, row};
                3'd5, 3'd7: pm_off = -a;
                3'd6:       pm_off = -{1'b0, row};
                default:    pm_off = 4'sd0;
            endcase
        end
    endfunction

    // ---- working copy of the current slot and its instrument fields
    reg [18:0] w_ph; reg [6:0] w_eo; reg [2:0] w_st; reg [3:0] w_rh, w_sh, w_rks; reg [1:0] w_rl;
    reg [7:0] w_tll; reg w_ws, w_reset; reg [18:0] w_inc;
    wire w_key = kst[ch], w_sus = sl & r20_q[5];
    reg q_pm, q_eg, q_kr, q_ws; reg [3:0] q_ml, q_ar, q_dr, q_sl, q_rr; reg [5:0] q_tl; reg [6:0] q_klp;
    reg [8:0] q_fnum; reg [2:0] q_blk;
    // the modulator's results, kept while the carrier is processed
    reg [6:0] m_eo; reg [2:0] m_st; reg [7:0] m_tll; reg m_ws;

    // ---- stage C: level and rates
    reg [3:0] c_rh, c_sh, c_rks; reg [1:0] c_rl; reg [7:0] c_tll;
    reg [3:0] prate; reg [4:0] rsum;
    always @(*) begin
        c_tll = {1'b0, q_tl, 1'b0} + {1'b0, q_klp};
        c_rks = q_kr ? {q_blk, q_fnum[8]} : {2'b00, q_blk[2:1]};
        if (!sl && !w_key) prate = 4'd0;
        else case (w_st)
            ATTACK:  prate = q_ar;
            DECAY:   prate = q_dr;
            SUSTAIN: prate = q_eg ? 4'd0 : q_rr;
            RELEASE: prate = w_sus ? 4'd5 : (q_eg ? q_rr : 4'd7);
            DAMP:    prate = 4'd12;
            default: prate = 4'd0;
        endcase
        rsum = {1'b0, prate} + {3'b000, c_rks[3:2]};
        c_rh = (rsum > 5'd15) ? 4'd15 : rsum[3:0];
        c_rl = c_rks[1:0];
        if (w_st == ATTACK) c_sh = (c_rh != 0 && c_rh < 12) ? (4'd13 - c_rh) : 4'd0;
        else                c_sh = (c_rh < 13) ? (4'd13 - c_rh) : 4'd0;
        if (prate == 4'd0) begin c_sh = 4'd0; c_rh = 4'd0; c_rl = 2'd0; end
    end

    // ---- phase increment (from the latched fields; the vibrato LFO is already advanced)
    reg signed [3:0] e_pm; reg [11:0] e_x; reg [21:0] e_inc;
    always @(*) begin
        e_pm = q_pm ? pm_off(q_fnum[8:6], pmph[12:10]) : 4'sd0;
        e_x = {2'b00, q_fnum, 1'b0} + {{8{e_pm[3]}}, e_pm};
        e_inc = (({10'd0, e_x} * {17'd0, ml_val(q_ml)}) << q_blk) >> 2;
    end

    // ---- stage E: envelope and state transitions (after the commit)
    reg [15:0] e_mask; reg [2:0] e_idx; reg [3:0] e_s; reg [7:0] e_v; reg [6:0] e_eo; reg [2:0] e_st;
    reg e_reset; reg [4:0] e_ars;
    always @(*) begin
        e_mask = (16'd1 << w_sh) - 16'd1;
        e_v = {1'b0, w_eo};
        e_s = 4'd0; e_idx = 3'd0;
        if (w_st == ATTACK) begin
            if (w_eo != 0 && w_rh != 0 && ((egcnt & e_mask & ~16'd3) == 16'd0)) begin
                e_idx = {egcnt[3:2], 1'b0};
                case (w_rh)
                    4'd12: e_s = 4'd4 - {3'b000, step_bit(w_rl, e_idx)};
                    4'd13: e_s = 4'd3 - {3'b000, step_bit(w_rl, e_idx)};
                    4'd14: e_s = 4'd2 - {3'b000, step_bit(w_rl, e_idx)};
                    4'd0, 4'd15: e_s = 4'd0;
                    default: e_s = step_bit(w_rl, egcnt[w_sh +: 3]) ? 4'd4 : 4'd0;
                endcase
                if (e_s != 0)
                    e_v = (e_v > ((e_v >> e_s) + 8'd1)) ? (e_v - (e_v >> e_s) - 8'd1) : 8'd0;
            end
        end else begin
            if (w_rh != 0 && ((egcnt & e_mask) == 16'd0)) begin
                case (w_rh)
                    4'd13: e_s = {3'b000, step_bit(w_rl, {egcnt[3:2], egcnt[0]})};
                    4'd14: e_s = {3'b000, step_bit(w_rl, {egcnt[3:2], 1'b0})} + 4'd1;
                    4'd15: e_s = 4'd2;
                    default: e_s = {3'b000, step_bit(w_rl, egcnt[w_sh +: 3])};
                endcase
                e_v = (e_v + {4'b0, e_s} > 8'd127) ? 8'd127 : (e_v + {4'b0, e_s});
            end
        end
        e_eo = e_v[6:0]; e_st = w_st; e_reset = 1'b0;
        e_ars = {1'b0, q_ar} + {3'b000, w_rks[3:2]};
        case (w_st)
            DAMP: if (e_eo >= 7'd123 && ((egcnt & e_mask) == 16'd0)) begin
                if (e_ars >= 5'd15) begin e_st = DECAY; e_eo = 7'd0; end
                else e_st = ATTACK;
                e_reset = sl;
            end
            ATTACK: if (e_eo == 7'd0) begin e_st = DECAY; end
            DECAY:  if (e_eo[6:3] == q_sl) begin e_st = SUSTAIN; end
            default: ;
        endcase
        if (test[0]) e_eo = 7'd0;
    end

    // ------------------------------------------------------------------ operator output
    reg  [7:0] sin_a = 8'd0;  wire [11:0] sin_q;
    reg  [7:0] exp_a = 8'd0;  wire [9:0]  exp_q;
    vrc7_sinrom u_sin (.clk(clk), .a(sin_a), .q(sin_q));
    vrc7_exprom u_exp (.clk(clk), .a(exp_a), .q(exp_q));

    reg [9:0]  pg_m, pg_c;            // phase outputs of this channel's slots
    reg [9:0]  wx;                    // wave index of the operator in flight
    reg        wws;
    reg [10:0] att;
    reg        mute;
    reg        hhalf;
    reg [15:0] hi;
    reg signed [15:0] acc = 16'sd0;

    function [10:0] attn;
        input [6:0] eov; input [7:0] tl; input [3:0] amv;
        reg [8:0] a;
        begin a = {2'b0, eov} + {1'b0, tl} + {5'b0, amv}; attn = (a > 9'd127) ? {7'd127, 4'd0} : {a[6:0], 4'd0}; end
    endfunction

    // linear operator output of the exponent lookup in flight
    wire [10:0] lt = {1'b0, exp_q} + 11'd1024;
    wire [10:0] lr = (hi[14:8] >= 7'd11) ? 11'd0 : (lt >> hi[14:8]);
    wire signed [13:0] lpos = $signed({2'b00, lr, 1'b0});
    wire signed [13:0] lout = mute ? 14'sd0 : (hi[15] ? (-lpos - 14'sd2) : lpos);
    // modulator feedback
    wire signed [14:0] fbsum = o1c + o0c;
    wire signed [14:0] fbsh  = fbsum >>> (4'd9 - {1'b0, m_fb});
    wire [9:0] fmv = (m_fb != 3'd0) ? fbsh[9:0] : 10'd0;
    wire signed [15:0] lout16 = lout;
    wire signed [15:0] chout = (-lout16) >>> 1;

    // ------------------------------------------------------------------ write queue
    reg [3:0]  fcount = 4'd0;
    reg        tick_pend = 1'b0;
    assign     push = wr && fcount != 4'd8;

    localparam S_IDLE = 5'd0, S_GLOB = 5'd1, S_COMMIT = 5'd2, S_ENV = 5'd3, S_O0 = 5'd4, S_O1 = 5'd5, S_O2 = 5'd6,
               S_O3 = 5'd7, S_O4 = 5'd8, S_NEXT = 5'd9, S_LOAD = 5'd10, S_PH = 5'd11, S_STORE = 5'd12, S_POP = 5'd13,
               S_INI = 5'd14, S_CH = 5'd15, S_PAT = 5'd16, S_KL = 5'd17, S_STO2 = 5'd18, S_KL2 = 5'd19, S_POP2 = 5'd20;
    reg [4:0] fsm = S_INI;
    reg [3:0] n = 4'd0;
    reg       pop;
    reg [7:0] r;
    wire [2:0] st_k = (sl && kcam[ch]) ? (kst[ch] ? DAMP : RELEASE) : (!sl && kon[ch]) ? DAMP : sq[2:0];

    always @(posedge clk) begin
        valid <= 1'b0;
        pop = 1'b0;
        w1 <= 1'b0; w2 <= 1'b0; w3 <= 1'b0; wp <= 1'b0; s_we <= 1'b0; o_we <= 1'b0; o_we_ini <= 1'b0;
        if (push) fw <= fw + 3'd1;
        if (tick) tick_pend <= 1'b1;
        if (rst) begin
            test <= 8'd0; kst <= 6'd0; kcam <= 6'd0; kon <= 6'd0;
            pmph <= 13'd0; amsub <= 6'd0; amidx <= 8'd0; egcnt <= 16'd0;
            fsm <= S_INI; n <= 4'd0; fw <= 3'd0; fr <= 3'd0; tick_pend <= 1'b0; sample <= 16'sd0;
        end else begin
            case (fsm)
            S_INI: begin                                              // todo a cero (16 pasos)
                wd <= 8'd0; wch <= n[2:0]; w1 <= 1'b1; w2 <= 1'b1; w3 <= 1'b1; wp <= 1'b1;
                s_we <= 1'b1; s_wa <= n; s_wd <= {19'd0, 7'd127, RELEASE};
                o_we <= 1'b1; o_we_ini <= 1'b1; o_wa <= n[2:0];
                n <= n + 4'd1;
                if (n == 4'd15) fsm <= S_IDLE;
            end
            S_IDLE:
                if (fcount != 4'd0) fsm <= S_POP;
                else if (tick_pend) begin
                    tick_pend <= tick;
                    fsm <= S_GLOB;
                end
            S_POP: fsm <= S_POP2;                                     // (la RAM de la cola: un ciclo más)
            S_POP2: begin
                pop = 1'b1;
                fr <= fr + 3'd1;
                r = fq[15:8];
                if ((r >= 8'h19 && r <= 8'h1f) || (r >= 8'h29 && r <= 8'h2f) || (r >= 8'h39 && r <= 8'h3f))
                    r = r - 8'd9;
                wd <= fq[7:0]; wch <= r[2:0];
                if (r <= 8'h07) wp <= 1'b1;
                else if (r == 8'h0f) test <= fq[7:0];
                else if (r >= 8'h10 && r <= 8'h15) w1 <= 1'b1;
                else if (r >= 8'h20 && r <= 8'h25) begin
                    w2 <= 1'b1;
                    if (fq[4] != kst[r[2:0]]) begin
                        kst[r[2:0]] <= fq[4]; kcam[r[2:0]] <= 1'b1;
                        if (fq[4]) kon[r[2:0]] <= 1'b1;
                    end
                end else if (r >= 8'h30 && r <= 8'h35) w3 <= 1'b1;
                fsm <= S_IDLE;
            end
            S_GLOB: begin
                if (test[1]) begin pmph <= 13'd0; amsub <= 6'd0; amidx <= 8'd0; end
                else if (test[3]) begin
                    pmph <= pmph + 13'd1024; amidx <= (amidx == 8'd209) ? 8'd0 : amidx + 8'd1;
                end else begin
                    pmph <= pmph + 13'd1;
                    amsub <= amsub + 6'd1;
                    if (amsub == 6'd63) amidx <= (amidx == 8'd209) ? 8'd0 : amidx + 8'd1;
                end
                egcnt <= egcnt + 16'd1;
                ch <= 3'd0; sl <= 1'b0; acc <= 16'sd0; n <= 4'd0; pi <= 3'd0;
                fsm <= S_CH;
            end
            S_CH: begin n <= n + 4'd1; if (n == 4'd1) begin n <= 4'd0; fsm <= S_PAT; end end    // los registros del canal
            S_PAT: begin                                              // y su instrumento, byte a byte (el dato, un ciclo después)
                pi <= pi + 3'd1; n <= n + 4'd1;
                {b0, b1, b2, b3, b4, b5, b6, b7} <= {b1, b2, b3, b4, b5, b6, b7, pq};
                if (n == 4'd8) begin n <= 4'd0; pi <= 3'd0; fsm <= S_KL; end
            end
            S_KL: fsm <= S_KL2;                                       // la ROM de la atenuación por tono y la del operador
            S_KL2: fsm <= S_LOAD;
            S_LOAD: begin
                w_ph <= sq[28:10]; w_eo <= sq[9:3]; w_st <= st_k;
                q_pm <= f_pm; q_eg <= f_eg; q_kr <= f_kr; q_ws <= f_ws; q_ml <= f_ml; q_ar <= f_ar;
                q_dr <= f_dr; q_sl <= f_sl; q_rr <= f_rr; q_tl <= f_tl; q_klp <= klp; q_fnum <= fnum; q_blk <= blk;
                fsm <= S_COMMIT;
            end
            S_COMMIT: begin
                w_rh <= c_rh; w_rl <= c_rl; w_sh <= c_sh; w_tll <= c_tll; w_rks <= c_rks; w_ws <= q_ws;
                w_inc <= e_inc[18:0];
                fsm <= S_ENV;
            end
            S_ENV: begin
                w_eo <= e_eo; w_st <= e_st; w_reset <= e_reset;
                fsm <= S_PH;
            end
            S_PH: begin
                w_ph <= ((w_reset || test[2]) ? 19'd0 : w_ph) + w_inc;
                fsm <= S_STORE;
            end
            S_STORE: begin
                s_we <= 1'b1; s_wa <= {ch, sl}; s_wd <= {w_ph, w_eo, w_st};
                if (sl) begin
                    pg_c <= w_ph[18:9]; sl <= 1'b0; kcam[ch] <= 1'b0; kon[ch] <= 1'b0;
                    fsm <= w_reset ? S_STO2 : S_O0;
                end else begin
                    pg_m <= w_ph[18:9]; m_eo <= w_eo; m_st <= w_st; m_tll <= w_tll; m_ws <= w_ws;
                    sl <= 1'b1; fsm <= S_KL;
                end
            end
            S_STO2: begin                                             // carrier start resets both phases
                s_we <= 1'b1; s_wa <= {ch, 1'b0}; s_wd <= {19'd0, m_eo, m_st};
                fsm <= S_O0;
            end
            S_O0: begin
                // wave index, attenuation, sine address (quarter-wave symmetry); w_* are still the carrier's
                wx  = sl ? (pg_c + o0n[9:0]) : (pg_m + fmv);
                att <= attn(sl ? w_eo : m_eo, sl ? w_tll : m_tll, (sl ? c_am : b0[7]) ? lfo_am : 4'd0);
                mute <= ((sl ? w_eo : m_eo) > 7'd123);
                sin_a <= wx[8] ? ~wx[7:0] : wx[7:0];
                hhalf <= (sl ? w_ws : m_ws) & wx[9];
                hi[15] <= wx[9] & ~(sl ? w_ws : m_ws);
                fsm <= S_O1;
            end
            S_O1: fsm <= S_O2;                                       // sine ROM latency
            S_O2: begin
                hi <= (hhalf ? 16'h0FFF : {hi[15], 3'b000, sin_q}) + {5'b0, att};
                exp_a <= ((hhalf ? 8'hFF : sin_q[7:0]) + att[7:0]) ^ 8'hFF;
                fsm <= S_O3;
            end
            S_O3: fsm <= S_O4;                                       // exponent ROM latency
            S_O4: begin
                if (!sl) begin
                    o0c_r <= o0c; o0n <= lout; o_we <= 1'b1; o_wa <= ch;
                    sl <= 1'b1; fsm <= S_O0;
                end else begin
                    acc <= acc + chout;
                    fsm <= S_NEXT;
                end
            end
            S_NEXT: begin
                sl <= 1'b0; n <= 4'd0;
                if (ch == 3'd5) begin sample <= acc; valid <= 1'b1; fsm <= S_IDLE; end
                else begin ch <= ch + 3'd1; fsm <= S_CH; end
            end
            default: fsm <= S_IDLE;
            endcase
            fcount <= fcount + (push ? 4'd1 : 4'd0) - (pop ? 4'd1 : 4'd0);
        end
        if (rst) fcount <= 4'd0;
    end
endmodule

// Los instrumentos: 16 x 8 bytes; el 0 es el del usuario (se escribe).
module vrc7_patch_ram (
    input wire clk, input wire we, input wire [2:0] wa, input wire [7:0] wd, input wire [6:0] ra, output reg [7:0] q
);
    (* ramstyle = "M4K" *) reg [7:0] m [0:127];
    integer i;
    initial begin
        q = 8'd0;
        m[0] = 8'd0; m[1] = 8'd0; m[2] = 8'd0; m[3] = 8'd0; m[4] = 8'd0; m[5] = 8'd0; m[6] = 8'd0; m[7] = 8'd0;
        m[8] = 8'd3; m[9] = 8'd33; m[10] = 8'd5; m[11] = 8'd6; m[12] = 8'd232; m[13] = 8'd129; m[14] = 8'd66; m[15] = 8'd39;
        m[16] = 8'd19; m[17] = 8'd65; m[18] = 8'd20; m[19] = 8'd13; m[20] = 8'd216; m[21] = 8'd246; m[22] = 8'd35; m[23] = 8'd18;
        m[24] = 8'd17; m[25] = 8'd17; m[26] = 8'd8; m[27] = 8'd8; m[28] = 8'd250; m[29] = 8'd178; m[30] = 8'd32; m[31] = 8'd18;
        m[32] = 8'd49; m[33] = 8'd97; m[34] = 8'd12; m[35] = 8'd7; m[36] = 8'd168; m[37] = 8'd100; m[38] = 8'd97; m[39] = 8'd39;
        m[40] = 8'd50; m[41] = 8'd33; m[42] = 8'd30; m[43] = 8'd6; m[44] = 8'd225; m[45] = 8'd118; m[46] = 8'd1; m[47] = 8'd40;
        m[48] = 8'd2; m[49] = 8'd1; m[50] = 8'd6; m[51] = 8'd0; m[52] = 8'd163; m[53] = 8'd226; m[54] = 8'd244; m[55] = 8'd244;
        m[56] = 8'd33; m[57] = 8'd97; m[58] = 8'd29; m[59] = 8'd7; m[60] = 8'd130; m[61] = 8'd129; m[62] = 8'd17; m[63] = 8'd7;
        m[64] = 8'd35; m[65] = 8'd33; m[66] = 8'd34; m[67] = 8'd23; m[68] = 8'd162; m[69] = 8'd114; m[70] = 8'd1; m[71] = 8'd23;
        m[72] = 8'd53; m[73] = 8'd17; m[74] = 8'd37; m[75] = 8'd0; m[76] = 8'd64; m[77] = 8'd115; m[78] = 8'd114; m[79] = 8'd1;
        m[80] = 8'd181; m[81] = 8'd1; m[82] = 8'd15; m[83] = 8'd15; m[84] = 8'd168; m[85] = 8'd165; m[86] = 8'd81; m[87] = 8'd2;
        m[88] = 8'd23; m[89] = 8'd193; m[90] = 8'd36; m[91] = 8'd7; m[92] = 8'd248; m[93] = 8'd248; m[94] = 8'd34; m[95] = 8'd18;
        m[96] = 8'd113; m[97] = 8'd35; m[98] = 8'd17; m[99] = 8'd6; m[100] = 8'd101; m[101] = 8'd116; m[102] = 8'd24; m[103] = 8'd22;
        m[104] = 8'd1; m[105] = 8'd2; m[106] = 8'd211; m[107] = 8'd5; m[108] = 8'd201; m[109] = 8'd149; m[110] = 8'd3; m[111] = 8'd2;
        m[112] = 8'd97; m[113] = 8'd99; m[114] = 8'd12; m[115] = 8'd0; m[116] = 8'd148; m[117] = 8'd192; m[118] = 8'd51; m[119] = 8'd246;
        m[120] = 8'd33; m[121] = 8'd114; m[122] = 8'd13; m[123] = 8'd0; m[124] = 8'd193; m[125] = 8'd213; m[126] = 8'd86; m[127] = 8'd6;
    end
    always @(posedge clk) begin
        if (we) m[{4'd0, wa}] <= wd;
        q <= m[ra];
    end
endmodule

// Las tablas de vrc7_tables.v que allí son lógica, en M4K (lectura síncrona).
module vrc7_am_rom (input wire clk, input wire [7:0] a, output reg [3:0] q);
    (* romstyle = "M4K" *) reg [3:0] m [0:255];
    initial begin
        q = 4'd0;
        m[0] = 4'd0; m[1] = 4'd0; m[2] = 4'd0; m[3] = 4'd0; m[4] = 4'd0; m[5] = 4'd0; m[6] = 4'd0; m[7] = 4'd0;
        m[8] = 4'd1; m[9] = 4'd1; m[10] = 4'd1; m[11] = 4'd1; m[12] = 4'd1; m[13] = 4'd1; m[14] = 4'd1; m[15] = 4'd1;
        m[16] = 4'd2; m[17] = 4'd2; m[18] = 4'd2; m[19] = 4'd2; m[20] = 4'd2; m[21] = 4'd2; m[22] = 4'd2; m[23] = 4'd2;
        m[24] = 4'd3; m[25] = 4'd3; m[26] = 4'd3; m[27] = 4'd3; m[28] = 4'd3; m[29] = 4'd3; m[30] = 4'd3; m[31] = 4'd3;
        m[32] = 4'd4; m[33] = 4'd4; m[34] = 4'd4; m[35] = 4'd4; m[36] = 4'd4; m[37] = 4'd4; m[38] = 4'd4; m[39] = 4'd4;
        m[40] = 4'd5; m[41] = 4'd5; m[42] = 4'd5; m[43] = 4'd5; m[44] = 4'd5; m[45] = 4'd5; m[46] = 4'd5; m[47] = 4'd5;
        m[48] = 4'd6; m[49] = 4'd6; m[50] = 4'd6; m[51] = 4'd6; m[52] = 4'd6; m[53] = 4'd6; m[54] = 4'd6; m[55] = 4'd6;
        m[56] = 4'd7; m[57] = 4'd7; m[58] = 4'd7; m[59] = 4'd7; m[60] = 4'd7; m[61] = 4'd7; m[62] = 4'd7; m[63] = 4'd7;
        m[64] = 4'd8; m[65] = 4'd8; m[66] = 4'd8; m[67] = 4'd8; m[68] = 4'd8; m[69] = 4'd8; m[70] = 4'd8; m[71] = 4'd8;
        m[72] = 4'd9; m[73] = 4'd9; m[74] = 4'd9; m[75] = 4'd9; m[76] = 4'd9; m[77] = 4'd9; m[78] = 4'd9; m[79] = 4'd9;
        m[80] = 4'd10; m[81] = 4'd10; m[82] = 4'd10; m[83] = 4'd10; m[84] = 4'd10; m[85] = 4'd10; m[86] = 4'd10; m[87] = 4'd10;
        m[88] = 4'd11; m[89] = 4'd11; m[90] = 4'd11; m[91] = 4'd11; m[92] = 4'd11; m[93] = 4'd11; m[94] = 4'd11; m[95] = 4'd11;
        m[96] = 4'd12; m[97] = 4'd12; m[98] = 4'd12; m[99] = 4'd12; m[100] = 4'd12; m[101] = 4'd12; m[102] = 4'd12; m[103] = 4'd12;
        m[104] = 4'd13; m[105] = 4'd13; m[106] = 4'd13; m[107] = 4'd12; m[108] = 4'd12; m[109] = 4'd12; m[110] = 4'd12; m[111] = 4'd12;
        m[112] = 4'd12; m[113] = 4'd12; m[114] = 4'd12; m[115] = 4'd11; m[116] = 4'd11; m[117] = 4'd11; m[118] = 4'd11; m[119] = 4'd11;
        m[120] = 4'd11; m[121] = 4'd11; m[122] = 4'd11; m[123] = 4'd10; m[124] = 4'd10; m[125] = 4'd10; m[126] = 4'd10; m[127] = 4'd10;
        m[128] = 4'd10; m[129] = 4'd10; m[130] = 4'd10; m[131] = 4'd9; m[132] = 4'd9; m[133] = 4'd9; m[134] = 4'd9; m[135] = 4'd9;
        m[136] = 4'd9; m[137] = 4'd9; m[138] = 4'd9; m[139] = 4'd8; m[140] = 4'd8; m[141] = 4'd8; m[142] = 4'd8; m[143] = 4'd8;
        m[144] = 4'd8; m[145] = 4'd8; m[146] = 4'd8; m[147] = 4'd7; m[148] = 4'd7; m[149] = 4'd7; m[150] = 4'd7; m[151] = 4'd7;
        m[152] = 4'd7; m[153] = 4'd7; m[154] = 4'd7; m[155] = 4'd6; m[156] = 4'd6; m[157] = 4'd6; m[158] = 4'd6; m[159] = 4'd6;
        m[160] = 4'd6; m[161] = 4'd6; m[162] = 4'd6; m[163] = 4'd5; m[164] = 4'd5; m[165] = 4'd5; m[166] = 4'd5; m[167] = 4'd5;
        m[168] = 4'd5; m[169] = 4'd5; m[170] = 4'd5; m[171] = 4'd4; m[172] = 4'd4; m[173] = 4'd4; m[174] = 4'd4; m[175] = 4'd4;
        m[176] = 4'd4; m[177] = 4'd4; m[178] = 4'd4; m[179] = 4'd3; m[180] = 4'd3; m[181] = 4'd3; m[182] = 4'd3; m[183] = 4'd3;
        m[184] = 4'd3; m[185] = 4'd3; m[186] = 4'd3; m[187] = 4'd2; m[188] = 4'd2; m[189] = 4'd2; m[190] = 4'd2; m[191] = 4'd2;
        m[192] = 4'd2; m[193] = 4'd2; m[194] = 4'd2; m[195] = 4'd1; m[196] = 4'd1; m[197] = 4'd1; m[198] = 4'd1; m[199] = 4'd1;
        m[200] = 4'd1; m[201] = 4'd1; m[202] = 4'd1; m[203] = 4'd0; m[204] = 4'd0; m[205] = 4'd0; m[206] = 4'd0; m[207] = 4'd0;
        m[208] = 4'd0; m[209] = 4'd0; m[210] = 4'd0; m[211] = 4'd0; m[212] = 4'd0; m[213] = 4'd0; m[214] = 4'd0; m[215] = 4'd0;
        m[216] = 4'd0; m[217] = 4'd0; m[218] = 4'd0; m[219] = 4'd0; m[220] = 4'd0; m[221] = 4'd0; m[222] = 4'd0; m[223] = 4'd0;
        m[224] = 4'd0; m[225] = 4'd0; m[226] = 4'd0; m[227] = 4'd0; m[228] = 4'd0; m[229] = 4'd0; m[230] = 4'd0; m[231] = 4'd0;
        m[232] = 4'd0; m[233] = 4'd0; m[234] = 4'd0; m[235] = 4'd0; m[236] = 4'd0; m[237] = 4'd0; m[238] = 4'd0; m[239] = 4'd0;
        m[240] = 4'd0; m[241] = 4'd0; m[242] = 4'd0; m[243] = 4'd0; m[244] = 4'd0; m[245] = 4'd0; m[246] = 4'd0; m[247] = 4'd0;
        m[248] = 4'd0; m[249] = 4'd0; m[250] = 4'd0; m[251] = 4'd0; m[252] = 4'd0; m[253] = 4'd0; m[254] = 4'd0; m[255] = 4'd0;
    end
    always @(posedge clk) q <= m[a];
endmodule
module vrc7_kl_rom (input wire clk, input wire [8:0] a, output reg [6:0] q);      // {fnum[8:5], bloque, KL}
    (* romstyle = "M4K" *) reg [6:0] m [0:511];
    initial begin
        q = 7'd0;
        m[0] = 7'd0; m[1] = 7'd0; m[2] = 7'd0; m[3] = 7'd0; m[4] = 7'd0; m[5] = 7'd0; m[6] = 7'd0; m[7] = 7'd0;
        m[8] = 7'd0; m[9] = 7'd0; m[10] = 7'd0; m[11] = 7'd0; m[12] = 7'd0; m[13] = 7'd0; m[14] = 7'd0; m[15] = 7'd0;
        m[16] = 7'd0; m[17] = 7'd0; m[18] = 7'd0; m[19] = 7'd0; m[20] = 7'd0; m[21] = 7'd0; m[22] = 7'd0; m[23] = 7'd0;
        m[24] = 7'd0; m[25] = 7'd0; m[26] = 7'd0; m[27] = 7'd0; m[28] = 7'd0; m[29] = 7'd0; m[30] = 7'd0; m[31] = 7'd0;
        m[32] = 7'd0; m[33] = 7'd0; m[34] = 7'd0; m[35] = 7'd0; m[36] = 7'd0; m[37] = 7'd0; m[38] = 7'd0; m[39] = 7'd0;
        m[40] = 7'd0; m[41] = 7'd0; m[42] = 7'd0; m[43] = 7'd0; m[44] = 7'd0; m[45] = 7'd0; m[46] = 7'd0; m[47] = 7'd0;
        m[48] = 7'd0; m[49] = 7'd0; m[50] = 7'd0; m[51] = 7'd0; m[52] = 7'd0; m[53] = 7'd2; m[54] = 7'd8; m[55] = 7'd16;
        m[56] = 7'd0; m[57] = 7'd8; m[58] = 7'd16; m[59] = 7'd32; m[60] = 7'd0; m[61] = 7'd10; m[62] = 7'd24; m[63] = 7'd48;
        m[64] = 7'd0; m[65] = 7'd0; m[66] = 7'd0; m[67] = 7'd0; m[68] = 7'd0; m[69] = 7'd0; m[70] = 7'd0; m[71] = 7'd0;
        m[72] = 7'd0; m[73] = 7'd0; m[74] = 7'd0; m[75] = 7'd0; m[76] = 7'd0; m[77] = 7'd0; m[78] = 7'd0; m[79] = 7'd0;
        m[80] = 7'd0; m[81] = 7'd2; m[82] = 7'd8; m[83] = 7'd16; m[84] = 7'd0; m[85] = 7'd8; m[86] = 7'd16; m[87] = 7'd32;
        m[88] = 7'd0; m[89] = 7'd10; m[90] = 7'd24; m[91] = 7'd48; m[92] = 7'd0; m[93] = 7'd16; m[94] = 7'd32; m[95] = 7'd64;
        m[96] = 7'd0; m[97] = 7'd0; m[98] = 7'd0; m[99] = 7'd0; m[100] = 7'd0; m[101] = 7'd0; m[102] = 7'd0; m[103] = 7'd0;
        m[104] = 7'd0; m[105] = 7'd0; m[106] = 7'd0; m[107] = 7'd0; m[108] = 7'd0; m[109] = 7'd0; m[110] = 7'd2; m[111] = 7'd8;
        m[112] = 7'd0; m[113] = 7'd5; m[114] = 7'd10; m[115] = 7'd24; m[116] = 7'd0; m[117] = 7'd8; m[118] = 7'd18; m[119] = 7'd40;
        m[120] = 7'd0; m[121] = 7'd13; m[122] = 7'd26; m[123] = 7'd56; m[124] = 7'd0; m[125] = 7'd16; m[126] = 7'd34; m[127] = 7'd72;
        m[128] = 7'd0; m[129] = 7'd0; m[130] = 7'd0; m[131] = 7'd0; m[132] = 7'd0; m[133] = 7'd0; m[134] = 7'd0; m[135] = 7'd0;
        m[136] = 7'd0; m[137] = 7'd0; m[138] = 7'd0; m[139] = 7'd0; m[140] = 7'd0; m[141] = 7'd2; m[142] = 7'd8; m[143] = 7'd16;
        m[144] = 7'd0; m[145] = 7'd8; m[146] = 7'd16; m[147] = 7'd32; m[148] = 7'd0; m[149] = 7'd10; m[150] = 7'd24; m[151] = 7'd48;
        m[152] = 7'd0; m[153] = 7'd16; m[154] = 7'd32; m[155] = 7'd64; m[156] = 7'd0; m[157] = 7'd18; m[158] = 7'd40; m[159] = 7'd80;
        m[160] = 7'd0; m[161] = 7'd0; m[162] = 7'd0; m[163] = 7'd0; m[164] = 7'd0; m[165] = 7'd0; m[166] = 7'd0; m[167] = 7'd0;
        m[168] = 7'd0; m[169] = 7'd0; m[170] = 7'd2; m[171] = 7'd5; m[172] = 7'd0; m[173] = 7'd5; m[174] = 7'd10; m[175] = 7'd21;
        m[176] = 7'd0; m[177] = 7'd8; m[178] = 7'd18; m[179] = 7'd37; m[180] = 7'd0; m[181] = 7'd13; m[182] = 7'd26; m[183] = 7'd53;
        m[184] = 7'd0; m[185] = 7'd16; m[186] = 7'd34; m[187] = 7'd69; m[188] = 7'd0; m[189] = 7'd21; m[190] = 7'd42; m[191] = 7'd85;
        m[192] = 7'd0; m[193] = 7'd0; m[194] = 7'd0; m[195] = 7'd0; m[196] = 7'd0; m[197] = 7'd0; m[198] = 7'd0; m[199] = 7'd0;
        m[200] = 7'd0; m[201] = 7'd0; m[202] = 7'd2; m[203] = 7'd8; m[204] = 7'd0; m[205] = 7'd5; m[206] = 7'd10; m[207] = 7'd24;
        m[208] = 7'd0; m[209] = 7'd8; m[210] = 7'd18; m[211] = 7'd40; m[212] = 7'd0; m[213] = 7'd13; m[214] = 7'd26; m[215] = 7'd56;
        m[216] = 7'd0; m[217] = 7'd16; m[218] = 7'd34; m[219] = 7'd72; m[220] = 7'd0; m[221] = 7'd21; m[222] = 7'd42; m[223] = 7'd88;
        m[224] = 7'd0; m[225] = 7'd0; m[226] = 7'd0; m[227] = 7'd0; m[228] = 7'd0; m[229] = 7'd0; m[230] = 7'd0; m[231] = 7'd0;
        m[232] = 7'd0; m[233] = 7'd2; m[234] = 7'd5; m[235] = 7'd13; m[236] = 7'd0; m[237] = 7'd5; m[238] = 7'd13; m[239] = 7'd29;
        m[240] = 7'd0; m[241] = 7'd10; m[242] = 7'd21; m[243] = 7'd45; m[244] = 7'd0; m[245] = 7'd13; m[246] = 7'd29; m[247] = 7'd61;
        m[248] = 7'd0; m[249] = 7'd18; m[250] = 7'd37; m[251] = 7'd77; m[252] = 7'd0; m[253] = 7'd21; m[254] = 7'd45; m[255] = 7'd93;
        m[256] = 7'd0; m[257] = 7'd0; m[258] = 7'd0; m[259] = 7'd0; m[260] = 7'd0; m[261] = 7'd0; m[262] = 7'd0; m[263] = 7'd0;
        m[264] = 7'd0; m[265] = 7'd2; m[266] = 7'd8; m[267] = 7'd16; m[268] = 7'd0; m[269] = 7'd8; m[270] = 7'd16; m[271] = 7'd32;
        m[272] = 7'd0; m[273] = 7'd10; m[274] = 7'd24; m[275] = 7'd48; m[276] = 7'd0; m[277] = 7'd16; m[278] = 7'd32; m[279] = 7'd64;
        m[280] = 7'd0; m[281] = 7'd18; m[282] = 7'd40; m[283] = 7'd80; m[284] = 7'd0; m[285] = 7'd24; m[286] = 7'd48; m[287] = 7'd96;
        m[288] = 7'd0; m[289] = 7'd0; m[290] = 7'd0; m[291] = 7'd0; m[292] = 7'd0; m[293] = 7'd0; m[294] = 7'd0; m[295] = 7'd2;
        m[296] = 7'd0; m[297] = 7'd2; m[298] = 7'd8; m[299] = 7'd18; m[300] = 7'd0; m[301] = 7'd8; m[302] = 7'd16; m[303] = 7'd34;
        m[304] = 7'd0; m[305] = 7'd10; m[306] = 7'd24; m[307] = 7'd50; m[308] = 7'd0; m[309] = 7'd16; m[310] = 7'd32; m[311] = 7'd66;
        m[312] = 7'd0; m[313] = 7'd18; m[314] = 7'd40; m[315] = 7'd82; m[316] = 7'd0; m[317] = 7'd24; m[318] = 7'd48; m[319] = 7'd98;
        m[320] = 7'd0; m[321] = 7'd0; m[322] = 7'd0; m[323] = 7'd0; m[324] = 7'd0; m[325] = 7'd0; m[326] = 7'd2; m[327] = 7'd5;
        m[328] = 7'd0; m[329] = 7'd5; m[330] = 7'd10; m[331] = 7'd21; m[332] = 7'd0; m[333] = 7'd8; m[334] = 7'd18; m[335] = 7'd37;
        m[336] = 7'd0; m[337] = 7'd13; m[338] = 7'd26; m[339] = 7'd53; m[340] = 7'd0; m[341] = 7'd16; m[342] = 7'd34; m[343] = 7'd69;
        m[344] = 7'd0; m[345] = 7'd21; m[346] = 7'd42; m[347] = 7'd85; m[348] = 7'd0; m[349] = 7'd24; m[350] = 7'd50; m[351] = 7'd101;
        m[352] = 7'd0; m[353] = 7'd0; m[354] = 7'd0; m[355] = 7'd0; m[356] = 7'd0; m[357] = 7'd0; m[358] = 7'd2; m[359] = 7'd8;
        m[360] = 7'd0; m[361] = 7'd5; m[362] = 7'd10; m[363] = 7'd24; m[364] = 7'd0; m[365] = 7'd8; m[366] = 7'd18; m[367] = 7'd40;
        m[368] = 7'd0; m[369] = 7'd13; m[370] = 7'd26; m[371] = 7'd56; m[372] = 7'd0; m[373] = 7'd16; m[374] = 7'd34; m[375] = 7'd72;
        m[376] = 7'd0; m[377] = 7'd21; m[378] = 7'd42; m[379] = 7'd88; m[380] = 7'd0; m[381] = 7'd24; m[382] = 7'd50; m[383] = 7'd104;
        m[384] = 7'd0; m[385] = 7'd0; m[386] = 7'd0; m[387] = 7'd0; m[388] = 7'd0; m[389] = 7'd0; m[390] = 7'd2; m[391] = 7'd8;
        m[392] = 7'd0; m[393] = 7'd5; m[394] = 7'd10; m[395] = 7'd24; m[396] = 7'd0; m[397] = 7'd8; m[398] = 7'd18; m[399] = 7'd40;
        m[400] = 7'd0; m[401] = 7'd13; m[402] = 7'd26; m[403] = 7'd56; m[404] = 7'd0; m[405] = 7'd16; m[406] = 7'd34; m[407] = 7'd72;
        m[408] = 7'd0; m[409] = 7'd21; m[410] = 7'd42; m[411] = 7'd88; m[412] = 7'd0; m[413] = 7'd24; m[414] = 7'd50; m[415] = 7'd104;
        m[416] = 7'd0; m[417] = 7'd0; m[418] = 7'd0; m[419] = 7'd0; m[420] = 7'd0; m[421] = 7'd2; m[422] = 7'd5; m[423] = 7'd10;
        m[424] = 7'd0; m[425] = 7'd5; m[426] = 7'd13; m[427] = 7'd26; m[428] = 7'd0; m[429] = 7'd10; m[430] = 7'd21; m[431] = 7'd42;
        m[432] = 7'd0; m[433] = 7'd13; m[434] = 7'd29; m[435] = 7'd58; m[436] = 7'd0; m[437] = 7'd18; m[438] = 7'd37; m[439] = 7'd74;
        m[440] = 7'd0; m[441] = 7'd21; m[442] = 7'd45; m[443] = 7'd90; m[444] = 7'd0; m[445] = 7'd26; m[446] = 7'd53; m[447] = 7'd106;
        m[448] = 7'd0; m[449] = 7'd0; m[450] = 7'd0; m[451] = 7'd0; m[452] = 7'd0; m[453] = 7'd2; m[454] = 7'd5; m[455] = 7'd13;
        m[456] = 7'd0; m[457] = 7'd5; m[458] = 7'd13; m[459] = 7'd29; m[460] = 7'd0; m[461] = 7'd10; m[462] = 7'd21; m[463] = 7'd45;
        m[464] = 7'd0; m[465] = 7'd13; m[466] = 7'd29; m[467] = 7'd61; m[468] = 7'd0; m[469] = 7'd18; m[470] = 7'd37; m[471] = 7'd77;
        m[472] = 7'd0; m[473] = 7'd21; m[474] = 7'd45; m[475] = 7'd93; m[476] = 7'd0; m[477] = 7'd26; m[478] = 7'd53; m[479] = 7'd109;
        m[480] = 7'd0; m[481] = 7'd0; m[482] = 7'd0; m[483] = 7'd0; m[484] = 7'd0; m[485] = 7'd2; m[486] = 7'd8; m[487] = 7'd16;
        m[488] = 7'd0; m[489] = 7'd8; m[490] = 7'd16; m[491] = 7'd32; m[492] = 7'd0; m[493] = 7'd10; m[494] = 7'd24; m[495] = 7'd48;
        m[496] = 7'd0; m[497] = 7'd16; m[498] = 7'd32; m[499] = 7'd64; m[500] = 7'd0; m[501] = 7'd18; m[502] = 7'd40; m[503] = 7'd80;
        m[504] = 7'd0; m[505] = 7'd24; m[506] = 7'd48; m[507] = 7'd96; m[508] = 7'd0; m[509] = 7'd26; m[510] = 7'd56; m[511] = 7'd112;
    end
    always @(posedge clk) q <= m[a];
endmodule
