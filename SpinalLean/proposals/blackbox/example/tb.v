// Print every row of both leaf tables in the order of BlackBox.lean main.
// A dash marks a value that the contract leaves open.
module tb;
  reg [3:0] a, b, d;
  wire [3:0] y, q;
  reg clk, rst, push, pop;
  wire full;
  integer i;
  reg f;
  reg [3:0] v;
  ExtDiv #(.WIDTH(4)) div (.a(a), .b(b), .y(y));
  ExtSlot slot (.clk(clk), .rst(rst), .push(push), .pop(pop), .d(d), .full(full), .q(q));
  task show;
    if (full) $write(" 1 %0d", q);
    else $write(" 0 -");
  endtask
  initial begin
    clk = 0;
    for (i = 0; i < 256; i = i + 1) begin
      {a, b} = i;
      #1 if (b != 0) $display("div %0d %0d %0d", a, b, y);
    end
    for (i = 0; i < 4096; i = i + 1) begin
      {f, v, rst, push, pop, d} = i;
      slot.valid = f;
      slot.data = v;
      #1 if (rst || !(push && f)) begin
        $write("slot %0d %0d %0d %0d %0d %0d :", f, v, rst, push, pop, d);
        show;
        clk = 1;
        #1 show;
        $write("\n");
        clk = 0;
        #1;
      end
    end
  end
endmodule
