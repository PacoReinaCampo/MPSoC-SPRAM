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
--              Package                                                       --
--              Bus Functional Model                                          --
--              AMBA4 AHB-Lite Bus Interface                                  --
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
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;

-- Unconstrained logic arrays and scalar reduction functions.
package vhdl_pkg is

  -- Unconstrained array with elements of type std_logic_vector.

  type std_logic_matrix_t is array (natural range <>) of std_logic_vector;

  -- Unconstrained array with elements of type std_logic_matrix_t.

  type std_logic_3array_t is array (natural range <>) of std_logic_matrix_t;

  -- Unconstrained array with elements of type std_logic_3array_t.

  type std_logic_4array_t is array (natural range <>) of std_logic_3array_t;

  -- Unconstrained array with elements of type std_logic_4array_t.

  type std_logic_5array_t is array (natural range <>) of std_logic_4array_t;

  -- Unconstrained array with elements of type std_logic_5array_t.

  type std_logic_6array_t is array (natural range <>) of std_logic_5array_t;

  -- Unconstrained array with elements of type std_logic_6array_t.

  type std_logic_7array_t is array (natural range <>) of std_logic_6array_t;

  -- Unconstrained array with elements of type std_logic_7array_t.

  type std_logic_8array_t is array (natural range <>) of std_logic_7array_t;

  -- Unconstrained array with elements of type std_logic_8array_t.

  type std_logic_9array_t is array (natural range <>) of std_logic_8array_t;

  -- Two-dimensional array with elements of type std_logic.

  type xy_std_logic_t is array (natural range <>, natural range <>) of std_logic;

  -- Two-dimensional array with elements of type std_logic_vector.

  type xy_std_logic_vector_t is array (natural range <>, natural range <>) of std_logic_vector;

  -- Two-dimensional array with elements of type std_logic_matrix_t.

  type xy_std_logic_matrix_t is array (natural range <>, natural range <>) of std_logic_matrix_t;

  -- Two-dimensional array with elements of type std_logic_3array_t.

  type xy_std_logic_3array_t is array (natural range <>, natural range <>) of std_logic_3array_t;

  -- Two-dimensional array with elements of type std_logic_4array_t.

  type xy_std_logic_4array_t is array (natural range <>, natural range <>) of std_logic_4array_t;

  -- Two-dimensional array with elements of type std_logic_5array_t.

  type xy_std_logic_5array_t is array (natural range <>, natural range <>) of std_logic_5array_t;

  -- Two-dimensional array with elements of type std_logic_6array_t.

  type xy_std_logic_6array_t is array (natural range <>, natural range <>) of std_logic_6array_t;

  -- Two-dimensional array with elements of type std_logic_7array_t.

  type xy_std_logic_7array_t is array (natural range <>, natural range <>) of std_logic_7array_t;

  -- Two-dimensional array with elements of type std_logic_8array_t.

  type xy_std_logic_8array_t is array (natural range <>, natural range <>) of std_logic_8array_t;

  -- Two-dimensional array with elements of type std_logic_9array_t.

  type xy_std_logic_9array_t is array (natural range <>, natural range <>) of std_logic_9array_t;

  -- Three-dimensional array with elements of type std_logic.

  type xyz_std_logic_t is array (natural range <>, natural range <>, natural range <>) of std_logic;

  -- Three-dimensional array with elements of type std_logic_vector.

  type xyz_std_logic_vector_t is array (natural range <>, natural range <>, natural range <>) of std_logic_vector;

  -- Three-dimensional array with elements of type std_logic_matrix_t.

  type xyz_std_logic_matrix_t is array (natural range <>, natural range <>, natural range <>) of std_logic_matrix_t;

  -- Three-dimensional array with elements of type std_logic_3array_t.

  type xyz_std_logic_3array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_3array_t;

  -- Three-dimensional array with elements of type std_logic_4array_t.

  type xyz_std_logic_4array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_4array_t;

  -- Three-dimensional array with elements of type std_logic_5array_t.

  type xyz_std_logic_5array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_5array_t;

  -- Three-dimensional array with elements of type std_logic_6array_t.

  type xyz_std_logic_6array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_6array_t;

  -- Three-dimensional array with elements of type std_logic_7array_t.

  type xyz_std_logic_7array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_7array_t;

  -- Three-dimensional array with elements of type std_logic_8array_t.

  type xyz_std_logic_8array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_8array_t;

  -- Three-dimensional array with elements of type std_logic_9array_t.

  type xyz_std_logic_9array_t is array (natural range <>, natural range <>, natural range <>) of std_logic_9array_t;

  -- Represent a Boolean result as a single logic bit.

  function to_stdlogic (
    -- Boolean condition to encode.
    input          : boolean
  ) return std_logic;
  -- Reduce the input vector to a single bit using AND.

  function reduce_and (
    -- Logic vector of arbitrary length.
    reduce_and_in   : std_logic_vector
  ) return std_logic;
  -- Reduce the input vector to a single bit using NAND.

  function reduce_nand (
    -- Logic vector of arbitrary length.
    reduce_nand_in : std_logic_vector
  ) return std_logic;
  -- Reduce the input vector to a single bit using NOR.

  function reduce_nor (
    -- Logic vector of arbitrary length.
    reduce_nor_in   : std_logic_vector
  ) return std_logic;
  -- Reduce the input vector to a single bit using OR.

  function reduce_or (
    -- Logic vector of arbitrary length.
    reduce_or_in     : std_logic_vector
  ) return std_logic;
  -- Reduce the input vector to a single bit using XOR.

  function reduce_xor (
    -- Logic vector of arbitrary length.
    reduce_xor_in   : std_logic_vector
  ) return std_logic;

