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
//              Memory - Technology Independent (Inferrable) Memory Wrapper   //
//              AMBA4 AHB-Lite Bus Interface                                  //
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

// Synchronous word reads and byte writes use separate addresses. Reset does not clear RAM.
module peripheral_spram_generic_ahb4 #(
  // Word index and data widths in bits.
  parameter ABITS = 10,
  parameter DBITS = 32
) (
  // The interface carries reset for compatibility. Only the rising clock edge updates storage.
  input rst_ni,
  input clk_i,

  // Write side
  input [ ABITS     -1:0] waddr_i,
  input [ DBITS     -1:0] din_i,
  input                   we_i,
  input [(DBITS+7)/8-1:0] be_i,

  // Read side
  input      [ABITS     -1:0] raddr_i,
  output reg [DBITS     -1:0] dout_o
);

  // Elaboration index of the independently writable byte.
  genvar byte_lane;

  logic [DBITS-1:0] mem_array[2**ABITS -1:0];  // memory array

  generate
    // Generate independent writes for each byte lane.
    for (byte_lane = 0; byte_lane < (DBITS + 7) / 8; byte_lane = byte_lane + 1) begin : gen_byte_lanes
      // Restrict the part select when the lane extends beyond the word.
      if (byte_lane * 8 + 8 > DBITS) begin : gen_partial_byte
        // Update only the implemented bits of the final byte lane.
        always @(posedge clk_i) begin : p_write_tail
          if (we_i && be_i[byte_lane]) begin
            mem_array[waddr_i][DBITS-1:byte_lane*8] <= din_i[DBITS-1:byte_lane*8];
          end
        end
      end else begin : gen_full_byte  // All eight bits are present.
        // Commit the selected byte on the rising edge.
        always @(posedge clk_i) begin : p_write_byte
          if (we_i && be_i[byte_lane]) begin
            mem_array[waddr_i][byte_lane*8+:8] <= din_i[byte_lane*8+:8];
          end
        end
      end
    end
  endgenerate

  // Capture the word at the read address even during a write.
  always @(posedge clk_i) begin : p_read_data
    dout_o <= mem_array[raddr_i];
  end
endmodule
