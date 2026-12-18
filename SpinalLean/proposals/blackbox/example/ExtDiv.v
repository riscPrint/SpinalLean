// Example IP. Unsigned quotient. The result for b = 0 is outside the contract.
module ExtDiv #(
  parameter WIDTH = 1
) (
  input  [WIDTH-1:0] a,
  input  [WIDTH-1:0] b,
  output [WIDTH-1:0] y
);
  assign y = a / b;
endmodule
