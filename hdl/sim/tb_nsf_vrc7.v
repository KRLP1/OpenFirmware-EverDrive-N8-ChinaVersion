// tb_nsf_vrc7.v — el mapper del 108.RBF (mapper_nsf_vrc7.v): el VRC7 del reproductor suena muestra a muestra igual que
// el del mapper 85 (mapper_vrc7.v) con las mismas escrituras en $9010/$9030, los otros chips no existen, los niveles
// de los canales FM en $5838-$583D y $5803, y los bancos y la RAM del reproductor como en el 107. GPL-3.0-or-later.
`timescale 1ns/1ps
module tb;
  reg [14:0] cpu_a = 0; reg [7:0] cpu_d = 0; reg romsel_n = 1, cpu_rw = 1, m2 = 0;
  reg [13:0] ppu_a = 0; reg [7:0] cfg = 8'h80; reg rst = 1, clk = 0;
  wire [18:10] prg_a, chr_a; wire prg_rom_en, prg_ram_en, prg_wr, chr_en, chr_wr, ciram_en, ciram_a10, irq;
  wire [7:0] dout, doe; wire [9:0] snd;
  wire [18:10] r_prg_a, r_chr_a; wire r_x0, r_x1, r_x2, r_x3, r_x4, r_x5, r_x6, r_irq; wire [9:0] r_snd;
  always #10 clk = ~clk;
  mapper_nsf_vrc7 dut (.cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw), .m2(m2), .ppu_a(ppu_a),
    .ppu_rd_n(1'b1), .ppu_wr_n(1'b1), .cfg(cfg), .rst(rst), .clk(clk), .map_id(8'd31), .chr_size(6'd0),
    .prg_a(prg_a), .prg_rom_en(prg_rom_en), .prg_ram_en(prg_ram_en), .prg_wr(prg_wr), .chr_a(chr_a), .chr_en(chr_en),
    .chr_wr(chr_wr), .ciram_en(ciram_en), .ciram_a10(ciram_a10), .irq(irq), .cpu_dout(dout), .cpu_doe(doe), .snd(snd));
  // referencia: el VRC7 del mapper 85, con las mismas escrituras
  mapper_vrc7 ref (.cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw), .m2(m2), .ppu_a(ppu_a),
    .ppu_rd_n(1'b1), .ppu_wr_n(1'b1), .cfg(8'h80), .rst(rst), .clk(clk), .map_id(8'd85),
    .prg_a(r_prg_a), .prg_rom_en(r_x0), .prg_ram_en(r_x1), .prg_wr(r_x2), .chr_a(r_chr_a), .chr_en(r_x3),
    .chr_wr(r_x4), .ciram_en(r_x5), .ciram_a10(r_x6), .irq(r_irq), .snd(r_snd));
  integer distintas = 0, muestras = 0, no_reposo = 0;
  reg comparar = 0;
  // se mira medio ns después del flanco: el FDS cambia con M2 y, si su flanco cae justo en el de clk, el orden de
  // los eventos del simulador daría una muestra distinta sin que el hardware lo sea
  always @(posedge clk) if (comparar) begin
    #0.5;
    muestras = muestras + 1;
    if (snd != r_snd) distintas = distintas + 1;
    if (snd != 10'd512) no_reposo = no_reposo + 1;
  end
  task ciclo(input [15:0] a, input [7:0] d, input rw); begin cpu_a = a[14:0]; romsel_n = !a[15]; cpu_d = d; cpu_rw = rw; #200; m2 = 1; #300; m2 = 0; #59; cpu_rw = 1; end endtask
  task W(input [15:0] a, input [7:0] d); ciclo(a, d, 0); endtask
  task idle(input integer n); integer k; begin for (k = 0; k < n; k = k + 1) ciclo(16'h0000, 0, 1); end endtask
  // registro del VRC7 con las esperas del chip real (6 ciclos tras el índice, 42 tras el dato)
  task FM(input [7:0] r, input [7:0] d); begin W(16'h9010, r); idle(6); W(16'h9030, d); idle(42); end endtask
  task leer(input [15:0] a); begin cpu_a = a[14:0]; romsel_n = !a[15]; cpu_rw = 1; #5; end endtask
  integer k, mudo_mal, fallos = 0;
  task ok(input c, input [8*48:1] msg); begin if (!c) begin fallos = fallos + 1; $display("FALLO %0s", msg); end else $display("bien  %0s", msg); end endtask
  initial begin
    ciclo(0,0,1); rst = 0;
    // bancos y RAM del reproductor, como en el 107
    leer(16'hF000); ok(prg_a == {7'h7F, 2'b00}, "F000 = banco 127 al encender");
    W(16'h5FF8, 8'h05); leer(16'h8400); ok(prg_a == {7'h05, 2'b01}, "5FF8 -> 8000 banco 5");
    W(16'h5FF8, 8'h00);
    cpu_a = 15'h5400; romsel_n = 1; cpu_rw = 0; #5; m2 = 1; #5; ok(prg_ram_en && prg_a == 9'd9, "RAM del reproductor en $5400"); m2 = 0; cpu_rw = 1;
    cpu_a = 15'h5C10; romsel_n = 1; #5; m2 = 1; #5; ok(!prg_ram_en, "sin ExRAM del MMC5"); m2 = 0;
    // los otros chips no existen: VRC6, 5B, N163 y MMC5 no suenan aunque cfg los marque
    cfg = 8'hF4; W(16'h9000, 8'h8F); W(16'h9001, 8'h40); W(16'h9002, 8'h80);
    W(16'hC000, 8'h07); W(16'hE000, 8'h3E); W(16'hC000, 8'h08); W(16'hE000, 8'h0F);
    W(16'h5015, 8'h03); W(16'h5000, 8'hBF); W(16'h5002, 8'h40); W(16'h5003, 8'h08);
    idle(300); ok(snd == 10'd512, "VRC6/5B/MMC5 no suenan: reposo 512");
    W(16'h5205, 8'd13); W(16'h5206, 8'd21); leer(16'h5205); ok(doe == 8'h00, "sin multiplicador del MMC5");
    leer(16'h4800); ok(doe == 8'h00, "sin puerto del N163");
    W(16'h9002, 8'h00); W(16'hC000, 8'h08); W(16'hE000, 8'h00); W(16'h5015, 8'h00); cfg = 8'h80;
    leer(16'h5838); ok(doe == 8'hFF && dout == 0, "FM 0 sin tecla: nivel 0");
    // música: instrumentos, volúmenes, teclas (el mismo guion en los dos)
    comparar = 1;
    FM(8'h00, 8'h21); FM(8'h01, 8'h21); FM(8'h02, 8'h1A); FM(8'h03, 8'h07); FM(8'h04, 8'hF0); FM(8'h05, 8'hF4); FM(8'h06, 8'h00); FM(8'h07, 8'h00);
    // volúmenes (D3-D0) 0, 4, 8, 15, 13 y 2, con instrumentos distintos (D7-D4)
    FM(8'h30, 8'h00); FM(8'h31, 8'h24); FM(8'h32, 8'h38); FM(8'h33, 8'h4F); FM(8'h34, 8'h5D); FM(8'h35, 8'h02);
    for (k = 0; k < 6; k = k + 1) FM(8'h10 + k, 8'h80 + 16 * k);
    for (k = 0; k < 6; k = k + 1) FM(8'h20 + k, 8'h18 + (k & 1));
    idle(3000);
    // $5804: la pausa calla la salida (reposo 512) sin tocar el chip: al quitarla sigue igual que el mapper 85
    comparar = 0; W(16'h5804, 8'h01); idle(2); mudo_mal = 0;
    for (k = 0; k < 600; k = k + 1) begin ciclo(16'h0000, 0, 1); if (snd != 10'd512) mudo_mal = mudo_mal + 1; end
    ok(mudo_mal == 0, "pausa ($5804 = 1): reposo 512");
    W(16'h5804, 8'h00); idle(2); comparar = 1;
    leer(16'h5838); ok(dout == 2'd3, "FM 0 volumen 0 (el mayor): nivel 3");
    leer(16'h5839); ok(dout == 2'd3, "FM 1 volumen 4: nivel 3");
    leer(16'h583A); ok(dout == 2'd2, "FM 2 volumen 8: nivel 2");
    leer(16'h583B); ok(dout == 2'd0, "FM 3 volumen 15: nivel 0");
    leer(16'h583C); ok(dout == 2'd1, "FM 4 volumen 13 (0x5D): nivel 1");
    leer(16'h5803); $display("      $5803 = %b", dout); ok(doe == 8'hFF && dout == 8'b0011_0111, "$5803: canales 0, 1, 2, 4 y 5");
    leer(16'h5800); ok(dout == 8'h00, "$5800: nada (sin VRC6, 5B, MMC5)");
    FM(8'h22, 8'h08); leer(16'h583A); ok(dout == 2'd0, "FM 2 tecla soltada: nivel 0");
    leer(16'h5803); ok(dout == 8'b0011_0011, "$5803 sin el canal 2");
    idle(3000);
    // las teclas soltadas, como al empezar una pista en nsfplay.s (sin esperas: $9010 y $9030 seguidos)
    for (k = 5; k >= 0; k = k - 1) begin W(16'h9010, 8'h20 + k); W(16'h9030, 8'h00); end
    leer(16'h5803); ok(dout == 0, "teclas soltadas: $5803 = 0");
    idle(4000);
    comparar = 0;
    $display("      %0d muestras de clk comparadas, %0d fuera del reposo, %0d distintas del mapper 85", muestras, no_reposo, distintas);
    ok(no_reposo > 10000, "el VRC7 suena");
    ok(distintas == 0, "suena igual que el VRC7 del mapper 85");
    // reset (vuelta al OS): todo a cero
    rst = 1; ciclo(0,0,1); rst = 0; leer(16'h5839); ok(dout == 0, "reset: niveles a 0");
    $display("fallos: %0d", fallos); $finish;
  end
endmodule
