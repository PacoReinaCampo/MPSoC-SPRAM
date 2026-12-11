// Single-port static RAM model on AXI4.
// Byte addresses are relative to BASE_ADDR. Each memory word holds four bytes.

module peripheral_spram_axi4 #(
    parameter int DEPTH_WORDS         = 256,
    parameter int ID_WIDTH           = 4,
    parameter logic [31:0] BASE_ADDR = 32'h00000000
) (
    input logic aclk,
    input logic aresetn,

    // AXI4 write address channel (AW).
    input logic [ID_WIDTH - 1:0] awid,
    input logic [31:0] awaddr,
    input logic [7:0] awlen,
    input logic [2:0] awsize,
    input logic [1:0] awburst,
    input logic awlock,
    input logic [3:0] awcache,
    input logic [2:0] awprot,
    input logic [3:0] awqos,
    input logic [3:0] awregion,
    input logic awvalid,
    output logic awready,

    // AXI4 write data channel (W).
    input logic [31:0] wdata,
    input logic [3:0] wstrb,
    input logic wlast,
    input logic wvalid,
    output logic wready,

    // AXI4 write response channel (B).
    output logic [ID_WIDTH - 1:0] bid,
    output logic [1:0] bresp,
    output logic bvalid,
    input logic bready,

    // AXI4 read address channel (AR).
    input logic [ID_WIDTH - 1:0] arid,
    input logic [31:0] araddr,
    input logic [7:0] arlen,
    input logic [2:0] arsize,
    input logic [1:0] arburst,
    input logic arlock,
    input logic [3:0] arcache,
    input logic [2:0] arprot,
    input logic [3:0] arqos,
    input logic [3:0] arregion,
    input logic arvalid,
    output logic arready,

    // AXI4 read data channel (R).
    output logic [ID_WIDTH - 1:0] rid,
    output logic [31:0] rdata,
    output logic [1:0] rresp,
    output logic rlast,
    output logic rvalid,
    input logic rready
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

        // Transaction state for the bus interface.
        // AXI4 write burst address, beat counters, ID, and accumulated response.
        logic signed [31:0] aw_active;
        word_t aw_address;
        logic signed [31:0] aw_count;
        logic signed [31:0] aw_left;
        logic signed [31:0] aw_size;
        logic signed [31:0] aw_burst;
        logic signed [31:0] aw_ident;
        logic signed [31:0] aw_error;
        logic signed [31:0] aw_bad;

        // Buffered AXI4 write-data beat and byte strobes.
        logic signed [31:0] w_pending;
        word_t w_value;
        logic signed [31:0] w_mask;
        logic signed [31:0] w_last;

        // Buffered AXI4 write response.
        logic signed [31:0] b_pending;
        logic signed [31:0] b_ident;
        logic signed [31:0] b_error;

        // AXI4 read burst address, beat counters, and ID.
        logic signed [31:0] ar_active;
        word_t ar_address;
        logic signed [31:0] ar_count;
        logic signed [31:0] ar_left;
        logic signed [31:0] ar_size;
        logic signed [31:0] ar_burst;
        logic signed [31:0] ar_ident;
        logic signed [31:0] ar_bad;

        // Buffered AXI4 read response beat.
        logic signed [31:0] r_pending;
        word_t r_value;
        logic signed [31:0] r_ident;
        logic signed [31:0] r_error;
        logic signed [31:0] r_last;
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

    // Bus protocol encodings.
    localparam int AXI_FIXED = 0;
    localparam int AXI_INCR  = 1;
    localparam int AXI_WRAP  = 2;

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

    function automatic int iand(input int a, b);
        return a & b;
    endfunction

    function automatic int lanes(input word_t addr, input int size);
        int lo;
        int n;
        if (((size < 0) || (size > 2))) begin
            return 0;
        end
        lo = field(addr, 0, 2);
        n = pow2(size);
        if ((iand(lo, (n - 1)) != 0)) begin
            return 0;
        end
        return ((pow2(n) - 1) * pow2(lo));
    endfunction

    function automatic bit burst_ok(
        input word_t addr,
        input int count,
        input int size,
        input int burst,
        input int lock_bit
    );
        int step;
        int low;
        if (((lanes(addr, size) == 0) || (lock_bit != 0) || (burst > 2))) begin
            return 1'b0;
        end
        step = pow2(size);
        low = field(addr, 0, 12);
        if ((burst == AXI_FIXED)) begin
            return ((count <= 16) && ((low + step) <= 4096));
        end
        if ((burst == AXI_INCR)) begin
            return ((low + (count * step)) <= 4096);
        end
        return ((count == 2) || (count == 4) || (count == 8) || (count == 16));
    endfunction

    function automatic word_t burst_next(input word_t addr, input int count, input int size, input int burst);
        int step;
        int span;
        if (((burst == AXI_FIXED) || (size > 2))) begin
            return addr;
        end
        step = pow2(size);
        span = (count * step);
        if (((burst == AXI_WRAP) && (span > 0))) begin
            if ((iand(field(addr, 0, 12), (span - 1)) == (span - step))) begin
                return (addr - word((span - step)));
            end
        end
        return (addr + word(step));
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
        assert (ID_WIDTH >= 1 && ID_WIDTH <= 16)
            else $fatal(1, "ID_WIDTH must be between 1 and 16");
    end

    // Commit only the selected lanes at the clock edge. Read data is captured
    // by the bus adapter where the protocol requires a buffered response.
    always_ff @(posedge aclk) begin : memory_write
        if (aresetn == 1'b1) begin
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
        int expected;
        int mask;
        int p_aresetn;
        int p_awid;
        word_t p_awaddr;
        int p_awlen;
        int p_awsize;
        int p_awburst;
        int p_awlock;
        int p_awcache;
        int p_awprot;
        int p_awqos;
        int p_awregion;
        int p_awvalid;
        int p_awready;
        word_t p_wdata;
        int p_wstrb;
        int p_wlast;
        int p_wvalid;
        int p_wready;
        int p_bid;
        int p_bresp;
        int p_bvalid;
        int p_bready;
        int p_arid;
        word_t p_araddr;
        int p_arlen;
        int p_arsize;
        int p_arburst;
        int p_arlock;
        int p_arcache;
        int p_arprot;
        int p_arqos;
        int p_arregion;
        int p_arvalid;
        int p_arready;
        int p_rid;
        word_t p_rdata;
        int p_rresp;
        int p_rlast;
        int p_rvalid;
        int p_rready;

        p_aresetn = int'(aresetn);
        p_awid = int'(awid);
        p_awaddr = awaddr;
        p_awlen = int'(awlen);
        p_awsize = int'(awsize);
        p_awburst = int'(awburst);
        p_awlock = int'(awlock);
        p_awcache = int'(awcache);
        p_awprot = int'(awprot);
        p_awqos = int'(awqos);
        p_awregion = int'(awregion);
        p_awvalid = int'(awvalid);
        p_awready = 0;
        p_wdata = wdata;
        p_wstrb = int'(wstrb);
        p_wlast = int'(wlast);
        p_wvalid = int'(wvalid);
        p_wready = 0;
        p_bid = 0;
        p_bresp = 0;
        p_bvalid = 0;
        p_bready = int'(bready);
        p_arid = int'(arid);
        p_araddr = araddr;
        p_arlen = int'(arlen);
        p_arsize = int'(arsize);
        p_arburst = int'(arburst);
        p_arlock = int'(arlock);
        p_arcache = int'(arcache);
        p_arprot = int'(arprot);
        p_arqos = int'(arqos);
        p_arregion = int'(arregion);
        p_arvalid = int'(arvalid);
        p_arready = 0;
        p_rid = 0;
        p_rdata = word(0);
        p_rresp = 0;
        p_rlast = 0;
        p_rvalid = 0;
        p_rready = int'(rready);
        s = q;
        s.write_mask = 0;
        res.data = word(0);
        res.err = RESP_OKAY;
        if ((p_aresetn == 0)) begin
            s = reset_state();
        end else begin

            // Independent address and data buffers feed a register port that gives writes priority.
            // The model accepts cache, protection, QoS, and region attributes as sideband inputs.
            if (((s.aw_active == 0) && (s.b_pending == 0))) begin
                p_awready = 1;
            end
            if (((s.w_pending == 0) && (s.b_pending == 0))) begin
                p_wready = 1;
            end
            if (((s.ar_active == 0) && (s.r_pending == 0))) begin
                p_arready = 1;
            end

            // Hold B and R responses until their respective handshakes.
            p_bvalid = s.b_pending;
            p_bid = s.b_ident;
            p_bresp = s.b_error;
            p_rvalid = s.r_pending;
            p_rid = s.r_ident;
            p_rdata = s.r_value;
            p_rresp = s.r_error;
            p_rlast = s.r_last;
            if (((p_bvalid == 1) && (p_bready == 1))) begin
                s.b_pending = 0;
            end
            if (((p_rvalid == 1) && (p_rready == 1))) begin
                s.r_pending = 0;
            end

            // Capture independent AW, W, and AR handshakes.
            if (((p_awready == 1) && (p_awvalid == 1))) begin
                s.aw_active = 1;
                s.aw_address = p_awaddr;
                s.aw_count = (p_awlen + 1);
                s.aw_left = s.aw_count;
                s.aw_size = p_awsize;
                s.aw_burst = p_awburst;
                s.aw_ident = p_awid;
                s.aw_error = RESP_OKAY;
                s.aw_bad = 0;
                if ((!burst_ok(p_awaddr, s.aw_count, p_awsize, p_awburst, p_awlock))) begin
                    s.aw_bad = 1;
                    s.aw_error = RESP_SLVERR;
                end
            end
            if (((p_wready == 1) && (p_wvalid == 1))) begin
                s.w_pending = 1;
                s.w_value = p_wdata;
                s.w_mask = p_wstrb;
                s.w_last = p_wlast;
            end
            if (((p_arready == 1) && (p_arvalid == 1))) begin
                s.ar_active = 1;
                s.ar_address = p_araddr;
                s.ar_count = (p_arlen + 1);
                s.ar_left = s.ar_count;
                s.ar_size = p_arsize;
                s.ar_burst = p_arburst;
                s.ar_ident = p_arid;
                s.ar_bad = 0;
                if ((!burst_ok(p_araddr, s.ar_count, p_arsize, p_arburst, p_arlock))) begin
                    s.ar_bad = 1;
                end
            end

            // Service one write beat, checking WLAST and byte strobes before register access.
            if (((s.aw_active == 1) && (s.w_pending == 1))) begin
                expected = 0;
                if ((s.aw_left == 1)) begin
                    expected = 1;
                end
                mask = lanes(s.aw_address, s.aw_size);
                if (((s.w_last != expected) || (iand(s.w_mask, (15 - mask)) != 0))) begin
                    if ((s.aw_error < RESP_SLVERR)) begin
                        s.aw_error = RESP_SLVERR;
                    end
                end else begin
                    if ((s.aw_bad == 0)) begin
                        access_ram(s, ram, s.aw_address, 1, s.w_value, s.w_mask, res);
                        if ((res.err > s.aw_error)) begin
                            s.aw_error = res.err;
                        end
                    end
                end
                s.w_pending = 0;
                s.aw_left = (s.aw_left - 1);
                if (((expected == 1) || (s.w_last == 1))) begin
                    s.b_pending = 1;
                    s.b_ident = s.aw_ident;
                    s.b_error = s.aw_error;
                    s.aw_active = 0;
                end else begin
                    s.aw_address = burst_next(s.aw_address, s.aw_count, s.aw_size, s.aw_burst);
                end
            end else begin
                // Fill a free R response slot when the register port is available.
                if (((s.ar_active == 1) && (s.r_pending == 0))) begin
                    s.r_value = word(0);
                    s.r_error = RESP_SLVERR;
                    if ((s.ar_bad == 0)) begin
                        access_ram(s, ram, s.ar_address, 0, word(0), lanes(s.ar_address, s.ar_size), res);
                        s.r_value = res.data;
                        s.r_error = res.err;
                    end
                    s.r_ident = s.ar_ident;
                    s.r_pending = 1;
                    s.r_last = 0;
                    s.ar_left = (s.ar_left - 1);
                    if ((s.ar_left == 0)) begin
                        s.r_last = 1;
                        s.ar_active = 0;
                    end else begin
                        s.ar_address = burst_next(s.ar_address, s.ar_count, s.ar_size, s.ar_burst);
                    end
                end
            end
        end

        // Publish the updated state and interface outputs.
        next_state = s;
        awready = (p_awready != 0);
        wready = (p_wready != 0);
        bid = p_bid[ID_WIDTH - 1:0];
        bresp = p_bresp[2 - 1:0];
        bvalid = (p_bvalid != 0);
        arready = (p_arready != 0);
        rid = p_rid[ID_WIDTH - 1:0];
        rdata = p_rdata;
        rresp = p_rresp[2 - 1:0];
        rlast = (p_rlast != 0);
        rvalid = (p_rvalid != 0);
    end

    // Commit the next state on the clock edge and apply the interface reset.
    always_ff @(posedge aclk or negedge aresetn) begin
        if (aresetn == 1'b0)
            q <= reset_state();
        else
            q <= next_state;
    end
endmodule
