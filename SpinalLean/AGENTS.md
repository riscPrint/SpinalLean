# Working on SpinalLean

Read README.md, ROADMAP.md, WORK.md and the linked task-specific documents before changes. The fork root contains SpinalHDL. Run commands there unless a component says otherwise. No conversation history or workstation checkout is required.

1. Claim one available package in the shared tracker. Name the branch, scope and base revision. Use a separate checkout. Respect the ownership table. Coordinate changes to shared interfaces with dependent owners.
2. State the expected claim and a failing counterexample first. Keep generic compiler code separate from the RISC-V package and hardware fixtures. Require explicit RVFI bindings. Never infer missing fields.
3. Preserve approved targets, reference hashes, checker policy and evidence during proof work. Escalate incompatible contracts in a separate review. Never use a weaker claim to get a green check.
4. Run the component tests and the root smoke command. Use scripts/with-lock.sh boom for heavy jobs on shared machines. Do not share build directories. Delete disposable outputs after jobs stop. Keep unique source and evidence until integrated.
5. Report exact commands, configuration, limits, unresolved obligations and changed inputs. Request independent review. Only the integrator updates shared status after reproducing the results.
