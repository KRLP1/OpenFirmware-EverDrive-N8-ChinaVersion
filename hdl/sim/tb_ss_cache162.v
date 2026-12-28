// tb_ss_cache162.v — Save states en un RBF con paradas (116.RBF, mapper 162; docs/save-states-diseno.md, «ROM grandes»).
//   - la exportación de los registros, y que en el gancho y en el modo SS no se escriben ni hay paradas;
//   - una parada normal conserva los save states (reg 149) y lo que el OS escribe en $4015 no entra en la copia de la APU;
//   - al cargar un estado cuya página no está: el jmp ($FFFA) de la salida va al OS ($8000), con la página en $5FF9 y en
//     $5FF4/$5FF5; ya cargada, la vuelta a $5FF8 sirve JMP ($FFFA) y el vector sale de la ROM.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_116).        GPL-3.0-or-later.
`timescale 1ns/1ps
module tb_ss_cache162;
`include "tb_bus.vh"
    task tabla(input [7:0] i, input [7:0] v);
        begin os_reg(8'd145, i); os_reg(8'd146, v); end
    endtask
    task lee(input [15:0] a, input [7:0] want, input [8*64-1:0] msg); expect_read(a, 8'hFF, want, msg); endtask
    reg [7:0] mando_d = 8'h40;
    assign cpu_d = (ext_on && m2 && cpu_rw) ? mando_d : 8'hzz;
    task mando(input [7:0] pad);
        integer k;
        begin
            cpu_write(16'h4016, 8'h01); cpu_write(16'h4016, 8'h00);
            ext_on = 1'b1;
            for (k = 7; k >= 0; k = k - 1) begin mando_d = 8'h40 | pad[k]; cpu_read(16'h4016); end
            ext_on = 1'b0;
        end
    endtask
    task gancho;                                // la combinación dos veces, el NMI y el programa del gancho
        begin
            mando(8'h00); mando(dut.ss.c_menu); mando(dut.ss.c_menu);
            cpu_write(16'h01FD, 8'h80); cpu_write(16'h01FC, 8'h12); cpu_write(16'h01FB, 8'h24);
            lee(16'hFFFA, 8'h00, "gancho: vector bajo"); lee(16'hFFFB, 8'h42, "gancho: vector alto");
            cpu_write(16'h43F0, 8'h77);
            lee(16'h43F8, 8'h03, "gancho: accion");
        end
    endtask
    task estado(input [7:0] a, input [7:0] b, input [7:0] c, input [7:0] d, input [8*64-1:0] msg);
        begin lee(16'h43E8, a, msg); lee(16'h43E9, b, msg); lee(16'h43EA, c, msg); lee(16'h43EB, d, msg); end
    endtask
    initial begin
        repeat (4) cpu_read(16'h0000);
        lee(16'h43E7, 8'hA5, "el 116 lleva el motor");
        tabla(8'd4, 8'h80); tabla(8'd5, 8'h81);             // el banco del encendido
        tabla(8'd8, 8'h82); tabla(8'd9, 8'h83);             // el banco 4
        os_reg(8'd144, 8'h01);
        check(dut.ss_cfg == 8'd0, "el 144 es aqui el trozo, no los save states");
        os_reg(8'd149, 8'h01);
        start_game12(12'd162, 4'd0, 5'd31, 8'h80, 8'h01);
        cpu_write(16'h2000, 8'h90); cpu_write(16'h2001, 8'h1E);
        cpu_write(16'h4015, 8'h1F);
        // banco 4 = {00, 01, 0, 0}: $5300 = 7, $5000 = 4
        cpu_write(16'h5300, 8'h07); cpu_write(16'h5000, 8'h04); cpu_write(16'h5100, 8'h55);
        cpu_read(16'h0000); cpu_read(16'h0000);
        expect_prg(16'hFFFC, 19'h0FFFC, "banco 4: hueco 3");

        gancho;
        estado(8'h04, 8'h55, 8'h00, 8'h07, "exportacion");
        cpu_write(16'h43F5, 8'h00);
        check(dut.ss_os == 1'b1, "modo SS");
        cpu_write(16'h5000, 8'h0F); cpu_write(16'h5200, 8'h03);
        estado(8'h04, 8'h55, 8'h00, 8'h07, "modo SS: los registros no cambian");
        cpu_write(16'h43F6, 8'h00);

        // cargar un estado del banco 16 ($5200 = 1): paginas 32 y 33, que no estan
        cpu_write(16'h5000, 8'h00); cpu_write(16'h5100, 8'h22); cpu_write(16'h5200, 8'h01); cpu_write(16'h5300, 8'h07);
        estado(8'h00, 8'h22, 8'h01, 8'h07, "repuesto");
        check(dut.os_mode == 0, "reponer no para");
        repeat (6) cpu_read(16'h43F0);
        lee(16'hFFFA, 8'h00, "salida con falta: $8000 bajo");
        check(dut.os_mode == 0, "salida: aun no");
        lee(16'hFFFB, 8'h80, "salida con falta: $8000 alto");
        check(dut.os_mode == 1, "salida con falta: modo OS");
        check(dut.ss_cfg == 8'd1, "la parada conserva los save states");
        lee(16'h5FF8, 8'h4D, "pendiente"); lee(16'h5FF9, 8'd32, "pagina 32");
        lee(16'h5FFD, 8'hF8, "vuelta bajo"); lee(16'h5FFE, 8'h5F, "vuelta alto");
        lee(16'h5FF0, 8'h90, "PPUCTRL"); lee(16'h5FF1, 8'h1E, "PPUMASK");
        lee(16'h5FF7, 8'h81, "parada de la salida, save states activos");
        cpu_write(16'h4015, 8'h0F);                         // (lo que hace arranque.s)
        cpu_read(16'h0000);
        lee(16'h43D5, 8'h1F, "$4015 del juego, no el del OS");
        lee(16'h5FF4, 8'h80, "en vivo: falta"); lee(16'h5FF5, 8'd32, "en vivo: la 32");
        tabla(8'd32, 8'h84); repeat (3) cpu_read(16'h0000);
        lee(16'h5FF4, 8'h80, "en vivo: falta otra"); lee(16'h5FF5, 8'd33, "en vivo: la 33");
        tabla(8'd33, 8'h85); repeat (3) cpu_read(16'h0000);
        lee(16'h5FF4, 8'h00, "en vivo: nada");
        os_reg(8'd144, 8'h00);
        lee(16'h5FF8, 8'h00, "ya no hay nada pendiente");
        os_reg(8'd141, 8'h00); os_reg(8'd131, 8'd162);
        lee(16'h5FF8, 8'h6C, "vuelta: JMP"); lee(16'h5FF9, 8'hFA, "vuelta: ($FFFA) bajo"); lee(16'h5FFA, 8'hFF, "vuelta: alto");
        expect_prg(16'hFFFA, 19'h17FFA, "el vector, de la pagina 33 (hueco 5)");
        check(last_cpu_d === 8'hzz, "vector bajo de la ROM");
        cpu_read(16'hFFFB);
        check(last_cpu_d === 8'hzz && dut.os_mode == 0, "vector alto de la ROM");
        cpu_read(16'h5FF8);
        check(last_cpu_d === 8'hzz, "$5FF8 ya no lo sirve la FPGA");

        // sigue habiendo gancho y, sin cambiar nada, la salida no para
        gancho;
        estado(8'h00, 8'h22, 8'h01, 8'h07, "exportacion tras la parada");
        cpu_write(16'h43F6, 8'h00);
        cpu_read(16'hFFFA); check(last_cpu_d === 8'hzz, "salida sin falta");
        cpu_read(16'hFFFB); check(last_cpu_d === 8'hzz && dut.os_mode == 0, "salida sin falta: sigue el juego");

        // el NMI enganchado con una falta pendiente: entra el gancho, no la parada
        mando(8'h00); mando(dut.ss.c_menu); mando(dut.ss.c_menu);
        cpu_write(16'h5200, 8'h02);
        cpu_write(16'h01FD, 8'h80); cpu_write(16'h01FC, 8'h12); cpu_write(16'h01FB, 8'h24);
        lee(16'hFFFA, 8'h00, "falta y gancho: bajo"); lee(16'hFFFB, 8'h42, "falta y gancho: alto");
        cpu_write(16'h43F0, 8'h77);
        cpu_write(16'h43F5, 8'h00);
        cpu_read(16'h8000); cpu_read(16'hD600);
        check(last_cpu_d === 8'hzz && dut.os_mode == 0, "modo SS con falta: ninguna parada");
        cpu_write(16'h43F6, 8'h00);
        lee(16'hFFFA, 8'h00, "y para en la salida"); lee(16'hFFFB, 8'h80, "y para en la salida (alto)");
        lee(16'h5FF9, 8'd64, "pagina 64");
        back_to_menu;
        check(dut.ss_cfg == 8'd0, "RESET: sin save states");
        lee(16'h5FF7, 8'h00, "RESET: nada de la salida");
        if (errors == 0) $display("OK: save states en el 116.RBF"); else $display("FALLARON %0d", errors);
        $finish;
    end
endmodule
