// Named fault. Same module, parameter and ports as ../ExtDiv.v. Rounds up.
module ExtDiv #(
  parameter WIDTH = 1
) (
  input  [WIDTH-1:0] a,
  input  [WIDTH-1:0] b,
  output [WIDTH-1:0] y
);
  assign y = a / b + ((a % b) != 0);
endmodule
