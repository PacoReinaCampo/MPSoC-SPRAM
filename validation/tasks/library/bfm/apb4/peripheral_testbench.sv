////////////////////////////////////////////////////////////////////////////////
//                                            __ _      _     _               //
//                                           / _(_)    | |   | |              //
//                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              //
//               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              //
//              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              //
//               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              //
//                  | |                                                       //
//                  |_|                                                       //
//                                                                            //
//                                                                            //
//              MPSoC-SPRAM Verification Template                             //
//              Tasks BFM Testbench                                           //
//              AMBA4 APB4 Bus Interface                                      //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////
// Copyright (c) 2022-2025 by the author(s)
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.
//
////////////////////////////////////////////////////////////////////////////////
// Author(s):
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>

`include "peripheral_model.sv"

import peripheral_apb4_pkg::*;

// Connect the APB4 model to the task-based testbench.
module peripheral_tb;
  // Two-state clock starts low.
  bit pclk;

  // Toggle every five simulation time units.
  always #5 begin : p_clock
    pclk = ~pclk;
  end

  // Share the clock and bus signals with the stimulus and checks.
  peripheral_design_if u_bus (pclk);

  // Connect the slave to the test interface.
  peripheral_design u_dut (
    .pclk    (u_bus.pclk),
    .preset_n(u_bus.preset_n),
    .paddr   (u_bus.paddr),
    .pprot   (u_bus.pprot),
    .psel    (u_bus.psel),
    .penable (u_bus.penable),
    .pwrite  (u_bus.pwrite),
    .pwdata  (u_bus.pwdata),
    .pstrb   (u_bus.pstrb),
    .pready  (u_bus.pready),
    .prdata  (u_bus.prdata),
    .pslverr (u_bus.pslverr)
  );

  // Record the directed checks and finish after the final response.
  initial begin : p_run_test
    $dumpfile("dump.vcd");
    $dumpvars(0, peripheral_tb);
    u_bus.run();
    $display("Peripheral tasks APB4 template PASS");
    $finish;
  end
endmodule
