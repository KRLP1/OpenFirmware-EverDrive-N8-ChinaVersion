// tb_nsf_fds.v — el mapper del 109.RBF (mapper_nsf_fds.v): el FDS del reproductor suena muestra a muestra igual que el
// del 254.RBF (mapper_fds.v) con las mismas escrituras en $4040-$408A, los otros chips no existen, el nivel del canal
// en $583E, los bancos de $5FF6-$5FFF, la RAM de $6000-$DFFF en la SRAM PRG (y $E000-$FFFF de solo lectura) y la RAM
// del reproductor como en el 107. GPL-3.0-or-later.
`timescale 1ns/1ps
module tb;
  reg [14:0] cpu_a = 0; reg [7:0] cpu_d = 0; reg romsel_n = 1, cpu_rw = 1, m2 = 0;
  reg [13:0] ppu_a = 0; reg [7:0] cfg = 8'h80; reg rst = 1, clk = 0;
  wire [18:10] prg_a, chr_a; wire prg_rom_en, prg_ram_en, prg_wr, chr_en, chr_wr, ciram_en, ciram_a10, irq;
  wire [7:0] dout, doe; wire [9:0] snd;
  wire [18:10] r_prg_a, r_chr_a; wire r_x0, r_x1, r_x2, r_x3, r_x4, r_x5, r_x6, r_irq; wire [9:0] r_snd;
  wire [7:0] r_dout, r_doe;
  always #10 clk = ~clk;
  mapper_nsf_fds dut (.cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw), .m2(m2), .ppu_a(ppu_a),
    .ppu_rd_n(1'b1), .ppu_wr_n(1'b1), .cfg(cfg), .rst(rst), .clk(clk), .map_id(8'd31), .chr_size(6'd0),
    .prg_a(prg_a), .prg_rom_en(prg_rom_en), .prg_ram_en(prg_ram_en), .prg_wr(prg_wr), .chr_a(chr_a), .chr_en(chr_en),
    .chr_wr(chr_wr), .ciram_en(ciram_en), .ciram_a10(ciram_a10), .irq(irq), .cpu_dout(dout), .cpu_doe(doe), .snd(snd));
  // referencia: el sonido del FDS del 254.RBF, con las mismas escrituras
  mapper_fds ref (.cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw), .m2(m2), .ppu_a(ppu_a),
    .ppu_rd_n(1'b1), .ppu_wr_n(1'b1), .cfg(8'h80), .rst(rst), .clk(clk), .map_id(8'd254), .chr_size(6'd0),
    .prg_a(r_prg_a), .prg_rom_en(r_x0), .prg_ram_en(r_x1), .prg_wr(r_x2), .chr_a(r_chr_a), .chr_en(r_x3),
    .chr_wr(r_x4), .ciram_en(r_x5), .ciram_a10(r_x6), .irq(r_irq), .cpu_dout(r_dout), .cpu_doe(r_doe), .snd(r_snd));
  integer distintas = 0, muestras = 0, no_cero = 0;
  reg comparar = 0;
  // se mira medio ns después del flanco: el FDS cambia con M2 y, si su flanco cae justo en el de clk, el orden de
  // los eventos del simulador daría una muestra distinta sin que el hardware lo sea
  always @(posedge clk) if (comparar) begin
    #0.5;
    muestras = muestras + 1;
    if (snd != r_snd) distintas = distintas + 1;
    if (snd != 10'd0) no_cero = no_cero + 1;
  end
  task ciclo(input [15:0] a, input [7:0] d, input rw); begin cpu_a = a[14:0]; romsel_n = !a[15]; cpu_d = d; cpu_rw = rw; #200; m2 = 1; #300; m2 = 0; #59; cpu_rw = 1; end endtask
  task W(input [15:0] a, input [7:0] d); ciclo(a, d, 0); endtask
  task idle(input integer n); integer k; begin for (k = 0; k < n; k = k + 1) ciclo(16'h0000, 0, 1); end endtask
  task leer(input [15:0] a); begin cpu_a = a[14:0]; romsel_n = !a[15]; cpu_rw = 1; #5; end endtask
  // acceso con M2 alto (para mirar prg_rom_en / prg_wr fuera de /ROMSEL)
  task mira(input [15:0] a, input rw); begin cpu_a = a[14:0]; romsel_n = !a[15]; cpu_rw = rw; #5; m2 = 1; #5; end endtask
  task suelta; begin m2 = 0; cpu_rw = 1; #5; end endtask
  integer k, mudo_mal, fallos = 0;
  task ok(input c, input [8*56:1] msg); begin if (!c) begin fallos = fallos + 1; $display("FALLO %0s", msg); end else $display("bien  %0s", msg); end endtask
  initial begin
    ciclo(0,0,1); rst = 0;
    // bancos: $5FF8-$5FFF como en el 107 y, además, $5FF6/$5FF7 para $6000/$7000
    leer(16'hF000); ok(prg_a == {7'h7F, 2'b00}, "F000 = banco 127 al encender");
    W(16'h5FF8, 8'h05); leer(16'h8400); ok(prg_a == {7'h05, 2'b01}, "5FF8 -> 8000 banco 5");
    W(16'h5FF6, 8'h21); W(16'h5FF7, 8'h22);
    mira(16'h6800, 1); ok(prg_rom_en && !prg_ram_en && prg_a == {7'h21, 2'b10}, "5FF6 -> 6000 banco 0x21 (SRAM PRG)"); suelta;
    mira(16'h7C00, 1); ok(prg_rom_en && prg_a == {7'h22, 2'b11}, "5FF7 -> 7000 banco 0x22"); suelta;
    // lectura de los bancos (PR #31): en el 109 también $5FF6/$5FF7
    mira(16'h5FF6, 1); ok(doe == 8'hFF && dout == 8'h21, "lee 5FF6 = 21"); suelta;
    mira(16'h5FF7, 1); ok(doe == 8'hFF && dout == 8'h22, "lee 5FF7 = 22"); suelta;
    mira(16'h5FF8, 1); ok(doe == 8'hFF && dout == 8'h05, "lee 5FF8 = 05"); suelta;
    leer(16'h6000); ok(!prg_rom_en, "6000 sin M2: SRAM PRG sin habilitar"); 
    // escrituras: $6000-$DFFF sí, $E000-$FFFF no
    mira(16'h6123, 0); ok(prg_wr && prg_rom_en, "escritura en 6123 (SRAM PRG)"); suelta;
    mira(16'h8123, 0); ok(prg_wr && prg_rom_en, "escritura en 8123"); suelta;
    mira(16'hD123, 0); ok(prg_wr && prg_rom_en, "escritura en D123"); suelta;
    mira(16'hE123, 0); ok(!prg_wr, "E123 de solo lectura"); suelta;
    mira(16'hF123, 0); ok(!prg_wr, "F123 de solo lectura"); suelta;
    // la RAM del reproductor y nada del MMC5
    mira(16'h5400, 0); ok(prg_ram_en && !prg_rom_en && prg_wr && prg_a == 9'd9, "RAM del reproductor en $5400"); suelta;
    mira(16'h5C10, 0); ok(!prg_ram_en && !prg_wr, "sin ExRAM del MMC5"); suelta;
    mira(16'h4800, 0); ok(!prg_wr && !prg_ram_en, "4800 nada"); suelta;
    // los otros chips no existen aunque cfg los marque
    cfg = 8'hF4; W(16'h9000, 8'h8F); W(16'h9001, 8'h40); W(16'h9002, 8'h80);
    W(16'hC000, 8'h07); W(16'hE000, 8'h3E); W(16'hC000, 8'h08); W(16'hE000, 8'h0F);
    W(16'h5015, 8'h03); W(16'h5000, 8'hBF); W(16'h5002, 8'h40); W(16'h5003, 8'h08);
    idle(300); ok(snd == 10'd0, "VRC6/5B/MMC5 no suenan");
    W(16'h5205, 8'd13); W(16'h5206, 8'd21); leer(16'h5205); ok(doe == 8'h00, "sin multiplicador del MMC5");
    leer(16'h4800); ok(doe == 8'h00, "sin puerto del N163");
    W(16'h9002, 8'h00); W(16'h5015, 8'h00); cfg = 8'h80;
    leer(16'h583E); ok(doe == 8'hFF && dout == 0, "FDS sin volumen: nivel 0");
    // música (el mismo guion en los dos): la onda, el modulador y las envolventes
    comparar = 1;
    W(16'h4089, 8'h80);
    for (k = 0; k < 64; k = k + 1) W(16'h4040 + k, (k < 32) ? k * 2 : 63 - (k - 32) * 2);
    W(16'h4089, 8'h00); W(16'h408A, 8'hE8);
    W(16'h4087, 8'h80); for (k = 0; k < 32; k = k + 1) W(16'h4088, k & 7);
    W(16'h4084, 8'h88); W(16'h4085, 8'h00); W(16'h4086, 8'h40); W(16'h4087, 8'h00);
    W(16'h4080, 8'hA0);                            // volumen fijo 32
    W(16'h4082, 8'h80); W(16'h4083, 8'h03);
    idle(4000);
    // $5804: la pausa calla la salida (0) sin tocar el chip: al quitarla sigue igual que el 254
    comparar = 0; W(16'h5804, 8'h01); idle(2); mudo_mal = 0;
    for (k = 0; k < 600; k = k + 1) begin ciclo(16'h0000, 0, 1); if (snd != 10'd0) mudo_mal = mudo_mal + 1; end
    ok(mudo_mal == 0, "pausa ($5804 = 1): salida a 0");
    W(16'h5804, 8'h00); idle(2); comparar = 1;
    leer(16'h583E); ok(dout == 2'd3, "FDS volumen 32: nivel 3");
    W(16'h4080, 8'h88);                            // ganancia 8
    leer(16'h583E); ok(dout == 2'd1, "FDS ganancia 8: nivel 1");
    W(16'h4080, 8'h05);                            // envolvente que baja
    idle(6000);
    W(16'h4089, 8'h02); idle(2000);
    W(16'h4083, 8'h83); leer(16'h583E); ok(dout == 2'd0, "FDS onda parada: nivel 0");
    idle(1000);
    comparar = 0;
    $display("      %0d muestras de clk comparadas, %0d distintas de 0, %0d distintas del 254", muestras, no_cero, distintas);
    ok(no_cero > 10000, "el FDS suena");
    ok(distintas == 0, "suena igual que el FDS del 254.RBF");
    // reset (vuelta al OS): bancos y nivel
    rst = 1; ciclo(0,0,1); rst = 0;
    mira(16'h6000, 1); ok(prg_a == 9'd0, "reset: 5FF6 a 0"); suelta;
    leer(16'h583E); ok(dout == 0, "reset: nivel 0");
    $display("fallos: %0d", fallos); $finish;
  end
endmodule
