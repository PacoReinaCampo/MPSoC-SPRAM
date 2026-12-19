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
//              MSP430 CPU                                                    //
//              Single Port RAM                                               //
//              BackBone Bus Interface                                        //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2015-2025 by the author(s)
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions
// are met:
//     * Redistributions of source code must retain the above copyright
//       notice, this list of conditions and the following disclaimer.
//     * Redistributions in binary form must reproduce the above copyright
//       notice, this list of conditions and the following disclaimer in the
//       documentation and/or other materials provided with the distribution.
//     * Neither the name of the authors nor the names of its contributors
//       may be used to endorse or promote products derived from this software
//       without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
// AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO THE
// IMPLIED WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE
// ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
// LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY,
// OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
// SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
// INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
// CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
// ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF
// THE POSSIBILITY OF SUCH DAMAGE
//
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Olivier Girard <olgirard@gmail.com>
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

// BackBone Bus 16-bit Single-Port RAM
module peripheral_spram_bb #(
  parameter [14:0] BASE_ADDR = peripheral_bb_pkg::BB_BASE_ADDR,  // Peripheral base byte address
  parameter        MEM_SIZE  = 256,                              // Memory size in bytes
  parameter        AW        = $clog2(MEM_SIZE/2),               // Word address width
  parameter        DW        = peripheral_bb_pkg::BB_DATA_WIDTH  // Data bus width (16-bit)
) (
  output [peripheral_bb_pkg::BB_DATA_WIDTH-1:0] per_dout,  // Peripheral data output
  input                                         mclk,      // Main system clock
  input  [peripheral_bb_pkg::BB_ADDR_WIDTH-1:0] per_addr,  // Peripheral address (14-bit word address)
  input  [peripheral_bb_pkg::BB_DATA_WIDTH-1:0] per_din,   // Peripheral data input
  input                                         per_en,    // Peripheral enable (high active)
  input  [  peripheral_bb_pkg::BB_WE_WIDTH-1:0] per_we,    // Peripheral write enable (high active, byte strobes)
  input                                         puc_rst    // Main system reset (high active)
);

  //////////////////////////////////////////////////////////////////////////////
  // Constants
  //////////////////////////////////////////////////////////////////////////////

  localparam BB_ADDR_WIDTH = peripheral_bb_pkg::BB_ADDR_WIDTH;
  localparam BB_DATA_WIDTH = peripheral_bb_pkg::BB_DATA_WIDTH;
  localparam BB_WE_WIDTH   = peripheral_bb_pkg::BB_WE_WIDTH;

  localparam [BB_ADDR_WIDTH-1:0] BASE_WORD = BASE_ADDR[14:1];
  localparam                     MEM_WORDS = MEM_SIZE / 2;

  //////////////////////////////////////////////////////////////////////////////
  // Variables
  //////////////////////////////////////////////////////////////////////////////

  wire                     reg_sel;
  wire [BB_ADDR_WIDTH-1:0] word_offset;
  wire [           AW-1:0] mem_addr;
  wire                     reg_read;
  wire [  BB_WE_WIDTH-1:0] reg_we;
  wire                     reg_rd;
  wire [           DW-1:0] mem_dout;

  //////////////////////////////////////////////////////////////////////////////
  // Body
  //////////////////////////////////////////////////////////////////////////////

  // 1) Address decoder
  assign reg_sel     = per_en & (per_addr >= BASE_WORD) & (per_addr < (BASE_WORD + MEM_WORDS[BB_ADDR_WIDTH-1:0]));
  assign word_offset = per_addr - BASE_WORD;
  assign mem_addr    = word_offset[AW-1:0];

  // 2) Read / byte-lane write enables
  assign reg_read    = ~(|per_we);
  assign reg_we      = {reg_sel & per_we[1], reg_sel & per_we[0]};
  assign reg_rd      = reg_sel & reg_read;

  // 3) Generic 16-bit SPRAM storage
  peripheral_spram_generic_bb #(
    .AW      (AW),
    .DW      (DW),
    .MEM_SIZE(MEM_SIZE)
  ) spram_generic_bb (
    .clk    (mclk),
    .puc_rst(puc_rst),
    .we     (reg_we),
    .din    (per_din),
    .waddr  (mem_addr),
    .raddr  (mem_addr),
    .dout   (mem_dout)
  );

  // 4) Data output generation (OR-bus compatible: 16'h0000 when unselected or during write)
  assign per_dout = reg_rd ? mem_dout : {BB_DATA_WIDTH{1'b0}};

endmodule  // peripheral_spram_bb
