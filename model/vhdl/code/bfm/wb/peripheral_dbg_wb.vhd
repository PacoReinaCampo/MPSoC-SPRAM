-- Wishbone Classic bus functional model with a ready/valid command interface.
-- Submit one command at a time. REQ_ADDR is a byte address and REQ_SIZE is log2(bytes).
-- Request and response data are right justified. The model selects the bus byte lanes.
-- Hold REQ_VALID and its payload until REQ_READY. Hold the response until RESP_READY.
-- Response codes: 0 = OK, 1 = invalid command or protocol response, 2 = target error,
-- 3 = AXI decode error. The model waits for bus completion or an explicit reset.
-- The bus pins can connect to the optional reference target included below.
-- Each command runs on the supplied protocol clock.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Translate one host request at a time into Wishbone bus transfers.

entity peripheral_dbg_wb is
  generic (
    -- Select byte or word addressing on the Wishbone bus.
    WB_WORD_ADDRESSING : natural := 0
  );
  port (
    -- Wishbone clock and active-high reset.
    clk_i : in    std_logic;
    rst_i : in    std_logic;

    -- Host command and response channels.
    req_valid  : in    std_logic;
    req_ready  : out   std_logic;
    req_write  : in    std_logic;
    req_addr   : in    std_logic_vector(31 downto 0);
    req_size   : in    std_logic_vector(1 downto 0);
    req_wdata  : in    std_logic_vector(31 downto 0);
    resp_valid : out   std_logic;
    resp_ready : in    std_logic;
    resp_code  : out   std_logic_vector(1 downto 0);
    resp_rdata : out   std_logic_vector(31 downto 0);

    -- Bus master interface to the target.
    adr_i : out   std_logic_vector(31 downto 0);
    dat_i : out   std_logic_vector(31 downto 0);
    sel_i : out   std_logic_vector(3 downto 0);
    we_i  : out   std_logic;
    cyc_i : out   std_logic;
    stb_i : out   std_logic;
    dat_o : in    std_logic_vector(31 downto 0);
    ack_o : in    std_logic;
    err_o : in    std_logic
  );
end entity peripheral_dbg_wb;

-- Latch each command and retain the response until the host accepts it.

architecture model of peripheral_dbg_wb is

  -- Host command response codes.
  constant OKAY         : std_logic_vector(1 downto 0) := "00";
  constant PROTOCOL     : std_logic_vector(1 downto 0) := "01";
  constant TARGET_ERROR : std_logic_vector(1 downto 0) := "10";

  -- Word used for 32-bit address and data operations.

  subtype word_t is std_logic_vector(31 downto 0);

  -- One enable bit per byte of a 32-bit word.

  subtype lanes_t is std_logic_vector(3 downto 0);

  -- Wishbone transfer phases and response handling.

  type state_t is (STATE_IDLE, STATE_RESPONSE, STATE_TRANSFER);

  -- Active command phase, captured request and pending response.
  signal state         : state_t;
  signal address       : std_logic_vector(32 - 1 downto 0);
  signal size_code     : std_logic_vector(2 - 1 downto 0);
  signal payload       : std_logic_vector(32 - 1 downto 0);
  signal strobe        : std_logic_vector(4 - 1 downto 0);
  signal response_code : std_logic_vector(2 - 1 downto 0);
  signal response_data : std_logic_vector(32 - 1 downto 0);
  signal write_request : std_logic;

  -- Translate the abstract transfer size and byte address to bus byte enables.

  function select_lanes (
    -- Transfer size and byte address.
    size : std_logic_vector(1 downto 0);
    addr : word_t
  ) return lanes_t is

    -- Byte position within the word.
    variable lane : natural := to_integer(unsigned(addr(1 downto 0)));

  begin

    case size is

      when "00" => return std_logic_vector(shift_left(to_unsigned(1, 4), lane));

      when "01" => return std_logic_vector(shift_left(to_unsigned(3, 4), lane));

      when "10" => return "1111";

      when others => return "0000";

    end case;

  end function select_lanes;

  -- Return a right-justified mask for the requested byte count.

  function data_mask (
    -- Encoded transfer size.
    size : std_logic_vector(1 downto 0)
  ) return word_t is
  begin

    case size is

      when "00" => return x"000000FF";

      when "01" => return x"0000FFFF";

      when others => return x"FFFFFFFF";

    end case;

  end function data_mask;

  -- Shift the selected bytes into the low bits and clear unused bits.

  function unpack_data (
    -- Data word, byte address and requested size.
    data : word_t;
    addr : word_t;
    size : std_logic_vector(1 downto 0)
  ) return word_t is
  begin

    return std_logic_vector(shift_right(unsigned(data), 8 * to_integer(unsigned(addr(1 downto 0)))))
               and data_mask(size);

  end function unpack_data;

  -- Check transfer size, alignment and the range of the write payload.

  function valid_command (
    -- Command address, payload, size and write flag.
    addr : word_t;
    data : word_t;
    size : std_logic_vector(1 downto 0);
    wr : std_logic
  ) return boolean is
  begin

    return size /= "11" and (size /= "01" or addr(0) = '0') and
               (size /= "10" or addr(1 downto 0) = "00") and
               (wr = '0' or (data and not data_mask(size)) = x"00000000");

  end function valid_command;

