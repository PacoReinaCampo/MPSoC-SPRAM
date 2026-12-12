// Copyright (c) 2020-2024 by the author(s)                                      //
//                                                                               //
// Permission is hereby granted, free of charge, to any person obtaining a copy  //
// of this software and associated documentation files (the "Software"), to deal //
// in the Software without restriction, including without limitation the rights  //
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     //
// copies of the Software, and to permit persons to whom the Software is         //
// furnished to do so, subject to the following conditions:                      //
//                                                                               //
// The above copyright notice and this permission notice shall be included in    //
// all copies or substantial portions of the Software.                           //
//                                                                               //
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    //
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      //
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   //
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        //
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, //
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     //
// THE SOFTWARE.                                                                 //
//                                                                               //
// ============================================================================= //
// Author(s):                                                                    //
//   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           //
//                                                                               //
///////////////////////////////////////////////////////////////////////////////////

package main

import (
	"fmt"
	bus "go/library/core/apb4"
	"os"
	"runtime"
)

func check(ok bool) {
	if !ok {
		_, _, line, _ := runtime.Caller(1)
		fmt.Fprintf(os.Stderr, "SPRAM / APB4 failed at line %d\n", line)
		os.Exit(1)
	}
}

func main() {
	invalid := bus.DefaultConfig()
	invalid.BaseAddr |= 1
	_, invalidErr := bus.New(invalid)
	check(invalidErr != nil)
	config := bus.DefaultConfig()
	model, err := bus.New(config)
	check(err == nil)
	idle := bus.Input{}
	var value uint32
	check(model.Cycle() == 0)
	idle.Reset = true
	model.Tick(idle)
	idle.Reset = false
	check(model.Cycle() == 1)
	// Verify little-endian byte enables, alignment and reset retention.
	value = 0xaabbccdd
	check(uint32(model.Write(4, 4, value)) == bus.StatusOK)
	value = 0x12
	check(uint32(model.Write(5, 1, value)) == bus.StatusOK)
	check(uint32(readInto(model, 4, 4, &value)) == bus.StatusOK)
	check(value == 0xaabb12dd)
	check(uint32(readInto(model, 6, 2, &value)) == bus.StatusOK)
	check(value == 0xaabb)
	check(uint32(readInto(model, 5, 2, &value)) == bus.StatusAccessError)
	check(uint32(readInto(model, uint32(config.DepthWords*4), 4, &value)) != bus.StatusOK)
	idle.Reset = true
	model.Tick(idle)
	idle.Reset = false
	check(uint32(peekInto(model, config.BaseAddr+4, &value)) == bus.StatusOK)
	check(value == 0xaabb12dd)
	fmt.Println("SPRAM / APB4 passed")
}

func readInto(model *bus.Model, offset, bytes uint32, value *uint32) bus.Status {
	data, status := model.Read(offset, bytes)
	if status == bus.StatusOK {
		*value = data
	}
	return status
}

func peekInto(model *bus.Model, address uint32, value *uint32) bus.Status {
	data, status := model.Peek(address)
	*value = data
	return status
}
