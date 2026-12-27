// tb_cache162.v — Mapper 162 (Waixing FS304) con la caché de bancos (116.RBF: mapper_fs304_cache.v + n8_os_iface.v).
//   - encendido: registros a cero, banco de 32 KiB 2 (páginas 4 y 5); la tabla lleva cada banco de 8 KiB a su hueco;
//   - el cambio de banco como el Zelda ($5300 = 7 y luego 4; $5200, $5000, $5100): banco = {$5200, $5000.3-2, A16, A15};
//   - una ventana con su página fuera para al juego en la siguiente lectura de la ROM ($6C $FC $FF), página en $5FF9;
//   - en el modo OS los registros no cambian; RESET los vuelve a cero;
//   - la PRG-RAM de $6000-$7FFF (con pila) y la CHR automática ($5000 bit 7: CHR A12 = el PPU A9 de la última lectura
//     de la tabla de nombres, sin los atributos ni las escrituras).
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_116).
`timescale 1ns/1ps

module tb_cache162;

`include "tb_bus.vh"

    task tabla(input [7:0] idx, input [7:0] val);
        begin os_reg(8'd145, idx); os_reg(8'd146, val); end
    endtask

    task ventana(input [2:0] i, input [7:0] want, input [8*64-1:0] msg);
        begin expect_read(16'h5FF8 + i, 8'hFF, want, msg); end
    endtask

    task parada(input [15:0] pc, input [8*64-1:0] msg);
        begin
            cpu_read(pc);
            check(last_cpu_d === 8'h6C, msg);
            cpu_read(pc + 1);
            check(last_cpu_d === 8'hFC, "parada: $FC");
            cpu_read(pc + 2);
            check(last_cpu_d === 8'hFF, "parada: $FF");
            check(dut.os_mode == 1, "parada: modo OS tras el JMP ($FFFC)");
        end
    endtask

    task arrancar;
        begin start_game12(12'd162, 4'd0, 5'd31, 8'h80, 8'h01); end
    endtask

    // lectura de la PPU que dura dos ciclos de la PPU (la de la tabla de nombres o la de los atributos)
    task ppu_leer(input [13:0] addr);
        begin ppu_rd_n = 1; #50; ppu_access(addr, 0); #100; ppu_rd_n = 1; #50; end
    endtask

    // expect_chr y luego /RD arriba (la FPGA toma el A9 dos ciclos de clk después de la bajada)
    task chr(input [13:0] addr, input [18:0] want, input [8*64-1:0] msg);
        begin ppu_rd_n = 1; #50; expect_chr(addr, want, msg); #100; ppu_rd_n = 1; #50; end
    endtask

    initial begin
        $dumpfile("tb_cache162.vcd");
        $dumpvars(0, tb_cache162);
        repeat (4) cpu_read(16'h0000);

        tabla(8'd4, 8'h80);                                 // página 4 (bancos 8-9) -> hueco 0
        tabla(8'd5, 8'h81);                                 // página 5 (bancos 10-11) -> hueco 1

        arrancar;
        check(dut.os_mode == 0, "mapper 162 en el 116: modo juego");
        expect_prg(16'h8010, 19'h00010, "encendido: $8000 = banco 8 -> hueco 0");
        expect_prg(16'hA010, 19'h02010, "encendido: $A000 = banco 9");
        expect_prg(16'hC010, 19'h04010, "encendido: $C000 = banco 10 -> hueco 1");
        expect_prg(16'hFFFC, 19'h07FFC, "encendido: vector de RESET en el hueco 1");
        check(last_cpu_d === 8'hzz, "encendido: sin parada");

        // PRG-RAM
        cpu_write(16'h6123, 8'h5A);
        check(last_ram_ce && last_ram_we && !last_prg_ce, "PRG-RAM: escritura en $6123");
        cpu_read(16'h7FFF);
        check(last_ram_ce && !last_prg_ce, "PRG-RAM: lectura en $7FFF");
        cpu_read(16'h5000);
        check(!last_ram_ce && !last_prg_ce, "$5000: ni RAM ni ROM");

        // $5300 = 7: A16 = $5000.1 (0), A15 = $5000.0 (0): banco 0 (página 0), fuera
        cpu_write(16'h5300, 8'h07);
        parada(16'hE023, "$5300 = 7: banco 0 fuera");
        ventana(1, 8'h00, "$5300 = 7: página 0 en $5FF9");
        ventana(5, 8'h23, "$5300 = 7: vuelta a $E023 (bajo)");
        ventana(6, 8'hE0, "$5300 = 7: vuelta a $E023 (alto, bit 15 = 1)");
        cpu_write(16'h5300, 8'h04);                         // modo OS: congelado
        check(dut.m162c.r3 == 8'h07, "modo OS: $5300 sin cambiar");
        tabla(8'd0, 8'h82);                                 // página 0 -> hueco 2
        tabla(8'd1, 8'h83);                                 // página 1 -> hueco 3
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h08010, "banco 0: $8000 -> hueco 2");
        expect_prg(16'hE010, 19'h0E010, "banco 0: $E000 -> hueco 3");
        check(dut.os_mode == 0, "banco 0: sin parada");

        // $5300 = 4 (A15 = $5100.1): sigue el banco 0. Luego, como el Zelda, $5200 = 1, $5000 = $0E, $5100 = 2:
        // banco $10 (página $20), $1E (páginas $3C-$3D) y $1F (páginas $3E-$3F)
        cpu_write(16'h5300, 8'h04);
        cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h08010, "$5300 = 4: banco 0 aún");
        check(dut.os_mode == 0, "$5300 = 4: sin parada");
        cpu_write(16'h5200, 8'h01);
        parada(16'hE030, "$5200 = 1: banco $10 fuera");
        ventana(1, 8'h20, "$5200 = 1: página $20 en $5FF9");
        tabla(8'h20, 8'h86);                                // página $20 -> hueco 6
        tabla(8'h21, 8'h87);
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h18010, "$10: $8000 = banco $40 -> hueco 6");
        cpu_write(16'h5000, 8'h0E);
        parada(16'hE036, "$5000 = $0E: banco $1E fuera");
        ventana(1, 8'h3C, "$5000 = $0E: página $3C en $5FF9");
        tabla(8'h3C, 8'h88);
        tabla(8'h3D, 8'h89);
        tabla(8'h3E, 8'h84);
        tabla(8'h3F, 8'h85);
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h0000);
        expect_prg(16'hE010, 19'h26010, "$1E: $E000 = banco $7B -> hueco 9");
        cpu_write(16'h5100, 8'h02);
        cpu_read(16'h0000);
        check(dut.os_mode == 0, "$1F: sin parada (páginas cargadas)");
        expect_prg(16'h8010, 19'h10010, "$1F: $8000 = banco $7C -> hueco 4");
        expect_prg(16'hE010, 19'h16010, "$1F: $E000 = banco $7F -> hueco 5");
        check(dut.os_mode == 0, "$1F: sin parada");

        // CHR automática: con $5000 bit 7 = 0, A12 de la PPU; con 1, el A9 de la tabla de nombres
        chr(14'h1010, 19'h01010, "CHR: $1010 sin automática");
        cpu_write(16'h5000, 8'h8E);
        ppu_leer(14'h2200);                                 // fila 16 (A9 = 1)
        chr(14'h0010, 19'h01010, "CHR: tras la fila 16, $0010 -> $1010");
        ppu_leer(14'h23C0);                                 // atributos (A9 = 1, A9-A6 = 1111): no cuentan
        ppu_leer(14'h2040);                                 // fila 2 (A9 = 0)
        ppu_leer(14'h23C8);
        chr(14'h1010, 19'h00010, "CHR: tras la fila 2, $1010 -> $0010");
        ppu_access(14'h2210, 1);                            // escritura de la CPU ($2007): no cuenta
        ppu_wr_n = 1; #50;
        chr(14'h1010, 19'h00010, "CHR: una escritura no cambia la mitad");
        cpu_write(16'h5000, 8'h0E);
        chr(14'h1010, 19'h01010, "CHR: sin automática otra vez");
        expect_a10(14'h2400, 1'b1, "espejado vertical (cfg)");

        back_to_menu;
        ventana(0, 8'h00, "RESET: nada pendiente");
        arrancar;
        expect_prg(16'h8010, 19'h00010, "RESET: banco 2 otra vez");
        check(dut.os_mode == 0, "RESET: sin parada");

        if (errors == 0) $display("tb_cache162: TODO BIEN");
        else             $display("tb_cache162: %0d FALLOS", errors);
        $finish;
    end
endmodule
