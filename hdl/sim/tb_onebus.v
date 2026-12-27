// tb_onebus.v — NES 2.0 mapper 256 (OneBus) con dos cachés (118.RBF: mapper_onebus_cache.v + n8_os_iface.v).
//   - la PRG ($4100, $4105-$410B y los $8000/$8001 del MMC3) y la CHR ($2012-$201A) por las tablas (reg 148: cuál);
//   - una página fuera para al juego; un vector con su página fuera se lee como $8000 y la vuelta es $5FF8 (JMP al mismo);
//   - $5FE8-$5FEA en el modo OS: lo que falta en ese momento; IRQ, espejado y RESET.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_118).
`timescale 1ns/1ps

module tb_onebus;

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
    integer i;

    initial begin
        $dumpfile("tb_onebus.vcd");
        $dumpvars(0, tb_onebus);
        repeat (4) cpu_read(16'h0000);

        // ---- encendido: nada cargado; el vector de RESET, con su página fuera
        arrancar;
        check(dut.os_mode == 0, "mapper 256 en el 118: modo juego");
        cpu_read(16'hFFFC); check(last_cpu_d === 8'h00, "RESET: vector bajo $00");
        cpu_read(16'hFFFD); check(last_cpu_d === 8'h80, "RESET: vector alto $80");
        parada(16'h8000, "RESET: parada en $8000");
        ventana(8,  8'h4D, "RESET: pendiente");
        ventana(13, 8'hF8, "RESET: vuelta a $5FF8 (bajo)");
        ventana(14, 8'h5F, "RESET: vuelta a $5FF8 (alto, bit 15 = 0)");
        ventana(0,  8'h80, "RESET: $5FE8 = falta algo");
        ventana(1,  8'h00, "RESET: $5FE9 = página 0");
        ventana(2,  8'h00, "RESET: $5FEA = PRG, bloque 0, tamaño 0");
        tabla(0, 8'h00, 8'h80); ventana(1, 8'h01, "RESET: ahora la 1");
        tabla(0, 8'h01, 8'h81); ventana(1, 8'h3E, "RESET: ahora la $3E");
        tabla(0, 8'h3E, 8'h82); tabla(0, 8'h3F, 8'h83);
        ventana(0,  8'h80, "RESET: falta la CHR");
        ventana(1,  8'h00, "RESET: página 0 de la CHR");
        ventana(2,  8'h80, "RESET: $5FEA bit 7 = CHR");
        tabla(1, 8'h00, 8'h85);
        ventana(0,  8'h00, "RESET: ya no falta nada");
        sigue;
        expect_read(16'h5FF8, 8'hzz, 8'h6C, "vector: JMP");
        expect_read(16'h5FF9, 8'hzz, 8'hFC, "vector: ($FFFC), bajo");
        expect_read(16'h5FFA, 8'hzz, 8'hFF, "vector: ($FFFC), alto");
        expect_prg(16'hFFFC, 19'h07FFC, "vector: de la página $3F, hueco 3");
        expect_prg(16'h8010, 19'h00010, "encendido: $8000 = página 0");
        expect_prg(16'hA010, 19'h02010, "encendido: $A000 = página 1");
        expect_prg(16'hC010, 19'h04010, "encendido: $C000 = página $3E");
        expect_chr(14'h0123, 19'h0A123, "encendido: CHR = página 0, hueco 5");
        check(dut.os_mode == 0, "encendido: sin parada");

        // ---- un lanzador en la RAM como los del D-CAT8 y el AT-103: varios registros y JMP ($FFFC)
        cpu_read(16'h0400);
        cpu_write(16'h2018, 8'h40); cpu_read(16'h0403);
        cpu_write(16'h201A, 8'h01); cpu_read(16'h0406);
        cpu_write(16'h4107, 8'hEE); cpu_read(16'h0409);
        cpu_write(16'h4108, 8'hEF); cpu_read(16'h040C);
        cpu_write(16'h4109, 8'hEE); cpu_read(16'h040F);
        cpu_write(16'h410A, 8'hEF); cpu_read(16'h0412);
        cpu_write(16'h410B, 8'h02); cpu_read(16'h0415);
        cpu_write(16'h4100, 8'h11); cpu_read(16'h0418);         // bloque 1 (2 MiB) de la PRG y de la CHR
        cpu_read(16'h0419); cpu_read(16'h041A);
        cpu_read(16'hFFFC); check(last_cpu_d === 8'h00, "lanzador: vector bajo $00");
        cpu_read(16'hFFFD); check(last_cpu_d === 8'h80, "lanzador: vector alto $80");
        parada(16'h8000, "lanzador: parada en $8000");
        ventana(13, 8'hF8, "lanzador: vuelta a $5FF8 (bajo)");
        ventana(14, 8'h5F, "lanzador: vuelta a $5FF8 (alto)");
        ventana(1,  8'hEE, "lanzador: página $EE");
        ventana(2,  8'h22, "lanzador: PRG, bloque 1, 128 KiB");
        for (i = 0; i < 16; i = i + 1) tabla(0, 8'hE0 + i, 8'hA0 | (8'd16 + i));
        ventana(1,  8'h80, "lanzador: CHR: página ($2018 << 3) | $201A alto");
        ventana(2,  8'hA1, "lanzador: CHR, bloque 1, 128 KiB");
        for (i = 0; i < 16; i = i + 1) tabla(1, 8'h80 + i, 8'hA0 | (8'd16 + i));
        ventana(0,  8'h00, "lanzador: todo cargado");
        sigue;
        expect_read(16'h5FF8, 8'hzz, 8'h6C, "lanzador: JMP ($FFFC)");
        expect_read(16'h5FF9, 8'hzz, 8'hFC, "lanzador: $FC");
        expect_prg(16'hFFFC, 19'h3FFFC, "lanzador: página $1EF, hueco 31");
        expect_prg(16'h8010, 19'h3C010, "lanzador: $8000 = página $1EE, hueco 30");
        expect_prg(16'hC010, 19'h3C010, "lanzador: $C000 = $FE con la máscara de 128 KiB: la $1EE");
        expect_chr(14'h1000, 19'h20000, "lanzador: CHR = página $180, hueco 16");

        // ---- como un MMC3: R6 y R7, los bancos de CHR, la mitad cambiada, el espejado
        cpu_write(16'h8000, 8'h06); cpu_write(16'h8001, 8'h04);
        cpu_write(16'h8000, 8'h07); cpu_write(16'h8001, 8'h05);
        cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h28010, "MMC3: R6 = 4: $E0 | 4, hueco 20");
        expect_prg(16'hA010, 19'h2A010, "MMC3: R7 = 5");
        cpu_write(16'h8000, 8'h46); cpu_read(16'h0000);
        expect_prg(16'hC010, 19'h28010, "MMC3: con el bit 6, R6 en $C000");
        expect_prg(16'h8010, 19'h3C010, "MMC3: y el fijo en $8000");
        cpu_write(16'h8000, 8'h00); cpu_write(16'h8001, 8'h0B);
        cpu_write(16'h8000, 8'h02); cpu_write(16'h8001, 8'h7D);
        cpu_read(16'h0000);
        expect_chr(14'h0000, 19'h22800, "MMC3: R0 = $0B: bancos $A y $B de 1 KiB");
        expect_chr(14'h0400, 19'h22C00, "MMC3: R0, el segundo");
        expect_chr(14'h1000, 19'h3F400, "MMC3: R2 = $7D: página 15, hueco 31");
        cpu_write(16'h8000, 8'h82); cpu_read(16'h0000);
        expect_chr(14'h0000, 19'h3F400, "MMC3: con el bit 7, R2 en $0000");
        expect_chr(14'h1000, 19'h22800, "MMC3: y R0 en $1000");
        cpu_write(16'hA000, 8'h01); expect_a10(14'h2800, 1'b1, "espejado horizontal: $2800");
        cpu_write(16'hA000, 8'h00); expect_a10(14'h2800, 1'b0, "espejado vertical: $2800");
        check(dut.os_mode == 0, "MMC3: sin paradas");

        // ---- $410B bit 3: sin los registros del MMC3
        cpu_write(16'h410B, 8'h0A);
        cpu_write(16'h8000, 8'h06); cpu_write(16'h8001, 8'h01); cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h28010, "$410B bit 3: $8001 no cambia nada");
        cpu_write(16'h410B, 8'h02);

        // ---- otra zona de la ROM en el juego: la parada normal, en el opcode que sigue, y vuelve a él
        cpu_write(16'h410A, 8'h3F);
        parada(16'hE234, "otra zona: parada en el opcode siguiente");
        ventana(13, 8'h34, "otra zona: vuelta a $E234 (bajo)");
        ventana(14, 8'hE2, "otra zona: vuelta a $E234 (alto, bit 15 = 1)");
        ventana(9,  8'h34, "otra zona: página $34 en $5FF9");
        for (i = 0; i < 16; i = i + 1) tabla(0, 8'h30 + i, 8'hA0 | i);
        ventana(0,  8'h00, "otra zona: todo cargado");
        // los bits de uso: se borran y vuelven a encenderse solos los de lo que está puesto
        os_reg(8'd147, 8'd0); cpu_read(16'h0000);
        expect_read(16'h5FE0, 8'hFF, 8'h30, "uso: huecos 4 y 5 de la PRG");
        expect_read(16'h5FE1, 8'hFF, 8'hC0, "uso: huecos 14 y 15");
        expect_read(16'h5FE2, 8'hFF, 8'h00, "uso: el 16 al 23 no");
        sigue;
        expect_prg(16'hE234, 19'h1E234, "otra zona: página $13F, hueco 15");

        // ---- una NMI con la página del vector fuera (la pila ya escrita): vuelve por ($FFFA)
        cpu_write(16'h410A, 8'h5F);
        cpu_write(16'h01F0, 8'hE2); cpu_write(16'h01EF, 8'h37); cpu_write(16'h01EE, 8'h20);
        cpu_read(16'hFFFA); check(last_cpu_d === 8'h00, "NMI: $00");
        cpu_read(16'hFFFB); check(last_cpu_d === 8'h80, "NMI: $80");
        parada(16'h8000, "NMI: parada");
        ventana(13, 8'hF8, "NMI: vuelta a $5FF8");
        for (i = 0; i < 16; i = i + 1) tabla(0, 8'h50 + i, 8'hA0 | i);
        sigue;
        expect_read(16'h5FF8, 8'hzz, 8'h6C, "NMI: JMP");
        expect_read(16'h5FF9, 8'hzz, 8'hFA, "NMI: ($FFFA)");
        expect_read(16'h5FFA, 8'hzz, 8'hFF, "NMI: alto");

        // ---- la IRQ del MMC3 por $4101-$4104
        check(irq_n !== 1'b0, "IRQ: apagada");
        cpu_write(16'h4101, 8'd2); cpu_write(16'h4102, 8'd0); cpu_write(16'h4104, 8'd0);
        for (i = 0; i < 3; i = i + 1) begin
            ppu_a = 14'h0000; repeat (8) cpu_read(16'h0000);
            ppu_a = 14'h1000; repeat (2) cpu_read(16'h0000);
        end
        check(irq_n === 1'b0, "IRQ: a la tercera subida de A12");
        cpu_write(16'h4103, 8'd0); cpu_read(16'h0000);
        check(irq_n !== 1'b0, "IRQ: $4103 la quita");

        // ---- PRG-RAM y RESET
        cpu_write(16'h6010, 8'h5A);
        check(dut.os_mode == 0, "PRG-RAM: sigue en el juego");
        back_to_menu;
        arrancar;
        cpu_read(16'hFFFC); cpu_read(16'h0000);
        expect_chr(14'h0123, 19'h0A123, "RESET: la CHR, como al encender");
        if (errors == 0) $display("tb_onebus: TODO BIEN");
        else             $display("tb_onebus: %0d FALLOS", errors);
        $finish;
    end
endmodule
