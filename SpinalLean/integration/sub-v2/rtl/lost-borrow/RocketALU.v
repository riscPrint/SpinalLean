// Generator : SpinalHDL v1.15.0    git head : 05a01af3d3345aa0afcaad8e0186dde13a359db2
// Component : RocketALU

`timescale 1ns/1ps

module RocketALU (
  input  wire [0:0]    io_dw,
  input  wire [4:0]    io_fn,
  input  wire [63:0]   io_in2,
  input  wire [63:0]   io_in1,
  output reg  [63:0]   io_out,
  output wire [63:0]   io_adder_out,
  output wire          io_cmp_out
);

  wire       [63:0]   _zz_io_adder_out;
  wire       [63:0]   _zz_io_adder_out_1;
  wire       [0:0]    _zz_io_adder_out_2;
  wire       [0:0]    _zz_shin_64;
  wire       [58:0]   _zz_shin_65;
  wire       [0:0]    _zz_shin_66;
  wire       [47:0]   _zz_shin_67;
  wire       [0:0]    _zz_shin_68;
  wire       [36:0]   _zz_shin_69;
  wire       [0:0]    _zz_shin_70;
  wire       [25:0]   _zz_shin_71;
  wire       [0:0]    _zz_shin_72;
  wire       [14:0]   _zz_shin_73;
  wire       [0:0]    _zz_shin_74;
  wire       [3:0]    _zz_shin_75;
  wire       [64:0]   _zz_shout_r;
  wire       [64:0]   _zz_shout_r_1;
  wire       [64:0]   _zz_shout_r_2;
  wire                _zz_shout_l;
  wire       [0:0]    _zz_shout_l_1;
  wire       [54:0]   _zz_shout_l_2;
  wire                _zz_shout_l_3;
  wire       [0:0]    _zz_shout_l_4;
  wire       [43:0]   _zz_shout_l_5;
  wire                _zz_shout_l_6;
  wire       [0:0]    _zz_shout_l_7;
  wire       [32:0]   _zz_shout_l_8;
  wire                _zz_shout_l_9;
  wire       [0:0]    _zz_shout_l_10;
  wire       [21:0]   _zz_shout_l_11;
  wire                _zz_shout_l_12;
  wire       [0:0]    _zz_shout_l_13;
  wire       [10:0]   _zz_shout_l_14;
  wire                _zz_shout_l_15;
  wire                _zz_shout_l_16;
  wire       [4:0]    _zz_logic_1;
  wire       [4:0]    _zz_logic_1_1;
  wire       [4:0]    _zz_logic_1_2;
  wire       [4:0]    _zz_logic_1_3;
  wire       [63:0]   _zz_shift_logic;
  wire       [0:0]    _zz_shift_logic_1;
  wire                _zz_tz_in_2;
  wire       [0:0]    _zz_tz_in_3;
  wire       [59:0]   _zz_tz_in_4;
  wire                _zz_tz_in_5;
  wire       [0:0]    _zz_tz_in_6;
  wire       [48:0]   _zz_tz_in_7;
  wire                _zz_tz_in_8;
  wire       [0:0]    _zz_tz_in_9;
  wire       [37:0]   _zz_tz_in_10;
  wire                _zz_tz_in_11;
  wire       [0:0]    _zz_tz_in_12;
  wire       [26:0]   _zz_tz_in_13;
  wire                _zz_tz_in_14;
  wire       [0:0]    _zz_tz_in_15;
  wire       [15:0]   _zz_tz_in_16;
  wire                _zz_tz_in_17;
  wire       [0:0]    _zz_tz_in_18;
  wire       [4:0]    _zz_tz_in_19;
  wire       [63:0]   _zz_tz_in_20;
  wire       [32:0]   _zz_tz_in_21;
  wire       [63:0]   _zz_tz_in_22;
  wire       [32:0]   _zz_tz_in_23;
  wire                _zz_tz_in_24;
  wire       [0:0]    _zz_tz_in_25;
  wire       [24:0]   _zz_tz_in_26;
  wire                _zz_tz_in_27;
  wire       [0:0]    _zz_tz_in_28;
  wire       [13:0]   _zz_tz_in_29;
  wire                _zz_tz_in_30;
  wire       [0:0]    _zz_tz_in_31;
  wire       [2:0]    _zz_tz_in_32;
  wire       [64:0]   _zz_popc_in_1;
  wire       [64:0]   _zz_popc_in_2;
  wire       [31:0]   _zz_popc_in_3;
  wire       [64:0]   _zz_popc_in_4;
  wire       [64:0]   _zz_popc_in_5;
  wire       [64:0]   _zz_popc_in_6;
  wire       [6:0]    _zz_count_8;
  wire       [6:0]    _zz_count_9;
  wire       [6:0]    _zz_count_10;
  wire       [6:0]    _zz_count_11;
  reg        [6:0]    _zz_count_12;
  wire       [2:0]    _zz_count_13;
  reg        [6:0]    _zz_count_14;
  wire       [2:0]    _zz_count_15;
  wire       [6:0]    _zz_count_16;
  reg        [6:0]    _zz_count_17;
  wire       [2:0]    _zz_count_18;
  reg        [6:0]    _zz_count_19;
  wire       [2:0]    _zz_count_20;
  wire       [6:0]    _zz_count_21;
  wire       [6:0]    _zz_count_22;
  reg        [6:0]    _zz_count_23;
  wire       [2:0]    _zz_count_24;
  reg        [6:0]    _zz_count_25;
  wire       [2:0]    _zz_count_26;
  wire       [6:0]    _zz_count_27;
  reg        [6:0]    _zz_count_28;
  wire       [2:0]    _zz_count_29;
  reg        [6:0]    _zz_count_30;
  wire       [2:0]    _zz_count_31;
  wire       [6:0]    _zz_count_32;
  wire       [6:0]    _zz_count_33;
  wire       [6:0]    _zz_count_34;
  reg        [6:0]    _zz_count_35;
  wire       [2:0]    _zz_count_36;
  reg        [6:0]    _zz_count_37;
  wire       [2:0]    _zz_count_38;
  wire       [6:0]    _zz_count_39;
  reg        [6:0]    _zz_count_40;
  wire       [2:0]    _zz_count_41;
  reg        [6:0]    _zz_count_42;
  wire       [2:0]    _zz_count_43;
  wire       [6:0]    _zz_count_44;
  wire       [6:0]    _zz_count_45;
  reg        [6:0]    _zz_count_46;
  wire       [2:0]    _zz_count_47;
  reg        [6:0]    _zz_count_48;
  wire       [2:0]    _zz_count_49;
  wire       [6:0]    _zz_count_50;
  reg        [6:0]    _zz_count_51;
  wire       [2:0]    _zz_count_52;
  reg        [6:0]    _zz_count_53;
  wire       [2:0]    _zz_count_54;
  wire       [6:0]    _zz_count_55;
  wire       [6:0]    _zz_count_56;
  wire       [6:0]    _zz_count_57;
  reg        [6:0]    _zz_count_58;
  wire       [2:0]    _zz_count_59;
  reg        [6:0]    _zz_count_60;
  wire       [2:0]    _zz_count_61;
  wire       [6:0]    _zz_count_62;
  reg        [6:0]    _zz_count_63;
  wire       [2:0]    _zz_count_64;
  reg        [6:0]    _zz_count_65;
  wire       [2:0]    _zz_count_66;
  wire       [6:0]    _zz_count_67;
  reg        [6:0]    _zz_count_68;
  wire       [2:0]    _zz_count_69;
  reg        [6:0]    _zz_count_70;
  wire       [2:0]    _zz_count_71;
  wire       [0:0]    _zz_count_72;
  wire       [7:0]    _zz_orcb;
  wire                _zz_orcb_1;
  wire       [7:0]    _zz_orcb_2;
  wire       [7:0]    _zz_orcb_3;
  wire       [7:0]    _zz_orcb_4;
  wire       [7:0]    _zz_orcb_5;
  wire       [63:0]   _zz_unary_1;
  wire       [15:0]   _zz_unary_2;
  wire       [55:0]   _zz_unary_3;
  wire       [7:0]    _zz_unary_4;
  wire       [47:0]   _zz_unary_5;
  wire       [15:0]   _zz_unary_6;
  wire       [63:0]   _zz_unary_7;
  wire       [6:0]    _zz_rot_shamt;
  wire       [0:0]    _zz_rotin;
  wire       [53:0]   _zz_rotin_1;
  wire       [0:0]    _zz_rotin_2;
  wire       [42:0]   _zz_rotin_3;
  wire       [0:0]    _zz_rotin_4;
  wire       [31:0]   _zz_rotin_5;
  wire       [0:0]    _zz_rotin_6;
  wire       [20:0]   _zz_rotin_7;
  wire       [0:0]    _zz_rotin_8;
  wire       [9:0]    _zz_rotin_9;
  wire       [63:0]   _zz_rotout_r;
  wire                _zz_rotout_l;
  wire       [0:0]    _zz_rotout_l_1;
  wire       [54:0]   _zz_rotout_l_2;
  wire                _zz_rotout_l_3;
  wire       [0:0]    _zz_rotout_l_4;
  wire       [43:0]   _zz_rotout_l_5;
  wire                _zz_rotout_l_6;
  wire       [0:0]    _zz_rotout_l_7;
  wire       [32:0]   _zz_rotout_l_8;
  wire                _zz_rotout_l_9;
  wire       [0:0]    _zz_rotout_l_10;
  wire       [21:0]   _zz_rotout_l_11;
  wire                _zz_rotout_l_12;
  wire       [0:0]    _zz_rotout_l_13;
  wire       [10:0]   _zz_rotout_l_14;
  wire                _zz_rotout_l_15;
  wire                _zz_rotout_l_16;
  wire       [4:0]    _zz_out_1;
  wire                _zz_out_1_1;
  wire       [63:0]   _zz_out_1_2;
  wire       [63:0]   in2_inv;
  wire       [63:0]   in1_xor_in2;
  wire       [63:0]   in1_and_in2;
  wire                slt;
  wire       [5:0]    shamt;
  wire       [63:0]   shin_r;
  wire                _zz_shin;
  wire                _zz_shin_1;
  wire                _zz_shin_2;
  wire                _zz_shin_3;
  wire                _zz_shin_4;
  wire                _zz_shin_5;
  wire                _zz_shin_6;
  wire                _zz_shin_7;
  wire                _zz_shin_8;
  wire                _zz_shin_9;
  wire                _zz_shin_10;
  wire                _zz_shin_11;
  wire                _zz_shin_12;
  wire                _zz_shin_13;
  wire                _zz_shin_14;
  wire                _zz_shin_15;
  wire                _zz_shin_16;
  wire                _zz_shin_17;
  wire                _zz_shin_18;
  wire                _zz_shin_19;
  wire                _zz_shin_20;
  wire                _zz_shin_21;
  wire                _zz_shin_22;
  wire                _zz_shin_23;
  wire                _zz_shin_24;
  wire                _zz_shin_25;
  wire                _zz_shin_26;
  wire                _zz_shin_27;
  wire                _zz_shin_28;
  wire                _zz_shin_29;
  wire                _zz_shin_30;
  wire                _zz_shin_31;
  wire                _zz_shin_32;
  wire                _zz_shin_33;
  wire                _zz_shin_34;
  wire                _zz_shin_35;
  wire                _zz_shin_36;
  wire                _zz_shin_37;
  wire                _zz_shin_38;
  wire                _zz_shin_39;
  wire                _zz_shin_40;
  wire                _zz_shin_41;
  wire                _zz_shin_42;
  wire                _zz_shin_43;
  wire                _zz_shin_44;
  wire                _zz_shin_45;
  wire                _zz_shin_46;
  wire                _zz_shin_47;
  wire                _zz_shin_48;
  wire                _zz_shin_49;
  wire                _zz_shin_50;
  wire                _zz_shin_51;
  wire                _zz_shin_52;
  wire                _zz_shin_53;
  wire                _zz_shin_54;
  wire                _zz_shin_55;
  wire                _zz_shin_56;
  wire                _zz_shin_57;
  wire                _zz_shin_58;
  wire                _zz_shin_59;
  wire                _zz_shin_60;
  wire                _zz_shin_61;
  wire                _zz_shin_62;
  wire                _zz_shin_63;
  wire       [63:0]   shin;
  wire       [63:0]   shout_r;
  wire       [63:0]   shout_l;
  wire       [63:0]   zero;
  wire       [63:0]   shout;
  wire                in2_not_zero;
  wire       [63:0]   logic_1;
  wire       [63:0]   bext_mask;
  wire       [63:0]   shift_logic;
  wire       [1:0]    _zz_tz_in;
  wire       [31:0]   _zz_tz_in_1;
  wire       [63:0]   tz_in;
  wire       [64:0]   _zz_popc_in;
  wire       [63:0]   popc_in;
  wire       [6:0]    _zz_count;
  wire       [6:0]    _zz_count_1;
  wire       [6:0]    _zz_count_2;
  wire       [6:0]    _zz_count_3;
  wire       [6:0]    _zz_count_4;
  wire       [6:0]    _zz_count_5;
  wire       [6:0]    _zz_count_6;
  wire       [6:0]    _zz_count_7;
  wire       [6:0]    count;
  wire       [7:0]    in1_bytes_0;
  wire       [7:0]    in1_bytes_1;
  wire       [7:0]    in1_bytes_2;
  wire       [7:0]    in1_bytes_3;
  wire       [7:0]    in1_bytes_4;
  wire       [7:0]    in1_bytes_5;
  wire       [7:0]    in1_bytes_6;
  wire       [7:0]    in1_bytes_7;
  wire       [63:0]   orcb;
  wire       [63:0]   rev8;
  wire       [11:0]   _zz_unary;
  wire       [63:0]   unary;
  wire       [63:0]   maxmin_out;
  wire       [6:0]    rot_shamt;
  wire       [63:0]   rotin;
  wire       [63:0]   rotout_r;
  wire       [63:0]   rotout_l;
  wire       [63:0]   rotout;
  wire       [63:0]   out_1;
  wire                when_ALU_l179;

  assign _zz_io_adder_out = (io_in1 + in2_inv);
  assign _zz_io_adder_out_2 = io_fn[3];
  assign _zz_io_adder_out_1 = {63'd0, _zz_io_adder_out_2};
  assign _zz_shout_r = _zz_shout_r_1;
  assign _zz_shout_r_1 = ($signed(_zz_shout_r_2) >>> shamt);
  assign _zz_shout_r_2 = {(io_fn[3] && shin[63]),shin};
  assign _zz_shift_logic_1 = (((5'h0c <= io_fn) && (io_fn <= 5'h0f)) && slt);
  assign _zz_shift_logic = {63'd0, _zz_shift_logic_1};
  assign _zz_tz_in_21 = {1'b1,io_in1[31 : 0]};
  assign _zz_tz_in_20 = {31'd0, _zz_tz_in_21};
  assign _zz_tz_in_23 = {1'b1,{_zz_tz_in_1[0],{_zz_tz_in_1[1],{_zz_tz_in_1[2],{_zz_tz_in_1[3],{_zz_tz_in_1[4],{_zz_tz_in_24,{_zz_tz_in_25,_zz_tz_in_26}}}}}}}};
  assign _zz_tz_in_22 = {31'd0, _zz_tz_in_23};
  assign _zz_popc_in_1 = (io_in2[1] ? ((io_dw == 1'b0) ? _zz_popc_in_2 : _zz_popc_in_4) : _zz_popc_in_5);
  assign _zz_popc_in_3 = io_in1[31 : 0];
  assign _zz_popc_in_2 = {33'd0, _zz_popc_in_3};
  assign _zz_popc_in_4 = {1'd0, io_in1};
  assign _zz_popc_in_5 = ((_zz_popc_in & (~ _zz_popc_in_6)) - 65'h00000000000000001);
  assign _zz_popc_in_6 = (_zz_popc_in - 65'h00000000000000001);
  assign _zz_count_8 = (_zz_count_9 + _zz_count_32);
  assign _zz_count_9 = (_zz_count_10 + _zz_count_21);
  assign _zz_count_10 = (_zz_count_11 + _zz_count_16);
  assign _zz_count_11 = (_zz_count_12 + _zz_count_14);
  assign _zz_count_16 = (_zz_count_17 + _zz_count_19);
  assign _zz_count_21 = (_zz_count_22 + _zz_count_27);
  assign _zz_count_22 = (_zz_count_23 + _zz_count_25);
  assign _zz_count_27 = (_zz_count_28 + _zz_count_30);
  assign _zz_count_32 = (_zz_count_33 + _zz_count_44);
  assign _zz_count_33 = (_zz_count_34 + _zz_count_39);
  assign _zz_count_34 = (_zz_count_35 + _zz_count_37);
  assign _zz_count_39 = (_zz_count_40 + _zz_count_42);
  assign _zz_count_44 = (_zz_count_45 + _zz_count_50);
  assign _zz_count_45 = (_zz_count_46 + _zz_count_48);
  assign _zz_count_50 = (_zz_count_51 + _zz_count_53);
  assign _zz_count_55 = (_zz_count_56 + _zz_count_67);
  assign _zz_count_56 = (_zz_count_57 + _zz_count_62);
  assign _zz_count_57 = (_zz_count_58 + _zz_count_60);
  assign _zz_count_62 = (_zz_count_63 + _zz_count_65);
  assign _zz_count_67 = (_zz_count_68 + _zz_count_70);
  assign _zz_count_72 = popc_in[63];
  assign _zz_count_71 = {2'd0, _zz_count_72};
  assign _zz_unary_2 = io_in1[15 : 0];
  assign _zz_unary_1 = {48'd0, _zz_unary_2};
  assign _zz_unary_7 = {57'd0, count};
  assign _zz_rot_shamt = {1'd0, shamt};
  assign _zz_rotout_r = (rotin >>> rot_shamt);
  assign _zz_count_13 = {popc_in[2],{popc_in[1],popc_in[0]}};
  assign _zz_count_15 = {popc_in[5],{popc_in[4],popc_in[3]}};
  assign _zz_count_18 = {popc_in[8],{popc_in[7],popc_in[6]}};
  assign _zz_count_20 = {popc_in[11],{popc_in[10],popc_in[9]}};
  assign _zz_count_24 = {popc_in[14],{popc_in[13],popc_in[12]}};
  assign _zz_count_26 = {popc_in[17],{popc_in[16],popc_in[15]}};
  assign _zz_count_29 = {popc_in[20],{popc_in[19],popc_in[18]}};
  assign _zz_count_31 = {popc_in[23],{popc_in[22],popc_in[21]}};
  assign _zz_count_36 = {popc_in[26],{popc_in[25],popc_in[24]}};
  assign _zz_count_38 = {popc_in[29],{popc_in[28],popc_in[27]}};
  assign _zz_count_41 = {popc_in[32],{popc_in[31],popc_in[30]}};
  assign _zz_count_43 = {popc_in[35],{popc_in[34],popc_in[33]}};
  assign _zz_count_47 = {popc_in[38],{popc_in[37],popc_in[36]}};
  assign _zz_count_49 = {popc_in[41],{popc_in[40],popc_in[39]}};
  assign _zz_count_52 = {popc_in[44],{popc_in[43],popc_in[42]}};
  assign _zz_count_54 = {popc_in[47],{popc_in[46],popc_in[45]}};
  assign _zz_count_59 = {popc_in[50],{popc_in[49],popc_in[48]}};
  assign _zz_count_61 = {popc_in[53],{popc_in[52],popc_in[51]}};
  assign _zz_count_64 = {popc_in[56],{popc_in[55],popc_in[54]}};
  assign _zz_count_66 = {popc_in[59],{popc_in[58],popc_in[57]}};
  assign _zz_count_69 = {popc_in[62],{popc_in[61],popc_in[60]}};
  assign _zz_shin_64 = _zz_shin_4;
  assign _zz_shin_65 = {_zz_shin_5,{_zz_shin_6,{_zz_shin_7,{_zz_shin_8,{_zz_shin_9,{_zz_shin_10,{_zz_shin_11,{_zz_shin_12,{_zz_shin_13,{_zz_shin_14,{_zz_shin_66,_zz_shin_67}}}}}}}}}}};
  assign _zz_shin_66 = _zz_shin_15;
  assign _zz_shin_67 = {_zz_shin_16,{_zz_shin_17,{_zz_shin_18,{_zz_shin_19,{_zz_shin_20,{_zz_shin_21,{_zz_shin_22,{_zz_shin_23,{_zz_shin_24,{_zz_shin_25,{_zz_shin_68,_zz_shin_69}}}}}}}}}}};
  assign _zz_shin_68 = _zz_shin_26;
  assign _zz_shin_69 = {_zz_shin_27,{_zz_shin_28,{_zz_shin_29,{_zz_shin_30,{_zz_shin_31,{_zz_shin_32,{_zz_shin_33,{_zz_shin_34,{_zz_shin_35,{_zz_shin_36,{_zz_shin_70,_zz_shin_71}}}}}}}}}}};
  assign _zz_shin_70 = _zz_shin_37;
  assign _zz_shin_71 = {_zz_shin_38,{_zz_shin_39,{_zz_shin_40,{_zz_shin_41,{_zz_shin_42,{_zz_shin_43,{_zz_shin_44,{_zz_shin_45,{_zz_shin_46,{_zz_shin_47,{_zz_shin_72,_zz_shin_73}}}}}}}}}}};
  assign _zz_shin_72 = _zz_shin_48;
  assign _zz_shin_73 = {_zz_shin_49,{_zz_shin_50,{_zz_shin_51,{_zz_shin_52,{_zz_shin_53,{_zz_shin_54,{_zz_shin_55,{_zz_shin_56,{_zz_shin_57,{_zz_shin_58,{_zz_shin_74,_zz_shin_75}}}}}}}}}}};
  assign _zz_shin_74 = _zz_shin_59;
  assign _zz_shin_75 = {_zz_shin_60,{_zz_shin_61,{_zz_shin_62,_zz_shin_63}}};
  assign _zz_shout_l = shout_r[7];
  assign _zz_shout_l_1 = shout_r[8];
  assign _zz_shout_l_2 = {shout_r[9],{shout_r[10],{shout_r[11],{shout_r[12],{shout_r[13],{shout_r[14],{shout_r[15],{shout_r[16],{shout_r[17],{_zz_shout_l_3,{_zz_shout_l_4,_zz_shout_l_5}}}}}}}}}}};
  assign _zz_shout_l_3 = shout_r[18];
  assign _zz_shout_l_4 = shout_r[19];
  assign _zz_shout_l_5 = {shout_r[20],{shout_r[21],{shout_r[22],{shout_r[23],{shout_r[24],{shout_r[25],{shout_r[26],{shout_r[27],{shout_r[28],{_zz_shout_l_6,{_zz_shout_l_7,_zz_shout_l_8}}}}}}}}}}};
  assign _zz_shout_l_6 = shout_r[29];
  assign _zz_shout_l_7 = shout_r[30];
  assign _zz_shout_l_8 = {shout_r[31],{shout_r[32],{shout_r[33],{shout_r[34],{shout_r[35],{shout_r[36],{shout_r[37],{shout_r[38],{shout_r[39],{_zz_shout_l_9,{_zz_shout_l_10,_zz_shout_l_11}}}}}}}}}}};
  assign _zz_shout_l_9 = shout_r[40];
  assign _zz_shout_l_10 = shout_r[41];
  assign _zz_shout_l_11 = {shout_r[42],{shout_r[43],{shout_r[44],{shout_r[45],{shout_r[46],{shout_r[47],{shout_r[48],{shout_r[49],{shout_r[50],{_zz_shout_l_12,{_zz_shout_l_13,_zz_shout_l_14}}}}}}}}}}};
  assign _zz_shout_l_12 = shout_r[51];
  assign _zz_shout_l_13 = shout_r[52];
  assign _zz_shout_l_14 = {shout_r[53],{shout_r[54],{shout_r[55],{shout_r[56],{shout_r[57],{shout_r[58],{shout_r[59],{shout_r[60],{shout_r[61],{_zz_shout_l_15,_zz_shout_l_16}}}}}}}}}};
  assign _zz_shout_l_15 = shout_r[62];
  assign _zz_shout_l_16 = shout_r[63];
  assign _zz_logic_1 = 5'h04;
  assign _zz_logic_1_1 = 5'h06;
  assign _zz_logic_1_2 = 5'h06;
  assign _zz_logic_1_3 = 5'h07;
  assign _zz_tz_in_24 = _zz_tz_in_1[5];
  assign _zz_tz_in_25 = _zz_tz_in_1[6];
  assign _zz_tz_in_26 = {_zz_tz_in_1[7],{_zz_tz_in_1[8],{_zz_tz_in_1[9],{_zz_tz_in_1[10],{_zz_tz_in_1[11],{_zz_tz_in_1[12],{_zz_tz_in_1[13],{_zz_tz_in_1[14],{_zz_tz_in_1[15],{_zz_tz_in_27,{_zz_tz_in_28,_zz_tz_in_29}}}}}}}}}}};
  assign _zz_tz_in_27 = _zz_tz_in_1[16];
  assign _zz_tz_in_28 = _zz_tz_in_1[17];
  assign _zz_tz_in_29 = {_zz_tz_in_1[18],{_zz_tz_in_1[19],{_zz_tz_in_1[20],{_zz_tz_in_1[21],{_zz_tz_in_1[22],{_zz_tz_in_1[23],{_zz_tz_in_1[24],{_zz_tz_in_1[25],{_zz_tz_in_1[26],{_zz_tz_in_30,{_zz_tz_in_31,_zz_tz_in_32}}}}}}}}}}};
  assign _zz_tz_in_30 = _zz_tz_in_1[27];
  assign _zz_tz_in_31 = _zz_tz_in_1[28];
  assign _zz_tz_in_32 = {_zz_tz_in_1[29],{_zz_tz_in_1[30],_zz_tz_in_1[31]}};
  assign _zz_tz_in_2 = io_in1[2];
  assign _zz_tz_in_3 = io_in1[3];
  assign _zz_tz_in_4 = {io_in1[4],{io_in1[5],{io_in1[6],{io_in1[7],{io_in1[8],{io_in1[9],{io_in1[10],{io_in1[11],{io_in1[12],{_zz_tz_in_5,{_zz_tz_in_6,_zz_tz_in_7}}}}}}}}}}};
  assign _zz_tz_in_5 = io_in1[13];
  assign _zz_tz_in_6 = io_in1[14];
  assign _zz_tz_in_7 = {io_in1[15],{io_in1[16],{io_in1[17],{io_in1[18],{io_in1[19],{io_in1[20],{io_in1[21],{io_in1[22],{io_in1[23],{_zz_tz_in_8,{_zz_tz_in_9,_zz_tz_in_10}}}}}}}}}}};
  assign _zz_tz_in_8 = io_in1[24];
  assign _zz_tz_in_9 = io_in1[25];
  assign _zz_tz_in_10 = {io_in1[26],{io_in1[27],{io_in1[28],{io_in1[29],{io_in1[30],{io_in1[31],{io_in1[32],{io_in1[33],{io_in1[34],{_zz_tz_in_11,{_zz_tz_in_12,_zz_tz_in_13}}}}}}}}}}};
  assign _zz_tz_in_11 = io_in1[35];
  assign _zz_tz_in_12 = io_in1[36];
  assign _zz_tz_in_13 = {io_in1[37],{io_in1[38],{io_in1[39],{io_in1[40],{io_in1[41],{io_in1[42],{io_in1[43],{io_in1[44],{io_in1[45],{_zz_tz_in_14,{_zz_tz_in_15,_zz_tz_in_16}}}}}}}}}}};
  assign _zz_tz_in_14 = io_in1[46];
  assign _zz_tz_in_15 = io_in1[47];
  assign _zz_tz_in_16 = {io_in1[48],{io_in1[49],{io_in1[50],{io_in1[51],{io_in1[52],{io_in1[53],{io_in1[54],{io_in1[55],{io_in1[56],{_zz_tz_in_17,{_zz_tz_in_18,_zz_tz_in_19}}}}}}}}}}};
  assign _zz_tz_in_17 = io_in1[57];
  assign _zz_tz_in_18 = io_in1[58];
  assign _zz_tz_in_19 = {io_in1[59],{io_in1[60],{io_in1[61],{io_in1[62],io_in1[63]}}}};
  assign _zz_orcb = 8'h0;
  assign _zz_orcb_1 = (in1_bytes_4 != 8'h0);
  assign _zz_orcb_2 = {8{(in1_bytes_3 != 8'h0)}};
  assign _zz_orcb_3 = {8{(in1_bytes_2 != 8'h0)}};
  assign _zz_orcb_4 = {8{(in1_bytes_1 != 8'h0)}};
  assign _zz_orcb_5 = {8{(in1_bytes_0 != 8'h0)}};
  assign _zz_unary_3 = {56{io_in1[7]}};
  assign _zz_unary_4 = io_in1[7 : 0];
  assign _zz_unary_5 = {48{io_in1[15]}};
  assign _zz_unary_6 = io_in1[15 : 0];
  assign _zz_rotin = _zz_shin_9;
  assign _zz_rotin_1 = {_zz_shin_10,{_zz_shin_11,{_zz_shin_12,{_zz_shin_13,{_zz_shin_14,{_zz_shin_15,{_zz_shin_16,{_zz_shin_17,{_zz_shin_18,{_zz_shin_19,{_zz_rotin_2,_zz_rotin_3}}}}}}}}}}};
  assign _zz_rotin_2 = _zz_shin_20;
  assign _zz_rotin_3 = {_zz_shin_21,{_zz_shin_22,{_zz_shin_23,{_zz_shin_24,{_zz_shin_25,{_zz_shin_26,{_zz_shin_27,{_zz_shin_28,{_zz_shin_29,{_zz_shin_30,{_zz_rotin_4,_zz_rotin_5}}}}}}}}}}};
  assign _zz_rotin_4 = _zz_shin_31;
  assign _zz_rotin_5 = {_zz_shin_32,{_zz_shin_33,{_zz_shin_34,{_zz_shin_35,{_zz_shin_36,{_zz_shin_37,{_zz_shin_38,{_zz_shin_39,{_zz_shin_40,{_zz_shin_41,{_zz_rotin_6,_zz_rotin_7}}}}}}}}}}};
  assign _zz_rotin_6 = _zz_shin_42;
  assign _zz_rotin_7 = {_zz_shin_43,{_zz_shin_44,{_zz_shin_45,{_zz_shin_46,{_zz_shin_47,{_zz_shin_48,{_zz_shin_49,{_zz_shin_50,{_zz_shin_51,{_zz_shin_52,{_zz_rotin_8,_zz_rotin_9}}}}}}}}}}};
  assign _zz_rotin_8 = _zz_shin_53;
  assign _zz_rotin_9 = {_zz_shin_54,{_zz_shin_55,{_zz_shin_56,{_zz_shin_57,{_zz_shin_58,{_zz_shin_59,{_zz_shin_60,{_zz_shin_61,{_zz_shin_62,_zz_shin_63}}}}}}}}};
  assign _zz_rotout_l = rotout_r[7];
  assign _zz_rotout_l_1 = rotout_r[8];
  assign _zz_rotout_l_2 = {rotout_r[9],{rotout_r[10],{rotout_r[11],{rotout_r[12],{rotout_r[13],{rotout_r[14],{rotout_r[15],{rotout_r[16],{rotout_r[17],{_zz_rotout_l_3,{_zz_rotout_l_4,_zz_rotout_l_5}}}}}}}}}}};
  assign _zz_rotout_l_3 = rotout_r[18];
  assign _zz_rotout_l_4 = rotout_r[19];
  assign _zz_rotout_l_5 = {rotout_r[20],{rotout_r[21],{rotout_r[22],{rotout_r[23],{rotout_r[24],{rotout_r[25],{rotout_r[26],{rotout_r[27],{rotout_r[28],{_zz_rotout_l_6,{_zz_rotout_l_7,_zz_rotout_l_8}}}}}}}}}}};
  assign _zz_rotout_l_6 = rotout_r[29];
  assign _zz_rotout_l_7 = rotout_r[30];
  assign _zz_rotout_l_8 = {rotout_r[31],{rotout_r[32],{rotout_r[33],{rotout_r[34],{rotout_r[35],{rotout_r[36],{rotout_r[37],{rotout_r[38],{rotout_r[39],{_zz_rotout_l_9,{_zz_rotout_l_10,_zz_rotout_l_11}}}}}}}}}}};
  assign _zz_rotout_l_9 = rotout_r[40];
  assign _zz_rotout_l_10 = rotout_r[41];
  assign _zz_rotout_l_11 = {rotout_r[42],{rotout_r[43],{rotout_r[44],{rotout_r[45],{rotout_r[46],{rotout_r[47],{rotout_r[48],{rotout_r[49],{rotout_r[50],{_zz_rotout_l_12,{_zz_rotout_l_13,_zz_rotout_l_14}}}}}}}}}}};
  assign _zz_rotout_l_12 = rotout_r[51];
  assign _zz_rotout_l_13 = rotout_r[52];
  assign _zz_rotout_l_14 = {rotout_r[53],{rotout_r[54],{rotout_r[55],{rotout_r[56],{rotout_r[57],{rotout_r[58],{rotout_r[59],{rotout_r[60],{rotout_r[61],{_zz_rotout_l_15,_zz_rotout_l_16}}}}}}}}}};
  assign _zz_rotout_l_15 = rotout_r[62];
  assign _zz_rotout_l_16 = rotout_r[63];
  assign _zz_out_1 = 5'h1f;
  assign _zz_out_1_1 = (5'h11 == io_fn);
  assign _zz_out_1_2 = ((5'h12 == io_fn) ? rotout : shift_logic);
  always @(*) begin
    case(_zz_count_13)
      3'b000 : _zz_count_12 = _zz_count;
      3'b001 : _zz_count_12 = _zz_count_1;
      3'b010 : _zz_count_12 = _zz_count_2;
      3'b011 : _zz_count_12 = _zz_count_3;
      3'b100 : _zz_count_12 = _zz_count_4;
      3'b101 : _zz_count_12 = _zz_count_5;
      3'b110 : _zz_count_12 = _zz_count_6;
      default : _zz_count_12 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_15)
      3'b000 : _zz_count_14 = _zz_count;
      3'b001 : _zz_count_14 = _zz_count_1;
      3'b010 : _zz_count_14 = _zz_count_2;
      3'b011 : _zz_count_14 = _zz_count_3;
      3'b100 : _zz_count_14 = _zz_count_4;
      3'b101 : _zz_count_14 = _zz_count_5;
      3'b110 : _zz_count_14 = _zz_count_6;
      default : _zz_count_14 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_18)
      3'b000 : _zz_count_17 = _zz_count;
      3'b001 : _zz_count_17 = _zz_count_1;
      3'b010 : _zz_count_17 = _zz_count_2;
      3'b011 : _zz_count_17 = _zz_count_3;
      3'b100 : _zz_count_17 = _zz_count_4;
      3'b101 : _zz_count_17 = _zz_count_5;
      3'b110 : _zz_count_17 = _zz_count_6;
      default : _zz_count_17 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_20)
      3'b000 : _zz_count_19 = _zz_count;
      3'b001 : _zz_count_19 = _zz_count_1;
      3'b010 : _zz_count_19 = _zz_count_2;
      3'b011 : _zz_count_19 = _zz_count_3;
      3'b100 : _zz_count_19 = _zz_count_4;
      3'b101 : _zz_count_19 = _zz_count_5;
      3'b110 : _zz_count_19 = _zz_count_6;
      default : _zz_count_19 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_24)
      3'b000 : _zz_count_23 = _zz_count;
      3'b001 : _zz_count_23 = _zz_count_1;
      3'b010 : _zz_count_23 = _zz_count_2;
      3'b011 : _zz_count_23 = _zz_count_3;
      3'b100 : _zz_count_23 = _zz_count_4;
      3'b101 : _zz_count_23 = _zz_count_5;
      3'b110 : _zz_count_23 = _zz_count_6;
      default : _zz_count_23 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_26)
      3'b000 : _zz_count_25 = _zz_count;
      3'b001 : _zz_count_25 = _zz_count_1;
      3'b010 : _zz_count_25 = _zz_count_2;
      3'b011 : _zz_count_25 = _zz_count_3;
      3'b100 : _zz_count_25 = _zz_count_4;
      3'b101 : _zz_count_25 = _zz_count_5;
      3'b110 : _zz_count_25 = _zz_count_6;
      default : _zz_count_25 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_29)
      3'b000 : _zz_count_28 = _zz_count;
      3'b001 : _zz_count_28 = _zz_count_1;
      3'b010 : _zz_count_28 = _zz_count_2;
      3'b011 : _zz_count_28 = _zz_count_3;
      3'b100 : _zz_count_28 = _zz_count_4;
      3'b101 : _zz_count_28 = _zz_count_5;
      3'b110 : _zz_count_28 = _zz_count_6;
      default : _zz_count_28 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_31)
      3'b000 : _zz_count_30 = _zz_count;
      3'b001 : _zz_count_30 = _zz_count_1;
      3'b010 : _zz_count_30 = _zz_count_2;
      3'b011 : _zz_count_30 = _zz_count_3;
      3'b100 : _zz_count_30 = _zz_count_4;
      3'b101 : _zz_count_30 = _zz_count_5;
      3'b110 : _zz_count_30 = _zz_count_6;
      default : _zz_count_30 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_36)
      3'b000 : _zz_count_35 = _zz_count;
      3'b001 : _zz_count_35 = _zz_count_1;
      3'b010 : _zz_count_35 = _zz_count_2;
      3'b011 : _zz_count_35 = _zz_count_3;
      3'b100 : _zz_count_35 = _zz_count_4;
      3'b101 : _zz_count_35 = _zz_count_5;
      3'b110 : _zz_count_35 = _zz_count_6;
      default : _zz_count_35 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_38)
      3'b000 : _zz_count_37 = _zz_count;
      3'b001 : _zz_count_37 = _zz_count_1;
      3'b010 : _zz_count_37 = _zz_count_2;
      3'b011 : _zz_count_37 = _zz_count_3;
      3'b100 : _zz_count_37 = _zz_count_4;
      3'b101 : _zz_count_37 = _zz_count_5;
      3'b110 : _zz_count_37 = _zz_count_6;
      default : _zz_count_37 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_41)
      3'b000 : _zz_count_40 = _zz_count;
      3'b001 : _zz_count_40 = _zz_count_1;
      3'b010 : _zz_count_40 = _zz_count_2;
      3'b011 : _zz_count_40 = _zz_count_3;
      3'b100 : _zz_count_40 = _zz_count_4;
      3'b101 : _zz_count_40 = _zz_count_5;
      3'b110 : _zz_count_40 = _zz_count_6;
      default : _zz_count_40 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_43)
      3'b000 : _zz_count_42 = _zz_count;
      3'b001 : _zz_count_42 = _zz_count_1;
      3'b010 : _zz_count_42 = _zz_count_2;
      3'b011 : _zz_count_42 = _zz_count_3;
      3'b100 : _zz_count_42 = _zz_count_4;
      3'b101 : _zz_count_42 = _zz_count_5;
      3'b110 : _zz_count_42 = _zz_count_6;
      default : _zz_count_42 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_47)
      3'b000 : _zz_count_46 = _zz_count;
      3'b001 : _zz_count_46 = _zz_count_1;
      3'b010 : _zz_count_46 = _zz_count_2;
      3'b011 : _zz_count_46 = _zz_count_3;
      3'b100 : _zz_count_46 = _zz_count_4;
      3'b101 : _zz_count_46 = _zz_count_5;
      3'b110 : _zz_count_46 = _zz_count_6;
      default : _zz_count_46 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_49)
      3'b000 : _zz_count_48 = _zz_count;
      3'b001 : _zz_count_48 = _zz_count_1;
      3'b010 : _zz_count_48 = _zz_count_2;
      3'b011 : _zz_count_48 = _zz_count_3;
      3'b100 : _zz_count_48 = _zz_count_4;
      3'b101 : _zz_count_48 = _zz_count_5;
      3'b110 : _zz_count_48 = _zz_count_6;
      default : _zz_count_48 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_52)
      3'b000 : _zz_count_51 = _zz_count;
      3'b001 : _zz_count_51 = _zz_count_1;
      3'b010 : _zz_count_51 = _zz_count_2;
      3'b011 : _zz_count_51 = _zz_count_3;
      3'b100 : _zz_count_51 = _zz_count_4;
      3'b101 : _zz_count_51 = _zz_count_5;
      3'b110 : _zz_count_51 = _zz_count_6;
      default : _zz_count_51 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_54)
      3'b000 : _zz_count_53 = _zz_count;
      3'b001 : _zz_count_53 = _zz_count_1;
      3'b010 : _zz_count_53 = _zz_count_2;
      3'b011 : _zz_count_53 = _zz_count_3;
      3'b100 : _zz_count_53 = _zz_count_4;
      3'b101 : _zz_count_53 = _zz_count_5;
      3'b110 : _zz_count_53 = _zz_count_6;
      default : _zz_count_53 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_59)
      3'b000 : _zz_count_58 = _zz_count;
      3'b001 : _zz_count_58 = _zz_count_1;
      3'b010 : _zz_count_58 = _zz_count_2;
      3'b011 : _zz_count_58 = _zz_count_3;
      3'b100 : _zz_count_58 = _zz_count_4;
      3'b101 : _zz_count_58 = _zz_count_5;
      3'b110 : _zz_count_58 = _zz_count_6;
      default : _zz_count_58 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_61)
      3'b000 : _zz_count_60 = _zz_count;
      3'b001 : _zz_count_60 = _zz_count_1;
      3'b010 : _zz_count_60 = _zz_count_2;
      3'b011 : _zz_count_60 = _zz_count_3;
      3'b100 : _zz_count_60 = _zz_count_4;
      3'b101 : _zz_count_60 = _zz_count_5;
      3'b110 : _zz_count_60 = _zz_count_6;
      default : _zz_count_60 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_64)
      3'b000 : _zz_count_63 = _zz_count;
      3'b001 : _zz_count_63 = _zz_count_1;
      3'b010 : _zz_count_63 = _zz_count_2;
      3'b011 : _zz_count_63 = _zz_count_3;
      3'b100 : _zz_count_63 = _zz_count_4;
      3'b101 : _zz_count_63 = _zz_count_5;
      3'b110 : _zz_count_63 = _zz_count_6;
      default : _zz_count_63 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_66)
      3'b000 : _zz_count_65 = _zz_count;
      3'b001 : _zz_count_65 = _zz_count_1;
      3'b010 : _zz_count_65 = _zz_count_2;
      3'b011 : _zz_count_65 = _zz_count_3;
      3'b100 : _zz_count_65 = _zz_count_4;
      3'b101 : _zz_count_65 = _zz_count_5;
      3'b110 : _zz_count_65 = _zz_count_6;
      default : _zz_count_65 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_69)
      3'b000 : _zz_count_68 = _zz_count;
      3'b001 : _zz_count_68 = _zz_count_1;
      3'b010 : _zz_count_68 = _zz_count_2;
      3'b011 : _zz_count_68 = _zz_count_3;
      3'b100 : _zz_count_68 = _zz_count_4;
      3'b101 : _zz_count_68 = _zz_count_5;
      3'b110 : _zz_count_68 = _zz_count_6;
      default : _zz_count_68 = _zz_count_7;
    endcase
  end

  always @(*) begin
    case(_zz_count_71)
      3'b000 : _zz_count_70 = _zz_count;
      3'b001 : _zz_count_70 = _zz_count_1;
      3'b010 : _zz_count_70 = _zz_count_2;
      3'b011 : _zz_count_70 = _zz_count_3;
      3'b100 : _zz_count_70 = _zz_count_4;
      3'b101 : _zz_count_70 = _zz_count_5;
      3'b110 : _zz_count_70 = _zz_count_6;
      default : _zz_count_70 = _zz_count_7;
    endcase
  end

  assign in2_inv = (io_fn[3] ? (~ io_in2) : io_in2);
  assign in1_xor_in2 = (io_in1 ^ in2_inv);
  assign in1_and_in2 = (io_in1 & in2_inv);
  assign io_adder_out = {((io_in1[63 : 32] + in2_inv[63 : 32]) + _zz_io_adder_out_1[31 : 0]),((io_in1[31 : 0] + in2_inv[31 : 0]) + _zz_io_adder_out_1[31 : 0])};
  assign slt = ((io_in1[63] == io_in2[63]) ? io_adder_out[63] : (io_fn[1] ? io_in2[63] : io_in1[63]));
  assign io_cmp_out = (io_fn[0] ^ ((! io_fn[3]) ? (in1_xor_in2 == 64'h0) : slt));
  assign shamt = {(io_in2[5] && (io_dw == 1'b1)),io_in2[4 : 0]};
  assign shin_r = {((io_dw == 1'b1) ? io_in1[63 : 32] : {32{(io_fn[3] && io_in1[31])}}),io_in1[31 : 0]};
  assign _zz_shin = shin_r[0];
  assign _zz_shin_1 = shin_r[1];
  assign _zz_shin_2 = shin_r[2];
  assign _zz_shin_3 = shin_r[3];
  assign _zz_shin_4 = shin_r[4];
  assign _zz_shin_5 = shin_r[5];
  assign _zz_shin_6 = shin_r[6];
  assign _zz_shin_7 = shin_r[7];
  assign _zz_shin_8 = shin_r[8];
  assign _zz_shin_9 = shin_r[9];
  assign _zz_shin_10 = shin_r[10];
  assign _zz_shin_11 = shin_r[11];
  assign _zz_shin_12 = shin_r[12];
  assign _zz_shin_13 = shin_r[13];
  assign _zz_shin_14 = shin_r[14];
  assign _zz_shin_15 = shin_r[15];
  assign _zz_shin_16 = shin_r[16];
  assign _zz_shin_17 = shin_r[17];
  assign _zz_shin_18 = shin_r[18];
  assign _zz_shin_19 = shin_r[19];
  assign _zz_shin_20 = shin_r[20];
  assign _zz_shin_21 = shin_r[21];
  assign _zz_shin_22 = shin_r[22];
  assign _zz_shin_23 = shin_r[23];
  assign _zz_shin_24 = shin_r[24];
  assign _zz_shin_25 = shin_r[25];
  assign _zz_shin_26 = shin_r[26];
  assign _zz_shin_27 = shin_r[27];
  assign _zz_shin_28 = shin_r[28];
  assign _zz_shin_29 = shin_r[29];
  assign _zz_shin_30 = shin_r[30];
  assign _zz_shin_31 = shin_r[31];
  assign _zz_shin_32 = shin_r[32];
  assign _zz_shin_33 = shin_r[33];
  assign _zz_shin_34 = shin_r[34];
  assign _zz_shin_35 = shin_r[35];
  assign _zz_shin_36 = shin_r[36];
  assign _zz_shin_37 = shin_r[37];
  assign _zz_shin_38 = shin_r[38];
  assign _zz_shin_39 = shin_r[39];
  assign _zz_shin_40 = shin_r[40];
  assign _zz_shin_41 = shin_r[41];
  assign _zz_shin_42 = shin_r[42];
  assign _zz_shin_43 = shin_r[43];
  assign _zz_shin_44 = shin_r[44];
  assign _zz_shin_45 = shin_r[45];
  assign _zz_shin_46 = shin_r[46];
  assign _zz_shin_47 = shin_r[47];
  assign _zz_shin_48 = shin_r[48];
  assign _zz_shin_49 = shin_r[49];
  assign _zz_shin_50 = shin_r[50];
  assign _zz_shin_51 = shin_r[51];
  assign _zz_shin_52 = shin_r[52];
  assign _zz_shin_53 = shin_r[53];
  assign _zz_shin_54 = shin_r[54];
  assign _zz_shin_55 = shin_r[55];
  assign _zz_shin_56 = shin_r[56];
  assign _zz_shin_57 = shin_r[57];
  assign _zz_shin_58 = shin_r[58];
  assign _zz_shin_59 = shin_r[59];
  assign _zz_shin_60 = shin_r[60];
  assign _zz_shin_61 = shin_r[61];
  assign _zz_shin_62 = shin_r[62];
  assign _zz_shin_63 = shin_r[63];
  assign shin = ((! ((((io_fn == 5'h05) || (io_fn == 5'h0b)) || (io_fn == 5'h12)) || (io_fn == 5'h13))) ? {_zz_shin,{_zz_shin_1,{_zz_shin_2,{_zz_shin_3,{_zz_shin_64,_zz_shin_65}}}}} : shin_r);
  assign shout_r = _zz_shout_r[63 : 0];
  assign shout_l = {shout_r[0],{shout_r[1],{shout_r[2],{shout_r[3],{shout_r[4],{shout_r[5],{shout_r[6],{_zz_shout_l,{_zz_shout_l_1,_zz_shout_l_2}}}}}}}}};
  assign zero = 64'h0;
  assign shout = (((((io_fn == 5'h05) || (io_fn == 5'h0b)) || (io_fn == 5'h13)) ? shout_r : zero) | ((io_fn == 5'h01) ? shout_l : zero));
  assign in2_not_zero = (|io_in2);
  assign logic_1 = ((((((io_fn == _zz_logic_1) || (io_fn == _zz_logic_1_1)) || (io_fn == 5'h19)) || (io_fn == 5'h1a)) ? in1_xor_in2 : zero) | (((((io_fn == _zz_logic_1_2) || (io_fn == _zz_logic_1_3)) || (io_fn == 5'h19)) || (io_fn == 5'h18)) ? in1_and_in2 : zero));
  assign bext_mask = ((1'b1 && (io_fn == 5'h13)) ? 64'h0000000000000001 : (~ zero));
  assign shift_logic = ((_zz_shift_logic | logic_1) | (shout & bext_mask));
  assign _zz_tz_in = {(io_dw == 1'b0),(! io_in2[0])};
  assign _zz_tz_in_1 = io_in1[31 : 0];
  assign tz_in = ((2'b00 == _zz_tz_in) ? io_in1 : ((2'b01 == _zz_tz_in) ? {io_in1[0],{io_in1[1],{_zz_tz_in_2,{_zz_tz_in_3,_zz_tz_in_4}}}} : ((2'b10 == _zz_tz_in) ? _zz_tz_in_20 : ((2'b11 == _zz_tz_in) ? _zz_tz_in_22 : zero))));
  assign _zz_popc_in = {1'b1,tz_in};
  assign popc_in = _zz_popc_in_1[63 : 0];
  assign _zz_count = 7'h0;
  assign _zz_count_1 = 7'h01;
  assign _zz_count_2 = 7'h01;
  assign _zz_count_3 = 7'h02;
  assign _zz_count_4 = 7'h01;
  assign _zz_count_5 = 7'h02;
  assign _zz_count_6 = 7'h02;
  assign _zz_count_7 = 7'h03;
  assign count = (_zz_count_8 + _zz_count_55);
  assign in1_bytes_0 = io_in1[7 : 0];
  assign in1_bytes_1 = io_in1[15 : 8];
  assign in1_bytes_2 = io_in1[23 : 16];
  assign in1_bytes_3 = io_in1[31 : 24];
  assign in1_bytes_4 = io_in1[39 : 32];
  assign in1_bytes_5 = io_in1[47 : 40];
  assign in1_bytes_6 = io_in1[55 : 48];
  assign in1_bytes_7 = io_in1[63 : 56];
  assign orcb = {{8{(in1_bytes_7 != 8'h0)}},{{8{(in1_bytes_6 != 8'h0)}},{{8{(in1_bytes_5 != _zz_orcb)}},{{8{_zz_orcb_1}},{_zz_orcb_2,{_zz_orcb_3,{_zz_orcb_4,_zz_orcb_5}}}}}}};
  assign rev8 = {in1_bytes_0,{in1_bytes_1,{in1_bytes_2,{in1_bytes_3,{in1_bytes_4,{in1_bytes_5,{in1_bytes_6,in1_bytes_7}}}}}}};
  assign _zz_unary = io_in2[11 : 0];
  assign unary = ((12'h287 == _zz_unary) ? orcb : ((12'h6b8 == _zz_unary) ? rev8 : ((12'h080 == _zz_unary) ? _zz_unary_1 : ((12'h604 == _zz_unary) ? {_zz_unary_3,_zz_unary_4} : ((12'h605 == _zz_unary) ? {_zz_unary_5,_zz_unary_6} : _zz_unary_7)))));
  assign maxmin_out = (io_cmp_out ? io_in2 : io_in1);
  assign rot_shamt = (((io_dw == 1'b0) ? 7'h20 : 7'h40) - _zz_rot_shamt);
  assign rotin = (io_fn[0] ? shin_r : {_zz_shin,{_zz_shin_1,{_zz_shin_2,{_zz_shin_3,{_zz_shin_4,{_zz_shin_5,{_zz_shin_6,{_zz_shin_7,{_zz_shin_8,{_zz_rotin,_zz_rotin_1}}}}}}}}}});
  assign rotout_r = _zz_rotout_r[63 : 0];
  assign rotout_l = {rotout_r[0],{rotout_r[1],{rotout_r[2],{rotout_r[3],{rotout_r[4],{rotout_r[5],{rotout_r[6],{_zz_rotout_l,{_zz_rotout_l_1,_zz_rotout_l_2}}}}}}}}};
  assign rotout = ((io_fn[0] ? rotout_r : rotout_l) | (io_fn[0] ? shout_l : shout_r));
  assign out_1 = ((5'h0 == io_fn) ? io_adder_out : ((5'h0a == io_fn) ? io_adder_out : ((5'h10 == io_fn) ? unary : ((5'h1c == io_fn) ? maxmin_out : ((5'h1d == io_fn) ? maxmin_out : ((5'h1e == io_fn) ? maxmin_out : ((_zz_out_1 == io_fn) ? maxmin_out : (_zz_out_1_1 ? rotout : _zz_out_1_2))))))));
  always @(*) begin
    io_out = out_1;
    if(when_ALU_l179) begin
      io_out = {{32{out_1[31]}},out_1[31 : 0]};
    end
  end

  assign when_ALU_l179 = (io_dw == 1'b0);

endmodule
