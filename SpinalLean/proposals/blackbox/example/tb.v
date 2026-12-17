// Print every row of both leaf tables in the order of BlackBox.lean main.
// Check the slot outputs before the edge for all 4096 rows, because the slot is
// Moore. Clock only a legal row, because an illegal edge has no specified result.
// A dash marks a value that the contract leaves open. Such a value must still not
// depend on an input at the same edge. Thus compare all pins again for all 128
// inputs in each state and print the number of inputs that change a pin.
module tb;
  reg [3:0] a, b, d;
  wire [3:0] y, q;
  reg clk, rst, push, pop;
  wire full;
  integer i, j, changed;
  reg [4:0] first;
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
      #1 $write("slot %0d %0d %0d %0d %0d %0d :", f, v, rst, push, pop, d);
      show;
      if (rst || !(push && f)) begin
        clk = 1;
        #1 show;
        clk = 0;
        #1;
      end
      $write("\n");
    end
    for (i = 0; i < 32; i = i + 1) begin
      {f, v} = i;
      slot.valid = f;
      slot.data = v;
      changed = 0;
      for (j = 0; j < 128; j = j + 1) begin
        {rst, push, pop, d} = j;
        #1 if (j == 0) first = {full, q};
        else if ({full, q} !== first) changed = changed + 1;
      end
      $display("late %0d %0d %0d", f, v, changed);
    end
  end
endmodule
