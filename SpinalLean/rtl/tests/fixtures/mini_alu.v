// Hand-written fixture in the style that SpinalHDL emits. This is not the Rocket ALU.
`timescale 1ns/1ps

module MiniAlu (
  input  wire [0:0]    io_dw,
  input  wire [4:0]    io_fn,
  input  wire [63:0]   io_in2,
  input  wire [63:0]   io_in1,
  output reg  [63:0]   io_out,
  output wire [63:0]   io_adder_out,
  output wire          io_cmp_out
);

  wire       [63:0]   in2_inv;
  wire       [63:0]   in1_xor_in2;
  wire       [63:0]   _zz_io_adder_out;
  wire       [63:0]   _zz_io_adder_out_1;
  wire       [0:0]    _zz_io_adder_out_2;
  wire                slt;
  wire       [63:0]   shin_r;
  wire       [5:0]    shamt;
  wire       [64:0]   _zz_shout_r;
  wire       [64:0]   _zz_shout_r_1;
  reg        [63:0]   out_1;
  wire                when_ALU_l1;

  assign _zz_io_adder_out = (io_in1 + in2_inv);
  assign _zz_io_adder_out_2 = io_fn[3];
  assign _zz_io_adder_out_1 = {63'd0, _zz_io_adder_out_2};
  assign in2_inv = (io_fn[3] ? (~ io_in2) : io_in2);
  assign in1_xor_in2 = (io_in1 ^ in2_inv);
  assign io_adder_out = (_zz_io_adder_out + _zz_io_adder_out_1);
  assign slt = ((io_in1[63] == io_in2[63]) ? io_adder_out[63] : (io_fn[1] ? io_in2[63] : io_in1[63]));
  assign io_cmp_out = (io_fn[0] ^ ((! io_fn[3]) ? (in1_xor_in2 == 64'h0) : slt));
  assign shamt = {(io_in2[5] && (io_dw == 1'b1)),io_in2[4 : 0]};
  assign shin_r = {((io_dw == 1'b1) ? io_in1[63 : 32] : {32{(io_fn[3] && io_in1[31])}}),io_in1[31 : 0]};
  assign _zz_shout_r = {(io_fn[3] && shin_r[63]),shin_r};
  assign _zz_shout_r_1 = ($signed(_zz_shout_r) >>> shamt);
  always @(*) begin
    case(io_fn)
      5'h0, 5'h0a : begin
        out_1 = io_adder_out;
      end
      5'h04 : begin
        out_1 = in1_xor_in2;
      end
      5'h05, 5'h0b : begin
        out_1 = _zz_shout_r_1[63 : 0];
      end
      5'h06 : begin
        out_1 = (io_in1 | io_in2);
      end
      5'h07 : begin
        out_1 = (io_in1 & io_in2);
      end
      default : begin
        out_1 = {63'd0, io_cmp_out};
      end
    endcase
  end

  always @(*) begin
    io_out = out_1;
    if(when_ALU_l1) begin
      io_out = {{32{out_1[31]}},out_1[31 : 0]};
    end
  end

  assign when_ALU_l1 = (io_dw == 1'b0);

endmodule
