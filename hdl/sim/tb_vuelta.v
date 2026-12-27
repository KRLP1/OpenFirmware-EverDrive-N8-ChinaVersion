// tb_vuelta.v — Vuelta suave al OS del 112.RBF (prueba F0 del multijuego, ver n8_os_iface.v). Con el mapper 766:
//   - escribir $A5 en $5FF0 desde la ROM: las tres lecturas siguientes de $8000-$FFFF las contesta la FPGA con
//     JMP ($FFFC) ($6C $FC $FF) y luego se vuelve al modo OS; el vector sale de la PRG-RAM del OS;
//   - escribir $5A en $5FF0: modo OS al acabar la escritura (el código está en la RAM y hace JMP ($FFFC));
//   - con otro mapper, la escritura en $5FF0 no hace nada; y RESET sigue volviendo al menú.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_112).
`timescale 1ns/1ps

module tb_vuelta;

`include "tb_bus.vh"

    task arrancar_766;
        begin
            start_game12(12'd766, 4'd0, 5'd1, 8'd0, 8'd0);   // 32 KiB de PRG, 8 KiB de CHR
        end
    endtask

    initial begin
        $dumpfile("tb_vuelta.vcd");
        $dumpvars(0, tb_vuelta);
        repeat (4) cpu_read(16'h0000);
        check(dut.os_mode == 1, "arranca en modo OS");

        // ---------------------------------------------------------------- $A5: vuelta con salto
        arrancar_766;
        check(dut.os_mode == 0, "766: modo juego");
        expect_prg(16'h8016, 19'h00016, "766: la ROM se lee de la SRAM PRG");
        check(cpu_d === 8'hzz && last_cpu_d === 8'hzz, "766: la FPGA no conduce la ROM normal");
        cpu_write(16'h5FF0, 8'hA5);                      // STA $5FF0 (en la ROM, p. ej. en $8013)
        check(dut.os_mode == 0, "A5: sigue en modo juego tras la escritura");
        cpu_read(16'h8016);
        check(last_cpu_d === 8'h6C, "A5: opcode = $6C");
        cpu_read(16'h8017);
        check(last_cpu_d === 8'hFC, "A5: segundo byte = $FC");
        cpu_read(16'h8018);
        check(last_cpu_d === 8'hFF, "A5: tercer byte = $FF");
        check(dut.os_mode == 1, "A5: modo OS tras el JMP ($FFFC)");
        cpu_read(16'hFFFC);
        check(last_ram_ce && !last_prg_ce && last_prg_addr == 19'h1FFFC, "A5: vector RESET de la PRG-RAM del OS");
        check(last_cpu_d === 8'hzz, "A5: la FPGA ya no conduce");
        cpu_read(16'hFFFD);
        check(last_ram_ce && last_prg_addr == 19'h1FFFD, "A5: vector RESET (byte alto)");
        check({mode1, mode0} == 2'b11, "A5: bus_mode OS = 11");

        // ---------------------------------------------------------------- $5A: vuelta inmediata
        arrancar_766;
        check(dut.os_mode == 0, "766 (2): modo juego");
        cpu_read(16'h0300);                              // código en la RAM de la CPU
        cpu_write(16'h5FF0, 8'h5A);
        check(dut.os_mode == 1, "5A: modo OS al acabar la escritura");
        cpu_read(16'hFFFC);
        check(last_ram_ce && last_prg_addr == 19'h1FFFC && last_cpu_d === 8'hzz, "5A: vector de la PRG-RAM del OS");

        // ---------------------------------------------------------------- otro valor y otro mapper: nada
        arrancar_766;
        cpu_write(16'h5FF0, 8'h00);
        expect_prg(16'h8000, 19'h00000, "766: $00 en $5FF0 no hace nada");
        check(dut.os_mode == 0 && last_cpu_d === 8'hzz, "766: $00 sigue en el juego");
        back_to_menu;
        check(dut.os_mode == 1, "766: RESET vuelve al menú");

        start_game(8'd0, 5'd1, 8'd0, 8'd0);              // NROM (mapper 0)
        cpu_write(16'h5FF0, 8'hA5);
        expect_prg(16'h8016, 19'h00016, "NROM: $A5 en $5FF0 no hace nada");
        check(dut.os_mode == 0 && last_cpu_d === 8'hzz, "NROM: sigue en el juego y nadie conduce");
        cpu_write(16'h5FF0, 8'h5A);
        check(dut.os_mode == 0, "NROM: $5A en $5FF0 no hace nada");
        back_to_menu;

        if (errors == 0) $display("tb_vuelta: TODO BIEN");
        else             $display("tb_vuelta: %0d FALLOS", errors);
        $finish;
    end
endmodule
