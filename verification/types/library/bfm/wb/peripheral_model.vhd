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
--              MPSoC-SPRAM Verification Template                             --
--              Types BFM Model Package & Reference                           --
--              WishBone B4 Bus Interface                                     --
--                                                                            --
--------------------------------------------------------------------------------
-- Copyright (c) 2022-2025 by the author(s)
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
  use work.peripheral_wb_pkg.all;

-- Wishbone reference model declarations for the testbench.
package peripheral_types_model_pkg is

  component peripheral_types_model is
    generic (
      -- Number of addressable storage words.
      MEM_DEPTH : positive := 64
    );
    port (
      -- Bus timing uses wb_clk_i and active-high wb_rst_i.
      wb_clk_i : in    std_logic;
      wb_rst_i : in    std_logic;

      -- Cycle address, payload, byte enables and burst control.
      wb_adr_i : in    std_logic_vector(WB_ADDR_WIDTH - 1 downto 0);
      wb_dat_i : in    std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
      wb_sel_i : in    std_logic_vector(WB_SEL_WIDTH - 1 downto 0);
      wb_we_i  : in    std_logic;
      wb_cyc_i : in    std_logic;
      wb_stb_i : in    std_logic;
      wb_cti_i : in    std_logic_vector(2 downto 0);
      wb_bte_i : in    std_logic_vector(1 downto 0);

      -- Read data and transfer termination indicators.
      wb_dat_o : out   std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
      wb_ack_o : out   std_logic;
      wb_err_o : out   std_logic;
      wb_rty_o : out   std_logic
    );
  end component peripheral_types_model;

  -- One Wishbone request with its expected result.

  type bus_tx_t is record
    -- Request attributes and expected readback or status.
    is_write : boolean;
    addr     : std_logic_vector(WB_ADDR_WIDTH - 1 downto 0);
    sel      : std_logic_vector(WB_SEL_WIDTH - 1 downto 0);
    cti      : std_logic_vector(2 downto 0);
    bte      : std_logic_vector(1 downto 0);
    wdata    : std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    exp_data : std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    exp_err  : std_logic;
  end record;

  -- Ordered transactions for the stimulus loop.

  type bus_cases_t is array (natural range <>) of bus_tx_t;

  -- Directed transactions in execution order.
  constant BUS_TEST_VECTOR : bus_cases_t(0 to 23);

end package peripheral_types_model_pkg;

-- Define the directed Wishbone transaction sequence.

package body peripheral_types_model_pkg is

  -- Keep the aggregate in transaction order, with one entry per transfer.

  function directed_cases return bus_cases_t is
  begin

    return (
      -- Classic full/partial writes and reads
      (true,  x"00000004", "1111", CTI_CLASSIC,      BTE_LINEAR, x"12345678", x"00000000", '0'),
      (true,  x"00000008", "1111", CTI_CLASSIC,      BTE_LINEAR, x"96A55A69", x"00000000", '0'),
      (false, x"00000004", "1111", CTI_CLASSIC,      BTE_LINEAR, x"00000000", x"12345678", '0'),
      (true,  x"00000004", "0101", CTI_CLASSIC,      BTE_LINEAR, x"00AA00BB", x"00000000", '0'),
      (false, x"00000004", "1111", CTI_CLASSIC,      BTE_LINEAR, x"00000000", x"12AA56BB", '0'),
      (false, x"00000008", "1111", CTI_CLASSIC,      BTE_LINEAR, x"00000000", x"96A55A69", '0'),
      -- Constant-address burst write + classic readback
      (true,  x"0000000C", "1111", CTI_CONST_BURST,  BTE_LINEAR, x"11112222", x"00000000", '0'),
      (true,  x"0000000C", "1111", CTI_END_OF_BURST, BTE_LINEAR, x"33334444", x"00000000", '0'),
      (false, x"0000000C", "1111", CTI_CLASSIC,      BTE_LINEAR, x"00000000", x"33334444", '0'),
      -- Linear incrementing burst write/read (3 beats each)
      (true,  x"00000010", "1111", CTI_INC_BURST,    BTE_LINEAR, x"A0A00001", x"00000000", '0'),
      (true,  x"00000014", "1111", CTI_INC_BURST,    BTE_LINEAR, x"A0A00002", x"00000000", '0'),
      (true,  x"00000018", "1111", CTI_END_OF_BURST, BTE_LINEAR, x"A0A00003", x"00000000", '0'),
      (false, x"00000010", "1111", CTI_INC_BURST,    BTE_LINEAR, x"00000000", x"A0A00001", '0'),
      (false, x"00000014", "1111", CTI_INC_BURST,    BTE_LINEAR, x"00000000", x"A0A00002", '0'),
      (false, x"00000018", "1111", CTI_END_OF_BURST, BTE_LINEAR, x"00000000", x"A0A00003", '0'),
      -- Wrap-4 incrementing burst write/read (4 beats each)
      (true,  x"00000028", "1111", CTI_INC_BURST,    BTE_WRAP_4, x"B0B00002", x"00000000", '0'),
      (true,  x"0000002C", "1111", CTI_INC_BURST,    BTE_WRAP_4, x"B0B00003", x"00000000", '0'),
      (true,  x"00000020", "1111", CTI_INC_BURST,    BTE_WRAP_4, x"B0B00000", x"00000000", '0'),
      (true,  x"00000024", "1111", CTI_END_OF_BURST, BTE_WRAP_4, x"B0B00001", x"00000000", '0'),
      (false, x"00000028", "1111", CTI_INC_BURST,    BTE_WRAP_4, x"00000000", x"B0B00002", '0'),
      (false, x"0000002C", "1111", CTI_INC_BURST,    BTE_WRAP_4, x"00000000", x"B0B00003", '0'),
      (false, x"00000020", "1111", CTI_INC_BURST,    BTE_WRAP_4, x"00000000", x"B0B00000", '0'),
      (false, x"00000024", "1111", CTI_END_OF_BURST, BTE_WRAP_4, x"00000000", x"B0B00001", '0'),
      -- Out-of-range error check
      (false, x"00000400", "1111", CTI_CLASSIC,      BTE_LINEAR, x"00000000", x"00000000", '1')
    );

  end function directed_cases;

  -- Directed transactions in execution order.
  constant BUS_TEST_VECTOR : bus_cases_t(0 to 23) := directed_cases;

