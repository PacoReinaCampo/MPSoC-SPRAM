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
//              Wishbone Bus Interface                                        //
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

module peripheral_spram_wb_verilog (
  // Common and peripheral signals
  input  wire         wb_clk_i,
  input  wire         wb_rst_i,

  // Wishbone slave interface
  input  wire [  7:0] s_wb_adr,
  input  wire [ 31:0] s_wb_dat_mosi,
  input  wire [  3:0] s_wb_sel,
  input  wire         s_wb_we,
  input  wire [  1:0] s_wb_bte,
  input  wire [  2:0] s_wb_cti,
  input  wire         s_wb_cyc,
  input  wire         s_wb_stb,
  output wire         s_wb_ack,
  output wire         s_wb_err,
  output wire [ 31:0] s_wb_dat_miso
);

  peripheral_spram_wb u_peripheral (
    .wb_clk_i               (wb_clk_i),
    .wb_rst_i               (wb_rst_i),
    .wb_adr_i               (s_wb_adr),
    .wb_dat_i               (s_wb_dat_mosi),
    .wb_sel_i               (s_wb_sel),
    .wb_we_i                (s_wb_we),
    .wb_bte_i               (s_wb_bte),
    .wb_cti_i               (s_wb_cti),
    .wb_cyc_i               (s_wb_cyc),
    .wb_stb_i               (s_wb_stb),
    .wb_ack_o               (s_wb_ack),
    .wb_err_o               (s_wb_err),
    .wb_dat_o               (s_wb_dat_miso)
  );

endmodule
