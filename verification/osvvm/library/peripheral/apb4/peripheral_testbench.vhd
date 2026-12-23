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
--              Osvvm PERIPHERAL Testbench                                    --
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
  use std.env.all;

library osvvm;
  use osvvm.CoveragePkg.all;
  use work.peripheral_apb4_pkg.all;
  use work.peripheral_osvvm_design_pkg.all;
  use work.peripheral_osvvm_model_pkg.all;

-- Run self-checking APB4 transactions against the design and reference model.

entity peripheral_osvvm_tb is
end entity peripheral_osvvm_tb;

-- Use a common clock and stimulus for both targets and compare their responses.

architecture test of peripheral_osvvm_tb is

  -- Bus timing uses pclk and active-low presetn.
  signal pclk    : std_logic                                 := '0';
  signal presetn : std_logic                                 := '0';
  signal paddr   : std_logic_vector(PADDR_SIZE - 1 downto 0) := (others => '0');
  signal pprot   : std_logic_vector(2 downto 0)              := PPROT_NORMAL;
  signal psel    : std_logic                                 := '0';
  signal penable : std_logic                                 := '0';
  signal pwrite  : std_logic                                 := '0';
  signal pwdata  : std_logic_vector(PDATA_SIZE - 1 downto 0) := (others => '0');
  signal pstrb   : std_logic_vector(PSTRB_SIZE - 1 downto 0) := (others => '0');

  -- Paired APB4 outputs for the design and reference model.
  signal pready_dut  : std_logic;
  signal pready_ref  : std_logic;
  signal prdata_dut  : std_logic_vector(PDATA_SIZE - 1 downto 0);
  signal prdata_ref  : std_logic_vector(PDATA_SIZE - 1 downto 0);
  signal pslverr_dut : std_logic;
  signal pslverr_ref : std_logic;

begin

  pclk <= not pclk after 5 ns;

  -- Connect the design under test to the shared APB4 stimulus.
  u_dut : entity work.peripheral_osvvm_design
    port map (
      pclk    => pclk,
      presetn => presetn,
      paddr   => paddr,
      pprot   => pprot,
      psel    => psel,
      penable => penable,
      pwrite  => pwrite,
      pwdata  => pwdata,
      pstrb   => pstrb,
      pready  => pready_dut,
      prdata  => prdata_dut,
      pslverr => pslverr_dut
    );

  -- Connect the reference model to the shared APB4 stimulus.
  u_model : entity work.peripheral_osvvm_model
    port map (
      pclk    => pclk,
      presetn => presetn,
      paddr   => paddr,
      pprot   => pprot,
      psel    => psel,
      penable => penable,
      pwrite  => pwrite,
      pwdata  => pwdata,
      pstrb   => pstrb,
      pready  => pready_ref,
      prdata  => prdata_ref,
      pslverr => pslverr_ref
    );

  -- Apply reset, run directed transactions and stop after the final check.
  p_stimulus : process

    -- Accumulate coverage across the directed transactions.
    variable cov : bus_cov_bins_t := init_bus_cov;
    -- Hold the bus in reset before issuing the first request.

    procedure reset_bus is
    begin

      presetn <= '0';
      psel    <= '0';
      penable <= '0';
      pwrite  <= '0';
      paddr   <= (others => '0');
      pwdata  <= (others => '0');
      pstrb   <= (others => '0');
      wait until falling_edge(pclk);
      wait until falling_edge(pclk);
      presetn <= '1';
      wait until falling_edge(pclk);

    end procedure reset_bus;

    -- Drive a APB4 write and check completion on both targets.

    procedure apb_write (
      -- Transfer parameters for this APB4 transaction.
      constant ADDR    : in std_logic_vector(PADDR_SIZE - 1 downto 0);
      constant DATA    : in std_logic_vector(PDATA_SIZE - 1 downto 0);
      constant STRB    : in std_logic_vector(PSTRB_SIZE - 1 downto 0);
      constant EXP_ERR : in std_logic
    ) is
    begin

      wait until falling_edge(pclk);
      paddr   <= ADDR;
      pwdata  <= DATA;
      pstrb   <= STRB;
      pwrite  <= '1';
      psel    <= '1';
      penable <= '0';
      wait until falling_edge(pclk);
      penable <= '1';
      wait until rising_edge(pclk);

      while pready_dut /= '1' loop

        wait until rising_edge(pclk);

      end loop;

      -- Compare completion of the access phase.
      a_pready : assert pready_dut = pready_ref
        report "APB4 pready mismatch" severity failure;
      -- Check the write status on both targets.
      a_write_err : assert pslverr_dut = EXP_ERR and pslverr_ref = EXP_ERR
        report "APB4 write err mismatch" severity failure;
      wait until falling_edge(pclk);
      psel    <= '0';
      penable <= '0';

    end procedure apb_write;

    -- Issue a APB4 read and check the returned response.

    procedure apb_read (
      -- Transfer parameters for this APB4 transaction.
      constant ADDR     : in std_logic_vector(PADDR_SIZE - 1 downto 0);
      constant EXP_DATA : in std_logic_vector(PDATA_SIZE - 1 downto 0);
      constant EXP_ERR  : in std_logic
    ) is
    begin

      wait until falling_edge(pclk);
      paddr   <= ADDR;
      pwdata  <= (others => '0');
      pstrb   <= (others => '0');
      pwrite  <= '0';
      psel    <= '1';
      penable <= '0';
      wait until falling_edge(pclk);
      penable <= '1';
      wait until rising_edge(pclk);

      while pready_dut /= '1' loop

        wait until rising_edge(pclk);

      end loop;

      -- Compare completion of the access phase.
      a_pready : assert pready_dut = pready_ref
        report "APB4 pready mismatch" severity failure;
      -- Check the read status on both targets.
      a_read_err : assert pslverr_dut = EXP_ERR and pslverr_ref = EXP_ERR
        report "APB4 read err mismatch" severity failure;

      if EXP_ERR = PSLVERR_OKAY then
        -- Compare the returned data only for successful reads.
        a_read_data : assert prdata_dut = EXP_DATA and prdata_ref = EXP_DATA
          report "APB4 read data mismatch" severity failure;
      end if;

      wait until falling_edge(pclk);
      psel    <= '0';
      penable <= '0';

    end procedure apb_read;

  begin

    reset_bus;
    apb_write(x"00000004", x"12345678", "1111", PSLVERR_OKAY);
    mark_bus_bin(cov, COV_BIN_FULL_WRITE);
    apb_write(x"00000004", x"00AA00BB", "0101", PSLVERR_OKAY);
    mark_bus_bin(cov, COV_BIN_PART_WRITE);
    apb_read (x"00000004", x"12AA56BB", PSLVERR_OKAY);
    mark_bus_bin(cov, COV_BIN_READBACK);
    apb_read (x"00000400", x"00000000", PSLVERR_ERROR);
    mark_bus_bin(cov, COV_BIN_CORNER);
    -- Each directed scenario must have reached its coverage target.
    a_apb4_coverage : assert all_bus_bins_covered(cov)
      report "OSVVM APB4 coverage incomplete" severity failure;
    report "Peripheral osvvm APB4 template PASS" severity note;
    finish;
    wait;

  end process p_stimulus;

end architecture test;
