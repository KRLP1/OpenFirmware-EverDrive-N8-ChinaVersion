// tb_cache176.v — Mapper 176 (FK23C) con la caché de bancos (115.RBF: mapper_fk23c_cache.v + n8_os_iface.v).
//   - submapper 3 (Super Mario 160-in-1): $5xx5 = bits altos de la base PRG, modo 0 con máscara de 8 bits
//     (encendido: $C000/$E000 = bancos $FE/$FF), $5xx0 bit 7 y $5xx4/$5xx6 sin efecto en la base;
//   - la tabla (regs 145/146) lleva cada banco de 8 KiB al hueco de su página de 16 KiB;
//   - una ventana con su página fuera para al juego en la siguiente lectura de la ROM (JMP ($6C6C)), página en $5FF9;
//   - lanzador en la RAM: la escritura de $5FF1 (registro del FK23C, fuera de $8000-$FFFF) seguida de un opcode en la
//     RAM apunta la vuelta a la RAM (c_ram5);
//   - submapper 0: la base como en mapper_fk23c.v ($5xx0 bit 3 = bit 7 de la base); RESET vuelve todo al encendido.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_115).
`timescale 1ns/1ps

module tb_cache176;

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
            check(last_cpu_d === 8'h6C, "parada: segundo $6C");
            cpu_read(pc + 2);
            check(last_cpu_d === 8'h6C, "parada: tercer $6C");
            cpu_read(16'h6C6C);
            check(last_cpu_d === 8'h00, "parada: puntero bajo");
            cpu_read(16'h6C6D);
            check(last_cpu_d === 8'h80, "parada: puntero alto");
            check(dut.os_mode == 1, "parada: modo OS tras el JMP ($6C6C)");
        end
    endtask

    reg [3:0] sub;
    integer i;
    task arrancar;
        begin start_game12(12'd176, sub, 5'd31, 8'd0, 8'h80); end
    endtask

    initial begin
        $dumpfile("tb_cache176.vcd");
        $dumpvars(0, tb_cache176);
        repeat (4) cpu_read(16'h0000);
        sub = 4'd3;

        tabla(8'd0, 8'h80);                                 // página 0 (bancos 0-1) -> hueco 0
        tabla(8'd127, 8'h9F);                               // página 127 (bancos $FE-$FF) -> hueco 31

        arrancar;
        check(dut.os_mode == 0, "mapper 176 en el 115: modo juego");
        expect_prg(16'h8010, 19'h00010, "encendido: $8000 = banco 0 -> hueco 0");
        expect_prg(16'hA010, 19'h02010, "encendido: $A000 = banco 1");
        expect_prg(16'hC010, 19'h7C010, "encendido: $C000 = banco $FE -> hueco 31");
        expect_prg(16'hE010, 19'h7E010, "encendido: $E000 = banco $FF");
        check(last_cpu_d === 8'hzz, "encendido: sin parada");

        // $5FF5 = 1: A21. Todas las ventanas pasan a la segunda mitad (bancos $100, $101, $1FE, $1FF): fuera.
        cpu_write(16'h5FF5, 8'h01);
        parada(16'hE61B, "msb: el opcode siguiente es $6C");
        ventana(1, 8'h80, "msb: página $80 (la de $8000) en $5FF9");
        ventana(5, 8'h1B, "msb: vuelta a $E61B (bajo)");
        ventana(6, 8'hE6, "msb: vuelta a $E61B (alto, bit 15 = 1)");
        tabla(8'h80, 8'h82);                                // página $80 -> hueco 2
        tabla(8'hFF, 8'h9E);                                // página $FF -> hueco 30
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h08010, "msb: $8000 = banco $100 -> hueco 2");
        expect_prg(16'hE010, 19'h7A010, "msb: $E000 = banco $1FF -> hueco 30");
        check(dut.os_mode == 0, "msb: sin parada tras cargarlas");

        // Registros que no tocan la base en el submapper 3: $5xx0 bit 7, $5xx4 y $5xx6
        cpu_write(16'h5FF0, 8'h80);                         // modo 0 (bit 7 no es base aquí)
        cpu_write(16'h5FF4, 8'h55);
        cpu_write(16'h5FF6, 8'h0F);
        cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h08010, "sub 3: $5xx0 bit 7, $5xx4 y $5xx6 no cambian la PRG");
        check(dut.os_mode == 0, "sub 3: sin parada");

        // Modo 1 (máscara $1F), base $78, msb 1: banco = (($80 | $78) << 1) & ~$1F | R6 = $1E0 | R6
        cpu_read(16'h0400);
        cpu_write(16'h5FF0, 8'h01);
        cpu_read(16'h0403);                                 // opcode en la RAM: falta apuntada
        check(dut.os.c_rm == 1, "RAM: la escritura de $5FF0 cuenta como de banco (c_ram5)");
        cpu_read(16'h0404); cpu_read(16'h0405);
        cpu_write(16'h5FF1, 8'h78);
        cpu_read(16'h0408);
        cpu_read(16'h8000);                                 // dato de una página que falta: $6C
        cpu_read(16'h0409);                                 // no era un opcode: se anula
        check(dut.os_mode == 0 && dut.os.vs_st == 0, "RAM: la lectura de datos no para");
        cpu_read(16'h0020); cpu_read(16'h0021);
        parada(16'h8000, "RAM: parada en el destino del JMP ($20)");
        ventana(5, 8'h03, "RAM: vuelta a $0403 (bajo)");
        ventana(6, 8'h04, "RAM: vuelta a $0403 (alto, bit 15 = 0)");
        tabla(8'hF0, 8'h83);                                // página $F0 (bancos $1E0-$1E1) -> hueco 3
        tabla(8'hFF, 8'h84);                                // (la $FF -> hueco 4)
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h0403);
        cpu_write(16'h5FF1, 8'h78);
        cpu_read(16'h0408);
        check(dut.os.c_rm == 0, "RAM: con la página cargada no hay falta");
        expect_prg(16'h8010, 19'h0C010, "modo 1: $8000 = banco $1E0 -> hueco 3");
        expect_prg(16'hA010, 19'h0E010, "modo 1: $A000 = banco $1E1");
        expect_prg(16'hE010, 19'h12010, "modo 1: $E000 = banco $1FF -> hueco 4");
        check(dut.os_mode == 0, "modo 1: sin parada");

        // $5xx7 es $5xx3 (modo extendido) en el submapper 3; R8 = $C000 con la base sin máscara: $1F0 | 1
        cpu_write(16'h5FF7, 8'h02);
        cpu_write(16'h8000, 8'h08);
        cpu_write(16'h8001, 8'h01);
        parada(16'hE200, "ext: $C000 = banco $1F1 (página $F8) fuera");
        ventana(1, 8'hF8, "ext: página $F8 en $5FF9");
        tabla(8'hF8, 8'h87);
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h0000);
        expect_prg(16'hC010, 19'h1E010, "ext: $C000 = banco $1F1 -> hueco 7");
        check(dut.os_mode == 0, "ext: sin parada");

        back_to_menu;
        ventana(0, 8'h00, "RESET: nada pendiente");
        arrancar;
        expect_prg(16'h8010, 19'h00010, "RESET: $8000 = banco 0");
        expect_prg(16'hE010, 19'h7E010, "RESET: $E000 = banco $FF (msb a cero)");
        check(dut.os_mode == 0, "RESET: sin parada");

        // Submapper 0: $5xx0 bit 3 = bit 7 de la base (banco << 1 = $100), máscara de 6 bits
        back_to_menu;
        sub = 4'd0;
        arrancar;
        cpu_write(16'h5010, 8'h08);
        parada(16'hE100, "sub 0: base $80: fuera");
        ventana(1, 8'h9F, "sub 0: página $9F (bancos $13E-$13F); la $80 ya estaba");
        tabla(8'h9F, 8'h86);                                // bancos $13E-$13F -> hueco 6
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h08010, "sub 0: $8000 = banco $100 -> hueco 2");
        expect_prg(16'hE010, 19'h1A010, "sub 0: $E000 = banco $13F -> hueco 6");
        check(dut.os_mode == 0, "sub 0: sin parada");

        // ---- más de 4 MiB (1.3.0.66, FK23CA): el bloque de 4 MiB en los bits 6-5 de la tabla y en $5FFC, y el gancho $5FF4
        back_to_menu;
        for (i = 0; i < 256; i = i + 1) tabla(i, 8'h00);
        tabla(8'h1F, 8'h9F); tabla(8'h00, 8'h80);
        sub = 4'd0;
        arrancar;
        cpu_write(16'h5012, 8'h40);                         // A23: base $200 (bloque 2)
        parada(16'hE100, "16M: con A23 la página 0 cargada no vale");
        ventana(1, 8'h00, "16M: página $00");
        ventana(4, 8'hC0, "16M: $5FFC = 1, bloque 2, modo 0");
        tabla(8'h00, 8'hC3);                                // página $200 -> hueco 3, bloque 2
        tabla(8'h1F, 8'hC4);
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h0C010, "16M: $8000 = página $200 -> hueco 3");
        expect_prg(16'hE010, 19'h12010, "16M: $E000 -> hueco 4");
        check(dut.os_mode == 0, "16M: sin parada");
        // el gancho sin faltas: LDA $2002 / RTS
        expect_read(16'h5FF4, 8'hzz, 8'hAD, "gancho: LDA");
        expect_read(16'h5FF5, 8'hzz, 8'h02, "gancho: $02");
        expect_read(16'h5FF6, 8'hzz, 8'h20, "gancho: $20");
        expect_read(16'h5FF7, 8'hzz, 8'h60, "gancho: RTS");
        check(dut.os_mode == 0, "gancho: sin faltas no para");
        // un lanzador en la RAM: varios registros; la parada, en el gancho, pide lo que falta al final
        cpu_read(16'h0602);
        cpu_write(16'h5010, 8'h1A);                         // modo 2, base $80 y A23: página $280
        cpu_read(16'h0605);
        check(dut.os.c_rm == 1, "gancho: falta apuntada");
        cpu_write(16'h5011, 8'h38);                         // página $2B8 & ~7
        cpu_read(16'h0608);
        cpu_write(16'h01F0, 8'h06); cpu_write(16'h01EF, 8'h82);   // la pila del JSR
        expect_read(16'h5FF4, 8'hzz, 8'h6C, "gancho: con falta, $6C");
        expect_read(16'h5FF5, 8'hzz, 8'hFC, "gancho: $FC");
        expect_read(16'h5FF6, 8'hzz, 8'hFF, "gancho: $FF");
        check(dut.os_mode == 1, "gancho: modo OS");
        ventana(0, 8'h4D, "gancho: pendiente");
        ventana(1, 8'hB8, "gancho: la página de ahora ($2B8)");
        ventana(4, 8'hC2, "gancho: bloque 2, modo 2");
        ventana(5, 8'hF4, "gancho: vuelta a $5FF4 (bajo)");
        ventana(6, 8'h5F, "gancho: vuelta a $5FF4 (alto, bit 15 = 0)");
        tabla(8'hB8, 8'hC5); tabla(8'hBF, 8'hC6);
        os_reg(8'd144, 8'd0);
        arrancar;
        expect_read(16'h5FF4, 8'hzz, 8'hAD, "gancho: tras la carga, LDA");
        expect_prg(16'h8010, 19'h14010, "gancho: página $2B8 -> hueco 5");
        // una falta que se va sola (un registro de en medio): se olvida
        cpu_read(16'h0610);
        cpu_write(16'h5011, 8'h00);
        cpu_read(16'h0613);
        check(dut.os.c_rm == 1, "olvido: falta de en medio");
        cpu_write(16'h5011, 8'h38);
        cpu_read(16'h0616); cpu_read(16'h0617);
        check(dut.os.c_rm == 0, "olvido: ya no falta nada");
        expect_prg(16'h8010, 19'h14010, "olvido: sin parada");
        check(dut.os_mode == 0, "olvido: sigue en el juego");

        // ---- vuelta de la RAM a la ROM con RTS (la lectura de relleno) con la página de destino fuera
        cpu_read(16'h0650);
        cpu_write(16'h5010, 8'h00);                         // modo 0, bloque 2
        cpu_read(16'h0653);                                 // RTS
        check(dut.os.c_rm == 1, "RTS: falta apuntada");
        cpu_write(16'h5011, 8'h40); cpu_read(16'h0656); cpu_read(16'h0657);
        cpu_read(16'h01EE); cpu_read(16'h01EF); cpu_read(16'h01F0);
        cpu_read(16'hE152);                                 // el relleno
        check(last_cpu_d === 8'h6C, "RTS: $6C en el relleno");
        cpu_read(16'hE153); check(last_cpu_d === 8'h6C, "RTS: el opcode");
        cpu_read(16'hE154); cpu_read(16'hE155); check(last_cpu_d === 8'h6C, "RTS: los operandos");
        cpu_read(16'h6C6C); cpu_read(16'h6C6D);
        check(dut.os_mode == 1, "RTS: modo OS");
        ventana(5, 8'h53, "RTS: vuelta a $E153 (bajo)");
        ventana(6, 8'hE1, "RTS: vuelta a $E153 (alto, bit 15 = 1)");
        ventana(1, 8'h40, "RTS: la página de ahora");
        tabla(8'h40, 8'hC7); tabla(8'h5F, 8'hC8);
        os_reg(8'd144, 8'd0);
        arrancar;

        // ---- JMP ($FFFC) desde la RAM con la página del vector fuera: $8000, parada y vuelta a $5FF8 (JMP al vector)
        cpu_read(16'h0700);
        cpu_write(16'h5011, 8'h60);
        cpu_read(16'h0703); cpu_read(16'h0704); cpu_read(16'h0705);
        cpu_read(16'hFFFC); check(last_cpu_d === 8'h00, "vector: $00");
        cpu_read(16'hFFFD); check(last_cpu_d === 8'h80, "vector: $80");
        parada(16'h8000, "vector: parada en $8000");
        ventana(5, 8'hF8, "vector: vuelta a $5FF8 (bajo)");
        ventana(6, 8'h5F, "vector: vuelta a $5FF8 (alto, bit 15 = 0)");
        ventana(1, 8'h60, "vector: la página de ahora");

        tabla(8'h60, 8'hC9); tabla(8'h7F, 8'hCA);
        os_reg(8'd144, 8'd0);
        arrancar;
        expect_read(16'h5FF8, 8'hzz, 8'h6C, "vector: JMP");
        expect_read(16'h5FF9, 8'hzz, 8'hFC, "vector: $FC");
        expect_read(16'h5FFA, 8'hzz, 8'hFF, "vector: $FF");
        expect_prg(16'hFFFC, 19'h2BFFC, "vector: ya de su página (hueco 10)");

        // ---- CHR-ROM de 512 KiB y 8 KiB de CHR-RAM (1.3.0.69, el 6-in-1 Rockman)
        back_to_menu;
        for (i = 0; i < 32; i = i + 1) tabla(i, 8'h80 | i);
        start_game12(12'd176, sub, 5'd31, 8'd63, 8'h00);
        cpu_write(16'h5010, 8'h11); cpu_write(16'h5011, 8'h00); cpu_write(16'h5012, 8'h20);   // como el III
        cpu_write(16'h8000, 8'h02); cpu_write(16'h8001, 8'h05); cpu_read(16'h0000);
        expect_chr(14'h1010, 19'h41410, "CHR-ROM: base $20, banco 5 de 1 KiB");
        ppu_access(14'h1010, 1); check(chr_we_n === 1'b1, "CHR-ROM: no se escribe");
        cpu_write(16'h5010, 8'h21); cpu_write(16'h5012, 8'hAA); cpu_read(16'h0000);           // como el II
        expect_chr(14'h1010, 19'h19410, "CHR-RAM: 8 KiB en la página 12");
        ppu_access(14'h1010, 1); check(chr_we_n === 1'b0, "CHR-RAM: se escribe");
        if (errors == 0) $display("tb_cache176: TODO BIEN");
        else             $display("tb_cache176: %0d FALLOS", errors);
        $finish;
    end
endmodule
