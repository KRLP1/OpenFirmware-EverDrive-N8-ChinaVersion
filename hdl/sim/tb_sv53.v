// tb_sv53.v — mapper 53 (Supervision, los «Super 8-in-1») en el 113.RBF (mapper_sv53.v + n8_os_iface.v): menú, lanzador en
// la RAM, parada en el vector con vuelta a $5FF8, bancos, espejado, registro cerrado, RESET; y el 63 sigue en su sitio.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_113).
`timescale 1ns/1ps

module tb_sv53;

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
        begin start_game12(12'd256, 4'd0, 5'd31, 8'hFF, 8'h80); end
    endtask
    task sigue;
        begin os_reg(8'd144, 8'd0); arrancar; end
    endtask
    integer i;
    initial begin
        $dumpfile("tb_sv53.vcd");
        $dumpvars(0, tb_sv53);
        repeat (4) cpu_read(16'h0000);
        arrancar;
        expect_prg(16'hFFFC, 19'h27FFC, "menú: vector en 0x20000 + 32 KiB");
        expect_prg(16'h8010, 19'h20010, "menú: $8000");
        check(dut.os_mode == 0, "menú: sin parada");
        cpu_write(16'h8000, 8'h03);                         // en el menú, el banco no se ve
        expect_prg(16'h8010, 19'h20010, "menú: fijo");
        // STX $6000 / JMP ($FFFC) desde la RAM: juego 5, horizontal
        cpu_read(16'h0500); cpu_read(16'h0501); cpu_read(16'h0502);
        cpu_write(16'h6000, 8'h35);
        cpu_read(16'h0503); cpu_read(16'h0504); cpu_read(16'h0505);
        cpu_read(16'hFFFC); check(last_cpu_d === 8'h00, "lanzador: vector bajo");
        cpu_read(16'hFFFD); check(last_cpu_d === 8'h80, "lanzador: vector alto");
        parada(16'h8000, "lanzador: parada");
        ventana(8, 8'h4D, "lanzador: pendiente");
        ventana(13, 8'hF8, "lanzador: vuelta a $5FF8 (bajo)"); ventana(14, 8'h5F, "lanzador: vuelta a $5FF8 (alto)");
        ventana(0, 8'h80, "lanzador: falta"); ventana(1, 8'h05, "lanzador: juego 5"); ventana(2, 8'h00, "lanzador: $5FEA");
        tabla(0, 8'h00, 8'h84); ventana(0, 8'h80, "otro juego en la SRAM: sigue faltando");
        tabla(0, 8'h00, 8'h85); ventana(0, 8'h00, "ya está");
        sigue;
        expect_read(16'h5FF8, 8'hzz, 8'h6C, "vector: JMP"); expect_read(16'h5FF9, 8'hzz, 8'hFC, "vector: $FC"); expect_read(16'h5FFA, 8'hzz, 8'hFF, "vector: $FF");
        expect_prg(16'hFFFC, 19'h1FFFC, "juego: el último banco en $C000");
        expect_prg(16'h8010, 19'h0C010, "juego: banco 3 (el escrito antes)");
        cpu_write(16'hC123, 8'h0E); expect_prg(16'hBFF0, 19'h1BFF0, "juego: banco 6 (3 bits)");
        expect_prg(16'h6010, 19'h1E010, "juego: $6000 = los últimos 8 KiB");
        expect_a10(14'h2800, 1'b1, "horizontal"); expect_a10(14'h2400, 1'b0, "horizontal: $2400");
        cpu_write(16'h6000, 8'h11); check(dut.os_mode == 0, "registro cerrado en el juego");
        expect_a10(14'h2800, 1'b1, "registro cerrado: sigue horizontal"); expect_prg(16'hFFFC, 19'h1FFFC, "registro cerrado: sin parada");
        expect_chr(14'h1234, 19'h01234, "CHR-RAM"); ppu_access(14'h1234, 1); check(chr_we_n === 1'b0, "CHR-RAM: se escribe");
        back_to_menu; arrancar;
        expect_prg(16'hFFFC, 19'h27FFC, "RESET: el menú");
        expect_a10(14'h2800, 1'b0, "RESET: vertical");
        // el 63 no cambia: con su tabla
        back_to_menu; for (i = 0; i < 32; i = i + 1) begin os_reg(8'd145, i); os_reg(8'd146, 8'h80 | i); end
        start_game12(12'd63, 4'd0, 5'd31, 8'hFF, 8'h80);
        expect_prg(16'h8010, 19'h00010, "63: $8000 al encender");
        if (errors == 0) $display("tb_sv53: TODO BIEN");
        else             $display("tb_sv53: %0d FALLOS", errors);
        $finish;
    end
endmodule
