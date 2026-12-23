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
//              UVM BFM Sequence Class                                        //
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

// Issue write and readback pairs followed by an unmapped read.
class peripheral_uvm_sequence extends uvm_sequence #(peripheral_uvm_sequence_item);
  `uvm_object_utils(peripheral_uvm_sequence)
  // Number of randomized write and readback pairs.
  int count = 8;

  // Initialize the UVM object name.
  function new(  /* Instance name in the UVM hierarchy. */ input string name = "peripheral_uvm_sequence");
    super.new(name);
  endfunction

  // Randomize the writes and issue matching reads before the final unmapped access.
  task body();
    // Use distinct objects for each write and its readback.
    peripheral_uvm_sequence_item wr_item;
    peripheral_uvm_sequence_item rd_item;
    for (int i = 0; i < count; i++) begin
      wr_item = peripheral_uvm_sequence_item::type_id::create("wr_item");
      start_item(wr_item);
      if (!wr_item.randomize()) `uvm_fatal(this.get_type_name(), "Randomization failed")
      wr_item.is_write = 1'b1;
      wr_item.strb     = (i == 0) ? 4'b1111 : ((i == 1) ? 4'b0101 : 4'b1111);
      wr_item.cti      = CTI_CLASSIC;
      wr_item.bte      = BTE_LINEAR;
      finish_item(wr_item);

      rd_item = peripheral_uvm_sequence_item::type_id::create("rd_item");
      start_item(rd_item);
      rd_item.addr     = wr_item.addr;
      rd_item.wdata    = '0;
      rd_item.strb     = 4'b1111;
      rd_item.cti      = CTI_CLASSIC;
      rd_item.bte      = BTE_LINEAR;
      rd_item.is_write = 1'b0;
      finish_item(rd_item);
    end

    // Constant-address burst write (2 beats) + readback (1 beat)
    for (int b = 0; b < 2; b++) begin
      wr_item = peripheral_uvm_sequence_item::type_id::create("const_wr_item");
      start_item(wr_item);
      wr_item.addr     = 32'h0000_0040;
      wr_item.wdata    = (b == 0) ? 32'h1111_2222 : 32'h3333_4444;
      wr_item.strb     = 4'b1111;
      wr_item.cti      = (b == 1) ? CTI_END_OF_BURST : CTI_CONST_BURST;
      wr_item.bte      = BTE_LINEAR;
      wr_item.is_write = 1'b1;
      finish_item(wr_item);
    end
    rd_item = peripheral_uvm_sequence_item::type_id::create("const_rd_item");
    start_item(rd_item);
    rd_item.addr     = 32'h0000_0040;
    rd_item.wdata    = '0;
    rd_item.strb     = 4'b1111;
    rd_item.cti      = CTI_CLASSIC;
    rd_item.bte      = BTE_LINEAR;
    rd_item.is_write = 1'b0;
    finish_item(rd_item);

    // Linear incrementing burst write/read (3 beats each)
    for (int b = 0; b < 3; b++) begin
      wr_item = peripheral_uvm_sequence_item::type_id::create("inc_wr_item");
      start_item(wr_item);
      wr_item.addr     = 32'h0000_0050 + (b * 4);
      wr_item.wdata    = 32'ha0a0_0001 + b;
      wr_item.strb     = 4'b1111;
      wr_item.cti      = (b == 2) ? CTI_END_OF_BURST : CTI_INC_BURST;
      wr_item.bte      = BTE_LINEAR;
      wr_item.is_write = 1'b1;
      finish_item(wr_item);
    end
    for (int b = 0; b < 3; b++) begin
      rd_item = peripheral_uvm_sequence_item::type_id::create("inc_rd_item");
      start_item(rd_item);
      rd_item.addr     = 32'h0000_0050 + (b * 4);
      rd_item.wdata    = '0;
      rd_item.strb     = 4'b1111;
      rd_item.cti      = (b == 2) ? CTI_END_OF_BURST : CTI_INC_BURST;
      rd_item.bte      = BTE_LINEAR;
      rd_item.is_write = 1'b0;
      finish_item(rd_item);
    end

    // Wrap-4 incrementing burst write/read (4 beats each)
    for (int b = 0; b < 4; b++) begin
      wr_item = peripheral_uvm_sequence_item::type_id::create("wrap_wr_item");
      start_item(wr_item);
      wr_item.addr     = 32'h0000_0060 + (((2 + b) % 4) * 4);
      wr_item.wdata    = 32'hb0b0_0000 + ((2 + b) % 4);
      wr_item.strb     = 4'b1111;
      wr_item.cti      = (b == 3) ? CTI_END_OF_BURST : CTI_INC_BURST;
      wr_item.bte      = BTE_WRAP_4;
      wr_item.is_write = 1'b1;
      finish_item(wr_item);
    end
    for (int b = 0; b < 4; b++) begin
      rd_item = peripheral_uvm_sequence_item::type_id::create("wrap_rd_item");
      start_item(rd_item);
      rd_item.addr     = 32'h0000_0060 + (((2 + b) % 4) * 4);
      rd_item.wdata    = '0;
      rd_item.strb     = 4'b1111;
      rd_item.cti      = (b == 3) ? CTI_END_OF_BURST : CTI_INC_BURST;
      rd_item.bte      = BTE_WRAP_4;
      rd_item.is_write = 1'b0;
      finish_item(rd_item);
    end

    // Out-of-range / unselected check
    rd_item = peripheral_uvm_sequence_item::type_id::create("oob_item");
    start_item(rd_item);
    rd_item.addr     = 32'h0000_0400;
    rd_item.wdata    = '0;
    rd_item.strb     = 4'b1111;
    rd_item.cti      = CTI_CLASSIC;
    rd_item.bte      = BTE_LINEAR;
    rd_item.is_write = 1'b0;
    finish_item(rd_item);
  endtask
endclass
