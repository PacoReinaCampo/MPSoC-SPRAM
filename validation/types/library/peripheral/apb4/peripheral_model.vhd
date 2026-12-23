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
--              Types PERIPHERAL Model Package & Reference                    --
--              AMBA4 APB4 Bus Interface                                      --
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
  use work.peripheral_apb4_pkg.all;

-- APB4 reference model declarations for the testbench.
package peripheral_types_model_pkg is

  component peripheral_types_model is
    generic (
      -- Number of addressable storage words.
      MEM_DEPTH : positive := 64
    );
    port (
      -- Bus timing uses pclk and active-low presetn.
      pclk    : in    std_logic;
      presetn : in    std_logic;

      -- APB4 transfer signals and response controls.
      paddr   : in    std_logic_vector(PADDR_SIZE - 1 downto 0);
      pprot   : in    std_logic_vector(2 downto 0);
      psel    : in    std_logic;
      penable : in    std_logic;
      pwrite  : in    std_logic;
      pwdata  : in    std_logic_vector(PDATA_SIZE - 1 downto 0);
      pstrb   : in    std_logic_vector(PSTRB_SIZE - 1 downto 0);

      -- APB4 transfer signals and response controls.
      pready  : out   std_logic;
      prdata  : out   std_logic_vector(PDATA_SIZE - 1 downto 0);
      pslverr : out   std_logic
    );
  end component peripheral_types_model;

  -- One APB4 request with its expected result.

  type bus_tx_t is record
    -- Request attributes and expected readback or status.
    is_write : boolean;
    addr     : std_logic_vector(PADDR_SIZE - 1 downto 0);
    strb     : std_logic_vector(PSTRB_SIZE - 1 downto 0);
    wdata    : std_logic_vector(PDATA_SIZE - 1 downto 0);
    exp_data : std_logic_vector(PDATA_SIZE - 1 downto 0);
    exp_err  : std_logic;
  end record;

  -- Ordered transactions for the stimulus loop.

  type bus_cases_t is array (natural range <>) of bus_tx_t;

  -- Directed transactions in execution order.
  constant BUS_TEST_VECTOR : bus_cases_t(0 to 6);

end package peripheral_types_model_pkg;

-- Define the directed APB4 transaction sequence.

package body peripheral_types_model_pkg is

  -- Keep the aggregate in transaction order, with one entry per transfer.

  function directed_cases return bus_cases_t is
  begin

    return (
      (true,  x"00000004", "1111", x"12345678", x"00000000", PSLVERR_OKAY),
      (true,  x"00000008", "1111", x"96A55A69", x"00000000", PSLVERR_OKAY),
      (false, x"00000004", "0000", x"00000000", x"12345678", PSLVERR_OKAY),
      (true,  x"00000004", "0101", x"00AA00BB", x"00000000", PSLVERR_OKAY),
      (false, x"00000004", "0000", x"00000000", x"12AA56BB", PSLVERR_OKAY),
      (false, x"00000008", "0000", x"00000000", x"96A55A69", PSLVERR_OKAY),
      (false, x"00000400", "0000", x"00000000", x"00000000", PSLVERR_ERROR)
    );

  end function directed_cases;

  -- Directed transactions in execution order.
  constant BUS_TEST_VECTOR : bus_cases_t(0 to 6) := directed_cases;

end package body peripheral_types_model_pkg;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.peripheral_apb4_pkg.all;

-- APB4 reference model with word storage and byte enables.

entity peripheral_types_model is
  generic (
    -- Number of addressable storage words.
    MEM_DEPTH : positive := 64
  );
  port (
    -- Bus timing uses pclk and active-low presetn.
    pclk    : in    std_logic;
    presetn : in    std_logic;

    -- APB4 transfer signals and response controls.
    paddr   : in    std_logic_vector(PADDR_SIZE - 1 downto 0);
    pprot   : in    std_logic_vector(2 downto 0);
    psel    : in    std_logic;
    penable : in    std_logic;
    pwrite  : in    std_logic;
    pwdata  : in    std_logic_vector(PDATA_SIZE - 1 downto 0);
    pstrb   : in    std_logic_vector(PSTRB_SIZE - 1 downto 0);

    -- APB4 transfer signals and response controls.
    pready  : out   std_logic;
    prdata  : out   std_logic_vector(PDATA_SIZE - 1 downto 0);
    pslverr : out   std_logic
  );
end entity peripheral_types_model;

-- Complete accesses during the selected enable phase.

architecture behavioral of peripheral_types_model is

  -- Storage indexed by word address.

  type mem_t is array (0 to MEM_DEPTH - 1) of std_logic_vector(PDATA_SIZE - 1 downto 0);

  -- Stored words and registered response signals.
  signal memory    : mem_t                                     := (others => (others => '0'));
  signal pready_q  : std_logic                                 := '0';
  signal prdata_q  : std_logic_vector(PDATA_SIZE - 1 downto 0) := (others => '0');
  signal pslverr_q : std_logic                                 := PSLVERR_OKAY;

begin

  pready  <= pready_q;
  prdata  <= prdata_q;
  pslverr <= pslverr_q;

  -- Update APB4 storage and response state on the rising clock edge.
  p_transfer : process (pclk, presetn)

    -- Word index and working values for the current access.
    variable idx      : integer range 0 to MEM_DEPTH - 1;
    variable addr_oob : boolean;
    variable word_v   : std_logic_vector(PDATA_SIZE - 1 downto 0);

  begin

    if presetn = '0' then
      memory    <= (others => (others => '0'));
      pready_q  <= '0';
      prdata_q  <= (others => '0');
      pslverr_q <= PSLVERR_OKAY;
    elsif rising_edge(pclk) then
      addr_oob := (paddr(PADDR_SIZE - 1 downto 8) /= x"000000");
      idx      := to_integer(unsigned(paddr(7 downto 2)));
      if psel = '1' and penable = '0' then
        -- APB4 SETUP phase
        pready_q <= '1';
        if addr_oob then
          pslverr_q <= PSLVERR_ERROR;
          if pwrite = '0' then
            prdata_q <= (others => '0');
          end if;
        else
          pslverr_q <= PSLVERR_OKAY;
          if pwrite = '0' then
            prdata_q <= memory(idx);
          end if;
        end if;
      elsif psel = '1' and penable = '1' and pready_q = '1' then
        -- APB4 ACCESS phase
        if pwrite = '1' and not addr_oob then
          word_v := memory(idx);

          for b in 0 to PSTRB_SIZE - 1 loop

            if pstrb(b) = '1' then
              word_v(8 * b + 7 downto 8 * b) := pwdata(8 * b + 7 downto 8 * b);
            end if;

          end loop;

          memory(idx) <= word_v;
        end if;
        pready_q  <= '0';
        pslverr_q <= PSLVERR_OKAY;
      else
        pready_q  <= '0';
        pslverr_q <= PSLVERR_OKAY;
      end if;
    end if;

  end process p_transfer;

end architecture behavioral;
