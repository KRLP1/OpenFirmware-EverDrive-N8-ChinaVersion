`timescale 1ns/1ps
// mapper_coolboy.v — Mapper NES 2.0 268 (Coolboy / MINDKIDS / SMD132-SMD133 y similares: MMC3 con cuatro registros
// exteriores y una CHR-RAM de hasta 256 KiB). Implementación propia (clean room): el núcleo MMC3 es el de
// mapper_mmc3.v (registros de $8000-$FFFF, IRQ por A12 con a12_filter); los registros exteriores y su efecto sobre los
// bancos salen del comportamiento que Mesen2 da a este mapper (Core/NES/Mappers/Mmc3Variants/MMC3_Coolboy.h, solo leído).
//
// Registros exteriores X0-X3: cualquier escritura en $6000-$7FFF (submapper 1, MINDKIDS: en $5000-$5FFF; en el 111.RBF
// sin $5FF0-$5FFF, que es del OS), X[A1-A0] = dato, mientras no estén bloqueados (bloqueo = X3 con D7 = 1 y D4 = 0).
// Valen 0 al encender. Con el submapper 1, $6000-$7FFF solo es PRG-RAM (los multijuegos de armar de clusterrr.com
// escriben ahí sus registros al lanzar un juego).
//   PRG (8 KB, bancos de 8 bits en el MMC3; solo salen los 6 bajos, 512 KB):
//     máscara = {~X1D7, ~X0D6, 1111}; base = {X0D1-D0 en A5-A4, ...} (los bits altos de la base caen fuera de 512 KB)
//     X3 D4 = 0: banco = (base & ~máscara) | (banco MMC3 & máscara)
//     X3 D4 = 1: el banco MMC3 solo aporta A5-A4; A3-A0 = X3 D3-D1 (con X1 D1 = 1: D3-D2 y A14 de la dirección) | A13
//     X3 D6 = 1 con el modo PRG 1: las ventanas $A000 (si R7 >= $FE) y $E000 van al banco 0.
//   CHR (1 KB, 8 bits): X0 D7 = 1: el bit 7 sale de X0 D3 (si no, del banco MMC3)
//     X3 D4 = 0: banco MMC3 (con X3 D6 = 1: las ventanas 0-1 KB usan R0, las de 2 KB R1 y las otras dos el banco 0)
//     X3 D4 = 1: {bit 7, X2 D3-D0, ventana (A12-A10 de la PPU)}; con X3 D6 = 1 los bancos 1 y 3 de cada mitad pierden el bit 7.
// $6000-$7FFF también es PRG-RAM: se lee con $A001 D7 = 1 (en los submapper != 0 con batería, siempre) y se escribe con
// $A001 D7 = 1 (y D6 = 0 en el submapper 0), como Mesen2. Mesen2 solo tiene esa RAM si la cabecera la declara; el N8
// siempre tiene el chip y la FPGA no recibe el tamaño de RAM de la cabecera, solo el bit de batería (cfg[1]): con
// submapper != 0 y sin batería se da por hecho que no hay RAM (bus abierto). Sin eso Kira Kira Star Night DX (submapper
// 1, sin RAM), que prueba la RAM escribiendo $55/$AA en $6000 y leyéndolo, toma otro camino que en Mesen2. Con
// submapper 0 la RAM se ve siempre que el juego la active. En lo demás Mesen2 trata todos los submapper igual.

// Multijuego (111.RBF, parámetro MJ = 1; docs/multijuego.md): la PRG entera de hasta 32 MiB por trozos de 512 KiB. El
// banco de 8 KiB se calcula entero (12 bits, la fórmula de Mesen2) y prg_hi da el trozo de cada lectura (bits 11-6);
// prg_hi8000, el de $8000 con los registros del momento (la petición desde la RAM del lanzador). Los registros solo
// vuelven a cero con rst (en el 111, el RESET de vuelta al menú, no el modo OS) y mientras `congelar` (modo OS) no se
// escriben ni cuenta la IRQ: el OS carga un trozo y el juego sigue con los bancos que tenía. Con MJ = 0 todo es como antes.
//
// 122.RBF (MJ = 2): un MINDKIDS de 2 MiB casi vacío (Jim Power: usa las páginas de 8 KiB $00-$1F, $3C-$3F y $E0-$FF), entero en
// las memorias del cartucho, sin trozos ni paradas: $00-$1F y $E0-$FF en la SRAM PRG (sus 6 bits bajos) y $3C-$3F en los
// bancos 4-7 de la PRG-RAM, solo lectura; las demás páginas, que en la ROM son ceros, leen el banco 5 (la $3D, ceros).
module mapper_coolboy #(parameter MJ = 0) (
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
    input  wire [3:0]  submapper,   // NES 2.0 (reg 141): con != 0 sin batería no hay PRG-RAM; con batería se lee siempre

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
    // Save states (fase 6b). sst: 0-7 R0-R7; 8 {inversión CHR, modo PRG, $A001 D7-D6, IRQ activa, registro elegido}; 9 latch de IRQ;
    // 10 espejo; 12-15 X0-X3. Con `repon`, $5000-$500F reponen cada byte ($5009 recarga el contador), también con X3 bloqueado.
    input  wire        pausa,
    input  wire        repon,
    output wire [127:0] sst,
    input  wire        congelar,    // MJ: modo OS (ni escrituras ni IRQ)
    output wire [5:0]  prg_hi,      // MJ: trozo de 512 KiB de la lectura
    output wire [5:0]  prg_hi8000   // MJ: trozo de $8000
);

    // ---------------------------------------------------------------- registros (dominio M2)
    reg [2:0] sel;
    reg       prg_mode, chr_inv, mir_h;
    reg [7:0] r0, r1, r2, r3, r4, r5, r6, r7;
    reg [1:0] a001;                         // D7-D6 de $A001
    reg [7:0] irq_latch;
    reg       irq_en, reload_tgl;
    reg [7:0] x0, x1, x2, x3;
    initial begin
        sel = 0; prg_mode = 0; chr_inv = 0; mir_h = 0;
        r0 = 0; r1 = 2; r2 = 4; r3 = 5; r4 = 6; r5 = 7; r6 = 0; r7 = 1;
        a001 = 0; irq_latch = 0; irq_en = 0; reload_tgl = 0;
        x0 = 0; x1 = 0; x2 = 0; x3 = 0;
    end

    wire rom_wr = !romsel_n && !cpu_rw;
    wire sub1   = (submapper == 4'd1) || (MJ == 2);                                  // MINDKIDS: registros en $5000-$5FFF
    wire w6000  = romsel_n && !cpu_rw && (sub1 ? (cpu_a[14:12] == 3'b101 && !repon && !(MJ != 0 && cpu_a[11:4] == 8'hFF))
                                               : (cpu_a[14:13] == 2'b11));   // los registros exteriores
    wire [2:0] rs = {cpu_a[14:13], cpu_a[0]};

    wire quieto = (MJ != 0) && congelar;
    always @(negedge m2) begin
        if (rst) begin
            sel <= 0; prg_mode <= 0; chr_inv <= 0;
            mir_h <= !cfg[0];               // hasta que el juego escriba $A000: cabecera
            r0 <= 0; r1 <= 2; r2 <= 4; r3 <= 5; r4 <= 6; r5 <= 7; r6 <= 0; r7 <= 1;
            a001 <= 0; irq_latch <= 0; irq_en <= 0;
            x0 <= 0; x1 <= 0; x2 <= 0; x3 <= 0;
        end else if (!quieto) begin
            if (repon && romsel_n && !cpu_rw && cpu_a[14:12] == 3'b101) case (cpu_a[3:0])
                4'd0: r0 <= cpu_d; 4'd1: r1 <= cpu_d; 4'd2: r2 <= cpu_d; 4'd3: r3 <= cpu_d;
                4'd4: r4 <= cpu_d; 4'd5: r5 <= cpu_d; 4'd6: r6 <= cpu_d; 4'd7: r7 <= cpu_d;
                4'd8: {chr_inv, prg_mode, a001, irq_en, sel} <= cpu_d;
                4'd9: begin irq_latch <= cpu_d; reload_tgl <= ~reload_tgl; end
                4'd10: mir_h <= cpu_d[0];
                4'd12: x0 <= cpu_d; 4'd13: x1 <= cpu_d; 4'd14: x2 <= cpu_d; 4'd15: x3 <= cpu_d;
                default: ;
            endcase
            if (w6000 && (x3[7] == 1'b0 || x3[4] == 1'b1)) begin        // sin bloquear
                case (cpu_a[1:0])
                    2'd0: x0 <= cpu_d;
                    2'd1: x1 <= cpu_d;
                    2'd2: x2 <= cpu_d;
                    2'd3: x3 <= cpu_d;
                endcase
            end
            if (rom_wr) case (rs)
                3'b000: begin sel <= cpu_d[2:0]; prg_mode <= cpu_d[6]; chr_inv <= cpu_d[7]; end
                3'b001: case (sel)
                            3'd0: r0 <= {cpu_d[7:1], 1'b0};
                            3'd1: r1 <= {cpu_d[7:1], 1'b0};
                            3'd2: r2 <= cpu_d;
                            3'd3: r3 <= cpu_d;
                            3'd4: r4 <= cpu_d;
                            3'd5: r5 <= cpu_d;
                            3'd6: r6 <= cpu_d;
                            3'd7: r7 <= cpu_d;
                        endcase
                3'b010: mir_h <= cpu_d[0];
                3'b011: a001 <= cpu_d[7:6];
                3'b100: irq_latch <= cpu_d;
                3'b101: reload_tgl <= ~reload_tgl;
                3'b110: irq_en <= 1'b0;
                3'b111: irq_en <= 1'b1;
            endcase
        end
    end

    // ---------------------------------------------------------------- PRG
    // Banco MMC3 de 8 bits de la ventana ($FE y $FF = penúltimo y último)
    reg [7:0] praw;
    always @(*) begin
        case (cpu_a[14:13])
            2'd0: praw = prg_mode ? 8'hFE : r6;
            2'd1: praw = r7;
            2'd2: praw = prg_mode ? r6 : 8'hFE;
            2'd3: praw = 8'hFF;
        endcase
        if (x3[6] && prg_mode && ((cpu_a[14:13] == 2'd1 && r7[7:1] == 7'h7F) || cpu_a[14:13] == 2'd3))
            praw = 8'd0;
    end
    wire [1:0] pmask = {~x1[7], ~x0[6]};                   // máscara de A5-A4
    wire [1:0] ppar  = (x0[1:0] & ~pmask) | (praw[5:4] & pmask);   // base (X0 D1-D0) donde la máscara es 0
    wire [3:0] pe    = x1[1] ? {x3[3:2], cpu_a[14], 1'b0} : {x3[3:1], 1'b0};
    wire [5:0] bank8_512 = x3[4] ? {ppar, pe | {3'd0, cpu_a[13]}} : {ppar, praw[3:0]};

    // Multijuego: el banco entero (Mesen2, MMC3_Coolboy::SelectPrgPage). mask y base de 8 bits; banco de 12.
    wire [7:0]  mmask = ((8'h3F | (x1 & 8'h40) | {x1[5], 7'd0}) ^ {2'd0, x0[6], 4'd0}) ^ {2'd0, x1[7], 5'd0};
    wire [7:0]  mbase = {x0[5:4], x1[3:2], x1[4], x0[2:0]};
    // (todo lo que usa va en los argumentos: una función solo se recalcula cuando cambian ellos)
    function [11:0] pagina(input [7:0] p, input a14, input a13, input [7:0] bs, input [7:0] mk, input [3:1] e3,
                           input e3x, input e1);
        reg [7:0] m;
        reg [3:0] em;
        begin
            if (!e3x)
                pagina = ({bs, 4'd0} & ~{4'd0, mk}) | {4'd0, p & mk};
            else begin
                m  = mk & 8'hF0;
                em = e1 ? {e3[3:2], a14, 1'b0} : {e3[3:1], 1'b0};
                pagina = ({bs, 4'd0} & ~{4'd0, m}) | {4'd0, p & m} | {8'd0, em} | {11'd0, a13};
            end
        end
    endfunction
    // $8000 (ventana 0): el banco MMC3 de esa ventana con las mismas reglas que praw
    wire [7:0]  praw8000 = prg_mode ? 8'hFE : r6;
    wire [11:0] pag      = pagina(praw, cpu_a[14], cpu_a[13], mbase, mmask, x3[3:1], x3[4], x1[1]);
    wire [11:0] pag8000  = pagina(praw8000, 1'b0, 1'b0, mbase, mmask, x3[3:1], x3[4], x1[1]);
    assign prg_hi     = (MJ != 0) ? pag[11:6] : 6'd0;
    assign prg_hi8000 = (MJ != 0) ? pag8000[11:6] : 6'd0;
    wire [5:0] bank8 = (MJ != 0) ? pag[5:0] : bank8_512;

    wire win_6000 = romsel_n && (cpu_a[14:13] == 2'b11);
    wire has_ram  = (submapper == 4'd0) || cfg[1];             // cfg[1] = batería de la cabecera
    wire ram_rd   = has_ram && (a001[1] || submapper != 4'd0);
    wire ram_wr   = has_ram && a001[1] && ((submapper != 4'd0) || !a001[0]);
    // 122.RBF: la página que está en la PRG-RAM
    wire       jp_ram = (MJ == 2) && !romsel_n && (pag[7:5] != 3'b000) && (pag[7:5] != 3'b111);
    wire [1:0] jp_b   = (pag[7:2] == 6'h0F) ? pag[1:0] : 2'd1;
    assign prg_a      = romsel_n ? {6'd0, cpu_a[12:10]} : jp_ram ? {4'b0001, jp_b, cpu_a[12:10]} : {bank8, cpu_a[12:10]};
    assign prg_rom_en = !romsel_n && !jp_ram;
    assign prg_ram_en = m2 && ((win_6000 && (cpu_rw ? ram_rd : ram_wr)) || (jp_ram && cpu_rw));
    assign prg_wr     = !cpu_rw && prg_ram_en;

    // ---------------------------------------------------------------- CHR
    wire [2:0] slot = ppu_a[12:10] ^ {chr_inv, 2'b00};     // ventana lógica (modo CHR 0)
    reg  [7:0] cpage;
    always @(*) begin
        case (slot)
            3'd0: cpage = {r0[7:1], 1'b0};
            3'd1: cpage = {r0[7:1], 1'b1};
            3'd2: cpage = {r1[7:1], 1'b0};
            3'd3: cpage = {r1[7:1], 1'b1};
            3'd4: cpage = r2;
            3'd5: cpage = r3;
            3'd6: cpage = r4;
            3'd7: cpage = r5;
        endcase
        if (x3[6] && !slot[2]) begin
            if (x3[4]) begin
                if (slot[0]) cpage[7] = 1'b0;                       // ventanas 1 y 3: A17 -> 0 ($7F)
            end else case (slot[1:0])
                2'd0: cpage = r0;
                2'd2: cpage = r1;
                default: cpage = 8'd0;
            endcase
        end
    end
    wire cbit7 = x0[7] ? x0[3] : cpage[7];
    wire [7:0] cfinal = x3[4] ? {cbit7, x2[3:0], ppu_a[12:10]} : {cbit7, cpage[6:0]};

    assign chr_a     = {1'b0, cfinal};
    assign chr_en    = !ppu_a[13];
    assign chr_wr    = cfg[7] && !ppu_wr_n && !ppu_a[13];
    assign ciram_en  = ppu_a[13];
    assign ciram_a10 = mir_h ? ppu_a[11] : ppu_a[10];

    // ---------------------------------------------------------------- IRQ (dominio clk), como mapper_mmc3.v
    wire a12_clk, m2_fall;
    a12_filter #(.LOW_M2(4), .W(3)) flt (
        .clk(clk), .m2(m2), .a12(ppu_a[12] && !pausa), .a12_clk(a12_clk), .m2_fall(m2_fall));

    reg [2:0] rel_s  = 3'd0;
    reg [1:0] en_s   = 2'd0;
    reg [7:0] counter = 8'd0;
    reg       reload  = 1'b0;
    reg       pending = 1'b0;
    wire en_now = en_s[1];
    wire [7:0] next = (counter == 8'd0 || reload) ? irq_latch : counter - 8'd1;

    always @(posedge clk) begin
        rel_s <= {rel_s[1:0], reload_tgl};
        en_s  <= {en_s[0], irq_en};
        if (rst) begin
            counter <= 8'd0; reload <= 1'b0; pending <= 1'b0;
        end else begin
            if (rel_s[2] != rel_s[1]) begin counter <= 8'd0; reload <= 1'b1; end
            else if (a12_clk && !quieto) begin
                counter <= next;
                reload  <= 1'b0;
                if (next == 8'd0 && en_now) pending <= 1'b1;
            end
            if (!en_now) pending <= 1'b0;
        end
    end
    assign irq = pending;

    assign sst = {x3, x2, x1, x0, 8'd0, 7'd0, mir_h, irq_latch, chr_inv, prg_mode, a001, irq_en, sel, r7, r6, r5, r4, r3, r2, r1, r0};

endmodule
