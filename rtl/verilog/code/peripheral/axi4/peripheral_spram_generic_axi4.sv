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
//              AMBA4 AXI-Lite Bus Interface                                  //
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

// Register read data every clock and gate byte writes with request and write enable.
module peripheral_spram_generic_axi4 #(
  // Word index and data widths in bits.
  parameter AXI_ADDR_WIDTH = 10,
  parameter AXI_DATA_WIDTH = 32
) (
  // Rising-edge clock and active-low asynchronous output reset.
  input rst_ni,
  input clk_i,

  // Request and write qualifiers for the memory port.
  input req_i,
  input we_i,

  // Write enable for each byte of the word.
  input [AXI_DATA_WIDTH/8-1:0] be_i,

  // Word index and input data for the memory port.
  input [AXI_ADDR_WIDTH-1:0] addr_i,
  input [AXI_DATA_WIDTH-1:0] data_i,

  // Registered data from the read address.
  output reg [AXI_DATA_WIDTH-1:0] data_o
);

  // Elaboration index of the independently writable byte.
  genvar byte_lane;

  logic [AXI_DATA_WIDTH-1:0] mem_array[2**AXI_ADDR_WIDTH-1:0];  // memory array

  generate
    // Generate independent writes for each byte lane.
    for (byte_lane = 0; byte_lane < AXI_DATA_WIDTH / 8; byte_lane = byte_lane + 1) begin : gen_byte_lanes
      // Restrict the part select when the lane extends beyond the word.
      if (byte_lane * 8 + 8 > AXI_DATA_WIDTH) begin : gen_partial_byte
        // Update only the implemented bits of the final byte lane.
        always @(posedge clk_i) begin : p_write_tail
          if (req_i && we_i && be_i[byte_lane]) begin
            mem_array[addr_i][AXI_DATA_WIDTH-1:byte_lane*8] <= data_i[AXI_DATA_WIDTH-1:byte_lane*8];
          end
        end
      end else begin : gen_full_byte  // All eight bits are present.
        // Commit the selected byte on the rising edge.
        always @(posedge clk_i) begin : p_write_byte
          if (req_i && we_i && be_i[byte_lane]) begin
            mem_array[addr_i][byte_lane*8+:8] <= data_i[byte_lane*8+:8];
          end
        end
      end
    end
  endgenerate

  // Clear the output asynchronously and register the addressed word every cycle.
  always @(posedge clk_i or negedge rst_ni) begin : p_read_data
    if (~rst_ni) begin
      data_o <= '0;
    end else begin
      data_o <= mem_array[addr_i];
    end
  end
endmodule
