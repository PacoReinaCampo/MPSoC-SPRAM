--------------------------------------------------------------------------------
--                                            __ _      _     _               --
--                                           / _(_)    | |   | |              --
--                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              --
--               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              --
--              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              --
--               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              --
--                  | |                                                       --
--                  |_|                                                       --
--                                                                            --
--                                                                            --
--              MPSoC-RISCV CPU                                               --
--              Single Port SRAM                                              --
--              AMBA4 AXI4 Bus Interface                                      --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2018-2019 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;
  use work.vhdl_pkg.all;

-- AXI4 single-port RAM with byte-level write selection.

entity peripheral_spram_axi4 is
  generic (
    -- AXI4 interface dimensions and configuration.
    AXI_ID_WIDTH   : integer := 10;
    AXI_ADDR_WIDTH : integer := 64;
    AXI_DATA_WIDTH : integer := 64;
    AXI_STRB_WIDTH : integer := 8;
    AXI_USER_WIDTH : integer := 10;
    MEM_ABITS      : integer := 10
  );
  port (
    -- Clock and active-low reset inputs.
    clk_i  : in    std_logic; -- Clock
    rst_ni : in    std_logic; -- Asynchronous reset active low

    axi_aw_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi_aw_addr   : in    std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi_aw_len    : in    std_logic_vector(7 downto 0);
    axi_aw_size   : in    std_logic_vector(2 downto 0);
    axi_aw_burst  : in    std_logic_vector(1 downto 0);
    axi_aw_lock   : in    std_logic;
    axi_aw_cache  : in    std_logic_vector(3 downto 0);
    axi_aw_prot   : in    std_logic_vector(2 downto 0);
    axi_aw_qos    : in    std_logic_vector(3 downto 0);
    axi_aw_region : in    std_logic_vector(3 downto 0);
    axi_aw_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi_aw_valid  : in    std_logic;
    axi_aw_ready  : out   std_logic;

    -- AXI4 access controls and data signals.
    axi_ar_id     : in    std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi_ar_addr   : in    std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    axi_ar_len    : in    std_logic_vector(7 downto 0);
    axi_ar_size   : in    std_logic_vector(2 downto 0);
    axi_ar_burst  : in    std_logic_vector(1 downto 0);
    axi_ar_lock   : in    std_logic;
    axi_ar_cache  : in    std_logic_vector(3 downto 0);
    axi_ar_prot   : in    std_logic_vector(2 downto 0);
    axi_ar_qos    : in    std_logic_vector(3 downto 0);
    axi_ar_region : in    std_logic_vector(3 downto 0);
    axi_ar_user   : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi_ar_valid  : in    std_logic;
    axi_ar_ready  : out   std_logic;

    -- AXI4 access controls and data signals.
    axi_w_data  : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    axi_w_strb  : in    std_logic_vector(AXI_STRB_WIDTH - 1 downto 0);
    axi_w_last  : in    std_logic;
    axi_w_user  : in    std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi_w_valid : in    std_logic;
    axi_w_ready : out   std_logic;

    -- AXI4 access controls and data signals.
    axi_r_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi_r_data  : out   std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
    axi_r_resp  : out   std_logic_vector(1 downto 0);
    axi_r_last  : out   std_logic;
    axi_r_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi_r_valid : out   std_logic;
    axi_r_ready : in    std_logic;

    -- AXI4 access controls and data signals.
    axi_b_id    : out   std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    axi_b_resp  : out   std_logic_vector(1 downto 0);
    axi_b_user  : out   std_logic_vector(AXI_USER_WIDTH - 1 downto 0);
    axi_b_valid : out   std_logic;
    axi_b_ready : in    std_logic
  );
end entity peripheral_spram_axi4;

-- Serialize burst transfers through one byte-enabled memory port.

