// `case` shapes: several labels in one arm, repeated labels, a one-bit subject and no match.
module Cases (
  input  wire [2:0]    io_s,
  input  wire [1:0]    io_a,
  output wire [1:0]    io_many,
  output wire [1:0]    io_repeated,
  output wire [1:0]    io_bit,
  output wire [1:0]    io_chain,
  output wire [1:0]    io_child
);
  reg        [1:0]    many;
  reg        [1:0]    repeated;
  reg        [1:0]    one_bit;
  reg        [1:0]    chain;

  always @(*) begin
    case(io_s)
      3'b000, 3'b011, 3'b101 : many = io_a;
      3'b001 : many = (~ io_a);
      3'b010, 3'b110 : many = 2'b01;
      default : many = 2'b10;
    endcase
  end
  always @(*) begin
    case(io_s)
      3'b001 : repeated = io_a;
      3'b010 : repeated = 2'b11;
      3'b001 : repeated = 2'b00;
      3'b100 : repeated = (io_a + 2'b01);
      default : repeated = 2'b10;
    endcase
  end
  always @(*) begin
    case(io_s[1])
      1'b1 : one_bit = io_a;
      default : one_bit = (~ io_a);
    endcase
  end
  always @(*) begin
    chain = io_a;
    if(io_s[0]) begin
      chain = 2'b01;
    end
    if(io_s[1]) begin
      chain = {chain[0],chain[1]};
    end
    if(io_s[2]) begin
      chain[0] = io_s[0];
    end
  end
  assign io_many = many;
  assign io_repeated = repeated;
  assign io_bit = one_bit;
  assign io_chain = chain;
  CaseChild child (
    .io_s (io_s[1:0]),
    .io_a (io_a),
    .io_y (io_child)
  );
endmodule

module CaseChild (
  input  wire [1:0]    io_s,
  input  wire [1:0]    io_a,
  output wire [1:0]    io_y
);
  assign io_y = (io_a - io_s);
endmodule
