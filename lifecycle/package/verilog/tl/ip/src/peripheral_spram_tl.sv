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
//              Bus Interface Unit                                            //
//              TILELINK Bus Interface                                        //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2017-2018 by the author(s)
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
//   Francisco Javier Reina Campo <pacoreinacampo@queenfield.tech>

import peripheral_biu_pkg::*;

// Translate BIU strobes and burst controls into synchronous memory requests.
module peripheral_spram_tl #(
  // BIU data and address widths and the number of RAM address bits.
  parameter XLEN      = 64,
  parameter PLEN      = 64,
  // Address bits required to index all memory words.
  parameter MEM_ABITS = 10
) (
  // Rising-edge bus clock and active-low reset.
  input wire rst,
  input wire clk,

  // TILELINK Bus (Core ports)
  input  wire             biu_stb_i,      // strobe
  output logic            biu_stb_ack_o,  // strobe acknowledge; can send new strobe
  output logic            biu_d_ack_o,    // data acknowledge (send new biu_d_i); for pipelined buses
  input  wire  [PLEN-1:0] biu_adri_i,
  output logic [PLEN-1:0] biu_adro_o,
  input  wire  [     2:0] biu_size_i,     // transfer size
  input  wire  [     2:0] biu_type_i,     // burst type
  input  wire  [     2:0] biu_prot_i,     // protection
  // Lock and write controls with input and return data.
  input  wire             biu_lock_i,
  input  wire             biu_we_i,
  input  wire  [XLEN-1:0] biu_d_i,
  output logic [XLEN-1:0] biu_q_o,
  output logic            biu_ack_o,      // transfer acknowledge
  output logic            biu_err_o       // transfer error
);

  // Number of byte lanes, including any partial final lane.
  localparam BE_SIZE = (XLEN + 7) / 8;
  // Low bit of the RAM word index in a byte address.
  localparam ADDR_LSB = $clog2(BE_SIZE);

  // Transfer protection and caching attributes.
  localparam HPROT_OPCODE = 4'b0000;
  localparam HPROT_DATA = 4'b0001;
  localparam HPROT_USER = 4'b0000;
  localparam HPROT_PRIVILEGED = 4'b0010;
  localparam HPROT_NON_BUFFERABLE = 4'b0000;
  localparam HPROT_BUFFERABLE = 4'b0100;
  localparam HPROT_NON_CACHEABLE = 4'b0000;
  localparam HPROT_CACHEABLE = 4'b1000;

  // Burst mode and number of remaining beats.
  logic [2:0] hburst;
  logic [3:0] burst_cnt;

  // Data enable and the delayed transfer acknowledgement.
  logic data_ena;
  logic data_ena_d;

  // Memory request, write control, byte enables and data path.
  logic               req_int;
  logic               we_int;
  logic [BE_SIZE-1:0] be_int;
  logic [   PLEN-1:0] addr_int;
  logic [   XLEN-1:0] data_i_int;
  logic [   XLEN-1:0] data_o_int;

  // Map supported BIU transfer sizes to their HSIZE encodings.
  function automatic [2:0] biu_size2hsize;
    // Encoded BIU transfer size.
    input [2:0] size;

    case (size)
      3'b000:  biu_size2hsize = HSIZE_BYTE;
      3'b001:  biu_size2hsize = HSIZE_HWORD;
      3'b010:  biu_size2hsize = HSIZE_WORD;
      3'b011:  biu_size2hsize = HSIZE_DWORD;
      3'b100:  biu_size2hsize = HSIZE_QWORD;
      default: biu_size2hsize = UNDEF_SIZE;  // OOPS
    endcase
  endfunction

  // Shift the transfer mask to the addressed byte lane.
  function automatic [BE_SIZE-1:0] gen_be;
    // Transfer size and starting byte address.
    input [2:0] hsize;
    input [PLEN-1:0] addr;

    // Unshifted lane mask and address offset within the data word.
    logic [15:0] full_be;
    logic [ 3:0] addr_offset;

    case (hsize)
      HSIZE_QWORD: full_be = 16'hffff;
      HSIZE_DWORD: full_be = 16'h00ff;
      HSIZE_WORD:  full_be = 16'h000f;
      HSIZE_HWORD: full_be = 16'h0003;
      default:     full_be = 16'h0001;
    endcase

    case (XLEN)
      128:     addr_offset = 4'b1111;
      64:      addr_offset = 4'b0111;
      32:      addr_offset = 4'b0011;
      16:      addr_offset = 4'b0001;
      default: addr_offset = 4'b0000;
    endcase

    gen_be = full_be[BE_SIZE-1:0] << (addr[3:0] & addr_offset);
  endfunction

  // convert burst type to counter length (actually length -1)
  function automatic [3:0] biu_type2cnt;
    // Burst code from the BIU request.
    input [2:0] biu_type;

    case (biu_type)
      HBURST_SINGLE: biu_type2cnt = 4'd0;
      HBURST_INCR:   biu_type2cnt = 4'd0;
      HBURST_WRAP4:  biu_type2cnt = 4'd3;
      HBURST_INCR4:  biu_type2cnt = 4'd3;
      HBURST_WRAP8:  biu_type2cnt = 4'd7;
      HBURST_INCR8:  biu_type2cnt = 4'd7;
      HBURST_WRAP16: biu_type2cnt = 4'd15;
      HBURST_INCR16: biu_type2cnt = 4'd15;
      default:       biu_type2cnt = 4'hx;  // OOPS
    endcase
  endfunction

  // convert burst type to hburst
  function automatic [2:0] biu_type2hburst;
    // BIU burst type to translate.
    input [2:0] biu_type;

    case (biu_type)
      HBURST_SINGLE: biu_type2hburst = HBURST_SINGLE;
      HBURST_INCR:   biu_type2hburst = HBURST_INCR;
      HBURST_WRAP4:  biu_type2hburst = HBURST_WRAP4;
      HBURST_INCR4:  biu_type2hburst = HBURST_INCR4;
      HBURST_WRAP8:  biu_type2hburst = HBURST_WRAP8;
      HBURST_INCR8:  biu_type2hburst = HBURST_INCR8;
      HBURST_WRAP16: biu_type2hburst = HBURST_WRAP16;
      HBURST_INCR16: biu_type2hburst = HBURST_INCR16;
      default:       biu_type2hburst = UNDEF_BURST;  // OOPS
    endcase
  endfunction

  // convert protection encoding
  function automatic [3:0] biu_prot2hprot;
    // Packed BIU protection attributes.
    input [2:0] biu_prot;

    biu_prot2hprot = |(biu_prot & PROT_DATA) ? HPROT_DATA : HPROT_OPCODE;
    biu_prot2hprot = biu_prot2hprot | (|(biu_prot & PROT_PRIVILEGED) ? HPROT_PRIVILEGED : HPROT_USER);
    biu_prot2hprot = biu_prot2hprot | (|(biu_prot & PROT_CACHEABLE) ? HPROT_CACHEABLE : HPROT_NON_CACHEABLE);
  endfunction

  // calculate next burst address
  function automatic [PLEN-1:0] nxt_addr;
    input [PLEN-1:0] addr;  // current address
    input [2:0] hburst;  // hburst

    // next linear address
    if (XLEN == 32) begin
      nxt_addr = (addr + 'h4) & ~'h3;
    end else begin
      nxt_addr = (addr + 'h8) & ~'h7;
    end

    // wrap?
    case (hburst)
      HBURST_WRAP4: begin
        nxt_addr = (XLEN == 32) ? {addr[PLEN-1:4], nxt_addr[3:0]} : {addr[PLEN-1:5], nxt_addr[4:0]};
      end
      HBURST_WRAP8: begin
        nxt_addr = (XLEN == 32) ? {addr[PLEN-1:5], nxt_addr[4:0]} : {addr[PLEN-1:6], nxt_addr[5:0]};
      end
      HBURST_WRAP16: begin
        nxt_addr = (XLEN == 32) ? {addr[PLEN-1:6], nxt_addr[5:0]} : {addr[PLEN-1:7], nxt_addr[6:0]};
      end
      default: begin
      end
    endcase
  endfunction

  // Start a burst on a strobe and advance its address until the beat count expires.
  always @(posedge clk, negedge rst) begin : p_burst_control
    if (~rst) begin
      data_ena  <= 1'b0;
      biu_err_o <= 1'b0;
      burst_cnt <= 4'd0;
      req_int   <= 1'b0;
      addr_int  <= '0;
      we_int    <= 1'b0;
      be_int    <= '0;
      hburst    <= 3'd0;
    end else begin
      // strobe/ack signals
      biu_err_o <= 1'b0;

      if (~|burst_cnt) begin  // burst complete
        if (biu_stb_i && !biu_err_o) begin
          data_ena  <= 1'b1;
          burst_cnt <= biu_type2cnt(biu_type_i);
          req_int   <= 1'b1;
          addr_int  <= biu_adri_i;
          we_int    <= biu_we_i;
          be_int    <= gen_be(biu_size2hsize(biu_size_i), biu_adri_i);
          hburst    <= biu_type2hburst(biu_type_i);
        end else begin
          data_ena <= 1'b0;
          req_int  <= 1'b0;
        end
      end else begin  // continue burst
        data_ena  <= 1'b1;
        burst_cnt <= burst_cnt - 4'd1;
        addr_int  <= nxt_addr(addr_int, hburst);  // next address
      end
    end
  end

  // Pipeline write data and the corresponding address for the memory interface.
  always @(posedge clk, negedge rst) begin : p_data_stage
    if (~rst) begin
      data_o_int <= '0;
      biu_adro_o <= '0;
    end else begin
      data_o_int <= biu_d_i;
      biu_adro_o <= addr_int;
    end
  end

  // Delay the transfer acknowledgement by one cycle relative to the data enable.
  always @(posedge clk, negedge rst) begin : p_acknowledge
    if (~rst) begin
      data_ena_d <= 1'b0;
    end else begin
      data_ena_d <= data_ena;
    end
  end

  assign biu_q_o       = data_i_int;
  assign biu_ack_o     = data_ena_d;
  assign biu_d_ack_o   = data_ena;
  assign biu_stb_ack_o = ~|burst_cnt & biu_stb_i & ~biu_err_o;

  // Map the byte address to the configured width of the word index.
  peripheral_spram_generic_tl #(
    .PLEN(MEM_ABITS),
    .XLEN(XLEN)
  ) u_memory (
    .rst(rst),
    .clk(clk),

    .req_i (req_int),
    .we_i  (we_int),
    .be_i  (be_int),
    .addr_i(addr_int[MEM_ABITS+ADDR_LSB-1:ADDR_LSB]),
    .data_i(data_o_int),
    .data_o(data_i_int)
  );

endmodule
