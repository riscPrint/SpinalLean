# C0 single-clock DFF semantics

Base `c9dc360aed696fa88bc25f4e0827fbc54fd2d037`. The change is confined to
[rtl/sequential/semantics](../../../rtl/sequential/semantics/) and this directory.
The [sequential contract](../../../backend/SEQUENTIAL.md) fixes the edge convention.

## Claim and fault

[Dff.lean](../../../rtl/sequential/semantics/Dff.lean) models one rising edge
per step. State maps each cell to its Q word of the declared width. The caller
supplies an arbitrary initial state `s`, an input stream `i`, and settled
functions for D and the outputs. For every bank, state, stream, edge `n` and
cell `c`, Lean checks these equalities.

```lean
bank.stateAt s i 0 = s
bank.stateAt s i (n + 1) c = bank.d c (bank.stateAt s i n) (i n)
bank.observe s i n = bank.eval (bank.stateAt s i n) (i n)
```

[Pair.v](../../../rtl/sequential/semantics/Pair.v) has two 3-bit registers.
Both sample `clk` on bit 2. The data port `d` uses bits `[3, 4]`.
The table uses Yosys order, least significant bit first.

| Cell | Type | CLK_POLARITY | D | Q | Output |
|---|---|---|---|---|---|
| `$procdff$2` | `$dff` | 1 | `[4, 3, 8]` | `[5, 6, 7]` | `a` |
| `$procdff$3` | `$dff` | 1 | `[5, 6, 7]` | `[8, 9, 10]` | `b` |

[fixture.py](../../../rtl/sequential/semantics/fixture.py) runs the fixed
Yosys passes and checks the ports, cell names, types, widths, directions,
clock, polarity and Q bindings. It resolves D bits from input and Q drivers.
It puts the high part first for Lean concatenation. It compares the result
with [Pair.lean](../../../rtl/sequential/semantics/Pair.lean). Use
`python3 -B fixture.py --emit` to inspect the regenerated source on stdout.

[Examples.lean](../../../rtl/sequential/semantics/Examples.lean) proves
`simultaneous` for every state and input. In Verilog notation the next
values are `a' = {b[0], d[0], d[1]}` and `b' = a`. Both read old Q.
The theorem `current` gives the two current Q words for all states, streams
and edges. The fault changes only the observation to use state at `n + 1`.
The theorem `witness` checks four observations from a concrete initial state.
The theorem `refuted` uses edge zero to disprove the universal current-Q
claim for that observer. The guarded example requires Lean to reject
`postEdge initial inputs 0 = (5, 2)` as false.

## Replay

Run in Bash at the fork root with Python 3.11 or later, the pinned Yosys
build on PATH and Lean 4.36.0 installed through elan. Use a clean checkout.
The only disposable build directory is `SpinalLean/rtl/sequential/semantics/.lake/`.
Remove it after the commands finish. No seed or external Lean package is needed.

```sh
set -e
base=c9dc360aed696fa88bc25f4e0827fbc54fd2d037
(
  cd SpinalLean/rtl/sequential/semantics
  python3 -B fixture.py
  ../../../../scripts/with-lock.sh boom bash -ec '
    test ! -d .lake
    lake build
    lake env lean -DwarningAsError=true Dff.lean
    lake env lean -DwarningAsError=true Pair.lean
    lake env lean -DwarningAsError=true --run Examples.lean
  '
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope C0 --base "$base"
git diff --check "$base"
```

To expose the negative check, run this separately after the build.
It removes the diagnostic guard only from the input stream.

```sh
(
  cd SpinalLean/rtl/sequential/semantics
  sed '/^\/--$/,/^#guard_msgs in$/d' Examples.lean | lake env lean --stdin
)
```

## Evidence

The fixture run used Python 3.15.2 and Yosys `0.64+174` at
`18b832247-dirty` on macOS arm64. The Yosys creator string includes the
build platform. The raw JSON digest can differ with that string.

| Input or output | SHA-256 |
|---|---|
| Pair.v | `4a5f4f3ae970d8fccf3a69f059616fa632d2db81b39da73c5769becc44c3f8ab` |
| Yosys write_json stdout | `9840c2d462e65d56cc89b761c5100b3b032638e61df50cdea04e9dc4df0edcb4` |

The fresh wiring matched both cells. The clean build passed all nine jobs
with Lake `5.0.0-src+611c117` and Lean `4.36.0` at
`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`. All three direct Lean
checks passed with warnings treated as errors. The executable printed
these values.

| Edge | d | Pre-edge (a, b) | Post-edge (a, b) |
|---|---|---|---|
| 0 | 1 | (5, 2) | (2, 5) |
| 1 | 2 | (2, 5) | (5, 2) |
| 2 | 0 | (5, 2) | (0, 5) |

The unguarded check exited 1. Lean reported that `decide` proved the
proposition `postEdge initial inputs 0 = (5, 2)` is false.

| Theorems | Report from `#print axioms` |
|---|---|
| `Bank.initialState`, `Bank.capture`, `Bank.preEdge` | No axioms |
| `Pair.simultaneous`, `Pair.current`, `Pair.witness`, `Pair.refuted` | `[propext, Quot.sound]` |

The root smoke check passed. It checks repository structure and examples
without replaying proofs. The C0 scope check passed. The whitespace check
reported no errors.

## Limits

Assume two-state values, one shared rising clock and stable inputs around
each edge. The fixture has no reset, enable, initialization, memory or
combinational cells. The Python check and Yosys are outside the kernel.
C0 defines the transition and tests this fixture only. C1s owns counter
lowering and C4 owns the comparison with the backend. RTL correspondence
remains open. No checker decision, accepted input or completion record changes.
