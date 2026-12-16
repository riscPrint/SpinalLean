# Contributing to SpinalLean

1. Read [status and setup](README.md), [work packages](WORK.md), [acceptance criteria](../docs/SPINALLEAN_ACCEPTANCE.md) and the local [agent instructions](AGENTS.md).
2. Run `python3 -B scripts/spinallean_tasks.py ready` and inspect the expanded contract with `show ID`. Claim one task. Branch from the fork's `spinallean` branch. Use a separate clone or worktree for each writer. Record its base, owner, purpose and cleanup condition in the issue. Never share generated directories.
3. Define the claim and one negative case before code. Restrict edits to the task's paths. Keep prior evidence under its original contract. A new target, pin, assumption or accepted axiom needs a separate reviewed proposal.
4. Run `python3 -B scripts/spinallean-smoke.py` and the relevant commands below. Use the shared lock for heavy commands on the same machine. It coordinates checkouts through the user's cache. Set the same RVW_LOCK_DIR when sharing a build host. Keep build products out of Git.
5. Open a PR against `spinallean` with the ID, base, claim, assumptions, commands, tool versions, positive and negative results, unresolved obligations and evidence paths. Have an independent reviewer repeat the checks. Do not run scripts from untrusted proof packages on the recipient. Remove disposable outputs after tests stop and merged worktrees after integration.

## Test selection

Run these from the fork root in a Bash shell. Select the applicable lines. Install the tools in [setup](README.md#setup) first. For RTL tests also install pytest in a virtual environment.

```sh
python3 -B scripts/spinallean-smoke.py
(unset RVW_SPINAL_SOURCE; cd SpinalLean/backend && ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' test)
(export RVW_SPINAL_SOURCE="$PWD"; cd SpinalLean/backend && ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' test)
(cd SpinalLean/rtl && ../../scripts/with-lock.sh boom python3 -m pytest tests)
(cd SpinalLean/checker && ../../scripts/with-lock.sh boom bash -ec 'lake build && python3 -m unittest discover -s tests')
scripts/with-lock.sh boom SpinalLean/riscv/scripts/check.sh
scripts/with-lock.sh boom SpinalLean/riscv/sub/scripts/check.sh
scripts/with-lock.sh boom SpinalLean/riscv/sub/scripts/compat.sh
```

For a change to the frozen chain, reproduce [both Rocket outcomes](integration/README.md). The fast CI checks alone cannot establish a proof. For upstream SpinalHDL contributions unrelated to this project, follow [upstream guidance](../CONTRIBUTING.md).

## Maintainer setup

Create a GitHub fork of SpinalHDL. Publish only the local `spinallean` branch to that fork and select it as the collaboration branch. Enable issues and Actions. Require independent review, the smoke check and applicable component checks. Protect the branch from direct pushes. Review the inherited upstream workflows before enabling publishing credentials. Never give PR jobs release secrets. Keep a separate approved checker and reference snapshot for certificate acceptance.
