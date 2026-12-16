#include "VEventProbe.h"
#include <iostream>

int main(int argc, char**) {
    const bool resetFirst = argc > 1;
    VEventProbe p;
    p.clk = p.sync = p.softRst = p.enableN = p.d = 0;
    p.resetN = 1; p.eval();
    auto sample = [&p] { return 4*p.a + 2*p.b + p.c; };
    for (int row = 0; row < 512; row++) {
        auto bit = [row](int i) { return (row >> i) & 1; };
        if (bit(7) && !bit(8) && bit(5) != bit(6)) continue;
        // Seed both edges before driving the controls. Keep the data stable during edges.
        p.resetN = 1; p.eval();
        p.clk = 0; p.eval();
        p.sync = p.softRst = p.enableN = 0; p.d = bit(0); p.eval();
        for (int i = 0; i < 2; i++) {
            p.clk = 1; p.eval();
            p.clk = 0; p.eval();
        }
        p.clk = bit(5); p.eval();
        p.resetN = !bit(7); p.eval();
        p.d = bit(1); p.enableN = !bit(2); p.sync = bit(3); p.softRst = bit(4); p.eval();
        int pre = sample();
        p.resetN = !bit(8);
        if (resetFirst) p.eval();
        p.clk = bit(6); p.eval();
        std::cout << row << " " << pre << " " << sample() << "\n";
    }
    p.final();
}
