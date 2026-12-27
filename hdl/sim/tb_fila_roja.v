`timescale 1ns/1ps
// tb_fila_roja.v — Reg 142 (fila roja) de n8_os_iface: en modo OS, los patrones del fondo (A13 = 0, A12 = 0) de la fila
// de tiles elegida se sirven desde el banco de los sprites (chr_bank) en vez de chr_bank - 1. La fila sale de la
// última lectura de nametable (sin atributos). Se prueba el módulo suelto, con clk a 50 MHz y una PPU simplificada.
module tb_fila_roja;
    reg clk = 0, m2 = 0;
    always #10 clk = ~clk;
    reg [14:0] cpu_a = 0;
    reg [7:0]  cpu_d = 0;
    reg        romsel_n = 1, cpu_rw = 1;
    reg [13:0] ppu_a = 0;
    reg        ppu_rd_n = 1, ppu_wr_n = 1;
    wire [18:10] chr_a;
    wire [7:0] mapper_id; wire [3:0] mapper_hi, submapper; wire os_mode; wire [7:0] cfg;
    wire [4:0] prg_size; wire [5:0] chr_size; wire [3:0] vol_paso; wire m2_ok, mem_off, map_reset;
    wire [18:10] prg_a; wire prg_rom_en, prg_ram_en, prg_wr, chr_en, chr_wr, ciram_en, ciram_a10;

    n8_os_iface dut (.clk(clk), .m2(m2), .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw),
        .bios_off(1'b1), .vs_on(1'b0), .vs_doe(), .vs_dout(), .mj_rbf(1'b0), .mj_on(1'b0), .mj_hi(6'd0), .mj_ext(1'b0), .mj_hi8000(6'd0), .ppu_a(ppu_a), .ppu_wr_n(ppu_wr_n), .ppu_rd_n(ppu_rd_n),
        .mapper_id(mapper_id), .mapper_hi(mapper_hi), .submapper(submapper), .os_mode(os_mode), .cfg(cfg),
        .prg_size(prg_size), .chr_size(chr_size), .vol_paso(vol_paso), .m2_ok(m2_ok), .mem_off(mem_off),
        .map_reset(map_reset), .prg_a(prg_a), .prg_rom_en(prg_rom_en), .prg_ram_en(prg_ram_en), .prg_wr(prg_wr),
        .chr_a(chr_a), .chr_en(chr_en), .chr_wr(chr_wr), .ciram_en(ciram_en), .ciram_a10(ciram_a10));

    integer fails = 0;
    task check(input cond, input [8*64-1:0] msg);
        begin if (!cond) begin fails = fails + 1; $display("FALLO: %0s", msg); end end
    endtask

    // ciclo de M2 con una escritura al registro (CPU)
    task wr(input [15:0] a, input [7:0] d);
        begin
            cpu_a = a[14:0]; cpu_d = d; cpu_rw = 0; m2 = 1; #280; m2 = 0; #280; cpu_rw = 1;
        end
    endtask
    task os_reg(input [7:0] r, input [7:0] d);
        begin wr(16'h4400, r); wr(16'h4401, d); end
    endtask

    // lectura de la PPU: dirección, /RD bajo ~ 300 ns, luego alto
    task rd(input [13:0] a);
        begin ppu_a = a; #50; ppu_rd_n = 0; #300; ppu_rd_n = 1; #50; end
    endtask
    // un tile completo: NT, AT y los dos planos; devuelve el banco visto en el patrón bajo y en el alto
    reg [6:0] b_lo, b_hi;
    task tile2(input [4:0] f, input a12);
        begin
            rd(14'h2000 | {f, 5'd3});
            rd(14'h23C0 | {f[4:2], 3'b000, 3'd0});
            ppu_a = {1'b0, a12, 8'h41, 1'b0, 3'd0}; #50; ppu_rd_n = 0; #200; b_lo = chr_a[18:12]; #100; ppu_rd_n = 1; #50;
            ppu_a = {1'b0, a12, 8'h41, 1'b1, 3'd0}; #50; ppu_rd_n = 0; #200; b_hi = chr_a[18:12]; #100; ppu_rd_n = 1; #50;
        end
    endtask

    initial begin
        #100;
        check(os_mode, "arranca en modo OS");
        os_reg(8'd130, 8'd5);               // chr_bank = 5: fondo (A12 = 0) = banco 4; sprites (A12 = 1) = banco 5
        // apagado al arrancar
        tile2(5'd5, 0);
        check(b_lo == 7'd4 && b_hi == 7'd4, "apagado: fila 5 con el banco normal");

        os_reg(8'd142, 8'd5);               // fila roja = 5
        tile2(5'd5, 0);
        check(b_lo == 7'd5 && b_hi == 7'd5, "fila 5 elegida: los dos planos del banco rojo");
        tile2(5'd6, 0);
        check(b_lo == 7'd4 && b_hi == 7'd4, "fila 6: banco normal");
        tile2(5'd4, 0);
        check(b_lo == 7'd4 && b_hi == 7'd4, "fila 4: banco normal");
        tile2(5'd5, 1);
        check(b_lo == 7'd5 && b_hi == 7'd5, "patrones con A12 = 1: siempre el banco 5");
        tile2(5'd6, 1);
        check(b_lo == 7'd5, "patrones con A12 = 1 en otra fila: banco 5");

        // la tabla de atributos de la fila 5 no cambia la fila guardada (atributos con A9-A6 = 1111)
        rd(14'h2000 | {5'd6, 5'd3});        // NT fila 6
        rd(14'h23C0 | 14'h38);              // AT de la zona de la fila 28: no debe cambiar nt_fila
        ppu_a = 14'h0410; #50; ppu_rd_n = 0; #200; b_lo = chr_a[18:12]; #100; ppu_rd_n = 1; #50;
        check(b_lo == 7'd4, "AT no cambia la fila guardada (fila 6: normal)");
        rd(14'h2000 | {5'd5, 5'd9});
        rd(14'h23C0 | 14'h3F);
        ppu_a = 14'h0410; #50; ppu_rd_n = 0; #200; b_lo = chr_a[18:12]; #100; ppu_rd_n = 1; #50;
        check(b_lo == 7'd5, "AT no cambia la fila guardada (fila 5: rojo)");

        // escrituras de la CPU por PPUDATA, sin lecturas desde hace tiempo: sin sustitución
        #3000;
        ppu_a = 14'h0410; ppu_wr_n = 0; #100;
        check(chr_a[18:12] == 7'd4 && chr_wr, "PPUDATA tras tiempo sin render: banco normal");
        ppu_wr_n = 1; #50;
        // y justo con la pantalla activa la sustitución solo afecta a lecturas con la fila vigente
        rd(14'h2000 | {5'd5, 5'd1});
        #3000;
        ppu_a = 14'h0010; #100;
        check(chr_a[18:12] == 7'd4, "fila vigente caducada: banco normal");

        // A13 = 1 nunca cambia chr_a por la sustitución (CIRAM)
        rd(14'h2000 | {5'd5, 5'd1});
        ppu_a = 14'h2105; #100;
        check(chr_a[18:12] == 7'd4 && !chr_en, "A13 = 1: sin CHR");

        // bit 6: dos filas (5 y 6)
        os_reg(8'd142, 8'h45);
        tile2(5'd5, 0);
        check(b_lo == 7'd5 && b_hi == 7'd5, "bit 6: fila 5 roja");
        tile2(5'd6, 0);
        check(b_lo == 7'd5 && b_hi == 7'd5, "bit 6: fila 6 roja");
        tile2(5'd7, 0);
        check(b_lo == 7'd4, "bit 6: fila 7 normal");
        tile2(5'd4, 0);
        check(b_lo == 7'd4, "bit 6: fila 4 normal");
        os_reg(8'd142, 8'hC5);
        tile2(5'd6, 0);
        check(b_lo == 7'd4, "bit 7 manda sobre el bit 6");
        os_reg(8'd142, 8'd5);
        tile2(5'd6, 0);
        check(b_lo == 7'd4, "sin bit 6: la fila 6 no es roja");

        // apagado con el bit 7 y el valor $FF
        os_reg(8'd142, 8'h85);
        tile2(5'd5, 0);
        check(b_lo == 7'd4, "bit 7 = 1: apagado aunque la fila coincida");
        os_reg(8'd142, 8'd29);
        tile2(5'd29, 0);
        check(b_lo == 7'd5, "fila 29: rojo");
        os_reg(8'd142, 8'd5);
        tile2(5'd5, 0);
        check(b_lo == 7'd5, "fila 5 otra vez");

        // reg 143: la fila de información desde el banco chr_bank + 1 (6); la roja manda
        os_reg(8'd143, 8'd26);
        tile2(5'd26, 0);
        check(b_lo == 7'd6 && b_hi == 7'd6, "reg 143: fila 26 con el banco 6 (color 3)");
        tile2(5'd25, 0);
        check(b_lo == 7'd4, "reg 143: fila 25 normal");
        tile2(5'd26, 1);
        check(b_lo == 7'd5, "reg 143: con A12 = 1 sigue el banco 5");
        tile2(5'd5, 0);
        check(b_lo == 7'd5, "reg 143 y 142 a la vez: la fila 5 sigue roja");
        os_reg(8'd142, 8'd26);
        tile2(5'd26, 0);
        check(b_lo == 7'd5, "si coinciden, manda la roja");
        os_reg(8'd142, 8'd5);
        os_reg(8'd143, 8'hFF);
        tile2(5'd26, 0);
        check(b_lo == 7'd4, "reg 143 = $FF: apagado");
        os_reg(8'd143, 8'd26);

        // volver al OS (map_reset) apaga la fila: fuerza el reset por falta de M2 (idle >= 128 ciclos)
        m2 = 0; #5000;
        wr(16'h0000, 8'h00);
        #200;
        tile2(5'd5, 0);
        check(dut.fila_roja == 8'hFF || b_lo == 7'd4, "tras el reset de M2 la fila roja vuelve a apagado");
        check(dut.fila_info == 8'hFF, "tras el reset de M2 la fila de información vuelve a apagado");

        if (fails == 0) $display("tb_fila_roja: TODO BIEN");
        else $display("tb_fila_roja: %0d FALLOS", fails);
        $finish;
    end
endmodule
