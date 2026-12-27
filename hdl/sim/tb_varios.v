// tb_varios.v — los multijuegos del 121.RBF (mapper_varios_cache.v + n8_os_iface.v): 45, 126, 215, 215 A, 46, 104 y 289. Para
// cada placa: el vector del encendido, un lanzador en la RAM, la parada con vuelta a $5FF8, lo que pide ($5FE8-$5FEA) y los
// bancos de PRG y CHR, con todas las tablas de la caché puestas a mano como lo hace el OS.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_121).
`timescale 1ns/1ps

module tb_varios;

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
    reg [3:0] placa;
    reg [7:0] cfgv;
    task arrancar; start_game12(12'd256, placa, 5'd31, 8'd63, cfgv); endtask
    task sigue; begin os_reg(8'd144, 8'd0); arrancar; end endtask
    task carga(input lado, input [7:0] pag, input integer n);
        integer j; reg [7:0] p;
        for (j = 0; j < n; j = j + 1) begin p = pag + j; tabla(lado, {2'b00, p[5:0]}, {6'b100000, p[7:6]}); end
    endtask
    // nada cargado; el vector para, pide la página pag (tamaño t) y se cargan todas las del encendido
    task encender(input [3:0] pl, input [7:0] pag, input [7:0] t);
        integer j;
        begin
            back_to_menu; placa = pl;
            for (j = 0; j < 64; j = j + 1) begin tabla(0, j, 8'h00); tabla(1, j, 8'h00); end
            arrancar;
            cpu_read(16'hFFFC); check(last_cpu_d === 8'h00, "encendido: vector bajo");
            cpu_read(16'hFFFD); check(last_cpu_d === 8'h80, "encendido: vector alto");
            parada(16'h8000, "encendido: parada");
            ventana(13, 8'hF8, "encendido: vuelta a $5FF8"); ventana(14, 8'h5F, "encendido: vuelta (alto)");
            ventana(1, pag, "encendido: la página"); ventana(2, t, "encendido: el tamaño");
            carga(0, 8'h00, 64); carga(1, 8'h00, 64);
        end
    endtask
    task salta_vector;                                       // JMP ($FFFC) desde la RAM con el juego fuera
        begin
            cpu_read(16'h0510); cpu_read(16'h0511); cpu_read(16'h0512);
            cpu_read(16'hFFFC); check(last_cpu_d === 8'h00, "lanzador: vector bajo");
            cpu_read(16'hFFFD); check(last_cpu_d === 8'h80, "lanzador: vector alto");
            parada(16'h8000, "lanzador: parada");
            ventana(13, 8'hF8, "lanzador: vuelta a $5FF8");
        end
    endtask
    task m3(input [2:0] r, input [7:0] v); begin cpu_write(16'h8000, {5'd0, r}); cpu_write(16'h8001, v); end endtask

    initial begin
        $dumpfile("tb_varios.vcd");
        $dumpvars(0, tb_varios);
        cfgv = 8'h00; placa = 4'd2;
        repeat (4) cpu_read(16'h0000);

        // ================================ 45: CHR baja, PRG, CHR alta|máscara, máscara de PRG|cierre
        encender(4'd2, 8'h00, 8'h02);
        sigue; expect_prg(16'hFFFC, 19'h7FFFC, "45: al encender, $E000 = página $3F");
        cpu_read(16'h0500);
        cpu_write(16'h6000, 8'h80); cpu_write(16'h6000, 8'h50); cpu_write(16'h6000, 8'h2E); cpu_write(16'h6000, 8'h70);
        salta_vector;
        ventana(1, 8'h50, "45: página $50"); ventana(2, 8'h04, "45: PRG, 16 páginas");
        carga(0, 8'h50, 16);
        ventana(1, 8'h50, "45: CHR: banco $280"); ventana(2, 8'h84, "45: CHR, 16 páginas");
        carga(1, 8'h50, 16); ventana(0, 8'h00, "45: todo");
        sigue;
        expect_read(16'h5FF8, 8'hzz, 8'h6C, "45: JMP al vector");
        expect_prg(16'hFFFC, 19'h3FFFC, "45: página $5F, hueco $1F");
        m3(3'd6, 8'h23); expect_prg(16'h8010, 19'h26010, "45: R6 = $23 & $F | $50");
        m3(3'd2, 8'hF5); expect_chr(14'h1010, 19'h3D410, "45: R2 = $F5 & $7F | $280");
        cpu_write(16'h6000, 8'hFF); expect_prg(16'h8010, 19'h26010, "45: cerrado: $6000 es RAM");
        cpu_read(16'h6000); check(last_ram_ce == 1, "45: se lee la RAM");
        cpu_write(16'hA000, 8'h01); expect_a10(14'h2800, 1'b1, "45: horizontal");
        // IRQ
        cpu_write(16'hC000, 8'd1); cpu_write(16'hC001, 8'd0); cpu_write(16'hE001, 8'd0);
        repeat (2) begin ppu_a = 14'h0000; repeat (8) cpu_read(16'h0000); ppu_a = 14'h1000; repeat (2) cpu_read(16'h0000); end
        check(irq_n === 1'b0, "IRQ"); cpu_write(16'hE000, 8'd0); cpu_read(16'h0000); check(irq_n !== 1'b0, "IRQ: fuera");

        // ================================ 126
        encender(4'd3, 8'h00, 8'h02);
        sigue; expect_prg(16'hFFFC, 19'h3FFFC, "126: al encender, 256 KiB: página $1F");
        cpu_read(16'h0500);
        cpu_write(16'h6001, 8'h00); cpu_write(16'h6002, 8'h05); cpu_write(16'h6003, 8'h13); cpu_write(16'h6000, 8'hE4);
        salta_vector;
        ventana(1, 8'h40, "126: página $40 (32 KiB)"); ventana(2, 8'h02, "126: 4 páginas");
        carga(0, 8'h40, 4);
        ventana(1, 8'h25, "126: CHR de 8 KiB: $100 + 5 x 8"); ventana(2, 8'h82, "126: CHR, 4 páginas");
        carga(1, 8'h24, 4); ventana(0, 8'h00, "126: todo");
        sigue;
        expect_prg(16'hFFFC, 19'h07FFC, "126: 32 KiB: la última de las cuatro");
        expect_chr(14'h1C10, 19'h4BC10, "126: CHR");

        // ================================ 215: $5000, $5001 y el orden de $5007
        encender(4'd4, 8'h60, 8'h05);
        carga(0, 8'h40, 64);
        sigue; expect_prg(16'hFFFC, 19'h7FFFC, "215: al encender, página $7F");
        cpu_write(16'h5007, 8'h01);
        cpu_write(16'hC000, 8'h02);                          // orden 1: $C000 -> $8001... el puerto 4 es el 1
        cpu_write(16'hA000, 8'h02);                          // el puerto 2 es el 0 ($8000) y el 2 elige el R6
        cpu_write(16'hC000, 8'h05); cpu_read(16'h0000);      // R6 = 5
        expect_prg(16'h8010, 19'h4A010, "215: R6 = 5 con el orden 1 de $5007");
        cpu_write(16'h5000, 8'h85); cpu_read(16'h0000);
        expect_prg(16'hC010, 19'h54010, "215: 16 KiB repetido: banco $35");
        cpu_write(16'h5000, 8'hA5); cpu_read(16'h0000);
        expect_prg(16'hE010, 19'h56010, "215: 32 KiB: el par de $35");
        // 215 A: $5001 bit 3 = A20 de la PRG; bits 3-1 = CHR
        encender(4'd5, 8'h60, 8'h05);
        sigue_a215;
        // ================================ 46
        cfgv = 8'h01;
        encender(4'd6, 8'h00, 8'h03);
        sigue;
        cpu_write(16'h6000, 8'h9A); salta_vector;
        ventana(1, 8'h50, "46: juego $A"); ventana(2, 8'h03, "46: 64 KiB");
        carga(0, 8'h50, 8); ventana(1, 8'h48, "46: CHR $9"); ventana(2, 8'h83, "46: CHR 64 KiB"); carga(1, 8'h48, 8);
        sigue; cpu_write(16'h8000, 8'h31); cpu_read(16'h0000);
        expect_prg(16'hA010, 19'h2A010, "46: 32 KiB, el segundo");
        expect_chr(14'h0010, 19'h16010, "46: CHR 3");
        expect_a10(14'h2400, 1'b1, "46: vertical, de la cabecera");
        // ================================ 104
        encender(4'd7, 8'h00, 8'h05);
        ventana(0, 8'h00, "104: CHR-RAM: no pide gráficos");
        sigue; expect_prg(16'hFFFC, 19'h3FFFC, "104: banco 15");
        cpu_write(16'h8000, 8'h0B);
        salta_vector; ventana(1, 8'h60, "104: juego 3"); ventana(2, 8'h05, "104: 256 KiB"); carga(0, 8'h60, 32);
        sigue; cpu_write(16'hC000, 8'h04); cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h50010, "104: banco 4 del juego 3"); expect_prg(16'hE010, 19'h7E010, "104: fijo");
        ppu_access(14'h1234, 1); check(chr_we_n === 1'b0, "104: CHR-RAM");
        // ================================ 289
        encender(4'd8, 8'h00, 8'h04);
        sigue;
        cpu_write(16'h6000, 8'h0A); cpu_write(16'h6001, 8'h28); salta_vector;
        ventana(1, 8'h50, "289: banco $28"); ventana(2, 8'h04, "289: 128 KiB"); carga(0, 8'h50, 16);
        sigue; cpu_write(16'h9000, 8'h03); cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h2C010, "289: UNROM, banco 3"); expect_prg(16'hC010, 19'h3C010, "289: UNROM, fijo 7");
        expect_a10(14'h2800, 1'b1, "289: horizontal");
        cpu_write(16'h6000, 8'h01); cpu_read(16'h0000); expect_prg(16'hE010, 19'h2E010, "289: 32 KiB (banco 2-3)");
        cpu_write(16'h6000, 8'h00); cpu_read(16'h0000); expect_prg(16'hC010, 19'h2C010, "289: 16 KiB repetido");
        cpu_write(16'h6000, 8'h04); cpu_read(16'h0000); expect_prg(16'hC010, 19'h20010, "289: sin el banco interior");
        check(dut.os_mode == 0, "289: sin paradas");
        if (errors == 0) $display("tb_varios: TODO BIEN");
        else             $display("tb_varios: %0d FALLOS", errors);
        $finish;
    end
    task sigue_a215;
        begin
            carga(0, 8'h40, 64); sigue;
            cpu_read(16'h0500); cpu_write(16'h5001, 8'h0B); cpu_write(16'h5000, 8'h40);
            salta_vector;
            ventana(1, 8'hE0, "215 A: página $E0"); ventana(2, 8'h04, "215 A: 128 KiB");
            carga(0, 8'hE0, 16);
            ventana(1, 8'hA0, "215 A: CHR $500"); ventana(2, 8'h84, "215 A: CHR 128 KiB"); carga(1, 8'hA0, 16);
            ventana(0, 8'h00, "215 A: todo");
            sigue; expect_prg(16'hFFFC, 19'h5FFFC, "215 A: página $EF");
            m3(3'd3, 8'h9C); cpu_read(16'h0000); expect_chr(14'h1410, 19'h47010, "215 A: R3 = $1C (7 bits)");
        end
    endtask
endmodule
