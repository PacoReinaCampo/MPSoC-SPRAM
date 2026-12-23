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
--              Single Port RAM                                               --
--              Wishbone Bus Interface                                        --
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
--   Olof Kindgren <olof.kindgren@gmail.com>
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;
  use work.vhdl_pkg.all;
  use work.peripheral_wb_pkg.all;

-- Wishbone single-port RAM with byte-level write selection.

entity peripheral_spram_wb is
  generic (
    -- Memory parameters
    DEPTH   : integer := 256;
    MEMFILE : string  := "";
    -- Wishbone parameters
    DW : integer := 32;
    AW : integer := integer(ceil(log2(real(DEPTH))))
  );
  port (
    -- Bus timing uses wb_clk_i and active-high wb_rst_i.
    wb_clk_i : in    std_logic;
    wb_rst_i : in    std_logic;

    -- Cycle address, payload, byte enables and burst control.
    wb_adr_i : in    std_logic_vector(AW - 1 downto 0);
    wb_dat_i : in    std_logic_vector(DW - 1 downto 0);
    wb_sel_i : in    std_logic_vector(3 downto 0);
    wb_we_i  : in    std_logic;
    wb_bte_i : in    std_logic_vector(1 downto 0);
    wb_cti_i : in    std_logic_vector(2 downto 0);
    wb_cyc_i : in    std_logic;
    wb_stb_i : in    std_logic;

    -- Wishbone access controls and data signals.
    wb_ack_o : out   std_logic;
    wb_err_o : out   std_logic;
    wb_dat_o : out   std_logic_vector(DW - 1 downto 0)
  );
end entity peripheral_spram_wb;

-- Select a starting or burst address and qualify writes with acknowledgment.

architecture rtl of peripheral_spram_wb is

  component peripheral_spram_generic_wb
    generic (
      -- Memory depth and optional file selection.
      DEPTH   : integer := 256;
      MEMFILE : string  := "";

      -- Word address and data widths in bits.
      AW : integer := integer(ceil(log2(real(DEPTH))));
      DW : integer := 32
    );
    port (
      -- Memory clock and access controls.
      clk   : in    std_logic;
      we    : in    std_logic_vector(3 downto 0);
      din   : in    std_logic_vector(DW - 1 downto 0);
      waddr : in    std_logic_vector(AW - 1 downto 0);
      raddr : in    std_logic_vector(AW - 1 downto 0);
      dout  : out   std_logic_vector(DW - 1 downto 0)
    );
  end component peripheral_spram_generic_wb;

  -- Cycle classifications returned by the CTI decoder.
  constant CLASSIC_CYCLE : std_logic := '0';
  constant BURST_CYCLE   : std_logic := '1';

  -- Write-enable encodings for the two transfer directions.
  constant READ  : std_logic := '0';
  constant WRITE : std_logic := '1';

  -- Cycle type identifiers for classic and burst access.
  constant CTI_CLASSIC      : std_logic_vector(2 downto 0) := "000";
  constant CTI_CONST_BURST  : std_logic_vector(2 downto 0) := "001";
  constant CTI_INC_BURST    : std_logic_vector(2 downto 0) := "010";
  constant CTI_END_OF_BURST : std_logic_vector(2 downto 0) := "111";

  -- Burst extension codes select the address wrap boundary.
  constant BTE_LINEAR  : std_logic_vector(1 downto 0) := "00";
  constant BTE_WRAP_4  : std_logic_vector(1 downto 0) := "01";
  constant BTE_WRAP_8  : std_logic_vector(1 downto 0) := "10";
  constant BTE_WRAP_16 : std_logic_vector(1 downto 0) := "11";

  -- Saved transfer address and burst control state.
  signal adr_r     : std_logic_vector(AW - 1 downto 0);
  signal next_adr  : std_logic_vector(AW - 1 downto 0);
  signal valid     : std_logic;
  signal valid_r   : std_logic;
  signal is_last_r : std_logic;
  signal new_cycle : std_logic;
  signal adr       : std_logic_vector(AW - 1 downto 0);
  signal ram_we    : std_logic;

  -- Acknowledgment retained between transfers.
  signal wb_ack : std_logic;

  -- One write enable per selected byte.
  signal we_i : std_logic_vector(3 downto 0);

  -- Distinguish a classic cycle from a burst using CTI.

  function get_cycle_type (
    -- Cycle type identifier from the master.
    cti : std_logic_vector(2 downto 0)
  ) return std_logic is

    -- Decoded cycle classification.
    variable get_cycle_type_return : std_logic;

  begin

    if (cti = CTI_CLASSIC) then
      get_cycle_type_return := CLASSIC_CYCLE;
    else
      get_cycle_type_return := BURST_CYCLE;
    end if;

    return get_cycle_type_return;

  end function get_cycle_type;

  -- Detect a classic transfer or the end of a burst.

  function wb_is_last (
    -- Cycle type identifier from the master.
    cti : std_logic_vector(2 downto 0)
  ) return std_logic is

    -- End-of-cycle indication.
    variable wb_is_last_return : std_logic;

  begin

    case ((cti)) is

      when CTI_CLASSIC =>

        wb_is_last_return := '1';

      when CTI_CONST_BURST =>

        wb_is_last_return := '0';

      when CTI_INC_BURST =>

        wb_is_last_return := '0';

      when CTI_END_OF_BURST =>

        wb_is_last_return := '1';

      when others =>

        wb_is_last_return := '1';

    end case;

    return wb_is_last_return;

  end function wb_is_last;

  -- Advance the word index and restore byte addressing for the configured data width.

  function wb_next_adr (
    -- Current address, cycle type and burst extension.
    adr_i : std_logic_vector(AW - 1 downto 0);
    cti_i : std_logic_vector(2 downto 0);
    bte_i : std_logic_vector(1 downto 0)
  ) return std_logic_vector is

    -- Word index with byte-offset bits removed.
    variable word_addr : std_logic_vector(AW - 1 downto 0);

    -- Number of low address bits used for byte selection.
    variable shift : integer;

    -- Byte address reconstructed from the next word index.
    variable wb_next_adr_return : std_logic_vector(AW - 1 downto 0);

  begin

    if (DW = 64) then
      shift := 3;
    elsif (DW = 32) then
      shift := 2;
    elsif (DW = 16) then
      shift := 1;
    else
      shift := 0;
    end if;

    word_addr := std_logic_vector(unsigned(adr_i) srl shift);

    if (cti_i = CTI_INC_BURST) then

      case ((bte_i)) is

        when BTE_LINEAR =>

          word_addr := std_logic_vector(unsigned(word_addr) + to_unsigned(1, AW));

        when BTE_WRAP_4 =>

          word_addr := word_addr(AW - 1 downto 2) & std_logic_vector(unsigned(word_addr(1 downto 0)) + "01");

        when BTE_WRAP_8 =>

          word_addr := word_addr(AW - 1 downto 3) & std_logic_vector(unsigned(word_addr(2 downto 0)) + "001");

        when BTE_WRAP_16 =>

          word_addr := word_addr(AW - 1 downto 4) & std_logic_vector(unsigned(word_addr(3 downto 0)) + "0001");

        when others =>

          null;

      end case;

    end if;

    wb_next_adr_return := std_logic_vector(unsigned(word_addr) sll shift);
    return wb_next_adr_return;

  end function wb_next_adr;

