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
//              Classes BFM Generator Class                                   //
//              WishBone B4 Bus Interface                                     //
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
    // Directed + constrained-random classic & partial-byte write/read pairs
    for (int i = 0; i < count; i++) begin
      wr_tr = new();
      if (!wr_tr.randomize()) $fatal(1, "Randomization failed");
      wr_tr.is_write = 1'b1;
      wr_tr.strb     = (i == 0) ? 4'b1111 : ((i == 1) ? 4'b0101 : 4'b1111);
      wr_tr.cti      = CTI_CLASSIC;
      wr_tr.bte      = BTE_LINEAR;
      generator_to_driver.put(wr_tr);

      rd_tr          = new();
      rd_tr.addr     = wr_tr.addr;
      rd_tr.wdata    = '0;
      rd_tr.strb     = 4'b1111;
      rd_tr.cti      = CTI_CLASSIC;
      rd_tr.bte      = BTE_LINEAR;
      rd_tr.is_write = 1'b0;
      generator_to_driver.put(rd_tr);
    end
    // Constant-address burst write (2 beats) + readback (1 beat)
    for (int b = 0; b < 2; b++) begin
      wr_tr          = new();
      wr_tr.addr     = 32'h0000_0040;
      wr_tr.wdata    = (b == 0) ? 32'h1111_2222 : 32'h3333_4444;
      wr_tr.strb     = 4'b1111;
      wr_tr.cti      = (b == 1) ? CTI_END_OF_BURST : CTI_CONST_BURST;
      wr_tr.bte      = BTE_LINEAR;
      wr_tr.is_write = 1'b1;
      generator_to_driver.put(wr_tr);
    end
    rd_tr          = new();
    rd_tr.addr     = 32'h0000_0040;
    rd_tr.wdata    = '0;
    rd_tr.strb     = 4'b1111;
    rd_tr.cti      = CTI_CLASSIC;
    rd_tr.bte      = BTE_LINEAR;
    rd_tr.is_write = 1'b0;
    generator_to_driver.put(rd_tr);
    // Linear incrementing burst write/read (3 beats each)
    for (int b = 0; b < 3; b++) begin
      wr_tr          = new();
      wr_tr.addr     = 32'h0000_0050 + (b * 4);
      wr_tr.wdata    = 32'ha0a0_0001 + b;
      wr_tr.strb     = 4'b1111;
      wr_tr.cti      = (b == 2) ? CTI_END_OF_BURST : CTI_INC_BURST;
      wr_tr.bte      = BTE_LINEAR;
      wr_tr.is_write = 1'b1;
      generator_to_driver.put(wr_tr);
    end
    for (int b = 0; b < 3; b++) begin
      rd_tr          = new();
      rd_tr.addr     = 32'h0000_0050 + (b * 4);
      rd_tr.wdata    = '0;
      rd_tr.strb     = 4'b1111;
      rd_tr.cti      = (b == 2) ? CTI_END_OF_BURST : CTI_INC_BURST;
      rd_tr.bte      = BTE_LINEAR;
      rd_tr.is_write = 1'b0;
      generator_to_driver.put(rd_tr);
    end
    // Wrap-4 incrementing burst write/read (4 beats each)
    for (int b = 0; b < 4; b++) begin
      wr_tr          = new();
      wr_tr.addr     = 32'h0000_0060 + (((2 + b) % 4) * 4);
      wr_tr.wdata    = 32'hb0b0_0000 + ((2 + b) % 4);
      wr_tr.strb     = 4'b1111;
      wr_tr.cti      = (b == 3) ? CTI_END_OF_BURST : CTI_INC_BURST;
      wr_tr.bte      = BTE_WRAP_4;
      wr_tr.is_write = 1'b1;
      generator_to_driver.put(wr_tr);
    end
    for (int b = 0; b < 4; b++) begin
      rd_tr          = new();
      rd_tr.addr     = 32'h0000_0060 + (((2 + b) % 4) * 4);
      rd_tr.wdata    = '0;
      rd_tr.strb     = 4'b1111;
      rd_tr.cti      = (b == 3) ? CTI_END_OF_BURST : CTI_INC_BURST;
      rd_tr.bte      = BTE_WRAP_4;
      rd_tr.is_write = 1'b0;
      generator_to_driver.put(rd_tr);
    end
    // Out-of-range / unselected check
    rd_tr          = new();
    rd_tr.addr     = 32'h0000_0400;
    rd_tr.wdata    = '0;
    rd_tr.strb     = 4'b1111;
    rd_tr.cti      = CTI_CLASSIC;
    rd_tr.bte      = BTE_LINEAR;
    rd_tr.is_write = 1'b0;
    generator_to_driver.put(rd_tr);
  endtask
endclass
