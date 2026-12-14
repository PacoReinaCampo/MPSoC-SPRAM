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
--              AMBA4 AXI-Lite Bus Interface                                  --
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

entity peripheral_spram_axi4 is
  generic (
    AXI_ID_WIDTH   : integer := 10;
    AXI_ADDR_WIDTH : integer := 64;
    AXI_DATA_WIDTH : integer := 64;
    AXI_STRB_WIDTH : integer := 8;
    AXI_USER_WIDTH : integer := 10;
    MEM_ABITS      : integer := 10
    );
  port (
    clk_i  : in std_logic;              -- Clock
    rst_ni : in std_logic;              -- Asynchronous reset active low

    axi_aw_id     : in  std_logic_vector(AXI_ID_WIDTH-1 downto 0);
    axi_aw_addr   : in  std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
    axi_aw_len    : in  std_logic_vector(7 downto 0);
    axi_aw_size   : in  std_logic_vector(2 downto 0);
    axi_aw_burst  : in  std_logic_vector(1 downto 0);
    axi_aw_lock   : in  std_logic;
    axi_aw_cache  : in  std_logic_vector(3 downto 0);
    axi_aw_prot   : in  std_logic_vector(2 downto 0);
    axi_aw_qos    : in  std_logic_vector(3 downto 0);
    axi_aw_region : in  std_logic_vector(3 downto 0);
    axi_aw_user   : in  std_logic_vector(AXI_USER_WIDTH-1 downto 0);
    axi_aw_valid  : in  std_logic;
    axi_aw_ready  : out std_logic;

    axi_ar_id     : in  std_logic_vector(AXI_ID_WIDTH-1 downto 0);
    axi_ar_addr   : in  std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
    axi_ar_len    : in  std_logic_vector(7 downto 0);
    axi_ar_size   : in  std_logic_vector(2 downto 0);
    axi_ar_burst  : in  std_logic_vector(1 downto 0);
    axi_ar_lock   : in  std_logic;
    axi_ar_cache  : in  std_logic_vector(3 downto 0);
    axi_ar_prot   : in  std_logic_vector(2 downto 0);
    axi_ar_qos    : in  std_logic_vector(3 downto 0);
    axi_ar_region : in  std_logic_vector(3 downto 0);
    axi_ar_user   : in  std_logic_vector(AXI_USER_WIDTH-1 downto 0);
    axi_ar_valid  : in  std_logic;
    axi_ar_ready  : out std_logic;

    axi_w_data  : in  std_logic_vector(AXI_DATA_WIDTH-1 downto 0);
    axi_w_strb  : in  std_logic_vector(AXI_STRB_WIDTH-1 downto 0);
    axi_w_last  : in  std_logic;
    axi_w_user  : in  std_logic_vector(AXI_USER_WIDTH-1 downto 0);
    axi_w_valid : in  std_logic;
    axi_w_ready : out std_logic;

    axi_r_id    : out std_logic_vector(AXI_ID_WIDTH-1 downto 0);
    axi_r_data  : out std_logic_vector(AXI_DATA_WIDTH-1 downto 0);
    axi_r_resp  : out std_logic_vector(1 downto 0);
    axi_r_last  : out std_logic;
    axi_r_user  : out std_logic_vector(AXI_USER_WIDTH-1 downto 0);
    axi_r_valid : out std_logic;
    axi_r_ready : in  std_logic;

    axi_b_id    : out std_logic_vector(AXI_ID_WIDTH-1 downto 0);
    axi_b_resp  : out std_logic_vector(1 downto 0);
    axi_b_user  : out std_logic_vector(AXI_USER_WIDTH-1 downto 0);
    axi_b_valid : out std_logic;
    axi_b_ready : in  std_logic
    );
end peripheral_spram_axi4;

