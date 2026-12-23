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

// Serialize AXI bursts onto the memory port, giving simultaneous reads priority.
module peripheral_spram_axi4 #(
  // AXI channel widths and number of word address bits used by RAM.
  parameter AXI_ID_WIDTH   = 10,
  parameter AXI_ADDR_WIDTH = 64,
  parameter AXI_DATA_WIDTH = 64,
  parameter AXI_STRB_WIDTH = 8,
  parameter AXI_USER_WIDTH = 10,
  // Address bits required to index all memory words.
  parameter MEM_ABITS      = 10
) (
  // Rising-edge bus clock and active-low reset.
  input logic clk_i,  // Clock
  input logic rst_ni, // Asynchronous reset active low

  // Write address and burst attributes with their acceptance handshake.
  input  logic [AXI_ID_WIDTH    -1:0] axi_aw_id,
  input  logic [AXI_ADDR_WIDTH  -1:0] axi_aw_addr,
  input  logic [                 7:0] axi_aw_len,
  input  logic [                 2:0] axi_aw_size,
  input  logic [                 1:0] axi_aw_burst,
  input  logic                        axi_aw_lock,
  input  logic [                 3:0] axi_aw_cache,
  input  logic [                 2:0] axi_aw_prot,
  input  logic [                 3:0] axi_aw_qos,
  input  logic [                 3:0] axi_aw_region,
  input  logic [AXI_USER_WIDTH  -1:0] axi_aw_user,
  input  logic                        axi_aw_valid,
  output logic                        axi_aw_ready,

  // Read address and burst attributes with their acceptance handshake.
  input  logic [AXI_ID_WIDTH    -1:0] axi_ar_id,
  input  logic [AXI_ADDR_WIDTH  -1:0] axi_ar_addr,
  input  logic [                 7:0] axi_ar_len,
  input  logic [                 2:0] axi_ar_size,
  input  logic [                 1:0] axi_ar_burst,
  input  logic                        axi_ar_lock,
  input  logic [                 3:0] axi_ar_cache,
  input  logic [                 2:0] axi_ar_prot,
  input  logic [                 3:0] axi_ar_qos,
  input  logic [                 3:0] axi_ar_region,
  input  logic [AXI_USER_WIDTH  -1:0] axi_ar_user,
  input  logic                        axi_ar_valid,
  output logic                        axi_ar_ready,

  // Write beats with byte strobes and end-of-burst indication.
  input  logic [AXI_DATA_WIDTH  -1:0] axi_w_data,
  input  logic [AXI_STRB_WIDTH  -1:0] axi_w_strb,
  input  logic                        axi_w_last,
  input  logic [AXI_USER_WIDTH  -1:0] axi_w_user,
  input  logic                        axi_w_valid,
  output logic                        axi_w_ready,

  // Read response with the request ID and last-beat indication.
  output logic [AXI_ID_WIDTH    -1:0] axi_r_id,
  output logic [AXI_DATA_WIDTH  -1:0] axi_r_data,
  output logic [                 1:0] axi_r_resp,
  output logic                        axi_r_last,
  output logic [AXI_USER_WIDTH  -1:0] axi_r_user,
  output logic                        axi_r_valid,
  input  logic                        axi_r_ready,

  // Write response held until the master accepts it.
  output logic [AXI_ID_WIDTH    -1:0] axi_b_id,
  output logic [                 1:0] axi_b_resp,
  output logic [AXI_USER_WIDTH  -1:0] axi_b_user,
  output logic                        axi_b_valid,
  input  logic                        axi_b_ready
);

  // Address bits below the memory word index select byte lanes.
  localparam LOG_NR_BYTES = $clog2(AXI_DATA_WIDTH / 8);

  // AXI has the following rules governing the use of bursts:
  // - for wrapping bursts, the burst length must be 2, 4, 8, or 16
  // - a burst must not cross a 4KB address boundary
  // - early termination of bursts is not supported.
  typedef enum logic [1:0] {
    FIXED = 2'b00,
    INCR  = 2'b01,
    WRAP  = 2'b10
  } axi_burst_t;

  // Request attributes retained from the accepted read or write address.
  typedef struct packed {
    // ID, starting byte address, length, transfer size and burst mode.
    logic [AXI_ID_WIDTH  -1:0] id;
    logic [AXI_ADDR_WIDTH-1:0] addr;
    logic [7:0]                len;
    logic [2:0]                size;
    axi_burst_t                burst;
  } ax_req_t;

  // The controller services a single burst at a time.
  typedef enum logic [2:0] {
    STATE_IDLE,
    STATE_READ,
    STATE_WRITE,
    STATE_SEND_B,
    STATE_WAIT_WVALID
  } state_t;

  // Registered burst state and combinational updates.
  state_t                       state_d;
  state_t                       state_q;
  ax_req_t                      ax_req_d;
  ax_req_t                      ax_req_q;
  // Current and next beat address and transfer count.
  logic    [AXI_ADDR_WIDTH-1:0] req_addr_d;
  logic    [AXI_ADDR_WIDTH-1:0] req_addr_q;
  logic    [               7:0] cnt_d;
  logic    [               7:0] cnt_q;

  // Memory request, byte strobes, address and data in both directions.
  logic                        req_int;
  logic                        we_int;
  logic [AXI_DATA_WIDTH/8-1:0] be_int;
  logic [AXI_ADDR_WIDTH  -1:0] addr_int;
  logic [AXI_DATA_WIDTH  -1:0] data_i_int;
  logic [AXI_DATA_WIDTH  -1:0] data_o_int;

  // Compute the byte address of the next fixed, incrementing or wrapping beat.
  function automatic logic [AXI_ADDR_WIDTH-1:0] next_address(input logic [AXI_ADDR_WIDTH-1:0] addr,  // Byte address
                                                             input logic [7:0] len,  // Beat count minus one
                                                             input logic [2:0] size,  // Log2 of bytes per transfer
                                                             input axi_burst_t burst  // Burst mode
                                                               );
    // Beat size, wrapping mask and aligned next address.
    logic [AXI_ADDR_WIDTH-1:0] step;
    logic [AXI_ADDR_WIDTH-1:0] mask;
    logic [AXI_ADDR_WIDTH-1:0] next_addr;

    // Align the next beat to the transfer size, not the bus width.
    step      = 1 << size;
    next_addr = (addr & ~(step - 1'b1)) + step;
    // For aligned WRAP transfers, only the bits selected by AxLEN change.
    mask      = len << size;
    case (burst)
      FIXED:   next_address = addr;
      WRAP:    next_address = (addr & ~mask) | (next_addr & mask);
      default: next_address = next_addr;
    endcase
  endfunction

  // Select reads before writes and advance the burst on accepted beats.
  always_comb begin : p_burst_control
    // Transaction attributes
    // default assignments
    state_d      = state_q;
    ax_req_d     = ax_req_q;
    req_addr_d   = req_addr_q;
    cnt_d        = cnt_q;
    // Memory default assignments
    data_o_int   = axi_w_data;
    be_int       = axi_w_strb;
    we_int       = 1'b0;
    req_int      = 1'b0;
    addr_int     = '0;
    // AXI assignments
    // request
    axi_aw_ready = 1'b0;
    axi_ar_ready = 1'b0;
    // read response channel
    axi_r_valid  = 1'b0;
    axi_r_data   = data_i_int;
    axi_r_resp   = '0;
    axi_r_last   = 1'b0;
    axi_r_id     = ax_req_q.id;
    axi_r_user   = '0;
    // slave write data channel
    axi_w_ready  = 1'b0;
    // write response channel
    axi_b_valid  = 1'b0;
    axi_b_resp   = '0;
    axi_b_id     = '0;
    axi_b_user   = '0;

    case (state_q)
      STATE_IDLE: begin
        // Wait for a read or write
        // Read
        if (axi_ar_valid) begin
          axi_ar_ready = 1'b1;
          // sample ax
          ax_req_d     = {axi_ar_id, axi_ar_addr, axi_ar_len, axi_ar_size, axi_ar_burst};
          state_d      = STATE_READ;
          // we can request the first address, this saves us time
          req_int      = 1'b1;
          addr_int     = axi_ar_addr;
          // save the address
          req_addr_d   = axi_ar_addr;
          // Count the first issued beat
          cnt_d        = 8'd1;
          // Write
        end else if (axi_aw_valid) begin
          axi_aw_ready = 1'b1;
          axi_w_ready  = 1'b1;
          addr_int     = axi_aw_addr;
          req_addr_d   = axi_aw_addr;
          // sample ax
          ax_req_d     = {axi_aw_id, axi_aw_addr, axi_aw_len, axi_aw_size, axi_aw_burst};
          // we've got our first w_valid so start the write process
          if (axi_w_valid) begin
            req_int = 1'b1;
            we_int  = 1'b1;
            state_d = (axi_w_last) ? STATE_SEND_B : STATE_WRITE;
            cnt_d   = 8'd1;
            // we still have to wait for the first w_valid to arrive
          end else begin
            state_d = STATE_WAIT_WVALID;
          end
        end
      end

      // ~> we are still missing a w_valid
      STATE_WAIT_WVALID: begin
        axi_w_ready = 1'b1;
        addr_int    = ax_req_q.addr;
        // we can now make our first request
        if (axi_w_valid) begin
          req_int = 1'b1;
          we_int  = 1'b1;
          state_d = (axi_w_last) ? STATE_SEND_B : STATE_WRITE;
          cnt_d   = 8'd1;
        end
      end

      STATE_READ: begin
        // keep request to memory high
        req_int     = 1'b1;
        addr_int    = req_addr_q;
        // send the response
        axi_r_valid = 1'b1;
        axi_r_data  = data_i_int;
        axi_r_id    = ax_req_q.id;
        axi_r_last  = (cnt_q == (ax_req_q.len + 8'd1));

        // check that the master is ready, the slave must not wait on this
        if (axi_r_ready) begin
          addr_int = next_address(req_addr_q, ax_req_q.len, ax_req_q.size, ax_req_q.burst);
          // we need to change the address here for the upcoming request
          // Return to idle after the last accepted beat.
          if (axi_r_last) begin
            state_d = STATE_IDLE;
            // we already got everything
            req_int = 1'b0;
          end
          // save the request address for the next cycle
          req_addr_d = addr_int;
          // increment beat counter as the master has consumed the read data
          cnt_d      = cnt_q + 8'd1;
        end
      end

      // ~> we already wrote the first word here
      STATE_WRITE: begin
        axi_w_ready = 1'b1;

        // consume a word here
        if (axi_w_valid) begin
          req_int    = 1'b1;
          we_int     = 1'b1;
          addr_int   = next_address(req_addr_q, ax_req_q.len, ax_req_q.size, ax_req_q.burst);
          // save the request address for the next cycle
          req_addr_d = addr_int;
          // increment beat counter
          cnt_d      = cnt_q + 8'd1;

          if (axi_w_last) begin
            state_d = STATE_SEND_B;
          end
        end
      end

      // ~> send a write acknowledge back
      STATE_SEND_B: begin
        axi_b_valid = 1'b1;
        axi_b_id    = ax_req_q.id;
        if (axi_b_ready) begin
          state_d = STATE_IDLE;
        end
      end

      default: begin
        state_d = STATE_IDLE;
      end
    endcase
  end

  // Capture the request and beat count or return to idle on asynchronous reset.
  always_ff @(posedge clk_i or negedge rst_ni) begin : p_burst_registers
    if (~rst_ni) begin
      state_q    <= STATE_IDLE;
      ax_req_q   <= '0;
      req_addr_q <= '0;
      cnt_q      <= '0;
    end else begin
      state_q    <= state_d;
      ax_req_q   <= ax_req_d;
      req_addr_q <= req_addr_d;
      cnt_q      <= cnt_d;
    end
  end

  // Discard the byte offset before presenting each beat to the RAM.
  peripheral_spram_generic_axi4 #(
    .AXI_ADDR_WIDTH(MEM_ABITS),
    .AXI_DATA_WIDTH(AXI_DATA_WIDTH)
  ) u_memory (
    .rst_ni(rst_ni),
    .clk_i (clk_i),

    .req_i(req_int),
    .we_i (we_int),

    .be_i(be_int),

    .addr_i(addr_int[MEM_ABITS+LOG_NR_BYTES-1:LOG_NR_BYTES]),
    .data_i(data_o_int),

    .data_o(data_i_int)
  );

endmodule  // peripheral_spram_axi4