begin

  -- Only byte and word addressing are supported.
  a_address_mode : assert WB_WORD_ADDRESSING = 0 or WB_WORD_ADDRESSING = 1
    report "WB_WORD_ADDRESSING must be 0 or 1" severity failure;

  -- Derive bus outputs from the latched command and the current handshake phase.
  p_drive_bus : process (all)
  begin

    req_ready  <= '0';
    resp_valid <= '0';
    resp_code  <= (others => '0');
    resp_rdata <= (others => '0');
    adr_i      <= (others => '0');
    dat_i      <= (others => '0');
    sel_i      <= (others => '0');
    we_i       <= '0';
    cyc_i      <= '0';
    stb_i      <= '0';

    if (rst_i = '0') then

      case state is

        when STATE_IDLE =>

          req_ready <= '1';

        when STATE_RESPONSE =>

          resp_valid <= '1';
          resp_code  <= response_code;
          resp_rdata <= response_data;

        when STATE_TRANSFER =>

          cyc_i <= '1';
          stb_i <= '1';
          we_i  <= write_request;
          dat_i <= payload;
          sel_i <= strobe;
          if (WB_WORD_ADDRESSING = 1) then
            adr_i <= "00" & address(31 downto 2);
          else
            adr_i <= address(31 downto 2) & "00";
          end if;

      end case;

    end if;

  end process p_drive_bus;

  -- Latch an accepted command once and retain its response until consumed.
  p_registers : process (clk_i)
  begin

    if rising_edge(clk_i) then
      if (rst_i = '1') then
        state         <= STATE_IDLE;
        address       <= "00000000000000000000000000000000";
        size_code     <= "00";
        payload       <= "00000000000000000000000000000000";
        strobe        <= "0000";
        response_code <= OKAY;
        response_data <= "00000000000000000000000000000000";
        write_request <= '0';
      else

        case state is

          when STATE_IDLE =>

            if (req_valid = '1') then
              if valid_command(req_addr, req_wdata, req_size, req_write) then
                address       <= req_addr;
                size_code     <= req_size;
                payload       <= std_logic_vector(shift_left(unsigned(req_wdata),
                                                             8 * to_integer(unsigned(req_addr(1 downto 0)))));
                strobe        <= select_lanes(req_size, req_addr);
                write_request <= req_write;
                state         <= STATE_TRANSFER;
              else
                response_code <= PROTOCOL;
                response_data <= (others => '0');
                state         <= STATE_RESPONSE;
              end if;
            end if;

          when STATE_RESPONSE =>

            if (resp_ready = '1') then
              state <= STATE_IDLE;
            end if;

          when STATE_TRANSFER =>

            if ((ack_o = '1') or (err_o = '1')) then
              if (err_o = '1') then
                response_code <= TARGET_ERROR;
                response_data <= (others => '0');
                state         <= STATE_RESPONSE;
              else
                if (write_request = '1') then
                  response_code <= OKAY;
                  response_data <= (others => '0');
                  state         <= STATE_RESPONSE;
                else
                  response_code <= OKAY;
                  response_data <= unpack_data(dat_o, address, size_code);
                  state         <= STATE_RESPONSE;
                end if;
              end if;
            end if;

        end case;

      end if;
    end if;

  end process p_registers;

end architecture model;

-- Optional Wishbone Classic reference target for the BFM.
-- The default window contains eight 32-bit registers. Reset clears their contents.
-- The target decodes byte lanes for the selected address.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- Provide a resettable Wishbone reference target for the bus functional model.

entity peripheral_bfm_target_wb is
  generic (
    -- Memory window size in words and address decoding parameters.
    DEPTH_WORDS        : positive              := 8;
    WB_WORD_ADDRESSING : integer               := 0;
    BASE_ADDR          : unsigned(31 downto 0) := x"00000000"
  );
  port (
    -- Wishbone clock and active-high reset.
    clk_i : in    std_logic;
    rst_i : in    std_logic;

    -- Wishbone bus interface.
    adr_i : in    std_logic_vector(31 downto 0);
    dat_i : in    std_logic_vector(31 downto 0);
    sel_i : in    std_logic_vector(3 downto 0);
    we_i  : in    std_logic;
    cyc_i : in    std_logic;
    stb_i : in    std_logic;
    dat_o : out   std_logic_vector(31 downto 0);
    ack_o : out   std_logic;
    err_o : out   std_logic
  );
