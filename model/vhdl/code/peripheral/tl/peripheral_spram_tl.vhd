-- Single-port static RAM model on TileLink UL.
-- Byte addresses are relative to BASE_ADDR. Each memory word holds four bytes.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity peripheral_spram_tl is
  generic (
    DEPTH_WORDS        : positive              := 256;
    SOURCE_WIDTH  : integer               := 4;
    BASE_ADDR     : unsigned(31 downto 0) := x"00000000"
  );
  port (
    clk       : in  std_logic;
    rst       : in  std_logic;

    -- TileLink request channel (A).
    a_valid   : in  std_logic;
    a_ready   : out std_logic;
    a_opcode  : in  std_logic_vector(2 downto 0);
    a_param   : in  std_logic_vector(2 downto 0);
    a_size    : in  std_logic_vector(2 downto 0);
    a_source  : in  std_logic_vector(SOURCE_WIDTH - 1 downto 0);
    a_address : in  std_logic_vector(31 downto 0);
    a_mask    : in  std_logic_vector(3 downto 0);
    a_data    : in  std_logic_vector(31 downto 0);
    a_corrupt : in  std_logic;

    -- TileLink response channel (D).
    d_valid   : out std_logic;
    d_ready   : in  std_logic;
    d_opcode  : out std_logic_vector(2 downto 0);
    d_param   : out std_logic_vector(1 downto 0);
    d_size    : out std_logic_vector(2 downto 0);
    d_source  : out std_logic_vector(SOURCE_WIDTH - 1 downto 0);
    d_sink    : out std_logic;
    d_denied  : out std_logic;
    d_data    : out std_logic_vector(31 downto 0);
    d_corrupt : out std_logic
  );
end entity;

architecture rtl of peripheral_spram_tl is
  subtype word_t is unsigned(31 downto 0);
  type ram_t is array (0 to DEPTH_WORDS - 1) of word_t;
  constant WINDOW_SIZE : positive := DEPTH_WORDS * 4;

  constant RESP_OKAY   : integer := 0;
  constant RESP_SLVERR : integer := 2;
  constant RESP_DECERR : integer := 3;

  type state_t is record
    -- One staged write. A bus adapter commits it only when the transfer completes.
    write_index : integer;
    write_mask  : integer;
    write_data  : word_t;

    -- Transaction state for the bus interface.
    -- Buffered TileLink D-channel response.
    d_pending  : integer;
    d_op       : integer;
    d_sz       : integer;
    d_src      : integer;
    d_error    : integer;
    d_value    : word_t;
    d_bad      : integer;
  end record;

  type result_t is record
    data : word_t;
    err  : integer;
  end record;

  -- Initialize storage once. Bus reset clears transactions and preserves RAM.
  signal ram : ram_t := (others => (others => '0'));

  -- Bus protocol encodings.
  constant TL_PUT_FULL        : integer := 0;
  constant TL_PUT_PARTIAL     : integer := 1;
  constant TL_GET             : integer := 4;
  constant TL_ACCESS_ACK      : integer := 0;
  constant TL_ACCESS_ACK_DATA : integer := 1;

  function word(n : integer) return word_t is
  begin
    return to_unsigned(n, 32);
  end function;

  function shl(v : word_t; n : integer) return word_t is
  begin
    return shift_left(v, n);
  end function;

  function pow2(n : integer) return integer is
  begin
    return to_integer(shift_left(to_unsigned(1, 32), n));
  end function;

  function field(v : word_t; lo, width : integer) return integer is
  begin
    return to_integer(shift_right(v, lo) and to_unsigned(pow2(width) - 1, 32));
  end function;

  function bitval(n, k : integer) return integer is
  begin
    return to_integer(shift_right(to_unsigned(n, 32), k) and to_unsigned(1, 32));
  end function;

  function has(n, k : integer) return boolean is
  begin
    return bitval(n, k) = 1;
  end function;

  function byte_mask(m : integer) return word_t is
    variable v : word_t;
  begin
    v := word(0);
    for k in 0 to 4 - 1 loop
      if has(m, k) then
        v := (v or shl(word(255), (8 * k)));
      end if;
    end loop;
    return v;
  end function;

  function iand(a, b : integer) return integer is
  begin
    return to_integer(to_unsigned(a, 32) and to_unsigned(b, 32));
  end function;

  function lanes(addr : word_t; size : integer) return integer is
    variable lo : integer;
    variable n  : integer;
  begin
    if ((size < 0) or (size > 2)) then
      return 0;
    end if;
    lo := field(addr, 0, 2);
    n  := pow2(size);
    if (iand(lo, (n - 1)) /= 0) then
      return 0;
    end if;
    return ((pow2(n) - 1) * pow2(lo));
  end function;

  function bit_in(v : std_logic) return integer is
  begin
    if v = '1' then
      return 1;
    end if;
    return 0;
  end function;

  function bit_out(v : integer) return std_logic is
  begin
    if v /= 0 then
      return '1';
    end if;
    return '0';
  end function;

  -- Decode byte addresses inside the exact memory window, even for a non-power-of-two depth.
  -- The base-address check prevents address-space wrap in the decoded window.
  function decode(addr : word_t) return integer is
    variable delta : word_t;
  begin
    delta := addr - BASE_ADDR;
    if delta >= word(WINDOW_SIZE) then
      return -1;
    end if;
    return to_integer(delta) / 4;
  end function;

  -- Service one read or stage one byte-enabled write to the single memory port.
  -- The bus adapter separately checks protocol-specific alignment and strobes.
  procedure access_ram(
    variable s : inout state_t;
    signal contents : in ram_t;
    addr : in word_t;
    wr : in integer;
    data : in word_t;
    mask : in integer;
    variable result : out result_t
  ) is
    variable index : integer;
  begin
    result := (data => word(0), err => RESP_OKAY);
    index := decode(addr);
    if index < 0 then
      result.err := RESP_DECERR;
    elsif wr = 0 then
      result.data := contents(index) and byte_mask(mask);
    else
      s.write_index := index;
      s.write_mask  := mask;
      s.write_data  := data;
    end if;
  end procedure;

  function reset_state return state_t is
    variable s : state_t;
  begin
    s.write_index := 0;
    s.write_mask  := 0;
    s.write_data  := word(0);
    s.d_pending := 0;
    s.d_op := 0;
    s.d_sz := 0;
    s.d_src := 0;
    s.d_error := 0;
    s.d_value := word(0);
    s.d_bad := 0;
    return s;
  end function;

  signal q, next_state : state_t := reset_state;
