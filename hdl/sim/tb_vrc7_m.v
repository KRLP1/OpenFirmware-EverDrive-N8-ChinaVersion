`timescale 1ns/1ps
// tb_vrc7_m.v — vrc7_fm_m.v contra vrc7_fm.v: escrituras al azar a todos los registros durante 20 000 muestras.
module tb_vrc7_m;
    reg clk = 0; always #10 clk = ~clk;
    reg rst = 1, wr = 0, tick = 0; reg [7:0] wreg = 0, wdata = 0;
    wire signed [15:0] s1, s2; wire v1, v2;
    vrc7_fm   r (.clk(clk), .rst(rst), .wr(wr), .wreg(wreg), .wdata(wdata), .tick(tick), .sample(s1), .valid(v1));
    vrc7_fm_m n (.clk(clk), .rst(rst), .wr(wr), .wreg(wreg), .wdata(wdata), .tick(tick), .sample(s2), .valid(v2));
    integer i, j, k, s = 3, mal = 0, nz = 0, t, tmax = 0;
    initial begin
        repeat (5) @(posedge clk); rst <= 0; repeat (30) @(posedge clk);
        for (i = 0; i < 20000; i = i + 1) begin
            if (i == 10000) begin rst <= 1; repeat (60) @(posedge clk); rst <= 0; repeat (30) @(posedge clk); end
            if (i == 0 || i == 10000) for (j = 0; j < 18; j = j + 1) begin
                k = $random(s); wreg <= 8'h10 + ((j / 6) << 4) + (j % 6); wdata <= (j / 6 == 1) ? (k[7:0] & 8'h2F) | 8'h10 : (j / 6 == 2) ? {k[7:4], 2'b00, k[1:0]} : k;
                wr <= 1; @(posedge clk); wr <= 0; repeat (30) @(posedge clk);
            end
            k = $random(s);
            if (k[9:0] < (i[13] ? 200 : 12)) repeat (1 + k[12:10] % 4) begin
                k = $random(s); wdata <= k[15:8];
                case (k[2:0]) 0, 1: wreg <= 8'h20 + k[6:4] % 6; 2: wreg <= 8'h10 + k[6:4] % 6; 3, 4: wreg <= 8'h30 + k[6:4] % 6; 5: wreg <= k[6:4]; 6: wreg <= {2'd0, k[21:16]};
                    7: begin wreg <= k[20] ? 8'h0F : 8'h30 + k[6:4] % 6; wdata <= k[22] ? (8'd1 << k[24:23]) : 8'd0; end endcase
                wr <= 1; @(posedge clk); wr <= 0; if (k[30]) @(posedge clk);
            end
            repeat (40) @(posedge clk);
            tick <= 1; @(posedge clk); tick <= 0; t = 0;
            while (!v2) begin @(posedge clk); t = t + 1; end
            if (t > tmax) tmax = t;
            @(posedge clk);
            if (s1 !== s2) begin mal = mal + 1; if (mal < 6) $display("muestra %0d: %0d %0d", i, s1, s2); end
            if (s1 != 0) nz = nz + 1;
        end
        $display("%s: %0d muestras distintas de %0d (%0d no nulas), %0d ciclos de clk por muestra como mucho", mal ? "FAIL" : "PASS", mal, i, nz, tmax);
        $finish;
    end
endmodule
