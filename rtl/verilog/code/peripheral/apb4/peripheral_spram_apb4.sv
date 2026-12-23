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
//              AMBA4 APB Bus Interface                                       //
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

import peripheral_apb4_pkg::*;

// Read in APB setup and commit writes during access without wait states.
module peripheral_spram_apb4 #(
  // Capacity and bus widths. The larger of the byte and word settings sets the depth.
  parameter MEM_SIZE  = 0,           // Memory in Bytes
  parameter MEM_DEPTH = 256,         // Memory depth
  parameter PLEN      = PADDR_SIZE,
  parameter XLEN      = PDATA_SIZE
) (
  // Rising-edge bus clock and active-low reset.
  input preset_n,
  input pclk,

  // APB4 Slave Interface
  input                     psel,
  input                     penable,
  input  [PLEN        -1:0] paddr,
  input                     pwrite,
  input  [XLEN        -1:0] pwdata,
  input  [(XLEN+7)/8  -1:0] pstrb,
  output [XLEN        -1:0] prdata,
  output                    pready,
  output                    pslverr
);

  // Number of byte lanes, including any partial final lane.
  localparam BE_SIZE = (XLEN + 7) / 8;

  // Choose the larger depth from the configured byte and word counts.
  localparam MEM_SIZE_DEPTH = 8 * MEM_SIZE / XLEN;
  localparam REAL_MEM_DEPTH = MEM_DEPTH > MEM_SIZE_DEPTH ? MEM_DEPTH : MEM_SIZE_DEPTH;
  // Address bits required to index all memory words.
  localparam MEM_ABITS = $clog2(REAL_MEM_DEPTH);
  // Skip the byte offset when selecting a word.
  localparam MEM_ABITS_LSB = $clog2(BE_SIZE);

  // Memory request, write control, byte enables and data path.
  logic               req_int;
  logic               we_int;
  logic [BE_SIZE-1:0] be_int;
  logic [XLEN   -1:0] dout;

  // Start reads in SETUP for zero-wait ACCESS. Writes commit at the end of ACCESS.
  assign req_int = psel & ((pwrite & penable) | (~pwrite & ~penable));
  assign we_int  = psel & penable & pwrite;
  assign be_int  = pstrb;

  // Use the word index above the byte offset for both reads and writes.
  peripheral_spram_generic_apb4 #(
    .ABITS(MEM_ABITS),
    .DBITS(XLEN)
  ) u_memory (
    .rst_ni(preset_n),
    .clk_i (pclk),

    .req_i (req_int),
    .we_i  (we_int),
    .be_i  (be_int),
    .addr_i(paddr[MEM_ABITS_LSB+:MEM_ABITS]),
    .din_i (pwdata),
    .dout_o(dout)
  );

  // APB4 bus response
  assign prdata  = dout;
  assign pready  = 1'b1;
  assign pslverr = 1'b0;
endmodule
