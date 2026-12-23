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
--              AMBA4 AHB-Lite Bus Interface                                  --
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
  use work.peripheral_ahb4_pkg.all;

-- AHB4 single-port RAM with byte-level write selection.

entity peripheral_spram_ahb4 is
  generic (
    MEM_SIZE          : integer := 0;   -- Memory in Bytes
    MEM_DEPTH         : integer := 256; -- Memory depth
    PLEN              : integer := 64;
    XLEN              : integer := 64;
    TECHNOLOGY        : string  := "GENERIC";
    REGISTERED_OUTPUT : string  := "NO"
  );
  port (
    -- Active-low reset and bus clock.
    hreset_n : in    std_logic;
    hclk     : in    std_logic;

    -- AHB Slave Interfaces (receive data from AHB Masters)
    -- AHB Masters connect to these ports
    hsel      : in    std_logic;
    haddr     : in    std_logic_vector(PLEN - 1 downto 0);
    hwdata    : in    std_logic_vector(XLEN - 1 downto 0);
    hrdata    : out   std_logic_vector(XLEN - 1 downto 0);
    hwrite    : in    std_logic;
    hsize     : in    std_logic_vector(2 downto 0);
    hburst    : in    std_logic_vector(2 downto 0);
    hprot     : in    std_logic_vector(3 downto 0);
    htrans    : in    std_logic_vector(1 downto 0);
    hmastlock : in    std_logic;
    hreadyout : out   std_logic;
    hready    : in    std_logic;
    hresp     : out   std_logic
  );
end entity peripheral_spram_ahb4;

-- Pipeline address-phase controls and forward data on a read-after-write conflict.

architecture rtl of peripheral_spram_ahb4 is

  component peripheral_spram_generic_ahb4
    generic (
      -- Word address and data widths in bits.
      ABITS : integer := 10;
      DBITS : integer := 32
    );
    port (
      -- Clock and active-low reset inputs.
      rst_ni : in    std_logic;
      clk_i  : in    std_logic;

      -- Write side
      waddr_i : in    std_logic_vector(ABITS - 1 downto 0);
      din_i   : in    std_logic_vector(DBITS - 1 downto 0);
      we_i    : in    std_logic;
      be_i    : in    std_logic_vector((DBITS + 7) / 8 - 1 downto 0);

      -- Read side
      raddr_i : in    std_logic_vector(ABITS - 1 downto 0);
      dout_o  : out   std_logic_vector(DBITS - 1 downto 0)
    );
  end component peripheral_spram_generic_ahb4;

  -- Number of byte lanes and corresponding address offset.
  constant BE_SIZE : integer := (XLEN + 7) / 8;

  -- Derive the implemented depth and address width from the requested capacity.
  constant MEM_SIZE_DEPTH : integer := 8 * MEM_SIZE / XLEN;
  constant REAL_MEM_DEPTH : integer := maximum(MEM_DEPTH, MEM_SIZE_DEPTH);
  constant MEM_ABITS      : integer := integer(ceil(log2(real(REAL_MEM_DEPTH))));
  constant MEM_ABITS_LSB  : integer := integer(ceil(log2(real(BE_SIZE))));

  -- Write-phase controls, saved address and contention tracking.
  signal we         : std_logic;
  signal be         : std_logic_vector(BE_SIZE - 1 downto 0);
  signal waddr      : std_logic_vector(PLEN - 1 downto 0);
  signal contention : std_logic;
  signal ready      : std_logic;

  -- Read-after-write detection and bypass data.
  signal mem_contention     : std_logic;
  signal mem_contention_reg : std_logic;
  signal mem_dout           : std_logic_vector(XLEN - 1 downto 0);
  signal din_dly            : std_logic_vector(XLEN - 1 downto 0);
  signal dout               : std_logic_vector(XLEN - 1 downto 0);

  function gen_be (
    -- Transfer size and byte address.
    hsize_s : std_logic_vector(2 downto 0);
    haddr_s : std_logic_vector(PLEN - 1 downto 0)
  ) return std_logic_vector is

    -- Unshifted mask and byte offset for lane alignment.
    variable full_be        : std_logic_vector(127 downto 0);
    variable haddr_masked   : std_logic_vector(6 downto 0);
    variable address_offset : std_logic_vector(6 downto 0);

    -- Lane enables after address alignment.
    variable gen_be_return : std_logic_vector(BE_SIZE - 1 downto 0);

  begin

    -- get number of active lanes for a 1024bit databus (max width) for this HSIZE
    case (hsize_s) is

      when HSIZE_B1024 =>

        full_be := X"FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF";

      when HSIZE_B512 =>

        full_be := X"0000000000000000FFFFFFFFFFFFFFFF";

      when HSIZE_B256 =>

        full_be := X"000000000000000000000000FFFFFFFF";

      when HSIZE_B128 =>

        full_be := X"0000000000000000000000000000FFFF";

      when HSIZE_DWORD =>

        full_be := X"000000000000000000000000000000FF";

      when HSIZE_WORD =>

        full_be := X"0000000000000000000000000000000F";

      when HSIZE_HWORD =>

        full_be := X"00000000000000000000000000000003";

      when others =>

        full_be := X"00000000000000000000000000000001";

    end case;

    -- What are the lesser bits in HADDR?
    case (XLEN) is

      when 1024 =>

        address_offset := "1111111";

      when 0512 =>

        address_offset := "0111111";

      when 0256 =>

        address_offset := "0011111";

      when 0128 =>

        address_offset := "0001111";

      when 0064 =>

        address_offset := "0000111";

      when 0032 =>

        address_offset := "0000011";

      when 0016 =>

        address_offset := "0000001";

      when others =>

        address_offset := "0000000";

    end case;

    -- generate masked address
    haddr_masked := haddr_s(6 downto 0) and address_offset;

    -- create byte-enable
    gen_be_return := std_logic_vector(unsigned(full_be(BE_SIZE - 1 downto 0)) sll to_integer(unsigned(haddr_masked)));
    return gen_be_return;

  end function gen_be;  -- gen_be

