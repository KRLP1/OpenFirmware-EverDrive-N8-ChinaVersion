// tb_nsf_multi.v — el mapper del 124.RBF (mapper_nsf_multi.v): los seis chips a la vez. Cada chip solo suena igual,
// muestra a muestra, que en su RBF (107.RBF el VRC6, el MMC5, el N163 y el 5B, 109.RBF el FDS, 108.RBF el VRC7) en la
// escala de la mezcla; juntos son la suma; el $9010 no le llega al VRC6 ni el $F800 del N163 al 5B; la memoria es la
// del 107 ($8000-$FFFF de solo lectura, PRG-RAM en $6000, sin $5FF6/$5FF7) y los niveles de las barras. GPL-3.0-or-later.
`timescale 1ns/1ps
module tb;
  reg [14:0] cpu_a = 0; reg [7:0] cpu_d = 0; reg romsel_n = 1, cpu_rw = 1, m2 = 0;
  reg [7:0] cfg = 8'h80; reg rst = 1, clk = 0;
  wire [18:10] prg_a, chr_a; wire prg_rom_en, prg_ram_en, prg_wr, chr_en, chr_wr, ciram_en, ciram_a10, irq;
  wire [7:0] dout, doe; wire [9:0] snd;
  wire [9:0] s107, s254, s108; wire [7:0] d107, e107;
  always #10 clk = ~clk;
  mapper_nsf_multi dut (.cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw), .m2(m2), .ppu_a(14'd0),
    .ppu_rd_n(1'b1), .ppu_wr_n(1'b1), .cfg(cfg), .rst(rst), .clk(clk), .map_id(8'd31), .chr_size(6'd0),
    .prg_a(prg_a), .prg_rom_en(prg_rom_en), .prg_ram_en(prg_ram_en), .prg_wr(prg_wr), .chr_a(chr_a), .chr_en(chr_en),
    .chr_wr(chr_wr), .ciram_en(ciram_en), .ciram_a10(ciram_a10), .irq(irq), .cpu_dout(dout), .cpu_doe(doe), .snd(snd));
  mapper_nsf r107 (.cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw), .m2(m2), .ppu_a(14'd0),
    .ppu_rd_n(1'b1), .ppu_wr_n(1'b1), .cfg(cfg), .rst(rst), .clk(clk), .map_id(8'd31), .chr_size(6'd0),
    .cpu_dout(d107), .cpu_doe(e107), .snd(s107));
  mapper_nsf_fds r254 (.cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw), .m2(m2), .ppu_a(14'd0),
    .ppu_rd_n(1'b1), .ppu_wr_n(1'b1), .cfg(8'h80), .rst(rst), .clk(clk), .map_id(8'd31), .chr_size(6'd0), .snd(s254));
  mapper_nsf_vrc7 r108 (.cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw), .m2(m2), .ppu_a(14'd0),
    .ppu_rd_n(1'b1), .ppu_wr_n(1'b1), .cfg(8'h80), .rst(rst), .clk(clk), .map_id(8'd31), .chr_size(6'd0), .snd(s108));
  task ciclo(input [15:0] a, input [7:0] d, input rw); begin cpu_a = a[14:0]; romsel_n = !a[15]; cpu_d = d; cpu_rw = rw; #200; m2 = 1; #300; m2 = 0; #59; cpu_rw = 1; end endtask
  task W(input [15:0] a, input [7:0] d); ciclo(a, d, 0); endtask
  task leer(input [15:0] a); begin cpu_a = a[14:0]; romsel_n = !a[15]; cpu_rw = 1; #5; end endtask
  task mira(input [15:0] a, input rw); begin cpu_a = a[14:0]; romsel_n = !a[15]; cpu_rw = rw; #5; m2 = 1; #5; end endtask
  task suelta; begin m2 = 0; cpu_rw = 1; #5; end endtask
  integer k, fallos = 0, mal, mx, mn, esp, sal, fmx;
  // La mezcla esperada: la del 107 (con el N163 de 512 a 0), el FDS x 43 / 256 y el VRC7 x 547 / 256 sobre 328, con dos pasos de
  // redondeo como mucho. El motor del FDS y la mezcla van por pasos y salen 1 o 2 ciclos de CPU después; el del VRC7,
  // unos 5: vale lo esperado en cualquiera de los `h` últimos ciclos.
  integer h = 3, v7, hist [0:15];
  task compara(input integer n);
    integer j, q, bien;
    begin mal = 0; mx = 0; mn = 1023; fmx = 0;
      for (j = 0; j < n + 16; j = j + 1) begin
        cpu_a = 0; romsel_n = 1; cpu_rw = 1; #200; m2 = 1; #290;
        v7 = s108; v7 = ((v7 - 512) * 547) >>> 8;
        esp = s107; esp = esp - (cfg[5] ? 512 : 0) + 328 + (s254 * 43) / 256 + v7;
        if (esp > 1023) esp = 1023; if (esp < 0) esp = 0;
        for (q = 15; q > 0; q = q - 1) hist[q] = hist[q - 1];
        hist[0] = esp; sal = snd; bien = 0;
        for (q = 0; q < h; q = q + 1) if (sal - hist[q] <= 2 && hist[q] - sal <= 2) bien = 1;
        if (j >= 16 && !bien && s107 != 10'd1023 && !(cfg[5] && s107 == 0)) mal = mal + 1;   // (con el 107 recortado no hay referencia)
        if (snd > mx) mx = snd; if (snd < mn) mn = snd; if (s254 > fmx) fmx = s254;
        #10; m2 = 0; #59;
      end
    end
  endtask
  task ok(input c, input [8*60:1] msg); begin if (!c) begin fallos = fallos + 1; $display("FALLO %0s", msg); end else $display("bien  %0s", msg); end endtask
  task vrc6; begin W(16'h9003, 0); W(16'h9000, 8'h7A); W(16'h9001, 8'h40); W(16'h9002, 8'h81); W(16'hA000, 8'h3F); W(16'hA001, 8'h97); W(16'hA002, 8'h80);
    W(16'hB000, 8'h0C); W(16'hB001, 8'h80); W(16'hB002, 8'h81); end endtask
  task mmc5; begin W(16'h5015, 8'h03); W(16'h5000, 8'hBF); W(16'h5002, 8'h80); W(16'h5003, 8'h08); W(16'h5004, 8'h7A); W(16'h5006, 8'h33); W(16'h5007, 8'h09); end endtask
  task n163; integer j; begin W(16'hF800, 8'h80); for (j = 0; j < 16; j = j + 1) W(16'h4800, j * 8'h11);
    W(16'hF800, 8'hF0); for (j = 0; j < 2; j = j + 1) begin W(16'h4800, 8'h00); W(16'h4800, 0); W(16'h4800, 8'h20 + j * 9); W(16'h4800, 0); W(16'h4800, 8'hE0); W(16'h4800, 0); W(16'h4800, 0); W(16'h4800, 8'h1F); end end endtask
  task fds; integer j; begin W(16'h4023, 8'h83); W(16'h4089, 8'h80); for (j = 0; j < 64; j = j + 1) W(16'h4040 + j, (j < 32) ? j * 2 : 63 - (j - 32) * 2);
    W(16'h4089, 0); W(16'h408A, 8'hE8); W(16'h4087, 8'h80); for (j = 0; j < 32; j = j + 1) W(16'h4088, j & 7);
    W(16'h4084, 8'h88); W(16'h4085, 0); W(16'h4086, 8'h40); W(16'h4087, 0); W(16'h4080, 8'hA0); W(16'h4082, 8'h80); W(16'h4083, 8'h03); end endtask
  task b5; begin W(16'hC000, 8'h00); W(16'hE000, 8'h70); W(16'hC000, 8'h01); W(16'hE000, 8'h01); W(16'hC000, 8'h07); W(16'hE000, 8'h3E); W(16'hC000, 8'h08); W(16'hE000, 8'h0B); end endtask
  integer c7;
  task fm; begin for (c7 = 0; c7 < 6; c7 = c7 + 1) begin W(16'h9010, 8'h30 + c7); W(16'h9030, ((c7 + 1) << 4) | c7); W(16'h9010, 8'h10 + c7); W(16'h9030, 8'h40 + 20 * c7);
    W(16'h9010, 8'h20 + c7); W(16'h9030, 8'h18); end end endtask
  initial begin
    ciclo(0,0,1); rst = 0;
    // memoria: la del 107
    leer(16'hF000); ok(prg_a == {7'h7F, 2'b00}, "F000 = banco 127 al encender");
    W(16'h5FFB, 8'h0D); leer(16'hB400); ok(prg_a == {7'h0D, 2'b01}, "5FFB -> B000 banco 13");
    mira(16'h9002, 0); ok(!prg_wr, "9002: registro, no se escribe en la memoria"); suelta;
    mira(16'hB000, 0); ok(!prg_wr, "B000: registro, no se escribe en la memoria"); suelta;
    mira(16'h6123, 0); ok(prg_ram_en && !prg_rom_en && prg_wr, "6123: PRG-RAM"); suelta;
    mira(16'h5400, 0); ok(prg_ram_en && prg_wr && prg_a == 9'd9, "RAM del reproductor en $5400"); suelta;
    mira(16'h5FFB, 1); ok(doe == 8'hFF && dout == 8'h0D, "lee 5FFB = 0D"); suelta;
    mira(16'h5FF7, 1); ok(doe == 8'h00, "5FF7 no se conduce"); suelta;
    // el FDS solo, siempre encendido
    fds; compara(6000); $display("      FDS: %0d..%0d", mn, mx); ok(mal == 0 && fmx > 900 && mx > 150, "FDS como en el 109.RBF");
    leer(16'h583E); ok(doe == 8'hFF && dout == 3, "FDS: nivel 3 en $583E");
    // los demás, cada uno sobre el FDS y todos juntos
    cfg = 8'h84; vrc6; compara(6000); $display("      + VRC6: %0d..%0d", mn, mx); ok(mal == 0 && mx > 400, "VRC6 + FDS");
    cfg = 8'h90; mmc5; compara(6000); $display("      + MMC5: %0d..%0d", mn, mx); ok(mal == 0 && mx > 200, "MMC5 + FDS");
    cfg = 8'hA0; n163; compara(9000); $display("      + N163: %0d..%0d", mn, mx); ok(mal < 6 && mn < 200, "N163 + FDS");
    rst = 1; ciclo(0,0,1); ciclo(0,0,1); rst = 0; cfg = 8'hC0; b5; compara(9000); $display("      5B: %0d..%0d", mn, mx); ok(mal == 0 && mx > 400, "5B como en el 107.RBF");
    W(16'hF800, 8'h3F); W(16'hE001, 8'h3F); compara(3000); ok(mal != 0, "(el $F800 del N163 si le llega al 5B del 107)");
    rst = 1; ciclo(0,0,1); ciclo(0,0,1); rst = 0; cfg = 8'hC4; b5; vrc6; compara(3000);
    leer(16'h5826); ok(dout == 3, "barra SA"); leer(16'h5820); ok(dout == 2, "barra V1");
    // el VRC7 solo: su $9010 no toca el VRC6
    rst = 1; repeat (40) ciclo(0,0,1); rst = 0; cfg = 8'h84; h = 12; fm; compara(60000); $display("      VRC7: %0d..%0d", mn, mx);
    ok(mx > 380 && mn < 280, "suena el VRC7"); leer(16'h5820); ok(dout == 0, "el $9010 no llega al VRC6"); leer(16'h5838); ok(dout == 3, "barra F1");
    cfg = 8'h80; rst = 1; repeat (40) ciclo(0,0,1); rst = 0; fm; compara(60000); ok(mal == 0, "VRC7 como en el 108.RBF");
    // los seis: la salida es la suma de los suyos
    rst = 1; repeat (40) ciclo(0,0,1); rst = 0; cfg = 8'hF4; vrc6; mmc5; n163; fds; b5; fm; mal = 0; mx = 0; mn = 1023;
    for (k = 0; k < 30000; k = k + 1) begin
      cpu_a = 0; romsel_n = 1; cpu_rw = 1; #200; m2 = 1; #290;
      v7 = dut.nsf.fm12; esp = (dut.nsf.s_vrc6 * 8 * 339 + dut.nsf.s_5b * 537 + dut.nsf.s_mmc5 * 760 + dut.nsf.s_fds * 688 + dut.nsf.s_n163 * 341) ;
      esp = esp - 240 * 341 + v7 * 547 + 328 * 256; esp = esp >>> 8; if (esp > 1023) esp = 1023; if (esp < 0) esp = 0;
      hist[2] = hist[1]; hist[1] = hist[0]; hist[0] = esp; sal = snd;
      if (k > 4 && sal != hist[0] && sal != hist[1] && sal != hist[2]) mal = mal + 1;
      if (snd > mx) mx = snd; if (snd < mn) mn = snd; #10; m2 = 0; #59;
    end
    $display("      los seis: %0d..%0d", mn, mx); ok(mal < 60 && mx > 700, "los seis a la vez = la suma");   // (una vuelta de la mezcla puede pillar a un chip cambiando)
    leer(16'h5820); ok(dout == 2, "barra V1"); leer(16'h5823); ok(dout == 3, "barra M1"); leer(16'h5837); ok(dout == 3, "barra N8"); leer(16'h583E); ok(dout == 3, "barra FD");
    // pausa: el reposo es el nivel sin nada sonando
    W(16'h5804, 1); ciclo(0,0,1); mal = 0; for (k = 0; k < 500; k = k + 1) begin ciclo(0,0,1); if (snd != 328) mal = mal + 1; end
    ok(mal == 0, "pausa: quieto en el reposo (328)"); W(16'h5804, 0); mal = 0; for (k = 0; k < 3000; k = k + 1) begin ciclo(0,0,1); if (snd != 328) mal = mal + 1; end ok(mal > 1000, "y sigue");
    $display("fallos: %0d", fallos); $finish;
  end
endmodule
