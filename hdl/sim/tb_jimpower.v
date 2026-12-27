// tb_jimpower.v — 122.RBF (mapper_coolboy #(.MJ(2))): el MINDKIDS de 2 MiB del Jim Power entre la SRAM PRG y la PRG-RAM.
//   - las 256 páginas de 8 KiB, por X0/X1 y R6: $00-$1F y $E0-$FF en la SRAM PRG, $3C-$3F en los bancos 4-7 de la PRG-RAM y
//     las demás (ceros en la ROM) en el banco 5; una sola memoria cada vez;
//   - la PRG-RAM es de solo lectura en $8000-$FFFF y no asoma en $6000;
//   - la FPGA nunca conduce ni vuelve sola al OS; con RESET, los registros a cero.
// Ejecutar: make -C hdl sim (se compila aparte, con -DN8_RBF_122).
`timescale 1ns/1ps

module tb_jimpower;

`include "tb_bus.vh"

    task pagina(input [15:0] addr, input [7:0] p, input [8*64-1:0] msg);
        reg [18:0] want; reg ram;
        begin
            ram  = !(p < 8'h20 || p >= 8'hE0);
            want = ram ? {2'b00, 2'b01, (p >= 8'h3C && p <= 8'h3F) ? p[1:0] : 2'd1, addr[12:0]} : {p[5:0], addr[12:0]};
            cpu_read(addr);
            check(last_prg_addr === want && last_ram_ce === ram && last_prg_ce === !ram && !last_ram_we && !last_prg_we
                  && last_cpu_d === 8'hzz && !dut.os_mode, msg);
            if (last_prg_addr !== want) $display("      pagina %02h: leido 0x%05h, esperado 0x%05h", p, last_prg_addr, want);
        end
    endtask

    integer b, r;
    reg [7:0] p;
    initial begin
        $dumpfile("tb_jimpower.vcd");
        $dumpvars(0, tb_jimpower);
        repeat (4) cpu_read(16'h0000);
        start_game12(12'd268, 4'd9, 5'd31, 8'h9F, 8'd0);     // como lo lanza el OS: submapper 9
        check(dut.os_mode == 0, "modo juego");
        pagina(16'hFFFC, 8'h3F, "encendido: el vector, en la pagina $3F (PRG-RAM)");
        pagina(16'hC000, 8'h3E, "encendido: $C000 = $3E");
        pagina(16'h8000, 8'h00, "encendido: $8000 = $00");
        // la rutina de los graficos del juego: X0 = $06, X1 = $90 -> 0x1C0000
        cpu_write(16'h5000, 8'h06); cpu_write(16'h5001, 8'h90); cpu_write(16'h5002, 8'h00); cpu_write(16'h5003, 8'h00);
        pagina(16'h8000, 8'hE0, "graficos: pagina $E0");
        pagina(16'hFFFC, 8'hFF, "graficos: pagina $FF");
        // todas las paginas: ventanas de 128 KiB (mascara $0F: X0 D6 = 1, X1 D7 = 1)
        for (b = 0; b < 16; b = b + 1) begin
            cpu_write(16'h5000, {5'b01000, b[2:0]});
            cpu_write(16'h5001, {3'b100, b[3], 4'd0});
            for (r = 0; r < 16; r = r + 1) begin
                p = {b[3:0], r[3:0]};
                cpu_write(16'h8000, 8'h06); cpu_write(16'h8001, {4'hA, r[3:0]});
                pagina(16'h8123, p, "todas: $8000");
                cpu_write(16'h8000, 8'h07); cpu_write(16'h8001, {4'h5, r[3:0]});
                pagina(16'hBABC, p, "todas: $A000");
            end
        end
        // solo lectura
        cpu_write(16'h5000, 8'h00); cpu_write(16'h5001, 8'h00);
        cpu_write(16'hE000, 8'h55);
        check(!last_ram_we && !last_ram_ce && !last_prg_we, "escribir en $E000 (pagina $3F) no toca la PRG-RAM");
        cpu_write(16'hA001, 8'h80);
        cpu_write(16'h6010, 8'h55);
        check(!last_ram_ce && !last_ram_we && !last_prg_we, "$6000: sin PRG-RAM (escritura)");
        cpu_read(16'h6010);
        check(!last_ram_ce && !last_prg_ce && last_cpu_d === 8'hzz, "$6000: bus abierto");
        // CHR-RAM de 256 KiB
        cpu_write(16'h8000, 8'h02); cpu_write(16'h8001, 8'hC5);
        expect_chr(14'h1010, 19'h31410, "CHR-RAM: R2 = $C5");
        // RESET: vuelve al OS y los registros quedan a cero
        cpu_write(16'h5000, 8'h06); cpu_write(16'h5001, 8'h90);
        back_to_menu;
        check(dut.os_mode == 1, "RESET: modo OS");
        start_game12(12'd268, 4'd9, 5'd31, 8'h9F, 8'd0);
        pagina(16'hFFFC, 8'h3F, "otra vez: el vector en la pagina $3F");

        if (errors == 0) $display("tb_jimpower: TODO BIEN");
        else             $display("tb_jimpower: %0d FALLOS", errors);
        $finish;
    end
endmodule
