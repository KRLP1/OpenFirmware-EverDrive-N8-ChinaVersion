// tb_parada117.v — 117.RBF: la parada de la caché con una CPU 6502 por ciclos de bus (n8_os_iface.v, c_op).
//
// Una CPU mínima (con sus lecturas de relleno) corre un programa con todos los tipos de ciclo que importan: operandos,
// datos de la ROM, índices que cruzan de página, saltos tomados, pila, JSR/RTS, lectura-modificación-escritura,
// código en la WRAM, cambio de banco de PRG y un DMA de sprites. Se repite el programa poniendo la falta de un tile de
// la ExRAM (e_falta) en un instante distinto cada vez, en cuatro momentos de cada ciclo; y además con una NMI o con el
// DMA del DMC en cada ciclo de alrededor. En cada caso:
//   - la CPU llega siempre a $8000 en modo OS por el JMP ($6C6C), nunca se pierde;
//   - $5FFD/$5FFE dicen el opcode que se quedó sin ejecutar;
//   - al volver, el programa acaba con los mismos resultados que sin parada.
`timescale 1ns/1ps

module tb_parada117;

`include "tb_bus.vh"

    // ------------------------------------------------------------------ memorias
    reg [7:0] ram [0:2047];
    reg [7:0] wram [0:8191];
    reg [7:0] rom [0:32767];            // $8000-$FFFF, lo que ve la CPU con la página de $A000 = 1
    reg [7:0] tr [0:20];
    reg [7:0] tr2 [0:31];
    reg [7:0] tr3 [0:15], tr4 [0:34], tr5 [0:7];
    reg [7:0] rom2 [0:8191];            // $A000 con la página 2
    reg [7:0] banco;                    // $5115
    reg       pag2;                     // la página 2 ya está en su hueco (si no, basura: parar tarde es perderse)
    integer i;

    // ------------------------------------------------------------------ bus con NMI, DMC y la falta
    integer nc;                         // ciclos del programa
    integer f_en, f_fase;               // la falta: en qué ciclo y en qué momento de él
    integer n_en, d_en;                 // NMI y DMC: en qué ciclo
    reg     nmi_p, dmc_p, en_os, perdida;
    reg [7:0] v;
    reg [15:0] op_pc;                   // el opcode que la CPU está leyendo

    task poner_falta;                   // como e_lee con una página que no está
        begin @(negedge clk); dut.m005.cache.e_pag = 8'hEA; dut.m005.cache.e_falta = 1'b1; end
    endtask

    // Lo que la FPGA ve al leer la CPU la RAM de la consola: en la Famicom, el dato; en la NES (el transceptor), bus abierto.
    reg       nes;
    reg [7:0] ext_d;
    assign cpu_d = (ext_on && m2) ? ext_d : 8'hzz;

    task ciclo(input [15:0] a, input rw, input [7:0] d);
        begin
            ext_d = nes ? 8'h40 : ram[a[10:0]];
            ext_on = rw && (a < 16'h2000);
            if (nc == n_en) nmi_p = 1'b1;
            if (nc == d_en) dmc_p = 1'b1;
            if (nc == f_en)
                fork
                    cpu_cycle(a, rw, d);
                    begin #(40 + 130 * f_fase) poner_falta; end
                join
            else
                cpu_cycle(a, rw, d);
            ext_on = 1'b0;
            nc = nc + 1;
        end
    endtask

    function [7:0] mem(input [15:0] a);
        begin
            if (a < 16'h2000)       mem = ram[a[10:0]];
            else if (a < 16'h6000)  mem = 8'h40;
            else if (a < 16'h8000)  mem = wram[a[12:0]];
            else if (a[15:13] == 3'b101 && banco == 8'h82) mem = pag2 ? rom2[a[12:0]] : 8'h02;
            else                    mem = rom[a[14:0]];
        end
    endfunction

    task rd(input [15:0] a);            // v = dato; con un DMC pendiente, la lectura se repite alrededor de la suya
        reg [15:0] m;
        begin
            ciclo(a, 1'b1, 8'h00);
            if (dmc_p) begin
                dmc_p = 1'b0;
                ciclo(a, 1'b1, 8'h00); ciclo(a, 1'b1, 8'h00);
                m = 16'hC123; ciclo(m, 1'b1, 8'h00);
                check(last_cpu_d === 8'hzz || dut.os_mode, "DMC: su dato es el de la ROM");
                ciclo(a, 1'b1, 8'h00);
            end
            v = (last_cpu_d === 8'hzz || a < 16'h2000) ? mem(a) : last_cpu_d;
        end
    endtask
    task wrm(input [15:0] a, input [7:0] d);
        begin
            ciclo(a, 1'b0, d);
            if (a < 16'h2000) ram[a[10:0]] = d;
            else if (a >= 16'h6000 && a < 16'h8000) wram[a[12:0]] = d;
            else if (a == 16'h5115) banco = d;
        end
    endtask

    // ------------------------------------------------------------------ CPU
    reg [15:0] pc, ea, t16;
    reg [7:0]  A, X, S, op, lo;
    reg        Z, N, C, fin;
    integer    paradas, instr, sp_dma;

    task nz(input [7:0] x); begin Z = (x == 0); N = x[7]; end endtask
    task push(input [7:0] x); begin wrm({8'h01, S}, x); S = S - 8'd1; end endtask
    task pull; begin S = S + 8'd1; rd({8'h01, S}); end endtask
    task leer_abs; begin rd(pc); lo = v; pc = pc + 1; rd(pc); ea = {v, lo}; pc = pc + 1; end endtask

    task instruccion;
        begin
            op_pc = pc;
            if (nmi_p) begin                                // la NMI: dos lecturas de relleno del opcode
                nmi_p = 1'b0;
                rd(pc); rd(pc);
                push(pc[15:8]); push(pc[7:0]); push({N, 1'b0, 4'b1000 >> 2, Z, C});
                rd(16'hFFFA); lo = v; rd(16'hFFFB); pc = {v, lo};
            end else begin
                rd(pc); op = v; pc = pc + 1;
                case (op)
                    8'hA9: begin rd(pc); A = v; pc = pc + 1; nz(A); end                       // LDA #
                    8'hA2: begin rd(pc); X = v; pc = pc + 1; nz(X); end                       // LDX #
                    8'hAD: begin leer_abs; rd(ea); A = v; nz(A); end                          // LDA abs
                    8'hBD: begin leer_abs; t16 = ea + X;                                      // LDA abs,X
                                 if (t16[15:8] != ea[15:8]) rd({ea[15:8], t16[7:0]});
                                 rd(t16); A = v; nz(A); end
                    8'h7D: begin leer_abs; t16 = ea + X;                                      // ADC abs,X
                                 if (t16[15:8] != ea[15:8]) rd({ea[15:8], t16[7:0]});
                                 rd(t16); {C, A} = A + v + C; nz(A); end
                    8'h8D: begin leer_abs; wrm(ea, A);                                        // STA abs
                                 if (ea == 16'h4014) begin                                    // DMA de los sprites (corto)
                                     rd(pc);                                                  // la CPU parada en el opcode
                                     for (sp_dma = 0; sp_dma < 6; sp_dma = sp_dma + 1) begin
                                         rd(16'h0200 + sp_dma); wrm(16'h2004, v);
                                     end
                                 end end
                    8'h85: begin rd(pc); ea = v; pc = pc + 1; wrm(ea, A); end                 // STA zp
                    8'hEE: begin leer_abs; rd(ea); wrm(ea, v); wrm(ea, ram[ea[10:0]] + 8'd1); nz(ram[ea[10:0]]); end   // INC abs
                    8'hCA: begin rd(pc); X = X - 8'd1; nz(X); end                             // DEX
                    8'h18: begin rd(pc); C = 1'b0; end                                        // CLC
                    8'hD0: begin rd(pc); pc = pc + 1;                                         // BNE
                                 if (!Z) begin t16 = pc + {{8{v[7]}}, v}; rd(pc);
                                     if (t16[15:8] != pc[15:8]) rd({pc[15:8], t16[7:0]});
                                     pc = t16; end end
                    8'h48: begin rd(pc); push(A); end                                         // PHA
                    8'h68: begin rd(pc); rd({8'h01, S}); pull; A = v; nz(A); end              // PLA
                    8'h20: begin rd(pc); lo = v; pc = pc + 1; rd({8'h01, S});                 // JSR
                                 push(pc[15:8]); push(pc[7:0]); rd(pc); pc = {v, lo}; end
                    8'h60: begin rd(pc); rd({8'h01, S}); pull; lo = v; pull; pc = {v, lo};    // RTS
                                 rd(pc); pc = pc + 1; end
                    8'h40: begin rd(pc); rd({8'h01, S}); pull; {N, Z, C} = {v[7], v[1], v[0]};// RTI
                                 pull; lo = v; pull; pc = {v, lo}; end
                    8'h4C: begin leer_abs; pc = ea; end                                       // JMP
                    8'h6C: begin leer_abs; rd(ea); lo = v; rd(ea + 16'd1); pc = {v, lo}; end  // JMP ()
                    8'h02: fin = 1'b1;                                                        // fin del programa
                    default: begin perdida = 1'b1; fin = 1'b1; end
                endcase
            end
        end
    endtask

    // el OS: lo pendiente, la página, y la vuelta por un JMP en la pila
    reg [15:0] vuelve;
    reg [7:0]  pide;
    task el_os;
        begin
            paradas = paradas + 1;
            cpu_read(16'h8000);
            cpu_read(16'h5FF8); if (last_cpu_d !== 8'h4D) perdida = 1'b1;
            cpu_read(16'h5FF9); pide = last_cpu_d;
            cpu_read(16'h5FFD); vuelve[7:0] = last_cpu_d;
            cpu_read(16'h5FFE); vuelve[15:8] = last_cpu_d;
            if (pide == 8'd2) pag2 = 1'b1;
            os_reg(8'd145, pide);
            os_reg(8'd146, 8'h80 | ((pide == 8'hEA) ? 8'd10 : 8'd22));
            os_reg(8'd144, 8'd0);
            start_game(8'd5, 5'd31, 8'd63, 8'd0);
            cpu_write(16'h2000, 8'h80);
            cpu_read(16'h01C0); cpu_read(16'h01C1); cpu_read(16'h01C2);   // JMP $xxxx, en la pila
            pc = vuelve;
        end
    endtask

    integer k;
    reg [15:0] previo;
    reg [15:0] inicio;                  // $C000, o $C300: el programa que salta desde la RAM
    task programa;
        begin
            for (k = 0; k < 2048; k = k + 1) ram[k] = 8'h00;
            for (k = 0; k < 6; k = k + 1) ram[16'h200 + k] = 8'h11 * k;
            // $015A (en la página de la pila): LDA #$82, STA $5115, PLA, JSR $A000, PHA, LDA #$81, STA $5115, LDA #$4C, PLA, RTS
            for (k = 0; k < 21; k = k + 1) ram[16'h15A + k] = tr[k];
            // $0300: LDA #$82, STA $5115, LDA #$20, JMP $A010;  $0310: LDA #$82, STA $5115, LDA #$A0, PHA, LDA #$1F, PHA, RTS
            for (k = 0; k < 32; k = k + 1) ram[16'h300 + k] = tr2[k];
            // $0180: un bucle en la página de la pila, l: DEX, LDA $C3F0,X, STA $13, BNE l, y luego LDA #$66, BNE m, m: JMP $C380
            for (k = 0; k < 16; k = k + 1) ram[16'h180 + k] = tr3[k];
            // $0120 (Crossover con Mario): PHA, LDA #$82, STA $0145 (una variable en la página de la pila), STA $5115, LDA #$A2, JSR $A000,
            // PLA, LDA #$77, RTS;  $0134: LDA #$82, STA $5115, LDA #$A0, PHA, LDA #$1F, PHA, STA $0145, RTS
            for (k = 0; k < 35; k = k + 1) ram[16'h120 + k] = tr4[k];
            pc = inicio; A = 0; X = 0; S = 8'hF0; Z = 0; N = 0; C = 0; fin = 0; banco = 8'h81;
            nc = 0; nmi_p = 0; dmc_p = 0; perdida = 0; pag2 = 0; paradas = 0; instr = 0;
            dut.m005.cache.e_falta = 1'b0;
            os_reg(8'd145, 8'd2);   os_reg(8'd146, 8'h00);              // la página 2 (código en $A000): no está
            os_reg(8'd145, 8'hEA);  os_reg(8'd146, 8'h00);
            os_reg(8'd144, 8'd0);
            start_game(8'd5, 5'd31, 8'd63, 8'd0);
            cpu_write(16'h5115, 8'h81);
            // $5FD0, en la ExRAM del MMC5 (como Super Mario All-Stars en $5C00): LDA #$82, STA $5115, JMP $A000
            if (inicio == 16'hC3C0) for (k = 0; k < 8; k = k + 1) cpu_write(16'h5FD0 + k, tr5[k]);
            cpu_write(16'h2000, 8'h80);
            while (!fin && instr < 400) begin
                previo = pc;
                instruccion;
                instr = instr + 1;
                if (!fin && pc == 16'h8000) begin
                    if (!dut.os_mode) perdida = 1'b1;
                    el_os;
                    if (vuelve !== previo) begin
                        perdida = 1'b1;
                        $display("      vuelve a $%04h, era $%04h", vuelve, previo);
                    end
                end else if (dut.os_mode) begin perdida = 1'b1; fin = 1'b1; end
            end
            if (instr >= 400) perdida = 1'b1;
            if (dut.os_mode == 0) begin                                 // al OS por RESET para la siguiente
                back_to_menu;
            end
        end
    endtask

    // resultados
    reg [7:0] r0, r1, r2, r3, r4, r5, r6, r7;
    task resultado(input integer caso, input integer minp, input [8*24-1:0] que);
        begin
            if (perdida || ram[16] !== r0 || ram[17] !== r1 || ram[18] !== r2 || ram[19] !== r3 || ram[20] !== r4 ||
                ram[21] !== r5 || S !== r6 || ram[22] !== r7 || paradas < minp) begin
                errors = errors + 1;
                if (errors < 12)
                    $display("FALLO %0s: caso %0d (falta en el ciclo %0d.%0d, NMI %0d, DMC %0d): perdida=%b paradas=%0d pc=%04h",
                             que, caso, f_en, f_fase, n_en, d_en, perdida, paradas, pc);
            end
        end
    endtask

    integer q;
    task b(input [7:0] x); begin rom[q] = x; q = q + 1; end endtask
    integer total, casos;
    integer parte, partes;              // +partes=N +parte=n: solo uno de cada N casos;  +nes: la RAM no se ve en el bus

    initial begin
        for (i = 0; i < 32768; i = i + 1) rom[i] = 8'h02;
        for (i = 0; i < 8192; i = i + 1) begin wram[i] = 8'h02; rom2[i] = 8'h02; end
        // $C000: el programa
        q = 16'h4000;
        b(8'hA2); b(8'h04);                                             // LDX #4
        b(8'h18);                                                       // CLC
        b(8'hA9); b(8'h00);                                             // LDA #0
        b(8'h7D); b(8'hFE); b(8'hC0);                                   // l: ADC $C0FE,X (cruza de página)
        b(8'hCA);                                                       // DEX
        b(8'hD0); b(8'hFA);                                             // BNE l
        b(8'h85); b(8'h10);                                             // STA $10
        b(8'h48);                                                       // PHA
        b(8'h20); b(8'h80); b(8'hC0);                                   // JSR $C080
        b(8'h68);                                                       // PLA
        b(8'h8D); b(8'h11); b(8'h00);                                   // STA $0011
        b(8'hEE); b(8'h12); b(8'h00);                                   // INC $0012
        b(8'h20); b(8'h00); b(8'h60);                                   // JSR $6000 (WRAM)
        b(8'h8D); b(8'h14); b(8'h40);                                   // STA $4014
        b(8'hAD); b(8'h00); b(8'hC1);                                   // LDA $C100
        b(8'h85); b(8'h13);                                             // STA $13
        b(8'hA9); b(8'h82);                                             // LDA #$82
        b(8'h8D); b(8'h15); b(8'h51);                                   // STA $5115: $A000 = la página que falta
        b(8'h20); b(8'h00); b(8'hA0);                                   // JSR $A000
        b(8'hA9); b(8'h81);                                             // LDA #$81
        b(8'h8D); b(8'h15); b(8'h51);                                   // STA $5115
        b(8'hEE); b(8'h12); b(8'h00);                                   // INC $0012
        b(8'h02);
        q = 16'h4080; b(8'hA9); b(8'h5A); b(8'h85); b(8'h14); b(8'h60); // LDA #$5A, STA $14, RTS
        q = 16'h4100; b(8'h37); b(8'h12); b(8'h23); b(8'h45);
        // la NMI: PHA, INC $0016 y cambio de banco no: PLA, RTI
        q = 16'h4200; b(8'h48); b(8'hEE); b(8'h17); b(8'h00); b(8'h68); b(8'h40);
        rom[16'h7FFA] = 8'h00; rom[16'h7FFB] = 8'hC2;
        // WRAM $6000: LDA $C101, STA $15, INC $0012, RTS
        wram[0] = 8'hAD; wram[1] = 8'h01; wram[2] = 8'hC1; wram[3] = 8'h85; wram[4] = 8'h15;
        wram[5] = 8'hEE; wram[6] = 8'h12; wram[7] = 8'h00; wram[8] = 8'h60;
        // $A000 de la página 2: LDA #$77, STA $16, RTS
        rom2[0] = 8'hA9; rom2[1] = 8'h77; rom2[2] = 8'h85; rom2[3] = 8'h16; rom2[4] = 8'h60;

        // tres programas que saltan desde la RAM a la página que falta, con JSR, JMP y RTS
        for (i = 0; i < 21; i = i + 1) tr[i] = 8'h02;
        for (i = 0; i < 32; i = i + 1) tr2[i] = 8'h02;
        {tr[0], tr[1], tr[2], tr[3], tr[4], tr[5], tr[6]} = {8'h48, 8'hA9, 8'h82, 8'h8D, 8'h15, 8'h51, 8'h68};
        {tr[7], tr[8], tr[9], tr[10]}                     = {8'h20, 8'h00, 8'hA0, 8'h48};
        {tr[11], tr[12], tr[13], tr[14], tr[15]}          = {8'hA9, 8'h81, 8'h8D, 8'h15, 8'h51};
        {tr[16], tr[17]}                                  = {8'h68, 8'h60};
        {tr2[0], tr2[1], tr2[2], tr2[3], tr2[4]}          = {8'hA9, 8'h82, 8'h8D, 8'h15, 8'h51};
        {tr2[5], tr2[6], tr2[7], tr2[8], tr2[9]}          = {8'hA9, 8'h20, 8'h4C, 8'h10, 8'hA0};
        {tr2[16], tr2[17], tr2[18], tr2[19], tr2[20]}     = {8'hA9, 8'h82, 8'h8D, 8'h15, 8'h51};
        {tr2[21], tr2[22], tr2[23], tr2[24], tr2[25], tr2[26], tr2[27]} = {8'hA9, 8'hA0, 8'h48, 8'hA9, 8'h1F, 8'h48, 8'h60};
        {tr3[0], tr3[1], tr3[2], tr3[3], tr3[4], tr3[5], tr3[6], tr3[7]} = {8'hCA, 8'hBD, 8'hF0, 8'hC3, 8'h85, 8'h13, 8'hD0, 8'hF8};
        {tr3[8], tr3[9], tr3[10], tr3[11], tr3[12], tr3[13], tr3[14], tr3[15]} = {8'hA9, 8'h66, 8'hD0, 8'h01, 8'h02, 8'h4C, 8'h80, 8'hC3};
        for (i = 0; i < 35; i = i + 1) tr4[i] = 8'h02;
        {tr4[0], tr4[1], tr4[2], tr4[3], tr4[4], tr4[5], tr4[6], tr4[7], tr4[8]} = {8'h48, 8'hA9, 8'h82, 8'h8D, 8'h45, 8'h01, 8'h8D, 8'h15, 8'h51};
        {tr4[9], tr4[10], tr4[11], tr4[12], tr4[13], tr4[14], tr4[15], tr4[16], tr4[17]} = {8'hA9, 8'hA2, 8'h20, 8'h00, 8'hA0, 8'h68, 8'hA9, 8'h77, 8'h60};
        {tr4[20], tr4[21], tr4[22], tr4[23], tr4[24], tr4[25], tr4[26], tr4[27]} = {8'hA9, 8'h82, 8'h8D, 8'h15, 8'h51, 8'hA9, 8'hA0, 8'h48};
        {tr4[28], tr4[29], tr4[30], tr4[31], tr4[32], tr4[33], tr4[34]} = {8'hA9, 8'h1F, 8'h48, 8'h8D, 8'h45, 8'h01, 8'h60};
        {tr5[0], tr5[1], tr5[2], tr5[3], tr5[4], tr5[5], tr5[6], tr5[7]} = {8'hA9, 8'h82, 8'h8D, 8'h15, 8'h51, 8'h4C, 8'h00, 8'hA0};
        q = 16'h43C0; b(8'h20); b(8'hD0); b(8'h5F); b(8'h85); b(8'h13); b(8'h02);
        q = 16'h43A0; b(8'h20); b(8'h20); b(8'h01); b(8'h85); b(8'h13); b(8'h02);
        q = 16'h43B0; b(8'h20); b(8'h34); b(8'h01); b(8'h85); b(8'h13); b(8'h02);
        q = 16'h4360; b(8'hA2); b(8'h04); b(8'h20); b(8'h80); b(8'h01); b(8'h02);
        q = 16'h4380; b(8'h85); b(8'h16); b(8'hA9); b(8'h01); b(8'h85); b(8'h15); b(8'hEE); b(8'h12); b(8'h00); b(8'hEE); b(8'h12); b(8'h00); b(8'h02);
        q = 16'h43F0; b(8'h00); b(8'h21); b(8'h43); b(8'h65);
        q = 16'h4300; b(8'hA9); b(8'h33); b(8'h20); b(8'h5A); b(8'h01); b(8'h85); b(8'h13); b(8'h02);
        q = 16'h4320; b(8'h20); b(8'h00); b(8'h03); b(8'h85); b(8'h13); b(8'h02);
        q = 16'h4340; b(8'h20); b(8'h10); b(8'h03); b(8'h85); b(8'h13); b(8'h02);
        // $A010 de la página 2: LDA #$44, STA $16, RTS;  $A020: LDA #$55, STA $16, RTS
        rom2[16] = 8'hA9; rom2[17] = 8'h44; rom2[18] = 8'h85; rom2[19] = 8'h16; rom2[20] = 8'h60;
        rom2[32] = 8'hA9; rom2[33] = 8'h55; rom2[34] = 8'h85; rom2[35] = 8'h16; rom2[36] = 8'h60;
        inicio = 16'hC000;
`ifdef TB_NES
        nes = 1'b1;
`else
        nes = $test$plusargs("nes");
`endif
        if (!$value$plusargs("partes=%d", partes)) partes = 1;
        if (!$value$plusargs("parte=%d", parte)) parte = 0;

        repeat (4) cpu_read(16'h0000);
        for (i = 0; i < 128; i = i + 1) begin os_reg(8'd145, i); os_reg(8'd146, 8'h80 | (i & 63)); end
        for (i = 128; i < 256; i = i + 1) begin os_reg(8'd145, i); os_reg(8'd146, 8'h80 | (i & 63)); end
        start_game(8'd5, 5'd31, 8'd63, 8'd0);
        cpu_write(16'h5104, 8'h01);                                     // ExRAM en modo 1
        back_to_menu;
        // (RESET borra los registros del MMC5: la ExRAM en modo 1 se vuelve a poner forzándola)
        force dut.m005.exram_mode = 2'd1;

        // sin falta de tile: solo la de la página 2
        f_en = -1; f_fase = 0; n_en = -1; d_en = -1;
        programa;
        total = nc;
        r0 = ram[16]; r1 = ram[17]; r2 = ram[18]; r3 = ram[19]; r4 = ram[20]; r5 = ram[21]; r6 = S; r7 = ram[22];
        check(!perdida && paradas == 1 && r2 == 8'd3 && r3 == 8'h37 && r4 == 8'h5A && r5 == 8'h12 && r7 == 8'h77 && r1 == r0,
              "sin falta de tile: el programa va y solo para por la PRG");
        if (perdida || paradas != 1) $display("      perdida=%b paradas=%0d ciclos=%0d pc=%04h ram %h %h %h %h %h %h %h", perdida, paradas, total, pc, r0, r1, r2, r3, r4, r5, r7);

        casos = 0;
        // la falta en cada ciclo y en cuatro momentos de él
        for (i = 1; i < total - 12; i = i + 1)
            for (f_fase = 0; f_fase < 4; f_fase = f_fase + 1) begin
                f_en = i; if (casos % partes == parte) begin programa; resultado(casos, 2, "falta"); end casos = casos + 1;
            end
        // con una NMI en cada ciclo de los 12 de alrededor
        for (i = 3; i < total - 20; i = i + 3)
            for (n_en = (i > 4) ? i - 4 : 1; n_en < i + 9; n_en = n_en + 1) begin
                f_fase = i % 4; f_en = i; if (casos % partes == parte) begin programa; resultado(casos, 2, "falta + NMI"); end casos = casos + 1;
                if ((casos - 1) % partes == parte) check(ram[23] === 8'd1, "la NMI entra una vez");
            end
        n_en = -1;
        // con el DMC en cada ciclo de los 12 de alrededor
        for (i = 3; i < total - 20; i = i + 3)
            for (d_en = (i > 4) ? i - 4 : 1; d_en < i + 9; d_en = d_en + 1) begin
                f_fase = i % 4; f_en = i; if (casos % partes == parte) begin programa; resultado(casos, 2, "falta + DMC"); end casos = casos + 1;
            end
        d_en = -1;
        // la falta de la PRG con una NMI o un DMC en cada ciclo del programa
        f_en = -1;
        for (n_en = 1; n_en < total - 8; n_en = n_en + 1) begin if (casos % partes == parte) begin programa; resultado(casos, 1, "PRG + NMI"); end casos = casos + 1; end
        n_en = -1;
        for (d_en = 1; d_en < total - 8; d_en = d_en + 1) begin if (casos % partes == parte) begin programa; resultado(casos, 1, "PRG + DMC"); end casos = casos + 1; end

        d_en = -1;

        // los que saltan desde la RAM: la parada, en el destino del salto
        // (i = 3: el bucle de la página de la pila, que no es un RTS; el JMP, solo si se ven los datos de la RAM)
        // (i = 4 y 5: JSR y RTS tras una escritura que no es de la pila en la página de la pila)
        // (i = 6: el código está en la ExRAM, en modo 2: en él no hay tiles de la ExRAM y su falta no cuenta, solo la de la PRG)
        for (i = 0; i < 7; i = i + 1) if (!(nes && i == 1)) begin
            if (i == 6) force dut.m005.exram_mode = 2'd2;
            inicio = (i < 4) ? 16'hC300 + 32 * i : 16'hC3A0 + 16 * (i - 4);
            f_en = -1; f_fase = 0; n_en = -1; d_en = -1;
            programa;
            total = nc;
            r0 = ram[16]; r1 = ram[17]; r2 = ram[18]; r3 = ram[19]; r4 = ram[20]; r5 = ram[21]; r6 = S; r7 = ram[22];
            if (i == 3) check(!perdida && paradas == 0 && r7 == 8'h66 && r3 == 8'h00, "bucle en la pagina de la pila: no para");
            else check(!perdida && paradas == 1 && r7 == ((i == 0 || i == 4 || i == 6) ? 8'h77 : (i == 1) ? 8'h44 : 8'h55) && r3 == r7 && r6 == 8'hF0,
                  (i == 0) ? "JSR desde la RAM: para en el destino" : (i == 1) ? "JMP desde la RAM: para en el destino" : (i == 4) ? "JSR tras STA $0145: para en el destino" : (i == 6) ? "codigo en la ExRAM: para tras el STA" : (i == 5) ? "RTS tras STA $0145: para en el destino" : "RTS desde la RAM: para en el destino");
            for (n_en = 1; n_en < total - 4; n_en = n_en + 1) begin if (casos % partes == parte) begin programa; resultado(casos, (i == 3) ? 0 : 1, "RAM + NMI"); end casos = casos + 1; end
            n_en = -1;
            for (d_en = 1; d_en < total - 4; d_en = d_en + 1) begin if (casos % partes == parte) begin programa; resultado(casos, (i == 3) ? 0 : 1, "RAM + DMC"); end casos = casos + 1; end
            d_en = -1;
            for (f_en = 1; f_en < total - 12; f_en = f_en + 1)
                for (f_fase = 0; f_fase < 4; f_fase = f_fase + 1) begin if (casos % partes == parte) begin programa; resultado(casos, (i == 3 || i == 6) ? 1 : 2, "RAM + falta"); end casos = casos + 1; end
            f_en = -1;
        end

        $display("tb_parada117: %0d casos (tanda %0d de %0d, %0s), programa de %0d ciclos", casos, parte + 1, partes, nes ? "NES" : "Famicom", total);
        if (errors == 0) $display("tb_parada117: TODO BIEN");
        else             $display("tb_parada117: %0d FALLOS", errors);
        $finish;
    end
endmodule
