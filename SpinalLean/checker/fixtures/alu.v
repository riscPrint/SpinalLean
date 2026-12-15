// Hand-written fixture. This is not Rocket RTL.
module FixtureAlu (
  input  wire [63:0] io_in1,
  input  wire [63:0] io_in2,
  input  wire [4:0]  io_fn,
  input  wire        io_dw,
  output wire [63:0] io_out,
  output wire [63:0] io_adder
);
  wire [63:0] sum;
  wire [63:0] word;
  assign sum = io_in1 + io_in2;
  assign word = {{32{sum[31]}}, sum[31:0]};
  assign io_adder = sum;
  assign io_out = (io_fn == 5'd0) ? (io_dw ? sum : word) : io_in1;
endmodule