architecture rtl of peripheral_spram_axi4 is

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------

  component peripheral_spram_generic_axi4
    generic (
      AXI_ADDR_WIDTH : integer := 10;
      AXI_DATA_WIDTH : integer := 32
      );
    port (
      rst_ni : in std_logic;
      clk_i  : in std_logic;

      req_i : in std_logic;
      we_i  : in std_logic;

      be_i : in std_logic_vector(AXI_DATA_WIDTH/8-1 downto 0);

      addr_i : in std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
      data_i : in std_logic_vector(AXI_DATA_WIDTH-1 downto 0);

      data_o : out std_logic_vector(AXI_DATA_WIDTH-1 downto 0)
      );
  end component;

  ------------------------------------------------------------------------------
  -- Constants & Types
  ------------------------------------------------------------------------------

  -- AXI has the following rules governing the use of bursts:
  -- - for wrapping bursts, the burst length must be 2, 4, 8, or 16
  -- - a burst must not cross a 4KB address boundary
  -- - early termination of bursts is not supported.
  subtype axi_burst_t is std_logic_vector(1 downto 0);

  constant FIXED : axi_burst_t := "00";
  constant INCR  : axi_burst_t := "01";
  constant WRAP  : axi_burst_t := "10";

  constant LOG_NR_BYTES : integer := integer(ceil(log2(real(AXI_DATA_WIDTH/8))));

  type ax_req_t is record
    id    : std_logic_vector(AXI_ID_WIDTH-1 downto 0);
    addr  : std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
    len   : std_logic_vector(7 downto 0);
    size  : std_logic_vector(2 downto 0);
    burst : axi_burst_t;
  end record;

  constant AX_REQ_ZERO : ax_req_t := (
    id    => (others => '0'),
    addr  => (others => '0'),
    len   => (others => '0'),
    size  => (others => '0'),
    burst => FIXED
    );

  type state_t is (IDLE, READ, WRITE, SEND_B, WAIT_WVALID);

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------

  -- Registers
  signal state_d, state_q       : state_t;
  signal ax_req_d, ax_req_q     : ax_req_t;
  signal req_addr_d, req_addr_q : std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
  signal cnt_d, cnt_q           : std_logic_vector(7 downto 0);

  signal req_int    : std_logic;
  signal we_int     : std_logic;
  signal be_int     : std_logic_vector(AXI_DATA_WIDTH/8-1 downto 0);
  signal addr_int   : std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
  signal data_i_int : std_logic_vector(AXI_DATA_WIDTH-1 downto 0);
  signal data_o_int : std_logic_vector(AXI_DATA_WIDTH-1 downto 0);

  ------------------------------------------------------------------------------
  -- Functions
  ------------------------------------------------------------------------------

  function get_wrap_boundary (
    unaligned_address : std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
    len               : std_logic_vector(7 downto 0)
    ) return std_logic_vector is
    variable warp_address : std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
  begin
    warp_address := (others => '0');
    -- for wrapping transfers ax_len can only be of size 1, 3, 7 or 15
    if (len = X"01") then
      warp_address(AXI_ADDR_WIDTH-1 downto 1+LOG_NR_BYTES) := unaligned_address(AXI_ADDR_WIDTH-1 downto 1+LOG_NR_BYTES);
    elsif (len = X"03") then
      warp_address(AXI_ADDR_WIDTH-1 downto 2+LOG_NR_BYTES) := unaligned_address(AXI_ADDR_WIDTH-1 downto 2+LOG_NR_BYTES);
    elsif (len = X"07") then
      warp_address(AXI_ADDR_WIDTH-1 downto 3+LOG_NR_BYTES) := unaligned_address(AXI_ADDR_WIDTH-1 downto 3+LOG_NR_BYTES);
    elsif (len = X"0F") then
      warp_address(AXI_ADDR_WIDTH-1 downto 4+LOG_NR_BYTES) := unaligned_address(AXI_ADDR_WIDTH-1 downto 4+LOG_NR_BYTES);
    end if;

    return warp_address;
  end get_wrap_boundary;

