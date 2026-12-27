`timescale 1ns/1ps
// tb_nes20.v — Mappers NES 2.0 (>= 256): 319 (HP-898F), 286 (Waixing BS-5) y 268 (Coolboy). Se arrancan con el reg 141
// (mapper alto y submapper) como lo hace el OS. El comportamiento exacto se contrasta contra Mesen2 con
// tools/n8sim/difftest.py (docs/fase4-mappers.md); aquí solo la lógica básica de cada uno.
module tb_nes20;
`include "tb_bus.vh"
task line;
begin ppu_a = 0; repeat (5) cpu_read(0); ppu_a = 14'h1000; #160; cpu_read(0); end
endtask
task ram_write(input [15:0] addr, input want, input [8*64-1:0] msg);
begin
    cpu_write(addr, 8'h55);
    check((last_ram_ce && last_ram_we) == want, msg);
end
endtask
initial begin
    repeat (4) cpu_read(0);

    // ================================================= 319: PRG 128 KB, CHR 64 KB
    start_game12(12'd319, 4'd0, 5'b00111, 8'd7, 8'd0);
    check(dut.mapper_id == 12'd319 && dut.os_mode == 0, "319: mapper_id de 12 bits");
    expect_prg(16'h8000, 19'h00000, "319: al encender, banco 0 en $8000");
    expect_prg(16'hC000, 19'h00000, "319: al encender, banco 0 en $C000");
    expect_chr(14'h0000, 19'h00000, "319: al encender, CHR 0");
    cpu_write(16'h6004, 8'h28);                        // R1: PRG 5, bloque de 32 KB (D6 = 0)
    expect_prg(16'h8000, 19'h14000, "319: R1 = $28: PRG 5 en $8000");
    expect_prg(16'hC000, 19'h14000, "319: R1 = $28: PRG 5 en $C000");
    cpu_write(16'hE004, 8'h68);                        // D6 = 1: $8000 = 5 & ~4, $C000 = 5 | 4
    expect_prg(16'h8000, 19'h04000, "319: D6 = 1: $8000 = banco 1");
    expect_prg(16'hC000, 19'h14000, "319: D6 = 1: $C000 = banco 5");
    expect_a10(14'h2800, 1, "319: D7 = 0: horizontal");
    expect_a10(14'h2400, 0, "319: D7 = 0: horizontal ($2400)");
    cpu_write(16'h6004, 8'hE8);
    expect_a10(14'h2400, 1, "319: D7 = 1: vertical");
    cpu_write(16'h8004, 8'h00);                        // $8000-$BFFF: sin efecto
    expect_prg(16'h8000, 19'h04000, "319: $8004 no escribe registros");
    cpu_write(16'h6000, 8'h70);
    expect_chr(14'h0000, 19'h0E000, "319: R0 = $70: CHR 7");
    cpu_write(16'h6000, 8'h71);
    expect_chr(14'h0000, 19'h06000, "319: R0 = $71: CHR 7 sin el bit 2 = 3");
    cpu_write(16'hE000, 8'h72);
    expect_chr(14'h0000, 19'h0A000, "319: R0 = $72: CHR 7 sin el bit 1 = 5");
    cpu_write(16'h6000, 8'h73);
    expect_chr(14'h0000, 19'h02000, "319: R0 = $73: CHR 1");
    ram_write(16'h6000, 0, "319: sin PRG-RAM");
    back_to_menu;
    start_game12(12'd319, 4'd0, 5'b00111, 8'd7, 8'd0);
    expect_prg(16'h8000, 19'h00000, "319: tras el reset los registros vuelven a 0");

    // ================================================= 286: PRG 128 KB, CHR 64 KB
    back_to_menu;
    start_game12(12'd286, 4'd0, 5'b00111, 8'd7, 8'd0);
    expect_prg(16'h8000, 19'h1E000, "286: al encender, la última página en $8000");
    expect_prg(16'hE000, 19'h1E000, "286: al encender, la última página en $E000");
    expect_chr(14'h0000, 19'h0F800, "286: al encender, la última página de CHR");
    cpu_write(16'hA010, 8'h00);                        // ventana 0 (A11-A10 = 0), página 0, A4 = 1
    expect_prg(16'h8000, 19'h00000, "286: $A010 = página 0 en $8000");
    cpu_write(16'hA415, 8'h00);                        // ventana 1, página 5
    expect_prg(16'hA000, 19'h0A000, "286: $A415 = página 5 en $A000");
    cpu_write(16'hA81B, 8'h00);                        // ventana 2, página 11
    expect_prg(16'hC000, 19'h16000, "286: $A81B = página 11 en $C000");
    cpu_write(16'hAC0F, 8'h00);                        // sin A4: ignorada
    expect_prg(16'hE000, 19'h1E000, "286: sin A4 no cambia");
    cpu_write(16'h8403, 8'h00);                        // CHR ventana 1 ($0800) = página 3
    expect_chr(14'h0800, 19'h01800, "286: $8403 = CHR 2 KB 3 en $0800");
    expect_chr(14'h0C00, 19'h01C00, "286: la mitad alta de la ventana");
    cpu_write(16'h8C3F, 8'h00);                        // CHR ventana 3 ($1800) = página 31
    expect_chr(14'h1800, 19'h0F800, "286: $8C3F = CHR 2 KB 31 en $1800");
    cpu_write(16'h9403, 8'h00);                        // $9000-$9FFF: nada
    expect_chr(14'h0800, 19'h01800, "286: $9403 no escribe");

    // ================================================= 268: PRG 512 KB, CHR 256 KB
    back_to_menu;
    start_game12(12'd268, 4'd0, 5'h1F, 8'd31, 8'd0);
    cpu_write(16'h8000, 8'd6); cpu_write(16'h8001, 8'd3);
    expect_prg(16'h8000, 19'h06000, "268: MMC3: R6 en $8000");
    cpu_write(16'h8000, 8'd7); cpu_write(16'h8001, 8'd5);
    expect_prg(16'hA000, 19'h0A000, "268: MMC3: R7 en $A000");
    expect_prg(16'hC000, 19'h7C000, "268: MMC3: penúltimo en $C000");
    expect_prg(16'hE000, 19'h7E000, "268: MMC3: último en $E000");
    cpu_write(16'h8000, 8'd0); cpu_write(16'h8001, 8'h25);   // R0 = $24 (el bit 0 se ignora)
    expect_chr(14'h0000, 19'h09000, "268: MMC3: R0 en $0000");
    expect_chr(14'h0400, 19'h09400, "268: MMC3: R0 + 1 en $0400");
    cpu_write(16'h6000, 8'h41);                        // X0: D6 = 1 deja pasar X0 D0 como A4
    expect_prg(16'h8000, 19'h26000, "268: X0 = $41: banco 3 con A4 = 1");
    expect_prg(16'hC000, 19'h7C000, "268: X0 = $41: penúltimo igual");
    cpu_write(16'h6003, 8'h80);                        // X3 D7 = 1, D4 = 0: bloquea
    cpu_write(16'h6000, 8'h00);
    expect_prg(16'h8000, 19'h26000, "268: X bloqueados");
    back_to_menu;
    start_game12(12'd268, 4'd0, 5'h1F, 8'd31, 8'd0);
    cpu_write(16'h8000, 8'd6); cpu_write(16'h8001, 8'd3);
    cpu_write(16'h6003, 8'h10);                        // X3 D4 = 1: bancos por X3
    expect_prg(16'h8000, 19'h00000, "268: X3 D4: $8000 = banco 0");
    expect_prg(16'hA000, 19'h02000, "268: X3 D4: $A000 = banco 1");
    expect_prg(16'hC000, 19'h60000, "268: X3 D4: $C000 = banco $30");
    expect_prg(16'hE000, 19'h62000, "268: X3 D4: $E000 = banco $31");
    cpu_write(16'h6002, 8'h05);
    expect_chr(14'h0400, 19'h0A400, "268: X3 D4: CHR = {X2, ventana}");
    cpu_read(16'h6000);
    check(!last_ram_ce, "268: submapper 0: PRG-RAM apagada al encender");
    cpu_write(16'hA001, 8'h80);
    cpu_read(16'h6000);
    check(last_ram_ce && !last_prg_ce, "268: $A001 D7: PRG-RAM encendida");
    cpu_write(16'h6000, 8'h00);
    check(last_ram_ce && last_ram_we, "268: PRG-RAM escribible");
    cpu_write(16'hA001, 8'hC0);
    cpu_write(16'h6000, 8'h00);
    check(!last_ram_we, "268: submapper 0: $A001 D6 protege la escritura");
    // IRQ del MMC3
    cpu_write(16'hC000, 8'd2); cpu_write(16'hC001, 8'd0); cpu_write(16'hE001, 8'd0);
    line; check(irq_n === 1, "268: IRQ cuenta 1");
    line; check(irq_n === 1, "268: IRQ cuenta 2");
    line; check(irq_n === 0, "268: IRQ a la tercera");
    cpu_write(16'hE000, 8'd0); #100;
    check(irq_n === 1, "268: $E000 reconoce la IRQ");
    back_to_menu;
    start_game12(12'd268, 4'd1, 5'h1F, 8'd31, 8'd0);
    cpu_read(16'h6000);
    check(!last_ram_ce, "268: submapper 1 sin batería: sin PRG-RAM");
    cpu_write(16'hA001, 8'h80);
    cpu_read(16'h6000);
    check(!last_ram_ce, "268: submapper 1 sin batería: sin PRG-RAM ni con $A001 D7");
    ram_write(16'h6000, 0, "268: submapper 1 sin batería: no se escribe");
    // submapper 1 (MINDKIDS): los registros exteriores en $5000-$5FFF, no en $6000
    cpu_write(16'h8000, 8'd6); cpu_write(16'h8001, 8'd3);
    cpu_write(16'h6000, 8'h41);
    expect_prg(16'h8000, 19'h06000, "268 sub 1: $6000 ya no es X0");
    cpu_write(16'h5000, 8'h41);
    expect_prg(16'h8000, 19'h26000, "268 sub 1: X0 = $41 en $5000");
    cpu_write(16'h5A03, 8'h10);                        // cualquier dirección de $5000-$5FFF: X3 por A1-A0
    expect_prg(16'hC000, 19'h60000, "268 sub 1: X3 D4 en $5A03");
    cpu_write(16'h5003, 8'h80);                        // bloquea
    cpu_write(16'h5000, 8'h00);
    expect_prg(16'h8000, 19'h26000, "268 sub 1: X bloqueados");
    back_to_menu;
    start_game12(12'd268, 4'd1, 5'h1F, 8'd31, 8'h02);
    cpu_read(16'h6000);
    check(last_ram_ce, "268: submapper 1 con batería: PRG-RAM siempre encendida para leer");
    cpu_write(16'h6000, 8'h00);
    check(!last_ram_we, "268: submapper 1: sin $A001 D7 no se escribe");
    cpu_write(16'hA001, 8'hC0);
    cpu_write(16'h6000, 8'h00);
    check(last_ram_we, "268: submapper 1: D6 no protege (Mesen2)");
    back_to_menu;

    if (errors) $fatal(1, "tb_nes20: %0d errores", errors);
    $display("OK: mappers 319, 286 y 268");
    $finish;
end
endmodule
