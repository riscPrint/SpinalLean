#include "VSample.h"
#include <cstdio>

int main() {
    VSample dut;
    unsigned count = 0;
    for (unsigned word = 0; word < (1u << 20); ++word) {
        dut.io_lanes_0 = word & 31;
        dut.io_lanes_1 = (word >> 5) & 31;
        dut.io_lanes_2 = (word >> 10) & 31;
        dut.io_lanes_3 = (word >> 15) & 31;
        for (unsigned i = 0; i < 4; ++i) {
            for (unsigned bias = 0; bias < 8; ++bias) {
                dut.io_index = i;
                dut.io_bias = bias;
                dut.eval();
                const auto expected = ((word >> (i * 5)) + bias) & 31;
                if (dut.io_sum != expected) {
                    std::fprintf(stderr, "lanes=%05x index=%u bias=%u expected=%u observed=%u\n",
                                 word, i, bias, expected, unsigned(dut.io_sum));
                    return 1;
                }
                ++count;
            }
        }
    }
    std::printf("%u inputs passed\n", count);
    return count == (1u << 25) ? 0 : 1;
}
