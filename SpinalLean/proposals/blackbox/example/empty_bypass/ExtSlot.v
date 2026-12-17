// Named fault. q shows the inverted input d while the buffer is empty.
// It differs from ../ExtSlot.v only where the relation leaves q open.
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
  assign q    = valid ? data : ~d;
  always @(posedge clk) begin
    if (rst) valid <= 1'b0;
    else if (push) begin
      valid <= 1'b1;
      data  <= d;
    end
    else if (pop) valid <= 1'b0;
  end
endmodule