architecture rtl of peripheral_spram_axi4 is

  component peripheral_spram_generic_axi4
    generic (
      -- Address and data widths in bits.
      AXI_ADDR_WIDTH : integer := 10;
      AXI_DATA_WIDTH : integer := 32
    );
    port (
      -- Clock and active-low reset inputs.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;

      -- Write qualification and byte selection.
      req_i : in    std_logic;
      we_i  : in    std_logic;

      -- AXI4 access controls and data signals.
      be_i : in    std_logic_vector(AXI_DATA_WIDTH / 8 - 1 downto 0);

      -- Word address and memory data path.
      addr_i : in    std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
      data_i : in    std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);

      -- Word address and memory data path.
      data_o : out   std_logic_vector(AXI_DATA_WIDTH - 1 downto 0)
    );
  end component peripheral_spram_generic_axi4;

  -- Address bits below the data word boundary.
  constant LOG_NR_BYTES : integer := integer(ceil(log2(real(AXI_DATA_WIDTH / 8))));

  -- AXI has the following rules governing the use of bursts:
  -- - for wrapping bursts, the burst length must be 2, 4, 8, or 16
  -- - a burst must not cross a 4KB address boundary
  -- - early termination of bursts is not supported.

  subtype axi_burst_t is std_logic_vector(1 downto 0);

  -- AXI burst address modes.
  constant FIXED : axi_burst_t := "00";
  constant INCR  : axi_burst_t := "01";
  constant WRAP  : axi_burst_t := "10";

  -- Burst metadata retained from an accepted address transfer.

  type ax_req_t is record
    -- Identifier, address, length, size and addressing mode.
    id    : std_logic_vector(AXI_ID_WIDTH - 1 downto 0);
    addr  : std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    len   : std_logic_vector(7 downto 0);
    size  : std_logic_vector(2 downto 0);
    burst : axi_burst_t;
  end record;

  -- Reset values for the captured AXI request.
  constant AX_REQ_ZERO : ax_req_t := (id => (others => '0'), addr => (others => '0'), len => (others => '0'), size => (others => '0'), burst => FIXED);

  -- AXI4 transfer phases and response handling.

  type state_t is (STATE_IDLE, STATE_READ, STATE_WRITE, STATE_SEND_B, STATE_WAIT_WVALID);

  -- Registers
  -- Next and registered values for the active AXI burst.
  signal state_d    : state_t;
  signal state_q    : state_t;
  signal ax_req_d   : ax_req_t;
  signal ax_req_q   : ax_req_t;
  signal req_addr_d : std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
  signal req_addr_q : std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
  signal cnt_d      : std_logic_vector(7 downto 0);
  signal cnt_q      : std_logic_vector(7 downto 0);

  -- Memory request, byte enables and data path.
  signal req_int    : std_logic;
  signal we_int     : std_logic;
  signal be_int     : std_logic_vector(AXI_DATA_WIDTH / 8 - 1 downto 0);
  signal addr_int   : std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
  signal data_i_int : std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);
  signal data_o_int : std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);

  -- Advance by the transfer size and apply the AXI burst wrapping rule.

  function next_address (
    -- Current beat address and burst attributes.
    addr  : std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    len   : std_logic_vector(7 downto 0);
    size  : std_logic_vector(2 downto 0);
    burst : axi_burst_t
  ) return std_logic_vector is

    -- Beat stride, wrap mask and candidate next address.
    variable step      : unsigned(AXI_ADDR_WIDTH - 1 downto 0);
    variable mask      : unsigned(AXI_ADDR_WIDTH - 1 downto 0);
    variable next_addr : unsigned(AXI_ADDR_WIDTH - 1 downto 0);

  begin

    -- Align the next beat to the transfer size, not the bus width.
    step      := shift_left(to_unsigned(1, AXI_ADDR_WIDTH), to_integer(unsigned(size)));
    next_addr := (unsigned(addr) and not (step - 1)) + step;
    -- For aligned WRAP transfers, only the bits selected by AxLEN change.
    mask := shift_left(resize(unsigned(len), AXI_ADDR_WIDTH), to_integer(unsigned(size)));

    case burst is

      when FIXED => return addr;

      when WRAP => return std_logic_vector((unsigned(addr) and not mask) or (next_addr and mask));

      when others => return std_logic_vector(next_addr);

    end case;

  end function next_address;

