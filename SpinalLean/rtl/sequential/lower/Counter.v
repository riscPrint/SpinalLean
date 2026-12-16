// Generator : SpinalHDL v1.15.0    git head : 05a01af3d3345aa0afcaad8e0186dde13a359db2
// Component : Counter

`timescale 1ns/1ps

module Counter (
  input  wire          up,
  output reg  [3:0]    count,
  output wire          last,
  input  wire          clk,
  input  wire          reset
);

  wire                when_SequentialDesigns_l14;

  assign last = (up && (count == 4'b1001));
  assign when_SequentialDesigns_l14 = (count == 4'b1001);
  always @(posedge clk) begin
    if(reset) begin
      count <= 4'b0000;
    end else begin
      if(up) begin
        count <= (count + 4'b0001);
        if(when_SequentialDesigns_l14) begin
          count <= 4'b0000;
        end
      end
    end
  end


endmodule
