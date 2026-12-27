// tb_cache5_8k.v — Caché de bancos del 117.RBF (n8_os_iface.v + mapper_mmc5 #(.CACHE(2))) con la PRG en
// páginas de 8 KiB (64 huecos; índices 0-127 de la tabla, la CHR en 128-255 como en el 112 de antes). Ver docs/cache-bancos.md.
//   - modo 3 (4 x 8 KiB): cada ventana con su hueco; falta de PRG con la página de 8 KiB en $5FF9;
//   - modos 1 y 2 (16 KiB): cada mitad de la ventana se busca por separado (dos huecos que no tienen por qué ser
//     contiguos); modo 0 (32 KiB): las cuatro ventanas;
//   - RAM en $8000-$DFFF ($5114-$5116 con el bit 7 a 0) y en $6000 sin parada;
//   - bits de uso: 8 bytes de PRG ($5FE0-$5FE7, huecos 0-63) y 8 de CHR ($5FE8-$5FEF);
//   - la CHR; RESET;
//   - ExRAM en modo 1 (atributos extendidos, Mega Man 7): el tile lee del hueco de su página ({$5130, ExRAM}), una
//     página que falta para al juego con su número en $5FF9 y los tiles encienden el bit de uso de su hueco.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_117).
`timescale 1ns/1ps

module tb_cache5_8k;

`include "tb_bus.vh"

    task tabla(input [7:0] idx, input [7:0] val);
        begin os_reg(8'd145, idx); os_reg(8'd146, val); end
    endtask

    task ventana(input [2:0] i, input [7:0] want, input [8*64-1:0] msg);
        begin expect_read(16'h5FF8 + i, 8'hFF, want, msg); end
    endtask

    // la parada (1.3.0.63): JMP ($6C6C) en un opcode seguro, el puntero de la FPGA ($8000) y el modo OS
    task parada(input [15:0] pc, input [8*64-1:0] msg);
        begin
            cpu_read(pc);
            check(last_cpu_d === 8'h6C, msg);
            cpu_read(pc + 1);
            check(last_cpu_d === 8'h6C, "parada: operando bajo $6C");
            cpu_read(pc + 2);
            check(last_cpu_d === 8'h6C, "parada: operando alto $6C");
            cpu_read(16'h6C6C);
            check(last_cpu_d === 8'h00, "parada: $6C6C = $00");
            cpu_read(16'h6C6D);
            check(last_cpu_d === 8'h80, "parada: $6C6D = $80");
            check(dut.os_mode == 1, "parada: modo OS tras el JMP ($6C6C)");
            cpu_read(16'h8000);
            check(last_cpu_d === 8'hzz && dut.os_mode == 1, "parada: el OS en $8000");
        end
    endtask

    // una lectura de la PPU con /RD bajando (la FPGA cuenta los flancos), tras un ciclo de la CPU en la RAM (en la
    // consola M2 no para: sin él, la FPGA vería un RESET)
    task ppu_leer(input [13:0] addr);
        begin ppu_rd_n = 1; ppu_wr_n = 1; cpu_read(16'h0000); ppu_a = addr; ppu_rd_n = 0; #120; end
    endtask

    // comienzo de una línea con el fondo en marcha: tres lecturas iguales de la tabla de nombres y una más arman la
    // línea; la siguiente lectura de un tile la empieza (in_frame). Luego un tile: nombre, atributo y patrón.
    task linea;
        begin
            ppu_leer(14'h2000); ppu_leer(14'h2000); ppu_leer(14'h2000); ppu_leer(14'h2000);
            ppu_leer(14'h0000);
        end
    endtask
    task tile_ext(input [13:0] patron, input [18:0] want, input [8*64-1:0] msg);
        begin
            ppu_leer(14'h2005);                             // nombre del tile 5
            ppu_leer(14'h23C1);                             // atributo (de la ExRAM)
            ppu_leer(patron);
            check(!chr_ce_n && chr_addr_now == want, msg);
            if (!(!chr_ce_n && chr_addr_now == want)) $display("      CHR 0x%05h, esperado 0x%05h", chr_addr_now, want);
            ppu_rd_n = 1; #60;
        end
    endtask

    task arrancar;
        begin start_game(8'd5, 5'd31, 8'd63, 8'd0); end
    endtask

    initial begin
        $dumpfile("tb_cache5_8k.vcd");
        $dumpvars(0, tb_cache5_8k);
        repeat (4) cpu_read(16'h0000);

        // ---------------------------------------------------------------- la tabla: páginas de 8 KiB
        tabla(8'd127, 8'hBF);                               // PRG 127 ($5117 = $FF al encender) -> hueco 63
        tabla(8'd0, 8'h80);                                 // PRG 0 -> 0
        tabla(8'd1, 8'h80 | 8'd40);                         // PRG 1 -> 40
        tabla(8'd4, 8'h85);                                 // PRG 4 -> 5
        tabla(8'd5, 8'h82);                                 // PRG 5 -> 2 (no contiguo)
        tabla(8'd126, 8'h83);                               // PRG 126 -> 3
        tabla(8'd124, 8'h84);                               // PRG 124 -> 4
        tabla(8'd125, 8'h86);                               // PRG 125 -> 6
        os_reg(8'd145, 8'd128);                             // CHR 0 y 1 -> huecos 0 y 1
        os_reg(8'd146, 8'h80);
        os_reg(8'd146, 8'h81);

        arrancar;
        check(dut.os_mode == 0, "MMC5 en el 117: modo juego");
        expect_prg(16'hFFFC, 19'h7FFFC, "encendido: modo 3, $5117 = $FF (página 127) -> hueco 63");
        check(last_cpu_d === 8'hzz, "encendido: sin parada");
        cpu_write(16'h2000, 8'hA8);                         // PPUCTRL (8x16)
        cpu_write(16'h5114, 8'h80);                         // $8000: banco 0 -> hueco 0
        cpu_write(16'h5115, 8'h81);                         // $A000: banco 1 -> hueco 40
        cpu_write(16'h5116, 8'h84);                         // $C000: banco 4 -> hueco 5
        expect_prg(16'h8010, 19'h00010, "modo 3: $8000 banco 0 -> hueco 0");
        expect_prg(16'hA010, 19'h50010, "modo 3: $A000 banco 1 -> hueco 40");
        expect_prg(16'hC010, 19'h0A010, "modo 3: $C000 banco 4 -> hueco 5");
        check(dut.os_mode == 0 && last_cpu_d === 8'hzz, "modo 3: sin parada");
        cpu_write(16'h5115, 8'h85);                         // $A000: banco 5 -> hueco 2
        expect_prg(16'hA020, 19'h04020, "modo 3: banco 5 -> hueco 2 (impar, sin pareja)");

        // ---------------------------------------------------------------- falta de PRG (banco impar, 8 KiB)
        cpu_write(16'h5115, 8'hA1);                         // banco 33: no está
        parada(16'hE123, "PRG: el opcode siguiente es $6C");
        ventana(0, 8'h4D, "PRG: pendiente");
        ventana(1, 8'h21, "PRG: página 33 (de 8 KiB)");
        ventana(2, 8'hA8, "PRG: el PPUCTRL del juego");
        ventana(5, 8'h23, "PRG: sigue en $E123 (bajo)");
        ventana(6, 8'hE1, "PRG: sigue en $E123 (alto)");
        expect_read(16'h5FE7, 8'hFF, 8'h80, "uso: el hueco 63 ($E000)");
        expect_read(16'h5FE0, 8'hFF, 8'h25, "uso: los huecos 0, 2 y 5");
        expect_read(16'h5FE8, 8'hFF, 8'h01, "uso: el hueco 0 de la CHR en $5FE8");
        tabla(8'd33, 8'h80 | 8'd17);                        // página 33 -> hueco 17
        os_reg(8'd147, 8'd0);
        repeat (2) cpu_read(16'h0000);
        expect_read(16'h5FE2, 8'hFF, 8'h02, "uso borrado: el hueco 17 ya está");
        expect_read(16'h5FE5, 8'hFF, 8'h00, "uso borrado: el hueco 40 no");
        os_reg(8'd144, 8'd0);
        arrancar;
        expect_prg(16'hA010, 19'h22010, "vuelta: $5115 = banco 33 -> hueco 17");
        check(last_cpu_d === 8'hzz && dut.os_mode == 0, "vuelta: sin parada");

        // ---------------------------------------------------------------- modo 1 (2 x 16 KiB): dos huecos por ventana
        cpu_write(16'h5115, 8'h84);                         // banco 4 (y 5) en $8000-$BFFF
        cpu_write(16'h5117, 8'hFC);                         // banco 124 (y 125) en $C000-$FFFF
        cpu_write(16'h5100, 8'h01);
        expect_prg(16'h8010, 19'h0A010, "modo 1: $8000 = banco 4 -> hueco 5");
        expect_prg(16'hA010, 19'h04010, "modo 1: $A000 = banco 5 -> hueco 2");
        expect_prg(16'hC010, 19'h08010, "modo 1: $C000 = banco 124 -> hueco 4");
        expect_prg(16'hE010, 19'h0C010, "modo 1: $E000 = banco 125 -> hueco 6");
        check(last_cpu_d === 8'hzz && dut.os_mode == 0, "modo 1: sin parada");
        cpu_write(16'h5114, 8'hC8);                         // no se usa en el modo 1: sin parada
        expect_prg(16'hE000, 19'h0C000, "modo 1: $5114 no se usa");
        cpu_write(16'h5115, 8'h8A);                         // banco 10/11: falta (la primera mitad)
        parada(16'hE200, "modo 1: falta la mitad baja");
        ventana(1, 8'h0A, "modo 1: página 10");
        tabla(8'd10, 8'h80 | 8'd20);
        os_reg(8'd144, 8'd0);
        arrancar;
        parada(16'hE210, "modo 1: falta la mitad alta");
        ventana(1, 8'h0B, "modo 1: página 11");
        tabla(8'd11, 8'h80 | 8'd30);
        os_reg(8'd144, 8'd0);
        arrancar;
        expect_prg(16'h8010, 19'h28010, "modo 1: banco 10 -> hueco 20");
        expect_prg(16'hA010, 19'h3C010, "modo 1: banco 11 -> hueco 30");
        check(last_cpu_d === 8'hzz && dut.os_mode == 0, "modo 1: ya sin parada");

        // ---------------------------------------------------------------- modo 2 y RAM
        cpu_write(16'h5102, 8'h02);
        cpu_write(16'h5103, 8'h01);
        cpu_write(16'h5100, 8'h02);
        cpu_write(16'h5116, 8'h02);                         // $C000: RAM banco 2
        expect_prg(16'hE010, 19'h08010, "modo 2: $E000 = $5117 entero (banco 124) -> hueco 4");
        check(dut.os_mode == 0, "modo 2: RAM en $C000 sin parada");
        cpu_write(16'h5115, 8'h03);                         // $8000-$BFFF: RAM bancos 2/3
        expect_prg(16'hE020, 19'h08020, "RAM en $8000: sin parada");
        check(dut.os_mode == 0, "RAM en $8000: modo juego");
        cpu_write(16'h5115, 8'h80);                         // banco 0/1

        // ---------------------------------------------------------------- modo 0 (32 KiB)
        tabla(8'd124, 8'h84);
        cpu_write(16'h5117, 8'hFF);                         // bancos 124-127
        cpu_write(16'h5100, 8'h00);
        expect_prg(16'h8010, 19'h08010, "modo 0: $8000 = banco 124 -> hueco 4");
        expect_prg(16'hA010, 19'h0C010, "modo 0: $A000 = banco 125 -> hueco 6");
        expect_prg(16'hC010, 19'h06010, "modo 0: $C000 = banco 126 -> hueco 3");
        expect_prg(16'hE010, 19'h7E010, "modo 0: $E000 = banco 127 -> hueco 63");
        check(last_cpu_d === 8'hzz && dut.os_mode == 0, "modo 0: sin parada");
        cpu_write(16'h5114, 8'h80);                         // $5114 volvía a estar en $C8 (sin página)
        cpu_write(16'h5100, 8'h03);

        // ---------------------------------------------------------------- CHR
        cpu_write(16'h5101, 8'h03);
        cpu_write(16'h5130, 8'h01);
        cpu_write(16'h5121, 8'h00);                         // banco 256 = página 32: no está
        parada(16'hE300, "CHR: parada");
        ventana(1, 8'hA0, "CHR: página 32 (bit 7)");
        tabla(8'd160, 8'h8C);
        tabla(8'd202, 8'h80 | 8'd9);                        // (para la ExRAM en modo 1, más abajo) -> hueco 9
        os_reg(8'd144, 8'd0);
        arrancar;
        expect_chr(14'h0410, 19'h18010, "CHR: página 32 -> hueco 12");
        check(dut.os_mode == 0, "CHR: sin parada tras cargarla");

        // ---------------------------------------------------------------- ExRAM en modo 1 (atributos extendidos)
        // tile 5: ExRAM = $15 y $5130 = 2 -> banco de 4 KiB {2, $15} = $95 -> página de 8 KiB $4A (índice 202), mitad alta
        cpu_write(16'h5104, 8'h02);
        cpu_write(16'h5C05, 8'h15);
        cpu_write(16'h5104, 8'h01);
        cpu_write(16'h5130, 8'h02);
        linea;
        check(dut.os_mode == 0, "ExRAM 1: modo juego");
        tile_ext(14'h0123, 19'h13123, "ExRAM 1: página 202 -> hueco 9, mitad alta");
        tile_ext(14'h1567, 19'h13567, "ExRAM 1: A12 de la PPU no cuenta (4 KiB)");
        // $5130 = 3 -> banco {3, $15} = $D5 -> página $6A (índice 234): no está
        cpu_read(16'hE3E0);                                 // (la primera lectura tras el OS ya pasó)
        cpu_write(16'h5130, 8'h03);
        linea;
        tile_ext(14'h0010, 19'h01010, "ExRAM 1: página que falta (hueco 0: el dato no vale)");
        cpu_read(16'hE3F0);
        check(last_cpu_d === 8'hzz && dut.os_mode == 0, "ExRAM 1: sin un opcode seguro no para (podría ser un dato)");
        cpu_write(16'h0010, 8'h00);
        parada(16'hE400, "ExRAM 1: parada por el tile, en el opcode tras una escritura");
        ventana(1, 8'hEA, "ExRAM 1: página 234 (bit 7)");
        expect_read(16'h5FE9, 8'hFF, 8'h12, "ExRAM 1: uso de los huecos 9 (el tile de antes) y 12");
        tabla(8'd234, 8'h80 | 8'd10);
        os_reg(8'd144, 8'd0);
        arrancar;
        check(dut.os_mode == 0, "ExRAM 1: sin parada tras cargarla");
        linea;
        tile_ext(14'h0010, 19'h15010, "ExRAM 1: página 234 -> hueco 10, mitad alta");
        cpu_read(16'hE410);
        check(last_cpu_d === 8'hzz && dut.os_mode == 0, "ExRAM 1: ya no para");
        cpu_write(16'h5104, 8'h02);

        // ---------------------------------------------------------------- RESET
        back_to_menu;
        ventana(0, 8'h00, "RESET: nada pendiente");
        tabla(8'd127, 8'h00);
        arrancar;
        parada(16'hFFF0, "RESET: $5117 = $FF ya no está: parada");
        ventana(1, 8'h7F, "RESET: página 127");

        if (errors == 0) $display("tb_cache5_8k: TODO BIEN");
        else             $display("tb_cache5_8k: %0d FALLOS", errors);
        $finish;
    end
endmodule
