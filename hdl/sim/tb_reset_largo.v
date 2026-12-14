`timescale 1ns/1ps
// tb_reset_largo.v — Reg 136 (CART_CFG) de n8_os_iface: con el bit 0 a 0, cualquier RESET (M2 parado) vuelve al menú;
// con el bit 0 a 1, un RESET corto solo reinicia el juego y se vuelve al menú con RESET mantenido LONG_IDLE o con tres
// resets seguidos separados menos de RAFAGA (la ráfaga del kit Lava RGB). Se prueba el módulo suelto, con clk a 50 MHz y
// los tiempos reducidos con defparam (LONG_IDLE = 4000 ciclos = 80 us; RAFAGA = 2000 ciclos = 40 us).
module tb_reset_largo;
    reg clk = 0, m2 = 0;
    always #10 clk = ~clk;
    reg [14:0] cpu_a = 0;
    reg [7:0]  cpu_d = 0;
    reg        romsel_n = 1, cpu_rw = 1;
    wire [18:10] chr_a;
    wire [7:0] mapper_id; wire [3:0] mapper_hi, submapper; wire os_mode; wire [7:0] cfg;
    wire [4:0] prg_size; wire [5:0] chr_size; wire [3:0] vol_paso; wire m2_ok, mem_off, map_reset;
    wire [18:10] prg_a; wire prg_rom_en, prg_ram_en, prg_wr, chr_en, chr_wr, ciram_en, ciram_a10;

    n8_os_iface dut (.clk(clk), .m2(m2), .cpu_a(cpu_a), .cpu_d(cpu_d), .romsel_n(romsel_n), .cpu_rw(cpu_rw),
        .bios_off(1'b1), .ppu_a(14'd0), .ppu_wr_n(1'b1), .ppu_rd_n(1'b1),
        .mapper_id(mapper_id), .mapper_hi(mapper_hi), .submapper(submapper), .os_mode(os_mode), .cfg(cfg),
        .prg_size(prg_size), .chr_size(chr_size), .vol_paso(vol_paso), .m2_ok(m2_ok), .mem_off(mem_off),
        .map_reset(map_reset), .prg_a(prg_a), .prg_rom_en(prg_rom_en), .prg_ram_en(prg_ram_en), .prg_wr(prg_wr),
        .chr_a(chr_a), .chr_en(chr_en), .chr_wr(chr_wr), .ciram_en(ciram_en), .ciram_a10(ciram_a10));
    defparam dut.LONG_IDLE = 28'd4000;
    defparam dut.RAFAGA    = 28'd2000;
    defparam dut.RESET_MIN = 28'd150;
    defparam dut.DOBLE     = 28'd2500;               // 50 us: una parada seguida así cuenta dos resets
    defparam dut.CORRE_MIN = 22'd500;              // 10 us: M2 corriendo menos que esto con RESET pulsado es un roce              // 4 us: las paradas más cortas son rebotes del botón

    integer fails = 0;
    task check(input cond, input [8*64-1:0] msg);
        begin if (!cond) begin fails = fails + 1; $display("FALLO: %0s", msg); end end
    endtask

    // un ciclo de M2 (558 ns, como la NES) con una escritura o una lectura
    task wr(input [15:0] a, input [7:0] d);
        begin cpu_a = a[14:0]; cpu_d = d; cpu_rw = 0; m2 = 1; #279; m2 = 0; #279; cpu_rw = 1; end
    endtask
    task os_reg(input [7:0] r, input [7:0] d);
        begin wr(16'h4400, r); wr(16'h4401, d); end
    endtask
    // M2 oscilando n ciclos (el juego corre)
    task correr(input integer n);
        integer i;
        begin for (i = 0; i < n; i = i + 1) begin cpu_a = 15'h0000; m2 = 1; #279; m2 = 0; #279; end end
    endtask
    // RESET pulsado: M2 parado t ns, y luego la CPU vuelve
    task reset(input integer t);
        begin m2 = 0; #t; correr(4); end
    endtask
    // un toque del botón con rebotes: tres paradas de 3 us (150 ciclos de clk: más que SHORT_IDLE, menos que
    // RESET_MIN) con 1 us de M2 entre ellas, y luego la pulsación de verdad (10 us)
    task toque_rebotes;
        integer i;
        begin
            for (i = 0; i < 3; i = i + 1) begin m2 = 0; #3000; correr(2); end
            reset(10_000);
        end
    endtask
    // un reset del kit Lava 2.3 a escala: 60 us con M2 corriendo 1 us cada 15 us
    task lava23;
        integer i;
        begin for (i = 0; i < 4; i = i + 1) begin m2 = 0; #15_000; correr(2); end correr(2); end
    endtask
    // arranca un juego (mapper 0) con el reg 136 = largo
    task jugar(input largo);
        begin
            correr(4);
            check(os_mode, "en el menú antes de lanzar");
            os_reg(8'd136, {7'd0, largo});
            os_reg(8'd131, 8'd0);
            correr(4);
            check(!os_mode, "el juego arranca (reg 131)");
        end
    endtask

    initial begin
        #100;
        // ---- reg 136 = 0 (lo de siempre): un RESET corto vuelve al menú
        jugar(0);
        reset(10_000);                                  // 10 us: 500 ciclos de clk (> 128)
        check(os_mode, "reg 136 = 0: un RESET corto vuelve al menú");

        // ---- reg 136 = 1: corto = reiniciar el juego
        jugar(1);
        reset(10_000);
        check(!os_mode, "reg 136 = 1: un RESET corto no sale del juego");
        correr(200);                                    // ~110 us: más que RAFAGA, la ráfaga empieza otra vez
        reset(70_000);                                  // 70 us < LONG_IDLE (80 us)
        check(!os_mode, "reg 136 = 1: un RESET de casi LONG_IDLE tampoco");
        correr(200);
        reset(90_000);                                  // 90 us > LONG_IDLE
        check(os_mode, "reg 136 = 1: RESET mantenido LONG_IDLE vuelve al menú");

        // ---- RESET mantenido con roces: M2 vuelve un momento (1 us) a mitad; el tiempo parado se acumula
        jugar(1);
        m2 = 0; #40_000; correr(2); m2 = 0; #20_000; correr(2); m2 = 0; #30_000; correr(4);
        check(os_mode, "RESET mantenido con roces (40 + 20 + 30 us > LONG_IDLE): vuelve al menú");
        jugar(1);
        m2 = 0; #40_000; correr(30); m2 = 0; #45_000; correr(4);
        check(!os_mode, "dos pulsaciones separadas por M2 corriendo más de CORRE_MIN: no se suman (sigue el juego)");
        correr(30); reset(90_000);                      // (al menú para la prueba siguiente)
        check(os_mode, "y un RESET largo después sí vuelve al menú");

        // ---- ráfaga: tres resets seguidos con menos de RAFAGA entre ellos
        jugar(1);
        reset(10_000); correr(30);                      // hueco ~17 us < 40 us
        check(!os_mode, "ráfaga: tras el primero sigue el juego");
        reset(10_000); correr(30);
        check(!os_mode, "ráfaga: tras el segundo sigue el juego");
        reset(10_000);
        check(os_mode, "ráfaga: el tercero seguido vuelve al menú");

        // ---- dos resets, una pausa larga y otro: no es ráfaga
        jugar(1);
        reset(10_000); correr(30);
        reset(10_000); correr(200);                     // ~110 us > RAFAGA
        reset(10_000);
        check(!os_mode, "dos resets, pausa y otro: sigue el juego (la ráfaga vuelve a empezar)");
        correr(30); reset(10_000); correr(30);
        check(!os_mode, "y otro seguido tampoco (van dos en la nueva ráfaga)");
        reset(10_000);
        check(os_mode, "el tercero de la nueva ráfaga sí vuelve al menú");

        // ---- los rebotes del botón no cuentan como resets
        jugar(1);
        toque_rebotes;
        check(!os_mode, "un toque con rebotes reinicia el juego (los rebotes no son una ráfaga)");
        correr(30); toque_rebotes; correr(30);
        check(!os_mode, "dos toques con rebotes tampoco");
        toque_rebotes;
        check(os_mode, "el tercer toque con rebotes seguido sí vuelve al menú");

        // ---- el reset que llevó al menú no cuenta: lanzar enseguida y dar dos resets no vuelve al menú
        jugar(1);
        reset(10_000); correr(30);
        reset(10_000); correr(30);
        check(!os_mode, "lanzar justo tras volver al menú: dos resets no son ráfaga (el del menú no cuenta)");

        correr(30); reset(90_000);                      // (al menú)
        // ---- kit Lava 2.3: resets largos (60 us < LONG_IDLE) con roces dentro (M2 corre 1 us cada 15 us, como el CIC de
        //      la NES), separados 30 us (> CORRE_MIN, < RAFAGA): cada uno cuenta una sola vez y tres vuelven al menú
        jugar(1);
        lava23;
        check(!os_mode, "Lava 2.3: un reset largo con roces es un solo reset (sigue el juego)");
        correr(54);                                     // ~30 us
        lava23;
        check(!os_mode, "Lava 2.3: el segundo tampoco sale");
        correr(54);
        lava23;
        check(os_mode, "Lava 2.3: el tercero vuelve al menú");
        // y con 50 us entre ellos (> RAFAGA) no es ráfaga
        jugar(1);
        lava23; correr(90); lava23; correr(90); lava23;
        check(!os_mode, "Lava 2.3 con más de RAFAGA entre resets: sigue el juego");

        correr(30); reset(90_000);                      // (al menú)
        // ---- parada larga (DOBLE): cuenta dos resets; con el kit Lava 2.3 en la Famicom (2,18 s seguidos, a escala 60 us)
        jugar(1);
        reset(60_000);                                  // 60 us > DOBLE (50 us), < LONG_IDLE (80 us): dos resets
        check(!os_mode, "una parada de DOBLE: sigue el juego (van dos)");
        correr(54);
        reset(10_000);
        check(os_mode, "y el siguiente reset es el tercero: al menú");
        // ---- kit Lava 2.3 en la NES (a escala): paradas cortas (6 us) al pulsar y al soltar, separadas 30 us
        jugar(1);
        reset(6_000); correr(54);
        check(!os_mode, "Lava 2.3 NES: el pulsar reinicia el juego");
        reset(6_000); correr(54);
        check(!os_mode, "Lava 2.3 NES: el soltar tampoco sale");
        reset(6_000);
        check(os_mode, "Lava 2.3 NES: el pulsar del segundo reset vuelve al menú");
        // ---- kit Lava 2.3 en la NES con paradas muy cortas (3,5 us, como las < 0,16 ms medidas): también cuentan
        jugar(1);
        reset(3_500); correr(54); reset(3_500); correr(54);
        check(!os_mode, "Lava 2.3 NES, paradas de 3,5 us: dos resets, sigue el juego");
        reset(3_500);
        check(os_mode, "Lava 2.3 NES, paradas de 3,5 us: el tercero vuelve al menú");
        // ---- una parada de menos de DOBLE cuenta solo una
        jugar(1);
        reset(40_000); correr(54); reset(40_000);
        check(!os_mode, "dos paradas de menos de DOBLE: dos resets, sigue el juego");
        correr(54); reset(10_000);
        check(os_mode, "y el tercero, al menú");

        if (fails == 0) $display("tb_reset_largo: TODO BIEN");
        else $display("tb_reset_largo: %0d FALLOS", fails);
        $finish;
    end
endmodule
