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

module peripheral_spram_apb4 #(
  parameter MEM_SIZE  = 0,    // Memory in Bytes
  parameter MEM_DEPTH = 256,  // Memory depth
  parameter PLEN      = PADDR_SIZE,
  parameter XLEN      = PDATA_SIZE
) (
  input PRESETn,
  input PCLK,

  // APB4 Slave Interface
  input                     PSEL,
  input                     PENABLE,
  input  [PLEN        -1:0] PADDR,
  input                     PWRITE,
  input  [XLEN        -1:0] PWDATA,
  input  [(XLEN+7)/8  -1:0] PSTRB,
  output [XLEN        -1:0] PRDATA,
  output                    PREADY,
  output                    PSLVERR
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  localparam BE_SIZE = (XLEN + 7) / 8;

  localparam MEM_SIZE_DEPTH = 8 * MEM_SIZE / XLEN;
  localparam REAL_MEM_DEPTH = MEM_DEPTH > MEM_SIZE_DEPTH ? MEM_DEPTH : MEM_SIZE_DEPTH;
  localparam MEM_ABITS = $clog2(REAL_MEM_DEPTH);
  localparam MEM_ABITS_LSB = $clog2(BE_SIZE);

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  logic               req_int;
  logic               we_int;
  logic [BE_SIZE-1:0] be_int;
  logic [XLEN   -1:0] dout;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // Read on SETUP phase so data is ready on ACCESS phase (0 wait states);
  // Write commits at the end of ACCESS phase.
  assign req_int = PSEL & ((PWRITE & PENABLE) | (~PWRITE & ~PENABLE));
  assign we_int  = PSEL & PENABLE & PWRITE;
  assign be_int  = PSTRB;

  peripheral_spram_generic_apb4 #(
    .ABITS(MEM_ABITS),
    .DBITS(XLEN)
  ) spram_generic_apb4 (
    .rst_ni(PRESETn),
    .clk_i (PCLK),

    .req_i (req_int),
    .we_i  (we_int),
    .be_i  (be_int),
    .addr_i(PADDR[MEM_ABITS_LSB+:MEM_ABITS]),
    .din_i (PWDATA),
    .dout_o(dout)
  );

  // APB4 bus response
  assign PRDATA  = dout;
  assign PREADY  = 1'b1;
  assign PSLVERR = 1'b0;
endmodule
