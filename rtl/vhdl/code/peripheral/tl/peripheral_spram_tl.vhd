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
--              Bus Interface Unit                                            --
--              TILELINK Bus Interface                                        --
--                                                                            --
--------------------------------------------------------------------------------

-- Copyright (c) 2017-2018 by the author(s)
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
--   Francisco Javier Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;
  use work.vhdl_pkg.all;
  use work.peripheral_biu_pkg.all;

-- Connect the core bus interface unit to byte-writable word storage.

entity peripheral_spram_tl is
  generic (
    -- TileLink interface dimensions and configuration.
    XLEN      : integer := 64;
    PLEN      : integer := 64;
    MEM_ABITS : integer := 10
  );
  port (
    -- Clock and active-low reset inputs.
    rst : in    std_logic;
    clk : in    std_logic;

    -- TILELINK Bus (Core ports)
    biu_stb_i     : in    std_logic;                    -- strobe
    biu_stb_ack_o : out   std_logic;                    -- strobe acknowledge; can send new strobe
    biu_d_ack_o   : out   std_logic;                    -- data acknowledge (send new biu_d_i); for pipelined buses
    biu_adri_i    : in    std_logic_vector(PLEN - 1 downto 0);
    biu_adro_o    : out   std_logic_vector(PLEN - 1 downto 0);
    biu_size_i    : in    std_logic_vector(2 downto 0); -- transfer size
    biu_type_i    : in    std_logic_vector(2 downto 0); -- burst type
    biu_prot_i    : in    std_logic_vector(2 downto 0); -- protection
    -- Lock, write enable and bidirectional transfer data.
    biu_lock_i : in    std_logic;
    biu_we_i   : in    std_logic;
    biu_d_i    : in    std_logic_vector(XLEN - 1 downto 0);
    biu_q_o    : out   std_logic_vector(XLEN - 1 downto 0);
    biu_ack_o  : out   std_logic; -- transfer acknowledge
    biu_err_o  : out   std_logic  -- transfer error
  );
end entity peripheral_spram_tl;

-- Track burst addresses and translate transfer sizes into byte enables.