begin

  -- Arbitrate read and write requests and select the address for the next beat.
  p_next_request : process (all)

    -- Selected memory address and last-beat indication.
    variable access_addr    : std_logic_vector(AXI_ADDR_WIDTH - 1 downto 0);
    variable last_read_beat : std_logic;

  begin

    -- Transaction attributes
    -- default assignments
    state_d    <= state_q;
    ax_req_d   <= ax_req_q;
    req_addr_d <= req_addr_q;
    cnt_d      <= cnt_q;
    -- Memory default assignments
    data_o_int  <= axi_w_data;
    be_int      <= axi_w_strb(AXI_DATA_WIDTH / 8 - 1 downto 0);
    we_int      <= '0';
    req_int     <= '0';
    access_addr := (others => '0');
    -- AXI assignments
    -- request
    axi_aw_ready <= '0';
    axi_ar_ready <= '0';
    -- read response channel
    axi_r_valid    <= '0';
    axi_r_data     <= data_i_int;
    axi_r_resp     <= (others => '0');
    last_read_beat := '0';
    axi_r_id       <= ax_req_q.id;
    axi_r_user     <= (others => '0');
    -- slave write data channel
    axi_w_ready <= '0';
    -- write response channel
    axi_b_valid <= '0';
    axi_b_resp  <= (others => '0');
    axi_b_id    <= (others => '0');
    axi_b_user  <= (others => '0');

    case (state_q) is

      when STATE_IDLE =>

        -- Wait for a read or write
        -- Read
        if (axi_ar_valid = '1') then
          axi_ar_ready <= '1';
          -- sample ax
          ax_req_d.id    <= axi_ar_id;
          ax_req_d.addr  <= axi_ar_addr;
          ax_req_d.len   <= axi_ar_len;
          ax_req_d.size  <= axi_ar_size;
          ax_req_d.burst <= axi_ar_burst;
          state_d        <= STATE_READ;
          -- we can request the first address, this saves us time
          req_int     <= '1';
          access_addr := axi_ar_addr;
          -- save the address
          req_addr_d <= axi_ar_addr;
          -- save the ar_len
          cnt_d <= std_logic_vector(to_unsigned(1, 8));
        -- Write
        elsif (axi_aw_valid = '1') then
          axi_aw_ready <= '1';
          axi_w_ready  <= '1';
          access_addr  := axi_aw_addr;
          req_addr_d   <= axi_aw_addr;
          -- sample ax
          ax_req_d.id    <= axi_aw_id;
          ax_req_d.addr  <= axi_aw_addr;
          ax_req_d.len   <= axi_aw_len;
          ax_req_d.size  <= axi_aw_size;
          ax_req_d.burst <= axi_aw_burst;
          -- we've got our first w_valid so start the write process
          if (axi_w_valid = '1') then
            req_int <= '1';
            we_int  <= '1';
            if (axi_w_last = '1') then
              state_d <= STATE_SEND_B;
            else
              state_d <= STATE_WRITE;
            end if;
            cnt_d <= std_logic_vector(to_unsigned(1, 8));
          else
            -- we still have to wait for the first w_valid to arrive
            state_d <= STATE_WAIT_WVALID;
          end if;
        end if;

      -- ~> we are still missing a w_valid
      when STATE_WAIT_WVALID =>

        axi_w_ready <= '1';
        access_addr := ax_req_q.addr;
        -- we can now make our first request
        if (axi_w_valid = '1') then
          req_int <= '1';
          we_int  <= '1';
          if (axi_w_last = '1') then
            state_d <= STATE_SEND_B;
          else
            state_d <= STATE_WRITE;
          end if;
          cnt_d <= std_logic_vector(to_unsigned(1, 8));
        end if;

      when STATE_READ =>

        -- keep request to memory high
        req_int     <= '1';
        access_addr := req_addr_q;
        -- send the response
        axi_r_valid    <= '1';
        axi_r_data     <= data_i_int;
        axi_r_id       <= ax_req_q.id;
        last_read_beat := to_stdlogic(unsigned(cnt_q) = (unsigned(ax_req_q.len) + to_unsigned(1, 8)));

        -- check that the master is ready, the slave must not wait on this
        if (axi_r_ready = '1') then
          access_addr := next_address(req_addr_q, ax_req_q.len, ax_req_q.size, ax_req_q.burst);
          -- we need to change the address here for the upcoming request
          -- we sent the last byte -> go back to idle
          if (last_read_beat = '1') then
            state_d <= STATE_IDLE;
            -- we already got everything
            req_int <= '0';
          end if;
          -- save the request address for the next cycle
          req_addr_d <= access_addr;
          -- increment beat counter as the master has consumed the read data
          cnt_d <= std_logic_vector(unsigned(cnt_q) + to_unsigned(1, 8));
        end if;

      -- ~> we already wrote the first word here
      when STATE_WRITE =>

        axi_w_ready <= '1';

        -- consume a word here
        if (axi_w_valid = '1') then
          req_int     <= '1';
          we_int      <= '1';
          access_addr := next_address(req_addr_q, ax_req_q.len, ax_req_q.size, ax_req_q.burst);
          -- save the request address for the next cycle
          req_addr_d <= access_addr;
          -- increment beat counter
          cnt_d <= std_logic_vector(unsigned(cnt_q) + to_unsigned(1, 8));

          if (axi_w_last = '1') then
            state_d <= STATE_SEND_B;
          end if;
        end if;

      -- ~> send a write acknowledge back
      when STATE_SEND_B =>

        axi_b_valid <= '1';
        axi_b_id    <= ax_req_q.id;

        if (axi_b_ready = '1') then
          state_d <= STATE_IDLE;
        end if;

      when others =>

        state_d <= STATE_IDLE;

    end case;

    addr_int   <= access_addr;
    axi_r_last <= last_read_beat;

  end process p_next_request;

  -- Registers
  -- Latch the accepted request, burst count and current address.
  p_request_registers : process (clk_i, rst_ni)
  begin

    if (rst_ni = '0') then
      state_q    <= STATE_IDLE;
      ax_req_q   <= AX_REQ_ZERO;
      req_addr_q <= (others => '0');
      cnt_q      <= (others => '0');
    elsif (rising_edge(clk_i)) then
      state_q    <= state_d;
      ax_req_q   <= ax_req_d;
      req_addr_q <= req_addr_d;
      cnt_q      <= cnt_d;
    end if;

  end process p_request_registers;

  -- Map the word address and enabled byte lanes to the storage array.
  u_memory : peripheral_spram_generic_axi4
    generic map (
      AXI_ADDR_WIDTH => MEM_ABITS,
      AXI_DATA_WIDTH => AXI_DATA_WIDTH
    )
    port map (
      rst_ni => rst_ni,
      clk_i  => clk_i,
      req_i  => req_int,
      we_i   => we_int,
      be_i   => be_int,
      addr_i => addr_int(MEM_ABITS + LOG_NR_BYTES - 1 downto LOG_NR_BYTES),
      data_i => data_o_int,
      data_o => data_i_int
    );

end architecture rtl;
