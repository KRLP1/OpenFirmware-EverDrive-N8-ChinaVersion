// tb_ss_mapas.v — Save states, fase 3: la exportación de cada mapper admitido es la del modelo (tools/bios/ss_mapas.py)
// y, tras más escrituras, repetir las de reposición (la tabla del OS y el código del MMC1/MMC3) la deja igual que al
// guardar. Los vectores los genera hdl/tools/gen_ss_mapas.py (out/ss_mapas_vec.vh). Además: los contadores en pausa en el
// modo SS y que, con el gancho activo, los mappers no ven las escrituras del sondeo en $4200-$43FF.
// Ejecutar: make -C hdl sim
`timescale 1ns/1ps

module tb_ss_mapas;

`include "tb_bus.vh"

    reg [7:0] v;
    task leer(input [15:0] a);
        begin
            cpu_read(a);
            v = last_cpu_d;
        end
    endtask
    task leer_esperar(input [15:0] a, input [7:0] want, input [8*64-1:0] msg);
        begin
            expect_read(a, 8'hFF, want, msg);
        end
    endtask
    reg [7:0] vec_lo;
    task nmi_vector;
        begin
            cpu_write(16'h01FD, 8'h80); cpu_write(16'h01FC, 8'h12); cpu_write(16'h01FB, 8'h24);
            cpu_read(16'hFFFA); vec_lo = last_cpu_d;
            cpu_read(16'hFFFB); v = last_cpu_d;
            check(vec_lo === 8'h00 && v === 8'h42, "gancho: vector $4200");
        end
    endtask
    task sondeo(input [7:0] pad);
        integer k;
        begin
            cpu_write(16'h43F0, 8'h77);
            cpu_write(16'h4016, 8'h01);
            cpu_write(16'h4016, 8'h00);
            for (k = 7; k >= 0; k = k - 1) begin
                cpu_read(16'h4016);
                cpu_write(16'h43F4, 8'h40 | pad[k]);
            end
            leer(16'h43F8);
        end
    endtask
    task salida;
        begin
            cpu_read(16'hFFFA);
            cpu_read(16'hFFFB);
            check(last_cpu_d === 8'hzz, "salida: $FFFB sin gancho");
        end
    endtask
    // Una lectura de la PPU (los latches del MMC2/MMC4 la ven en el dominio de clk: /RD bajo y luego alto un ciclo de CPU)
    task ppu_leer(input [13:0] a);
        begin
            ppu_a = a; ppu_wr_n = 1'b1; ppu_rd_n = 1'b0;
            cpu_read(16'h0000);             // (M2 sigue: sin él la FPGA lo tomaría por un reset)
            ppu_rd_n = 1'b1;
            cpu_read(16'h0000);
        end
    endtask
    task arrancar(input [7:0] mapper, input [7:0] cfg_v, input [7:0] r133, input [3:0] sub);
        begin
            os_reg(8'd132, 8'd1);
            os_reg(8'd133, r133);
            os_reg(8'd134, cfg_v);
            os_reg(8'd136, 8'd0);
            os_reg(8'd141, {sub, 4'd0});
            os_reg(8'd144, 8'h01);
            os_reg(8'd131, mapper);
            cpu_read(16'h0000);
        end
    endtask

    initial begin
        repeat (4) cpu_read(16'h0000);
`include "ss_mapas_vec.vh"

        // ================================================= el sondeo no toca los registros de $4100/$4120
        arrancar(8'd79, 8'h01, 8'h00, 4'd0);
        cpu_write(16'h4100, 8'h0D);
        nmi_vector; sondeo(8'h00); salida;
        nmi_vector; sondeo(8'h00);
        leer_esperar(16'h43E8, 8'h0D, "79: el sondeo no cambia $4100");
        salida;
        back_to_menu;
        arrancar(8'd189, 8'h01, 8'h00, 4'd0);
        cpu_write(16'h4120, 8'h33);
        nmi_vector; sondeo(8'h00); salida;
        nmi_vector; sondeo(8'h00);
        leer_esperar(16'h43DE, 8'h33, "189: el sondeo no cambia $4120");
        salida;
        back_to_menu;
        // sin el gancho, la M4K no se mira: el mapper ve $43F0 como antes
        os_reg(8'd132, 8'd1); os_reg(8'd133, 8'h00); os_reg(8'd134, 8'h01); os_reg(8'd141, 8'h00);
        os_reg(8'd144, 8'h00); os_reg(8'd131, 8'd79); cpu_read(16'h0000);
        cpu_write(16'h43F0, 8'h05);
        check(dut.m079.prg == 1'b0 && dut.m079.chr == 3'd5, "79 sin gancho: $43F0 llega al mapper");
        back_to_menu;

        // ================================================= 48: el contador de IRQ en pausa en el modo SS
        arrancar(8'd48, 8'h01, 8'h00, 4'd0);
        nmi_vector; sondeo(8'h00);
        cpu_write(16'h43F5, 8'h01);
        check(dut.ss_os == 1 && dut.m033.pausa == 1, "48: modo SS, en pausa");
        cpu_write(16'h43F6, 8'h00);
        check(dut.m033.pausa == 0, "48: fuera del modo SS, sin pausa");
        salida;
        back_to_menu;

        if (errors == 0) $display("tb_ss_mapas: OK");
        else $display("tb_ss_mapas: %0d FALLARON", errors);
        $finish;
    end

endmodule
