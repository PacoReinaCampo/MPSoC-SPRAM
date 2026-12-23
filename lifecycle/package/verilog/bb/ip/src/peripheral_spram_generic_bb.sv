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

// Read words combinationally and clear all locations on active-high reset.
module peripheral_spram_generic_bb #(
  // Word index width, data width and capacity in bytes.
  parameter AW       = 7,                                 // Word address width ($clog2(MEM_SIZE/2))
  parameter DW       = peripheral_bb_pkg::BB_DATA_WIDTH,  // Data bus width (16-bit)
  parameter MEM_SIZE = 256                                // Memory size in bytes
) (
  // Clock, active-high reset, halfword strobes and independent word addresses.
  input                                       clk,
  input                                       puc_rst,
  input  [peripheral_bb_pkg::BB_WE_WIDTH-1:0] we,
  input  [                            DW-1:0] din,
  input  [                            AW-1:0] waddr,
  input  [                            AW-1:0] raddr,
  output [                            DW-1:0] dout
);

  // Number of 16-bit words in the byte-addressed capacity.
  localparam MEM_WORDS = MEM_SIZE / 2;

  // Word storage indexed by the decoded memory address.
  reg [DW-1:0] mem[0:MEM_WORDS-1];

  // Generate one write decoder per word.
  genvar word_index;
  generate
    // Each word has its own write decoder and asynchronous reset.
    for (word_index = 0; word_index < MEM_WORDS; word_index = word_index + 1) begin : gen_mem
      // Clear this word asynchronously or write either half at the selected address.
      always @(posedge clk or posedge puc_rst) begin : p_write_word
        if (puc_rst) begin
          mem[word_index] <= {DW{1'b0}};
        end else if (waddr == word_index[AW-1:0]) begin
          if (we[0]) begin
            mem[word_index][DW/2-1:0] <= din[DW/2-1:0];
          end
          if (we[1]) begin
            mem[word_index][DW-1:DW/2] <= din[DW-1:DW/2];
          end
        end
      end
    end
  endgenerate

  assign dout = ({1'b0, raddr} < MEM_WORDS[AW:0]) ? mem[raddr] : {DW{1'b0}};

endmodule  // peripheral_spram_generic_bb
