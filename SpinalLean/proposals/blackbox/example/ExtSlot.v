// Example IP. One-entry buffer. The value of q is not specified while full = 0.
module ExtSlot (
  input        clk,
  input        rst,
  input        push,
  input        pop,
  input  [3:0] d,
  output       full,
  output [3:0] q
);
  reg       valid;
  reg [3:0] data;
  assign full = valid;
  assign q    = data;
  always @(posedge clk) begin
    if (rst) valid <= 1'b0;
    else if (push) begin
      valid <= 1'b1;
      data  <= d;
    end
    else if (pop) valid <= 1'b0;
  end
endmodule