begin
  ------------------------------------------------------------------------------
  -- Module Body
  ------------------------------------------------------------------------------

  processing_0 : process (all)
    variable v_aligned_address     : std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
    variable v_wrap_boundary       : std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
    variable v_upper_wrap_boundary : std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
    variable v_cons_addr           : std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
    variable v_addr_int            : std_logic_vector(AXI_ADDR_WIDTH-1 downto 0);
    variable v_axi_r_last          : std_logic;
  begin
    -- address generation
    v_aligned_address := (others => '0');
    v_aligned_address(AXI_ADDR_WIDTH-1 downto LOG_NR_BYTES) := ax_req_q.addr(AXI_ADDR_WIDTH-1 downto LOG_NR_BYTES);
    v_wrap_boundary       := get_wrap_boundary(ax_req_q.addr, ax_req_q.len);
    -- this will overflow
    v_upper_wrap_boundary := std_logic_vector(unsigned(v_wrap_boundary) + shift_left(resize(unsigned('0' & ax_req_q.len) + 1, AXI_ADDR_WIDTH), LOG_NR_BYTES));
    -- calculate consecutive address
    v_cons_addr           := std_logic_vector(unsigned(v_aligned_address) + shift_left(resize(unsigned(cnt_q), AXI_ADDR_WIDTH), LOG_NR_BYTES));

    -- Transaction attributes
    -- default assignments
    state_d      <= state_q;
    ax_req_d     <= ax_req_q;
    req_addr_d   <= req_addr_q;
    cnt_d        <= cnt_q;
    -- Memory default assignments
    data_o_int   <= axi_w_data;
    be_int       <= axi_w_strb(AXI_DATA_WIDTH/8-1 downto 0);
    we_int       <= '0';
    req_int      <= '0';
    v_addr_int   := (others => '0');
    -- AXI assignments
    -- request
    axi_aw_ready <= '0';
    axi_ar_ready <= '0';
    -- read response channel
    axi_r_valid  <= '0';
    axi_r_data   <= data_i_int;
    axi_r_resp   <= (others => '0');
    v_axi_r_last := '0';
    axi_r_id     <= ax_req_q.id;
    axi_r_user   <= (others => '0');
    -- slave write data channel
    axi_w_ready  <= '0';
    -- write response channel
    axi_b_valid  <= '0';
    axi_b_resp   <= (others => '0');
    axi_b_id     <= (others => '0');
    axi_b_user   <= (others => '0');

    case (state_q) is
      when IDLE =>
        -- Wait for a read or write
        -- Read
        if (axi_ar_valid = '1') then
          axi_ar_ready   <= '1';
          -- sample ax
          ax_req_d.id    <= axi_ar_id;
          ax_req_d.addr  <= axi_ar_addr;
          ax_req_d.len   <= axi_ar_len;
          ax_req_d.size  <= axi_ar_size;
          ax_req_d.burst <= axi_ar_burst;
          state_d        <= READ;
          -- we can request the first address, this saves us time
          req_int        <= '1';
          v_addr_int     := axi_ar_addr;
          -- save the address
          req_addr_d     <= axi_ar_addr;
          -- save the ar_len
          cnt_d          <= std_logic_vector(to_unsigned(1, 8));
        -- Write
        elsif (axi_aw_valid = '1') then
          axi_aw_ready   <= '1';
          axi_w_ready    <= '1';
          v_addr_int     := axi_aw_addr;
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
              state_d <= SEND_B;
            else
              state_d <= WRITE;
            end if;
            cnt_d <= std_logic_vector(to_unsigned(1, 8));
          else
            -- we still have to wait for the first w_valid to arrive
            state_d <= WAIT_WVALID;
          end if;
        end if;

      -- ~> we are still missing a w_valid
      when WAIT_WVALID =>
        axi_w_ready <= '1';
        v_addr_int  := ax_req_q.addr;
        -- we can now make our first request
        if (axi_w_valid = '1') then
          req_int <= '1';
          we_int  <= '1';
          if (axi_w_last = '1') then
            state_d <= SEND_B;
          else
            state_d <= WRITE;
          end if;
          cnt_d <= std_logic_vector(to_unsigned(1, 8));
        end if;

      when READ =>
        -- keep request to memory high
        req_int      <= '1';
        v_addr_int   := req_addr_q;
        -- send the response
        axi_r_valid  <= '1';
        axi_r_data   <= data_i_int;
        axi_r_id     <= ax_req_q.id;
        v_axi_r_last := to_stdlogic(unsigned(cnt_q) = (unsigned(ax_req_q.len) + to_unsigned(1, 8)));

        -- check that the master is ready, the slave must not wait on this
        if (axi_r_ready = '1') then
          -- Next address generation
          -- handle the correct burst type
          case (ax_req_q.burst) is
            when FIXED | INCR =>
              v_addr_int := v_cons_addr;
            when WRAP =>
              -- check if the address reached wrap boundary
              if (unsigned(v_cons_addr) = unsigned(v_upper_wrap_boundary)) then
                v_addr_int := v_wrap_boundary;
              -- address wrapped beyond boundary
              elsif (unsigned(v_cons_addr) > unsigned(v_upper_wrap_boundary)) then
                v_addr_int := std_logic_vector(unsigned(ax_req_q.addr) + shift_left(resize(unsigned(cnt_q) - unsigned(ax_req_q.len), AXI_ADDR_WIDTH), LOG_NR_BYTES));
              else
                -- we are still in the incremental regime
                v_addr_int := v_cons_addr;
              end if;
            when others =>
              v_addr_int := v_cons_addr;
          end case;
          -- we need to change the address here for the upcoming request
          -- we sent the last byte -> go back to idle
          if (v_axi_r_last = '1') then
            state_d <= IDLE;
            -- we already got everything
            req_int <= '0';
          end if;
          -- save the request address for the next cycle
          req_addr_d <= v_addr_int;
          -- increment beat counter as the master has consumed the read data
          cnt_d      <= std_logic_vector(unsigned(cnt_q) + to_unsigned(1, 8));
        end if;

      -- ~> we already wrote the first word here
      when WRITE =>
        axi_w_ready <= '1';

        -- consume a word here
        if (axi_w_valid = '1') then
          req_int <= '1';
          we_int  <= '1';
          -- Next address generation
          -- handle the correct burst type
          case (ax_req_q.burst) is
            when FIXED | INCR =>
              v_addr_int := v_cons_addr;
            when WRAP =>
              -- check if the address reached wrap boundary
              if (unsigned(v_cons_addr) = unsigned(v_upper_wrap_boundary)) then
                v_addr_int := v_wrap_boundary;
              -- address wrapped beyond boundary
              elsif (unsigned(v_cons_addr) > unsigned(v_upper_wrap_boundary)) then
                v_addr_int := std_logic_vector(unsigned(ax_req_q.addr) + shift_left(resize(unsigned(cnt_q) - unsigned(ax_req_q.len), AXI_ADDR_WIDTH), LOG_NR_BYTES));
              else
                -- we are still in the incremental regime
                v_addr_int := v_cons_addr;
              end if;
            when others =>
              v_addr_int := v_cons_addr;
          end case;
          -- save the request address for the next cycle
          req_addr_d <= v_addr_int;
          -- increment beat counter
          cnt_d      <= std_logic_vector(unsigned(cnt_q) + to_unsigned(1, 8));

          if (axi_w_last = '1') then
            state_d <= SEND_B;
          end if;
        end if;

      -- ~> send a write acknowledge back
      when SEND_B =>
        axi_b_valid <= '1';
        axi_b_id    <= ax_req_q.id;
        if (axi_b_ready = '1') then
          state_d <= IDLE;
        end if;

      when others =>
        state_d <= IDLE;
    end case;

    addr_int   <= v_addr_int;
    axi_r_last <= v_axi_r_last;
  end process;

  -- Registers
  processing_1 : process (clk_i, rst_ni)
  begin
    if (rst_ni = '0') then
      state_q    <= IDLE;
      ax_req_q   <= AX_REQ_ZERO;
      req_addr_q <= (others => '0');
      cnt_q      <= (others => '0');
    elsif (rising_edge(clk_i)) then
      state_q    <= state_d;
      ax_req_q   <= ax_req_d;
      req_addr_q <= req_addr_d;
      cnt_q      <= cnt_d;
    end if;
  end process;

  spram_generic_axi4 : peripheral_spram_generic_axi4
    generic map (
      AXI_ADDR_WIDTH => MEM_ABITS,
      AXI_DATA_WIDTH => AXI_DATA_WIDTH
      )
    port map (
      rst_ni => rst_ni,
      clk_i  => clk_i,

      req_i => req_int,
      we_i  => we_int,

      be_i => be_int,

      addr_i => addr_int(MEM_ABITS+LOG_NR_BYTES-1 downto LOG_NR_BYTES),
      data_i => data_o_int,

      data_o => data_i_int
      );

end rtl;
