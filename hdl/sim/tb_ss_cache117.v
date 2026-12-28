// tb_ss_cache117.v — Save states en el 117.RBF (el MMC5 con la caché de bancos; docs/save-states-diseno.md, «ROM grandes»).
//   - el programa de la M4K repone los registros por sus direcciones ($5100-$5130) y la exportación los da igual;
//   - en el modo SS las escrituras del OS no llegan al mapper; al cargar no hay parada hasta el jmp ($FFFA);
//   - si falta la página de PRG o la de CHR, la parada es de la salida y vuelve por $5FF8; los registros se conservan;
//   - $5FF0/$5FF1 dan el PPUCTRL y el PPUMASK del juego; la parada conserva los save states y RESET los borra.
// GPL-3.0-or-later.
`timescale 1ns/1ps
module tb_ss_cache117;
`include "tb_bus.vh"
    reg [7:0] mando_d = 8'h40;
    assign cpu_d = (ext_on && m2 && cpu_rw) ? mando_d : 8'hzz;
    task lee(input [15:0] a, input [7:0] want, input [8*64-1:0] msg); expect_read(a, 8'hFF, want, msg); endtask
    task mando(input [7:0] pad);
        integer k;
        begin
            cpu_write(16'h4016, 8'h01); cpu_write(16'h4016, 8'h00);
            ext_on = 1'b1;
            for (k = 7; k >= 0; k = k - 1) begin mando_d = 8'h40 | pad[k]; cpu_read(16'h4016); end
            ext_on = 1'b0;
        end
    endtask
    task gancho;
        begin
            mando(8'h00); mando(dut.ss.c_menu); mando(dut.ss.c_menu);
            cpu_write(16'h01FD, 8'h80); cpu_write(16'h01FC, 8'h12); cpu_write(16'h01FB, 8'h24);
            lee(16'hFFFA, 8'h00, "gancho: vector bajo"); lee(16'hFFFB, 8'h42, "gancho: vector alto");
            cpu_write(16'h43F0, 8'h77);
            lee(16'h43F8, 8'h03, "gancho: accion");
        end
    endtask
    task tabla(input [7:0] pag, input [7:0] v); begin os_reg(8'd145, pag); os_reg(8'd146, v); end endtask
    task vuelta;
        begin
            os_reg(8'd144, 8'd0); os_reg(8'd141, 8'd0); os_reg(8'd131, 8'd5);
            cpu_read(16'h0000);
        end
    endtask
    // el estado: modo de 32 KiB, el banco `p` (página de 8 KiB / 4) y la CHR de 8 KiB `c` (con los bits altos `h`)
    task repone(input [4:0] p, input [7:0] c, input [1:0] h);
        begin
            cpu_write(16'h5100, 8'h00); cpu_write(16'h5101, 8'h00); cpu_write(16'h5117, {1'b1, p, 2'b00});
            cpu_write(16'h5130, {6'd0, h}); cpu_write(16'h5127, c); cpu_write(16'h5130, 8'h00);
        end
    endtask
    integer i, n;
    reg [127:0] v;
    task salida(input [7:0] falta);     // con esa página fuera de la tabla
        begin
            cpu_write(16'h2000, 8'hB0); cpu_write(16'h2001, 8'h1E);
            for (i = 0; i < 12; i = i + 1) cpu_read(16'h0000);
            check(dut.os_mode == 0, "reponer no para");
            v = dut.ss_map;
            cpu_read(16'hFFFA); check(last_cpu_d === 8'h00, "el vector, $8000 (bajo)");
            cpu_read(16'hFFFB); check(last_cpu_d === 8'h80, "el vector, $8000 (alto)");
            check(dut.os_mode == 1, "la salida para");
            lee(16'h5FF8, 8'h4D, "pendiente"); lee(16'h5FFD, 8'hF8, "vuelta a $5FF8 (bajo)");
            lee(16'h5FF7, 8'h81, "de la salida"); lee(16'h5FF5, falta, "la pagina que falta");
            lee(16'h5FF0, 8'hB0, "PPUCTRL del juego"); lee(16'h5FF1, 8'h1E, "PPUMASK del juego");
            check(dut.ss_cfg == 8'd1, "la parada conserva los save states");
            cpu_write(16'h5117, 8'hFF); cpu_write(16'h5127, 8'h33);
            tabla(falta, 8'h85);
            vuelta;
            for (i = 0; i < 12; i = i + 1) cpu_read(16'h0000);
            check(dut.ss_map == v, "tras la parada, lo mismo exportado");
            lee(16'h5FF8, 8'h6C, "vuelta: JMP"); lee(16'h5FF9, 8'hFA, "($FFFA) bajo"); lee(16'h5FFA, 8'hFF, "alto");
            cpu_read(16'hFFFA); check(last_cpu_d === 8'hzz, "el vector ya es el de la ROM");
            cpu_read(16'hFFFB);
            check(dut.os_mode == 0, "y sigue el juego");
        end
    endtask
    initial begin
        repeat (4) cpu_read(16'h0000);
        lee(16'h43E7, 8'hA5, "este RBF lleva el motor");
        // en la SRAM: la PRG 124-127 (el último banco) y la 0-3, y la CHR 0
        for (n = 0; n < 4; n = n + 1) begin tabla(8'd124 + n[7:0], 8'hBC + n[7:0]); tabla(n[7:0], 8'h80 + n[7:0]); end
        tabla(8'd128, 8'h80);
        os_reg(8'd149, 8'h01);
        start_game12(12'd5, 4'd0, 5'd31, 8'h80, 8'h01);
        for (i = 0; i < 12; i = i + 1) cpu_read(16'h0000);
        repone(5'd0, 8'h00, 2'd0);
        for (i = 0; i < 12; i = i + 1) cpu_read(16'h0000);
        cpu_read(16'hC000); check(dut.os_mode == 0, "el juego corre sin paradas");
        // capturar y salir sin que falte nada
        gancho;
        cpu_write(16'h43F5, 8'h00);
        v = dut.ss_map;
        repone(5'd9, 8'h77, 2'd3);                          // el OS: al mapper no le llega
        check(dut.ss_map == v && dut.m005.prg_bank[4] == 8'h80, "modo SS: el mapper no ve al OS");
        cpu_write(16'h43F6, 8'h00);
        cpu_read(16'hFFFA); cpu_read(16'hFFFB);
        check(dut.os_mode == 0, "salir con todo en la SRAM no para");
        // cargar un estado con la PRG fuera (página 20) y luego otro con la CHR fuera (página 128 + 9)
        tabla_llena;
        gancho; cpu_write(16'h43F5, 8'h00); cpu_write(16'h43F6, 8'h00);
        repone(5'd5, 8'h00, 2'd2);
        check(dut.ss_map[15:14] == 2'd2, "se exportan los bits altos de la CHR");
        salida(8'd20);
        gancho; cpu_write(16'h43F5, 8'h00); cpu_write(16'h43F6, 8'h00);
        repone(5'd0, 8'h09, 2'd0);
        salida(8'd137);
        back_to_menu;
        check(dut.ss_cfg == 8'd0, "RESET: sin save states");
        if (errors == 0) $display("OK: save states, 117.RBF"); else $display("FALLARON %0d", errors);
        $finish;
    end
    // las páginas 21-23 (el resto del banco 5) sí están: solo falta la 20. Se ponen a mano: el juego está en marcha.
    task tabla_llena;
        for (i = 21; i < 24; i = i + 1) dut.m005.cache.tabla[i] = 8'h90 + i[7:0];
    endtask
endmodule
