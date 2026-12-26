// tb_ss_mapas.v — Save states, fase 3: la exportación de cada mapper admitido es la del modelo (tools/bios/ss_mapas.py)
// y, tras más escrituras, repetir las de reposición (la tabla del OS y el código del MMC1/MMC3) la deja igual que al
// guardar. Los vectores los genera hdl/tools/gen_ss_mapas.py (out/ss_mapas_vec.vh). Además: los contadores en pausa en el
// modo SS y que, con el gancho activo, los mappers no ven las escrituras del programa del gancho en $4200-$43FF.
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
    task salida;
        begin
            cpu_read(16'hFFFA);
            cpu_read(16'hFFFB);
            check(last_cpu_d === 8'hzz, "salida: $FFFB sin gancho");
        end
    endtask
    // Motor v5: el juego lee el mando (el motor arma el byte con sus lecturas); con la combinación del menú leída dos
    // veces, el NMI tiene gancho y el programa guarda A y lee la acción. Dentro del gancho se lee la exportación.
    reg [7:0] mando_d = 8'h40;
    assign cpu_d = (ext_on && m2 && cpu_rw) ? mando_d : 8'hzz;
    task juego_lee(input [7:0] pad);            // strobe y 8 lecturas con los botones de pad (A primero)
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
            juego_lee(8'h00); juego_lee(dut.ss.c_menu); juego_lee(dut.ss.c_menu);
            nmi_vector;
            cpu_write(16'h43F0, 8'h77);
            leer(16'h43F8);
            check(v == 8'h03, "gancho: la acción del menú");
        end
    endtask
    task fuera;                                 // sin el modo SS: $43F6 borra la acción; el jmp ($FFFA) sin gancho
        begin
            cpu_write(16'h43F6, 8'h00);
            salida;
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
    task arrancar(input [11:0] mapper, input [7:0] cfg_v, input [7:0] r133, input [3:0] sub);
        begin
            os_reg(8'd132, 8'd1);
            os_reg(8'd133, r133);
            os_reg(8'd134, cfg_v);
            os_reg(8'd136, 8'd0);
            os_reg(8'd141, {sub, mapper[11:8]});
            os_reg(8'd144, 8'h01);
            os_reg(8'd131, mapper[7:0]);
            cpu_read(16'h0000);
        end
    endtask

    task arrancar1(input [11:0] mapper);        // como arrancar, con el RESET corto sin volver al menú
        begin
            os_reg(8'd132, 8'd1);
            os_reg(8'd133, 8'd0);
            os_reg(8'd134, 8'h01);
            os_reg(8'd136, 8'd1);
            os_reg(8'd141, {4'd0, mapper[11:8]});
            os_reg(8'd144, 8'h01);
            os_reg(8'd131, mapper[7:0]);
            cpu_read(16'h0000);
        end
    endtask

    integer partes, parte, c73;
    reg [15:0] g73, t73;
    reg [7:0]  m5e;
    reg [1:0]  b5e;
    reg [18:0] g5e;
    initial begin
        if (!$value$plusargs("partes=%d", partes)) partes = 1;
        if (!$value$plusargs("parte=%d", parte)) parte = 0;
        repeat (4) cpu_read(16'h0000);
`include "ss_mapas_vec.vh"
        if ($test$plusargs("solo_vec")) begin       // (al repartir los bloques: lo que sigue, solo una vez)
            if (errors == 0) $display("tb_ss_mapas: OK"); else $display("tb_ss_mapas: %0d FALLARON", errors);
            $finish;
        end

        // ================================================= el gancho no toca los registros de $4100/$4120
        arrancar(8'd79, 8'h01, 8'h00, 4'd0);
        cpu_write(16'h4100, 8'h0D);
        gancho; fuera;
        gancho;
        leer_esperar(16'h43E8, 8'h0D, "79: el gancho no cambia $4100");
        fuera;
        back_to_menu;
        arrancar(8'd189, 8'h01, 8'h00, 4'd0);
        cpu_write(16'h4120, 8'h33);
        gancho; fuera;
        gancho;
        leer_esperar(16'h43DE, 8'h33, "189: el gancho no cambia $4120");
        fuera;
        back_to_menu;
        // sin el gancho, la M4K no se mira: el mapper ve $43F0 como antes
        os_reg(8'd132, 8'd1); os_reg(8'd133, 8'h00); os_reg(8'd134, 8'h01); os_reg(8'd141, 8'h00);
        os_reg(8'd144, 8'h00); os_reg(8'd131, 8'd79); cpu_read(16'h0000);
        cpu_write(16'h43F0, 8'h05);
        check(dut.m079.prg == 1'b0 && dut.m079.chr == 3'd5, "79 sin gancho: $43F0 llega al mapper");
        back_to_menu;

        // ================================================= 48: el contador de IRQ en pausa en el modo SS
        arrancar(8'd48, 8'h01, 8'h00, 4'd0);
        gancho;
        cpu_write(16'h43F5, 8'h01);
        check(dut.ss_os == 1 && dut.m033.pausa == 1, "48: modo SS, en pausa");
        cpu_write(16'h43F6, 8'h00);
        check(dut.m033.pausa == 0, "48: fuera del modo SS, sin pausa");
        salida;
        back_to_menu;

        // ================================================= 73: el contador exacto, en pausa en el modo SS
        for (c73 = 0; c73 < 2; c73 = c73 + 1) begin       // 0: 16 bits; 1: 8 bits
            arrancar(8'd73, 8'h01, 8'h80, 4'd0);
            cpu_write(16'h8000, 8'h04); cpu_write(16'h9000, 8'h03); cpu_write(16'hA000, 8'h02); cpu_write(16'hB000, 8'h01);
            cpu_write(16'hC000, c73 ? 8'h07 : 8'h03);
            repeat (20) cpu_read(16'h0000);
            gancho;
            cpu_write(16'h43F5, 8'h01);
            g73 = dut.m408.cnt;  t73 = g73 + 16'd1;
            check(g73 != 16'h1234, "73: el contador ha corrido");
            leer_esperar(16'h43EC, g73[7:0], "73: contador, byte bajo");
            leer_esperar(16'h43ED, g73[15:8], "73: contador, byte alto");
            repeat (30) cpu_read(16'h0000);
            check(dut.m408.cnt === g73, "73: el contador no corre en el modo SS");
            cpu_write(16'h43F6, 8'h00);
            repeat (50) cpu_read(16'h0000);
            // la tabla: el contador como recarga, $C000, y la recarga de verdad
            cpu_write(16'h8000, g73[3:0]); cpu_write(16'h9000, g73[7:4]); cpu_write(16'hA000, g73[11:8]); cpu_write(16'hB000, g73[15:12]);
            cpu_write(16'hC000, 8'h02); cpu_read(16'h0000); cpu_write(16'hC000, c73 ? 8'h07 : 8'h03);
            check(dut.m408.cnt === {c73 ? g73[15:8] : t73[15:8], t73[7:0]}, "73: el contador repuesto");   // (ya cuenta el ciclo de la escritura)
            cpu_write(16'h8000, 8'h04); cpu_write(16'h9000, 8'h03); cpu_write(16'hA000, 8'h02); cpu_write(16'hB000, 8'h01);
            check(dut.m408.lat === 16'h1234, "73: la recarga de verdad");
            salida;
            back_to_menu;
        end

        // ================================================= 119: el modo SS enseña la CHR-RAM (0x7C000), no la CHR-ROM
        arrancar(8'd119, 8'h01, 8'h07, 4'd0);
        gancho;
        cpu_write(16'h43F5, 8'h00);
        expect_chr(14'h0123, 19'h7C123, "119: modo SS, CHR-RAM $0123");
        expect_chr(14'h1FFF, 19'h7DFFF, "119: modo SS, CHR-RAM $1FFF");
        ppu_a = 14'h0456; ppu_wr_n = 1'b0; #200;
        check(!chr_ce_n && !chr_we_n && chr_addr_now == 19'h7C456, "119: modo SS, la CHR-RAM se escribe");
        ppu_wr_n = 1'b1; #200;
        cpu_write(16'h43F7, 8'h01);
        expect_chr(14'h0123, 19'h7F123, "119: modo SS, la vista de la fuente");
        ppu_a = 14'h0456; ppu_wr_n = 1'b0; #200;
        check(chr_we_n, "119: la fuente no se escribe");
        ppu_wr_n = 1'b1; #200;
        cpu_write(16'h43F7, 8'h00);
        cpu_write(16'h43F6, 8'h00);
        salida;
        back_to_menu;
        arrancar(8'd4, 8'h01, 8'h07, 4'd0);
        gancho;
        cpu_write(16'h43F5, 8'h00);
        expect_chr(14'h0123, 19'h00123, "4: modo SS, la CHR del banco 0");
        ppu_a = 14'h0456; ppu_wr_n = 1'b0; #200;
        check(chr_we_n, "4: modo SS, la CHR-ROM no se escribe");
        ppu_wr_n = 1'b1; #200;
        cpu_write(16'h43F6, 8'h00);
        salida;
        back_to_menu;

        // ================================================= 77: la CHR-RAM (0x7C800-0x7DFFF) y las cuatro nametables
        arrancar(8'd77, 8'h08, 8'h03, 4'd0);
        cpu_write(16'h8000, 8'h35);
        expect_chr(14'h0123, 19'h01923, "77: el juego, CHR-ROM");
        expect_chr(14'h0923, 19'h7C923, "77: el juego, CHR-RAM");
        gancho;
        cpu_write(16'h43F5, 8'h00);
        expect_chr(14'h0923, 19'h7C923, "77: modo SS, CHR-RAM $0923");
        expect_chr(14'h1FFF, 19'h7DFFF, "77: modo SS, CHR-RAM $1FFF");
        expect_chr(14'h2123, 19'h7E123, "77: modo SS, nametable 0");
        expect_chr(14'h2FFF, 19'h7EFFF, "77: modo SS, nametable 3");
        ppu_a = 14'h0956; ppu_wr_n = 1'b0; #200;
        check(!chr_ce_n && !chr_we_n && chr_addr_now == 19'h7C956, "77: modo SS, la CHR-RAM se escribe");
        ppu_a = 14'h2956; #200;
        check(!chr_ce_n && !chr_we_n && chr_addr_now == 19'h7E956, "77: modo SS, la nametable 2 se escribe");
        ppu_wr_n = 1'b1; #200;
        cpu_write(16'h43F7, 8'h01);
        expect_chr(14'h0923, 19'h7F923, "77: modo SS, la vista de la fuente");
        expect_chr(14'h2123, 19'h7E123, "77: con la fuente, la nametable 0");
        cpu_write(16'h43F7, 8'h00);
        cpu_write(16'h43F6, 8'h00);
        salida;
        back_to_menu;

        // ================================================= 30: los cuatro bancos de su CHR-RAM ($43F7 bits 2-1)
        for (c73 = 0; c73 < 4; c73 = c73 + 1) begin
            arrancar(8'd30, 8'h09, 8'h83, 4'd0);   // (NES 2.0: 32 KiB)
            cpu_write(16'hC000, 8'h40);                // el juego, en el banco 2
            gancho;
            cpu_write(16'h43F5, 8'h00);
            expect_chr(14'h0123, 19'h00123, "30: al entrar en el modo SS, el banco 0");
            cpu_write(16'h43F7, c73 << 1);
            expect_chr(14'h1123, c73 * 19'h02000 + 19'h01123, "30: modo SS, el banco elegido");
            ppu_a = 14'h0456; ppu_wr_n = 1'b0; #200;
            check(!chr_we_n && chr_addr_now == c73 * 19'h02000 + 19'h00456, "30: modo SS, se escribe");
            ppu_wr_n = 1'b1; #200;
            expect_chr(14'h2923, 19'h7E923, "30: modo SS, nametable 2");
            cpu_write(16'h43F7, 8'h01);
            expect_chr(14'h1123, 19'h7F123, "30: modo SS, la vista de la fuente");
            cpu_write(16'h43F7, c73 << 1);
            cpu_write(16'h43F6, 8'h00);
            expect_chr(14'h0123, 19'h04123, "30: fuera, el banco del juego");
            salida;
            back_to_menu;
        end

        // ================================================= 13, 28 y 96: los bancos de su CHR-RAM, como el 30
        for (c73 = 0; c73 < 10; c73 = c73 + 1) begin       // 0-1: el 13; 2-5: el 28; 6-9: el 96
            m5e = c73 < 2 ? 8'd13 : c73 < 6 ? 8'd28 : 8'd96;
            b5e = c73 < 2 ? c73[1:0] : c73 - 2;
            arrancar(m5e, 8'h01, m5e == 8'd13 ? 8'h81 : 8'h83, 4'd0);   // (NES 2.0: 16 o 32 KiB)
            ppu_leer(14'h0000);
            if (m5e == 8'd28) cpu_write(16'h5000, 8'h00);
            cpu_write(16'h8000, m5e == 8'd96 ? 8'h04 : 8'h02);     // el juego: 13, 4 KiB en 0x2000; 28, 8 KiB en 0x4000; 96, mitad alta
            if (m5e == 8'd96) begin ppu_leer(14'h2200); ppu_leer(14'h0000); end
            g5e = m5e == 8'd13 ? 19'h02123 : m5e == 8'd28 ? 19'h05123 : 19'h07123;
            expect_chr(14'h1123, g5e, "5e: el juego, su banco");
            if (m5e == 8'd96) expect_chr(14'h0123, 19'h06123, "96: el juego, el banco de las nametables");
            gancho;
            cpu_write(16'h43F5, 8'h00);
            expect_chr(14'h1123, 19'h01123, "5e: al entrar en el modo SS, el banco 0");
            cpu_write(16'h43F7, b5e << 1);
            expect_chr(14'h1123, b5e * 19'h02000 + 19'h01123, "5e: modo SS, el banco elegido");
            ppu_a = 14'h0456; ppu_wr_n = 1'b0; #200;
            check(!chr_we_n && chr_addr_now == b5e * 19'h02000 + 19'h00456, "5e: modo SS, se escribe");
            ppu_wr_n = 1'b1; #200;
            cpu_write(16'h43F7, 8'h01);
            expect_chr(14'h1123, 19'h7F123, "5e: modo SS, la vista de la fuente");
            cpu_write(16'h43F7, 8'h00);
            if (m5e == 8'd96) begin                        // las lecturas del modo SS lo mueven; el OS lo repone como en ss_res.s
                leer_esperar(16'h43E9, 8'h02, "96: exporta las A9-A8");
                ppu_leer(14'h2000); ppu_leer(14'h2700); ppu_leer(14'h3F00);
                leer_esperar(16'h43E9, 8'h00, "96: las nametables leídas en el modo SS lo mueven");
                ppu_leer(14'h0000); ppu_leer(14'h22D8); ppu_a = 14'h22D9; cpu_read(16'h0000);
                leer_esperar(16'h43E9, 8'h02, "96: una lectura desde fuera lo repone");
                ppu_a = 14'h2100; cpu_read(16'h0000);     // la salida: $2006 = t, otra vez en las nametables: no lo mueve
                leer_esperar(16'h43E9, 8'h02, "96: $2006 = t no lo mueve");
            end
            cpu_write(16'h43F6, 8'h00);
            expect_chr(14'h1123, g5e, "5e: fuera, el banco del juego");
            if (m5e == 8'd96) expect_chr(14'h0123, 19'h06123, "96: fuera, el banco de las nametables");
            salida;
            ppu_a = 14'h0000;
            back_to_menu;
        end

        // y en los demás mappers del módulo, por donde pase la PPU no se exporta nada
        arrancar(8'd97, 8'h01, 8'h80, 4'd0);
        ppu_leer(14'h0000); ppu_leer(14'h2300);
        gancho;
        leer_esperar(16'h43E9, 8'h00, "97: las A9-A8 del 96 no salen");
        fuera;
        ppu_a = 14'h0000;
        back_to_menu;

        // ================================================= 36 (fase 6a): sus escrituras en $4200 llegan con los save states activos
        arrancar(12'd36, 8'h01, 8'h07, 4'd0);
        cpu_write(16'h4200, 8'h05);
        cpu_write(16'h43F0, 8'h06);                // ($43xx no es su registro: A8 lo lleva al núcleo TXC)
        expect_chr(14'h0123, 19'h0C123, "36: la CHR de $4200, o de $43F0 (A9 = 1)");
        gancho;
        leer_esperar(16'h43EC, 8'h06, "36: el $43F0 del gancho no toca la CHR");
        fuera;
        back_to_menu;
        // ================================================= 173: el bit Y, que mueven las lecturas del juego, quieto en el gancho
        arrancar(12'd173, 8'h01, 8'h00, 4'd0);
        cpu_write(16'h5102, 8'h00); cpu_write(16'h5101, 8'h01);      // invertir = 1: Y = bit 4 de lo escrito (0)
        check(dut.m132.y === 1'b0, "173: Y a 0 antes del gancho");
        gancho;
        leer(16'h43E8); leer(16'h43F8);            // (A8 = 1 y A1-A0 = 0: para el chip sería leer su registro)
        leer_esperar(16'h43ED, 8'h02, "173: las lecturas del gancho no mueven Y");
        cpu_write(16'h43F5, 8'h00);
        cpu_read(16'h4500); cpu_read(16'h45F0);
        check(dut.m132.y === 1'b0, "173: ni las del modo SS");
        cpu_write(16'h43F6, 8'h00);
        salida;
        cpu_read(16'h4100);
        check(dut.m132.y === 1'b1, "173: la del juego, sí");
        back_to_menu;
        // ================================================= 51: solo lleva CHR-RAM, aunque la cabecera diga CHR-ROM (cfg[7] = 0)
        arrancar(12'd51, 8'h01, 8'h00, 4'd0);
        gancho;
        cpu_write(16'h43F5, 8'h00);
        ppu_a = 14'h0456; ppu_wr_n = 1'b0; #200;
        check(!chr_ce_n && !chr_we_n && chr_addr_now == 19'h00456, "51: modo SS, la CHR-RAM se escribe");
        ppu_wr_n = 1'b1; #200;
        cpu_write(16'h43F6, 8'h00);
        salida;
        back_to_menu;
        // ================================================= 234: el modo SS lee la imagen del OS en $FF80-$FFF7 sin mover sus bancos
        arrancar(12'd234, 8'h01, 8'h00, 4'd0);
        cpu_write(16'hFF80, 8'h40); cpu_write(16'hFFE8, 8'h11);
        gancho;
        cpu_write(16'h43F5, 8'h00);
        cpu_read(16'hFF80); cpu_read(16'hFFE8);
        check(dut.m499.outer_bank === 8'h40 && dut.m499.inner_bank === 8'h11, "234: las lecturas del modo SS no cuentan");
        cpu_write(16'h43F6, 8'h00);
        salida;
        back_to_menu;
        // ================================================= motor v7: la CHR prestada (juegos con 512 KiB de CHR-ROM), $43F7 bit 3
        for (c73 = 0; c73 < 5; c73 = c73 + 1) begin
            m5e = c73 == 0 ? 8'd4 : c73 == 1 ? 8'd187 : c73 == 2 ? 8'd23 : c73 == 3 ? 8'd112 : 8'd5;
            arrancar1(m5e);
            gancho;
            cpu_write(16'h43F7, 8'h08);                              // (fuera del modo SS no hace nada)
            check(dut.ss_presta === 1'b0, "prestada: solo en el modo SS");
            cpu_write(16'h43F5, 8'h00);
            ppu_a = 14'h0456; ppu_wr_n = 1'b0; #200;
            check(chr_we_n, "prestada: sin el bit 3, la CHR-ROM no se escribe");
            ppu_wr_n = 1'b1; #200;
            cpu_write(16'h43F7, 8'h08);
            ppu_a = 14'h0456; ppu_wr_n = 1'b0; #200;
            check(!chr_ce_n && !chr_we_n && chr_addr_now == 19'h00456, "prestada: se escribe en $0456");
            ppu_a = 14'h1ABC; #200;
            check(!chr_ce_n && !chr_we_n && chr_addr_now == 19'h01ABC, "prestada: y en $1ABC");
            ppu_a = 14'h2456; #200;
            check(chr_we_n, "prestada: las nametables no van a la SRAM CHR");
            ppu_wr_n = 1'b1; #200;
            expect_chr(14'h0456, 19'h00456, "prestada: la pantalla lee la fuente de ahí");
            cpu_write(16'h43F6, 8'h00);
            check(dut.ss_presta === 1'b0, "prestada: salir la apaga");
            ppu_a = 14'h0456; ppu_wr_n = 1'b0; #200;
            check(chr_we_n, "prestada: el juego no escribe su CHR-ROM");
            ppu_wr_n = 1'b1; #200;
            salida;
            // un RESET corto con el reg 136 a 1: al juego si no está prestada (también en el modo SS), al menú si lo está
            #4000; cpu_read(16'h0000); cpu_read(16'h0000);
            check(!dut.os_mode, "prestada: RESET en el juego, sigue el juego");
            gancho; cpu_write(16'h43F5, 8'h00);
            #4000; cpu_read(16'h0000); cpu_read(16'h0000);
            check(!dut.os_mode && !dut.ss_os, "prestada: RESET en el modo SS sin prestar, sigue el juego");
            gancho; cpu_write(16'h43F5, 8'h00); cpu_write(16'h43F7, 8'h08);
            #4000; cpu_read(16'h0000); cpu_read(16'h0000);
            check(dut.os_mode && !dut.ss_os && !dut.ss_presta && dut.ss_cfg == 8'd0, "prestada: RESET, al menú del OS");
        end

        // ================================================= 60: solo los resets y el programa de la M4K mueven el contador
        // (la última: con el registro 136 a 1, back_to_menu no vuelve al menú)
        arrancar1(12'd60);
        cpu_write(16'h8000, 8'h03); cpu_write(16'hFFFF, 8'h02);
        cpu_read(16'h0000); cpu_read(16'h0000);
        check(dut.m400.cnt60 === 2'd0, "60: las escrituras del juego no cuentan");
        #4000; cpu_read(16'h0000); cpu_read(16'h0000);               // M2 parado más de 2,56 us: un reset
        check(dut.m400.cnt60 === 2'd1, "60: un reset suma 1");
        dut.m400.p60 = 2'd2; dut.m400.t60 = !dut.m400.t60;           // (como lo deja el programa de la salida)
        cpu_read(16'h0000); cpu_read(16'h0000);
        check(dut.m400.cnt60 === 2'd2, "60: repuesto");
        #4000; cpu_read(16'h0000); cpu_read(16'h0000);
        check(dut.m400.cnt60 === 2'd3, "60: repuesto y un reset, el siguiente");

        if (errors == 0) $display("tb_ss_mapas: OK");
        else $display("tb_ss_mapas: %0d FALLARON", errors);
        $finish;
    end

endmodule
