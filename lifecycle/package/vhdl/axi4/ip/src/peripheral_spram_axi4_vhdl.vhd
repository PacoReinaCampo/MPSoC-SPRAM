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
--              AMBA4 AXI4 Bus Interface                                      --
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

-- Expose the AXI4 RAM with the physical ports used by the IP package.

entity peripheral_spram_axi4_vhdl is
  port (
    -- Global Signals
    s_axi_aclk    : in    std_logic;
    s_axi_aresetn : in    std_logic;

    -- Write Address Channel
    s_axi_awid     : in    std_logic_vector(9 downto 0);
    s_axi_awaddr   : in    std_logic_vector(12 downto 0);
    s_axi_awlen    : in    std_logic_vector(7 downto 0);
    s_axi_awsize   : in    std_logic_vector(2 downto 0);
    s_axi_awburst  : in    std_logic_vector(1 downto 0);
    s_axi_awlock   : in    std_logic;
    s_axi_awcache  : in    std_logic_vector(3 downto 0);
    s_axi_awprot   : in    std_logic_vector(2 downto 0);
    s_axi_awqos    : in    std_logic_vector(3 downto 0);
    s_axi_awregion : in    std_logic_vector(3 downto 0);
    s_axi_awuser   : in    std_logic_vector(9 downto 0);
    s_axi_awvalid  : in    std_logic;
    s_axi_awready  : out   std_logic;

    -- Write Data Channel
    s_axi_wdata  : in    std_logic_vector(63 downto 0);
    s_axi_wstrb  : in    std_logic_vector(7 downto 0);
    s_axi_wlast  : in    std_logic;
    s_axi_wuser  : in    std_logic_vector(9 downto 0);
    s_axi_wvalid : in    std_logic;
    s_axi_wready : out   std_logic;

    -- Write Response Channel
    s_axi_bid    : out   std_logic_vector(9 downto 0);
    s_axi_bresp  : out   std_logic_vector(1 downto 0);
    s_axi_buser  : out   std_logic_vector(9 downto 0);
    s_axi_bvalid : out   std_logic;
    s_axi_bready : in    std_logic;

    -- Read Address Channel
    s_axi_arid     : in    std_logic_vector(9 downto 0);
    s_axi_araddr   : in    std_logic_vector(12 downto 0);
    s_axi_arlen    : in    std_logic_vector(7 downto 0);
    s_axi_arsize   : in    std_logic_vector(2 downto 0);
    s_axi_arburst  : in    std_logic_vector(1 downto 0);
    s_axi_arlock   : in    std_logic;
    s_axi_arcache  : in    std_logic_vector(3 downto 0);
    s_axi_arprot   : in    std_logic_vector(2 downto 0);
    s_axi_arqos    : in    std_logic_vector(3 downto 0);
    s_axi_arregion : in    std_logic_vector(3 downto 0);
    s_axi_aruser   : in    std_logic_vector(9 downto 0);
    s_axi_arvalid  : in    std_logic;
    s_axi_arready  : out   std_logic;

    -- Read Data Channel
    s_axi_rid    : out   std_logic_vector(9 downto 0);
    s_axi_rdata  : out   std_logic_vector(63 downto 0);
    s_axi_rresp  : out   std_logic_vector(1 downto 0);
    s_axi_rlast  : out   std_logic;
    s_axi_ruser  : out   std_logic_vector(9 downto 0);
    s_axi_rvalid : out   std_logic;
    s_axi_rready : in    std_logic
  );
end entity peripheral_spram_axi4_vhdl;

-- Map the packaged interface to the underlying memory controller.

architecture rtl of peripheral_spram_axi4_vhdl is

begin

  -- 1024 words of 64 bits in an 8 KiB address window.
  u_peripheral : entity work.peripheral_spram_axi4
    generic map (
      AXI_ADDR_WIDTH => 13
    )
    port map (
      clk_i         => s_axi_aclk,
      rst_ni        => s_axi_aresetn,
      axi_aw_id     => s_axi_awid,
      axi_aw_addr   => s_axi_awaddr,
      axi_aw_len    => s_axi_awlen,
      axi_aw_size   => s_axi_awsize,
      axi_aw_burst  => s_axi_awburst,
      axi_aw_lock   => s_axi_awlock,
      axi_aw_cache  => s_axi_awcache,
      axi_aw_prot   => s_axi_awprot,
      axi_aw_qos    => s_axi_awqos,
      axi_aw_region => s_axi_awregion,
      axi_aw_user   => s_axi_awuser,
      axi_aw_valid  => s_axi_awvalid,
      axi_aw_ready  => s_axi_awready,
      axi_w_data    => s_axi_wdata,
      axi_w_strb    => s_axi_wstrb,
      axi_w_last    => s_axi_wlast,
      axi_w_user    => s_axi_wuser,
      axi_w_valid   => s_axi_wvalid,
      axi_w_ready   => s_axi_wready,
      axi_b_id      => s_axi_bid,
      axi_b_resp    => s_axi_bresp,
      axi_b_user    => s_axi_buser,
      axi_b_valid   => s_axi_bvalid,
      axi_b_ready   => s_axi_bready,
      axi_ar_id     => s_axi_arid,
      axi_ar_addr   => s_axi_araddr,
      axi_ar_len    => s_axi_arlen,
      axi_ar_size   => s_axi_arsize,
      axi_ar_burst  => s_axi_arburst,
      axi_ar_lock   => s_axi_arlock,
      axi_ar_cache  => s_axi_arcache,
      axi_ar_prot   => s_axi_arprot,
      axi_ar_qos    => s_axi_arqos,
      axi_ar_region => s_axi_arregion,
      axi_ar_user   => s_axi_aruser,
      axi_ar_valid  => s_axi_arvalid,
      axi_ar_ready  => s_axi_arready,
      axi_r_id      => s_axi_rid,
      axi_r_data    => s_axi_rdata,
      axi_r_resp    => s_axi_rresp,
      axi_r_last    => s_axi_rlast,
      axi_r_user    => s_axi_ruser,
      axi_r_valid   => s_axi_rvalid,
      axi_r_ready   => s_axi_rready
    );

end architecture rtl;