end entity peripheral_bfm_target_wb;

-- Stage bus transactions separately from writes to the memory array.

architecture rtl of peripheral_bfm_target_wb is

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

  -- The reference register bank is cleared by the bus clock during reset.
  signal ram : ram_t;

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

  -- Apply a bitwise AND to two 32-bit integer representations.

  function iand (
    -- Integer operands interpreted as unsigned bit vectors.
    a : integer;
    b : integer
  ) return integer is
  begin

    return to_integer(to_unsigned(a, 32) and to_unsigned(b, 32));

  end function iand;

  -- Decode the byte mask or return zero for an unsupported size or misaligned address.

  function lanes (
    -- Byte address and encoded transfer size.
    addr : word_t;
    size : integer
  ) return integer is

    -- Byte offset and size of the requested access.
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

  end function lanes;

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
  -- Only byte and word addressing are supported.
  a_address_mode : assert WB_WORD_ADDRESSING = 0 or WB_WORD_ADDRESSING = 1
    report "WB_WORD_ADDRESSING must be 0 or 1" severity failure;

  -- Commit only the selected lanes at the clock edge. Read data is captured
  -- by the bus adapter where the protocol requires a buffered response.
  p_memory_write : process (clk_i)
  begin

    if rising_edge(clk_i) then
      if rst_i = '1' then
        ram <= (others => (others => '0'));
      else

        for lane in 0 to 3 loop

          if has(next_state.write_mask, lane) then
            ram(next_state.write_index)(8 * lane + 7 downto 8 * lane) <=
                                                                         next_state.write_data(8 * lane + 7 downto 8 * lane);
          end if;

        end loop;

      end if;
    end if;

  end process p_memory_write;

  -- Drive bus outputs and compute the next state from the current clock cycle.
  p_next_logic : process (all)

    -- Working copy of the transaction state.
    variable s       : state_t;
    variable res     : result_t;
    variable addr    : word_t;
    variable valid   : boolean;
    variable p_rst_i : integer;
    variable p_adr_i : word_t;
    variable p_dat_i : word_t;
    variable p_sel_i : integer;
    variable p_we_i  : integer;
    variable p_cyc_i : integer;
    variable p_stb_i : integer;
    variable p_dat_o : word_t;
    variable p_ack_o : integer;
    variable p_err_o : integer;

  begin

    p_rst_i      := bit_in(rst_i);
    p_adr_i      := unsigned(adr_i);
    p_dat_i      := unsigned(dat_i);
    p_sel_i      := to_integer(unsigned(sel_i));
    p_we_i       := bit_in(we_i);
    p_cyc_i      := bit_in(cyc_i);
    p_stb_i      := bit_in(stb_i);
    p_dat_o      := word(0);
    p_ack_o      := 0;
    p_err_o      := 0;
    s            := current_state;
    s.write_mask := 0;
    res.data     := word(0);
    res.err      := RESP_OKAY;

    if (p_rst_i = 1) then
      s := reset_state;
    else
      -- Classic Wishbone: ACK or ERR terminates the selected transfer at the edge.
      if ((p_cyc_i = 1) and (p_stb_i = 1)) then
        addr     := p_adr_i;
        res.err  := RESP_SLVERR;
        res.data := word(0);
        valid    := true;
        -- Convert a word address to bytes and reject overflow.
        if (WB_WORD_ADDRESSING = 1) then
          if (field(addr, 30, 2) /= 0) then
            valid := false;
          end if;
          addr := shl(addr, 2);
        end if;
        if (valid and (lanes(addr, 2) /= 0)) then
          access_ram(s, ram, addr, p_we_i, p_dat_i, p_sel_i, res);
        end if;
        p_dat_o := res.data;
        if (res.err = RESP_OKAY) then
          p_ack_o := 1;
        else
          p_err_o := 1;
        end if;
      end if;
    end if;

    -- Publish the updated state and interface outputs.
    next_state <= s;
    dat_o      <= std_logic_vector(p_dat_o);
    ack_o      <= bit_out(p_ack_o);
    err_o      <= bit_out(p_err_o);

  end process p_next_logic;

  -- Commit the next state on the clock edge and apply the interface reset.
  p_registers : process (clk_i)
  begin

    if rising_edge(clk_i) then
      if rst_i = '1' then current_state <= reset_state;
      else current_state <= next_state; end if;
    end if;

  end process p_registers;

end architecture rtl;
