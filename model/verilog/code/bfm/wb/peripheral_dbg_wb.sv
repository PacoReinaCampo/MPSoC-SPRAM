// Wishbone Classic bus functional model with a ready/valid command interface.
// Submit one command at a time. REQ_ADDR is a byte address and REQ_SIZE is log2(bytes).
// Request and response data are right justified. The model selects the bus byte lanes.
// Hold REQ_VALID and its payload until REQ_READY. Hold the response until RESP_READY.
// Response codes are 0 for success, 1 for a protocol error and 2 for a target error.
// The bus pins can connect to the optional reference target included below.
// Each command runs on the supplied protocol clock.
module peripheral_dbg_wb #(
  // Select word addresses instead of byte addresses when set to one.
  parameter int WB_WORD_ADDRESSING = 0
) (
  // Rising-edge clock and active-high synchronous reset.
  input logic clk_i,
  input logic rst_i,

  // Host command and response channels.
  input  logic        req_valid,
  output logic        req_ready,
  input  logic        req_write,
  input  logic [31:0] req_addr,
  input  logic [ 1:0] req_size,
  input  logic [31:0] req_wdata,
  output logic        resp_valid,
  input  logic        resp_ready,
  output logic [ 1:0] resp_code,
  output logic [31:0] resp_rdata,

  // Drive the bus request and sample the target response.
  output logic [31:0] adr_i,
  output logic [31:0] dat_i,
  output logic [ 3:0] sel_i,
  output logic        we_i,
  output logic        cyc_i,
  output logic        stb_i,
  input  logic [31:0] dat_o,
  input  logic        ack_o,
  input  logic        err_o
);

  // Host response codes for successful, malformed and failed transfers.
  localparam logic [1:0] OKAY = 2'd0;
  localparam logic [1:0] PROTOCOL = 2'd1;
  localparam logic [1:0] TARGET_ERROR = 2'd2;

  // Right-justified command data.
  typedef logic [31:0] word_t;

  // Request, bus transfer and response phases.
  typedef enum int {
    STATE_IDLE,
    STATE_RESPONSE,
    STATE_TRANSFER
  } state_t;

  // Registered phase of the active command.
  state_t          state;
  // Saved byte address, transfer attributes and response payload.
  logic   [32-1:0] address;
  logic   [ 2-1:0] size_code;
  logic   [32-1:0] payload;
  logic   [ 4-1:0] strobe;
  logic   [ 2-1:0] response_code;
  logic   [32-1:0] response_data;
  logic            write_request;

  // Translate the abstract transfer size and byte address to bus byte enables.
  function automatic logic [3:0] select_lanes(input logic [1:0] size,  // Log2 of bytes per transfer
                                              input word_t addr  // Byte address
                                                );
    case (size)
      0:       return 4'b0001 << addr[1:0];
      1:       return 4'b0011 << addr[1:0];
      2:       return 4'b1111;
      default: return 4'b0000;
    endcase
  endfunction

  // Select the low byte, halfword or word specified by the transfer size.
  function automatic word_t data_mask(
    input logic [1:0] size  // Base-two logarithm of the requested byte count.
      );
    case (size)
      0:       return 32'h000000FF;
      1:       return 32'h0000FFFF;
      default: return 32'hFFFFFFFF;
    endcase
  endfunction

  // Shift the addressed lanes to bit zero and discard bytes outside the transfer.
  function automatic word_t unpack_data(input word_t data,  // Data from the addressed bus word
                                        input word_t addr,  // Byte address
                                        input logic [1:0] size  // Log2 of bytes per transfer
                                          );
    return (data >> {addr[1:0], 3'b000}) & data_mask(size);
  endfunction

  // Check transfer size, address alignment and unused write data bits.
  function automatic logic valid_command(input word_t addr,  // Byte address
                                         input word_t data,  // Transfer payload
                                         input logic [1:0] size,  // Log2 of bytes per transfer
                                         input logic wr  // Write request flag
                                           );
    return size != 2'b11 && (size != 2'b01 || !addr[0]) && (size != 2'b10 || addr[1:0] == 2'b00) &&
      (!wr || (data & ~data_mask(size)) == 0);
  endfunction

  // Reject unsupported configuration values before driving transactions.
  initial begin : p_check_parameters
    // Addressing mode selects byte or word indexing.
    a_address_mode :
    assert (WB_WORD_ADDRESSING == 0 || WB_WORD_ADDRESSING == 1)
    else $fatal(1, "WB_WORD_ADDRESSING must be 0 or 1");
  end

  // Derive bus outputs from the latched command and the current handshake phase.
  always_comb begin : p_drive_bus
    req_ready  = '0;
    resp_valid = '0;
    resp_code  = '0;
    resp_rdata = '0;
    adr_i      = '0;
    dat_i      = '0;
    sel_i      = '0;
    we_i       = '0;
    cyc_i      = '0;
    stb_i      = '0;

    if ((rst_i == 1'd0)) begin
      case (state)
        STATE_IDLE: begin
          req_ready = 1'd1;
        end
        STATE_RESPONSE: begin
          resp_valid = 1'd1;
          resp_code  = response_code;
          resp_rdata = response_data;
        end
        STATE_TRANSFER: begin
          cyc_i = 1'd1;
          stb_i = 1'd1;
          we_i  = write_request;
          dat_i = payload;
          sel_i = strobe;
          if ((WB_WORD_ADDRESSING == 1)) begin
            adr_i = {2'b00, address[31:2]};
          end else begin
            adr_i = {address[31:2], 2'b00};
          end
        end
      endcase
    end
  end

  // Latch an accepted command once and retain its response until consumed.
  always_ff @(posedge clk_i) begin : p_command_state
    if ((rst_i == 1'd1)) begin
      state         <= STATE_IDLE;
      address       <= 32'd0;
      size_code     <= 2'd0;
      payload       <= 32'd0;
      strobe        <= 4'd0;
      response_code <= OKAY;
      response_data <= 32'd0;
      write_request <= 1'd0;
    end else begin
      case (state)
        STATE_IDLE: begin
          if ((req_valid == 1'd1)) begin
            if (valid_command(req_addr, req_wdata, req_size, req_write)) begin
              address       <= req_addr;
              size_code     <= req_size;
              payload       <= req_wdata << {req_addr[1:0], 3'b000};
              strobe        <= select_lanes(req_size, req_addr);
              write_request <= req_write;
              state         <= STATE_TRANSFER;
            end else begin
              response_code <= PROTOCOL;
              response_data <= '0;
              state         <= STATE_RESPONSE;
            end
          end
        end
        STATE_RESPONSE: begin
          if ((resp_ready == 1'd1)) begin
            state <= STATE_IDLE;
          end
        end
        STATE_TRANSFER: begin
          if (((ack_o == 1'd1) || (err_o == 1'd1))) begin
            if ((err_o == 1'd1)) begin
              response_code <= TARGET_ERROR;
              response_data <= '0;
              state         <= STATE_RESPONSE;
            end else begin
              if ((write_request == 1'd1)) begin
                response_code <= OKAY;
                response_data <= '0;
                state         <= STATE_RESPONSE;
              end else begin
                response_code <= OKAY;
                response_data <= unpack_data(dat_o, address, size_code);
                state         <= STATE_RESPONSE;
              end
            end
          end
        end
      endcase
    end
  end
endmodule

// Optional Wishbone Classic reference target for the BFM.
// The default window contains eight 32-bit registers. Reset clears their contents.
// Byte addresses select a word and the lanes within it.
module peripheral_bfm_target_wb #(
  // Memory depth, address units and base byte address.
  parameter int          DEPTH_WORDS        = 8,
  parameter int          WB_WORD_ADDRESSING = 0,
  parameter logic [31:0] BASE_ADDR          = 32'h00000000
) (
  // Rising-edge clock and active-high synchronous reset.
  input logic clk_i,
  input logic rst_i,

  // Wishbone bus interface.
  input  logic [31:0] adr_i,
  input  logic [31:0] dat_i,
  input  logic [ 3:0] sel_i,
  input  logic        we_i,
  input  logic        cyc_i,
  input  logic        stb_i,
  output logic [31:0] dat_o,
  output logic        ack_o,
  output logic        err_o
);

  // Size of the decoded address window in bytes.
  localparam int WINDOW_SIZE = DEPTH_WORDS * 4;

  // Convert internal access status into the protocol response.
  localparam int RESP_OKAY = 0;
  localparam int RESP_SLVERR = 2;
  localparam int RESP_DECERR = 3;

  // One 32-bit word per entry, indexed from the configured base address.
  typedef logic [31:0] word_t;
  // The array has exactly DEPTH_WORDS entries, including non-power-of-two depths.
  typedef word_t ram_t[0:DEPTH_WORDS-1];

  // Protocol state and the write scheduled for the next active clock edge.
  typedef struct packed {
    // One staged write. A bus adapter commits it only when the transfer completes.
    int write_index;
    int write_mask;
    word_t write_data;

  } state_t;

  // A memory access returns data together with a response code.
  typedef struct packed {
    // Masked read value and access status.
    word_t data;
    int err;
  } result_t;

  // The reference register bank is cleared by the bus clock during reset.
  ram_t ram;

  // Registered protocol state and combinational update.
  state_t current_state;
  state_t next_state;

  // Convert an integer to the unsigned 32-bit bus representation.
  function automatic word_t word(
    input int n  // Signed integer value to reinterpret as a word.
      );
    return word_t'(n);
  endfunction

  // Shift within a word so that bits above bit 31 are discarded.
  function automatic word_t shl(input word_t v,  // Source word
                                input int n  // Shift count in bits
                                  );
    return v << n;
  endfunction

  // Convert a binary exponent into a power of two.
  function automatic int pow2(
    input int n  // Shift count applied to the 32-bit unit value.
      );
    return 32'd1 << n;
  endfunction

  // Extract a bit field starting at the specified low bit.
  function automatic int field(input word_t v,  // Source word
                               input int lo,  // Least significant bit
                               input int width  // Field width in bits
                                 );
    return int'((v >> lo) & ((32'h1 << width) - 1));
  endfunction

  // Return the selected bit as an integer.
  function automatic int bitval(input int n,  // Integer value
                                input int k  // Bit position
                                  );
    return (n >> k) & 1;
  endfunction

  // Test whether the mask includes the selected bit.
  function automatic bit has(input int n,  // Bit mask
                             input int k  // Bit position
                               );
    return bitval(n, k) == 1;
  endfunction

  // Expand each byte enable into eight adjacent mask bits.
  function automatic word_t byte_mask(
    input int m  // One enable bit per byte, least significant byte first.
      );
    // Accumulate the expanded lane masks.
    word_t v;
    v = word(0);
    for (int k = 0; k < 4; k++) begin
      if (has(m, k)) begin
        v = (v | shl(word(255), (8 * k)));
      end
    end
    return v;
  endfunction

  // Intersect the two integer bit masks.
  function automatic int iand(input int a,  // First bit mask
                              input int b  // Second bit mask
                                );
    return a & b;
  endfunction

  // Return the enabled byte lanes, or zero for an unsupported or misaligned access.
  function automatic int lanes(input word_t addr,  // Byte address
                               input int size  // Log2 of bytes per transfer
                                 );
    // Byte offset and transfer length within the word.
    int lo;
    int n;
    if (((size < 0) || (size > 2))) begin
      return 0;
    end
    lo = field(addr, 0, 2);
    n  = pow2(size);
    if ((iand(lo, (n - 1)) != 0)) begin
      return 0;
    end
    return ((pow2(n) - 1) * pow2(lo));
  endfunction

  // Reject byte addresses whose unsigned offset lies outside the memory window.
  function automatic int decode(
    input word_t addr  // Absolute byte address within the bus address space.
      );
    // Unsigned distance from the base, measured in bytes.
    word_t delta;
    delta = addr - BASE_ADDR;
    if (delta >= word(WINDOW_SIZE)) return -1;
    return int'(delta >> 2);
  endfunction

  // Service one read or stage one byte-enabled write to the single memory port.
  // The bus adapter separately checks protocol-specific alignment and strobes.
  task automatic access_ram(inout state_t s,  // Candidate protocol state
                            const ref ram_t CONTENTS,  // Read-only memory array
                            input word_t addr,  // Byte address
                            input int wr,  // Write request flag
                            input word_t data,  // Positioned write data
                            input int mask,  // Selected byte lanes
                            output result_t result  // Read value and status
                              );
    // Decoded word index, negative for an out-of-range address.
    int index;
    result = '{data: '0, err: RESP_OKAY};
    index  = decode(addr);
    if (index < 0) result.err = RESP_DECERR;
    else if (wr == 0) result.data = CONTENTS[index] & byte_mask(mask);
    else begin
      s.write_index = index;
      s.write_mask  = mask;
      s.write_data  = data;
    end
  endtask

  // Clear pending transfers, responses and staged writes.
  function automatic state_t reset_state();
    return '0;
  endfunction

  // Validate the RAM configuration at simulation start.
  initial begin : p_check_parameters
    // A word-aligned base keeps byte lanes inside their addressed word.
    a_word_alignment :
    assert (BASE_ADDR[1:0] == 2'b00)
    else $fatal(1, "BASE_ADDR must be word aligned");
    // Use an extra bit so a window that wraps past the last byte is detected.
    a_address_limit :
    assert (33'(BASE_ADDR) + 33'(WINDOW_SIZE) <= 33'h100000000)
    else $fatal(1, "RAM window exceeds the address space");
    // Addressing mode selects byte or word indexing.
    a_address_mode :
    assert (WB_WORD_ADDRESSING == 0 || WB_WORD_ADDRESSING == 1)
    else $fatal(1, "WB_WORD_ADDRESSING must be 0 or 1");
  end

  // Commit only the selected lanes at the clock edge. Read data is captured
  // by the bus adapter where the protocol requires a buffered response.
  always_ff @(posedge clk_i) begin : p_memory_write
    if (rst_i == 1'b1) begin
      for (int index = 0; index < DEPTH_WORDS; index++) ram[index] <= '0;
    end else begin
      for (int lane = 0; lane < 4; lane++) begin
        if (has(next_state.write_mask, lane))
          ram[next_state.write_index][8*lane+:8] <= next_state.write_data[8*lane+:8];
      end
    end
  end

  // Drive bus outputs and compute the next state from the current clock cycle.
  always_comb begin : p_next_logic
    // Working copy of the pending transaction and write enables.
    state_t  s;
    result_t res;
    word_t   addr;
    bit      valid;
    int      p_rst_i;
    word_t   p_adr_i;
    word_t   p_dat_i;
    int      p_sel_i;
    int      p_we_i;
    int      p_cyc_i;
    int      p_stb_i;
    word_t   p_dat_o;
    int      p_ack_o;
    int      p_err_o;

    p_rst_i      = int'(rst_i);
    p_adr_i      = adr_i;
    p_dat_i      = dat_i;
    p_sel_i      = int'(sel_i);
    p_we_i       = int'(we_i);
    p_cyc_i      = int'(cyc_i);
    p_stb_i      = int'(stb_i);
    p_dat_o      = word(0);
    p_ack_o      = 0;
    p_err_o      = 0;
    s            = current_state;
    s.write_mask = 0;
    res.data     = word(0);
    res.err      = RESP_OKAY;
    if ((p_rst_i == 1)) begin
      s = reset_state();
    end else begin

      // Classic Wishbone: ACK or ERR terminates the selected transfer at the edge.
      if (((p_cyc_i == 1) && (p_stb_i == 1))) begin
        addr     = p_adr_i;
        res.err  = RESP_SLVERR;
        res.data = word(0);
        valid    = 1'b1;
        // Convert a word address to bytes and reject overflow.
        if ((WB_WORD_ADDRESSING == 1)) begin
          if ((field(addr, 30, 2) != 0)) begin
            valid = 1'b0;
          end
          addr = shl(addr, 2);
        end
        if ((valid && (lanes(addr, 2) != 0))) begin
          access_ram(s, ram, addr, p_we_i, p_dat_i, p_sel_i, res);
        end
        p_dat_o = res.data;
        if ((res.err == RESP_OKAY)) begin
          p_ack_o = 1;
        end else begin
          p_err_o = 1;
        end
      end
    end

    // Publish the updated state and interface outputs.
    next_state = s;
    dat_o      = p_dat_o;
    ack_o      = (p_ack_o != 0);
    err_o      = (p_err_o != 0);
  end

  // Commit the next state on the clock edge and apply the interface reset.
  always_ff @(posedge clk_i) begin : p_state_register
    if (rst_i == 1'b1) current_state <= reset_state();
    else current_state <= next_state;
  end
endmodule