begin

  -- generate internal write signal
  -- This causes read/write contention, which is handled by memory
  p_write_enable : process (hclk)
  begin

    if (rising_edge(hclk)) then
      if (hready = '1') then
        we <= hsel and hwrite and to_stdlogic(htrans /= HTRANS_BUSY) and to_stdlogic(htrans /= HTRANS_IDLE);
      else
        we <= '0';
      end if;
    end if;

  end process p_write_enable;

  -- decode Byte-Enables
  p_byte_enables : process (hclk)
  begin

    if (rising_edge(hclk)) then
      if (hready = '1') then
        be <= gen_be(hsize, haddr);
      end if;
    end if;

  end process p_byte_enables;

  -- store write address
  p_write_address : process (hclk)
  begin

    if (rising_edge(hclk)) then
      if (hready = '1') then
        waddr <= haddr;
      end if;
    end if;

  end process p_write_address;

  -- Is there read/write contention on the memory?
  contention <= to_stdlogic(waddr(MEM_ABITS + MEM_ABITS_LSB - 1 downto MEM_ABITS_LSB) =
                            haddr(MEM_ABITS + MEM_ABITS_LSB - 1 downto MEM_ABITS_LSB))
                and we and hsel and hready and not hwrite
                and to_stdlogic(htrans /= HTRANS_BUSY) and to_stdlogic(htrans /= HTRANS_IDLE);

  -- if all bytes were written contention is/can be handled by memory
  -- otherwise stall a cycle (forced by N3S)
  -- We could do an exception for N3S here, but this file should be technology agnostic
  ready <= not (contention and reduce_nand(be));

  -- Hookup Memory Wrapper
  -- Use two-port memory, due to pipelined AHB bus;
  --   the actual write to memory is 1 cycle late, causing read/write overlap
  -- This assumes there are input registers on the memory
  u_memory : peripheral_spram_generic_ahb4
    generic map (
      ABITS => MEM_ABITS,
      DBITS => XLEN
    )
    port map (
      rst_ni  => hreset_n,
      clk_i   => hclk,
      waddr_i => waddr(MEM_ABITS + MEM_ABITS_LSB - 1 downto MEM_ABITS_LSB),
      din_i   => hwdata,
      we_i    => we,
      be_i    => be,
      raddr_i => haddr(MEM_ABITS + MEM_ABITS_LSB - 1 downto MEM_ABITS_LSB),
      dout_o  => mem_dout
    );

  -- Write-first bypass logic (integrated from 1r1w wrapper)
  mem_contention <= we and to_stdlogic(haddr(MEM_ABITS + MEM_ABITS_LSB - 1 downto MEM_ABITS_LSB) =
                                       waddr(MEM_ABITS + MEM_ABITS_LSB - 1 downto MEM_ABITS_LSB)) and reduce_and(be);

  -- Delay the contention flag and write data together for read forwarding.
  p_write_bypass : process (hclk)
  begin

    if (rising_edge(hclk)) then
      mem_contention_reg <= mem_contention;
      din_dly            <= hwdata;
    end if;

  end process p_write_bypass;

  dout <= din_dly when (mem_contention_reg = '1') else mem_dout;

  -- AHB bus response
  hresp <= HRESP_OKAY; -- always OK

  gen_read_path : if gen_direct : (REGISTERED_OUTPUT = "NO") generate
    -- Return the internal ready state after asynchronous reset.
    p_ready : process (hclk, hreset_n)
    begin

      if (hreset_n = '0') then
        hreadyout <= '1';
      elsif (rising_edge(hclk)) then
        hreadyout <= ready;
      end if;

    end process p_ready;

    hrdata <= dout;
  else gen_registered : generate
    -- Insert a wait state for a nonsequential read with registered output.
    p_read_wait : process (hclk, hreset_n)
    begin

      if (hreset_n = '0') then
        hreadyout <= '1';
      elsif (rising_edge(hclk)) then
        if (htrans = HTRANS_NONSEQ and hwrite = '0') then
          hreadyout <= '0';
        else
          hreadyout <= '1';
        end if;
      end if;

    end process p_read_wait;

    -- Capture read data on the rising clock edge.
    p_read_data : process (hclk)
    begin

      if (rising_edge(hclk)) then
        if (hready = '1') then
          hrdata <= dout;
        end if;
      end if;

    end process p_read_data;

  end generate gen_read_path;

end architecture rtl;
