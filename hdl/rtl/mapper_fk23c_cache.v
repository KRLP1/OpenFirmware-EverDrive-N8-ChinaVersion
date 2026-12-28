`timescale 1ns/1ps
// mapper_fk23c_cache.v — Mapper 176 (Waixing FK23C) con la caché de bancos (115.RBF), para ROM de más de 512 KiB de
// PRG (hasta 16 MiB), como el «Super Mario 160-in-1 Funny Time». Es mapper_fk23c.v (105.RBF) con:
//   - bancos de 8 KiB de 9 bits (4 MiB) y la caché del 113.RBF (mapper_bmc63.v): páginas de 16 KiB (banco >> 1) en 32
//     huecos de la SRAM PRG, tabla en una M4K de 256 x 8 que escribe el OS, c_miss / c_miss_a / c_req / bits de uso;
//   - submapper 3 (JX9003B, NESdev «INES Mapper 176»): registros $5xx0-$5xx7 por A2-A0 (A4 = 1); $5xx5 = bits altos
//     de la base PRG (A24-A21 → banco de 8 KiB << 8); $5xx6 = bits altos de la base CHR (no se usan: la CHR es RAM);
//     $5xx4 sin efecto; $5xx7 = $5xx3. En el modo 0 de PRG la máscara interna es de 8 bits (bancos $FE/$FF fijos al
//     encender), no de 6. Con otro submapper los registros y la base van como en mapper_fk23c.v;
//   - el modo OS (congelar) no cambia los registros; solo RESET (rst = map_reset) los vuelve al encendido.
//   - hasta 16 MiB (1.3.0.66, FK23CA: «23 plus 222-in-1»): la página de 16 KiB tiene 10 bits; la tabla va por los 8 bajos y
//     cada entrada lleva en los bits 6-5 el bloque de 4 MiB (A23-A22) de su página: si no es el de la ventana, falta. El OS
//     tiene en la caché un solo bloque a la vez. c_info = {1, bloque de c_req, 00, modo de PRG}: con el modo sabe la
//     ventana del juego (256 KiB >> (modo - 1), 16 y 32 KiB en los modos 3 y 4).
//   - CHR-ROM (1.3.0.69, el «6-in-1 Rockman»: 2 MiB + 512 KiB): hasta 512 KiB, entera en la SRAM CHR, y 8 KiB de CHR-RAM que
//     cada juego enciende ($5xx0 bit 5 o $A001). La SRAM es de 512 KiB: la RAM va en la última página de 8 KiB si la ROM no
//     llega ahí y, si la llena, en la 12, que en esa ROM está vacía ($FF). Un juego con RAM no usa la ROM, y al revés.
// La CHR (RAM) y la IRQ van como en mapper_fk23c.v. docs/cache-bancos.md.
module mapper_fk23c_cache (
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
    input  wire [3:0]  submapper,
    input  wire [5:0]  chr_size,       // CHR-ROM: páginas de 8 KiB - 1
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
    output wire        chr_raw,
    // save states: como en mapper_fk23c.v, más el byte 10 (prgmsb), que repone $5006
    input  wire        repon,
    output wire [127:0] sst,
    output wire        snd_we,
    output wire [7:0]  snd_i,
    // caché de bancos
    input  wire        congelar,       // modo OS: los registros no cambian
    input  wire [7:0]  c_wa, c_wd,     // escritura de la tabla (modo OS)
    input  wire        c_wtog,         // cambia en cada escritura de la tabla
    input  wire        c_clrtog,       // cambia para borrar los bits de uso
    output wire        c_miss,         // una ventana con su página fuera de la SRAM
    output wire        c_miss_a,       // la ventana de cpu_a (A14-A13) tiene su página fuera
    output wire [7:0]  c_req,          // esa página (de 16 KiB), los 8 bits bajos
    output wire [7:0]  c_info,         // {1, bloque de 4 MiB de esa página, 00, modo de PRG}
    output wire [7:0]  c_ref           // bits de uso: byte cpu_a[1:0] (huecos 0-31)
);
    // ---------------------------------------------------------------- registers (M2 fall)
    reg [2:0] prgmode;
    reg       outerchr, selchrram, mmc3chr, extmode, cnrom;
    reg [9:0] prgbase;
    reg [3:0] prgmsb;                  // submapper 3: $5xx5
    reg [7:0] chrbase;
    reg [1:0] cnromreg, mirr, wrambank;
    reg       raminchr, allowss, wramcfg, fkregs, wramwp, wramen;
    reg       invprg, invchr;
    reg [3:0] curreg;
    reg [7:0] r0, r1, r2, r3, r4, r5, r6, r7, r8, r9, r10, r11;
    reg [7:0] irq_latch;
    reg       irq_en, reload_tgl, ack_tgl;

    task defaults;
    begin
        prgmode <= 0; outerchr <= 0; selchrram <= 0; mmc3chr <= 1; extmode <= 0; cnrom <= 0;
        prgbase <= 0; prgmsb <= 0; chrbase <= 0; cnromreg <= 0; mirr <= 0; wrambank <= 0;
        raminchr <= 0; allowss <= 0; wramcfg <= 0; fkregs <= 0; wramwp <= 0; wramen <= 0;
        invprg <= 0; invchr <= 0; curreg <= 0; irq_latch <= 0; irq_en <= 0;
        r0 <= 8'h00; r1 <= 8'h02; r2 <= 8'h04; r3 <= 8'h05; r4 <= 8'h06; r5 <= 8'h07;
        r6 <= 8'h00; r7 <= 8'h01; r8 <= 8'hFE; r9 <= 8'hFF; r10 <= 8'hFF; r11 <= 8'hFF;
    end
    endtask

    initial begin
        prgmode = 0; outerchr = 0; selchrram = 0; mmc3chr = 1; extmode = 0; cnrom = 0;
        prgbase = 0; prgmsb = 0; chrbase = 0; cnromreg = 0; mirr = 0; wrambank = 0;
        raminchr = 0; allowss = 0; wramcfg = 0; fkregs = 0; wramwp = 0; wramen = 0;
        invprg = 0; invchr = 0; curreg = 0; irq_latch = 0; irq_en = 0; reload_tgl = 0; ack_tgl = 0;
        r0 = 8'h00; r1 = 8'h02; r2 = 8'h04; r3 = 8'h05; r4 = 8'h06; r5 = 8'h07;
        r6 = 8'h00; r7 = 8'h01; r8 = 8'hFE; r9 = 8'hFF; r10 = 8'hFF; r11 = 8'hFF;
    end

    wire [7:0] d     = cpu_d;
    wire       wr    = !cpu_rw;
    wire       in5   = romsel_n && cpu_a[14:12] == 3'b101;          // $5000-$5FFF
    wire       sub3  = (submapper == 4'd3);
    wire       cfgw  = wr && in5 && cpu_a[4] && (fkregs || !wramcfg) && !congelar; // FK23 config write
    wire       romw  = wr && !romsel_n && !congelar;                 // $8000-$FFFF
    // submapper 3: A2-A0; 4 y 6 no hacen nada aquí, 5 = prgmsb, 7 = 3
    wire       c_msb = sub3 && cpu_a[2:0] == 3'd5;
    wire       c_nop = sub3 && (cpu_a[2:0] == 3'd4 || cpu_a[2:0] == 3'd6);
    wire [3:0] wreg  = extmode ? curreg : {1'b0, curreg[2:0]};

    always @(negedge m2) begin
        if (rst) defaults;
        else if (repon && romsel_n) begin
            if (wr && in5) casez (cpu_a[4:0])
                5'h00: {cnrom, extmode, mmc3chr, selchrram, outerchr, prgmode} <= d;
                5'h01: prgbase[7:0] <= d;
                5'h02: chrbase <= d;
                5'h03: {prgbase[9:8], cnromreg, mirr, wrambank} <= d;
                5'h04: {invchr, invprg, curreg, irq_en} <= d[7:1];
                5'h05: begin {wramen, fkregs, wramcfg, allowss, raminchr} <= d[7:3]; wramwp <= d[6]; end
                5'h06: prgmsb <= d[3:0];
                5'h10: r0 <= d; 5'h11: r1 <= d; 5'h12: r2 <= d; 5'h13: r3 <= d; 5'h14: r4 <= d;  5'h15: r5 <= d;
                5'h16: r6 <= d; 5'h17: r7 <= d; 5'h18: r8 <= d; 5'h19: r9 <= d; 5'h1A: r10 <= d; 5'h1B: r11 <= d;
                5'h1E: begin irq_latch <= d; reload_tgl <= ~reload_tgl; ack_tgl <= ~ack_tgl; end
                default: ;
            endcase
        end else begin
            if (cfgw && c_msb) prgmsb <= d[3:0];
            if (cfgw && !c_msb && !c_nop) case (cpu_a[1:0])
                2'd0: begin
                    prgmode   <= d[2:0];
                    outerchr  <= d[4];
                    selchrram <= d[5];
                    mmc3chr   <= !d[6];
                    if (!sub3) prgbase <= (prgbase & ~10'h180) | {1'b0, d[7], d[3], 7'd0};
                end
                2'd1: prgbase <= (prgbase & ~10'h07F) | {3'd0, d[6:0]};
                2'd2: begin
                    if (!sub3) prgbase <= (prgbase & ~10'h200) | {d[6], 9'd0};
                    chrbase  <= d;
                    cnromreg <= 2'd0;
                end
                2'd3: begin extmode <= d[1]; cnrom <= d[6] | d[2]; end
            endcase
            if (romw) begin
                // CNROM latch on $8000-$9FFF and $C000-$FFFF (not $A000-$BFFF)
                if (cnrom && (cpu_a[14:13] == 2'b00 || cpu_a[14])) cnromreg <= d[1:0];
                case ({cpu_a[14:13], cpu_a[0]})
                    3'b000: begin invprg <= d[6]; invchr <= d[7]; curreg <= d[3:0]; end
                    3'b001: if (wreg < 4'd12) case (wreg)
                        4'd0: r0 <= d;  4'd1: r1 <= d;  4'd2: r2 <= d;   4'd3: r3 <= d;
                        4'd4: r4 <= d;  4'd5: r5 <= d;  4'd6: r6 <= d;   4'd7: r7 <= d;
                        4'd8: r8 <= d;  4'd9: r9 <= d;  4'd10: r10 <= d; default: r11 <= d;
                    endcase
                    3'b010: mirr <= d[1:0];
                    3'b011: begin
                        // with bit 5 clear only bits 7:6 are taken (the rest read as 0)
                        wrambank <= d[5] ? d[1:0] : 2'd0;
                        raminchr <= d[5] & d[2];
                        allowss  <= d[5] & d[3];
                        wramcfg  <= d[5];
                        fkregs   <= d[6];
                        wramwp   <= d[6];
                        wramen   <= d[7];
                    end
                    3'b100: irq_latch <= d;
                    3'b101: reload_tgl <= ~reload_tgl;
                    3'b110: begin irq_en <= 1'b0; ack_tgl <= ~ack_tgl; end
                    3'b111: irq_en <= 1'b1;
                endcase
            end
        end
    end

    // ---------------------------------------------------------------- PRG
    // banco de 8 KiB: 12 bits; la caché toma los 11 bajos (16 MiB)
    wire [11:0] pB   = sub3 ? {prgmsb, prgbase[6:0], 1'b0} : {prgbase, 1'b0};
    wire [7:0]  pim  = (sub3 && prgmode == 3'd0) ? 8'hFF : (8'h3f >> prgmode);   // máscara interna (modos 0-2)
    wire [11:0] pout = pB & ~{4'd0, pim};
    wire [11:0] L0 = extmode ? ({4'd0, r6} | pB) : ({4'd0, r6 & pim}    | pout);
    wire [11:0] L1 = extmode ? ({4'd0, r7} | pB) : ({4'd0, r7 & pim}    | pout);
    wire [11:0] L2 = extmode ? ({4'd0, r8} | pB) : ({4'd0, 8'hFE & pim} | pout);
    wire [11:0] L3 = extmode ? ({4'd0, r9} | pB) : ({4'd0, 8'hFF & pim} | pout);
    wire [11:0] b4 = pB & 12'hFFC;                       // modo 4: 32 KiB
    reg  [11:0] pc0, pc1, pc2, pc3;
    always @(*) begin
        case (prgmode)
            3'd3:    begin pc0 = pB;      pc1 = pB | 12'd1; pc2 = pB;      pc3 = pB | 12'd1; end
            3'd4:    begin pc0 = b4;      pc1 = b4 | 12'd1; pc2 = b4 | 12'd2; pc3 = b4 | 12'd3; end
            default: begin pc0 = invprg ? L2 : L0; pc1 = L1; pc2 = invprg ? L0 : L2; pc3 = L3; end
        endcase
    end
    // bancos lógicos de las cuatro ventanas (modos 5-7: se quedan los de antes). Al encender: 0, 1, $FE, $FF del modo 0
    // (submapper 3; con otro, $3E/$3F: el registro de 6 bits de mapper_fk23c.v)
    reg [10:0] ps0 = 11'h000, ps1 = 11'h001, ps2 = 11'h0FE, ps3 = 11'h0FF;
    always @(posedge clk)
        if (prgmode <= 3'd4) begin
            ps0 <= pc0[10:0]; ps1 <= pc1[10:0]; ps2 <= pc2[10:0]; ps3 <= pc3[10:0];
        end

    // ------------------------------------------------------------ caché (como mapper_bmc63.v)
    reg [7:0] tabla [0:255];
    integer k;
    initial for (k = 0; k < 256; k = k + 1) tabla[k] = 8'd0;
    reg [5:0] fis [0:3];               // banco físico de 8 KiB de cada ventana: {hueco, bit 0}
    reg [9:0] pag [0:3];
    reg [3:0] falta = 4'd0;
    reg [31:0] refs = 32'd0;
    initial for (k = 0; k < 4; k = k + 1) begin fis[k] = 6'd0; pag[k] = 10'd0; end
    reg [2:0] wt_s = 0, wl_s = 0;
    reg [1:0] idx = 0, idx_d = 0;
    reg [7:0] t_q = 0;
    reg [9:0] pa_d = 0;
    reg       lo_d = 0;
    reg [10:0] bn;
    always @(*) case (idx)
        2'd0: bn = ps0;
        2'd1: bn = ps1;
        2'd2: bn = ps2;
        default: bn = ps3;
    endcase
    wire t_ok = t_q[7] && (t_q[6:5] == pa_d[9:8]);
    always @(posedge clk) begin
        wt_s <= {wt_s[1:0], c_wtog};
        wl_s <= {wl_s[1:0], c_clrtog};
        if (wt_s[2] != wt_s[1]) tabla[c_wa] <= c_wd;
        t_q   <= tabla[bn[8:1]];
        pa_d  <= bn[10:1];
        lo_d  <= bn[0];
        idx_d <= idx;
        idx   <= idx + 2'd1;
        falta[idx_d] <= !t_ok;
        pag[idx_d]   <= pa_d;
        if (t_ok) fis[idx_d] <= {t_q[4:0], lo_d};
        if (wl_s[2] != wl_s[1]) refs <= 32'd0;
        else if (t_ok) refs[t_q[4:0]] <= 1'b1;
    end
    assign c_miss   = |falta;
    assign c_miss_a = falta[cpu_a[14:13]];
    wire [9:0] pide = falta[0] ? pag[0] : falta[1] ? pag[1] : falta[2] ? pag[2] : pag[3];
    assign c_req    = pide[7:0];
    assign c_info   = {1'b1, pide[9:8], 2'b00, prgmode};
    assign c_ref    = refs[{cpu_a[1:0], 3'b000} +: 8];
    wire [5:0] pbank = fis[cpu_a[14:13]];

    // WRAM
    wire win6  = romsel_n && cpu_a[14:13] == 2'b11;                        // $6000-$7FFF
    wire win45 = romsel_n && cpu_a[14:13] == 2'b10 && cpu_a[12:5] != 8'd0; // $4020-$5FFF
    wire [1:0] rbank = win6 ? (wramcfg ? wrambank : 2'd0) : (wrambank + 2'd1);
    wire ram_sel = (win6 && (wramcfg || wramen)) || (win45 && wramcfg);
    // writes: $6000 honours the protect bit only without the config; $5xxx is a register
    // (not RAM) while the FK registers are enabled
    wire ram_wok = win6 ? (wramcfg || !wramwp) : !(cpu_a[12] && fkregs);
    assign prg_ram_en = m2 && ram_sel && (cpu_rw || ram_wok);
    assign prg_wr     = prg_ram_en && !cpu_rw;
    assign prg_a      = (romsel_n) ? {4'd0, rbank, cpu_a[12:10]} : {pbank, cpu_a[12:10]};
    assign prg_rom_en = !romsel_n;

    // ---------------------------------------------------------------- CHR
    wire [2:0]  cL   = ppu_a[12:10] ^ (invchr ? 3'd4 : 3'd0);
    wire [10:0] cB   = {chrbase, 3'd0};
    wire [7:0]  cim  = outerchr ? 8'h7f : 8'hff;
    wire [1:0]  cnin = cnrom ? (outerchr ? 2'd1 : 2'd3) : 2'd0;
    reg  [7:0]  cr;
    reg  [10:0] cpage;
    always @(*) begin
        if (extmode) case (cL)
            3'd0: cr = r0;  3'd1: cr = r10; 3'd2: cr = r1; 3'd3: cr = r11;
            3'd4: cr = r2;  3'd5: cr = r3;  3'd6: cr = r4; default: cr = r5;
        endcase
        else case (cL)
            3'd0: cr = r0 & 8'hFE; 3'd1: cr = r0 | 8'h01; 3'd2: cr = r1 & 8'hFE; 3'd3: cr = r1 | 8'h01;
            3'd4: cr = r2;  3'd5: cr = r3;  3'd6: cr = r4; default: cr = r5;
        endcase
        if (!mmc3chr) cpage = {({6'd0, cnromreg & cnin} | chrbase), 3'd0} | {8'd0, ppu_a[12:10]};
        else if (extmode) cpage = {3'd0, cr} | cB;
        else cpage = {3'd0, cr & cim} | (cB & ~{3'd0, cim});
    end
    // cfg[7]: el cartucho solo tiene CHR-RAM. Con CHR-ROM, los 8 KiB de RAM valen siempre aquí (en el 105.RBF se mira la
    // batería: allí hay multicarts que ponen el bit sin tener RAM).
    wire useram = cfg[7] || selchrram || (wramcfg && raminchr && cpage <= 11'd7);
    wire [5:0] pag_ram = (chr_size == 6'd63) ? 6'd12 : 6'd63;
    assign chr_raw   = useram;
    assign chr_a     = cfg[7] ? {1'b1, cpage[7:0]} : useram ? {pag_ram, cpage[2:0]} : cpage[8:0];
    assign chr_en    = !ppu_a[13];
    assign chr_wr    = useram && !ppu_wr_n && !ppu_a[13];
    assign ciram_en  = ppu_a[13];
    wire [1:0] mm    = mirr & (allowss ? 2'b11 : 2'b01);
    assign ciram_a10 = mm[1] ? mm[0] : (mm[0] ? ppu_a[11] : ppu_a[10]);

    // ---------------------------------------------------------------- IRQ (clk domain)
    wire a12_clk, m2f;
    a12_filter #(.LOW_M2(4), .W(3)) flt (.clk(clk), .m2(m2), .a12(ppu_a[12]), .a12_clk(a12_clk), .m2_fall(m2f));
    reg [2:0] rel_s = 0, ack_s = 0;
    reg [1:0] en_s = 0;
    reg [7:0] counter = 0;
    reg       reload = 0, pending = 0;
    reg [1:0] delay = 0;
    wire [7:0] next = (counter == 8'd0 || reload) ? irq_latch : counter - 8'd1;
    always @(posedge clk) begin
        rel_s <= {rel_s[1:0], reload_tgl};
        ack_s <= {ack_s[1:0], ack_tgl};
        en_s  <= {en_s[0], irq_en};
        if (rst) begin counter <= 0; reload <= 0; pending <= 0; delay <= 0; end
        else begin
            if (m2f && delay != 2'd0) begin
                delay <= delay - 2'd1;
                if (delay == 2'd1) pending <= 1'b1;
            end
            if (rel_s[2] != rel_s[1]) begin counter <= 0; reload <= 1'b1; end
            else if (a12_clk && !congelar) begin
                counter <= next;
                reload  <= 1'b0;
                if (next == 8'd0 && en_s[1]) delay <= 2'd2;
            end
            if (ack_s[2] != ack_s[1]) pending <= 1'b0;
        end
    end
    assign irq = pending;

    assign sst = {40'd0, 4'd0, prgmsb, ps3[7:0], ps2[7:0], ps1[7:0], ps0[7:0], wramen, fkregs, wramcfg, allowss, raminchr, 3'd0,
                  invchr, invprg, curreg, irq_en, 1'b0, prgbase[9:8], cnromreg, mirr, wrambank, chrbase, prgbase[7:0],
                  cnrom, extmode, mmc3chr, selchrram, outerchr, prgmode};
    assign snd_we = romw && ({cpu_a[14:13], cpu_a[0]} == 3'b100 || ({cpu_a[14:13], cpu_a[0]} == 3'b001 && wreg < 4'd12));
    assign snd_i  = cpu_a[14] ? 8'h4E : {4'h4, wreg};
endmodule
