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
--              AMBA4 APB Bus Interface                                       --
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
use work.peripheral_apb4_pkg.all;

entity peripheral_spram_apb4 is
  generic (
    MEM_SIZE  : integer := 0;           -- Memory in Bytes
    MEM_DEPTH : integer := 256;         -- Memory depth
    PLEN      : integer := PADDR_SIZE;
    XLEN      : integer := PDATA_SIZE
    );
  port (
    PRESETn : in std_logic;
    PCLK    : in std_logic;

    -- APB4 Slave Interface
    PSEL    : in  std_logic;
    PENABLE : in  std_logic;
    PADDR   : in  std_logic_vector(PLEN-1 downto 0);
    PWRITE  : in  std_logic;
    PWDATA  : in  std_logic_vector(XLEN-1 downto 0);
    PSTRB   : in  std_logic_vector((XLEN+7)/8-1 downto 0);
    PRDATA  : out std_logic_vector(XLEN-1 downto 0);
    PREADY  : out std_logic;
    PSLVERR : out std_logic
    );
end peripheral_spram_apb4;

architecture rtl of peripheral_spram_apb4 is

  ------------------------------------------------------------------------------
  -- Components
  ------------------------------------------------------------------------------

  component peripheral_spram_generic_apb4
    generic (
      ABITS : integer := 10;
      DBITS : integer := 32
      );
    port (
      rst_ni : in std_logic;
      clk_i  : in std_logic;

      req_i : in std_logic;
      we_i  : in std_logic;
      be_i  : in std_logic_vector((DBITS+7)/8-1 downto 0);

      addr_i : in  std_logic_vector(ABITS-1 downto 0);
      din_i  : in  std_logic_vector(DBITS-1 downto 0);
      dout_o : out std_logic_vector(DBITS-1 downto 0)
      );
  end component;

  ------------------------------------------------------------------------------
  -- Constants
  ------------------------------------------------------------------------------
  constant BE_SIZE : integer := (XLEN+7)/8;

  constant MEM_SIZE_DEPTH : integer := 8*MEM_SIZE/XLEN;
  constant REAL_MEM_DEPTH : integer := maximum(MEM_DEPTH, MEM_SIZE_DEPTH);
  constant MEM_ABITS      : integer := integer(ceil(log2(real(REAL_MEM_DEPTH))));
  constant MEM_ABITS_LSB  : integer := integer(ceil(log2(real(BE_SIZE))));

  ------------------------------------------------------------------------------
  -- Variables
  ------------------------------------------------------------------------------
  signal req_int : std_logic;
  signal we_int  : std_logic;
  signal be_int  : std_logic_vector(BE_SIZE-1 downto 0);
  signal dout    : std_logic_vector(XLEN-1 downto 0);

begin
  ------------------------------------------------------------------------------
  -- Module Body
  ------------------------------------------------------------------------------

  -- Read on SETUP phase so data is ready on ACCESS phase (0 wait states);
  -- Write commits at the end of ACCESS phase.
  req_int <= PSEL and ((PWRITE and PENABLE) or (not PWRITE and not PENABLE));
  we_int  <= PSEL and PENABLE and PWRITE;
  be_int  <= PSTRB;

  spram_generic_apb4 : peripheral_spram_generic_apb4
    generic map (
      ABITS => MEM_ABITS,
      DBITS => XLEN
      )
    port map (
      rst_ni => PRESETn,
      clk_i  => PCLK,

      req_i  => req_int,
      we_i   => we_int,
      be_i   => be_int,
      addr_i => PADDR(MEM_ABITS+MEM_ABITS_LSB-1 downto MEM_ABITS_LSB),
      din_i  => PWDATA,
      dout_o => dout
      );

  -- APB4 bus response
  PRDATA  <= dout;
  PREADY  <= '1';
  PSLVERR <= '0';
end rtl;
