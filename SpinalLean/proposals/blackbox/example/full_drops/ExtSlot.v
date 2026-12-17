// Named fault. full falls while the caller pushes another word into a full slot.
// It differs from ../ExtSlot.v only before an illegal edge.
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
  assign full = valid && !(push && !rst && d != data);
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
