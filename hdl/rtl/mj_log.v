`timescale 1ns/1ps
// mj_log.v — Registro de los últimos 64 ciclos de la CPU del juego (111.RBF, diagnóstico del multijuego).
//
// Mientras el juego corre (on = 1, fuera del modo OS), cada ciclo de la CPU (flanco de bajada de M2) guarda su
// dirección de 16 bits (A15 = /ROMSEL bajo) y si fue escritura. Al pasar al modo OS (una falta o una petición desde la
// RAM) el registro se queda quieto con los 64 ciclos de antes. El OS lo lee en el modo OS:
//   escribir $5FE0      el índice a 0 (la entrada más antigua)
//   leer $5FE0          dirección, byte bajo
//   leer $5FE1          dirección, byte alto (bit 7 = A15)
//   leer $5FE2          bit 0 = 1 si fue escritura; leerlo pasa a la entrada siguiente
// Solo direcciones: el bus de datos de la RAM interna de la consola no llega a la FPGA.
module mj_log (
    input  wire        clk,
    input  wire        m2,
    input  wire [14:0] cpu_a,
    input  wire        romsel_n,
    input  wire        cpu_rw,
    input  wire        os_mode,
    input  wire        on,          // el juego es del multijuego (mj_on)
    output wire        doe,
    output reg  [7:0]  dout
);
    reg [16:0] mem [0:63];          // {escritura, A15, A14-A0}
    reg [5:0]  wp;                  // siguiente posición que se escribe (la más antigua)
    reg [5:0]  idx;                 // lectura del OS, relativa a wp
    reg [16:0] q;
    integer i;
    initial begin
        wp = 6'd0; idx = 6'd0; q = 17'd0;
        for (i = 0; i < 64; i = i + 1) mem[i] = 17'd0;
    end

    wire ven  = os_mode && romsel_n && (cpu_a[14:2] == 13'h17F8) && (cpu_a[1:0] != 2'd3);   // $5FE0-$5FE2
    assign doe = ven && cpu_rw;

    always @(negedge m2) begin
        if (on && !os_mode) begin
            mem[wp] <= {!cpu_rw, !romsel_n, cpu_a};
            wp      <= wp + 6'd1;
        end
        if (ven && !cpu_rw && cpu_a[1:0] == 2'd0)
            idx <= 6'd0;
        else if (ven && cpu_rw && cpu_a[1:0] == 2'd2)
            idx <= idx + 6'd1;
    end

    always @(posedge clk)
        q <= mem[wp + idx];

    always @(*) begin
        case (cpu_a[1:0])
            2'd0:    dout = q[7:0];
            2'd1:    dout = {q[15], q[14:8]};
            default: dout = {7'd0, q[16]};
        endcase
    end
endmodule
