# P2 implementation record

Base `12d27203d5608b296b459badec61eb6070d04b8a`, branch
`t3/expand-p2-svade-requirement`. Changes are limited to
`SpinalLean/profiles/rva23/requirements/` and `SpinalLean/plan/results/P2/`.
The [requirement and decision tables](../../../profiles/rva23/requirements/README.md)
expand [P1](../../../profiles/rva23/index/index.tsv#L73) without changing
the index or any trusted input. The parent owns the claim, independent
review, registry and integration. Keep this checkout until integration
or explicit release. The tests remove their temporary copies.

## Offline replay

Use the fork root. I used Python 3.15.2 and 3.11.18 with the standard
library, Bash 5.3.20 and Git 2.56.1. No random seed is needed.

```sh
base=12d27203d5608b296b459badec61eb6070d04b8a
p=SpinalLean/profiles/rva23/requirements
python3 -B scripts/spinallean_tasks.py show P2
python3 -B SpinalLean/profiles/rva23/index/check.py
python3 -B "$p/svade.py"
python3 -B -m unittest discover -s "$p" -v
python3.11 -B -m unittest discover -s "$p" -v
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P2 --base "$base"
git diff --check "$base"
```

The inventory printed `RVA23S64.Svade: inventory only, all open`.
All 11 tests passed on each Python version. The [leaf example](../../../profiles/rva23/requirements/README.md#offline-examples)
printed `load continue` and `store fault 15` for the same permitted Sv39
leaf with A=1, D=0 and both controls clear. The tests also check both
guest stages, the mixed ADUE setting, invalid inputs and the actual
[demo binding](../../../rvfi/example.json). Smoke, scope and whitespace
checks passed. The smoke command at this base did not include P2.

Run these two faults separately. Each exited 1.

```sh
p=SpinalLean/profiles/rva23/requirements
sed '/leaf-decision/s/open$/PROVED/' "$p/svade.tsv" | python3 -B "$p/svade.py" /dev/stdin
sed '/STRUCTURE_ONLY/s/open$/PROVED/' "$p/svade.tsv" | python3 -B "$p/svade.py" /dev/stdin
```

```text
rejected: leaf: unobserved cannot establish PROVED, expected open
rejected: event: STRUCTURE_ONLY cannot establish PROVED, expected open
```

## Source replay and limits

The offline tests compare the stored config and four generated members
with [SHA256SUMS](../../../riscv/model/SHA256SUMS). To recheck the direct
source reading, use the line links in the requirement. Only this optional
download step needs the network. I used curl 8.7.1. The first four SHA-256
values matched [P1](../../../profiles/rva23/index/sources.sha256).
The additional hypervisor and cmo chapters at the same ISA revision gave
`70b3d2ab1cf0c1d3e603b2cb020fcc124317dc81354bbb3e36a235f57da2b915` and
`b1e47085dc8a4190f8d19767c567c3ad90a0648a5a0d31e3fc1226fcf5d11d7a`.
These are review references only.

```bash
(
  set -eo pipefail
  raw=https://raw.githubusercontent.com/riscv
  profile=0273f3c921b6342634923f67c33bb8ca48df8138
  manual=584390d9d872835b1bc45ab9ea946b56db3ad485
  curl -fsSL "$raw/riscv-profiles/$profile/src/rva23-profile.adoc" | shasum -a 256
  for chapter in supervisor machine a-st-ext hypervisor cmo; do
    curl -fsSL "$raw/riscv-isa-manual/$manual/src/$chapter.adoc" | shasum -a 256
  done
  sail=a83603b6995428b9df2c464f98e18a7b0ae488fe
  for file in core/extensions core/sys_regs sys/vmem_pte sys/vmem sys/vmem_ptw; do
    curl -fsSL "$raw/sail-riscv/$sail/model/$file.sail" | cat -n
  done
)
```

Inspect the [Sail paths and gaps](../../../profiles/rva23/requirements/README.md#sail-reference),
including cached Svade faults and the hardware update path without a visible
compare and retry. See also `model/sys/vmem_tlb.sail` at the same pin.
No build, reference execution, validated counterexample or proof was
attempted. The examples start at a qualified leaf. The absent Svadu option
does not match the stored configuration. RVFI fidelity and translation
fidelity remain assumptions. The target, extended observations, continuing
state relation, platform effects and progress remain open. This work
accepts no processor, profile, proof or reference change.
