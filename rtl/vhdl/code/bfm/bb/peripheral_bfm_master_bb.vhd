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
--              Peripheral-BFM for MPSoC                                      --
--              Bus Functional Model for MPSoC                                --
--              BackBone Bus Interface                                        --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2018-2025 by the author(s)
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
  use work.peripheral_bb_pkg.all;

-- Master interface for the BackBone bus functional model.

entity peripheral_bfm_master_bb is
  port (
    -- Global Signals
    mclk    : in    std_logic; -- Main system clock
    puc_rst : in    std_logic; -- Main system reset (high active)

    -- BackBone Bus (Master side)
    per_addr : out   std_logic_vector(BB_ADDR_WIDTH - 1 downto 0); -- Peripheral address (14-bit word address)
    per_din  : out   std_logic_vector(BB_DATA_WIDTH - 1 downto 0); -- Peripheral data output to slave
    per_en   : out   std_logic;                                    -- Peripheral enable (high active)
    per_we   : out   std_logic_vector(BB_WE_WIDTH - 1 downto 0);   -- Active-high byte write enables
    per_dout : in    std_logic_vector(BB_DATA_WIDTH - 1 downto 0)  -- Peripheral data input from slave
  );
end entity peripheral_bfm_master_bb;

-- Drive idle outputs on reset.

architecture rtl of peripheral_bfm_master_bb is

begin

  -- Clear the bus outputs on reset and otherwise retain their values.
  p_reset_outputs : process (mclk, puc_rst)
  begin

    if puc_rst = '1' then
      per_addr <= (others => '0');
      per_din  <= (others => '0');
      per_en   <= '0';
      per_we   <= (others => '0');
    elsif rising_edge(mclk) then
      null;
    end if;

  end process p_reset_outputs;

end architecture rtl;
