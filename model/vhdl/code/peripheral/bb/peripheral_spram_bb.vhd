-- Single-port static RAM model on BackBone.
-- Byte addresses are relative to BASE_ADDR. Each memory word holds four bytes.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- BackBone single-port RAM with byte-level write selection.

entity peripheral_spram_bb is
  generic (
    -- Memory window size in words and address decoding parameters.
    DEPTH_WORDS : positive              := 256;
    BASE_ADDR   : unsigned(31 downto 0) := x"00000180"
  );
  port (
    -- Bus timing uses mclk and active-high puc_rst.
    mclk    : in    std_logic;
    puc_rst : in    std_logic;

    -- BackBone bus interface.
    per_addr : in    std_logic_vector(13 downto 0);
    per_en   : in    std_logic;
    per_we   : in    std_logic_vector(1 downto 0);
    per_din  : in    std_logic_vector(15 downto 0);
    per_dout : out   std_logic_vector(15 downto 0)
  );
end entity peripheral_spram_bb;

-- Stage bus transactions separately from writes to the memory array.

architecture rtl of peripheral_spram_bb is

  -- Size of the decoded window in bytes.
  constant WINDOW_SIZE : positive := DEPTH_WORDS * 4;

  -- Memory access completion codes.
  constant RESP_OKAY   : integer := 0;
  constant RESP_SLVERR : integer := 2;
  constant RESP_DECERR : integer := 3;

  -- Word used for 32-bit address and data operations.

  subtype word_t is unsigned(31 downto 0);

  -- One 32-bit word per addressable storage location.

  type ram_t is array (0 to DEPTH_WORDS - 1) of word_t;

  -- Pending write and bus-specific transaction state.

  type state_t is record
    -- One staged write. A bus adapter commits it only when the transfer completes.
    write_index : integer;
    write_mask  : integer;
    write_data  : word_t;
  end record;

  -- Read payload and completion status of a memory access.

  type result_t is record
    -- Read payload and encoded access status.
    data : word_t;
    err  : integer;
  end record;

  -- Initialize storage once. Bus reset clears transactions and preserves RAM.
  signal ram : ram_t := (others => (others => '0'));

  -- Convert an integer to a 32-bit unsigned word.

  function word (
    -- Integer value to encode.
    n : integer
  ) return word_t is
  begin

    return to_unsigned(n, 32);

  end function word;

  -- Shift a word left, filling the vacated bits with zeros.

  function shl (
    -- Operand and shift count.
    v : word_t;
    n : integer
  ) return word_t is
  begin

    return shift_left(v, n);

  end function shl;

  -- Calculate the integer power of two for a shift count.

  function pow2 (
    -- Exponent of the power of two.
    n : integer
  ) return integer is
  begin

    return to_integer(shift_left(to_unsigned(1, 32), n));

  end function pow2;

  -- Extract an unsigned bit field starting at the specified low bit.

  function field (
    -- Source word, offset and number of bits.
    v : word_t;
    lo : integer;
    width : integer
  ) return integer is
  begin

    return to_integer(shift_right(v, lo) and to_unsigned(pow2(width) - 1, 32));

  end function field;

  -- Return the selected integer bit as zero or one.

  function bitval (
    -- Integer operand and bit index.
    n : integer;
    k : integer
  ) return integer is
  begin

    return to_integer(shift_right(to_unsigned(n, 32), k) and to_unsigned(1, 32));

  end function bitval;

  -- Test whether the indexed bit is set.

  function has (
    -- Integer operand and bit index.
    n : integer;
    k : integer
  ) return boolean is
  begin

    return bitval(n, k) = 1;

  end function has;

  -- Expand each selected byte lane into eight set bits.

  function byte_mask (
    -- Byte enables, one bit per lane.
    m : integer
  ) return word_t is

    -- Working mask for the enabled bytes.
    variable v : word_t;

  begin

    v := word(0);

    for k in 0 to 4 - 1 loop

      if has(m, k) then
        v := (v or shl(word(255), (8 * k)));
      end if;

    end loop;

    return v;

  end function byte_mask;

  -- Interpret only a strong logic one as an asserted input.

  function bit_in (
    -- Bus input to sample.
    v : std_logic
  ) return integer is
  begin

    if v = '1' then
      return 1;
    end if;

    return 0;

  end function bit_in;

  -- Drive a logic one for any nonzero value.

  function bit_out (
    -- Integer flag to drive.
    v : integer
  ) return std_logic is
  begin

    if v /= 0 then
      return '1';
    end if;

    return '0';

  end function bit_out;

  -- Decode byte addresses inside the exact memory window, even for a non-power-of-two depth.
  -- The base-address check prevents address-space wrap in the decoded window.

  function decode (
    -- Byte address relative to the decoded memory window.
    addr : word_t
  ) return integer is

    -- Byte displacement from the start of the memory window.
    variable delta : word_t;

  begin

    delta := addr - BASE_ADDR;

    if delta >= word(WINDOW_SIZE) then
      return -1;
    end if;

    return to_integer(delta) / 4;

  end function decode;

  -- Service one read or stage one byte-enabled write to the single memory port.
  -- The bus adapter separately checks protocol-specific alignment and strobes.

  procedure access_ram (
    -- Working copy of the transaction state.
    variable s : inout state_t;
    -- Memory words available to the access procedure.
    signal contents : in ram_t;
    -- Word address, transfer direction, write data and byte mask.
    addr : in word_t;
    wr   : in integer;
    data : in word_t;
    mask : in integer;
    -- Read data and error status returned to the adapter.
    variable result : out result_t
  ) is

    -- Word index within the decoded window.
    variable index : integer;

  begin

    result := (data => word(0), err => RESP_OKAY);
    index  := decode(addr);

    if index < 0 then
      result.err := RESP_DECERR;
    elsif wr = 0 then
      result.data := contents(index) and byte_mask(mask);
    else
      s.write_index := index;
      s.write_mask  := mask;
      s.write_data  := data;
    end if;

  end procedure access_ram;

  -- Clear pending transactions and initialize the protocol state.

  function reset_state return state_t is

    -- Working copy of the transaction state.
    variable s : state_t;

  begin

    s.write_index := 0;
    s.write_mask  := 0;
    s.write_data  := word(0);
    return s;

  end function reset_state;

  -- Registered and next transaction state initialized by the reset function.
  signal current_state : state_t := reset_state;
  signal next_state    : state_t := reset_state;

