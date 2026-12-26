// tb_ss_motor.v — Motor de los save states (ss_motor.v) dentro de n8_top. Versión 5: el motor arma el byte con las
// lecturas del mando del propio juego (el CPLD en el modo 00 solo en esas lecturas) y engancha el NMI solo con una
// acción; aplazamiento si el juego está leyendo el mando, combinaciones (segunda lectura, sin repetir), modo SS (mapa del OS,
// CPLD en 11, regs 128-130, nametables lineales), espías de la PPU y de la APU y exportación de los mappers 2, 3 y 7.
// Fase 2: versión 2, exportación del MMC1 y del MMC3 (16 bytes), el mapper no ve las escrituras del modo SS, la CHR lineal
// y la vista de la fuente ($43F7 bit 0), volver al menú del OS ($43F7 bit 7) y las combinaciones elegibles ($43F9-$43FB).
// Ejecutar: make -C hdl sim
`timescale 1ns/1ps

module tb_ss_motor;

`include "tb_bus.vh"

    // Lee un byte que conduce la FPGA (los 8 bits) y lo devuelve.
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

    // Entrada del NMI: tres escrituras en la pila y el vector. Devuelve en `v` el byte alto del vector visto.
    reg [7:0] vec_lo;
    task nmi_vector;
        begin
            cpu_write(16'h01FD, 8'h80); cpu_write(16'h01FC, 8'h12); cpu_write(16'h01FB, 8'h24);
            cpu_read(16'hFFFA); vec_lo = last_cpu_d;
            cpu_read(16'hFFFB); v = last_cpu_d;
        end
    endtask

    // El final sin acción: jmp ($FFFA) sin gancho.
    task salida;
        begin
            cpu_read(16'hFFFA);
            check(last_cpu_d === 8'hzz, "salida: $FFFA sin gancho");
            cpu_read(16'hFFFB);
            check(last_cpu_d === 8'hzz, "salida: $FFFB sin gancho");
        end
    endtask

    // Un fotograma: el juego lee el mando `pad` (el motor arma el byte) y llega el NMI. Con una acción, gancho: el
    // programa guarda A y lee la acción (queda en `accion`, dentro del gancho); sin acción, el NMI del juego sin tocar.
    reg [7:0] accion;
    task fotograma(input [7:0] pad);
        begin
            juego_lee(pad);
            nmi_vector;
            if (vec_lo === 8'h00) begin
                check(v === 8'h42, "gancho: vector $4200");
                leer_esperar(16'h4200, 8'h8D, "gancho: primer byte de la M4K");
                cpu_write(16'h43F0, 8'h77);
                leer(16'h43F8);
                accion = v;
                check(accion != 8'd0, "v5: gancho solo con acción");
            end else begin
                check(vec_lo === 8'hzz && v === 8'hzz, "sin acción: el NMI sin gancho");
                accion = 8'd0;
            end
        end
    endtask
    // Fuera del gancho sin el modo SS ($43F6 borra la acción) y el jmp ($FFFA) sin gancho.
    task fuera;
        begin
            cpu_write(16'h43F6, 8'h00);
            salida;
        end
    endtask
    // Dentro del gancho con la combinación del menú (para mirar la M4K: espías, exportación del mapper).
    task gancho;
        begin
            fotograma(8'h00);
            fotograma(dut.ss.c_menu);
            if (accion == 8'd0) fotograma(dut.ss.c_menu);
            check(accion == 8'd3, "gancho con la combinación del menú");
        end
    endtask
    // Una acción pendiente (guardar) sin el NMI: el juego lee la combinación dos veces.
    task armar;
        begin
            juego_lee(8'h00); juego_lee(dut.ss.c_guardar); juego_lee(dut.ss.c_guardar);
            check(dut.ss.accion == 8'd1, "acción pendiente");
        end
    endtask

    reg [7:0] mando_d = 8'h40;                   // el dato del mando en una lectura de $4016 (ext_on)
    // El juego lee el mando (strobe y n lecturas de $4016, sin botones: el bus a $40).
    task juego_mando(input integer n);
        begin
            cpu_write(16'h4016, 8'h01);
            cpu_write(16'h4016, 8'h00);
            lee4016(n);
        end
    endtask
    task lee4016(input integer n);
        integer k;
        begin
            ext_on = 1'b1; mando_d = 8'h40;
            for (k = 0; k < n; k = k + 1) cpu_read(16'h4016);
            ext_on = 1'b0;
        end
    endtask

    // n ciclos sin tocar el mando (lecturas de la RAM).
    task calma(input integer n);
        integer k;
        begin for (k = 0; k < n; k = k + 1) cpu_read(16'h0010); end
    endtask

    // Motor v5: el modo 00 del CPLD solo en la fase alta de M2 de una lectura de $4016; modo_4016 = el de la última
    // lectura de $4016 (a mitad de la fase alta).
    reg [1:0] modo_4016 = 2'b11;
    // (se mira entre flancos del banco, que cambian en múltiplos de 5 ns: sin carreras con la bajada de M2)
    initial begin
        #2.5;
        forever begin
            if ({mode1, mode0} == 2'b00 && !(m2 && cpu_rw && romsel_n && cpu_a == 15'h4016 && !cur_a15))
                check(1'b0, "v5: modo 00 fuera de una lectura de $4016 con M2 alto");
            #5;
        end
    end
    always @(posedge m2) begin
        #150;
        if (cpu_rw && cpu_a == 15'h4016 && !cur_a15) modo_4016 = {mode1, mode0};
    end
    // El mando: el dato de una lectura de $4016 (en la NES llega a la FPGA con el modo 00 y el bit 3 del reg 9; aquí no
    // se modela el CPLD). (tb_bus.vh: ext_on = un dispositivo de la consola conduce el bus, no la FPGA)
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
    reg con_mando2 = 1'b1;
    task juego_n(input [7:0] pad, input integer n);    // strobe y n lecturas
        integer k;
        begin
            cpu_write(16'h4016, 8'h01); cpu_write(16'h4016, 8'h00);
            ext_on = 1'b1;
            for (k = 7; k > 7 - n; k = k - 1) begin mando_d = 8'h40 | pad[k]; cpu_read(16'h4016); end
            ext_on = 1'b0;
        end
    endtask
    task juego_corta(input [7:0] pad);                 // como Egger Land: 4 y las direcciones hasta la primera pulsada
        integer k;
        begin
            juego_n(pad, pad[3] ? 5 : pad[2] ? 6 : pad[1] ? 7 : 8);
            if (con_mando2) for (k = 0; k < 8; k = k + 1) cpu_read(16'h4017);   // y las 8 del mando 2, con el mismo strobe
        end
    endtask
    // Fotogramas de Egger Land con la combinación: dispara una vez, con su acción, y mantenerla no repite.
    task corta_accion(input [7:0] pad, input [7:0] esperada);
        integer f, n;
        begin
            n = 0;
            for (f = 0; f < 8; f = f + 1) begin
                juego_corta(pad); calma(256); nmi_vector;
                if (vec_lo === 8'h00) begin
                    n = n + 1;
                    check(f == 1 || f == 2, "lectura cortada: dispara con la segunda o al strobe siguiente");
                    leer_esperar(16'h4200, 8'h8D, "lectura cortada: el programa del gancho");
                    leer(16'h43F8);
                    check(v == esperada, "lectura cortada: la acción");
                    fuera;
                end
            end
            check(n == 1, "lectura cortada: un solo disparo");
        end
    endtask
    reg [7:0] r133 = 8'd0;                     // reg 133 al arrancar ($80 = CHR-RAM)
    task arrancar(input [7:0] mapper, input [7:0] cfg_v, input [7:0] ss);
        begin
            os_reg(8'd132, 8'd1);
            os_reg(8'd133, r133);
            os_reg(8'd134, cfg_v);
            os_reg(8'd136, 8'd0);
            os_reg(8'd144, ss);
            os_reg(8'd131, mapper);
            cpu_read(16'h0000);
        end
    endtask

    integer i;
    integer cambios;
    reg [15:0] n_ant;
    reg [31:0] n_onda;
    // una escritura de la PPU (con M2 en marcha), con su dato en el bus
    reg [7:0] ppu_dd; reg ppu_dw = 1'b0;
    assign ppu_d = ppu_dw ? ppu_dd : 8'hzz;
    task ppu_write(input [13:0] a, input [7:0] d);
        begin
            ppu_a = a; ppu_dd = d; ppu_dw = 1'b1; ppu_wr_n = 1'b0;
            cpu_read(16'h0000);
            ppu_wr_n = 1'b1;
            cpu_read(16'h0000);
            ppu_dw = 1'b0;
        end
    endtask
    reg [9:0] prev_lv;
    initial begin
        $dumpfile("tb_ss_motor.vcd");
        $dumpvars(0, tb_ss_motor);
        repeat (4) cpu_read(16'h0000);

        // ================================================= modo OS: el OS escribe el programa del gancho en la M4K y la lee
        check(dut.os_mode == 1, "arranca en modo OS");
        cpu_write(16'h4200, 8'h8D); cpu_write(16'h4201, 8'hF0); cpu_write(16'h4202, 8'h43);
        cpu_write(16'h43BF, 8'h5C);
        leer_esperar(16'h4200, 8'h8D, "OS: M4K $4200");
        leer_esperar(16'h4202, 8'h43, "OS: M4K $4202");
        leer_esperar(16'h43BF, 8'h5C, "OS: M4K $43BF");
        leer_esperar(16'h43E7, 8'hA5, "OS: firma del motor $43E7");
        leer_esperar(16'h43E6, 8'h07, "OS: versión del motor (7)");
        // en el modo OS no hay gancho
        cpu_read(16'hFFFA);
        check(last_cpu_d === 8'hzz, "OS: $FFFA sin gancho");

        // el espía de la APU también en el modo OS (el OS comprueba así si llega el dato: en la NES no)
        cpu_write(16'h4009, 8'hA5);
        leer_esperar(16'h43C9, 8'hA5, "OS: el espía de la APU ve $4009");
        // ================================================= NROM sin la opción: ningún gancho, la M4K no se ve
        arrancar(8'd0, 8'h01, 8'h00);
        check(dut.os_mode == 0 && {mode1, mode0} == 2'b01, "juego: modo 01");
        nmi_vector;
        check(vec_lo === 8'hzz && v === 8'hzz, "sin la opción no hay gancho");
        modo_4016 = 2'b11; juego_mando(8);
        check(modo_4016 == 2'b01, "v5: sin la opción, $4016 en 01");
        cpu_read(16'h4200);
        check(last_cpu_d === 8'hzz, "sin gancho la M4K no se ve");
        cpu_write(16'h4200, 8'h00);          // el juego no puede escribir la M4K
        back_to_menu;
        leer_esperar(16'h4200, 8'h8D, "la M4K sigue igual tras el juego");

        // ================================================= NROM con la opción
        arrancar(8'd0, 8'h01, 8'h01);
        modo_4016 = 2'b11; juego_mando(8);
        check(modo_4016 == 2'b00, "v5: con la opción, $4016 del juego en modo 00");
        fotograma(8'h00);
        check(accion == 0, "sin pulsar: sin acción");
        check(dut.ss.est == 0, "sin acción, reposo");
        // la M4K no se ve fuera del gancho
        cpu_read(16'h4200);
        check(last_cpu_d === 8'hzz, "fuera del gancho la M4K no se ve");

        // combinación: el primer fotograma no dispara, el segundo sí, el tercero (mantenida) no
        fotograma(8'h14); check(accion == 0, "Abajo+Start: primer fotograma, nada");
        fotograma(8'h14); check(accion == 1, "Abajo+Start: segundo fotograma, guardar");
        // (con acción el programa del gancho entra en el modo SS; aquí se sale enseguida)
        cpu_write(16'h43F1, 8'h11); cpu_write(16'h43F2, 8'h22);
        cpu_write(16'h43F5, 8'h01);
        check(dut.ss_os == 1 && {mode1, mode0} == 2'b11, "modo SS: CPLD en 11");
        cpu_write(16'h43F6, 8'h00);
        check(dut.ss_os == 0 && {mode1, mode0} == 2'b01, "salir del modo SS: 01");
        salida;
        fotograma(8'h14); check(accion == 0, "mantenida: no repite");
        fotograma(8'h00); check(accion == 0, "suelta");
        fotograma(8'h18); check(accion == 0, "Arriba+Start: primero");
        fotograma(8'h18); check(accion == 2, "Arriba+Start: cargar");
        fuera;
        fotograma(8'h1C); fotograma(8'h1C); check(accion == 0, "otra combinación: nada");
        // un fallo de lectura de un fotograma no dispara
        fotograma(8'h00); fotograma(8'h14); fotograma(8'h00); fotograma(8'h14);
        check(accion == 0, "fotogramas sueltos: nada");

        // ================================================= aplazamiento: con una acción pendiente, el juego a mitad de leer
        armar;
        juego_mando(3);
        nmi_vector;
        check(vec_lo === 8'hzz, "a mitad de leer el mando: sin gancho");
        lee4016(5);
        nmi_vector;
        check(vec_lo === 8'h00, "tras las 8 lecturas: gancho");
        fuera;
        armar;
        juego_mando(0);
        nmi_vector;
        check(vec_lo === 8'hzz, "strobe hecho y sin leer: sin gancho");
        calma(256);
        nmi_vector;
        check(vec_lo === 8'h00, "un strobe sin lecturas: el NMI siguiente, gancho");
        fuera;
        armar;
        cpu_write(16'h4016, 8'h01);
        nmi_vector;
        check(vec_lo === 8'hzz, "strobe a 1: sin gancho");
        cpu_write(16'h4016, 8'h00);
        lee4016(8);
        nmi_vector;
        check(vec_lo === 8'h00, "tras el strobe y las 8 lecturas: gancho");
        fuera;
        // el dato del strobe no cuenta: un strobe con el bus a $FF y sus 8 lecturas
        armar;
        cpu_write(16'h4016, 8'hFF);
        cpu_write(16'h4016, 8'hFF);
        lee4016(8);
        nmi_vector;
        check(vec_lo === 8'h00, "strobe con el dato a $FF y 8 lecturas: gancho");
        fuera;
        armar;
        juego_mando(8);
        for (i = 0; i < 3; i = i + 1) cpu_read(16'h4017);
        nmi_vector;
        check(vec_lo === 8'hzz, "a mitad de $4017: sin gancho");
        for (i = 0; i < 5; i = i + 1) cpu_read(16'h4017);
        nmi_vector;
        check(vec_lo === 8'h00, "tras las 8 de $4017: gancho");
        fuera;
        armar;
        juego_mando(12);                       // más de 8 lecturas: terminado
        nmi_vector;
        check(vec_lo === 8'h00, "12 lecturas: gancho");
        fuera;
        // un dato leído de $FFFA que no sigue con $FFFB no deja el gancho a medias
        cpu_read(16'hFFFA);
        for (i = 0; i < 8; i = i + 1) cpu_read(16'h8000);
        check(dut.ss.est == 0, "$FFFA suelto: reposo tras 8 lecturas");
        cpu_read(16'hFFFA); cpu_write(16'h0100, 8'h00);
        check(dut.ss.est == 0, "$FFFA y una escritura: reposo");
        // la DMA del DMC en medio del vector: $FFFA repetido, la muestra ($C123), $FFFA otra vez, $FFFB repetido
        armar;
        cpu_write(16'h01FD, 8'h80); cpu_write(16'h01FC, 8'h12); cpu_write(16'h01FB, 8'h24);
        cpu_read(16'hFFFA); check(last_cpu_d === 8'h00, "DMA: $FFFA");
        cpu_read(16'hFFFA); check(last_cpu_d === 8'h00, "DMA: $FFFA repetido, otra vez el gancho");
        cpu_read(16'hC123); check(last_cpu_d === 8'hzz, "DMA: la lectura de la muestra no es del motor");
        cpu_read(16'hFFFA); check(last_cpu_d === 8'h00, "DMA: $FFFA tras la DMA");
        cpu_read(16'hFFFB); check(last_cpu_d === 8'h42, "DMA: $FFFB");
        cpu_read(16'hFFFB); check(last_cpu_d === 8'h42, "DMA: $FFFB repetido");
        leer_esperar(16'h4200, 8'h8D, "DMA: el programa del gancho se sirve");
        check(dut.ss.est == 2, "DMA: en el gancho");
        leer(16'h43F8);
        check(v == 8'h01, "DMA: la acción");
        fuera;

        // ================================================= espías de la PPU y de la APU
        cpu_write(16'h2000, 8'h91);
        cpu_write(16'h2001, 8'h1E);
        cpu_read(16'h2002);                    // w = 0
        cpu_write(16'h2005, 8'h7D);            // t[4:0] = 01111, x = 101
        cpu_write(16'h2005, 8'h5E);            // t[9:5] = 01011, t[14:12] = 110
        cpu_write(16'h4003, 8'h5A);
        cpu_write(16'h4015, 8'h0F);
        cpu_write(16'h4017, 8'h40);
        cpu_write(16'h4018, 8'hEE);            // fuera de la APU
        gancho;                                // dentro del gancho: leer los espías
        // t = 110 01 01011 01111 = 110_0101_0110_1111 -> $656F con t[11:10] = 01 de $2000
        leer_esperar(16'h43E0, 8'h6F, "espía: t bajo");
        leer_esperar(16'h43E1, 8'h65, "espía: t alto");
        leer_esperar(16'h43E2, 8'h05, "espía: w = 0, x = 5");
        leer_esperar(16'h43E3, 8'h91, "espía: $2000");
        leer_esperar(16'h43E4, 8'h1E, "espía: $2001");
        leer_esperar(16'h43C3, 8'h5A, "espía: $4003");
        leer_esperar(16'h43D5, 8'h0F, "espía: $4015");
        leer_esperar(16'h43D7, 8'h40, "espía: $4017");
        leer_esperar(16'h43D6, 8'h00, "espía: $4016 (el último strobe del juego, a 0)");
        fuera;
        cpu_write(16'h2006, 8'h3F);            // t[13:8] = 111111, t14 = 0, w = 1
        gancho;
        leer_esperar(16'h43E1, 8'h3F, "espía: $2006 alto");
        leer_esperar(16'h43E2, 8'h85, "espía: w = 1");
        fuera;
        cpu_write(16'h2006, 8'h10);            // t[7:0] = $10, w = 0
        gancho;
        leer_esperar(16'h43E0, 8'h10, "espía: $2006 bajo");
        leer_esperar(16'h43E2, 8'h05, "espía: w = 0 tras el segundo");
        fuera;

        // ================================================= modo SS: mapa del OS, regs 128-130, nametables lineales
        fotograma(8'h14); fotograma(8'h14);
        check(accion == 1, "guardar");
        cpu_write(16'h43F5, 8'h01);
        check(dut.ss_os == 1, "modo SS");
        os_reg(8'd129, 8'd8);                  // ventana $6000 = banco 8
        cpu_read(16'h7013);
        check(last_ram_ce && !last_prg_ce && last_prg_addr == 19'h11013, "modo SS: $7013 = PRG-RAM banco 8");
        cpu_read(16'h8123);
        check(last_ram_ce && last_prg_addr == 19'h18123, "modo SS: $8000 = imagen del OS");
        cpu_write(16'h8123, 8'h00);
        check(last_ram_ce && last_ram_we && !last_prg_ce, "modo SS: escribir en $8000 = RAM del OS, no la ROM");
        os_reg(8'd128, 8'h05);
        cpu_read(16'h4C34);
        check(last_prg_ce && last_prg_addr == {8'h05, 1'b1, 10'h034}, "modo SS: ventana $4800");
        os_reg(8'd131, 8'd7);
        check(dut.mapper_id == 0, "modo SS: el reg 131 no se acepta");
        os_reg(8'd144, 8'd0);
        check(dut.ss_cfg == 1, "modo SS: el reg 144 no se acepta");
        leer_esperar(16'h43E5, 8'h75, "modo SS: estado (espía, cfg, gancho, ss_os)");
        // mirroring vertical en la cabecera; en el modo SS, lineal
        expect_a10(14'h2400, 1'b1, "modo SS: $2400 = página 1");
        expect_a10(14'h2800, 1'b0, "modo SS: $2800 = página 0");
        expect_a10(14'h2C00, 1'b1, "modo SS: $2C00 = página 1");
        expect_chr(14'h0400, 19'h00400, "modo SS: CHR del juego");
        // el NMI en el modo SS no tiene gancho: el residente pone su vector en la imagen del OS y acaba esperándolo (issue #44)
        cpu_write(16'hFFFA, 8'h34);
        check(last_ram_ce && last_ram_we && !last_prg_ce && last_prg_addr == 19'h1FFFA, "modo SS: escribir $FFFA = RAM del OS");
        cpu_write(16'hFFFB, 8'hD9);
        check(last_ram_ce && last_ram_we && last_prg_addr == 19'h1FFFB, "modo SS: escribir $FFFB = RAM del OS");
        cpu_write(16'h01F0, 8'h00); cpu_write(16'h01EF, 8'h00); cpu_write(16'h01EE, 8'h00);     // el NMI: apila y lee el vector
        cpu_read(16'hFFFA);
        check(last_ram_ce && last_prg_addr == 19'h1FFFA && last_cpu_d === 8'hzz, "modo SS: $FFFA = imagen del OS, sin gancho");
        cpu_read(16'hFFFB);
        check(last_ram_ce && last_prg_addr == 19'h1FFFB && last_cpu_d === 8'hzz, "modo SS: $FFFB = imagen del OS, sin gancho");
        cpu_read(16'hD934);
        check(dut.ss_os == 1 && dut.ss.est == 2 && last_ram_ce, "modo SS: tras ese NMI sigue el modo SS y el gancho");
        cpu_write(16'h43F6, 8'h00);
        check(dut.ss_os == 0, "fuera del modo SS");
        cpu_read(16'h8123);
        check(last_prg_ce && !last_ram_ce, "otra vez la PRG del juego");
        leer_esperar(16'h43F1, 8'h11, "la M4K sigue visible hasta el jmp ($FFFA)");
        salida;
        check(dut.ss.est == 0, "reposo");

        // ================================================= reset en el modo SS: todo a reposo
        fotograma(8'h18); fotograma(8'h18);
        check(accion == 2, "cargar");
        cpu_write(16'h43F5, 8'h01);
        check(dut.ss_os == 1, "modo SS antes del reset");
        m2 = 0; #(20 * 200);                   // M2 parado (reset corto: con el reg 136 = 0 vuelve al menú)
        cpu_read(16'h0000);
        check(dut.ss_os == 0 && dut.ss.est == 0, "reset: fuera del modo SS");
        repeat (2) cpu_read(16'h0000);
        check(dut.os_mode == 1 && dut.ss_cfg == 0, "reset: menú y reg 144 a 0");

        // ================================================= exportación de los mappers 2, 3 y 7
        arrancar(8'd2, 8'h01, 8'h01);
        cpu_write(16'h8000, 8'h05);
        gancho;
        leer_esperar(16'h43E8, 8'h05, "UxROM: banco 5");
        leer_esperar(16'h43E9, 8'h00, "UxROM: byte 1");
        fuera;
        back_to_menu;
        arrancar(8'd7, 8'h00, 8'h01);
        cpu_write(16'hC000, 8'h13);
        gancho;
        leer_esperar(16'h43E8, 8'h13, "AxROM: banco 3, página 1");
        fuera;
        back_to_menu;
        arrancar(8'd3, 8'h01, 8'h01);
        cpu_write(16'h8000, 8'h33);
        gancho;
        leer_esperar(16'h43E8, 8'h33, "CNROM: el byte escrito");
        fuera;
        back_to_menu;
        // ================================================= fase 2: MMC1 (CHR-RAM), exportación, modo SS sin escrituras
        r133 = 8'h80;
        arrancar(8'd1, 8'h01, 8'h01);
        // control = $12 (CHR de 4 KiB, PRG modo 0, vertical), CHR 0 = 3, CHR 1 = 5, PRG = 7; luego dos bits a medias (1, 1)
        cpu_write(16'h8000, 8'h80); cpu_read(16'h0000);
        for (i = 0; i < 5; i = i + 1) begin cpu_write(16'h8000, (8'h12 >> i) & 1); cpu_read(16'h0000); end
        for (i = 0; i < 5; i = i + 1) begin cpu_write(16'hA000, (8'h03 >> i) & 1); cpu_read(16'h0000); end
        for (i = 0; i < 5; i = i + 1) begin cpu_write(16'hC000, (8'h05 >> i) & 1); cpu_read(16'h0000); end
        for (i = 0; i < 5; i = i + 1) begin cpu_write(16'hE000, (8'h07 >> i) & 1); cpu_read(16'h0000); end
        cpu_write(16'h8000, 8'h01); cpu_read(16'h0000);
        cpu_write(16'h8000, 8'h01); cpu_read(16'h0000);
        expect_chr(14'h0400, 19'h01400, "MMC1: CHR-RAM $0000 = página 1 (CHR 0 = 3)");
        fotograma(8'h14); fotograma(8'h14);
        check(accion == 1, "MMC1: guardar");
        leer_esperar(16'h43E8, 8'h12, "MMC1: control");
        leer_esperar(16'h43E9, 8'h03, "MMC1: CHR 0");
        leer_esperar(16'h43EA, 8'h05, "MMC1: CHR 1");
        leer_esperar(16'h43EB, 8'h07, "MMC1: PRG");
        leer_esperar(16'h43EC, 8'h18, "MMC1: serie a medias");
        leer_esperar(16'h43ED, 8'h02, "MMC1: dos bits en el serie");
        cpu_write(16'h43F5, 8'h01);
        check(dut.ss_os == 1, "MMC1: modo SS");
        cpu_write(16'hD580, 8'h80); cpu_read(16'h0000);
        cpu_write(16'hE000, 8'h01); cpu_read(16'h0000);
        leer_esperar(16'h43EC, 8'h18, "MMC1: el modo SS no toca el serie");
        leer_esperar(16'h43EB, 8'h07, "MMC1: ni los registros");
        expect_chr(14'h0400, 19'h00400, "modo SS: CHR lineal $0400");
        expect_chr(14'h1C00, 19'h01C00, "modo SS: CHR lineal $1C00");
        check(dut.s_chr_wr == 1'b0, "modo SS: sin escribir la CHR al leer");
        cpu_write(16'h43F7, 8'h01);
        check(dut.ss_vista == 1, "vista de la fuente");
        expect_chr(14'h0400, 19'h7F400, "vista: $0400 = banco 127");
        expect_chr(14'h1400, 19'h7F400, "vista: $1400 = banco 127");
        expect_a10(14'h2400, 1'b1, "vista: nametables lineales");
        cpu_write(16'h43F7, 8'h00);
        expect_chr(14'h0400, 19'h00400, "sin la vista: CHR lineal");
        cpu_write(16'h43F7, 8'h01);
        cpu_write(16'h43F6, 8'h00);
        check(dut.ss_os == 0 && dut.ss_vista == 0, "salir del modo SS apaga la vista");
        expect_chr(14'h0400, 19'h01400, "fuera del modo SS: la CHR del mapper");
        salida;
        gancho;
        leer_esperar(16'h43EC, 8'h18, "MMC1: el serie sigue igual tras salir");
        fuera;
        back_to_menu;
        r133 = 8'h00;

        // ================================================= fase 2: MMC3 (16 bytes) y volver al menú del OS
        arrancar(8'd4, 8'h01, 8'h01);
        for (i = 0; i < 8; i = i + 1) begin
            cpu_write(16'h8000, 8'h40 | i); cpu_write(16'h8001, 8'h10 + i);
        end
        cpu_write(16'h8000, 8'hC6);
        cpu_write(16'hA000, 8'h01);
        cpu_write(16'hA001, 8'h80);
        cpu_write(16'hC000, 8'h37);
        cpu_write(16'hC001, 8'h00);
        cpu_write(16'hE001, 8'h00);
        fotograma(8'h18); fotograma(8'h18);
        check(accion == 2, "MMC3: cargar");
        leer_esperar(16'h43E8, 8'h10, "MMC3: R0");
        leer_esperar(16'h43ED, 8'h15, "MMC3: R5");
        leer_esperar(16'h43EE, 8'h16, "MMC3: R6");
        leer_esperar(16'h43EF, 8'h17, "MMC3: R7");
        leer_esperar(16'h43D8, 8'hC6, "MMC3: $8000");
        leer_esperar(16'h43D9, 8'h01, "MMC3: $A000");
        leer_esperar(16'h43DA, 8'h80, "MMC3: $A001");
        leer_esperar(16'h43DB, 8'h37, "MMC3: latch");
        leer_esperar(16'h43DC, 8'h01, "MMC3: IRQ activa");
        cpu_write(16'h43F5, 8'h01);
        check(dut.ss_os == 1 && dut.m004.pausa == 1, "MMC3: modo SS, contador en pausa");
        cpu_write(16'hC000, 8'h99);
        cpu_write(16'hE000, 8'h00);
        leer_esperar(16'h43DB, 8'h37, "MMC3: el modo SS no toca el latch");
        leer_esperar(16'h43DC, 8'h01, "MMC3: ni la IRQ");
        cpu_write(16'h43F7, 8'h80);            // al menú del OS
        cpu_read(16'h0000); cpu_read(16'h0000);
        check(dut.os_mode == 1 && dut.ss_os == 0 && dut.ss_cfg == 0, "al menú del OS: modo OS, gancho apagado");
        check({mode1, mode0} == 2'b11, "al menú del OS: CPLD en 11");
        cpu_read(16'h8123);
        check(last_ram_ce && last_prg_addr == 19'h18123, "al menú del OS: $8000 = imagen del OS");

        // ================================================= fase 2: combinaciones elegibles
        cpu_write(16'h43F9, 8'h60);            // Select+B guarda
        cpu_write(16'h43FA, 8'h12);            // Izquierda+Start carga
        cpu_write(16'h43FB, 8'h21);            // Derecha+Select abre el menú
        arrancar(8'd0, 8'h01, 8'h01);
        fotograma(8'h14); fotograma(8'h14); check(accion == 0, "combinaciones: la de fábrica ya no guarda");
        fotograma(8'h60); fotograma(8'h60); check(accion == 1, "combinaciones: Select+B guarda");
        fuera;
        fotograma(8'h12); fotograma(8'h12); check(accion == 2, "combinaciones: Izquierda+Start carga");
        fuera;
        fotograma(8'h21); fotograma(8'h21); check(accion == 3, "combinaciones: Derecha+Select, menú");
        fuera;
        back_to_menu;
        arrancar(8'd0, 8'h01, 8'h01);
        fotograma(8'h00); fotograma(8'h60); fotograma(8'h60);
        check(accion == 1, "combinaciones: siguen tras volver al menú");
        fuera;
        back_to_menu;

        // ================================================= fase 3 (versión 3): issues #32 y #34
        arrancar(8'd0, 8'h01, 8'h01);
        // Metroid: strobe y 8 de $4016, strobe y 8 de $4017 (sin $4016): la lectura acabó, hay gancho
        armar;
        juego_mando(8);
        cpu_write(16'h4016, 8'h01); cpu_write(16'h4016, 8'h00);
        for (i = 0; i < 8; i = i + 1) cpu_read(16'h4017);
        nmi_vector;
        check(vec_lo === 8'h00, "Metroid: strobe y 8 de $4017: gancho");
        fuera;
        // a mitad de $4016 aunque $4017 acabó: sin gancho
        armar;
        cpu_write(16'h4016, 8'h01); cpu_write(16'h4016, 8'h00);
        for (i = 0; i < 8; i = i + 1) cpu_read(16'h4017);
        lee4016(3);
        nmi_vector;
        check(vec_lo === 8'hzz, "8 de $4017 y 3 de $4016: sin gancho");
        lee4016(5);
        nmi_vector;
        check(vec_lo === 8'h00, "y con las 8 de $4016: gancho");
        fuera;
        // Battletoads: un strobe suelto y ninguna lectura: un NMI sin gancho, el siguiente con gancho
        armar;
        cpu_write(16'h4016, 8'h00);
        nmi_vector;
        check(vec_lo === 8'hzz, "strobe suelto: ese NMI sin gancho");
        calma(256);
        nmi_vector;
        check(vec_lo === 8'h00, "strobe suelto: el NMI siguiente con gancho");
        fuera;
        // Metroid (FDS): en cada fotograma, una lectura entera y otra que se queda en la cuarta (Start). Pasados 256 ciclos sin
        // tocar el mando, el juego no está a mitad de leerlo.
        armar;
        juego_mando(4);
        nmi_vector;
        check(vec_lo === 8'hzz, "4 lecturas y el NMI enseguida: sin gancho");
        juego_mando(4);
        calma(200);
        nmi_vector;
        check(vec_lo === 8'hzz, "4 lecturas y 200 ciclos: sin gancho");
        juego_mando(4);
        calma(256);
        nmi_vector;
        check(vec_lo === 8'h00, "Metroid (FDS): 4 lecturas y 256 ciclos: gancho");
        fuera;
        // lo mismo con el mando 2 a medias
        armar;
        juego_mando(8);
        for (i = 0; i < 3; i = i + 1) cpu_read(16'h4017);
        calma(256);
        nmi_vector;
        check(vec_lo === 8'h00, "3 de $4017 y 256 ciclos: gancho");
        fuera;
        // copia de la paleta: $2006 = $3F01 y tres escrituras; $3F10 va a $3F00; con el incremento de 32, otra cosa
        cpu_write(16'h2000, 8'h00);
        cpu_write(16'h2006, 8'h3F); cpu_write(16'h2006, 8'h01);
        cpu_write(16'h2007, 8'h16); cpu_write(16'h2007, 8'h27); cpu_write(16'h2007, 8'h38);
        cpu_write(16'h2006, 8'h3F); cpu_write(16'h2006, 8'h10);
        cpu_write(16'h2007, 8'h0F); cpu_write(16'h2007, 8'h21);
        cpu_write(16'h2006, 8'h3F); cpu_write(16'h2006, 8'h1E);
        cpu_read(16'h2007);                                      // una lectura también avanza v
        cpu_write(16'h2007, 8'h2A);
        cpu_write(16'h2006, 8'h20); cpu_write(16'h2006, 8'h00);
        cpu_write(16'h2007, 8'h55);                              // nametable: no es paleta
        gancho;
        leer_esperar(16'h42E1, 8'h16, "paleta: $3F01");
        leer_esperar(16'h42E2, 8'h27, "paleta: $3F02");
        leer_esperar(16'h42E3, 8'h38, "paleta: $3F03");
        leer_esperar(16'h42E0, 8'h0F, "paleta: $3F10 escrita en $3F00");
        leer_esperar(16'h42F1, 8'h21, "paleta: $3F11");
        leer_esperar(16'h42FF, 8'h2A, "paleta: $3F1F tras una lectura de $2007");
        fuera;
        // DMA de la OAM: $4014 y las lecturas de la página 2 (con las escrituras en $2004 en medio)
        gancho;
        leer_esperar(16'h43FD, 8'h00, "OAM: sin DMA, no vista");
        fuera;
        cpu_write(16'h4014, 8'h02);
        cpu_read(16'h8123);                                      // (el ciclo de espera)
        for (i = 0; i < 4; i = i + 1) begin cpu_read(16'h0200 + i); cpu_write(16'h2004, 8'h00); end
        gancho;
        leer_esperar(16'h43FC, 8'h02, "OAM: la página 2");
        leer_esperar(16'h43FD, 8'h80, "OAM: vista");
        fuera;
        back_to_menu;
        // ================================================= v5: el modo 00 solo en las lecturas del juego; sin acción, nada
        arrancar(8'd0, 8'h01, 8'h01);
        modo_4016 = 2'b11; juego_lee(8'h00);
        check(modo_4016 == 2'b00, "v5: lectura de $4016 del juego en modo 00");
        cpu_read(16'h0300);
        check({mode1, mode0} == 2'b01, "v5: tras la lectura, 01");
        juego_lee(8'h60);
        nmi_vector;
        check(vec_lo === 8'hzz, "v5: Select+B una vez, sin gancho");
        juego_lee(8'h60);
        nmi_vector;
        check(vec_lo === 8'h00 && v === 8'h42, "v5: la segunda vez, gancho");
        modo_4016 = 2'b11; cpu_read(16'h4016);
        check(modo_4016 == 2'b01, "v5: en el gancho, $4016 en 01");
        leer(16'h43F8);
        check(v == 8'h01, "v5: la acción es guardar");
        cpu_write(16'h43F5, 8'h01);
        cpu_write(16'h43F6, 8'h00);
        salida;
        juego_lee(8'h60);
        nmi_vector;
        check(vec_lo === 8'hzz, "v5: mantenerla no repite (y la acción se borró al salir)");
        for (i = 0; i < 30; i = i + 1) begin
            juego_lee(i[0] ? 8'h80 : 8'h00);
            nmi_vector;
            check(vec_lo === 8'hzz && dut.ss.est == 0, "v5: sin acción, ningún NMI con gancho");
        end
        juego_lee(8'h00); juego_lee(8'h12); juego_lee(8'h12);
        nmi_vector;
        check(vec_lo === 8'h00, "v5: Izquierda+Start, gancho");
        leer(16'h43F8);
        check(v == 8'h02, "v5: cargar");
        fuera;
        back_to_menu;
        // ---- issue 43, Egger Land (FDS): lee las direcciones solo hasta la primera pulsada (5-8 lecturas)
        cpu_write(16'h43F9, 8'h14); cpu_write(16'h43FA, 8'h18); cpu_write(16'h43FB, 8'h28);
        arrancar(8'd0, 8'h00, 8'h01);
        for (i = 0; i < 6; i = i + 1) begin
            con_mando2 = i < 3;
            juego_corta(8'h00); calma(256);
            corta_accion(i % 3 == 0 ? 8'h14 : i % 3 == 1 ? 8'h18 : 8'h28, i % 3 + 1);
        end
        con_mando2 = 1'b1;
        // las cuatro direcciones, y una combinación de la que sí lee las 8 (Derecha es la octava)
        cpu_write(16'h43F9, 8'h12); cpu_write(16'h43FA, 8'h11);           // (con el juego en marcha no se escriben)
        back_to_menu;
        cpu_write(16'h43F9, 8'h12); cpu_write(16'h43FA, 8'h11);
        arrancar(8'd0, 8'h00, 8'h01);
        juego_corta(8'h00); calma(256);
        corta_accion(8'h12, 1);
        juego_corta(8'h00); calma(256);
        corta_accion(8'h11, 2);
        // solo la dirección, o solo Start: nada
        for (i = 0; i < 6; i = i + 1) begin
            juego_corta(i < 3 ? 8'h08 : 8'h10); calma(256); nmi_vector;
            check(vec_lo === 8'hzz, "lectura cortada sin combinación: sin gancho");
        end
        // cinco lecturas que acaban en 0, o cuatro que acaban en Start: no se sabe qué hay detrás, nada
        back_to_menu;
        cpu_write(16'h43F9, 8'h10); cpu_write(16'h43FA, 8'h20);
        arrancar(8'd0, 8'h00, 8'h01);
        for (i = 0; i < 6; i = i + 1) begin
            juego_n(i < 3 ? 8'h10 : 8'h20, i < 3 ? 4 : 5); calma(256); nmi_vector;
            check(vec_lo === 8'hzz, "lectura a medias que no acaba en una dirección: sin gancho");
        end
        back_to_menu;
        cpu_write(16'h43F9, 8'h60); cpu_write(16'h43FA, 8'h12); cpu_write(16'h43FB, 8'h28);

        // ---- fase 4a: el espía de los registros de sonido (VRC6, VRC7) en $4240 y la exportación
        for (i = 0; i < 64; i = i + 1) cpu_write(16'h4240 + i, 8'h00);     // el OS la pone a cero al lanzar
        arrancar(8'd24, 8'h00, 8'd1);
        cpu_write(16'h9000, 8'h3F); cpu_write(16'h9001, 8'h11); cpu_write(16'h9002, 8'h82); cpu_write(16'h9003, 8'h04);
        cpu_write(16'hA000, 8'h21); cpu_write(16'hA002, 8'h83);
        cpu_write(16'hB000, 8'h2A); cpu_write(16'hB001, 8'h44); cpu_write(16'hB002, 8'h85);
        cpu_write(16'hB003, 8'hA4);                                         // modo: no es sonido
        cpu_write(16'h8000, 8'h05); cpu_write(16'hC000, 8'h13); cpu_write(16'hD002, 8'h77); cpu_write(16'hE003, 8'h66);
        cpu_write(16'hF000, 8'hF0); cpu_write(16'hF001, 8'h02);
        gancho;
        leer_esperar(16'h43E8, 8'h05, "4a VRC6: exporta PRG 16");
        leer_esperar(16'h43E9, 8'h13, "4a VRC6: exporta PRG 8");
        leer_esperar(16'h43EA, 8'hA4, "4a VRC6: exporta el modo");
        leer_esperar(16'h43ED, 8'h77, "4a VRC6: exporta R2");
        leer_esperar(16'h43DA, 8'h66, "4a VRC6: exporta R7 (byte 10)");
        leer_esperar(16'h43DB, 8'hF0, "4a VRC6: exporta la recarga (byte 11)");
        leer_esperar(16'h43DC, 8'h02, "4a VRC6: exporta el control (byte 12)");
        fuera;
        back_to_menu;
        leer_esperar(16'h4240, 8'h3F, "4a VRC6: $9000 en $4240");
        leer_esperar(16'h4243, 8'h04, "4a VRC6: $9003 en $4243");
        leer_esperar(16'h4244, 8'h21, "4a VRC6: $A000 en $4244");
        leer_esperar(16'h4246, 8'h83, "4a VRC6: $A002 en $4246");
        leer_esperar(16'h4249, 8'h44, "4a VRC6: $B001 en $4249");
        leer_esperar(16'h424B, 8'h00, "4a VRC6: $B003 (el modo) no se copia");
        // el sonido de expansión no suena en el modo SS (23-12-2026: pitido en Akumajou Densetsu): el nivel del DAC se queda fijo
        arrancar(8'd24, 8'h00, 8'd1);
        cpu_write(16'h9000, 8'h0F); cpu_write(16'h9001, 8'h01); cpu_write(16'h9002, 8'h80);   // pulso 1: volumen 15, periodo 1
        cambios = 0; prev_lv = dut.snd_level_d;
        for (i = 0; i < 300; i = i + 1) begin cpu_read(16'h0000); if (dut.snd_level_d !== prev_lv) cambios = cambios + 1; prev_lv = dut.snd_level_d; end
        check(cambios > 4, "4a: el VRC6 suena fuera del modo SS");
        gancho;
        cpu_write(16'h43F5, 8'h01);                                         // modo SS
        cambios = 0; prev_lv = dut.snd_level_d;
        for (i = 0; i < 300; i = i + 1) begin cpu_read(16'h0000); if (dut.snd_level_d !== prev_lv) cambios = cambios + 1; prev_lv = dut.snd_level_d; end
        check(cambios == 0, "4a: en el modo SS el nivel del sonido de expansión no cambia (no suena)");
        cpu_write(16'h43F6, 8'h00);
        salida;
        cambios = 0; prev_lv = dut.snd_level_d;
        for (i = 0; i < 300; i = i + 1) begin cpu_read(16'h0000); if (dut.snd_level_d !== prev_lv) cambios = cambios + 1; prev_lv = dut.snd_level_d; end
        check(cambios > 4, "4a: al salir del modo SS vuelve a sonar");
        back_to_menu;
        // VRC6b (26): A0 y A1 cambiados: $9001 del bus es el registro 2
        arrancar(8'd26, 8'h00, 8'd1);
        cpu_write(16'h9001, 8'h5A); cpu_write(16'h9002, 8'hA5);
        back_to_menu;
        leer_esperar(16'h4242, 8'h5A, "4a VRC6b: $9001 del bus = registro 2");
        leer_esperar(16'h4241, 8'hA5, "4a VRC6b: $9002 del bus = registro 1");
        // sin save states (reg 144 = 0) el espía sigue copiando (no molesta: solo escucha), pero en el modo OS no
        cpu_write(16'h9000, 8'hEE);                                         // modo OS: no es el juego
        leer_esperar(16'h4240, 8'h0F, "4a: en el modo OS no copia");
        // VRC7: índice en $9010, dato en $9030; solo índices < $40 y con el sonido sin silenciar
        arrancar(8'd85, 8'h00, 8'd1);
        cpu_write(16'h9010, 8'h10); cpu_write(16'h9030, 8'h55);
        cpu_write(16'h9010, 8'h03); cpu_write(16'h9030, 8'h9C);
        cpu_write(16'h9010, 8'h45); cpu_write(16'h9030, 8'h11);           // índice >= $40: no
        cpu_write(16'hE000, 8'h40);                                         // silencio
        cpu_write(16'h9010, 8'h20); cpu_write(16'h9030, 8'h33);           // silenciado: el chip no lo acepta
        cpu_write(16'hE000, 8'h81);
        cpu_write(16'h9010, 8'h30); cpu_write(16'h9030, 8'hF3);
        cpu_write(16'h9010, 8'h3A); cpu_write(16'h9030, 8'h77);           // espejo: $3A es $31 en el chip
        cpu_write(16'h8000, 8'h07); cpu_write(16'hD008, 8'h3C);
        gancho;
        leer_esperar(16'h43E8, 8'h07, "4a VRC7: exporta PRG 0");
        leer_esperar(16'h43DA, 8'h3C, "4a VRC7: exporta CHR 7 (byte 10)");
        leer_esperar(16'h43DB, 8'h81, "4a VRC7: exporta $E000 (byte 11)");
        leer_esperar(16'h43DF, 8'h3A, "4a VRC7: exporta el índice FM (byte 15)");
        fuera;
        back_to_menu;
        leer_esperar(16'h4250, 8'h55, "4a VRC7: FM $10 en $4250");
        leer_esperar(16'h4243, 8'h9C, "4a VRC7: FM $03 en $4243");
        leer_esperar(16'h4260, 8'h00, "4a VRC7: silenciado, no se copia");
        leer_esperar(16'h4270, 8'hF3, "4a VRC7: FM $30 en $4270");
        leer_esperar(16'h4271, 8'h77, "4a VRC7: el espejo $3A va a $31 ($4271)");
        leer_esperar(16'h427A, 8'h00, "4a VRC7: y no a $427A");
        leer_esperar(16'h4245, 8'h00, "4a VRC7: índice $45 no se copia (ni en $4205)");
        leer(16'h4205); check(v !== 8'h11, "4a VRC7: nada fuera de $4240-$427F");

        // ================================================= fase 4b
        // ---- el programa previo: del modo SS se sale ($43F6), el mapper ve lo que se escribe, y se vuelve a entrar ($43F5)
        arrancar(8'd24, 8'h00, 8'd1);
        cpu_write(16'h8000, 8'h05);
        gancho;
        cpu_write(16'h43F5, 8'h01);
        cpu_write(16'h8000, 8'h0A);                                         // en el modo SS el mapper no ve nada
        leer_esperar(16'h43E8, 8'h05, "4b previo: en el modo SS el mapper no ve la escritura");
        for (i = 0; i < 3; i = i + 1) begin                                 // (las veces que haga falta)
            cpu_write(16'h43F6, 8'h00);
            check(dut.ss_os === 1'b0, "4b previo: sale del modo SS");
            cpu_write(16'h8000, 8'h0B + i);
            cpu_write(16'h9000, 8'h77);                                     // (el espía no copia: no es el juego)
            cpu_write(16'h43F5, 8'h00);
            check(dut.ss_os === 1'b1, "4b previo: vuelve a entrar en el modo SS");
            leer_esperar(16'h43E8, 8'h0B + i, "4b previo: el mapper vio la escritura");
        end
        cpu_write(16'h4240, 8'h12);
        cpu_write(16'h43F6, 8'h00);
        cpu_write(16'h9000, 8'h78);
        // ---- en el gancho, fuera del modo SS, la CPU solo escribe la mitad alta de la M4K (la baja tiene la copia y el programa)
        cpu_write(16'h4241, 8'hEE); cpu_write(16'h43C1, 8'hC1);
        leer_esperar(16'h43C1, 8'hC1, "4b: en el gancho se escribe $43xx");
        cpu_read(16'h4241); check(last_cpu_d !== 8'hEE, "4b: en el gancho no se escribe $42xx");
        leer_esperar(16'h4240, 8'h12, "4b: en el gancho el espía no copia");
        salida;
        cpu_write(16'h9000, 8'h79);
        back_to_menu;
        leer_esperar(16'h4240, 8'h79, "4b: tras la salida el espía copia otra vez");
        // ---- los límites de la copia de 144 bytes
        for (i = 0; i < 144; i = i + 1) cpu_write(16'h4230 + i, 8'h00);
        arrancar(8'd19, 8'h00, 8'd1);
        cpu_write(16'hC000, 8'hE1); cpu_write(16'hF800, 8'h7F); cpu_write(16'h4800, 8'h5B);
        cpu_write(16'h5000, 8'h00); cpu_write(16'h5800, 8'h90);             // la IRQ contando desde $1000
        for (i = 0; i < 40; i = i + 1) cpu_read(16'h0000);
        check(dut.m019.cnt > 16'h9010, "4b N163: el contador de IRQ cuenta en el juego");
        gancho;
        cpu_write(16'h43F5, 8'h01);
        n_ant = dut.m019.cnt;
        for (i = 0; i < 40; i = i + 1) cpu_read(16'h0000);
        check(dut.m019.cnt === n_ant, "4b N163: en el modo SS el contador de IRQ no se mueve");
        cpu_write(16'h43F6, 8'h00);
        for (i = 0; i < 40; i = i + 1) cpu_read(16'h0000);
        check(dut.m019.cnt !== n_ant, "4b N163: al salir sigue");
        salida;
        back_to_menu;
        leer_esperar(16'h4230, 8'hE1, "4b N163: $C000 en $4230");
        leer_esperar(16'h42BF, 8'h5B, "4b N163: la posición $7F en $42BF");
        // ---- MMC5: en el modo SS las escrituras de la PPU del OS no llegan a la ExRAM
        arrancar(8'd5, 8'h00, 8'd1);
        cpu_write(16'h5104, 8'h02); cpu_write(16'h5C10, 8'h3C);
        cpu_write(16'h5104, 8'h00); cpu_write(16'h5105, 8'hAA);             // las cuatro nametables, la ExRAM
        cpu_write(16'h5002, 8'hF1); cpu_write(16'h5003, 8'h03);             // un periodo largo
        cpu_write(16'h5120, 8'h01); cpu_write(16'h5128, 8'h02);             // el último juego CHR, el B
        ppu_write(14'h2011, 8'h4D);
        check(dut.m005.exram.ram[10'h011] === 8'h4D, "4b MMC5: en el juego la PPU escribe la ExRAM");
        gancho;
        cpu_write(16'h43F5, 8'h01);
        ppu_write(14'h2010, 8'h99);
        check(dut.m005.exram.ram[10'h010] === 8'h3C, "4b MMC5: en el modo SS la PPU no escribe la ExRAM");
        n_ant = dut.m005.sound.timer[0];
        for (i = 0; i < 40; i = i + 1) cpu_read(16'h0000);
        check(dut.m005.sound.timer[0] === n_ant[11:0], "4b MMC5: en el modo SS el sonido no se mueve");
        leer_esperar(16'h43EB, 8'h01, "4b MMC5: el último juego CHR escrito es el B");
        cpu_write(16'h43F6, 8'h00);
        for (i = 0; i < 40; i = i + 1) cpu_read(16'h0000);
        check(dut.m005.sound.timer[0] !== n_ant[11:0], "4b MMC5: al salir sigue");
        cpu_write(16'h43F6, 8'h00);
        salida;
        back_to_menu;
        // ---- FDS: el juego ve $42xx (la ventana de la FPGA) y el temporizador se para en el modo SS
        arrancar(8'd254, 8'h00, 8'd1);
        cpu_write(16'h4213, 8'h34); cpu_write(16'h4214, 8'h12); cpu_write(16'h4023, 8'h03);
        cpu_write(16'h4020, 8'h00); cpu_write(16'h4021, 8'h40); cpu_write(16'h4022, 8'h03);
        cpu_write(16'h4082, 8'hFF); cpu_write(16'h4083, 8'h0F);             // la onda, corriendo
        for (i = 0; i < 40; i = i + 1) cpu_read(16'h0000);
        gancho;
        leer_esperar(16'h43ED, 8'h34, "4b FDS: $4213 llega al mapper con los save states");
        leer_esperar(16'h43EE, 8'h12, "4b FDS: $4214 llega al mapper");
        cpu_write(16'h43F5, 8'h01);
        leer(16'h43EA); n_ant = {8'd0, v};
        n_onda = dut.m254.sonido.o_acc;
        check(v !== 8'h00, "4b FDS: el temporizador cuenta en el juego");
        for (i = 0; i < 40; i = i + 1) cpu_read(16'h0000);
        leer_esperar(16'h43EA, n_ant[7:0], "4b FDS: en el modo SS el temporizador no se mueve");
        check(dut.m254.sonido.o_acc === n_onda, "4b FDS: en el modo SS el sonido no se mueve");
        cpu_write(16'h43F6, 8'h00);
        for (i = 0; i < 7; i = i + 1) cpu_read(16'h0000);
        check(dut.m254.sonido.o_acc !== n_onda, "4b FDS: al salir sigue");
        salida;
        back_to_menu;

        if (errors == 0) $display("tb_ss_motor: OK");
        else $display("tb_ss_motor: %0d FALLARON", errors);
        $finish;
    end

endmodule