end package body peripheral_types_model_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.peripheral_wb_pkg.all;

-- Wishbone reference model with word storage and byte enables.

entity peripheral_types_model is
  generic (
    -- Number of addressable storage words.
    MEM_DEPTH : positive := 64
  );
  port (
    -- Bus timing uses wb_clk_i and active-high wb_rst_i.
    wb_clk_i : in    std_logic;
    wb_rst_i : in    std_logic;

    -- Cycle address, payload, byte enables and burst control.
    wb_adr_i : in    std_logic_vector(WB_ADDR_WIDTH - 1 downto 0);
    wb_dat_i : in    std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    wb_sel_i : in    std_logic_vector(WB_SEL_WIDTH - 1 downto 0);
    wb_we_i  : in    std_logic;
    wb_cyc_i : in    std_logic;
    wb_stb_i : in    std_logic;
    wb_cti_i : in    std_logic_vector(2 downto 0);
    wb_bte_i : in    std_logic_vector(1 downto 0);

    -- Read data and transfer termination indicators.
    wb_dat_o : out   std_logic_vector(WB_DATA_WIDTH - 1 downto 0);
    wb_ack_o : out   std_logic;
    wb_err_o : out   std_logic;
    wb_rty_o : out   std_logic
  );
end entity peripheral_types_model;

-- Qualify transfers with cycle and strobe and return acknowledgment or error.

architecture behavioral of peripheral_types_model is

  -- Storage indexed by word address.

  type mem_t is array (0 to MEM_DEPTH - 1) of std_logic_vector(WB_DATA_WIDTH - 1 downto 0);

  -- Stored words and registered response signals.
  signal memory  : mem_t                                        := (others => (others => '0'));
  signal dat_o_q : std_logic_vector(WB_DATA_WIDTH - 1 downto 0) := (others => '0');
  signal ack_o_q : std_logic                                    := '0';
  signal err_o_q : std_logic                                    := '0';

begin

  wb_dat_o <= dat_o_q;
  wb_ack_o <= ack_o_q;
  wb_err_o <= err_o_q;
  wb_rty_o <= '0';

  -- Update Wishbone storage and response state on the rising clock edge.
  p_transfer : process (wb_clk_i, wb_rst_i)

    -- Word index and working values for the current access.
    variable idx      : integer range 0 to MEM_DEPTH - 1;
    variable addr_oob : boolean;
    variable word_v   : std_logic_vector(WB_DATA_WIDTH - 1 downto 0);

  begin

    if wb_rst_i = '1' then
      memory  <= (others => (others => '0'));
      dat_o_q <= (others => '0');
      ack_o_q <= '0';
      err_o_q <= '0';
    elsif rising_edge(wb_clk_i) then
      ack_o_q <= '0';
      err_o_q <= '0';
      if wb_cyc_i = '1' and wb_stb_i = '1' and ack_o_q = '0' and err_o_q = '0' then
        addr_oob := (wb_adr_i(WB_ADDR_WIDTH - 1 downto 8) /= x"000000");
        idx      := to_integer(unsigned(wb_adr_i(7 downto 2)));
        if addr_oob then
          err_o_q <= '1';
          dat_o_q <= (others => '0');
        else
          ack_o_q <= '1';
          if wb_we_i = '1' then
            word_v := memory(idx);

            for b in 0 to WB_SEL_WIDTH - 1 loop

              if wb_sel_i(b) = '1' then
                word_v(8 * b + 7 downto 8 * b) := wb_dat_i(8 * b + 7 downto 8 * b);
              end if;

            end loop;

            memory(idx) <= word_v;
          else
            dat_o_q <= memory(idx);
          end if;
        end if;
      end if;
    end if;

  end process p_transfer;

end architecture behavioral;