architecture rtl of peripheral_spram_tl is

  component peripheral_spram_generic_tl
    generic (
      -- Address and data widths for the memory interface.
      PLEN : integer := 10;
      XLEN : integer := 64
    );
    port (
      -- Clock and active-low reset inputs.
      rst : in    std_logic;
      clk : in    std_logic;

      -- Write qualification and byte selection.
      req_i  : in    std_logic;
      we_i   : in    std_logic;
      be_i   : in    std_logic_vector((XLEN + 7) / 8 - 1 downto 0);
      addr_i : in    std_logic_vector(PLEN - 1 downto 0);
      data_i : in    std_logic_vector(XLEN - 1 downto 0);
      data_o : out   std_logic_vector(XLEN - 1 downto 0)
    );
  end component peripheral_spram_generic_tl;

  -- Number of byte lanes and corresponding address offset.
  constant BE_SIZE  : integer := (XLEN + 7) / 8;
  constant ADDR_LSB : integer := integer(ceil(log2(real(BE_SIZE))));

  -- HPROT
  -- Protection bits for access type, privilege and caching.
  constant HPROT_OPCODE         : std_logic_vector(3 downto 0) := "0000";
  constant HPROT_DATA           : std_logic_vector(3 downto 0) := "0001";
  constant HPROT_USER           : std_logic_vector(3 downto 0) := "0000";
  constant HPROT_PRIVILEGED     : std_logic_vector(3 downto 0) := "0010";
  constant HPROT_NON_BUFFERABLE : std_logic_vector(3 downto 0) := "0000";
  constant HPROT_BUFFERABLE     : std_logic_vector(3 downto 0) := "0100";
  constant HPROT_NON_CACHEABLE  : std_logic_vector(3 downto 0) := "0000";
  constant HPROT_CACHEABLE      : std_logic_vector(3 downto 0) := "1000";

  -- Encoded burst mode and remaining beat count.
  signal hburst    : std_logic_vector(2 downto 0);
  signal burst_cnt : std_logic_vector(3 downto 0);

  -- Data phase timing and error indication.
  signal data_ena    : std_logic;
  signal data_ena_d  : std_logic;
  signal biu_err_int : std_logic;

  -- Memory request, byte enables and data path.
  signal req_int    : std_logic;
  signal we_int     : std_logic;
  signal be_int     : std_logic_vector(BE_SIZE - 1 downto 0);
  signal addr_int   : std_logic_vector(PLEN - 1 downto 0);
  signal data_i_int : std_logic_vector(XLEN - 1 downto 0);
  signal data_o_int : std_logic_vector(XLEN - 1 downto 0);

  -- Map the bus interface transfer size to its HSIZE encoding.

  function biu_size2hsize (
    -- Transfer size supplied by the bus interface unit.
    size : std_logic_vector(2 downto 0)
  ) return std_logic_vector is
  begin

    case (size) is

      when "000" =>

        return HSIZE_BYTE;

      when "001" =>

        return HSIZE_HWORD;

      when "010" =>

        return HSIZE_WORD;

      when "011" =>

        return HSIZE_DWORD;

      when "100" =>

        return HSIZE_QWORD;

      when others =>

        return UNDEF_SIZE;

    end case;

  end function biu_size2hsize;

  -- Select the byte lanes covered by the transfer size and address.

  function gen_be (
    -- Transfer size and byte address.
    hsize : std_logic_vector(2 downto 0);
    addr  : std_logic_vector(PLEN - 1 downto 0)
  ) return std_logic_vector is

    -- Unshifted mask and byte offset for lane alignment.
    variable full_be     : std_logic_vector(15 downto 0);
    variable addr_offset : std_logic_vector(3 downto 0);
    variable addr_masked : std_logic_vector(3 downto 0);

  begin

    case (hsize) is

      when HSIZE_QWORD =>

        full_be := X"FFFF";

      when HSIZE_DWORD =>

        full_be := X"00FF";

      when HSIZE_WORD =>

        full_be := X"000F";

      when HSIZE_HWORD =>

        full_be := X"0003";

      when others =>

        full_be := X"0001";

    end case;

    case (XLEN) is

      when 128 =>

        addr_offset := "1111";

      when 64 =>

        addr_offset := "0111";

      when 32 =>

        addr_offset := "0011";

      when 16 =>

        addr_offset := "0001";

      when others =>

        addr_offset := "0000";

    end case;

    addr_masked := addr(3 downto 0) and addr_offset;
    return std_logic_vector(unsigned(full_be(BE_SIZE - 1 downto 0)) sll to_integer(unsigned(addr_masked)));

  end function gen_be;

  -- convert burst type to counter length (actually length -1)

  function biu_type2cnt (
    -- Burst type supplied by the core.
    biu_type : std_logic_vector(2 downto 0)
  ) return std_logic_vector is
  begin

    case (biu_type) is

      when HBURST_SINGLE =>

        return std_logic_vector(to_unsigned(0, 4));

      when HBURST_INCR =>

        return std_logic_vector(to_unsigned(0, 4));

      when HBURST_WRAP4 =>

        return std_logic_vector(to_unsigned(3, 4));

      when HBURST_INCR4 =>

        return std_logic_vector(to_unsigned(3, 4));

      when HBURST_WRAP8 =>

        return std_logic_vector(to_unsigned(7, 4));

      when HBURST_INCR8 =>

        return std_logic_vector(to_unsigned(7, 4));

      when HBURST_WRAP16 =>

        return std_logic_vector(to_unsigned(15, 4));

      when HBURST_INCR16 =>

        return std_logic_vector(to_unsigned(15, 4));

      when others =>

        return "XXXX";

    end case;

  end function biu_type2cnt;

  -- convert burst type to hburst

  function biu_type2hburst (
    -- Burst type supplied by the core.
    biu_type : std_logic_vector(2 downto 0)
  ) return std_logic_vector is
  begin

    case (biu_type) is

      when HBURST_SINGLE =>

        return HBURST_SINGLE;

      when HBURST_INCR =>

        return HBURST_INCR;

      when HBURST_WRAP4 =>

        return HBURST_WRAP4;

      when HBURST_INCR4 =>

        return HBURST_INCR4;

      when HBURST_WRAP8 =>

        return HBURST_WRAP8;

      when HBURST_INCR8 =>

        return HBURST_INCR8;

      when HBURST_WRAP16 =>

        return HBURST_WRAP16;

      when HBURST_INCR16 =>

        return HBURST_INCR16;

      when others =>

        return UNDEF_BURST;

    end case;

  end function biu_type2hburst;

  -- convert protection encoding

  function biu_prot2hprot (
    -- Protection and access attributes.
    biu_prot : std_logic_vector(2 downto 0)
  ) return std_logic_vector is

    -- Protection attributes encoded for the memory request.
    variable result : std_logic_vector(3 downto 0);

  begin

    if (reduce_or(biu_prot and PROT_DATA) = '1') then
      result := HPROT_DATA;
    else
      result := HPROT_OPCODE;
    end if;

    if (reduce_or(biu_prot and PROT_PRIVILEGED) = '1') then
      result := result or HPROT_PRIVILEGED;
    else
      result := result or HPROT_USER;
    end if;

    if (reduce_or(biu_prot and PROT_CACHEABLE) = '1') then
      result := result or HPROT_CACHEABLE;
    else
      result := result or HPROT_NON_CACHEABLE;
    end if;

    return result;

  end function biu_prot2hprot;

  -- calculate next burst address

  function nxt_addr (
    -- Current address and burst mode.
    addr   : std_logic_vector(PLEN - 1 downto 0);
    burst_mode : std_logic_vector(2 downto 0)
  ) return std_logic_vector is

    -- Address after increment and optional wrapping.
    variable next_a : std_logic_vector(PLEN - 1 downto 0);

  begin

    -- next linear address
    if (XLEN = 32) then
      next_a             := std_logic_vector(unsigned(addr) + to_unsigned(4, PLEN));
      next_a(1 downto 0) := "00";
    else
      next_a             := std_logic_vector(unsigned(addr) + to_unsigned(8, PLEN));
      next_a(2 downto 0) := "000";
    end if;

    -- wrap?
    case (burst_mode) is

      when HBURST_WRAP4 =>

        if (XLEN = 32) then
          next_a := addr(PLEN - 1 downto 4) & next_a(3 downto 0);
        else
          next_a := addr(PLEN - 1 downto 5) & next_a(4 downto 0);
        end if;

      when HBURST_WRAP8 =>

        if (XLEN = 32) then
          next_a := addr(PLEN - 1 downto 5) & next_a(4 downto 0);
        else
          next_a := addr(PLEN - 1 downto 6) & next_a(5 downto 0);
        end if;

      when HBURST_WRAP16 =>

        if (XLEN = 32) then
          next_a := addr(PLEN - 1 downto 6) & next_a(5 downto 0);
        else
          next_a := addr(PLEN - 1 downto 7) & next_a(6 downto 0);
        end if;

      when others =>

        null;

    end case;

    return next_a;

  end function nxt_addr;

