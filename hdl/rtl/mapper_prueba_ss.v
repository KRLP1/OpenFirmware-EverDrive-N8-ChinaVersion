`timescale 1ns/1ps
// mapper_prueba_ss.v — Mapper 239 de PRUEBA (fase 0 de los save states, docs/save-states-diseno.md). Solo va en el
// RBF de prueba 120 (macro N8_RBF_120). Implementación propia. GPL-3.0-or-later.
//
// Mide en la consola lo que los save states necesitan del hardware:
//   1. que la FPGA vea el mando: espía las lecturas de $4016 (bit 0 | bit 1) tras el strobe y las 8 primeras dan el
//      byte (A, B, Select, Start, Arriba, Abajo, Izquierda, Derecha del bit 7 al 0; 1 = pulsado);
//   2. que pueda desviar el vector NMI: con el gancho armado, la lectura de $FFFA/$FFFB devuelve otra dirección,
//      bien conduciendo el bus la FPGA («conducir»), bien leyendo esa página de la otra mitad de la PRG («página»);
//      el gancho se arma al escribir $5F10 o, con el bit 2, cuando el mando espiado coincide con $5F13;
//   3. que el CPLD pueda pasar al modo 11 (registros desbloqueados: SD) en mitad del juego y volver al 01 ($5F20).
// Además espía $2000 y las escrituras de la APU ($4000-$4017).
//
// PRG: 64 KiB. $8000-$FFFF = primera mitad (32 KiB); la segunda solo se ve en el gancho «página». CHR: 8 KiB.
// Escritura:  $5F10 modo del gancho (bit 0 conducir, bit 1 página, bit 2 esperar al mando; 0 = desarmar)
//             $5F11/$5F12 vector de «conducir» (bajo/alto)   $5F13 combinación del mando
//             $5F20 bit 0 = modo 11, bit 1 = modo 00 («espía de bus»: ¿deja ver el mando en la NES?),
//                   bit 3 = modo 00 solo en la fase alta de M2 de las escrituras de $4000-$4017 (23-12-2026: ¿así llega a
//                   la FPGA el dato de la APU en la NES? $5F0D = último $4003, $5F0E = escrituras de la APU),
//                   bit 2 = modo 00 solo en la fase alta de M2 de las lecturas de $4016 (como el 252.RBF del clon;
//                   n8_top.v lo aplica sin pasar por clk)
// Lectura ($5F00-$5F0F, la FPGA conduce: en $4200-$7FFF llega a la CPU):
//   $5F00 mando espiado   $5F01 último byte crudo de $4016   $5F02 lecturas de $4016   $5F03 ganchos hechos
//   $5F04 último $2000    $5F05 último $4003                 $5F06 escrituras de la APU
//   $5F07 bit 0 bios_off, bit 1 modo 11 pedido, bit 2 gancho armado, bit 3 esperando al mando   $5F08 = $A5
//   $5F09 posición de escritura del registro de M2 (0-127)
//   (desde el 21-12-2026: $5F02 = duración de M2 alto en ciclos de clk, $5F04-$5F07 = muestras de $4016 a ~80/160/240 ns
//   y OR de la fase alta; $5F0A = modos pedidos (bit 2 = 00 en $4016, bit 1 = 00, bit 0 = 11); lo de antes de $5F02 y
//   $5F04-$5F07 pasa a $5F0B lecturas de $4016, $5F0C $2000, $5F0D $4003, $5F0E escrituras APU, $5F0F estado)
// Registro de M2 (para medir los resets, p. ej. del kit Lava): cada tramo de M2 parado (sin flancos 128 ciclos de clk
// o más) o corriendo, al acabar, deja una entrada de 16 bits: bit 15 = 1 parado, bits 14-0 = duración en unidades de
// 8192 ciclos de clk (163,84 us; satura en 32767 = 5,4 s). 128 entradas en anillo, que el reset de la consola no borra.
// Lectura en $5E00-$5EFF: entrada = A7-A1, A0 = 0 byte bajo, 1 byte alto.

module mapper_prueba_ss (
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
    input  wire        bios_off,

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
    output wire        os_bus,      // 1 = pedir al CPLD el modo 11
    output wire        os_bus00,    // 1 = pedir al CPLD el modo 00
    output wire        os_bus00_4016, // 1 = modo 00 en las lecturas de $4016 (n8_top.v pone la condición del ciclo)
    output wire        os_bus00_apu  // 1 = modo 00 en las escrituras de $4000-$4017 (23-12-2026: ¿ve la FPGA la APU en la NES?)
);

    // ------------------------------------------------------------ decodificación (con /ROMSEL ya estable: M2 bajando)
    wire a_4016  = romsel_n && cpu_a == 15'h4016;
    wire a_apu   = romsel_n && cpu_a[14:5] == 10'b1000000000 && cpu_a[4:0] <= 5'h17;   // $4000-$4017
    wire a_2000  = romsel_n && cpu_a[14:13] == 2'b01 && cpu_a[2:0] == 3'd0;
    wire a_reg   = romsel_n && cpu_a[14:8] == 7'h5F;                                    // $5F00-$5FFF
    wire a_vec   = !romsel_n && cpu_a[14:1] == 14'h3FFD;                                // $FFFA/$FFFB

    reg [7:0] joy, crudo, n4016, ganchos, r2000, r4003, napu, combo, vec_lo, vec_hi;
    reg [7:0] sh;
    reg [3:0] nbit;
    reg       strobe, armado, esperar, modo_cond, modo_pag, pide11, pide00, siempre11, pide00l, pide00w;
    initial begin
        joy = 0; crudo = 0; n4016 = 0; ganchos = 0; r2000 = 0; r4003 = 0; napu = 0; combo = 8'h14;
        vec_lo = 0; vec_hi = 0; sh = 0; nbit = 0; strobe = 0; armado = 0; esperar = 0;
        modo_cond = 0; modo_pag = 0; pide11 = 0; pide00 = 0; siempre11 = 0; pide00l = 0; pide00w = 0;
    end

    always @(negedge m2) begin
        if (rst) begin
            joy <= 0; crudo <= 0; n4016 <= 0; ganchos <= 0; r2000 <= 0; r4003 <= 0; napu <= 0; combo <= 8'h14;
            vec_lo <= 0; vec_hi <= 0; sh <= 0; nbit <= 0; strobe <= 0; armado <= 0; esperar <= 0;
            modo_cond <= 0; modo_pag <= 0; pide11 <= 0; pide00 <= 0; siempre11 <= 0; pide00l <= 0; pide00w <= 0;
        end else begin
            // 1. mando
            if (a_4016 && !cpu_rw) begin
                strobe <= cpu_d[0];
                nbit   <= 4'd0;
            end else if (a_4016 && cpu_rw) begin
                crudo <= cpu_d;
                n4016 <= n4016 + 8'd1;
                if (!strobe && !nbit[3]) begin
                    sh   <= {sh[6:0], cpu_d[0] | cpu_d[1]};
                    nbit <= nbit + 4'd1;
                    if (nbit == 4'd7) begin
                        joy <= {sh[6:0], cpu_d[0] | cpu_d[1]};
                        if (esperar && {sh[6:0], cpu_d[0] | cpu_d[1]} == combo) begin
                            armado  <= 1'b1;
                            esperar <= 1'b0;
                        end
                    end
                end
            end
            // espías
            if (a_2000 && !cpu_rw) r2000 <= cpu_d;
            if (a_apu && !cpu_rw) begin
                napu <= napu + 8'd1;
                if (cpu_a[4:0] == 5'h03) r4003 <= cpu_d;
            end
            // registros
            if (a_reg && !cpu_rw) case (cpu_a[7:0])
                8'h10: begin
                    modo_cond <= cpu_d[0];
                    modo_pag  <= cpu_d[1];
                    esperar   <= cpu_d[2] && (cpu_d[1:0] != 2'b00);
                    armado    <= !cpu_d[2] && (cpu_d[1:0] != 2'b00);
                end
                8'h11: vec_lo <= cpu_d;
                8'h12: vec_hi <= cpu_d;
                8'h13: combo  <= cpu_d;
                8'h20: begin pide11 <= cpu_d[0]; pide00 <= cpu_d[1] && !cpu_d[0]; pide00l <= cpu_d[2]; pide00w <= cpu_d[3]; end
                8'h21: siempre11 <= cpu_d[0];      // el CPLD en 11 durante el juego (como los RBF del clon)
                default: ;
            endcase
            // 2. gancho: se desarma tras leer $FFFB
            if (a_vec && cpu_rw && cpu_a[0] && armado) begin
                armado  <= 1'b0;
                ganchos <= ganchos + 8'd1;
            end
        end
    end

    // ------------------------------------------------------------ registro de M2 (dominio de clk)
    reg [2:0]  m2s = 3'd0;
    reg [7:0]  r_idle = 8'd0;
    reg        r_st = 1'b0;            // estado del tramo en curso: 1 = parado
    reg [27:0] r_dur = 28'd0;
    reg [6:0]  r_wp = 7'd0;
    reg [15:0] r_mem [0:127];
    reg [15:0] r_q = 16'd0;
    wire       r_parado = r_idle[7];
    wire [14:0] r_uds = (r_dur[27:13] == 15'h7FFF || r_dur[27]) ? 15'h7FFF : r_dur[27:13];
    always @(posedge clk) begin
        m2s <= {m2s[1:0], m2};
        if (m2s[2] != m2s[1]) r_idle <= 8'd0;
        else if (!r_idle[7]) r_idle <= r_idle + 8'd1;
        if (r_parado != r_st) begin
            r_mem[r_wp] <= {r_st, r_uds};
            r_wp  <= r_wp + 7'd1;
            r_st  <= r_parado;
            r_dur <= 28'd0;
        end else if (r_dur != 28'hFFFFFFF)
            r_dur <= r_dur + 28'd1;
        r_q <= r_mem[cpu_a[7:1]];
    end
    wire lee_log = cpu_rw && romsel_n && cpu_a[14:8] == 7'h5E;

    // ------------------------------------------------------------ muestreo de $4016 con clk (21-12-2026)
    // En la NES la muestra en la bajada de M2 da el bus abierto ($40) sin el bit del mando. Aquí se toma el bus durante la
    // fase alta de M2 de cada lectura de $4016: a ~80, ~160 y ~240 ns de la subida (4, 8 y 12 ciclos de clk tras la
    // sincronización) y el OR de toda la fase alta; cada valor es el OR de las lecturas desde el último strobe. Más la
    // duración de la última fase alta de M2 (ciclos de clk).
    reg [7:0] t_cnt = 8'd0, t_alto = 8'd0;
    reg [7:0] s80 = 8'd0, s160 = 8'd0, s240 = 8'd0, s_or = 8'd0;
    reg       w_st = 1'b0;
    wire      t_lee  = romsel_n && cpu_a == 15'h4016 && cpu_rw;
    wire      t_esc  = romsel_n && cpu_a == 15'h4016 && !cpu_rw;
    always @(posedge clk) begin
        if (m2s[1] && !m2s[2]) t_cnt <= 8'd0;                      // subida de M2
        else if (m2s[1] && t_cnt != 8'hFF) t_cnt <= t_cnt + 8'd1;
        if (!m2s[1] && m2s[2]) t_alto <= t_cnt;                    // bajada: duración
        if (m2s[1] && t_esc) w_st <= 1'b1;                          // un strobe: se empieza de cero
        else if (m2s[1] && t_lee) begin
            if (w_st) begin s80 <= 8'd0; s160 <= 8'd0; s240 <= 8'd0; s_or <= 8'd0; w_st <= 1'b0; end
            else begin
                if (t_cnt == 8'd4)  s80  <= s80  | cpu_d;
                if (t_cnt == 8'd8)  s160 <= s160 | cpu_d;
                if (t_cnt == 8'd12) s240 <= s240 | cpu_d;
                s_or <= s_or | cpu_d;
            end
        end
    end

    // ------------------------------------------------------------ memoria (NROM de 32 KiB + gancho «página»)
    wire pagina = armado && modo_pag && a_vec;
    assign prg_a      = romsel_n ? {6'd0, cpu_a[12:10]} : {3'd0, pagina, cpu_a[14:10]};
    assign prg_rom_en = !romsel_n;
    assign prg_ram_en = romsel_n && cpu_a[14:13] == 2'b11 && m2;
    assign prg_wr     = !cpu_rw && prg_ram_en;

    assign chr_a      = {6'd0, ppu_a[12:10]};
    assign chr_en     = !ppu_a[13];
    assign chr_wr     = cfg[7] && !ppu_wr_n && !ppu_a[13];
    assign ciram_en   = ppu_a[13];
    assign ciram_a10  = cfg[0] ? ppu_a[10] : ppu_a[11];
    assign irq        = 1'b0;
    assign os_bus     = pide11 || siempre11;
    assign os_bus00   = pide00;
    assign os_bus00_4016 = pide00l;
    assign os_bus00_apu  = pide00w;

    // ------------------------------------------------------------ lecturas que conduce la FPGA
    reg [7:0] dato;
    always @(*) case (cpu_a[3:0])
        4'h0: dato = joy;
        4'h1: dato = crudo;
        4'h2: dato = t_alto;
        4'h3: dato = ganchos;
        4'h4: dato = s80;
        4'h5: dato = s160;
        4'h6: dato = s240;
        4'h7: dato = s_or;
        4'h8: dato = 8'hA5;
        4'h9: dato = {1'b0, r_wp};
        4'hA: dato = {4'd0, pide00w, pide00l, pide00, pide11 || siempre11};   // modos pedidos (bit 3 = 00 en las escrituras de la APU)
        4'hB: dato = n4016;             // (estaban en $5F02 y $5F04-$5F07 antes del muestreo con clk)
        4'hC: dato = r2000;
        4'hD: dato = r4003;
        4'hE: dato = napu;
        4'hF: dato = {4'd0, esperar, armado, pide11, bios_off};
        default: dato = 8'h00;
    endcase
    wire lee_reg  = cpu_rw && romsel_n && cpu_a[14:4] == 11'h5F0;
    wire conducir = cpu_rw && armado && modo_cond && a_vec;
    assign cpu_dout = conducir ? (cpu_a[0] ? vec_hi : vec_lo) : lee_log ? (cpu_a[0] ? r_q[15:8] : r_q[7:0]) : dato;
    assign cpu_doe  = (lee_reg || conducir || lee_log) ? 8'hFF : 8'h00;

endmodule
