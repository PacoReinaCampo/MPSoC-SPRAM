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
//              AMBA4 AXI4 Bus Interface                                      //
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

// Connect the fixed-width Vivado IP pins to the AXI4 RAM controller.
module peripheral_spram_axi4_verilog (
  // Global Signals
  input wire s_axi_aclk,
  input wire s_axi_aresetn,

  // Write Address Channel
  input  wire [ 9:0] s_axi_awid,
  input  wire [12:0] s_axi_awaddr,
  input  wire [ 7:0] s_axi_awlen,
  input  wire [ 2:0] s_axi_awsize,
  input  wire [ 1:0] s_axi_awburst,
  input  wire        s_axi_awlock,
  input  wire [ 3:0] s_axi_awcache,
  input  wire [ 2:0] s_axi_awprot,
  input  wire [ 3:0] s_axi_awqos,
  input  wire [ 3:0] s_axi_awregion,
  input  wire [ 9:0] s_axi_awuser,
  input  wire        s_axi_awvalid,
  output wire        s_axi_awready,

  // Write Data Channel
  input  wire [63:0] s_axi_wdata,
  input  wire [ 7:0] s_axi_wstrb,
  input  wire        s_axi_wlast,
  input  wire [ 9:0] s_axi_wuser,
  input  wire        s_axi_wvalid,
  output wire        s_axi_wready,

  // Write Response Channel
  output wire [9:0] s_axi_bid,
  output wire [1:0] s_axi_bresp,
  output wire [9:0] s_axi_buser,
  output wire       s_axi_bvalid,
  input  wire       s_axi_bready,

  // Read Address Channel
  input  wire [ 9:0] s_axi_arid,
  input  wire [12:0] s_axi_araddr,
  input  wire [ 7:0] s_axi_arlen,
  input  wire [ 2:0] s_axi_arsize,
  input  wire [ 1:0] s_axi_arburst,
  input  wire        s_axi_arlock,
  input  wire [ 3:0] s_axi_arcache,
  input  wire [ 2:0] s_axi_arprot,
  input  wire [ 3:0] s_axi_arqos,
  input  wire [ 3:0] s_axi_arregion,
  input  wire [ 9:0] s_axi_aruser,
  input  wire        s_axi_arvalid,
  output wire        s_axi_arready,

  // Read Data Channel
  output wire [ 9:0] s_axi_rid,
  output wire [63:0] s_axi_rdata,
  output wire [ 1:0] s_axi_rresp,
  output wire        s_axi_rlast,
  output wire [ 9:0] s_axi_ruser,
  output wire        s_axi_rvalid,
  input  wire        s_axi_rready
);

  // 1024 words of 64 bits in an 8 KiB address window.
  peripheral_spram_axi4 #(
    .AXI_ADDR_WIDTH(13)
  ) u_peripheral (
    .clk_i        (s_axi_aclk),
    .rst_ni       (s_axi_aresetn),
    .axi_aw_id    (s_axi_awid),
    .axi_aw_addr  (s_axi_awaddr),
    .axi_aw_len   (s_axi_awlen),
    .axi_aw_size  (s_axi_awsize),
    .axi_aw_burst (s_axi_awburst),
    .axi_aw_lock  (s_axi_awlock),
    .axi_aw_cache (s_axi_awcache),
    .axi_aw_prot  (s_axi_awprot),
    .axi_aw_qos   (s_axi_awqos),
    .axi_aw_region(s_axi_awregion),
    .axi_aw_user  (s_axi_awuser),
    .axi_aw_valid (s_axi_awvalid),
    .axi_aw_ready (s_axi_awready),
    .axi_w_data   (s_axi_wdata),
    .axi_w_strb   (s_axi_wstrb),
    .axi_w_last   (s_axi_wlast),
    .axi_w_user   (s_axi_wuser),
    .axi_w_valid  (s_axi_wvalid),
    .axi_w_ready  (s_axi_wready),
    .axi_b_id     (s_axi_bid),
    .axi_b_resp   (s_axi_bresp),
    .axi_b_user   (s_axi_buser),
    .axi_b_valid  (s_axi_bvalid),
    .axi_b_ready  (s_axi_bready),
    .axi_ar_id    (s_axi_arid),
    .axi_ar_addr  (s_axi_araddr),
    .axi_ar_len   (s_axi_arlen),
    .axi_ar_size  (s_axi_arsize),
    .axi_ar_burst (s_axi_arburst),
    .axi_ar_lock  (s_axi_arlock),
    .axi_ar_cache (s_axi_arcache),
    .axi_ar_prot  (s_axi_arprot),
    .axi_ar_qos   (s_axi_arqos),
    .axi_ar_region(s_axi_arregion),
    .axi_ar_user  (s_axi_aruser),
    .axi_ar_valid (s_axi_arvalid),
    .axi_ar_ready (s_axi_arready),
    .axi_r_id     (s_axi_rid),
    .axi_r_data   (s_axi_rdata),
    .axi_r_resp   (s_axi_rresp),
    .axi_r_last   (s_axi_rlast),
    .axi_r_user   (s_axi_ruser),
    .axi_r_valid  (s_axi_rvalid),
    .axi_r_ready  (s_axi_rready)
  );
endmodule
