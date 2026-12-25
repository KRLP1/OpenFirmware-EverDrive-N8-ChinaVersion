`timescale 1ns/1ps
// nsf_vrc7.v — el VRC7 del 124.RBF: puerto, divisor de muestra y niveles de las barras (como mapper_nsf.v con VRC7 = 1) con
// el motor vrc7_fm_m.v. GPL-3.0-or-later.
module nsf_vrc7 (
    input  wire        clk,
    input  wire        m2,
    input  wire        rst,
    input  wire        wr,              // escritura en $9010 o $9030
    input  wire        dato,            // 0 índice ($9010), 1 dato ($9030)
    input  wire [7:0]  d,
    output wire signed [11:0] fm,       // muestra / 16
    output wire [5:0]  act,             // canales que suenan (tecla y volumen distinto de 15)
    output wire [11:0] niv              // nivel 0-3 de cada canal
);
    reg [7:0]  fm_reg = 8'd0, fm_dat = 8'd0;
    reg        wr_t = 1'b0, tk_t = 1'b0;
    reg [5:0]  div = 6'd0;
    reg [5:0]  fkey = 6'd0;
    reg [23:0] fvol = 24'hFFFFFF;
    always @(negedge m2) begin
        if (rst) begin
            fm_reg <= 8'd0; div <= 6'd0; fkey <= 6'd0; fvol <= 24'hFFFFFF;
        end else begin
            if (wr && !dato) fm_reg <= d;
            if (wr && dato) begin
                fm_dat <= d; wr_t <= ~wr_t;
                if (fm_reg[7:4] == 4'h2 && fm_reg[3:0] < 4'd6) fkey[fm_reg[2:0]] <= d[4];
                if (fm_reg[7:4] == 4'h3 && fm_reg[3:0] < 4'd6) fvol[{fm_reg[2:0], 2'b00} +: 4] <= d[3:0];
            end
            if (div == 6'd35) begin div <= 6'd0; tk_t <= ~tk_t; end
            else div <= div + 6'd1;
        end
    end
    reg [2:0] wr_s = 3'd0, tk_s = 3'd0, rst_s = 3'b111;
    always @(posedge clk) begin
        wr_s <= {wr_s[1:0], wr_t}; tk_s <= {tk_s[1:0], tk_t}; rst_s <= {rst_s[1:0], rst};
    end
    wire signed [15:0] fm_out;
    vrc7_fm_m fmc (.clk(clk), .rst(rst_s[2]), .wr(wr_s[2] ^ wr_s[1]), .wreg(fm_reg), .wdata(fm_dat),
                   .tick(tk_s[2] ^ tk_s[1]), .sample(fm_out), .valid());
    assign fm = fm_out[15:4];
    genvar g;
    generate for (g = 0; g < 6; g = g + 1) begin : can
        wire [3:0] v = ~fvol[4*g +: 4];
        assign act[g] = fkey[g] && v != 4'd0;
        assign niv[2*g+1:2*g] = (!fkey[g] || v == 4'd0) ? 2'd0 : (v < 4'd6) ? 2'd1 : (v < 4'd11) ? 2'd2 : 2'd3;
    end endgenerate
endmodule
