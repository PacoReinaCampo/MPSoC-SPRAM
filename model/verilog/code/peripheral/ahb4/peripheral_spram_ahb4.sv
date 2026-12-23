// Single-port static RAM model on AHB4.
// Byte addresses are relative to BASE_ADDR. Each memory word holds four bytes.
module peripheral_spram_ahb4 #(
  // Depth in 32-bit words and base byte address.
  parameter int          DEPTH_WORDS = 256,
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
  end

  // Commit only the selected lanes at the clock edge. Read data is captured
  // by the bus adapter where the protocol requires a buffered response.
  always_ff @(posedge hclk) begin : p_memory_write
    if (hresetn == 1'b1) begin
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
    state_t  trial;
    int      mask;
    int      p_hresetn;
    int      p_hsel;
    word_t   p_haddr;
    int      p_htrans;
    int      p_hwrite;
    int      p_hsize;
    int      p_hburst;
    int      p_hprot;
    int      p_hmastlock;
    word_t   p_hwdata;
    int      p_hready;
    word_t   p_hrdata;
    int      p_hreadyout;
    int      p_hresp;

    p_hresetn    = int'(hresetn);
    p_hsel       = int'(hsel);
    p_haddr      = haddr;
    p_htrans     = int'(htrans);
    p_hwrite     = int'(hwrite);
    p_hsize      = int'(hsize);
    p_hburst     = int'(hburst);
    p_hprot      = int'(hprot);
    p_hmastlock  = int'(hmastlock);
    p_hwdata     = hwdata;
    p_hready     = int'(hready);
    p_hrdata     = word(0);
    p_hreadyout  = 0;
    p_hresp      = 0;
    s            = current_state;
    s.write_mask = 0;
    res.data     = word(0);
    res.err      = RESP_OKAY;
    if ((p_hresetn == 0)) begin
      s = reset_state();
    end else begin

      // The address phase is pipelined; write data belongs to the saved address phase.
      // The master generates burst addresses; protection and lock arbitration are external.
      p_hreadyout = 1;
      if ((s.pending == 1)) begin
        // Complete the second cycle of the AHB4 error response.
        if ((s.error_phase == 1)) begin
          p_hresp = 1;
          if ((p_hready == 1)) begin
            s.pending     = 0;
            s.error_phase = 0;
          end
        end else begin
          // Stage register side effects until HREADY completes the data phase.
          trial    = s;
          mask     = lanes(s.address, s.size);
          res.err  = RESP_SLVERR;
          res.data = word(0);
          if ((mask != 0)) begin
            access_ram(trial, ram, s.address, s.wr, p_hwdata, mask, res);
          end
          if ((res.err != RESP_OKAY)) begin
            p_hresp       = 1;
            p_hreadyout   = 0;
            s.error_phase = 1;
          end else begin
            p_hrdata = res.data;
            if ((p_hready == 1)) begin
              s         = trial;
              s.pending = 0;
            end
          end
        end
      end

      // Capture the next selected NONSEQ or SEQ address phase.
      if (((p_hready == 1) && (p_hreadyout == 1) && (p_hsel == 1) && (p_htrans >= HTRANS_NONSEQ))) begin
        s.pending     = 1;
        s.address     = p_haddr;
        s.wr          = p_hwrite;
        s.size        = p_hsize;
        s.error_phase = 0;
      end
    end

    // Publish the updated state and interface outputs.
    next_state = s;
    hrdata     = p_hrdata;
    hreadyout  = (p_hreadyout != 0);
    hresp      = (p_hresp != 0);
  end

  // Commit the next state on the clock edge and apply the interface reset.
  always_ff @(posedge hclk or negedge hresetn) begin : p_state_register
    if (hresetn == 1'b0) current_state <= reset_state();
    else current_state <= next_state;
  end
endmodule
