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
use ieee.math_real.all;

use work.vhdl_pkg.all;
use work.peripheral_bb_pkg.all;

-- BackBone Bus 16-bit Single-Port RAM
entity peripheral_spram_bb is
  generic (
    BASE_ADDR : std_logic_vector(14 downto 0) := BB_BASE_ADDR;  -- Peripheral base byte address
    MEM_SIZE  : integer                       := 256;           -- Memory size in bytes
    AW        : integer                       := 7;             -- Word address width
    DW        : integer                       := BB_DATA_WIDTH  -- Data bus width (16-bit)
  );
  port (
    per_dout : out std_logic_vector(BB_DATA_WIDTH - 1 downto 0);  -- Peripheral data output
    mclk     : in  std_logic;                                     -- Main system clock
    per_addr : in  std_logic_vector(BB_ADDR_WIDTH - 1 downto 0);  -- Peripheral address (14-bit word address)
    per_din  : in  std_logic_vector(BB_DATA_WIDTH - 1 downto 0);  -- Peripheral data input
    per_en   : in  std_logic;                                     -- Peripheral enable (high active)
    per_we   : in  std_logic_vector(BB_WE_WIDTH - 1 downto 0);    -- Peripheral write enable (high active, byte strobes)
    puc_rst  : in  std_logic                                      -- Main system reset (high active)
  );
end peripheral_spram_bb;

architecture rtl of peripheral_spram_bb is

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  constant BASE_WORD : unsigned(BB_ADDR_WIDTH - 1 downto 0) := unsigned(BASE_ADDR(14 downto 1));
  constant MEM_WORDS : integer                              := MEM_SIZE / 2;

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------
  component peripheral_spram_generic_bb
    generic (
      AW       : integer := 7;
      DW       : integer := BB_DATA_WIDTH;
      MEM_SIZE : integer := 256
    );
    port (
      clk     : in  std_logic;
      puc_rst : in  std_logic;
      we      : in  std_logic_vector(BB_WE_WIDTH - 1 downto 0);
      din     : in  std_logic_vector(DW - 1 downto 0);
      waddr   : in  std_logic_vector(AW - 1 downto 0);
      raddr   : in  std_logic_vector(AW - 1 downto 0);
      dout    : out std_logic_vector(DW - 1 downto 0)
    );
  end component;

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------
  signal reg_sel     : std_logic;
  signal word_offset : unsigned(BB_ADDR_WIDTH - 1 downto 0);
  signal mem_addr    : std_logic_vector(AW - 1 downto 0);
  signal reg_read    : std_logic;
  signal reg_we      : std_logic_vector(BB_WE_WIDTH - 1 downto 0);
  signal reg_rd      : std_logic;
  signal mem_dout    : std_logic_vector(DW - 1 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Module Body
  ------------------------------------------------------------------------------
  -- 1) Address decoder
  reg_sel <= '1' when (per_en = '1'
                       and unsigned(per_addr) >= BASE_WORD
                       and unsigned(per_addr) < (BASE_WORD + to_unsigned(MEM_WORDS, BB_ADDR_WIDTH)))
             else '0';
  word_offset <= unsigned(per_addr) - BASE_WORD;
  mem_addr    <= std_logic_vector(word_offset(AW - 1 downto 0));

  -- 2) Read / byte-lane write enables
  reg_read <= '1' when (per_we = "00") else '0';
  reg_we   <= (reg_sel and per_we(1)) & (reg_sel and per_we(0));
  reg_rd   <= reg_sel and reg_read;

  -- 3) Generic 16-bit SPRAM storage
  spram_generic_bb : peripheral_spram_generic_bb
    generic map (
      AW       => AW,
      DW       => DW,
      MEM_SIZE => MEM_SIZE
    )
    port map (
      clk     => mclk,
      puc_rst => puc_rst,
      we      => reg_we,
      din     => per_din,
      waddr   => mem_addr,
      raddr   => mem_addr,
      dout    => mem_dout
    );

  -- 4) Data output generation (OR-bus compatible: 0x0000 when unselected or during write)
  per_dout <= mem_dout when (reg_rd = '1') else (others => '0');
end rtl;
