// tb_jy_cache.v — mapper 90 (J.Y. Company) de hasta 2 + 2 MiB con dos cachés (119.RBF: mapper_jy_cache.v + n8_os_iface.v).
//   - el vector del encendido con nada cargado; un lanzador en la RAM como el del 45-in-1 JY-120A; $5FE8-$5FEA;
//   - modos de PRG y de CHR con sus bloques de $D003; multiplicador; IRQ (y parada en el modo OS); espejado; RESET.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_119).
`timescale 1ns/1ps

module tb_jy_cache;

`include "tb_bus.vh"

    task tabla(input lado, input [7:0] idx, input [7:0] val);
        begin os_reg(8'd148, {7'd0, lado}); os_reg(8'd145, idx); os_reg(8'd146, val); end
    endtask
    task ventana(input [3:0] i, input [7:0] want, input [8*64-1:0] msg);
        begin expect_read(i[3] ? 16'h5FF0 + i : 16'h5FE8 + i, 8'hFF, want, msg); end   // 0-2: $5FE8-$5FEA; 8-15: $5FF8-$5FFF
    endtask
    task parada(input [15:0] pc, input [8*64-1:0] msg);
        begin
            cpu_read(pc);     check(last_cpu_d === 8'h6C, msg);
            cpu_read(pc + 1); check(last_cpu_d === 8'h6C, "parada: segundo $6C");
            cpu_read(pc + 2); check(last_cpu_d === 8'h6C, "parada: tercer $6C");
            cpu_read(16'h6C6C); check(last_cpu_d === 8'h00, "parada: puntero bajo");
            cpu_read(16'h6C6D); check(last_cpu_d === 8'h80, "parada: puntero alto");
            check(dut.os_mode == 1, "parada: modo OS tras el JMP ($6C6C)");
        end
    endtask
    task arrancar;
        begin start_game12(12'd256, 4'd0, 5'd31, 8'd63, 8'h00); end
    endtask
    task sigue;
        begin os_reg(8'd144, 8'd0); arrancar; end
    endtask
    // carga (tabla) de n páginas desde pag, como el OS: hueco = 6 bits bajos, dato = bits 7-6
    task carga(input lado, input [7:0] pag, input integer n);
        integer j; reg [7:0] p;
        for (j = 0; j < n; j = j + 1) begin p = pag + j; tabla(lado, {2'b00, p[5:0]}, {6'b100000, p[7:6]}); end
    endtask
    integer i;

    initial begin
        $dumpfile("tb_jy_cache.vcd");
        $dumpvars(0, tb_jy_cache);
        repeat (4) cpu_read(16'h0000);

        arrancar;
        check(dut.os_mode == 0, "119: modo juego con el 256");
        cpu_read(16'hFFFC); check(last_cpu_d === 8'h00, "RESET: vector bajo");
        cpu_read(16'hFFFD); check(last_cpu_d === 8'h80, "RESET: vector alto");
        parada(16'h8000, "RESET: parada");
        ventana(13, 8'hF8, "RESET: vuelta a $5FF8");
        ventana(0, 8'h80, "RESET: falta");
        ventana(1, 8'h3C, "RESET: página $3C (modo 0: los últimos 32 KiB)");
        ventana(2, 8'h04, "RESET: PRG, de 4 en 4");
        carga(0, 8'h3C, 4);
        ventana(1, 8'h00, "RESET: CHR 0"); ventana(2, 8'h82, "RESET: CHR, de 2 en 2");
        carga(1, 8'h00, 2);
        ventana(0, 8'h00, "RESET: ya nada");
        sigue;
        expect_read(16'h5FF8, 8'hzz, 8'h6C, "vector: JMP");
        expect_read(16'h5FF9, 8'hzz, 8'hFC, "vector: $FC");
        expect_prg(16'hFFFC, 19'h7FFFC, "vector: página $3F en su hueco");
        expect_prg(16'h8010, 19'h78010, "encendido: $8000 = página $3C");
        expect_chr(14'h1234, 19'h01234, "encendido: CHR");

        // ---- el lanzador del menú: un juego de 32 KiB (Magmax: $8, bloque $18)
        cpu_read(16'h0340);
        cpu_write(16'h8500, 8'h08); cpu_read(16'h0343);
        cpu_write(16'h8501, 8'h09); cpu_read(16'h0346);
        cpu_write(16'h8502, 8'h0A); cpu_read(16'h0349);
        cpu_write(16'h8503, 8'h0B); cpu_read(16'h034C);
        cpu_write(16'h9500, 8'h0D); cpu_read(16'h034F);
        cpu_write(16'hD500, 8'h06); cpu_read(16'h0352);
        cpu_write(16'hD503, 8'h18); cpu_read(16'h0355);
        cpu_read(16'h0356); cpu_read(16'h0357);
        cpu_read(16'hFFFC); check(last_cpu_d === 8'h00, "lanzador: vector bajo");
        cpu_read(16'hFFFD); check(last_cpu_d === 8'h80, "lanzador: vector alto");
        parada(16'h8000, "lanzador: parada");
        ventana(1, 8'h08, "lanzador: página 8"); ventana(2, 8'h04, "lanzador: de 4 en 4");
        carga(0, 8'h08, 4);
        ventana(1, 8'hCD, "lanzador: CHR 13 del bloque 6 (página $CD)"); ventana(2, 8'h82, "lanzador: CHR de 2 en 2");
        carga(1, 8'hCC, 2);
        ventana(0, 8'h00, "lanzador: todo");
        sigue;
        expect_prg(16'hFFFC, 19'h17FFC, "lanzador: página 11, hueco 11");
        expect_prg(16'hA010, 19'h12010, "lanzador: página 9");
        expect_chr(14'h1800, 19'h1B800, "lanzador: CHR, hueco 13");

        // ---- un juego grande: bancos de CHR de 1 KiB, bloque de PRG 2 y de CHR 4 (Super Mario World: $14)
        cpu_write(16'hD003, 8'h14);
        parada(16'hE123, "grande: parada en el opcode que sigue");
        ventana(1, 8'h88, "grande: página 8 del bloque 2");
        carga(0, 8'h88, 4);
        ventana(2, 8'h82, "grande: aún en el modo de CHR de 8 KiB");
        ventana(1, 8'h8D, "grande: CHR 13 del bloque 4"); carga(1, 8'h8C, 2);
        sigue;
        cpu_write(16'hD000, 8'h1E);
        cpu_read(16'h0000);
        cpu_write(16'h9000, 8'h40); cpu_write(16'hA000, 8'h00);
        parada(16'hE130, "grande: CHR de 1 KiB");
        ventana(1, 8'h88, "grande: CHR banco $40: página 8 del bloque 4"); ventana(2, 8'h90, "grande: el bloque entero");
        carga(1, 8'h80, 32);
        ventana(0, 8'h00, "grande: ya nada");
        sigue;
        expect_chr(14'h0010, 19'h10010, "grande: banco $40");
        cpu_write(16'h9005, 8'hF7); cpu_read(16'h0000);
        expect_chr(14'h1410, 19'h3DC10, "grande: banco $F7 en $1400");
        cpu_write(16'hD003, 8'h94); cpu_write(16'h9002, 8'h55); cpu_read(16'h0000);
        expect_chr(14'h0810, 19'h10010, "espejo de la CHR: la 2 usa el registro 0");
        cpu_write(16'hD003, 8'h14);
        // bloque de 512 KiB ($D003 bit 5): manda el bit 8 del registro
        cpu_write(16'hA005, 8'h01); cpu_write(16'hD003, 8'h34);
        parada(16'hE140, "CHR de 512 KiB: página fuera");
        ventana(1, 8'hBE, "CHR de 512 KiB: banco $1F7 del bloque 2");
        cpu_read(16'h0000); os_reg(8'd144, 8'd0); arrancar;
        cpu_write(16'hD003, 8'h14); cpu_read(16'h0000);

        // ---- modos de PRG 1 y 0 con el registro 3
        carga(0, 8'h80, 64);
        cpu_write(16'hD000, 8'h1D); cpu_write(16'h8001, 8'h05); cpu_write(16'h8003, 8'h0C); cpu_read(16'h0000); cpu_read(16'h0000);
        ventana(0, 8'h00, "tabla escrita");
        back_to_menu; carga(0, 8'h80, 64); carga(0, 8'h00, 64); carga(1, 8'h00, 64);
        arrancar;
        cpu_write(16'hD000, 8'h05); cpu_write(16'h8001, 8'h05); cpu_write(16'h8003, 8'h0C); cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h14010, "modo 1: registro 1 x 16 KiB");
        expect_prg(16'hE010, 19'h32010, "modo 1: registro 3 x 16 KiB");
        cpu_write(16'hD000, 8'h04); cpu_write(16'h8003, 8'h03); cpu_read(16'h0000);
        expect_prg(16'hA010, 19'h1A010, "modo 0: registro 3 x 32 KiB");
        cpu_write(16'hD000, 8'h07); cpu_write(16'h8000, 8'h20); cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h04010, "modo 3: bits al revés ($20 -> $02)");
        cpu_write(16'hD000, 8'h82); cpu_write(16'h8003, 8'h11); cpu_read(16'h0000);
        expect_prg(16'h6010, 19'h22010, "$6000: ROM con $D000 bit 7");

        // ---- multiplicador, interruptores, espejado
        cpu_write(16'h5800, 8'd25); cpu_write(16'h5801, 8'd11);
        expect_read(16'h5800, 8'hzz, 8'h13, "25 x 11 = 275 (bajo)");
        expect_read(16'h5801, 8'hzz, 8'h01, "275 (alto)");
        expect_read(16'h5000, 8'hzz, 8'h00, "interruptores a 0");
        cpu_write(16'hD001, 8'h01); expect_a10(14'h2800, 1'b1, "horizontal");
        cpu_write(16'hD001, 8'h00); expect_a10(14'h2800, 1'b0, "vertical");
        cpu_write(16'hD001, 8'h03); expect_a10(14'h2000, 1'b1, "una pantalla, B");

        // ---- IRQ por A12, hacia abajo, y quieta en el modo OS
        cpu_write(16'hC001, 8'h85); cpu_write(16'hC006, 8'h00); cpu_write(16'hC004, 8'h01); cpu_write(16'hC005, 8'h00); cpu_write(16'hC003, 8'h00);
        cpu_read(16'h0000); check(irq_n !== 1'b0, "IRQ: aún no");
        ppu_a = 14'h0000; repeat (2) cpu_read(16'h0000); ppu_a = 14'h1000; repeat (2) cpu_read(16'h0000);
        check(irq_n === 1'b0, "IRQ: A12");
        cpu_write(16'hC002, 8'h00); cpu_read(16'h0000); check(irq_n !== 1'b0, "IRQ: $C002 la quita");

        // ---- RESET
        back_to_menu;
        arrancar;
        expect_prg(16'h8010, 19'h78010, "RESET: como al encender");
        check(dut.os_mode == 0, "RESET: sin parada");
        if (errors == 0) $display("tb_jy_cache: TODO BIEN");
        else             $display("tb_jy_cache: %0d FALLOS", errors);
        $finish;
    end
endmodule