begin

  -- Validate the complete RAM window.
  a_word_alignment : assert BASE_ADDR(1 downto 0) = "00"
    report "BASE_ADDR must be word aligned" severity failure;
  -- Prevent address wrap at the end of the RAM window.
  a_window_bound : assert BASE_ADDR <= unsigned'(x"FFFFFFFF") - word(WINDOW_SIZE - 1)
    report "RAM window exceeds the address space" severity failure;
  -- Keep the decoded window within the BackBone address space.
  a_backbone_bound : assert BASE_ADDR <= word(32768 - WINDOW_SIZE)
    report "RAM window exceeds the BackBone address space" severity failure;

  -- Commit only the selected lanes at the clock edge. Read data is captured
  -- by the bus adapter where the protocol requires a buffered response.
  p_memory_write : process (mclk)
  begin

    if rising_edge(mclk) and puc_rst = '0' then

      for lane in 0 to 3 loop

        if has(next_state.write_mask, lane) then
          ram(next_state.write_index)(8 * lane + 7 downto 8 * lane) <=
                                                                       next_state.write_data(8 * lane + 7 downto 8 * lane);
        end if;

      end loop;

    end if;

  end process p_memory_write;

  -- Drive bus outputs and compute the next state from the current clock cycle.
  p_next_logic : process (all)

    -- Working copy of the transaction state.
    variable s          : state_t;
    variable res        : result_t;
    variable addr       : word_t;
    variable high       : integer;
    variable p_puc_rst  : integer;
    variable p_per_addr : integer;
    variable p_per_en   : integer;
    variable p_per_we   : integer;
    variable p_per_din  : integer;
    variable p_per_dout : integer;

  begin

    p_puc_rst    := bit_in(puc_rst);
    p_per_addr   := to_integer(unsigned(per_addr));
    p_per_en     := bit_in(per_en);
    p_per_we     := to_integer(unsigned(per_we));
    p_per_din    := to_integer(unsigned(per_din));
    p_per_dout   := 0;
    s            := current_state;
    s.write_mask := 0;
    res.data     := word(0);
    res.err      := RESP_OKAY;

    if (p_puc_rst = 1) then
      s := reset_state;
    else
      -- BackBone addresses 16-bit words. Unselected devices drive zero.
      -- The word-address LSB selects the low or high half of the RAM word.
      if p_per_en = 1 then
        addr := shl(word(p_per_addr), 1);
        high := field(addr, 1, 1);
        if p_per_we = 0 then
          access_ram(s, ram, addr, 0, word(0), 3 * pow2(2 * high), res);
          p_per_dout := field(res.data, 16 * high, 16);
        else
          -- The native interface has no error response; unmapped writes are ignored.
          access_ram(s, ram, addr, 1, shl(word(p_per_din), 16 * high),
                     p_per_we * pow2(2 * high), res);
        end if;
      end if;
    end if;

    -- Publish the updated state and interface outputs.
    next_state <= s;
    per_dout   <= std_logic_vector(to_unsigned(p_per_dout, 16));

  end process p_next_logic;

  -- Commit the next state on the clock edge and apply the interface reset.
  p_registers : process (mclk, puc_rst)
  begin

    if puc_rst = '1' then
      current_state <= reset_state;
    elsif rising_edge(mclk) then
      current_state <= next_state;
    end if;

  end process p_registers;

end architecture rtl;
