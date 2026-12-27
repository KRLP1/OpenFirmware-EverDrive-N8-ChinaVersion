// tb_multijuego.v — Multijuego del 112.RBF (n8_os_iface.v): Action 52 (mapper 228) por trozos de 512 KiB.
//   - con el trozo cargado (reg 144) la ROM se lee de la SRAM PRG como siempre y la FPGA no conduce;
//   - una lectura de otro chip la contesta la FPGA con JMP ($FFFC) y vuelve al modo OS con lo pendiente marcado;
//   - el OS lo lee en $5FF8-$5FFF; el reg 144 lo borra; al repetir la escritura con el trozo nuevo, el juego sigue;
//   - RESET no deja nada pendiente; el 228 de otro RBF (sin N8_RBF_112) no está aquí.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_112).
`timescale 1ns/1ps

module tb_multijuego;

`include "tb_bus.vh"

    task arrancar(input [2:0] trozo);
        begin
            os_reg(8'd144, {5'd0, trozo});
            start_game(8'd228, 5'd31, 8'd63, 8'd0);          // 512 KiB de PRG (un trozo) y 512 KiB de CHR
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
            cpu_read(16'hFFFC);
            check(last_ram_ce && last_prg_addr == 19'h1FFFC && last_cpu_d === 8'hzz, "falta: vector del OS");
        end
    endtask

    initial begin
        $dumpfile("tb_multijuego.vcd");
        $dumpvars(0, tb_multijuego);
        repeat (4) cpu_read(16'h0000);
        ventana(0, 8'h00, "al encender no hay nada pendiente");

        // ---------------------------------------------------------------- arranque con el chip 0
        arrancar(3'd0);
        cpu_read(16'hFFFC);
        check(last_prg_ce && last_prg_addr == 19'h07FFC && last_cpu_d === 8'hzz, "chip 0: vector de la SRAM PRG");
        cpu_write(16'h8000, 8'h00);                         // escritura con el chip 0 (A12-A11 = 0)
        expect_prg(16'hFFDD, 19'h07FDD, "chip 0: sigue en la SRAM");
        check(last_cpu_d === 8'hzz, "chip 0: nadie conduce");
        // el reset de Action 52: STA $8800 (chip 1, banco 0, 32 KiB), luego el opcode en $FFDD
        cpu_write(16'h8800, 8'h00);
        falta(16'hFFDD, "chip 1: la lectura siguiente es $6C");
        ventana(0, 8'h4D, "pendiente: 'M'");
        ventana(1, 8'h01, "pendiente: trozo 1");
        ventana(2, 8'h00, "escritura: $8800 (bajo)");
        ventana(3, 8'h88, "escritura: $8800 (alto)");
        ventana(4, 8'h00, "escritura: dato");
        ventana(5, 8'hDD, "sigue en $FFDD (bajo)");
        ventana(6, 8'hFF, "sigue en $FFDD (alto)");
        ventana(7, 8'h00, "trozo cargado: 0");

        // ---------------------------------------------------------------- el OS carga el chip 1 y sigue
        os_reg(8'd144, 8'd1);
        ventana(0, 8'h00, "reg 144: ya no hay nada pendiente");
        ventana(7, 8'h01, "trozo cargado: 1");
        os_reg(8'd131, 8'd228);
        cpu_read(16'h0200);
        cpu_write(16'h8800, 8'h00);                         // la escritura repetida desde la RAM
        expect_prg(16'hFFDD, 19'h07FDD, "chip 1: el juego sigue en la SRAM (banco 0)");
        check(dut.os_mode == 0 && last_cpu_d === 8'hzz, "chip 1: modo juego y nadie conduce");
        // un juego del mismo chip: $8D06 = chip 1, PRG 20, 32 KiB -> 0x50000 + A14-A0
        cpu_write(16'h8D06, 8'h00);
        expect_prg(16'h801E, 19'h5001E, "chip 1: juego del mismo chip, sin vuelta");
        check(dut.os_mode == 0, "chip 1: sigue en el juego");

        // ---------------------------------------------------------------- chip 3 (= 2) desde el menú
        cpu_write(16'h9D05, 8'h00);                         // chip 3, PRG 20
        falta(16'h8016, "chip 3: vuelta");
        ventana(0, 8'h4D, "chip 3: pendiente");
        ventana(1, 8'h02, "chip 3: trozo 2");
        ventana(3, 8'h9D, "chip 3: escritura $9D05");
        ventana(2, 8'h05, "chip 3: escritura $9D05 (bajo)");
        ventana(5, 8'h16, "chip 3: sigue en $8016");
        ventana(6, 8'h80, "chip 3: sigue en $8016 (alto)");
        os_reg(8'd144, 8'd2);
        os_reg(8'd131, 8'd228);
        cpu_write(16'h9D05, 8'h00);
        expect_prg(16'h8016, 19'h50016, "chip 3: sigue en la SRAM");
        check(dut.os_mode == 0 && last_cpu_d === 8'hzz, "chip 3: en el juego");

        // ---------------------------------------------------------------- RESET: nada pendiente
        cpu_write(16'h8800, 8'h00);
        cpu_read(16'hFFDD);                                 // empieza la vuelta...
        back_to_menu;                                       // ...y llega un RESET
        check(dut.os_mode == 1, "RESET: modo OS");
        ventana(0, 8'h00, "RESET: nada pendiente");

        // ---------------------------------------------------------------- otro mapper en el 112.RBF: sin multijuego
        start_game(8'd0, 5'd1, 8'd0, 8'd0);
        cpu_write(16'h9800, 8'h00);
        expect_prg(16'h8016, 19'h00016, "NROM: sin vuelta");
        check(dut.os_mode == 0 && last_cpu_d === 8'hzz, "NROM: nadie conduce");
        back_to_menu;

        if (errors == 0) $display("tb_multijuego: TODO BIEN");
        else             $display("tb_multijuego: %0d FALLOS", errors);
        $finish;
    end
endmodule
