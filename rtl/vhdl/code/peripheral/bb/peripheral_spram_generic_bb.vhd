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
--              MSP430 CPU                                                    --
--              Single Port RAM                                               --
--              BackBone Bus Interface                                        --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2015-2025 by the author(s)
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
--   Olivier Girard <olgirard@gmail.com>
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.vhdl_pkg.all;
  use work.peripheral_bb_pkg.all;

-- Byte-writable word storage for the BackBone RAM adapter.

entity peripheral_spram_generic_bb is
  generic (
    AW       : integer := 7;             -- Word address width
    DW       : integer := BB_DATA_WIDTH; -- Data bus width (16-bit)
    MEM_SIZE : integer := 256            -- Memory size in bytes
  );
  port (
    -- Memory clock and access controls.
    clk     : in    std_logic;
    puc_rst : in    std_logic;
    we      : in    std_logic_vector(BB_WE_WIDTH - 1 downto 0);
    din     : in    std_logic_vector(DW - 1 downto 0);
    waddr   : in    std_logic_vector(AW - 1 downto 0);
    raddr   : in    std_logic_vector(AW - 1 downto 0);
    dout    : out   std_logic_vector(DW - 1 downto 0)
  );
end entity peripheral_spram_generic_bb;

-- Write selected bytes on the rising edge and provide combinational readback.

architecture rtl of peripheral_spram_generic_bb is

  -- Number of two-byte words in the array.
  constant MEM_WORDS : integer := MEM_SIZE / 2;

  -- Storage indexed by the word address.
  signal mem : std_logic_matrix_t(MEM_WORDS - 1 downto 0)(DW - 1 downto 0) := (others => (others => '0'));

begin

  -- Update only enabled byte lanes on the rising clock edge.
  p_byte_write : process (clk, puc_rst)
  begin

    if (puc_rst = '1') then
      mem <= (others => (others => '0'));
    elsif (rising_edge(clk)) then
      if (to_integer(unsigned(waddr)) < MEM_WORDS) then
        if (we(0) = '1') then
          mem(to_integer(unsigned(waddr)))(DW / 2 - 1 downto 0) <= din(DW / 2 - 1 downto 0);
        end if;
        if (we(1) = '1') then
          mem(to_integer(unsigned(waddr)))(DW - 1 downto DW / 2) <= din(DW - 1 downto DW / 2);
        end if;
      end if;
    end if;

  end process p_byte_write;

  dout <= mem(to_integer(unsigned(raddr)))
          when (to_integer(unsigned(raddr)) < MEM_WORDS) else (others => '0');

end architecture rtl;
