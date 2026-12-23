// AHB4 bus functional model with a ready/valid command interface.
// Submit one command at a time. REQ_ADDR is a byte address and REQ_SIZE is log2(bytes).
// Request and response data are right justified. The model selects the bus byte lanes.
// Hold REQ_VALID and its payload until REQ_READY. Hold the response until RESP_READY.
// Response codes are 0 for success, 1 for a protocol error and 2 for a target error.
// The bus pins can connect to the optional reference target included below.
// Each command runs on the supplied protocol clock.
module peripheral_dbg_ahb4 (
  // Rising-edge clock and active-low synchronous reset.
  input logic hclk,
  input logic hresetn,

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
  output logic        hsel,
  output logic [31:0] haddr,
  output logic [ 1:0] htrans,
  output logic        hwrite,
  output logic [ 2:0] hsize,
  output logic [ 2:0] hburst,
  output logic [ 3:0] hprot,
  output logic        hmastlock,
  output logic [31:0] hwdata,
  output logic        hready,
  input  logic [31:0] hrdata,
  input  logic        hreadyout,
  input  logic        hresp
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
    STATE_ADDRESS_PHASE,
    STATE_DATA_PHASE
  } state_t;

  // Registered phase of the active command.
  state_t          state;
  // Saved byte address, transfer attributes and response payload.
  logic   [32-1:0] address;
  logic   [ 2-1:0] size_code;
  logic   [32-1:0] payload;
  logic   [ 2-1:0] response_code;
  logic   [32-1:0] response_data;
  logic            write_request;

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

  // In a point-to-point connection, HREADY follows the selected target.
  assign hready = hresetn && hreadyout;

  // Derive bus outputs from the latched command and the current handshake phase.
  always_comb begin : p_drive_bus
    req_ready  = '0;
    resp_valid = '0;
    resp_code  = '0;
    resp_rdata = '0;
    hsel       = '0;
    haddr      = '0;
    htrans     = '0;
    hwrite     = '0;
    hsize      = '0;
    hburst     = '0;
    hprot      = '0;
    hmastlock  = '0;
    hwdata     = '0;

    if ((hresetn == 1'd1)) begin
      case (state)
        STATE_IDLE: begin
          req_ready = 1'd1;
        end
        STATE_RESPONSE: begin
          resp_valid = 1'd1;
          resp_code  = response_code;
          resp_rdata = response_data;
        end
        STATE_ADDRESS_PHASE: begin
          // Keep NONSEQ and its address controls stable until HREADY.
          hsel   = 1'd1;
          htrans = 2'd2;
          haddr  = address;
          hwrite = write_request;
          hsize  = {1'b0, size_code};
        end
        STATE_DATA_PHASE: begin
          hwdata = payload;
        end
      endcase
    end
  end

  // Latch an accepted command once and retain its response until consumed.
  always_ff @(posedge hclk) begin : p_command_state
    if ((hresetn == 1'd0)) begin
      state         <= STATE_IDLE;
      address       <= 32'd0;
      size_code     <= 2'd0;
      payload       <= 32'd0;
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
              write_request <= req_write;
              state         <= STATE_ADDRESS_PHASE;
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
        STATE_ADDRESS_PHASE: begin
          if ((hreadyout == 1'd1)) begin
            state <= STATE_DATA_PHASE;
          end
        end
        STATE_DATA_PHASE: begin
          // Sample ERROR only on the completing cycle of the AHB response.
          if ((hreadyout == 1'd1)) begin
            if ((hresp == 1'd1)) begin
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
                response_data <= unpack_data(hrdata, address, size_code);
                state         <= STATE_RESPONSE;
              end
            end
          end
        end
      endcase
    end
  end
endmodule

// Optional AHB4 reference target for the BFM.
// The default window contains eight 32-bit registers. Reset clears their contents.
// Byte addresses select a word and the lanes within it.
module peripheral_bfm_target_ahb4 #(
  // Depth in 32-bit words and base byte address.
  parameter int          DEPTH_WORDS = 8,
  parameter logic [31:0] BASE_ADDR   = 32'h00000000
) (
  // Rising-edge clock and active-low asynchronous transaction reset.
  input logic hclk,
  input logic hresetn,

  // AHB4 address and control phase.
  input logic        hsel,
  input logic [31:0] haddr,
  input logic [ 1:0] htrans,
  input logic        hwrite,
  input logic [ 2:0] hsize,
  input logic [ 2:0] hburst,
  input logic [ 3:0] hprot,
  input logic        hmastlock,

  // AHB4 data phase and response.
  input  logic [31:0] hwdata,
  input  logic        hready,
  output logic [31:0] hrdata,
  output logic        hreadyout,
  output logic        hresp
);

  // Size of the decoded address window in bytes.
  localparam int WINDOW_SIZE = DEPTH_WORDS * 4;

  // Convert internal access status into the protocol response.
  localparam int RESP_OKAY = 0;
  localparam int RESP_SLVERR = 2;
  localparam int RESP_DECERR = 3;

  // Bus protocol encodings.
  localparam int HTRANS_NONSEQ = 2;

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

    // Saved AHB4 address phase and error response state.
    logic signed [31:0] pending;
    word_t address;
    logic signed [31:0] wr;
    logic signed [31:0] size;
    logic signed [31:0] error_phase;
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
  // Tentative data-phase result awaiting the global ready signal.
  state_t data_trial;
  // Flag a failed data phase until the controller can complete it.
  logic   data_error;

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
  end

  // Commit only the selected lanes at the clock edge. Read data is captured
  // by the bus adapter where the protocol requires a buffered response.
  always_ff @(posedge hclk) begin : p_memory_write
    if (hresetn == 1'b0) begin
      for (int index = 0; index < DEPTH_WORDS; index++) ram[index] <= '0;
    end else begin
      for (int lane = 0; lane < 4; lane++) begin
        if (has(next_state.write_mask, lane))
          ram[next_state.write_index][8*lane+:8] <= next_state.write_data[8*lane+:8];
      end
    end
  end

  // Generate the local response without reading the global HREADY feedback.
  always_comb begin : p_data_response
    // Candidate transfer result before the global ready handshake.
    state_t  trial;
    result_t result;
    int      mask;

    trial            = current_state;
    trial.write_mask = 0;
    result           = '{data: '0, err: RESP_OKAY};
    mask             = 0;
    hrdata           = '0;
    hresp            = 1'b0;
    hreadyout        = hresetn;
    data_error       = 1'b0;

    if (hresetn && current_state.pending != 0) begin
      if (current_state.error_phase != 0) begin
        hresp = 1'b1;
      end else begin
        mask = lanes(current_state.address, current_state.size);
        if (mask == 0) result.err = RESP_SLVERR;
        else access_ram(trial, ram, current_state.address, current_state.wr, hwdata, mask, result);
        data_error = result.err != RESP_OKAY;
        if (data_error) begin
          hresp     = 1'b1;
          hreadyout = 1'b0;
        end else begin
          hrdata = result.data;
        end
      end
    end
    data_trial = trial;
  end

  // Stage the write only when HREADY completes the data phase.
  always_comb begin : p_next_logic
    // Working copy of the pending transaction and write enables.
    state_t s;
    s            = current_state;
    s.write_mask = 0;
    if (!hresetn) begin
      s = reset_state();
    end else begin
      if (current_state.pending != 0) begin
        if (current_state.error_phase != 0) begin
          if (hready) begin
            s.pending     = 0;
            s.error_phase = 0;
          end
        end else if (data_error) begin
          s.error_phase = 1;
        end else if (hready) begin
          s         = data_trial;
          s.pending = 0;
        end
      end

      // A successful data phase may also accept the next address.
      if (hready && hreadyout && hsel && htrans[1]) begin
        s.pending     = 1;
        s.address     = haddr;
        s.wr          = int'(hwrite);
        s.size        = int'(hsize);
        s.error_phase = 0;
      end
    end
    next_state = s;
  end

  // Commit the next state on the clock edge and apply the interface reset.
  always_ff @(posedge hclk or negedge hresetn) begin : p_state_register
    if (hresetn == 1'b0) current_state <= reset_state();
    else current_state <= next_state;
  end
endmodule
