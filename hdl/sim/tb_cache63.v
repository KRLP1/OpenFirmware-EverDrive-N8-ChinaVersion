// tb_cache63.v — Mapper 63 (Powerful 250-in-1) con la caché de bancos (113.RBF: mapper_bmc63.v + n8_os_iface.v).
//   - el latch de dirección elige los bancos de 8 KiB y la tabla (regs 145/146) los lleva al hueco de su página de 16 KiB;
//   - 32 KiB seguidos, 16 KiB repetido y $E000 fijo abajo (A11);
//   - una ventana con su página fuera para al juego en la siguiente lectura ($6C $FC $FF) con la página en $5FF9;
//   - bus abierto en $8000-$BFFF (A9-A8 = 3); bits de uso ($5FE0); RESET vuelve el latch a cero.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_113).
`timescale 1ns/1ps

module tb_cache63;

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
        begin start_game(8'd63, 5'd31, 8'd0, 8'h80); end
    endtask

    initial begin
        $dumpfile("tb_cache63.vcd");
        $dumpvars(0, tb_cache63);
        repeat (4) cpu_read(16'h0000);

        tabla(8'd0, 8'h80);                                 // página 0 -> hueco 0
        tabla(8'd47, 8'h85);                                // página 47 (bancos 94-95) -> hueco 5
        tabla(8'd31, 8'h87);                                // página 31 (bancos 62-63) -> hueco 7

        arrancar;
        check(dut.os_mode == 0, "mapper 63 en el 113: modo juego");
        expect_prg(16'h8010, 19'h00010, "encendido: $8000 = banco 0 -> hueco 0");
        expect_prg(16'hE010, 19'h02010, "encendido: $E000 = banco 1");
        check(last_cpu_d === 8'hzz, "encendido: sin parada");

        cpu_write(16'h80BC, 8'h00);                         // 16 KiB repetido: bancos 94-95
        cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h14010, "16 KiB: $8000 = banco 94 -> hueco 5");
        expect_prg(16'hA010, 19'h16010, "16 KiB: $A000 = banco 95");
        expect_prg(16'hC010, 19'h14010, "16 KiB: $C000 = banco 94 (repetido)");
        check(dut.os_mode == 0, "16 KiB: sin parada");

        cpu_write(16'h88BC, 8'h00);                         // A11: $E000 = banco 63 (página 31) fijo abajo
        cpu_read(16'h0000);
        expect_prg(16'hE010, 19'h1E010, "A11: $E000 = banco 63 -> hueco 7");
        expect_prg(16'h8010, 19'h14010, "A11: $8000 sigue en el banco 94");
        check(dut.os_mode == 0, "A11: sin parada");

        cpu_write(16'h8102, 8'h00);                         // 32 KiB: bancos 128-131, página 64 fuera
        parada(16'hE200, "falta: el opcode siguiente es $6C");
        ventana(1, 8'h40, "falta: página 64 en $5FF9");
        expect_read(16'h5FE0, 8'hFF, 8'hA1, "bits de uso: huecos 0, 5 y 7");
        tabla(8'd64, 8'h83);                                // página 64 -> hueco 3
        tabla(8'd65, 8'h84);                                // página 65 -> hueco 4
        os_reg(8'd147, 8'd0);                               // borra los bits de uso
        expect_read(16'h5FE0, 8'hFF, 8'h18, "bits de uso: borrados; solo los de ahora (huecos 3 y 4)");
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h0000);
        expect_prg(16'h8010, 19'h0C010, "32 KiB: banco 128 -> hueco 3");
        expect_prg(16'hA010, 19'h0E010, "32 KiB: banco 129");
        expect_prg(16'hC010, 19'h10010, "32 KiB: banco 130 -> hueco 4");
        expect_prg(16'hE010, 19'h12010, "32 KiB: banco 131");
        check(dut.os_mode == 0, "32 KiB: sin parada tras cargarla");

        cpu_write(16'h8B00, 8'h00);                         // A9-A8 = 3: bus abierto en $8000-$BFFF; $C000 página 192
        parada(16'hE300, "bus abierto: $C000 en la página 192, fuera: parada");
        ventana(1, 8'hC0, "bus abierto: página 192");
        tabla(8'd192, 8'h86);
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h9000);
        check(!dut.m063.prg_rom_en, "bus abierto: $8000-$BFFF sin ROM");
        expect_prg(16'hC010, 19'h18010, "bus abierto: $C000 = banco 384 -> hueco 6");
        check(dut.os_mode == 0, "bus abierto: sin parada");

        // Lanzador en la RAM: la escritura de banco que deja la falta va seguida de un opcode en la RAM. No para en sus
        // lecturas de datos; para en el primer opcode de la ROM tras una escritura (no de la pila) y vuelve a la RAM.
        cpu_write(16'h2000, 8'h90);                         // PPUCTRL del juego antes del lanzador
        cpu_read(16'h0300);
        cpu_write(16'h8210, 8'h00);                         // 16 KiB repetido: bancos 264-265, página 132 fuera
        cpu_read(16'h0304);                                 // el opcode siguiente, en la RAM
        check(dut.os.c_rm == 1, "RAM: falta apuntada sin parar");
        cpu_read(16'h0305); cpu_read(16'h0020); cpu_read(16'h0021);
        cpu_read(16'hA000);                                 // dato de la página que falta: $6C por si es un opcode
        cpu_read(16'h0306);                                 // no lo era: se anula
        check(dut.os_mode == 0 && dut.os.vs_st == 0 && dut.os.c_rm == 1, "RAM: la lectura de datos no para");
        cpu_read(16'hA001);                                 // otro dato y luego uno seguido: tampoco
        cpu_read(16'hA002);
        cpu_read(16'h0307);
        check(dut.os_mode == 0 && dut.os.vs_st == 0, "RAM: dos datos seguidos no paran");
        cpu_write(16'h2000, 8'h00);                         // el PPUCTRL que escribe el lanzador no cuenta
        cpu_read(16'h0334);
        cpu_write(16'h8400, 8'h00);                         // vuelve a la página 0 (está)
        cpu_read(16'h0346); cpu_read(16'h0349); cpu_read(16'h004A); cpu_read(16'h003C); cpu_read(16'h003D);
        cpu_read(16'h8000);                                 // jmp ($3C): el opcode de la ROM tras lecturas
        check(dut.os_mode == 0, "RAM: no para tras un salto (lecturas)");
        cpu_read(16'h8001);
        cpu_write(16'h01FD, 8'h80);                         // escritura de la pila (JSR): no
        cpu_read(16'h8002);
        check(dut.os_mode == 0, "RAM: no para tras una escritura de la pila");
        cpu_write(16'h2000, 8'h10);                         // el juego escribe: la lectura siguiente es su opcode
        parada(16'h8010, "RAM: parada en el opcode de la ROM tras una escritura");
        ventana(1, 8'h84, "RAM: página 132 en $5FF9");
        ventana(2, 8'h90, "RAM: el PPUCTRL de antes del lanzador");
        ventana(5, 8'h04, "RAM: vuelta a $0304 (bajo)");
        ventana(6, 8'h03, "RAM: vuelta a $0304 (alto, bit 15 = 0)");
        tabla(8'd132, 8'h88);                               // página 132 -> hueco 8
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h0304);
        cpu_write(16'h8210, 8'h00);                         // el lanzador repite la escritura
        cpu_read(16'h0306);
        check(dut.os.c_rm == 0, "RAM: con la página cargada no hay falta");
        expect_prg(16'hA010, 19'h22010, "RAM: $A000 = banco 265 -> hueco 8");
        check(dut.os_mode == 0, "RAM: sin parada tras cargarla");

        // Lanzador que salta con JMP ($FFFC) a la página que falta: el vector da $6C $FC (datos) y la anulación cae en el
        // opcode del destino, que ya es la parada buena.
        cpu_read(16'h0740);
        cpu_write(16'h8218, 8'h00);                         // bancos 268-269, página 134 fuera
        cpu_read(16'h0743); cpu_read(16'h0744); cpu_read(16'h0745);
        cpu_read(16'hFFFC);
        check(last_cpu_d === 8'h6C, "RAM: vector: $6C");
        cpu_read(16'hFFFD);
        check(last_cpu_d === 8'hFC, "RAM: vector: $FC");
        parada(16'hFC6C, "RAM: parada en el destino del salto");
        ventana(1, 8'h86, "RAM: página 134 en $5FF9");
        ventana(5, 8'h43, "RAM: vuelta a $0743 (bajo)");
        ventana(6, 8'h07, "RAM: vuelta a $0743 (alto)");
        tabla(8'd134, 8'h89);
        os_reg(8'd144, 8'd0);
        arrancar;
        cpu_read(16'h0743);
        expect_prg(16'hE010, 19'h26010, "RAM: $E000 = banco 269 -> hueco 9");
        check(dut.os_mode == 0, "RAM: sin parada tras cargarla (2)");

        back_to_menu;
        ventana(0, 8'h00, "RESET: nada pendiente");
        arrancar;
        expect_prg(16'h8010, 19'h00010, "RESET: el latch a cero");
        check(dut.os_mode == 0, "RESET: sin parada");

        if (errors == 0) $display("tb_cache63: TODO BIEN");
        else             $display("tb_cache63: %0d FALLOS", errors);
        $finish;
    end
endmodule
