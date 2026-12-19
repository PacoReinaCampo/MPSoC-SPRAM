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
--              TileLink Bus Interface                                        --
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

entity peripheral_spram_tl_vhdl is
  port (
    -- Common and peripheral signals
    rst                       : in  std_logic;
    clk                       : in  std_logic;

    -- BIU slave interface
    s_biu_stb                 : in  std_logic;
    s_biu_stb_ack             : out std_logic;
    s_biu_d_ack               : out std_logic;
    s_biu_d                   : in  std_logic_vector(63 downto 0);
    s_biu_adri                : in  std_logic_vector(63 downto 0);
    s_biu_adro                : out std_logic_vector(63 downto 0);
    s_biu_size                : in  std_logic_vector(2 downto 0);
    s_biu_type                : in  std_logic_vector(2 downto 0);
    s_biu_prot                : in  std_logic_vector(2 downto 0);
    s_biu_lock                : in  std_logic;
    s_biu_we                  : in  std_logic;
    s_biu_q                   : out std_logic_vector(63 downto 0);
    s_biu_ack                 : out std_logic;
    s_biu_err                 : out std_logic
  );
end entity peripheral_spram_tl_vhdl;

architecture rtl of peripheral_spram_tl_vhdl is
begin

  u_peripheral : entity work.peripheral_spram_tl
    port map (
      rst                       => rst,
      clk                       => clk,
      biu_stb_i                 => s_biu_stb,
      biu_stb_ack_o             => s_biu_stb_ack,
      biu_d_ack_o               => s_biu_d_ack,
      biu_d_i                   => s_biu_d,
      biu_adri_i                => s_biu_adri,
      biu_adro_o                => s_biu_adro,
      biu_size_i                => s_biu_size,
      biu_type_i                => s_biu_type,
      biu_prot_i                => s_biu_prot,
      biu_lock_i                => s_biu_lock,
      biu_we_i                  => s_biu_we,
      biu_q_o                   => s_biu_q,
      biu_ack_o                 => s_biu_ack,
      biu_err_o                 => s_biu_err
    );

end architecture rtl;