begin

  valid <= wb_cyc_i and wb_stb_i;

  -- Record whether this transfer ends the current cycle.
  p_cycle_end : process (wb_clk_i)
  begin

    if (rising_edge(wb_clk_i)) then
      is_last_r <= wb_is_last(wb_cti_i);
    end if;

  end process p_cycle_end;

  new_cycle <= (valid and not valid_r) or is_last_r;

  next_adr <= wb_next_adr(adr_r, wb_cti_i, wb_bte_i);

  adr <= wb_adr_i when new_cycle = '1' else next_adr;

  -- Register the address and acknowledgment with synchronous reset priority.
  p_acknowledge : process (wb_clk_i)
  begin

    if (rising_edge(wb_clk_i)) then
      adr_r   <= adr;
      valid_r <= valid;
      -- Ack generation
      wb_ack <= valid and (not (to_stdlogic(wb_cti_i = "000") or to_stdlogic(wb_cti_i = "111")) or not wb_ack);
      if (wb_rst_i = '1') then
        adr_r   <= (others => '0');
        valid_r <= '0';
        wb_ack  <= '0';
      end if;
    end if;

  end process p_acknowledge;

  ram_we <= wb_we_i and valid and wb_ack;

  wb_ack_o <= wb_ack;

  -- No burst address error is signaled.
  wb_err_o <= '0';

  -- Map the word address and enabled byte lanes to the storage array.
  u_memory : peripheral_spram_generic_wb
    generic map (
      DEPTH   => DEPTH / 4,
      MEMFILE => MEMFILE,
      AW      => integer(ceil(log2(real(DEPTH / 4)))),
      DW      => DW
    )
    port map (
      clk   => wb_clk_i,
      we    => we_i,
      din   => wb_dat_i,
      waddr => adr_r(AW - 1 downto 2),
      raddr => adr(AW - 1 downto 2),
      dout  => wb_dat_o
    );

  we_i <= (ram_we & ram_we & ram_we & ram_we) and wb_sel_i;

end architecture rtl;