begin

  -- Sequence memory requests and advance the burst address.
  p_burst_control : process (clk, rst)
  begin

    if (rst = '0') then
      data_ena    <= '0';
      biu_err_int <= '0';
      burst_cnt   <= (others => '0');
      req_int     <= '0';
      addr_int    <= (others => '0');
      we_int      <= '0';
      be_int      <= (others => '0');
      hburst      <= (others => '0');
    elsif (rising_edge(clk)) then
      -- strobe/ack signals
      biu_err_int <= '0';

      if (reduce_nor(burst_cnt) = '1') then      -- burst complete
        if (biu_stb_i = '1' and biu_err_int = '0') then
          data_ena  <= '1';
          burst_cnt <= biu_type2cnt(biu_type_i);
          req_int   <= '1';
          addr_int  <= biu_adri_i;
          we_int    <= biu_we_i;
          be_int    <= gen_be(biu_size2hsize(biu_size_i), biu_adri_i);
          hburst    <= biu_type2hburst(biu_type_i);
        else
          data_ena <= '0';
          req_int  <= '0';
        end if;
      else                                       -- continue burst
        data_ena  <= '1';
        burst_cnt <= std_logic_vector(unsigned(burst_cnt) - to_unsigned(1, 4));
        addr_int  <= nxt_addr(addr_int, hburst); -- next address
      end if;
    end if;

  end process p_burst_control;

  -- Register write data and the outgoing address.
  p_transfer_data : process (clk, rst)
  begin

    if (rst = '0') then
      data_o_int <= (others => '0');
      biu_adro_o <= (others => '0');
    elsif (rising_edge(clk)) then
      data_o_int <= biu_d_i;
      biu_adro_o <= addr_int;
    end if;

  end process p_transfer_data;

  -- Delay the data enable by one clock for completion signaling.
  p_delayed_enable : process (clk, rst)
  begin

    if (rst = '0') then
      data_ena_d <= '0';
    elsif (rising_edge(clk)) then
      data_ena_d <= data_ena;
    end if;

  end process p_delayed_enable;

  biu_q_o       <= data_i_int;
  biu_ack_o     <= data_ena_d;
  biu_d_ack_o   <= data_ena;
  biu_stb_ack_o <= reduce_nor(burst_cnt) and biu_stb_i and not biu_err_int;
  biu_err_o     <= biu_err_int;

  -- Map the word address and enabled byte lanes to the storage array.
  u_memory : peripheral_spram_generic_tl
    generic map (
      PLEN => MEM_ABITS,
      XLEN => XLEN
    )
    port map (
      rst    => rst,
      clk    => clk,
      req_i  => req_int,
      we_i   => we_int,
      be_i   => be_int,
      addr_i => addr_int(MEM_ABITS + ADDR_LSB - 1 downto ADDR_LSB),
      data_i => data_o_int,
      data_o => data_i_int
    );

end architecture rtl;
