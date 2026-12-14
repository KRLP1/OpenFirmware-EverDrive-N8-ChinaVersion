// tb_nsf.v — el mapper del 107.RBF (mapper_nsf.v): bancos de 4 KiB, chips de sonido (VRC6, 5B, N163, MMC5) con su
// ganancia y solo si el NSF los declara, multiplicador y ExRAM del MMC5, la RAM del reproductor en $5400 y los
// registros de canales $5800-$5802. GPL-3.0-or-later.
`timescale 1ns/1ps
module tb;
  reg [14:0] cpu_a = 0; reg [7:0] cpu_d = 0; reg romsel_n = 1, cpu_rw = 1, m2 = 0;
  reg [13:0] ppu_a = 0; reg [7:0] cfg = 8'h80; reg rst = 1, clk = 0;
  wire [18:10] prg_a, chr_a; wire prg_rom_en, prg_ram_en, prg_wr, chr_en, chr_wr, ciram_en, ciram_a10, irq;
  wire [7:0] dout, doe; wire [9:0] snd;
  always #10 clk = ~clk;
  mapper_nsf dut (.cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw), .m2(m2), .ppu_a(ppu_a),
    .ppu_rd_n(1'b1), .ppu_wr_n(1'b1), .cfg(cfg), .rst(rst), .clk(clk), .map_id(8'd31), .chr_size(6'd0),
    .prg_a(prg_a), .prg_rom_en(prg_rom_en), .prg_ram_en(prg_ram_en), .prg_wr(prg_wr), .chr_a(chr_a), .chr_en(chr_en),
    .chr_wr(chr_wr), .ciram_en(ciram_en), .ciram_a10(ciram_a10), .irq(irq), .cpu_dout(dout), .cpu_doe(doe), .snd(snd));
  task ciclo(input [15:0] a, input [7:0] d, input rw); begin cpu_a = a[14:0]; romsel_n = !a[15]; cpu_d = d; cpu_rw = rw; #200; m2 = 1; #300; m2 = 0; #50; cpu_rw = 1; end endtask
  task W(input [15:0] a, input [7:0] d); ciclo(a, d, 0); endtask
  task idle(input integer n); integer k; begin for (k = 0; k < n; k = k + 1) ciclo(16'h0000, 0, 1); end endtask
  integer k, mx, mn, fallos = 0;
  task medir(input integer n); integer j; begin mx = 0; mn = 1023; for (j = 0; j < n; j = j + 1) begin ciclo(16'h0000, 0, 1); if (snd > mx) mx = snd; if (snd < mn) mn = snd; end end endtask
  task ok(input c, input [8*40:1] msg); begin if (!c) begin fallos = fallos + 1; $display("FALLO %0s", msg); end else $display("bien  %0s", msg); end endtask
  initial begin
    ciclo(0,0,1); rst = 0;
    // bancos
    cpu_a = 15'h7000; romsel_n = 0; #5; ok(prg_a == {7'h7F, 2'b00}, "F000 = banco 127 al encender");
    W(16'h5FF8, 8'h05); cpu_a = 15'h0400; romsel_n = 0; #5; ok(prg_a == {7'h05, 2'b01}, "5FF8 -> 8000 banco 5");
    W(16'h5FFF, 8'h22); cpu_a = 15'h7C00; romsel_n = 0; #5; ok(prg_a == {7'h22, 2'b11}, "5FFF -> F000 banco 0x22");
    // lectura de los bancos ($5FF6-$5FFF, PR #31): el reproductor aprende el banco real tras INIT
    cpu_rw = 1; romsel_n = 1; cpu_a = 15'h5FF8; #5; ok(doe == 8'hFF && dout == 8'h05, "lee 5FF8 = 05");
    cpu_a = 15'h5FFF; #5; ok(doe == 8'hFF && dout == 8'h22, "lee 5FFF = 22");
    cpu_a = 15'h5FF7; romsel_n = 1; #5; ok(doe == 8'h00, "5FF7 (solo FDS) no se conduce");
    cpu_a = 15'h5FF5; #5; ok(doe == 8'h00, "5FF5 no se conduce");
    cpu_rw = 0; cpu_a = 15'h5FF8; #5; ok(doe == 8'h00, "5FF8 no se conduce al escribir"); cpu_rw = 1;
    // sin chips: nada suena
    cfg = 8'h80; W(16'h9000, 8'h8F); W(16'h9001, 8'h40); W(16'h9002, 8'h80); medir(400); ok(mx == 0, "VRC6 no declarado: silencio");
    // VRC6
    cfg = 8'h84; W(16'h9000, 8'h8F); W(16'h9001, 8'h40); W(16'h9002, 8'h80); medir(400);
    $display("      VRC6 pulso: %0d..%0d (esperado 15*8*339/256 = %0d)", mn, mx, 15*8*339/256); ok(mx == 15*8*339/256, "VRC6 suena con su ganancia");
    // $5804: el silencio de la pausa (nsfplay.s) deja la salida en reposo sin tocar el chip
    W(16'h5804, 8'h01); medir(400); ok(mx == 0 && mn == 0, "pausa ($5804 = 1): VRC6 en silencio");
    W(16'h5804, 8'h00); medir(400); ok(mx == 15*8*339/256, "sin pausa: el VRC6 sigue igual");
    W(16'h9002, 8'h00); medir(50);
    // 5B: tono A, volumen 15
    cfg = 8'hC0; W(16'hC000, 8'h00); W(16'hE000, 8'h40); W(16'hC000, 8'h07); W(16'hE000, 8'h3E); W(16'hC000, 8'h08); W(16'hE000, 8'h0F);
    medir(3000); $display("      5B: %0d..%0d", mn, mx); ok(mx > 100, "5B suena");
    W(16'hC000, 8'h08); W(16'hE000, 8'h00); medir(20);
    // N163: canal 7 con onda
    cfg = 8'hA0; W(16'hF800, 8'h80); for (k = 0; k < 16; k = k + 1) W(16'h4800, k < 8 ? 8'hFF : 8'h00);
    W(16'hF800, 8'hF8); W(16'h4800, 8'h00); W(16'h4800, 8'h00); W(16'h4800, 8'h20); W(16'h4800, 8'h00); W(16'h4800, 8'hE0); W(16'h4800, 8'h00); W(16'h4800, 8'h00); W(16'h4800, 8'h0F);
    medir(3000); $display("      N163: %0d..%0d", mn, mx); ok(mx > 520 && mn < 504, "N163 suena alrededor de 512");
    W(16'h5804, 8'h01); idle(4); medir(3000); ok(mx == 512 && mn == 512, "pausa: N163 quieto en su reposo (512)");
    W(16'h5804, 8'h00); medir(3000); ok(mx > 520 && mn < 504, "sin pausa: el N163 sigue sonando");
    W(16'h5804, 8'h01); rst = 1; ciclo(0,0,1); rst = 0; idle(4); medir(3000); ok(mx > 520, "el reset quita la pausa");
    // lectura del puerto N163
    W(16'hF800, 8'h00); ciclo(16'h4800, 0, 1); ok(doe == 8'hFF, "N163: $4800 se lee");
    // MMC5: pulso 1
    cfg = 8'h90; W(16'h5015, 8'h03); W(16'h5000, 8'hBF); W(16'h5002, 8'h40); W(16'h5003, 8'h08); medir(2000); $display("      MMC5: %0d..%0d", mn, mx); ok(mx == 30*760/256, "MMC5 suena con su ganancia");
    W(16'h5205, 8'd13); W(16'h5206, 8'd21); cpu_a = 15'h5205; romsel_n = 1; cpu_rw = 1; #5; ok(doe == 8'hFF && dout == 8'd17, "multiplicador bajo (273)");
    cpu_a = 15'h5206; #5; ok(dout == 8'd1, "multiplicador alto");
    cpu_a = 15'h5C10; romsel_n = 1; cpu_rw = 0; #5; ok(prg_a == 9'd8, "ExRAM a la PRG-RAM 0x2000"); cpu_rw = 1;
    cfg = 8'h80; cpu_a = 15'h5C10; #5; m2 = 1; #5; ok(!prg_ram_en, "sin MMC5: sin ExRAM"); m2 = 0;
    cpu_a = 15'h5400; romsel_n = 1; cpu_rw = 0; #5; m2 = 1; #5; ok(prg_ram_en && prg_a == 9'd9, "RAM del reproductor en $5400"); m2 = 0; cpu_rw = 1;
    cpu_a = 15'h57FF; #5; m2 = 1; #5; ok(prg_ram_en && prg_a == 9'd9, "hasta $57FF"); m2 = 0;
    // canales: VRC6 P1 encendido con volumen
    cfg = 8'hF4; W(16'h9003, 0); W(16'h9000, 8'h0A); W(16'h9002, 8'h80); W(16'hA000, 8'h00); W(16'hA002, 8'h80); W(16'hB000, 8'h05); W(16'hB002, 8'h80);
    cpu_a = 15'h5800; romsel_n = 1; cpu_rw = 1; #5; ok(doe == 8'hFF && dout[2:0] == 3'b101, "VRC6: P1 y sierra encendidos, P2 sin volumen");
    W(16'h9003, 1); cpu_a = 15'h5800; #5; ok(dout[2:0] == 0, "VRC6 detenido: nada");
    W(16'hC000, 7); W(16'hE000, 8'h3E); W(16'hC000, 8); W(16'hE000, 8'h0C); cpu_a = 15'h5800; romsel_n = 1; #5; $display("      5B act %b mix %h v0 %h sel %h e5b %b", dout, dut.b5mix, dut.b5v0, dut.b5sel, dut.e_5b); ok(dout[5:3] == 3'b001, "5B: canal A");
    W(16'h5015, 3); W(16'h5000, 8'h3F); W(16'h5004, 8'h30); W(16'h5011, 8'h40); cpu_a = 15'h5800; #5; ok(dout[7:6] == 2'b01, "MMC5: P1 si, P2 sin volumen");
    cpu_a = 15'h5801; #5; ok(dout[0] == 1, "MMC5 PCM");
    W(16'hF800, 8'h7F); W(16'h4800, 8'h10); W(16'hF800, 8'h7F); W(16'h4800, 8'h1F); W(16'hF800, 8'h77); W(16'h4800, 8'h08); W(16'hF800, 8'h6F); W(16'h4800, 8'h00);
    cpu_a = 15'h5802; romsel_n = 1; #5; $display("      N163 act %b", dout); ok(dout == 8'hC0, "N163: 2 canales (6 y 7) con volumen");
    $display("fallos: %0d", fallos); $finish;
  end
endmodule
