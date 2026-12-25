`timescale 1ns/1ps
// tb_fds_m.v — snd_fds_m.v contra snd_fds.v: escrituras al azar (y con sentido) durante 300 000 ciclos de CPU.
module tb_fds_m;
    reg clk = 0, m2 = 0, rst = 1, wr = 0; reg [7:0] a = 0, d = 0;
    always #10 clk = ~clk;
    wire [5:0] o1, o2, g1, g2, l;
    snd_fds   r (.pausa(1'b0), .m2(m2), .rst(rst), .wr(wr), .a(a), .d(d), .out(o1), .lee(l), .gan(g1));
    snd_fds_m n (.clk(clk), .m2(m2), .rst(rst), .wr(wr), .a(a), .d(d), .out(o2), .gan(g2));
    integer i, mal = 0, s = 7, k, dif = 0; reg [5:0] ant = 0;
    initial begin
        for (i = 0; i < 300000; i = i + 1) begin
            #279 m2 = 1; wr = 0;
            k = $random(s);
            if (i > 20) begin
                rst = (i > 200000 && i < 200005);
                if (i < 200) begin wr = 1; if (i == 21) begin a = 8'h89; d = 8'h80; end else if (i < 87) begin a = 8'h40 + (i - 23); d = k; end else if (i == 87) begin a = 8'h87; d = 8'h80; end
                    else if (i < 120) begin a = 8'h88; d = k; end else if (i == 120) begin a = 8'h89; d = 0; end else wr = 0; end
                else if ((k & 32'h3FF) < (i[15] ? 40 : 3)) begin
                    wr = 1; d = k >> 16;
                    case (k[13:10]) 0: a = 8'h80; 1: a = 8'h82; 2: a = 8'h83; 3: a = 8'h84; 4: a = 8'h85; 5: a = 8'h86; 6: a = 8'h87; 7: a = 8'h88; 8: a = 8'h89; 9: a = 8'h8A;
                        default: a = 8'h40 | k[29:24]; endcase
                    if (a == 8'h83 && k[30]) d[7:6] = 0;
                    if (a == 8'h89 && k[30]) d[7] = 0;
                    if (a == 8'h87 && k[30]) d[7] = 0;
                    if (a == 8'h80 && k[30]) d[7:4] = 4'hC >> k[31];
                    if (a == 8'h8A && k[30]) d = d & 7;
                end
            end
            #270 if (i > 30 && (o1 !== o2 || g1 !== g2)) begin mal = mal + 1; if (mal < 6) $display("ciclo %0d: %0d %0d, ganancia %0d %0d", i, o1, o2, g1, g2); end
            if (o1 != ant) dif = dif + 1; ant = o1;
            #10 m2 = 0;
        end
        $display("%s: %0d diferencias en %0d ciclos (%0d cambios de nivel)", mal ? "FAIL" : "PASS", mal, i, dif);
        $finish;
    end
endmodule
