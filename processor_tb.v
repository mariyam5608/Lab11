`timescale 1ns/1ps
module processor_tb;
    reg clk = 0, rst = 1;
    reg [15:0] sw = 0;
    wire [15:0] led;
    TopLevelProcessor dut (.clk(clk), .rst(rst), .sw(sw), .led(led));
    always #5 clk = ~clk;
    initial begin
        #22   rst = 0;
        #50   sw = 16'd5;      // must be nonzero or the CPU polls forever
        #5000 $finish;
    end
    initial $monitor("t=%0t led=%0d", $time, led);
endmodule