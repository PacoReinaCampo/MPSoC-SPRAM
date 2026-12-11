// Single-port static RAM model on BackBone.
// Byte addresses are relative to BASE_ADDR. Each memory word holds four bytes.

module peripheral_spram_bb #(
    parameter int DEPTH_WORDS         = 256,
    parameter logic [31:0] BASE_ADDR = 32'h00000180
) (
    input logic mclk,
    input logic puc_rst,

    // BackBone bus interface.
    input logic [13:0] per_addr,
    input logic per_en,
    input logic [1:0] per_we,
    input logic [15:0] per_din,
    output logic [15:0] per_dout
);
    typedef logic [31:0] word_t;
    typedef word_t ram_t [0:DEPTH_WORDS-1];
    localparam int WINDOW_SIZE = DEPTH_WORDS * 4;

    localparam int RESP_OKAY   = 0;
    localparam int RESP_SLVERR = 2;
    localparam int RESP_DECERR = 3;

    typedef struct packed {
        // One staged write. A bus adapter commits it only when the transfer completes.
        int write_index;
        int write_mask;
        word_t write_data;

    } state_t;

    typedef struct packed {
        word_t data;
        int err;
    } result_t;

    // Initialize storage once. Bus reset clears transactions and preserves RAM.
    ram_t ram;
    initial begin
        for (int index = 0; index < DEPTH_WORDS; index++)
            ram[index] = '0;
    end

    function automatic word_t word(input int n);
        return word_t'(n);
    endfunction

    function automatic word_t shl(input word_t v, input int n);
        return v << n;
    endfunction

    function automatic int pow2(input int n);
        return 32'd1 << n;
    endfunction

    function automatic int field(input word_t v, input int lo, input int width);
        return int'((v >> lo) & ((32'h1 << width) - 1));
    endfunction

    function automatic int bitval(input int n, input int k);
        return (n >> k) & 1;
    endfunction

    function automatic bit has(input int n, input int k);
        return bitval(n, k) == 1;
    endfunction

    function automatic word_t byte_mask(input int m);
        word_t v;
        v = word(0);
        for (int k = 0; k < 4; k++) begin
            if (has(m, k)) begin
                v = (v | shl(word(255), (8 * k)));
            end
        end
        return v;
    endfunction

    // Decode byte addresses inside the exact memory window, even for a non-power-of-two depth.
    // The base-address check prevents address-space wrap in the decoded window.
    function automatic int decode(input word_t addr);
        word_t delta;
        delta = addr - BASE_ADDR;
        if (delta >= word(WINDOW_SIZE))
            return -1;
        return int'(delta >> 2);
    endfunction

    // Service one read or stage one byte-enabled write to the single memory port.
    // The bus adapter separately checks protocol-specific alignment and strobes.
    task automatic access_ram(
        inout state_t s,
        const ref ram_t contents,
        input word_t addr,
        input int wr,
        input word_t data,
        input int mask,
        output result_t result
    );
        int index;
        result = '{data: '0, err: RESP_OKAY};
        index = decode(addr);
        if (index < 0)
            result.err = RESP_DECERR;
        else if (wr == 0)
            result.data = contents[index] & byte_mask(mask);
        else begin
            s.write_index = index;
            s.write_mask  = mask;
            s.write_data  = data;
        end
    endtask

    function automatic state_t reset_state();
        return '0;
    endfunction

    state_t q, next_state;

    // Validate the complete RAM window.
    initial begin
        assert (BASE_ADDR[1:0] == 2'b00)
            else $fatal(1, "BASE_ADDR must be word aligned");
        assert (33'(BASE_ADDR) + 33'(WINDOW_SIZE) <= 33'h100000000)
            else $fatal(1, "RAM window exceeds the address space");
        assert (BASE_ADDR <= word(32768 - WINDOW_SIZE))
            else $fatal(1, "RAM window exceeds the BackBone address space");
    end

    // Commit only the selected lanes at the clock edge. Read data is captured
    // by the bus adapter where the protocol requires a buffered response.
    always_ff @(posedge mclk) begin : memory_write
        if (puc_rst == 1'b0) begin
            for (int lane = 0; lane < 4; lane++) begin
                if (has(next_state.write_mask, lane))
                    ram[next_state.write_index][8 * lane +: 8] <= next_state.write_data[8 * lane +: 8];
            end
        end
    end

    // Drive bus outputs and compute the next state from the current clock cycle.
    always_comb begin : next_logic
        state_t s;
        result_t res;
        word_t addr;
        int high;
        int p_puc_rst;
        int p_per_addr;
        int p_per_en;
        int p_per_we;
        int p_per_din;
        int p_per_dout;

        p_puc_rst = int'(puc_rst);
        p_per_addr = int'(per_addr);
        p_per_en = int'(per_en);
        p_per_we = int'(per_we);
        p_per_din = int'(per_din);
        p_per_dout = 0;
        s = q;
        s.write_mask = 0;
        res.data = word(0);
        res.err = RESP_OKAY;
        if ((p_puc_rst == 1)) begin
            s = reset_state();
        end else begin

            // BackBone addresses 16-bit words. Unselected devices drive zero.
            // The word-address LSB selects the low or high half of the RAM word.
            if (p_per_en == 1) begin
                addr = shl(word(p_per_addr), 1);
                high = field(addr, 1, 1);
                if (p_per_we == 0) begin
                    access_ram(s, ram, addr, 0, word(0), 3 * pow2(2 * high), res);
                    p_per_dout = field(res.data, 16 * high, 16);
                end else begin
                    // The native interface has no error response; unmapped writes are ignored.
                    access_ram(s, ram, addr, 1, shl(word(p_per_din), 16 * high),
                               p_per_we * pow2(2 * high), res);
                end
            end
        end

        // Publish the updated state and interface outputs.
        next_state = s;
        per_dout = p_per_dout[16 - 1:0];
    end

    // Commit the next state on the clock edge and apply the interface reset.
    always_ff @(posedge mclk or posedge puc_rst) begin
        if (puc_rst == 1'b1)
            q <= reset_state();
        else
            q <= next_state;
    end
endmodule
