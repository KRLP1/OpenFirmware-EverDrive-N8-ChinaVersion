// tb_m45_mj.v — Multijuego del 114.RBF (n8_os_iface.v + mapper_45mj): el mapper 45 (GA23C) de más de 512 KiB por
// trozos de 512 KiB, con la petición desde la RAM ($5FF1-$5FF3) como el 111.RBF.
//   - al encender (R2 = $0F) el juego empieza en el trozo 0 con el banco fijo $3F;
//   - R0-R3 se escriben seguidos en $6000 y R3 D6 los bloquea; luego $6000-$7FFF es PRG-RAM (y antes no se escribe);
//   - la máscara de CHR: R2 D3 = 1, $FF >> (15 - n); R2 = 0, sin máscara (FCEUX); lo demás, 0 (solo R0 y R2 D4);
//   - el lanzador (en la RAM) bloquea los registros de otro trozo, escribe la vuelta en $5FF2/$5FF3 y pide en $5FF1:
//     modo OS en esa misma escritura, ventana con el bit 7 de $5FF9 y la dirección tal cual;
//   - en el modo OS los registros no cambian; al volver con el trozo cargado se lee el banco que tenía;
//   - un salto a otro trozo con un opcode es una falta normal; RESET devuelve los registros al encendido;
//   - con otro mapper en el 114 no hay petición.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_114).
`timescale 1ns/1ps

module tb_m45_mj;

`include "tb_bus.vh"

    task arrancar(input [5:0] trozo);
        begin
            os_reg(8'd144, {2'd0, trozo});
            start_game(8'd45, 5'd31, 8'd63, 8'd0);           // 512 KiB de PRG (un trozo), 512 KiB de CHR-ROM
        end
    endtask

    task ventana(input [2:0] i, input [7:0] want, input [8*64-1:0] msg);
        begin
            expect_read(16'h5FF8 + i, 8'hFF, want, msg);
        end
    endtask

    task falta(input [15:0] pc, input [8*64-1:0] msg);
        begin
            cpu_read(pc);
            check(last_cpu_d === 8'h6C, msg);
            cpu_read(pc + 1);
            check(last_cpu_d === 8'hFC, "falta: $FC");
            cpu_read(pc + 2);
            check(last_cpu_d === 8'hFF, "falta: $FF");
            check(dut.os_mode == 1, "falta: modo OS tras el JMP ($FFFC)");
        end
    endtask

    task exteriores(input [7:0] a, input [7:0] b, input [7:0] c, input [7:0] d);
        begin
            cpu_write(16'h6000, a); cpu_write(16'h6000, b); cpu_write(16'h6000, c); cpu_write(16'h6000, d);
        end
    endtask

    initial begin
        $dumpfile("tb_m45_mj.vcd");
        $dumpvars(0, tb_m45_mj);
        repeat (4) cpu_read(16'h0000);
        ventana(0, 8'h00, "al encender no hay nada pendiente");

        // ---------------------------------------------------------------- el menú, en el trozo 0
        arrancar(6'd0);
        check(dut.os_mode == 0, "45 en el 114: modo juego");
        expect_prg(16'hFFFC, 19'h7FFFC, "encendido: vector del banco $3F");
        check(last_cpu_d === 8'hzz, "encendido: nadie conduce");
        expect_prg(16'hC123, 19'h7C123, "encendido: $C000 = banco $3E");
        cpu_write(16'h6000, 8'h11);
        check(!last_ram_we, "sin bloquear: $6000 no escribe la PRG-RAM");
        exteriores(8'h30, 8'h10, 8'hB0, 8'hFF);              // R1-R3 (R0 = $11) y otra vez R0 = $FF: como el menú
        check(dut.m045mj.x0 == 8'hFF && dut.m045mj.x1 == 8'h30 && dut.m045mj.x2 == 8'h10 &&
              dut.m045mj.x3 == 8'hB0 && dut.m045mj.xi == 2'd1, "R0-R3 seguidos y vuelta a R0");
        cpu_write(16'h6000, 8'h30);                          // R1-R3 otra vez: el siguiente vuelve a ser R0
        cpu_write(16'h6000, 8'h10);
        cpu_write(16'h6000, 8'hB0);
        check(dut.m045mj.xi == 2'd0, "tras R3 el siguiente es R0");
        expect_prg(16'hFFFC, 19'h7FFFC, "menú: ($FF & $0F) | $30 = $3F");
        expect_prg(16'hC000, 19'h7C000, "menú: $C000 = $3E");
        cpu_write(16'h8000, 8'h06);                          // R6 = $25: ($25 & $0F) | $30 = $35
        cpu_write(16'h8001, 8'h25);
        expect_prg(16'h8123, 19'h6A123, "menú: R6 = $25 -> banco $35");
        check(dut.os_mode == 0 && last_cpu_d === 8'hzz, "menú: sin falta");
        // CHR con R2 = $10: máscara 0 (solo R0 = $FF y R2 D4)
        cpu_write(16'h8000, 8'h02);
        cpu_write(16'h8001, 8'h35);
        expect_chr(14'h1000, 19'h7FC00, "R2 = $10: máscara 0, página $1FF");

        // ---------------------------------------------------------------- un juego del trozo 0 (Mario Bros)
        exteriores(8'h00, 8'h20, 8'h9F, 8'hFC);              // bloquea
        check(dut.m045mj.x3 == 8'hFC, "R3 = $FC: bloqueado");
        cpu_write(16'h6000, 8'h55);
        check(last_ram_we && dut.m045mj.x0 == 8'h00, "bloqueado: $6000 es PRG-RAM y R0 no cambia");
        cpu_read(16'h7123);
        check(last_ram_ce, "bloqueado: se lee la PRG-RAM");
        expect_prg(16'hFFFC, 19'h47FFC, "juego 0: ($FF & $03) | $20 = $23");
        expect_chr(14'h1000, 19'h4D400, "R2 = $9F: máscara $FF, bit 8 = 1 -> $135");
        check(dut.os_mode == 0 && last_cpu_d === 8'hzz, "juego 0: sin falta");

        // ---------------------------------------------------------------- RESET: vuelta al encendido
        back_to_menu;
        arrancar(6'd0);
        check(dut.m045mj.x2 == 8'h0F && dut.m045mj.x3 == 8'h00 && dut.m045mj.xi == 2'd0, "RESET: R2 = $0F, sin bloqueo");
        expect_prg(16'hFFFC, 19'h7FFFC, "RESET: banco $3F");
        exteriores(8'hFF, 8'h30, 8'h10, 8'hB0);              // el menú otra vez

        // ---------------------------------------------------------------- el lanzador pide el trozo 1 desde la RAM
        cpu_write(16'h8000, 8'h02);                          // R2 de la CHR = $35 (lo escribe el lanzador antes)
        cpu_write(16'h8001, 8'h35);
        cpu_write(16'h8000, 8'h06);                          // R6 = $25
        cpu_write(16'h8001, 8'h25);
        cpu_write(16'hA000, 8'h00);                          // vertical
        exteriores(8'h00, 8'h40, 8'h00, 8'hE0);              // Mario 3 (R1 = $C0 -> $40 en la ROM convertida)
        cpu_write(16'h6000, 8'h00);                          // las otras 99 vueltas del bucle: PRG-RAM
        check(dut.os_mode == 0, "escribir R0-R3 desde la RAM no vuelve al OS");
        expect_chr(14'h1000, 19'h0D400, "R2 = 0: sin máscara (FCEUX), página $35");
        cpu_write(16'h5FF2, 8'h48);                          // vuelta a $0648
        cpu_write(16'h5FF3, 8'h06);
        check(dut.os_mode == 0, "$5FF2/$5FF3 no vuelven al OS");
        cpu_write(16'h5FF1, 8'h06);
        check(dut.os_mode == 1, "$5FF1: modo OS en la misma escritura");
        cpu_read(16'hFFFC);
        check(last_ram_ce && last_prg_addr == 19'h1FFFC && last_cpu_d === 8'hzz, "$5FF1: el JMP ($FFFC) lee el vector del OS");
        ventana(0, 8'h4D, "petición: pendiente 'M'");
        ventana(1, 8'h81, "petición: bit 7 + trozo 1");
        ventana(5, 8'h48, "petición: vuelta $0648 (bajo)");
        ventana(6, 8'h06, "petición: vuelta $0648 (alto, bit 15 = 0)");
        ventana(7, 8'h00, "petición: trozo cargado 0");

        // ---------------------------------------------------------------- el OS no toca los registros del mapper
        cpu_write(16'h6000, 8'h00);
        cpu_write(16'h8000, 8'h06);
        cpu_write(16'h8001, 8'h00);
        cpu_write(16'hA000, 8'h01);
        check(dut.m045mj.x1 == 8'h40 && dut.m045mj.x3 == 8'hE0 && dut.m045mj.r6 == 8'h25 && dut.m045mj.mir_h == 1'b0,
              "modo OS: los registros no cambian");
        os_reg(8'd144, 8'd1);
        ventana(0, 8'h00, "reg 144: nada pendiente");
        ventana(7, 8'h01, "trozo cargado: 1");
        start_game(8'd45, 5'd31, 8'd63, 8'd0);
        check(dut.os_mode == 0, "trozo 1: modo juego");
        expect_prg(16'hFFFC, 19'h3FFFC, "trozo 1: ($FF & $1F) | $40 = $5F -> banco $1F del trozo");
        expect_prg(16'h8123, 19'h0A123, "trozo 1: R6 = $25 -> $45 -> banco $05 del trozo");
        check(dut.os_mode == 0 && last_cpu_d === 8'hzz, "trozo 1: sin falta");

        // ---------------------------------------------------------------- 2 MiB: R1 = $C0 pide el trozo 3
        back_to_menu;
        arrancar(6'd0);
        exteriores(8'h00, 8'hC0, 8'h00, 8'hE0);
        cpu_write(16'h5FF2, 8'h48);
        cpu_write(16'h5FF3, 8'h06);
        cpu_write(16'h5FF1, 8'h00);
        ventana(1, 8'h83, "R1 = $C0: trozo 3 (la ROM de 1 MiB necesita R1 = $40)");
        back_to_menu;

        // ---------------------------------------------------------------- falta normal: opcode en otro trozo
        arrancar(6'd0);
        exteriores(8'h00, 8'h40, 8'h00, 8'hE0);
        falta(16'hFFFC, "salto al trozo 1 por un opcode: $6C");
        ventana(1, 8'h01, "falta: trozo 1 sin bit 7");
        back_to_menu;

        // ---------------------------------------------------------------- otro mapper en el 114: sin petición
        start_game(8'd0, 5'd1, 8'd0, 8'd0);
        cpu_write(16'h5FF1, 8'h00);
        check(dut.os_mode == 0, "NROM: $5FF1 no hace nada");
        expect_prg(16'h8016, 19'h00016, "NROM: sin vuelta");
        check(last_cpu_d === 8'hzz, "NROM: nadie conduce");
        back_to_menu;

        if (errors == 0) $display("tb_m45_mj: TODO BIEN");
        else             $display("tb_m45_mj: %0d FALLOS", errors);
        $finish;
    end
endmodule