end package vhdl_pkg;

-- Implement the VHDL helper functions.

package body vhdl_pkg is

  -- Represent a Boolean result as a single logic bit.

  function to_stdlogic (
    -- Boolean condition to encode.
    input : boolean
  ) return std_logic is
  begin

    if input then
      return('1');
    else
      return('0');
    end if;

  end function to_stdlogic;

  -- Reduce the input vector to a single bit using AND.

  function reduce_and (
    -- Logic vector of arbitrary length.
    reduce_and_in : std_logic_vector
  ) return std_logic is

    -- Running result initialized to the identity element.
    variable reduce_and_out : std_logic := '1';

  begin

    for i in reduce_and_in'range loop

      reduce_and_out := reduce_and_out and reduce_and_in(i);

    end loop;

    return reduce_and_out;

  end function reduce_and;

  -- Reduce the input vector to a single bit using NAND.

  function reduce_nand (
    -- Logic vector of arbitrary length.
    reduce_nand_in : std_logic_vector
  ) return std_logic is
  begin

    return not reduce_and(reduce_nand_in);

  end function reduce_nand;

  -- Reduce the input vector to a single bit using NOR.

  function reduce_nor (
    -- Logic vector of arbitrary length.
    reduce_nor_in : std_logic_vector
  ) return std_logic is
  begin

    return not reduce_or(reduce_nor_in);

  end function reduce_nor;

  -- Reduce the input vector to a single bit using OR.

  function reduce_or (
    -- Logic vector of arbitrary length.
    reduce_or_in : std_logic_vector
  ) return std_logic is

    -- Running result initialized to the identity element.
    variable reduce_or_out : std_logic := '0';

  begin

    for i in reduce_or_in'range loop

      reduce_or_out := reduce_or_out or reduce_or_in(i);

    end loop;

    return reduce_or_out;

  end function reduce_or;

  -- Reduce the input vector to a single bit using XOR.

  function reduce_xor (
    -- Logic vector of arbitrary length.
    reduce_xor_in : std_logic_vector
  ) return std_logic is

    -- Running result initialized to the identity element.
    variable reduce_xor_out : std_logic := '0';

  begin

    for i in reduce_xor_in'range loop

      reduce_xor_out := reduce_xor_out xor reduce_xor_in(i);

    end loop;

    return reduce_xor_out;

  end function reduce_xor;

end package body vhdl_pkg;
