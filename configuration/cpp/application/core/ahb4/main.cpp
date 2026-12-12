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

#include "../../../library/core/ahb4/peripheral_design.hpp"

#include <cstdio>
#include <cstdlib>
#include <stdexcept>

using namespace mpsoc::spram::ahb4;

#define CHECK(expression)                                                                          \
    do {                                                                                           \
        if (!(expression)) {                                                                       \
            std::fprintf(stderr, "%s:%d: %s\n", "SPRAM / AHB4", __LINE__, #expression);            \
            return EXIT_FAILURE;                                                                   \
        }                                                                                          \
    } while (0)

int main()
{
    bool rejected = false;
    try {
        auto invalid_config = PeripheralDesign::defaults();
        invalid_config.base_addr |= 1;
        PeripheralDesign invalid(invalid_config);
    } catch (const std::invalid_argument &) {
        rejected = true;
    }
    CHECK(rejected);

    const Config config = PeripheralDesign::defaults();
    PeripheralDesign model(config);
    Input idle{};
    std::uint32_t value;

    CHECK(model.cycle() == 0);
    idle.reset = true;
    model.tick(idle);
    idle.reset = false;
    CHECK(model.cycle() == 1);

    /* Verify little-endian byte enables, alignment and reset retention. */
    value = UINT32_C(0xaabbccdd);
    CHECK(model.transfer(true, 4, 4, value) == PERIPHERAL_OK);
    value = 0x12;
    CHECK(model.transfer(true, 5, 1, value) == PERIPHERAL_OK);
    CHECK(model.transfer(false, 4, 4, value) == PERIPHERAL_OK);
    CHECK(value == UINT32_C(0xaabb12dd));
    CHECK(model.transfer(false, 6, 2, value) == PERIPHERAL_OK);
    CHECK(value == 0xaabb);
    CHECK(model.transfer(false, 5, 2, value) == PERIPHERAL_ACCESS_ERROR);
    CHECK(model.transfer(false, config.depth_words * 4, 4, value) != PERIPHERAL_OK);
    idle.reset = true;
    model.tick(idle);
    idle.reset = false;
    CHECK(model.peek(config.base_addr + 4, value) == PERIPHERAL_OK);
    CHECK(value == UINT32_C(0xaabb12dd));

    std::puts("SPRAM / AHB4 passed");
    return EXIT_SUCCESS;
}
