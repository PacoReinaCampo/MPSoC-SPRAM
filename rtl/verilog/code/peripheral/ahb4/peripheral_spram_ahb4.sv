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

import peripheral_ahb4_pkg::*;

// Pipeline AHB-Lite requests and bypass full-word write collisions.
module peripheral_spram_ahb4 #(
  // Capacity and bus widths. REGISTERED_OUTPUT selects the extra read stage.
  parameter MEM_SIZE          = 0,          // Memory in Bytes
  parameter MEM_DEPTH         = 256,        // Memory depth
  parameter PLEN              = 64,
  parameter XLEN              = 64,
  parameter TECHNOLOGY        = "GENERIC",
  parameter REGISTERED_OUTPUT = "NO"
) (
  // Rising-edge bus clock and active-low reset.
  input hreset_n,
  input hclk,

  // Address phase controls, write data and the ready and response handshake.
  input                 hsel,
  input      [PLEN-1:0] haddr,
  input      [XLEN-1:0] hwdata,
  output reg [XLEN-1:0] hrdata,
  input                 hwrite,
  input      [     2:0] hsize,
  input      [     2:0] hburst,
  input      [     3:0] hprot,
  input      [     1:0] htrans,
  input                 hmastlock,
  output reg            hreadyout,
  input                 hready,
  output                hresp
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

  // Write-phase controls, saved address and stall detection.
  logic               we;
  logic [BE_SIZE-1:0] be;
  logic [PLEN   -1:0] waddr;
  logic               contention;
  logic               ready;

  // Write-first bypass alignment for full-word collisions.
  logic               mem_contention;
  logic               mem_contention_reg;
  logic [XLEN   -1:0] mem_dout;
  logic [XLEN   -1:0] din_dly;
  logic [XLEN   -1:0] dout;

  // Shift the transfer mask to the addressed byte lane.
  function [BE_SIZE-1:0] gen_be;
    // Transfer size and starting byte address.
    input [2:0] transfer_size;
    input [PLEN-1:0] byte_addr;

    // Unshifted lane mask and address offset within the data word.
    logic [127:0] full_be;
    logic [  6:0] haddr_masked;
    logic [  6:0] address_offset;

    // Build the lane mask at the maximum supported width of 1024 bits.
    case (transfer_size)
      HSIZE_B1024: full_be = 128'hffff_ffff_ffff_ffff_ffff_ffff_ffff_ffff;
      HSIZE_B512:  full_be = 128'h0000_0000_0000_0000_ffff_ffff_ffff_ffff;
      HSIZE_B256:  full_be = 128'h0000_0000_0000_0000_0000_0000_ffff_ffff;
      HSIZE_B128:  full_be = 128'h0000_0000_0000_0000_0000_0000_0000_ffff;
      HSIZE_DWORD: full_be = 128'h0000_0000_0000_0000_0000_0000_0000_00ff;
      HSIZE_WORD:  full_be = 128'h0000_0000_0000_0000_0000_0000_0000_000f;
      HSIZE_HWORD: full_be = 128'h0000_0000_0000_0000_0000_0000_0000_0003;
      default:     full_be = 128'h0000_0000_0000_0000_0000_0000_0000_0001;
    endcase

    // Retain only the byte offset within the configured data width.
    case (XLEN)
      1024:    address_offset = 7'b111_1111;
      0512:    address_offset = 7'b011_1111;
      0256:    address_offset = 7'b001_1111;
      0128:    address_offset = 7'b000_1111;
      0064:    address_offset = 7'b000_0111;
      0032:    address_offset = 7'b000_0011;
      0016:    address_offset = 7'b000_0001;
      default: address_offset = 7'b000_0000;
    endcase

    // generate masked address
    haddr_masked = byte_addr[6:0] & address_offset;

    // create byte-enable
    gen_be = full_be[BE_SIZE-1:0] << haddr_masked;
  endfunction  // gen_be

  // Accept a selected write address only when the bus can advance.
  always @(posedge hclk) begin : p_write_enable
    if (hready) begin
      we <= hsel & hwrite & (htrans != HTRANS_BUSY) & (htrans != HTRANS_IDLE);
    end else begin
      we <= 1'b0;
    end
  end

  // Retain the byte mask through wait states.
  always @(posedge hclk) begin : p_byte_enables
    if (hready) begin
      be <= gen_be(hsize, haddr);
    end
  end

  // Save the address for the following write data phase.
  always @(posedge hclk) begin : p_write_address
    if (hready) begin
      waddr <= haddr;
    end
  end

  // Detect a read of the word being written in this data phase.
  assign contention = (waddr[MEM_ABITS_LSB+:MEM_ABITS] == haddr[MEM_ABITS_LSB+:MEM_ABITS]) & we & hsel &
    hready & ~hwrite & (htrans != HTRANS_BUSY) & (htrans != HTRANS_IDLE);

  // A full-word write can bypass the array. Stall on partial-word collisions.
  assign ready = ~(contention & ~&be);

  // The write uses the previous address phase and may overlap the next read.
  peripheral_spram_generic_ahb4 #(
    .ABITS(MEM_ABITS),
    .DBITS(XLEN)
  ) u_memory (
    .rst_ni(hreset_n),
    .clk_i (hclk),

    .waddr_i(waddr[MEM_ABITS_LSB+:MEM_ABITS]),
    .din_i  (hwdata),
    .we_i   (we),
    .be_i   (be),

    .raddr_i(haddr[MEM_ABITS_LSB+:MEM_ABITS]),
    .dout_o (mem_dout)
  );

  // Write-first bypass logic (integrated from 1r1w wrapper)
  assign mem_contention = we && (haddr[MEM_ABITS_LSB+:MEM_ABITS] == waddr[MEM_ABITS_LSB+:MEM_ABITS]) && (&be);

  // Delay the full-word collision flag and write data to match the synchronous read.
  always @(posedge hclk) begin : p_write_bypass
    mem_contention_reg <= mem_contention;
    din_dly            <= hwdata;
  end

  assign dout = mem_contention_reg ? din_dly : mem_dout;

  // AHB bus response
  assign hresp = HRESP_OKAY;  // always OK

  generate
    // Select direct read data or an additional output register.
    if (REGISTERED_OUTPUT == "NO") begin : gen_direct_output
      // Release the bus on reset and stall only for an unresolved byte conflict.
      always @(posedge hclk, negedge hreset_n) begin : p_ready_direct
        if (!hreset_n) begin
          hreadyout <= 1'b1;
        end else begin
          hreadyout <= ready;
        end
      end

      // Forward the bypassed word without another pipeline register.
      always @* begin : p_read_direct
        hrdata = dout;
      end
    end else begin : gen_registered_output  // Delay read data by one cycle.
      // Insert a wait cycle for a nonsequential read.
      always @(posedge hclk, negedge hreset_n) begin : p_ready_registered
        if (!hreset_n) begin
          hreadyout <= 1'b1;
        end else if (htrans == HTRANS_NONSEQ && !hwrite) begin
          hreadyout <= 1'b0;
        end else begin
          hreadyout <= 1'b1;
        end
      end

      // Capture the read data on an accepted transfer.
      always @(posedge hclk) begin : p_read_registered
        if (hready) begin
          hrdata <= dout;
        end
      end
    end
  endgenerate
endmodule
