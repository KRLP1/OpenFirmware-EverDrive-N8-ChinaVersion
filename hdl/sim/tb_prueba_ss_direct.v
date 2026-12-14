`timescale 1ns/1ps
// tb_prueba_ss_direct.v — mapper 239 de prueba (fase 0 de los save states): espía del mando, gancho del vector NMI
// por «conducir» y por «página», armado por el mando, espías de $2000 y de la APU, y el modo 11 a petición.
module tb_prueba_ss_direct;
 reg [14:0] cpu_a=0; reg [7:0] cpu_d=0;
 reg romsel_n=1,cpu_rw=1,m2=0;
 reg [13:0] ppu_a=0; reg ppu_rd_n=1,ppu_wr_n=1;
 reg [7:0] cfg=0; reg rst=0,clk=0;
 reg [7:0] map_id=239; reg bios_off=1;
 wire [18:10] prg_a,chr_a;
 wire prg_rom_en,prg_ram_en,prg_wr,chr_en,chr_wr,ciram_en,ciram_a10,irq,os_bus,os_bus00;
 wire [7:0] cpu_dout,cpu_doe;
 mapper_prueba_ss dut(.*);
 always #10 clk = ~clk;
 integer checks=0,i,k0;
 task check; input condition; input [511:0] label;
 begin checks=checks+1; if(condition!==1'b1) begin
  $display("FAIL %0s check=%0d prg=%h dout=%h doe=%h",label,checks,prg_a,cpu_dout,cpu_doe); $fatal(1);
 end end endtask
 task addr; input [15:0] a; begin cpu_a=a[14:0]; romsel_n=~a[15]; #1; end endtask
 task tick; begin m2=1; #2; m2=0; #2; end endtask
 task wr; input [15:0] a; input [7:0] d; begin addr(a); cpu_d=d; cpu_rw=0; tick; cpu_rw=1; end endtask
 task rd; input [15:0] a; input [7:0] d; begin addr(a); cpu_d=d; cpu_rw=1; tick; end endtask
 // lee un registro de $5F0x tal como lo conduce la FPGA (M2 alto)
 task leer; input [15:0] a; output [7:0] v; begin addr(a); cpu_rw=1; m2=1; #1;
  check(cpu_doe==8'hFF,"conduce $5F0x"); v=cpu_dout; m2=0; #1; end endtask
 // lectura del mando: 8 bits, A primero (1 = pulsado), con el bit 1 a 0 y basura en los altos (bus abierto $40)
 task mando; input [7:0] b; integer k; begin
  wr(16'h4016,1); wr(16'h4016,0);
  for(k=7;k>=0;k=k-1) rd(16'h4016,8'h40 | b[k]);
 end endtask
 reg [7:0] v;
 initial begin
  rst=1; tick; rst=0;
  // memoria: NROM de 32 KiB en la primera mitad
  addr(16'h8000); check(prg_a==0 && prg_rom_en,"PRG $8000");
  addr(16'hFFFA); check(prg_a==31,"PRG $FFFA sin gancho");
  // 1. mando
  mando(8'h14); leer(16'h5F00,v); check(v==8'h14,"mando Arriba+Start? (bits)");
  mando(8'h81); leer(16'h5F00,v); check(v==8'h81,"mando A+Derecha");
  leer(16'h5F01,v); check(v==8'h41,"crudo");
  leer(16'h5F02,v); check(v==16,"16 lecturas");
  // lecturas de más tras las 8 no cambian el byte
  rd(16'h4016,8'h40); rd(16'h4016,8'h40); leer(16'h5F00,v); check(v==8'h81,"lecturas extra");
  // una lectura de ROM en $C016 no es el mando
  rd(16'hC016,8'h00); leer(16'h5F02,v); check(v==18,"$C016 no cuenta");
  // espías
  wr(16'h2000,8'h90); wr(16'h2008,8'h88); leer(16'h5F04,v); check(v==8'h88,"$2000 con espejo $2008");
  wr(16'h4003,8'h5A); wr(16'h4015,8'h0F); wr(16'h4018,8'h00); leer(16'h5F05,v); check(v==8'h5A,"$4003");
  leer(16'h5F06,v); check(v==6,"escrituras de la APU (+ 4 strobes de $4016)");
  leer(16'h5F07,v); check(v==8'h01,"estado: bios_off");
  leer(16'h5F08,v); check(v==8'hA5,"constante");
  // 2a. gancho «conducir»
  wr(16'h5F11,8'h34); wr(16'h5F12,8'h92); wr(16'h5F10,8'h01);
  leer(16'h5F07,v); check(v==8'h05,"armado");
  addr(16'hFFFA); m2=1; #1; check(cpu_doe==8'hFF && cpu_dout==8'h34,"conduce $FFFA"); m2=0; #1;
  addr(16'hFFFB); m2=1; #1; check(cpu_doe==8'hFF && cpu_dout==8'h92,"conduce $FFFB"); m2=0; #1;
  addr(16'hFFFA); m2=1; #1; check(cpu_doe==8'h00,"se desarma tras $FFFB"); m2=0; #1;
  leer(16'h5F03,v); check(v==1,"un gancho");
  // escribir en $FFFA no es leer el vector
  wr(16'h5F10,8'h01); wr(16'hFFFB,8'h00); leer(16'h5F03,v); check(v==1,"escritura no cuenta");
  rd(16'hFFFA,0); rd(16'hFFFB,0); leer(16'h5F03,v); check(v==2,"segundo gancho");
  // 2b. gancho «página»
  wr(16'h5F10,8'h02);
  addr(16'hFFFA); check(prg_a==63,"página: $FFFA en la otra mitad");
  addr(16'hFFF9); check(prg_a==31,"página: solo el vector");
  addr(16'hFFFA); m2=1; #1; check(cpu_doe==8'h00,"página no conduce"); m2=0; #1;
  rd(16'hFFFA,0); rd(16'hFFFB,0); addr(16'hFFFA); check(prg_a==31,"página: desarmado");
  // 2c. armado por el mando (Abajo+Start = $14)
  wr(16'h5F13,8'h14); wr(16'h5F10,8'h05);
  leer(16'h5F07,v); check(v==8'h09,"esperando al mando");
  mando(8'h10); leer(16'h5F07,v); check(v==8'h09,"Start solo no arma");
  rd(16'hFFFA,0); rd(16'hFFFB,0); leer(16'h5F03,v); check(v==3,"sin armar no hay gancho");
  mando(8'h14); leer(16'h5F07,v); check(v==8'h05,"Abajo+Start arma");
  rd(16'hFFFA,0); rd(16'hFFFB,0); leer(16'h5F03,v); check(v==4,"gancho por el mando");
  // desarmar con 0
  wr(16'h5F10,8'h01); wr(16'h5F10,8'h00); addr(16'hFFFA); m2=1; #1; check(cpu_doe==0,"desarmado con 0"); m2=0;
  // 3. modo 11
  check(!os_bus,"modo 01"); wr(16'h5F20,1); check(os_bus,"pide 11"); wr(16'h5F20,0); check(!os_bus,"vuelve a 01");
  wr(16'h5F20,2); check(os_bus00 && !os_bus,"pide 00"); wr(16'h5F20,3); check(os_bus && !os_bus00,"11 manda sobre 00"); wr(16'h5F20,0); check(!os_bus00,"vuelve a 01 (00)");
  // no conduce en escrituras ni fuera de $5F00-$5F0F
  addr(16'h5F00); cpu_rw=0; m2=1; #1; check(cpu_doe==0,"no conduce al escribir"); m2=0; cpu_rw=1;
  addr(16'h5F10); m2=1; #1; check(cpu_doe==0,"$5F10 no se lee"); m2=0;
  // reset del OS
  wr(16'h5F20,1); rst=1; tick; rst=0; check(!os_bus,"reset");
  // registro de M2: corre, se para 400 us (2 unidades de 163,84 us) y vuelve a correr
  for(i=0;i<20;i=i+1) tick;
  leer(16'h5F09,v); k0=v;
  m2=0; #400000;
  for(i=0;i<400;i=i+1) begin m2=1; #279; m2=0; #279; end   // ~220 us corriendo (1 unidad)
  m2=0; #50000;                                             // otra parada para cerrar el tramo corriendo
  for(i=0;i<5;i=i+1) begin m2=1; #279; m2=0; #279; end
  leer(16'h5F09,v); check(v==((k0+4)&127),"registro: 4 tramos nuevos (corre, para, corre, para)");
  addr(16'h5E00 + ((k0+1)&127)*2); m2=1; #40; check(cpu_doe==8'hFF && cpu_dout==8'h02,"tramo parado 400 us = 2 unidades (bajo)"); m2=0;
  addr(16'h5E01 + ((k0+1)&127)*2); m2=1; #40; check(cpu_dout==8'h80,"tramo parado: bit 15"); m2=0;
  addr(16'h5E00 + ((k0+2)&127)*2); m2=1; #40; check(cpu_dout==8'h01,"tramo corriendo ~220 us = 1 unidad"); m2=0;
  addr(16'h5E01 + ((k0+2)&127)*2); m2=1; #40; check(cpu_dout==8'h00,"tramo corriendo: bit 15 a 0"); m2=0;
  $display("PASS prueba_ss (%0d comprobaciones)",checks);
  $finish;
 end
endmodule
