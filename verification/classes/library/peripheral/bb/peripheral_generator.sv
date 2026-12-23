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
//              Classes PERIPHERAL Generator Class                            //
//              BackBone Bus Interface                                        //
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

// Generate write and readback pairs followed by an unmapped read.
class peripheral_generator;
  // Write/read pair count and mailbox for generated transfers.
  int count;
  mailbox #(peripheral_transaction) generator_to_driver;

  // Keep the mailbox consumed by the driver.
  function new(  /* Requests for the bus driver. */ input mailbox#(peripheral_transaction) generator_to_driver);
    this.generator_to_driver = generator_to_driver;
  endfunction

  // Send each randomized write and a read of the same address to the driver.
  task run();
    // Use distinct objects for each write and its readback.
    peripheral_transaction wr_tr;
    peripheral_transaction rd_tr;
    // Directed + constrained-random write/read pairs
    for (int i = 0; i < count; i++) begin
      wr_tr = new();
      if (!wr_tr.randomize()) $fatal(1, "Randomization failed");
      wr_tr.is_write = 1'b1;
      wr_tr.strb     = (i == 0) ? 2'b11 : ((i == 1) ? 2'b01 : ((i == 2) ? 2'b10 : 2'b11));
      generator_to_driver.put(wr_tr);

      rd_tr          = new();
      rd_tr.addr     = wr_tr.addr;
      rd_tr.wdata    = '0;
      rd_tr.strb     = 2'b11;
      rd_tr.is_write = 1'b0;
      generator_to_driver.put(rd_tr);
    end
    // Out-of-range / unselected check
    rd_tr          = new();
    rd_tr.addr     = 14'h0010;
    rd_tr.wdata    = '0;
    rd_tr.strb     = 2'b11;
    rd_tr.is_write = 1'b0;
    generator_to_driver.put(rd_tr);
  endtask
endclass
