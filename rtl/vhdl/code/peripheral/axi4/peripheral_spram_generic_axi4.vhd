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
--              Memory - Technology Independent (Inferrable) Memory Wrapper   --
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

-- Byte-writable word storage for the AXI4 RAM adapter.

entity peripheral_spram_generic_axi4 is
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
end entity peripheral_spram_generic_axi4;

-- Write selected bytes on the rising edge and provide registered readback.

architecture rtl of peripheral_spram_generic_axi4 is

  -- Words indexed by the AXI memory address.

  type mem_array_t is array (2 ** AXI_ADDR_WIDTH - 1 downto 0) of std_logic_vector(AXI_DATA_WIDTH - 1 downto 0);

  signal mem_array : mem_array_t;    -- memory array

begin

  -- write side
  p_byte_write : process (clk_i)
  begin

    if (rising_edge(clk_i)) then
      if (req_i = '1' and we_i = '1') then

        for i in 0 to AXI_DATA_WIDTH / 8 - 1 loop

          if (be_i(i) = '1') then
            if (i * 8 + 8 > AXI_DATA_WIDTH) then
              mem_array(to_integer(unsigned(addr_i)))(AXI_DATA_WIDTH - 1 downto i * 8) <=
                                                                                          data_i(AXI_DATA_WIDTH - 1 downto i * 8);
            else
              mem_array(to_integer(unsigned(addr_i)))(i * 8 + 7 downto i * 8) <= data_i(i * 8 + 7 downto i * 8);
            end if;
          end if;

        end loop;

      end if;
    end if;

  end process p_byte_write;

  -- read side

  -- per Altera's recommendations. Prevents bypass logic
  p_read_data : process (clk_i, rst_ni)
  begin

    if (rst_ni = '0') then
      data_o <= (others => '0');
    elsif (rising_edge(clk_i)) then
      data_o <= mem_array(to_integer(unsigned(addr_i)));
    end if;

  end process p_read_data;

end architecture rtl;
