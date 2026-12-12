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

#include "../../../library/core/ahb4/peripheral_design.h"

#include <stdio.h>
#include <stdlib.h>

#define CHECK(expression)                                                                          \
    do {                                                                                           \
        if (!(expression)) {                                                                       \
            fprintf(stderr, "%s:%d: %s\n", "SPRAM / AHB4", __LINE__, #expression);                 \
            peripheral_destroy(model);                                                             \
            return EXIT_FAILURE;                                                                   \
        }                                                                                          \
    } while (0)

int main(void)
{
    peripheral_config config = peripheral_defaults();
    peripheral_design *model = peripheral_create(&config);
    peripheral_input idle = {0};
    uint32_t value;
    CHECK(model != NULL);
    CHECK(peripheral_cycle(model) == 0);
    idle.reset = true;
    peripheral_tick(model, idle);
    idle.reset = false;
    CHECK(peripheral_cycle(model) == 1);

    /* Verify little-endian byte enables, alignment and reset retention. */
    value = UINT32_C(0xaabbccdd);
    CHECK(peripheral_transfer(model, true, 4, 4, &value) == PERIPHERAL_OK);
    value = 0x12;
    CHECK(peripheral_transfer(model, true, 5, 1, &value) == PERIPHERAL_OK);
    CHECK(peripheral_transfer(model, false, 4, 4, &value) == PERIPHERAL_OK);
    CHECK(value == UINT32_C(0xaabb12dd));
    CHECK(peripheral_transfer(model, false, 6, 2, &value) == PERIPHERAL_OK);
    CHECK(value == 0xaabb);
    CHECK(peripheral_transfer(model, false, 5, 2, &value) == PERIPHERAL_ACCESS_ERROR);
    CHECK(peripheral_transfer(model, false, config.depth_words * 4, 4, &value) != PERIPHERAL_OK);
    idle.reset = true;
    peripheral_tick(model, idle);
    idle.reset = false;
    CHECK(peripheral_peek(model, config.base_addr + 4, &value) == PERIPHERAL_OK);
    CHECK(value == UINT32_C(0xaabb12dd));

    peripheral_destroy(model);
    puts("SPRAM / AHB4 passed");
    return EXIT_SUCCESS;
}
