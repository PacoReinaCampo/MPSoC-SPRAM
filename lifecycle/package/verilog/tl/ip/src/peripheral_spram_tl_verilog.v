////////////////////////////////////////////////////////////////////////////////
//                                            __ _      _     _               //
//                                           / _(_)    | |   | |              //
//                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              //
//               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              //
//              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              //
//               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              //
//                  | |                                                       //
//                  |_|                                                       //
//                                                                            //
//                                                                            //
//              MPSoC-RISCV CPU                                               //
//              Single Port SRAM                                              //
//              TileLink Bus Interface                                        //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2018-2019 by the author(s)
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
//
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

module peripheral_spram_tl_verilog (
  // Common and peripheral signals
  input  wire         rst,
  input  wire         clk,

  // BIU slave interface
  input  wire         s_biu_stb,
  output wire         s_biu_stb_ack,
  output wire         s_biu_d_ack,
  input  wire [ 63:0] s_biu_d,
  input  wire [ 63:0] s_biu_adri,
  output wire [ 63:0] s_biu_adro,
  input  wire [  2:0] s_biu_size,
  input  wire [  2:0] s_biu_type,
  input  wire [  2:0] s_biu_prot,
  input  wire         s_biu_lock,
  input  wire         s_biu_we,
  output wire [ 63:0] s_biu_q,
  output wire         s_biu_ack,
  output wire         s_biu_err
);

  peripheral_spram_tl u_peripheral (
    .rst                    (rst),
    .clk                    (clk),
    .biu_stb_i              (s_biu_stb),
    .biu_stb_ack_o          (s_biu_stb_ack),
    .biu_d_ack_o            (s_biu_d_ack),
    .biu_d_i                (s_biu_d),
    .biu_adri_i             (s_biu_adri),
    .biu_adro_o             (s_biu_adro),
    .biu_size_i             (s_biu_size),
    .biu_type_i             (s_biu_type),
    .biu_prot_i             (s_biu_prot),
    .biu_lock_i             (s_biu_lock),
    .biu_we_i               (s_biu_we),
    .biu_q_o                (s_biu_q),
    .biu_ack_o              (s_biu_ack),
    .biu_err_o              (s_biu_err)
  );

endmodule
