`timescale 1ns/1ps
// ram_sdp.v — RAM simple de doble puerto (uno escribe, otro lee), síncrona: un bloque M4K del EP2C5. Leer y escribir la
// misma dirección en el mismo ciclo da el dato viejo. Empieza a 0. GPL-3.0-or-later.
module ram_sdp #(parameter A = 4, parameter W = 8) (
    input  wire         clk,
    input  wire         we,
    input  wire [A-1:0] wa,
    input  wire [W-1:0] wd,
    input  wire [A-1:0] ra,
    output reg  [W-1:0] q
);
    (* ramstyle = "M4K" *) reg [W-1:0] m [0:(1 << A) - 1];
    integer i;
    initial begin for (i = 0; i < (1 << A); i = i + 1) m[i] = {W{1'b0}}; q = {W{1'b0}}; end
    always @(posedge clk) begin
        if (we) m[wa] <= wd;
        q <= m[ra];
    end
endmodule
