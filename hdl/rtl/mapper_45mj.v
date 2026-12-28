`timescale 1ns/1ps
// mapper_45mj.v — Mapper 45 (GA23C: MMC3 con cuatro registros exteriores) para el multijuego por trozos (114.RBF;
// docs/multijuego.md). Implementación propia: el núcleo MMC3 es el de mapper_coolboy.v (registros de $8000-$FFFF e IRQ
// por A12 con a12_filter); los registros exteriores y su efecto sobre los bancos, los de mapper_mmc3.v (GRUPO 1, M45)
// con el banco de PRG entero de 8 bits y la regla de la máscara de CHR de FCEUX (R2 = 0: sin máscara).
//
// Registros exteriores R0-R3: escrituras sucesivas en $6000-$7FFF (R0, R1, R2, R3, R0...) mientras R3 D6 = 0; con
// R3 D6 = 1 quedan bloqueados y $6000-$7FFF es PRG-RAM (se escribe solo así y se lee siempre, como FCEUX).
// Al encender y con rst: R0 = R1 = R3 = 0, R2 = $0F y el siguiente es R0.
//   PRG (8 KiB): página = (banco MMC3 & ($3F ^ R3 D5-D0)) | R1   (8 bits: hasta 2 MiB)
//   CHR (1 KiB): página = (banco MMC3 & máscara) | R0, bit 8 = R2 D4 (el bit 9 y los de encima caen fuera de 512 KiB)
//                máscara = $FF >> (15 - R2 D3-D0) si R2 D3 = 1; $FF si R2 = 0 (FCEUX); 0 en lo demás.
//
// Multijuego: la PRG de más de 512 KiB por trozos de 512 KiB. prg_hi da el trozo de cada lectura (bits 7-6 de la
// página) y prg_hi8000, el de $8000 con los registros del momento (la petición desde la RAM del lanzador: el menú del
// multijuego salta a los juegos por JMP ($FFFC) desde la RAM, y esa lectura del vector es de datos). Los registros
// solo vuelven a su valor de encendido con rst (el RESET de vuelta al menú, no el modo OS) y mientras `congelar` (modo
// OS) no se escriben ni cuenta la IRQ: el OS carga un trozo y el juego sigue con los bancos que tenía.
module mapper_45mj (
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
    input  wire        congelar,    // modo OS (ni escrituras ni IRQ)
    output wire [5:0]  prg_hi,      // trozo de 512 KiB de la lectura
    output wire [5:0]  prg_hi8000   // trozo de $8000
);

    // ---------------------------------------------------------------- registros (dominio M2)
    reg [2:0] sel;
    reg       prg_mode, chr_inv, mir_h;
    reg [7:0] r0, r1, r2, r3, r4, r5, r6, r7;
    reg [7:0] irq_latch;
    reg       irq_en, reload_tgl;
    reg [7:0] x0, x1, x2, x3;
    reg [1:0] xi;                           // siguiente registro exterior
    initial begin
        sel = 0; prg_mode = 0; chr_inv = 0; mir_h = 0;
        r0 = 0; r1 = 2; r2 = 4; r3 = 5; r4 = 6; r5 = 7; r6 = 0; r7 = 1;
        irq_latch = 0; irq_en = 0; reload_tgl = 0;
        x0 = 0; x1 = 0; x2 = 8'h0F; x3 = 0; xi = 0;
    end

    wire rp = repon && romsel_n && !cpu_rw && (cpu_a[14:12] == 3'b101);      // save states: reponer
    assign sst = {8'd0, irq_latch, 6'd0, xi, irq_en, mir_h, chr_inv, prg_mode, 1'b0, sel, r7, r6, r5, r4, r3, r2, r1, r0, x3, x2, x1, x0};
    wire rom_wr  = !romsel_n && !cpu_rw;
    wire w6000   = romsel_n && !cpu_rw && (cpu_a[14:13] == 2'b11);      // $6000-$7FFF
    wire [2:0] rs = {cpu_a[14:13], cpu_a[0]};
    wire bloq    = x3[6];

    always @(negedge m2) begin
        if (rst) begin
            sel <= 0; prg_mode <= 0; chr_inv <= 0;
            mir_h <= !cfg[0];               // hasta que el juego escriba $A000: cabecera
            r0 <= 0; r1 <= 2; r2 <= 4; r3 <= 5; r4 <= 6; r5 <= 7; r6 <= 0; r7 <= 1;
            irq_latch <= 0; irq_en <= 0;
            x0 <= 0; x1 <= 0; x2 <= 8'h0F; x3 <= 0; xi <= 0;
        end else if (rp) begin
            case (cpu_a[3:0])
                4'd0: x0 <= cpu_d; 4'd1: x1 <= cpu_d; 4'd2: x2 <= cpu_d; 4'd3: x3 <= cpu_d;
                4'd4: r0 <= cpu_d; 4'd5: r1 <= cpu_d; 4'd6: r2 <= cpu_d; 4'd7: r3 <= cpu_d;
                4'd8: r4 <= cpu_d; 4'd9: r5 <= cpu_d; 4'd10: r6 <= cpu_d; 4'd11: r7 <= cpu_d;
                4'd12: {irq_en, mir_h, chr_inv, prg_mode, sel} <= {cpu_d[7:4], cpu_d[2:0]};
                4'd13: xi <= cpu_d[1:0];
                4'd14: begin irq_latch <= cpu_d; reload_tgl <= ~reload_tgl; end
                default: ;
            endcase
        end else if (!congelar) begin
            if (w6000 && !bloq) begin
                case (xi)
                    2'd0: x0 <= cpu_d;
                    2'd1: x1 <= cpu_d;
                    2'd2: x2 <= cpu_d;
                    2'd3: x3 <= cpu_d;
                endcase
                xi <= xi + 2'd1;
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
                3'b011: ;                   // $A001: la PRG-RAM la abre el bloqueo (R3 D6), como FCEUX
                3'b100: irq_latch <= cpu_d;
                3'b101: reload_tgl <= ~reload_tgl;
                3'b110: irq_en <= 1'b0;
                3'b111: irq_en <= 1'b1;
            endcase
        end
    end

    // ---------------------------------------------------------------- PRG
    reg [7:0] praw;                         // banco MMC3 de 8 bits de la ventana ($FE y $FF = penúltimo y último)
    always @(*) begin
        case (cpu_a[14:13])
            2'd0: praw = prg_mode ? 8'hFE : r6;
            2'd1: praw = r7;
            2'd2: praw = prg_mode ? r6 : 8'hFE;
            2'd3: praw = 8'hFF;
        endcase
    end
    wire [7:0] pmask    = {2'b00, 6'h3F ^ x3[5:0]};
    wire [7:0] pag      = (praw & pmask) | x1;
    wire [7:0] praw8000 = prg_mode ? 8'hFE : r6;
    wire [7:0] pag8000  = (praw8000 & pmask) | x1;
    assign prg_hi     = {4'd0, pag[7:6]};
    assign prg_hi8000 = {4'd0, pag8000[7:6]};

    wire win_6000 = romsel_n && (cpu_a[14:13] == 2'b11);
    assign prg_a      = romsel_n ? {6'd0, cpu_a[12:10]} : {pag[5:0], cpu_a[12:10]};
    assign prg_rom_en = !romsel_n;
    assign prg_ram_en = win_6000 && m2 && (cpu_rw || bloq);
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
    end
    wire [3:0] cn    = x2[3:0];
    wire [7:0] cmask = cn[3] ? (8'hFF >> (4'd15 - cn)) : (x2 == 8'd0) ? 8'hFF : 8'h00;
    wire [8:0] cfin  = {x2[4], (cpage & cmask) | x0};

    assign chr_a     = cfin;
    assign chr_en    = !ppu_a[13];
    assign chr_wr    = cfg[7] && !ppu_wr_n && !ppu_a[13];
    assign ciram_en  = ppu_a[13];
    assign ciram_a10 = mir_h ? ppu_a[11] : ppu_a[10];

    // ---------------------------------------------------------------- IRQ (dominio clk), como mapper_coolboy.v
    wire a12_clk, m2_fall;
    a12_filter #(.LOW_M2(4), .W(3)) flt (
        .clk(clk), .m2(m2), .a12(ppu_a[12]), .a12_clk(a12_clk), .m2_fall(m2_fall));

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
            else if (a12_clk && !congelar) begin
                counter <= next;
                reload  <= 1'b0;
                if (next == 8'd0 && en_now) pending <= 1'b1;
            end
            if (!en_now) pending <= 1'b0;
        end
    end
    assign irq = pending;

endmodule
