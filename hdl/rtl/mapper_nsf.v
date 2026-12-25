`timescale 1ns/1ps
// mapper_nsf.v — Reproductor NSF con chips de sonido de expansión (107.RBF; con VRC7 = 1, 108.RBF; con FDS = 1,
// 109.RBF; con MULTI = 1, 124.RBF).
// GPL-3.0-or-later.
//
// Es el mapper 31 del reproductor (bancos de 4 KiB elegidos en $5FF8-$5FFF, PRG-RAM de 8 KiB en $6000, CHR-RAM)
// más los chips de sonido que declare el NSF. El OS pasa los chips en el registro 134 (cfg), en bits que el
// mapper 31 no usa:
//   cfg[2] VRC6   $9000-$9003, $A000-$A002, $B000-$B002                         (snd_vrc6.v)
//   cfg[4] MMC5   $5000-$5015 sonido, $5205/$5206 multiplicador, $5C00-$5FF5 ExRAM (snd_mmc5.v; la ExRAM va
//                 en la página 1 de la PRG-RAM)
//   cfg[5] N163   $4800 puerto de la RAM de sonido, $F800 dirección              (snd_n163.v)
//   cfg[6] 5B     $C000 selección, $E000 dato                                    (snd_5b.v)
// Un chip que el NSF no declara no ve ninguna escritura (así el $F800 del N163 no le llega al 5B, etc.).
// Para el reproductor (va con todos los NSF, tengan o no chips):
//   $5400-$57FF  1 KiB de RAM propia (página 0x2400 de la PRG-RAM): su núcleo vive ahí, así el NSF tiene para él
//                toda la RAM de la consola ($0000-$07FF), como manda el formato
//   $5800-$5803  (lectura) canales de los chips que suenan (encendido y con volumen; no un medidor):
//                $5800 D0-D2 VRC6 pulso 1, pulso 2, sierra; D3-D5 5B A, B, C; D6-D7 MMC5 pulso 1, pulso 2
//                $5801 D0 MMC5 PCM (último valor de $5011 distinto de 0)
//                $5802 N163: bit k = canal k; $5803 VRC7 (solo el 108.RBF): bit k = canal FM k
//   $5810-$583D  (lectura) nivel 0-3 de cada canal, para las barras (nsf_niveles.v; copia de los volúmenes):
//                $5810-$5814 la consola: pulso 1, pulso 2, triángulo, ruido, DMC
//                $5820-$5822 VRC6 (pulso 1, pulso 2, sierra), $5823-$5825 MMC5 (pulsos y PCM), $5826-$5828 5B (A B C)
//                $5830-$5837 N163 (canales 0-7), $5838-$583D VRC7 (canales FM 0-5; solo el 108.RBF)
//   $5804        (escritura) D0 = 1: silencio. La salida de los chips de expansión se queda en su nivel de reposo
//                (`reposo`: 0, o 512 con el N163 o el VRC7) sin tocar su estado: el reproductor lo
//                pone en la pausa (el $4015 solo calla la consola) y lo quita al seguir o al cambiar de pista, y la
//                música sigue donde estaba. Vale en los tres RBF (107, 108 y 109). Se borra con el reset.
// Mezcla: cada chip con la ganancia base de su juego (tabla de n8_top.v, paso 4) y se suman:
//   nivel = VRC6 x 339 + 5B x 537 + MMC5 x 760 [+ 512 x 256 + (N163 - 240) x 341], / 256, recortado a 0-1023.
// Con un solo chip suena igual que en su juego. El top lo saca con la fila 0 de ganancias (x1 en el paso 4).
//
// Con el parámetro VRC7 = 1 (108.RBF, mapper_nsf_vrc7.v) los cuatro chips de arriba no existen y el único chip es el
// VRC7 (vrc7_fm.v, el mismo del mapper 85), siempre encendido: el OS solo carga el 108 con los NSF que declaran el
// VRC7 y ningún otro chip, así que no hace falta bit en cfg.
//   $9010 índice de registro, $9030 dato (como en el NSF: A4 = 1 y A5 elige)
//   $5803        (lectura) canales FM 0-5 que suenan: bit k = tecla pulsada y volumen distinto de 15
//   $5838-$583D  (lectura) nivel 0-3 de los canales FM 0-5: 0 sin tecla; si no, 15 - volumen ($30-$35, D3-D0:
//                3 dB de atenuación por paso) en la escala de los otros chips. Como el resto, un medidor de los
//                registros: al soltar la tecla la barra baja aunque la nota siga sonando en su caída
// Salida: 512 + muestra / 16, recortada a 0-1023, como mapper_vrc7.v; el top le aplica la ganancia del VRC7.
//
// Con el parámetro FDS = 1 (109.RBF, mapper_nsf_fds.v) el único chip es el del FDS (snd_fds.v, el del 254.RBF), siempre
// encendido (sin $4023): el OS solo carga el 109 con los NSF que declaran el FDS. Como pide el formato, la memoria
// de $6000-$DFFF es RAM y hay dos bancos más:
//   $5FF6/$5FF7  bancos de 4 KiB de $6000 y $7000 (como los de $5FF8-$5FFF)
//   $6000-$FFFF  la SRAM PRG con los bancos de $5FF6-$5FFF; se escribe en $6000-$DFFF (el NSF del FDS escribe en
//                su propio código y datos: el OS guarda una copia limpia y el reproductor la repone en cada pista).
//                La PRG-RAM no se usa en $6000-$7FFF.
//   $4040-$408A  el sonido del FDS ($4040-$407F la onda); sus lecturas no llegan a la CPU en el N8 de NES
//   $583E        (lectura) nivel 0-3 del canal del FDS: la ganancia de la envolvente de volumen (0 con la onda parada)
// Salida: el nivel del FDS (0-63) x 16, como mapper_fds.v; el top le aplica la ganancia del FDS.
//
// Con el parámetro MULTI = 1 (124.RBF, mapper_nsf_multi.v) suenan a la vez los seis chips: VRC6, VRC7, FDS, MMC5, N163 y
// 5B. El OS lo carga con los NSF que usan varios chips y no caben en el 107. Los bits de cfg son los del 107; el FDS y el
// VRC7 están siempre encendidos (sin escrituras, callados). Para que quepan, el FDS (snd_fds_m.v) y el VRC7
// (vrc7_fm_m.v) guardan su estado en bloques M4K y la mezcla usa un solo multiplicador: suenan igual que en el 109 y el
// 108. Cada chip escucha solo sus direcciones exactas ($9000-$9003 no es $9010). La memoria es la del 107: $8000-$FFFF
// solo se lee y $6000-$7FFF es la PRG-RAM; con el FDS y otro chip a la vez, $9000-$BFFF serían a la vez RAM y registros,
// así que el driver de FamiTracker no escribe en su memoria. No hay $5FF6/$5FF7.
// Mezcla: cada chip con la ganancia de su juego x 1 (con seis chips no hay sitio para el volumen entero) sobre un reposo
// de 328; ver docs/reproductor-nsf.md.
module mapper_nsf #(parameter VRC7 = 0, parameter FDS = 0, parameter MULTI = 0) (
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
    input  wire [5:0]  chr_size,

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
    output wire [9:0]  snd
);
    localparam EXP = !VRC7 && !FDS;                                               // el 107 (y el 124): los cuatro chips
    wire e_vrc6 = EXP && cfg[2], e_mmc5 = EXP && cfg[4], e_n163 = EXP && cfg[5], e_5b = EXP && cfg[6];

    // ---------------------------------------------------------------- bancos ($5FF8-$5FFF) y multiplicador
    reg [7:0] bk [0:7];
    reg [7:0] bk67 [0:1];                                                       // $5FF6/$5FF7 (solo con FDS)
    reg [7:0] mul_a = 8'hFF, mul_b = 8'hFF;
    reg       mudo = 1'b0;                                                      // $5804 D0: silencio (la pausa)
    integer i;
    initial begin bk67[0] = 8'd0; bk67[1] = 8'd0; end
    initial begin for (i = 0; i < 8; i = i + 1) bk[i] = 8'd0; bk[3] = 8'hFF; bk[7] = 8'hFF; end
    wire rom_wr = !romsel_n && !cpu_rw;
    wire lo_wr  = romsel_n && !cpu_rw;
    always @(negedge m2) begin
        if (rst) begin
            for (i = 0; i < 8; i = i + 1) bk[i] <= 8'd0;
            bk[3] <= 8'hFF; bk[7] <= 8'hFF;              // el reproductor (banco 127) en $B000 y $F000
            mul_a <= 8'hFF; mul_b <= 8'hFF;
            bk67[0] <= 8'd0; bk67[1] <= 8'd0;
            mudo <= 1'b0;
        end else begin
            if (lo_wr && cpu_a == 15'h5804) mudo <= cpu_d[0];
            if (lo_wr && cpu_a[14:3] == 12'hBFF) bk[cpu_a[2:0]] <= cpu_d;            // $5FF8-$5FFF
            if (FDS && lo_wr && cpu_a[14:1] == 14'h2FFB) bk67[cpu_a[0]] <= cpu_d;     // $5FF6/$5FF7
            if (e_mmc5 && lo_wr && cpu_a == 15'h5205) mul_a <= cpu_d;
            if (e_mmc5 && lo_wr && cpu_a == 15'h5206) mul_b <= cpu_d;
        end
    end

    // ---------------------------------------------------------------- memoria
    wire win6  = romsel_n && cpu_a[14:13] == 2'b11;                               // $6000-$7FFF
    wire exram = e_mmc5 && romsel_n && cpu_a[14:10] == 5'b10111;                 // $5C00-$5FFF
    wire pram  = romsel_n && cpu_a[14:10] == 5'b10101;                           // $5400-$57FF: el reproductor
    // FDS: $6000-$7FFF de la SRAM PRG (con M2, como las demás zonas fuera de /ROMSEL) y se escribe en $6000-$DFFF
    // (el top deja escribir la SRAM PRG en el 109.RBF, como en el 254)
    wire w6f   = FDS && win6;
    wire fds_w = FDS && !cpu_rw && m2 && (win6 || (!romsel_n && cpu_a[14:13] != 2'b11));
    assign prg_rom_en = !romsel_n || (w6f && m2);
    assign prg_ram_en = ((win6 && !FDS) || exram || pram) && m2;
    assign prg_wr     = (prg_ram_en && !cpu_rw && !(exram && cpu_a[9:3] == 7'h7F)) || fds_w; // $5FF8-$5FFF: bancos
    assign prg_a      = !romsel_n ? {bk[cpu_a[14:12]][6:0], cpu_a[11:10]} :
                        w6f       ? {bk67[cpu_a[12]][6:0], cpu_a[11:10]} :
                        exram     ? 9'd8 :                                       // PRG-RAM 0x2000-0x23FF
                        pram      ? 9'd9 :                                       // PRG-RAM 0x2400-0x27FF
                                    {6'd0, cpu_a[12:10]};
    assign chr_a      = {6'd0, ppu_a[12:10]};
    assign chr_en     = !ppu_a[13];
    assign chr_wr     = cfg[7] && !ppu_wr_n && !ppu_a[13];
    assign ciram_en   = ppu_a[13];
    assign ciram_a10  = cfg[0] ? ppu_a[10] : ppu_a[11];
    assign irq        = 1'b0;

    // ---------------------------------------------------------------- chips de sonido
    wire [5:0] s_vrc6;
    wire [9:0] s_5b;
    wire [9:0] s_mmc5; wire [7:0] do_mmc5, doe_mmc5;
    wire [9:0] s_n163; wire [7:0] do_n163; wire doe_n163;
    wire [7:0] act_n163; wire [15:0] niv_n163;
    wire signed [11:0] fm12;                                                      // el VRC7 del 124 (muestra / 16)
    wire [9:0] s_fm; wire [5:0] act_fm; wire [11:0] niv_fm;
    wire [5:0] s_fds, gan_fds;
    generate if (FDS) begin : fds
    assign s_vrc6 = 6'd0; assign s_5b = 10'd0; assign s_mmc5 = 10'd0; assign do_mmc5 = 8'd0; assign doe_mmc5 = 8'd0;
    assign s_n163 = 10'd0; assign do_n163 = 8'd0; assign doe_n163 = 1'b0; assign act_n163 = 8'd0; assign niv_n163 = 16'd0;
    assign s_fm = 10'd512; assign act_fm = 6'd0; assign niv_fm = 12'd0; assign fm12 = 12'sd0;
    // como en mapper_fds.v, pero sin $4023: escrituras en $4040-$40FF
    wire [5:0] lee_fds;
    snd_fds sfd (.m2(m2), .rst(rst), .wr(!cpu_rw && romsel_n && cpu_a[14:8] == 7'h40 && cpu_a[7:6] != 2'b00),
                 .a(cpu_a[7:0]), .d(cpu_d), .out(s_fds), .lee(lee_fds), .gan(gan_fds), .pausa(1'b0),
                 .ss_v_gan(), .ss_m_gan(), .ss_m_pos(), .ss_cont(), .ss_onda(), .ss_tabla(), .ss_env());
    end else if (!VRC7) begin : exp
    // Con todos los chips a la vez cada uno solo escucha sus direcciones exactas: si no, el $9010 del VRC7 le llegaría al VRC6
    // ($9000) y el $F800 del N163 al 5B ($E000).
    wire exacta  = !MULTI || cpu_a[12:0] == 13'd0;
    wire exacta6 = !MULTI || cpu_a[11:2] == 10'd0;
    snd_vrc6 sv6 (.m2(m2), .rst(rst), .wr(e_vrc6 && rom_wr && exacta6), .page(cpu_a[14:12]), .r(cpu_a[1:0]), .d(cpu_d),
                  .out(s_vrc6));
    if (MULTI) begin : todos                                                     // y el FDS y el VRC7, siempre encendidos
        snd_fds_m sfd (.clk(clk), .m2(m2), .rst(rst), .wr(!cpu_rw && romsel_n && cpu_a[14:8] == 7'h40 && cpu_a[7:6] != 2'b00),
                       .a(cpu_a[7:0]), .d(cpu_d), .out(s_fds), .gan(gan_fds));
        nsf_vrc7 fm (.clk(clk), .m2(m2), .rst(rst), .wr(rom_wr && cpu_a[14:6] == 9'h040 && cpu_a[4:0] == 5'h10), .dato(cpu_a[5]),
                     .d(cpu_d), .fm(fm12), .act(act_fm), .niv(niv_fm));
    end else begin : solo_exp
        assign s_fds = 6'd0; assign gan_fds = 6'd0; assign fm12 = 12'sd0; assign act_fm = 6'd0; assign niv_fm = 12'd0;
    end
    snd_5b s5b (.clk(clk), .m2(m2), .rst(rst),
                .wr_sel(e_5b && rom_wr && cpu_a[14:13] == 2'd2 && exacta), .wr_dat(e_5b && rom_wr && cpu_a[14:13] == 2'd3 && exacta),
                .d(cpu_d), .out(s_5b));
    wire irq_mmc5;
    snd_mmc5 sm5 (.cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw || !e_mmc5), .m2(m2),
                  .rst(rst || !e_mmc5), .snd(s_mmc5), .cpu_dout(do_mmc5), .cpu_doe(doe_mmc5), .irq(irq_mmc5),
                  .pausa(1'b0), .ss_pcm(), .ss_suena());
    snd_n163 sn1 (.clk(clk), .m2(m2), .rst(rst), .en(e_n163), .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n),
                  .cpu_rw(cpu_rw), .snd(s_n163), .cpu_dout(do_n163), .cpu_doe(doe_n163), .act(act_n163), .niv(niv_n163));
    assign s_fm = 10'd512;
    end else begin : fm
    assign s_vrc6 = 6'd0; assign s_5b = 10'd0; assign s_mmc5 = 10'd0; assign do_mmc5 = 8'd0; assign doe_mmc5 = 8'd0;
    assign s_n163 = 10'd0; assign do_n163 = 8'd0; assign doe_n163 = 1'b0; assign act_n163 = 8'd0; assign niv_n163 = 16'd0;
    assign s_fds = 6'd0; assign gan_fds = 6'd0; assign fm12 = 12'sd0;
    // VRC7 (como mapper_vrc7.v): puerto y divisor de muestra en el dominio M2, pasados a clk con conmutadores
    // sincronizados; vrc7_fm encola las escrituras (8) y las aplica entre muestras.
    wire fm_port = rom_wr && cpu_a[14:12] == 3'd1 && cpu_a[4];                    // $9010 / $9030
    reg [7:0] fm_reg = 8'd0, fm_dat = 8'd0;
    reg       wr_t = 1'b0, tk_t = 1'b0;
    reg [5:0] div = 6'd0;
    reg [5:0] fkey = 6'd0;                                                        // copias para las barras
    reg [3:0] fvol [0:5];
    integer j;
    initial for (j = 0; j < 6; j = j + 1) fvol[j] = 4'd15;
    always @(negedge m2) begin
        if (rst) begin
            fm_reg <= 8'd0; div <= 6'd0; fkey <= 6'd0;
            for (j = 0; j < 6; j = j + 1) fvol[j] <= 4'd15;
        end else begin
            if (fm_port && !cpu_a[5]) fm_reg <= cpu_d;
            if (fm_port &&  cpu_a[5]) begin
                fm_dat <= cpu_d; wr_t <= ~wr_t;
                if (fm_reg[7:4] == 4'h2 && fm_reg[3:0] < 4'd6) fkey[fm_reg[2:0]] <= cpu_d[4];
                if (fm_reg[7:4] == 4'h3 && fm_reg[3:0] < 4'd6) fvol[fm_reg[2:0]] <= cpu_d[3:0];
            end
            if (div == 6'd35) begin div <= 6'd0; tk_t <= ~tk_t; end
            else div <= div + 6'd1;
        end
    end
    reg [2:0] wr_s = 3'd0, tk_s = 3'd0, rst_s = 3'b111;
    always @(posedge clk) begin
        wr_s <= {wr_s[1:0], wr_t}; tk_s <= {tk_s[1:0], tk_t}; rst_s <= {rst_s[1:0], rst};
    end
    wire signed [15:0] fm_out;
    vrc7_fm fmc (.clk(clk), .rst(rst_s[2]), .wr(wr_s[2] ^ wr_s[1]), .wreg(fm_reg), .wdata(fm_dat),
                 .tick(tk_s[2] ^ tk_s[1]), .sample(fm_out), .valid());
    wire signed [11:0] fm_sc = fm_out[15:4];                                      // (con signo, como en el 85)
    wire signed [12:0] fm_lv = 13'sd512 + fm_sc;
    assign s_fm = (fm_lv < 0) ? 10'd0 : (fm_lv > 13'sd1023) ? 10'd1023 : fm_lv[9:0];
    genvar g;
    for (g = 0; g < 6; g = g + 1) begin : can
        assign act_fm[g] = fkey[g] && fvol[g] != 4'd15;
        assign niv_fm[2*g+1:2*g] = fkey[g] ? nivel(~fvol[g]) : 2'd0;
    end
    end endgenerate

    // ---------------------------------------------------------------- niveles para las barras
    wire [1:0] n_p1, n_p2, n_tr, n_ns, n_dm, n_m1, n_m2, n_mp;
    nsf_niveles niv (.m2(m2), .rst(rst), .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw),
                     .e_mmc5(e_mmc5), .n_p1(n_p1), .n_p2(n_p2), .n_tr(n_tr), .n_ns(n_ns), .n_dm(n_dm),
                     .n_m1(n_m1), .n_m2(n_m2), .n_mp(n_mp));
    function [1:0] nivel(input [3:0] v);
        nivel = (v == 4'd0) ? 2'd0 : (v < 4'd6) ? 2'd1 : (v < 4'd11) ? 2'd2 : 2'd3;
    endfunction

    // ---------------------------------------------------------------- canales que suenan (copias de los registros)
    reg [3:0] v6v1 = 0, v6v2 = 0; reg [5:0] v6r = 0; reg [2:0] v6e = 0; reg v6h = 0;
    reg [3:0] b5sel = 0; reg [5:0] b5mix = 6'h3F; reg [4:0] b5v0 = 0, b5v1 = 0, b5v2 = 0;
    reg [4:0] m5c0 = 0, m5c1 = 0; reg [1:0] m5en = 0; reg m5pcm = 0;
    always @(negedge m2) begin
        if (rst) begin
            v6v1 <= 0; v6v2 <= 0; v6r <= 0; v6e <= 0; v6h <= 0;
            b5sel <= 0; b5mix <= 6'h3F; b5v0 <= 0; b5v1 <= 0; b5v2 <= 0;
            m5c0 <= 0; m5c1 <= 0; m5en <= 0; m5pcm <= 0;
        end else begin
            if (e_vrc6 && rom_wr && (!MULTI || cpu_a[11:2] == 10'd0)) case ({cpu_a[14:12], cpu_a[1:0]})
                5'b001_00: v6v1 <= cpu_d[3:0];
                5'b001_10: v6e[0] <= cpu_d[7];
                5'b001_11: v6h <= cpu_d[0];
                5'b010_00: v6v2 <= cpu_d[3:0];
                5'b010_10: v6e[1] <= cpu_d[7];
                5'b011_00: v6r <= cpu_d[5:0];
                5'b011_10: v6e[2] <= cpu_d[7];
                default: ;
            endcase
            if (e_5b && rom_wr && cpu_a[14:13] == 2'd2 && (!MULTI || cpu_a[12:0] == 13'd0)) b5sel <= cpu_d[3:0];
            if (e_5b && rom_wr && cpu_a[14:13] == 2'd3 && (!MULTI || cpu_a[12:0] == 13'd0)) case (b5sel)
                4'd7: b5mix <= cpu_d[5:0];
                4'd8: b5v0 <= cpu_d[4:0];
                4'd9: b5v1 <= cpu_d[4:0];
                4'd10: b5v2 <= cpu_d[4:0];
                default: ;
            endcase
            if (e_mmc5 && lo_wr && cpu_a == 15'h5000) m5c0 <= cpu_d[4:0];
            if (e_mmc5 && lo_wr && cpu_a == 15'h5004) m5c1 <= cpu_d[4:0];
            if (e_mmc5 && lo_wr && cpu_a == 15'h5015) m5en <= cpu_d[1:0];
            if (e_mmc5 && lo_wr && cpu_a == 15'h5011) m5pcm <= (cpu_d != 8'd0);
        end
    end
    // envolvente (D4 = 0 en el MMC5; D4 = 1 en el 5B): cuenta como encendido si el canal lo está
    wire [7:0] act0 = {
        e_mmc5 && m5en[1] && (!m5c1[4] || m5c1[3:0] != 0),
        e_mmc5 && m5en[0] && (!m5c0[4] || m5c0[3:0] != 0),
        e_5b && (!b5mix[2] || !b5mix[5]) && (b5v2 != 0),
        e_5b && (!b5mix[1] || !b5mix[4]) && (b5v1 != 0),
        e_5b && (!b5mix[0] || !b5mix[3]) && (b5v0 != 0),
        e_vrc6 && !v6h && v6e[2] && (v6r != 0),
        e_vrc6 && !v6h && v6e[1] && (v6v2 != 0),
        e_vrc6 && !v6h && v6e[0] && (v6v1 != 0) };
    // VRC6: sierra (acumulador de 6 bits) en 0-3 como el resto; 5B: D4 = envolvente, cuenta como el máximo
    wire [1:0] n_v1 = (e_vrc6 && !v6h && v6e[0]) ? nivel(v6v1) : 2'd0;
    wire [1:0] n_v2 = (e_vrc6 && !v6h && v6e[1]) ? nivel(v6v2) : 2'd0;
    wire [1:0] n_vs = (e_vrc6 && !v6h && v6e[2]) ? nivel(v6r[5:2]) : 2'd0;
    wire [1:0] n_sa = (e_5b && (!b5mix[0] || !b5mix[3])) ? (b5v0[4] ? 2'd3 : nivel(b5v0[3:0])) : 2'd0;
    wire [1:0] n_sb = (e_5b && (!b5mix[1] || !b5mix[4])) ? (b5v1[4] ? 2'd3 : nivel(b5v1[3:0])) : 2'd0;
    wire [1:0] n_sc = (e_5b && (!b5mix[2] || !b5mix[5])) ? (b5v2[4] ? 2'd3 : nivel(b5v2[3:0])) : 2'd0;
    wire r_niv = romsel_n && cpu_rw && cpu_a[14:6] == 9'h160 && cpu_a[5:4] != 2'd0;      // $5810-$583F
    reg [1:0] d_niv;
    always @* begin
        case (cpu_a[5:0])
            6'h10: d_niv = n_p1; 6'h11: d_niv = n_p2; 6'h12: d_niv = n_tr; 6'h13: d_niv = n_ns; 6'h14: d_niv = n_dm;
            6'h20: d_niv = n_v1; 6'h21: d_niv = n_v2; 6'h22: d_niv = n_vs;
            6'h23: d_niv = n_m1; 6'h24: d_niv = n_m2; 6'h25: d_niv = n_mp;
            6'h26: d_niv = n_sa; 6'h27: d_niv = n_sb; 6'h28: d_niv = n_sc;
            6'h30: d_niv = niv_n163[1:0];   6'h31: d_niv = niv_n163[3:2];   6'h32: d_niv = niv_n163[5:4];
            6'h33: d_niv = niv_n163[7:6];   6'h34: d_niv = niv_n163[9:8];   6'h35: d_niv = niv_n163[11:10];
            6'h36: d_niv = niv_n163[13:12]; 6'h37: d_niv = niv_n163[15:14];
            6'h38: d_niv = niv_fm[1:0];     6'h39: d_niv = niv_fm[3:2];     6'h3A: d_niv = niv_fm[5:4];
            6'h3B: d_niv = niv_fm[7:6];     6'h3C: d_niv = niv_fm[9:8];     6'h3D: d_niv = niv_fm[11:10];
            6'h3E: d_niv = nivel((gan_fds > 6'd30) ? 4'd15 : gan_fds[4:1]);   // ganancia 0-32 en 0-15
            default: d_niv = 2'd0;
        endcase
    end
    wire r_act = romsel_n && cpu_rw && cpu_a[14:2] == 13'h1600;                      // $5800-$5803
    // $5FF6-$5FFF (lectura): el valor de los bancos de 4 KiB. Lo usa el reproductor tras el INIT de
    // cada pista: los NSF del FDS cambian sus bancos en él (Kid Icarus, con su tabla de pares en $E070)
    // y el reproductor antes restauraba en la pantalla en vivo el banco de la cabecera: el EQ quedaba
    // muerto (cambiaba la firma) y PLAY acababa en otra banca y colgaba. Antes estos adresos leían la
    // PRG-RAM (basura): nadie los leía.
    // $5FF6/$5FF7 solo existen con el FDS (109.RBF): en el 107 y el 108 no se conducen.
    wire r_bk  = romsel_n && cpu_rw && (cpu_a[14:3] == 12'hBFF || (FDS && cpu_a[14:1] == 14'h2FFB));
    wire [7:0] d_bk  = (cpu_a[14:3] == 12'hBFF) ? bk[cpu_a[2:0]] : bk67[cpu_a[0]];
    wire [7:0] d_act = (cpu_a[1:0] == 2'd0) ? act0 : (cpu_a[1:0] == 2'd1) ? {7'd0, e_mmc5 && m5pcm} :
                       (cpu_a[1:0] == 2'd2) ? act_n163 : {2'd0, act_fm};

    reg  [9:0] mix = 10'd0;
    generate if (MULTI) begin : mezcla6
    // 124.RBF: los seis chips, uno por ciclo de clk con un solo multiplicador (una vuelta cada 8 ciclos)
    reg  [2:0] paso = 3'd0;
    reg signed [11:0] ma = 0; reg [9:0] mb = 0;
    reg signed [22:0] mp = 0;
    reg signed [23:0] suma = 0;
    wire signed [15:0] niv6 = suma[23:8];
    always @(posedge clk) begin
        paso <= paso + 3'd1;
        case (paso)
            3'd0: begin ma <= e_vrc6 ? $signed({3'b000, s_vrc6, 3'b000}) : 12'sd0; mb <= 10'd339; end
            3'd1: begin ma <= e_5b   ? $signed({2'b00, s_5b})   : 12'sd0;          mb <= 10'd537; end
            3'd2: begin ma <= e_mmc5 ? $signed({2'b00, s_mmc5}) : 12'sd0;          mb <= 10'd760; end
            3'd3: begin ma <= e_n163 ? $signed({2'b00, s_n163}) - 12'sd240 : 12'sd0; mb <= 10'd341; end
            3'd4: begin ma <= $signed({6'd0, s_fds});                              mb <= 10'd688; end
            3'd5: begin ma <= fm12;                                                mb <= 10'd547; end
            default: begin ma <= 12'sd0; end
        endcase
        mp <= ma * $signed({1'b0, mb});
        // (el producto del paso k está en mp en el k + 2; en el 1 acaba la vuelta anterior: el reposo y a empezar)
        if (paso == 3'd1) begin
            suma <= 24'sd83968;
            mix  <= (niv6 < 0) ? 10'd0 : (niv6 > 16'sd1023) ? 10'd1023 : niv6[9:0];
        end else suma <= suma + mp;
    end
    end else begin : mezcla4
    // mezcla (dominio clk, registrada; los niveles cambian con M2)
    wire signed [21:0] t_vrc6 = $signed({1'b0, s_vrc6, 3'b000}) * 22'sd339;
    wire signed [21:0] t_5b   = $signed({1'b0, s_5b}) * 22'sd537;
    wire signed [21:0] t_mmc5 = $signed({1'b0, s_mmc5}) * 22'sd760;
    wire signed [21:0] t_n163 = ($signed({1'b0, s_n163}) - 22'sd240) * 22'sd341 + 22'sd131072;                     // + 512 x 256
    // dos etapas (productos y suma) para que la mezcla no sea un camino largo a 50 MHz
    reg signed [21:0] p_vrc6 = 0, p_5b = 0, p_mmc5 = 0, p_n163 = 0;
    always @(posedge clk) begin
        p_vrc6 <= e_vrc6 ? t_vrc6 : 22'sd0;
        p_5b   <= e_5b ? t_5b : 22'sd0;
        p_mmc5 <= e_mmc5 ? t_mmc5 : 22'sd0;
        p_n163 <= e_n163 ? t_n163 : 22'sd0;
    end
    wire signed [21:0] t_sum  = p_vrc6 + p_5b + p_mmc5 + p_n163;
    wire signed [13:0] t_niv  = t_sum >>> 8;
    always @(posedge clk) mix <= (t_niv < 0) ? 10'd0 : (t_niv > 14'sd1023) ? 10'd1023 : t_niv[9:0];
    end endgenerate
    // el silencio de la pausa (dos registros: `mudo` cambia con M2): el nivel sin ningún canal sonando, para que
    // no haya salto al seguir; el N163 en reposo (240) da 512 en la mezcla, como el VRC7 (512 + 0 / 16)
    reg  [1:0] mudo_s = 2'b00;
    always @(posedge clk) mudo_s <= {mudo_s[0], mudo};
    wire [9:0] reposo = FDS ? 10'd0 : MULTI ? 10'd328 : (VRC7 || e_n163) ? 10'd512 : 10'd0;
    wire [9:0] salida = FDS ? {s_fds, 4'b0000} : VRC7 ? s_fm : mix;
    assign snd = mudo_s[1] ? reposo : salida;

    // ---------------------------------------------------------------- lecturas
    wire        r_mul  = e_mmc5 && romsel_n && cpu_rw && (cpu_a == 15'h5205 || cpu_a == 15'h5206);
    wire [15:0] prod   = mul_a * mul_b;
    assign cpu_dout = r_bk  ? d_bk :
                      r_niv ? {6'd0, d_niv} : r_act ? d_act : r_mul ? (cpu_a[0] ? prod[7:0] : prod[15:8]) : doe_n163 ? do_n163 : do_mmc5;
    assign cpu_doe  = (r_bk || r_niv || r_act) ? 8'hFF : r_mul ? 8'hFF : doe_n163 ? 8'hFF : (e_mmc5 ? doe_mmc5 : 8'h00);
endmodule
