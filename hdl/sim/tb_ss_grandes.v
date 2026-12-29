// tb_ss_grandes.v — La exportación y la reposición de los mappers de los RBF con paradas (docs/save-states-diseno.md, «ROM
// grandes»). Se compila una vez por mapper (hdl/Makefile, SSG): MAPPER, SUB, MASCARA (los bits que existen de los 16 bytes que
// se exportan) y, para el 228 (una escritura en $8000-$FFFF) y el 176 (los bancos puestos no se escriben), LATCH y FK23C.
//   - en el gancho, lo escrito en $5000-$500F sale igual por $43E8-$43EF y $43D8-$43DF, sin que se pare;
//   - en el modo SS se ve la CHR-RAM donde la tiene el juego (el 176, en 0x40000);
//   - en el modo SS no cambia nada; una parada normal lo conserva todo; RESET borra los save states.
// GPL-3.0-or-later.
`timescale 1ns/1ps
`ifdef FK23C
`define CHR_SS 19'h40000        // la CHR-RAM del 176, en la mitad alta de la SRAM CHR
`else
`define CHR_SS 19'h00000
`endif
module tb_ss_grandes;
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
    reg [127:0] v, masc, copia;
    integer i, s;
    task exporta(input [127:0] w, input [8*64-1:0] msg);
        for (i = 0; i < 16; i = i + 1) lee((i < 8 ? 16'h43E8 : 16'h43D0) + i[15:0], w[8*i +: 8], msg);
    endtask
    task repone(input [127:0] w);
`ifdef LATCH
        cpu_write({1'b1, w[22:8]}, w[7:0]);
`elsif FK23C
        begin for (i = 0; i < 6; i = i + 1) cpu_write(16'h5000 + i[15:0], w[8*i +: 8]); cpu_write(16'h5006, w[80 +: 8]); end
`else
        for (i = 0; i < 16; i = i + 1) cpu_write(16'h5000 + i[15:0], w[8*i +: 8]);
`endif
    endtask
    initial begin
        masc = `MASCARA; s = 32'h1234567;
        repeat (4) cpu_read(16'h0000);
        lee(16'h43E7, 8'hA5, "este RBF lleva el motor");
        os_reg(8'd149, 8'h01);
        start_game12(`MAPPER, `SUB, 5'd31, 8'h80, 8'h01);
        copia = 0;
        repeat (6) begin
            for (i = 0; i < 4; i = i + 1) v[32*i +: 32] = $random(s);
            v = v & masc;
            gancho;
            repone(v);
`ifdef FK23C
            v[48 +: 32] = dut.ss_map[48 +: 32];
`endif
            exporta(v, "repuesto = exportado");
            check(dut.os_mode == 0, "reponer no para");
            cpu_write(16'h43F5, 8'h00);
            for (i = 0; i < 16; i = i + 1) cpu_write(16'h5000 + i[15:0], 8'hA5 ^ i[7:0]);
            for (i = 0; i < 8; i = i + 1) begin cpu_write(16'h8000 + i * 16'h1001, 8'h5A ^ i[7:0]); cpu_write(16'h6000 + i * 16'h401, 8'h3C ^ i[7:0]); end
            exporta(v, "modo SS: no cambian");
            expect_chr(14'h1123, `CHR_SS + 19'h1123, "modo SS: la CHR del juego"); ppu_rd_n = 1;
            cpu_write(16'h43F6, 8'h00);
            exporta(v, "al salir, tampoco");
            check(dut.os_mode == 0, "ni para");
            cpu_read(16'hFFFA); cpu_read(16'hFFFB);         // la salida: con lo que falte, al OS
            if (dut.os_mode) begin
                lee(16'h5FF8, 8'h4D, "pendiente"); lee(16'h5FFD, 8'hF8, "vuelta a $5FF8"); lee(16'h5FF7, 8'h81, "de la salida");
                check(dut.ss_cfg == 8'd1, "la parada conserva los save states");
                for (i = 0; i < 16; i = i + 1) cpu_write(16'h5000 + i[15:0], 8'h99);
                check(dut.ss_map == 128'd0 || dut.ss_map == v, "el modo OS no exporta otra cosa");
                if (dut.mj_cache) force dut.c_miss = 1'b0;      // (las tablas, en el banco de cada caché)
                cpu_read(16'h5FF9);
                os_reg(8'd144, dut.mj_cache ? 8'd0 : {2'd0, last_cpu_d[5:0]});
                os_reg(8'd141, `MAPPER >> 8); os_reg(8'd131, `MAPPER & 255);
`ifdef LATCH
                repone(v);                                      // el 112: el OS repite la última escritura
`endif
                cpu_read(16'h0000);
                // (el contador de la IRQ del 90, bytes 12 y 13, puede contar ya los ciclos de la CPU)
                check(((dut.ss_map ^ v) & (`MAPPER == 12'd256 && dut.mj_cache && masc[127:120] == 8'd0 ? ~(128'hFFFF << 96) : ~128'd0)) == 128'd0, "tras la parada, los mismos registros");
                lee(16'h5FF8, 8'h6C, "vuelta: JMP"); lee(16'h5FF9, 8'hFA, "($FFFA) bajo"); lee(16'h5FFA, 8'hFF, "alto");
                cpu_read(16'hFFFA); cpu_read(16'hFFFB);
                check(dut.os_mode == 0, "y sigue el juego");
                if (dut.mj_cache) release dut.c_miss;
            end
        end
        back_to_menu;
        check(dut.ss_cfg == 8'd0, "RESET: sin save states");
        if (errors == 0) $display("OK: save states, mapper %0d", `MAPPER); else $display("FALLARON %0d", errors);
        $finish;
    end
endmodule
