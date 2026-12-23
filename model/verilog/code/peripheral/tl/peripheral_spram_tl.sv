// Single-port static RAM model on TileLink UL.
// Byte addresses are relative to BASE_ADDR. Each memory word holds four bytes.
module peripheral_spram_tl #(
  // Memory depth, source ID width and base byte address.
  parameter int          DEPTH_WORDS  = 256,
  parameter int          SOURCE_WIDTH = 4,
  parameter logic [31:0] BASE_ADDR    = 32'h00000000
) (
  // Rising-edge clock and active-high asynchronous transaction reset.
  input logic clk,
  input logic rst,

  // TileLink request channel (A).
  input  logic                      a_valid,
  output logic                      a_ready,
  input  logic [               2:0] a_opcode,
  input  logic [               2:0] a_param,
  input  logic [               2:0] a_size,
  input  logic [SOURCE_WIDTH - 1:0] a_source,
  input  logic [              31:0] a_address,
  input  logic [               3:0] a_mask,
  input  logic [              31:0] a_data,
  input  logic                      a_corrupt,

  // TileLink response channel (D).
  output logic                      d_valid,
  input  logic                      d_ready,
  output logic [               2:0] d_opcode,
  output logic [               1:0] d_param,
  output logic [               2:0] d_size,
  output logic [SOURCE_WIDTH - 1:0] d_source,
  output logic                      d_sink,
  output logic                      d_denied,
  output logic [              31:0] d_data,
  output logic                      d_corrupt
);

  // Size of the decoded address window in bytes.
  localparam int WINDOW_SIZE = DEPTH_WORDS * 4;

  // Convert internal access status into the protocol response.
  localparam int RESP_OKAY = 0;
  localparam int RESP_SLVERR = 2;
  localparam int RESP_DECERR = 3;

  // Bus protocol encodings.
  localparam int OPCODE_TL_PUT_FULL = 0;
  localparam int OPCODE_TL_PUT_PARTIAL = 1;
  localparam int OPCODE_TL_GET = 4;
  localparam int OPCODE_TL_ACCESS_ACK = 0;
  localparam int OPCODE_TL_ACCESS_ACK_DATA = 1;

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

    // Buffered TileLink D-channel response.
    logic signed [31:0] d_pending;
    logic signed [31:0] d_op;
    logic signed [31:0] d_sz;
    logic signed [31:0] d_src;
    logic signed [31:0] d_error;
    word_t d_value;
    logic signed [31:0] d_bad;
  } state_t;

  // A memory access returns data together with a response code.
  typedef struct packed {
    // Masked read value and access status.
    word_t data;
    int err;
  } result_t;

  // The RAM persists across bus resets. Only transaction state is reset.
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

  // Zero the array at simulation start, independently of later transaction resets.
  initial begin : p_initialize_memory
    for (int index = 0; index < DEPTH_WORDS; index++) ram[index] = '0;
  end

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
    // Limit the TileLink source identifier to the supported range.
    a_source_width :
    assert (SOURCE_WIDTH >= 1 && SOURCE_WIDTH <= 16)
    else $fatal(1, "SOURCE_WIDTH must be between 1 and 16");
  end

  // Commit only the selected lanes at the clock edge. Read data is captured
  // by the bus adapter where the protocol requires a buffered response.
  always_ff @(posedge clk) begin : p_memory_write
    if (rst == 1'b0) begin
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
    int      mask;
    bit      valid;
    int      p_rst;
    int      p_a_valid;
    int      p_a_ready;
    int      p_a_opcode;
    int      p_a_param;
    int      p_a_size;
    int      p_a_source;
    word_t   p_a_address;
    int      p_a_mask;
    word_t   p_a_data;
    int      p_a_corrupt;
    int      p_d_valid;
    int      p_d_ready;
    int      p_d_opcode;
    int      p_d_param;
    int      p_d_size;
    int      p_d_source;
    int      p_d_sink;
    int      p_d_denied;
    word_t   p_d_data;
    int      p_d_corrupt;

    p_rst        = int'(rst);
    p_a_valid    = int'(a_valid);
    p_a_ready    = 0;
    p_a_opcode   = int'(a_opcode);
    p_a_param    = int'(a_param);
    p_a_size     = int'(a_size);
    p_a_source   = int'(a_source);
    p_a_address  = a_address;
    p_a_mask     = int'(a_mask);
    p_a_data     = a_data;
    p_a_corrupt  = int'(a_corrupt);
    p_d_valid    = 0;
    p_d_ready    = int'(d_ready);
    p_d_opcode   = 0;
    p_d_param    = 0;
    p_d_size     = 0;
    p_d_source   = 0;
    p_d_sink     = 0;
    p_d_denied   = 0;
    p_d_data     = word(0);
    p_d_corrupt  = 0;
    s            = current_state;
    s.write_mask = 0;
    res.data     = word(0);
    res.err      = RESP_OKAY;
    if ((p_rst == 1)) begin
      s = reset_state();
    end else begin

      // Buffer one D-channel response and keep it stable under backpressure.
      if ((s.d_pending == 0)) begin
        p_a_ready = 1;
      end
      p_d_valid   = s.d_pending;
      p_d_opcode  = s.d_op;
      p_d_size    = s.d_sz;
      p_d_source  = s.d_src;
      p_d_denied  = s.d_error;
      p_d_data    = s.d_value;
      p_d_corrupt = s.d_bad;
      if (((p_d_valid == 1) && (p_d_ready == 1))) begin
        s.d_pending = 0;
      end

      // Check request opcode, size, alignment, byte mask, and integrity before access.
      if (((p_a_valid == 1) && (p_a_ready == 1))) begin
        mask   = lanes(p_a_address, p_a_size);
        valid  = ((mask != 0) && (p_a_param == 0) && (p_a_corrupt == 0));
        s.d_op = OPCODE_TL_ACCESS_ACK;
        if ((p_a_opcode == OPCODE_TL_GET)) begin
          s.d_op = OPCODE_TL_ACCESS_ACK_DATA;
        end
        if (((p_a_opcode == OPCODE_TL_GET) || (p_a_opcode == OPCODE_TL_PUT_FULL))) begin
          if ((p_a_mask != mask)) begin
            valid = 1'b0;
          end
        end else begin
          if ((p_a_opcode == OPCODE_TL_PUT_PARTIAL)) begin
            if ((iand(p_a_mask, (15 - mask)) != 0)) begin
              valid = 1'b0;
            end
          end else begin
            valid = 1'b0;
          end
        end
        res.err  = RESP_SLVERR;
        res.data = word(0);
        if (valid) begin
          if ((p_a_opcode == OPCODE_TL_GET)) begin
            access_ram(s, ram, p_a_address, 0, word(0), mask, res);
          end else begin
            access_ram(s, ram, p_a_address, 1, p_a_data, p_a_mask, res);
          end
        end

        // Save the response and mark failed GET data as corrupt.
        s.d_pending = 1;
        s.d_sz      = p_a_size;
        s.d_src     = p_a_source;
        s.d_value   = res.data;
        s.d_error   = 0;
        s.d_bad     = 0;
        if ((res.err != RESP_OKAY)) begin
          s.d_error = 1;
          if ((p_a_opcode == OPCODE_TL_GET)) begin
            s.d_bad = 1;
          end
        end
      end
    end

    // Publish the updated state and interface outputs.
    next_state = s;
    a_ready    = (p_a_ready != 0);
    d_valid    = (p_d_valid != 0);
    d_opcode   = p_d_opcode[3-1:0];
    d_param    = p_d_param[2-1:0];
    d_size     = p_d_size[3-1:0];
    d_source   = p_d_source[SOURCE_WIDTH-1:0];
    d_sink     = (p_d_sink != 0);
    d_denied   = (p_d_denied != 0);
    d_data     = p_d_data;
    d_corrupt  = (p_d_corrupt != 0);
  end

  // Commit the next state on the clock edge and apply the interface reset.
  always_ff @(posedge clk or posedge rst) begin : p_state_register
    if (rst == 1'b1) current_state <= reset_state();
    else current_state <= next_state;
  end
endmodule
