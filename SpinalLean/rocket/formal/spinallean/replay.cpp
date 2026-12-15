// Runs ADD and ADDW vectors through one emitted RocketALU.v and prints a JSON summary.
// Expected values come from C++ integer arithmetic, not from the RTL or from Sail.
// Exit status: 0 if every result matches, 1 on a mismatch.
#include "VRocketALU.h"
#include "verilated.h"
#include <cinttypes>
#include <cstdint>
#include <cstdio>
#include <random>
#include <utility>
#include <vector>

namespace {
constexpr uint64_t kSeed = 1;
constexpr int kRandomPairs = 20000;
constexpr size_t kMaxExamples = 4;

uint64_t signExtend32(uint64_t x) { return static_cast<uint64_t>(static_cast<int64_t>(static_cast<int32_t>(x))); }

struct Operation {
  const char* id;
  int fn, dw;
  uint64_t (*expected)(uint64_t, uint64_t);
};

const Operation kOperations[] = {
    {"RV64.ADD", 0, 1, [](uint64_t a, uint64_t b) { return a + b; }},
    {"RV64.ADDW", 0, 0, [](uint64_t a, uint64_t b) { return signExtend32(a + b); }},
};

std::vector<std::pair<uint64_t, uint64_t>> operandPairs() {
  // The acceptance example is first, so it is always the first reported mismatch it causes.
  std::vector<std::pair<uint64_t, uint64_t>> pairs = {{0x7fffffff, 1}};
  const uint64_t corners[] = {0, 1, 2, 0x7ffffffe, 0x7fffffff, 0x80000000, 0x80000001, 0xfffffffe, 0xffffffff,
                              0x100000000, 0x17fffffff, 0x7fffffff00000000, 0x7fffffffffffffff, 0x8000000000000000,
                              0xffffffff7fffffff, 0xffffffff80000000, 0xfffffffffffffffe, 0xffffffffffffffff};
  for (uint64_t a : corners)
    for (uint64_t b : corners) pairs.push_back({a, b});
  for (int i = 0; i < 64; i++)  // carry chain: each single bit plus itself and plus all ones
    for (uint64_t b : {uint64_t{1} << i, ~uint64_t{0}}) pairs.push_back({uint64_t{1} << i, b});
  std::mt19937_64 random(kSeed);
  for (int i = 0; i < kRandomPairs; i++) {
    uint64_t a = random(), b = random();
    pairs.push_back({a, b});
  }
  return pairs;
}
}  // namespace

int main(int argc, char** argv) {
  VerilatedContext context;
  context.commandArgs(argc, argv);
  VRocketALU alu(&context);
  const auto pairs = operandPairs();
  bool anyMismatch = false;

  printf("{\n  \"seed\": %" PRIu64 ",\n  \"operations\": [", kSeed);
  const char* separator = "\n";
  for (const Operation& op : kOperations) {
    size_t mismatches = 0, lowSumBit31Set = 0, zeroExtended = 0;
    std::vector<std::vector<uint64_t>> examples;
    for (const auto& pair : pairs) {
      const uint64_t a = pair.first, b = pair.second;
      alu.io_fn = op.fn;
      alu.io_dw = op.dw;
      alu.io_in1 = a;
      alu.io_in2 = b;
      alu.eval();
      const uint64_t expected = op.expected(a, b), actual = alu.io_out;
      lowSumBit31Set += ((a + b) >> 31) & 1;
      if (actual == expected) continue;
      mismatches++;
      zeroExtended += actual == ((a + b) & 0xffffffff);
      if (examples.size() < kMaxExamples) examples.push_back({a, b, expected, actual});
    }
    anyMismatch |= mismatches != 0;
    printf("%s    {\"id\": \"%s\", \"fn\": %d, \"dw\": %d, \"vectors\": %zu, \"lowSumBit31Set\": %zu,\n"
           "     \"mismatches\": %zu, \"zeroExtendedMismatches\": %zu, \"examples\": [",
           separator, op.id, op.fn, op.dw, pairs.size(), lowSumBit31Set, mismatches, zeroExtended);
    for (size_t i = 0; i < examples.size(); i++)
      printf("%s\n      {\"in1\": \"0x%016" PRIx64 "\", \"in2\": \"0x%016" PRIx64 "\", \"expected\": \"0x%016" PRIx64
             "\", \"actual\": \"0x%016" PRIx64 "\"}",
             i ? "," : "", examples[i][0], examples[i][1], examples[i][2], examples[i][3]);
    printf("]}");
    separator = ",\n";
  }
  printf("\n  ]\n}\n");
  alu.final();
  return anyMismatch ? 1 : 0;
}
