# Hardware verification

These terms describe the guarantees of a verified hardware design.

## Language

**Verified build**:
A build that succeeds only when checked proofs establish the required properties for the exact emitted RTL and configuration under the stated assumptions.
_Avoid_: Successful compilation

**Architectural refinement**:
Every observable execution of the processor is permitted by the selected ISA specification under the stated assumptions.
_Avoid_: Matching test traces

**Progress**:
The requirement that the processor eventually performs each required action when its environment meets the stated conditions.
_Avoid_: Continuous retirement

**Proof package**:
The evidence and inputs a recipient needs to check the claims for a specific design without repeating proof search.
_Avoid_: Test report

**Transition relation**:
The set of permitted changes from one hardware state to the next for given inputs, including the permitted outputs.
_Avoid_: Simulation run

**Component contract**:
The behaviour a component guarantees when its environment satisfies the stated assumptions.
_Avoid_: Port list

**Fairness assumption**:
A condition on an execution that rules out indefinite denial of an eligible action.
_Avoid_: Timeout

**Translation validation**:
A check that a specific translation preserves the required behaviour of its input.
_Avoid_: Compiler verification

**Source provenance**:
The link from a hardware expression or proof obligation to the source statements and component instances that contributed to it.
_Avoid_: Signal name

**Black-box IP**:
A component whose internal implementation is unavailable to the verification process.
_Avoid_: Verified component

**Conditional proof**:
A proof whose claim depends on explicit assumptions that remain open at the selected system boundary.
_Avoid_: Partial proof

**Timing closure**:
Evidence that the implementation meets the declared timing constraints for the specified operating conditions and delay models.
_Avoid_: Physical correctness

**Processor certificate**:
A checkable proof that a particular processor configuration satisfies a named architectural contract under stated assumptions for all permitted programs.
_Avoid_: Test pass

**Coverage matrix**:
The list of applicable requirements, the status of each one and the evidence for each claim.
_Avoid_: Test count

**Proof obligation**:
A precise claim that must hold for a verification result to be valid.
_Avoid_: Test case

**Inductive invariant**:
A property that holds initially and that each permitted transition preserves.
_Avoid_: Observed pattern

**Vacuous proof**:
A proof that succeeds because its assumptions exclude the behaviour the claim was meant to check.
_Avoid_: Coverage

**RTL correspondence**:
The relationship that establishes that the emitted RTL implements the behaviour covered by the hardware model under the declared assumptions.
_Avoid_: Trace agreement

**Netlist equivalence**:
Agreement between the synthesised design and its RTL on the required observable behaviour, including any specified latency constraints.
_Avoid_: Structural identity

**Verification contract**:
The fixed set of required behaviours, observations, assumptions and evidence rules for a specified verification target.
_Avoid_: Proof script

**Trusted computing base**:
The components whose correctness a recipient must rely on to accept a claim.
_Avoid_: All build dependencies