begin

  -- Validate the complete RAM window.
  assert BASE_ADDR(1 downto 0) = "00"
    report "BASE_ADDR must be word aligned" severity failure;
  assert BASE_ADDR <= unsigned'(x"FFFFFFFF") - word(WINDOW_SIZE - 1)
    report "RAM window exceeds the address space" severity failure;
  assert SOURCE_WIDTH >= 1 and SOURCE_WIDTH <= 16
    report "SOURCE_WIDTH must be between 1 and 16" severity failure;

  -- Commit only the selected lanes at the clock edge. Read data is captured
  -- by the bus adapter where the protocol requires a buffered response.
  memory_write : process(clk)
  begin
    if rising_edge(clk) and rst = '0' then
      for lane in 0 to 3 loop
        if has(next_state.write_mask, lane) then
          ram(next_state.write_index)(8 * lane + 7 downto 8 * lane) <=
            next_state.write_data(8 * lane + 7 downto 8 * lane);
        end if;
      end loop;
    end if;
  end process;

  -- Drive bus outputs and compute the next state from the current clock cycle.
  next_logic : process(all)
    variable s           : state_t;
    variable res         : result_t;
    variable mask        : integer;
    variable valid       : boolean;
    variable p_rst       : integer;
    variable p_a_valid   : integer;
    variable p_a_ready   : integer;
    variable p_a_opcode  : integer;
    variable p_a_param   : integer;
    variable p_a_size    : integer;
    variable p_a_source  : integer;
    variable p_a_address : word_t;
    variable p_a_mask    : integer;
    variable p_a_data    : word_t;
    variable p_a_corrupt : integer;
    variable p_d_valid   : integer;
    variable p_d_ready   : integer;
    variable p_d_opcode  : integer;
    variable p_d_param   : integer;
    variable p_d_size    : integer;
    variable p_d_source  : integer;
    variable p_d_sink    : integer;
    variable p_d_denied  : integer;
    variable p_d_data    : word_t;
    variable p_d_corrupt : integer;
  begin
    p_rst       := bit_in(rst);
    p_a_valid   := bit_in(a_valid);
    p_a_ready   := 0;
    p_a_opcode  := to_integer(unsigned(a_opcode));
    p_a_param   := to_integer(unsigned(a_param));
    p_a_size    := to_integer(unsigned(a_size));
    p_a_source  := to_integer(unsigned(a_source));
    p_a_address := unsigned(a_address);
    p_a_mask    := to_integer(unsigned(a_mask));
    p_a_data    := unsigned(a_data);
    p_a_corrupt := bit_in(a_corrupt);
    p_d_valid   := 0;
    p_d_ready   := bit_in(d_ready);
    p_d_opcode  := 0;
    p_d_param   := 0;
    p_d_size    := 0;
    p_d_source  := 0;
    p_d_sink    := 0;
    p_d_denied  := 0;
    p_d_data    := word(0);
    p_d_corrupt := 0;
    s           := q;
    s.write_mask := 0;
    res.data    := word(0);
    res.err     := RESP_OKAY;
    if (p_rst = 1) then
      s := reset_state;
    else

      -- Buffer one D-channel response and keep it stable under backpressure.
      if (s.d_pending = 0) then
        p_a_ready := 1;
      end if;
      p_d_valid   := s.d_pending;
      p_d_opcode  := s.d_op;
      p_d_size    := s.d_sz;
      p_d_source  := s.d_src;
      p_d_denied  := s.d_error;
      p_d_data    := s.d_value;
      p_d_corrupt := s.d_bad;
      if ((p_d_valid = 1) and (p_d_ready = 1)) then
        s.d_pending := 0;
      end if;

      -- Check request opcode, size, alignment, byte mask, and integrity before access.
      if ((p_a_valid = 1) and (p_a_ready = 1)) then
        mask   := lanes(p_a_address, p_a_size);
        valid  := ((mask /= 0) and (p_a_param = 0) and (p_a_corrupt = 0));
        s.d_op := TL_ACCESS_ACK;
        if (p_a_opcode = TL_GET) then
          s.d_op := TL_ACCESS_ACK_DATA;
        end if;
        if ((p_a_opcode = TL_GET) or (p_a_opcode = TL_PUT_FULL)) then
          if (p_a_mask /= mask) then
            valid := false;
          end if;
        else
          if (p_a_opcode = TL_PUT_PARTIAL) then
            if (iand(p_a_mask, (15 - mask)) /= 0) then
              valid := false;
            end if;
          else
            valid := false;
          end if;
        end if;
        res.err  := RESP_SLVERR;
        res.data := word(0);
        if valid then
          if (p_a_opcode = TL_GET) then
            access_ram(s, ram, p_a_address, 0, word(0), mask, res);
          else
            access_ram(s, ram, p_a_address, 1, p_a_data, p_a_mask, res);
          end if;
        end if;

        -- Save the response and mark failed GET data as corrupt.
        s.d_pending := 1;
        s.d_sz      := p_a_size;
        s.d_src     := p_a_source;
        s.d_value   := res.data;
        s.d_error   := 0;
        s.d_bad     := 0;
        if (res.err /= RESP_OKAY) then
          s.d_error := 1;
          if (p_a_opcode = TL_GET) then
            s.d_bad := 1;
          end if;
        end if;
      end if;
    end if;

    -- Publish the updated state and interface outputs.
    next_state <= s;
    a_ready    <= bit_out(p_a_ready);
    d_valid    <= bit_out(p_d_valid);
    d_opcode   <= std_logic_vector(to_unsigned(p_d_opcode, 3));
    d_param    <= std_logic_vector(to_unsigned(p_d_param, 2));
    d_size     <= std_logic_vector(to_unsigned(p_d_size, 3));
    d_source   <= std_logic_vector(to_unsigned(p_d_source, SOURCE_WIDTH));
    d_sink     <= bit_out(p_d_sink);
    d_denied   <= bit_out(p_d_denied);
    d_data     <= std_logic_vector(p_d_data);
    d_corrupt  <= bit_out(p_d_corrupt);
  end process;

  -- Commit the next state on the clock edge and apply the interface reset.
  registers : process(clk, rst)
  begin
    if rst = '1' then
      q <= reset_state;
    elsif rising_edge(clk) then
      q <= next_state;
    end if;
  end process;
end architecture;
