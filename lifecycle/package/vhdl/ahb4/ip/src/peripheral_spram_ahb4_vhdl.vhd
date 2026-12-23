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
--              AHB4 Bus Interface                                            --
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

-- Expose the AHB4 RAM with the physical ports used by the IP package.

entity peripheral_spram_ahb4_vhdl is
  port (
    -- Common and peripheral signals
    hreset_n : in    std_logic;
    hclk     : in    std_logic;

    -- AHB4 slave interface
    s_ahb4_hsel      : in    std_logic;
    s_ahb4_haddr     : in    std_logic_vector(63 downto 0);
    s_ahb4_hwdata    : in    std_logic_vector(63 downto 0);
    s_ahb4_hrdata    : out   std_logic_vector(63 downto 0);
    s_ahb4_hwrite    : in    std_logic;
    s_ahb4_hsize     : in    std_logic_vector(2 downto 0);
    s_ahb4_hburst    : in    std_logic_vector(2 downto 0);
    s_ahb4_hprot     : in    std_logic_vector(3 downto 0);
    s_ahb4_htrans    : in    std_logic_vector(1 downto 0);
    s_ahb4_hmastlock : in    std_logic;
    s_ahb4_hready    : in    std_logic;
    s_ahb4_hreadyout : out   std_logic;
    s_ahb4_hresp     : out   std_logic
  );
end entity peripheral_spram_ahb4_vhdl;

-- Map the packaged interface to the underlying memory controller.

architecture rtl of peripheral_spram_ahb4_vhdl is

begin

  -- Connect the AHB4 ports to the memory controller.
  u_peripheral : entity work.peripheral_spram_ahb4
    port map (
      hreset_n  => hreset_n,
      hclk      => hclk,
      hsel      => s_ahb4_hsel,
      haddr     => s_ahb4_haddr,
      hwdata    => s_ahb4_hwdata,
      hrdata    => s_ahb4_hrdata,
      hwrite    => s_ahb4_hwrite,
      hsize     => s_ahb4_hsize,
      hburst    => s_ahb4_hburst,
      hprot     => s_ahb4_hprot,
      htrans    => s_ahb4_htrans,
      hmastlock => s_ahb4_hmastlock,
      hready    => s_ahb4_hready,
      hreadyout => s_ahb4_hreadyout,
      hresp     => s_ahb4_hresp
    );

end architecture rtl;
