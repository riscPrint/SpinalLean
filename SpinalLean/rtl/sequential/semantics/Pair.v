module Pair(input clk, input [1:0] d, output reg [2:0] a, output reg [2:0] b);
  always @(posedge clk) begin
    a <= {b[0], d[0], d[1]};
    b <= a;
  end
endmodule
