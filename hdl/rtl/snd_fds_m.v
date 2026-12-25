`timescale 1ns/1ps
// snd_fds_m.v — El sonido del FDS de snd_fds.v, muestra a muestra igual, para el 124.RBF (todos los chips a la vez).
// GPL-3.0-or-later.
//
// snd_fds.v hace cada ciclo de CPU de una vez, con las dos tablas en registros y un producto para cada cuenta: es lo que
// más ocupa del 124.RBF. Aquí las tablas van en dos bloques M4K y las cuentas se hacen por pasos en el dominio de clk,
// con un solo multiplicador: hay unos 28 ciclos de clk por ciclo de CPU y hacen falta 17. `out` y `gan` cambian unos
// 20 ciclos de clk después de la bajada de M2. Registros, reglas y redondeos: snd_fds.v. Sin las lecturas ($4040-$4092),
// que en el N8 de NES no llegan a la CPU.
module snd_fds_m (
    input  wire       clk,
    input  wire       m2,
    input  wire       rst,
    input  wire       wr,          // escritura en $4040-$40FF
    input  wire [7:0] a,
    input  wire [7:0] d,
    output reg  [5:0] out = 6'd0,
    output wire [5:0] gan
);
    // ---- el ciclo de CPU: en la bajada de M2 se guarda la escritura; el motor arranca con su paso a clk
    reg       c_t = 1'b0, c_wr = 1'b0, c_rst = 1'b1;
    reg [7:0] c_a = 8'd0, c_d = 8'd0;
    always @(negedge m2) begin c_t <= ~c_t; c_wr <= wr; c_a <= a; c_d <= d; c_rst <= rst; end
    reg [2:0] c_s = 3'd0;
    always @(posedge clk) c_s <= {c_s[1:0], c_t};
    wire ya = c_s[2] ^ c_s[1];

    // ---- estado (nombres de snd_fds.v)
    reg [5:0]  v_vel = 0, v_gan = 0, m_vel = 0, m_gan = 0;
    reg        v_off = 0, v_sube = 0, m_off = 0, m_sube = 0;
    reg [16:0] v_t = 0, m_t = 0;
    reg [11:0] frec = 0, m_frec = 0;
    reg [6:0]  cont = 0;
    reg        m_parado = 0, env_parada = 0, onda_parada = 0, escribe_onda = 0;
    reg [5:0]  m_pos = 0, o_pos = 0;
    reg [15:0] m_acc = 0, o_acc = 0;
    reg [1:0]  mvol = 0;
    reg [7:0]  general = 8'hE8;

    // ---- las tablas
    reg        o_we = 0, t_we = 0;
    reg  [5:0] t_wa = 0;
    wire [5:0] onda_q;
    wire [2:0] tmod_q;
    ram_sdp #(.A(6), .W(6)) ronda (.clk(clk), .we(o_we), .wa(c_a[5:0]), .wd(c_d[5:0]), .ra(o_pos), .q(onda_q));
    ram_sdp #(.A(6), .W(3)) rtmod (.clk(clk), .we(t_we), .wa(t_wa), .wd(c_d[2:0]), .ra(m_pos), .q(tmod_q));

    // ---- el multiplicador (con signo; el resultado, al ciclo siguiente)
    reg  signed [12:0] ma = 0;
    reg  signed [10:0] mb = 0;
    reg  signed [23:0] mp = 0;
    wire signed [23:0] mp_c = ma * mb;
    always @(posedge clk) mp <= mp_c;

    reg [4:0]  fsm = 0;
    reg        pide_v = 0, pide_m = 0;           // recargar los contadores de las envolventes con su periodo
    reg signed [9:0] u = 0;                       // desvío
    wire signed [13:0] t = mp[13:0];
    wire signed [9:0]  t4 = t[13:4];
    wire [5:0] g32 = (v_gan > 6'd32) ? 6'd32 : v_gan;
    wire [5:0] tv  = (mvol == 2'd0) ? 6'd36 : (mvol == 2'd1) ? 6'd24 : (mvol == 2'd2) ? 6'd17 : 6'd14;
    wire [16:0] suma_m = {1'b0, m_acc} + {5'd0, m_frec};
    wire signed [16:0] desv = {mp[22], mp[21:6]} + {16'd0, mp[5]};      // (redondeo: w[5:0] >= 32)
    wire signed [16:0] f_total = $signed({5'd0, frec}) + $signed({desv[15], desv[15:0]});
    wire [16:0] suma_o = {1'b0, o_acc} + {1'b0, f_reg[15:0]};
    reg  signed [16:0] f_reg = 0;
    reg signed [6:0] paso;
    always @* case (tmod_q)
        3'd1: paso = 7'sd1;   3'd2: paso = 7'sd2;   3'd3: paso = 7'sd4;
        3'd5: paso = -7'sd4;  3'd6: paso = -7'sd2;  3'd7: paso = -7'sd1;
        default: paso = 7'sd0;
    endcase

    always @(posedge clk) begin
        o_we <= 1'b0; t_we <= 1'b0;
        if (fsm != 5'd0) fsm <= fsm + 5'd1;
        case (fsm)
        5'd0: if (ya) fsm <= 5'd1;
        5'd1: if (c_rst) begin
                v_vel <= 0; v_gan <= 0; m_vel <= 0; m_gan <= 0; v_off <= 0; v_sube <= 0; m_off <= 0; m_sube <= 0;
                v_t <= 0; m_t <= 0; frec <= 0; m_frec <= 0; cont <= 0; m_parado <= 0; env_parada <= 0;
                onda_parada <= 0; escribe_onda <= 0; m_pos <= 0; o_pos <= 0; m_acc <= 0; o_acc <= 0; mvol <= 0;
                general <= 8'hE8; out <= 0; pide_v <= 0; pide_m <= 0; fsm <= 5'd0;
            end else if (c_wr) begin                                       // 1) la escritura del ciclo
                if (c_a[7:6] == 2'b01) o_we <= escribe_onda;
                else case (c_a)
                    8'h80: begin
                        v_vel <= c_d[5:0]; v_sube <= c_d[6]; v_off <= c_d[7]; pide_v <= 1'b1;
                        if (c_d[7]) v_gan <= c_d[5:0];
                    end
                    8'h82: frec[7:0] <= c_d;
                    8'h83: begin
                        env_parada <= c_d[6]; onda_parada <= c_d[7];
                        if (c_d[7]) o_pos <= 6'd0;
                        if (c_d[6]) begin pide_v <= 1'b1; pide_m <= 1'b1; end
                        frec[11:8] <= c_d[3:0];
                    end
                    8'h84: begin
                        m_vel <= c_d[5:0]; m_sube <= c_d[6]; m_off <= c_d[7]; pide_m <= 1'b1;
                        if (c_d[7]) m_gan <= c_d[5:0];
                    end
                    8'h85: cont <= c_d[6:0];
                    8'h86: m_frec[7:0] <= c_d;
                    8'h87: begin
                        m_frec[11:8] <= c_d[3:0]; m_parado <= c_d[7];
                        if (c_d[7]) m_acc <= 16'd0;
                    end
                    8'h88: if (m_parado) begin t_we <= 1'b1; t_wa <= m_pos; end
                    8'h89: begin mvol <= c_d[1:0]; escribe_onda <= c_d[7]; end
                    8'h8A: general <= c_d;
                    default: ;
                endcase
            end
        5'd2: begin
                if (t_we) begin t_we <= 1'b1; t_wa <= m_pos + 6'd1; m_pos <= m_pos + 6'd2; end
                ma <= {5'd0, general}; mb <= {4'd0, {1'b0, v_vel} + 7'd1};   // el periodo del volumen
            end
        5'd3: mb <= {4'd0, {1'b0, m_vel} + 7'd1};                            // y el del modulador
        5'd4: begin                                                         // (mp = periodo del volumen / 8)
                if (pide_v) v_t <= {mp[13:0], 3'b000};
                pide_v <= 1'b0;
            end
        5'd5: begin
                if (pide_m) m_t <= {mp[13:0], 3'b000};
                pide_m <= 1'b0;
                // 2) el reloj: las envolventes
                if (!onda_parada && !env_parada && !v_off && general != 8'd0 && v_t != 17'd0) begin
                    v_t <= v_t - 17'd1;
                    if (v_t == 17'd1) begin
                        pide_v <= 1'b1;
                        if (v_sube && v_gan < 6'd32) v_gan <= v_gan + 6'd1;
                        else if (!v_sube && v_gan != 6'd0) v_gan <= v_gan - 6'd1;
                    end
                end
                mb <= {4'd0, {1'b0, v_vel} + 7'd1};
            end
        5'd6: begin
                if (!onda_parada && !env_parada && !m_off && general != 8'd0 && m_t != 17'd0) begin
                    m_t <= m_t - 17'd1;
                    if (m_t == 17'd1) begin
                        pide_m <= 1'b1;
                        if (m_sube && m_gan < 6'd32) m_gan <= m_gan + 6'd1;
                        else if (!m_sube && m_gan != 6'd0) m_gan <= m_gan - 6'd1;
                    end
                end
                mb <= {4'd0, {1'b0, m_vel} + 7'd1};
            end
        5'd7: begin                                                         // (mp = periodo del volumen / 8)
                if (pide_v) v_t <= {mp[13:0], 3'b000};
                pide_v <= 1'b0;
                // el modulador (tmod_q = el paso m_pos)
                if (!m_parado && m_frec != 12'd0) begin
                    m_acc <= suma_m[15:0];
                    if (suma_m[16]) begin
                        cont  <= (tmod_q == 3'd4) ? 7'd0 : cont + paso;
                        m_pos <= m_pos + 6'd1;
                    end
                end
                ma <= {7'd0, onda_q}; mb <= {5'd0, g32};                      // la salida: onda x ganancia x volumen
            end
        5'd8: begin
                if (pide_m) m_t <= {mp[13:0], 3'b000};
                pide_m <= 1'b0;
                ma <= {{6{cont[6]}}, cont}; mb <= {5'd0, m_gan};              // el desvío: contador x ganancia
            end
        5'd9:  begin ma <= {2'd0, mp[10:0]}; mb <= {5'd0, tv}; end             // (mp = onda x ganancia)
        5'd10: begin                                                        // (mp = contador x ganancia)
                if (t[3:0] != 4'd0 && !t4[7]) u <= t4 + (cont[6] ? -10'sd1 : 10'sd2); else u <= t4;
            end
        5'd11: begin                                                        // (mp = onda x ganancia x volumen)
                ma <= {3'd0, mp[16:7]}; mb <= 11'sd911;
                if (u >= 10'sd192) u <= u - 10'sd256; else if (u < -10'sd64) u <= u + 10'sd256;
            end
        5'd12: begin ma <= {1'b0, frec}; mb <= {u[9], u}; end
        5'd13: if (!escribe_onda) out <= mp[18:13];
        5'd14: f_reg <= f_total;                                            // (mp = frecuencia x desvío)
        5'd15: begin
                if (!onda_parada && f_reg > 17'sd0) begin
                    o_acc <= suma_o[15:0];
                    if (suma_o[16]) o_pos <= o_pos + 6'd1;
                end
                fsm <= 5'd0;
            end
        default: fsm <= 5'd0;
        endcase
    end
    assign gan = onda_parada ? 6'd0 : v_gan;
endmodule
