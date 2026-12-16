# RVA23 requirement index, P1 version 1

This index maps the ratified profile groups to stable IDs. All entries are
open. It selects no options and accepts no evidence. It changes no trusted
input. See the [processor contract](../../../contracts/processor.md).

## Source editions

Use the [RVA23 Profiles 1.0 release PDF](https://github.com/riscv/riscv-profiles/releases/download/rva23-rvb23-ratified/rva23-profile.pdf)
dated 2024-10-17, printed pages 4 to 9. The source is the
[ratified tag](https://github.com/riscv/riscv-profiles/releases/tag/rva23-rvb23-ratified)
at commit `0273f3c921b6342634923f67c33bb8ca48df8138`.
The PDF headings have no section numbers. The numbers below refer to the
[versioned RISC-V library](https://docs.riscv.org/reference/rva23/v1.0/rva23-profiles.html).
The source line ranges are inclusive and start at 1.

| Subject | Library sections | Release source |
|---|---|---|
| Option categories and profile definitions | Introductory material | [Rationale](https://github.com/riscv/riscv-profiles/blob/0273f3c921b6342634923f67c33bb8ca48df8138/src/rva-profile-overview-body.adoc#L63-L122), [definitions](https://github.com/riscv/riscv-profiles/blob/0273f3c921b6342634923f67c33bb8ca48df8138/src/rv-profile-defined-extensions.adoc#L1-L13) |
| User base and mandatory extensions | [3.1.1.1 and 3.1.1.2](https://docs.riscv.org/reference/rva23/v1.0/rva23-profiles.html#3-1-1-1-rva23u64-mandatory-base) | [Lines 63 to 135](https://github.com/riscv/riscv-profiles/blob/0273f3c921b6342634923f67c33bb8ca48df8138/src/rva23-profile.adoc#L63-L135) |
| User options and advice | 3.1.1.3 and 3.1.1.4 | [Lines 137 to 206](https://github.com/riscv/riscv-profiles/blob/0273f3c921b6342634923f67c33bb8ca48df8138/src/rva23-profile.adoc#L137-L206) |
| Supervisor base and mandatory extensions | [3.1.2.1 and 3.1.2.2](https://docs.riscv.org/reference/rva23/v1.0/rva23-profiles.html#3-1-2-1-rva23s64-mandatory-base) | [Lines 208 to 331](https://github.com/riscv/riscv-profiles/blob/0273f3c921b6342634923f67c33bb8ca48df8138/src/rva23-profile.adoc#L208-L331) |
| Supervisor options and advice | 3.1.2.3 and 3.1.2.4 | [Lines 333 to 399](https://github.com/riscv/riscv-profiles/blob/0273f3c921b6342634923f67c33bb8ca48df8138/src/rva23-profile.adoc#L333-L399) |

The [ISA manual snapshot](https://github.com/riscv/riscv-isa-manual/tree/584390d9d872835b1bc45ab9ea946b56db3ad485/src)
at tag `20250508` supplies secondary references for dependencies. This later
edition cannot change the profile list. [SHA-256 values](sources.sha256)
cover the release PDF, its three text inputs and the cited ISA chapters.
The HTML supplies navigation only.

## Data format

[Index](index.tsv) and [dependencies](dependencies.tsv) use UTF-8 with a
header and literal tabs. There is no quoting. A dash means no link.

* Use the whole `id` as the key. The prefix identifies the profile. Follow
  `parent` to the section group. Child order has no semantic meaning.
  `includes` adds the referenced subtree to the local children. It transfers
  requirements only. For example, the S unprivileged group includes the 33
  U mandates and adds Zifencei. Keep the S base and ECALL rules separate.
* `privilege` names the environment or the specific affected state.
  U and S mean user and supervisor. HS and VS identify hypervisor-extended
  supervisor and virtual supervisor state. S/HS covers both supervisor and
  hypervisor controls. The S unprivileged group specifies what S software
  can use. It does not add Zifencei to the U profile.
* `level` distinguishes mandatory, optional and advisory entries. `section`
  and `lines` locate the rule in the library and release source.
  `rule` summarizes the review point. CC means main memory with **both**
  cacheability and coherence PMAs. Do not apply that qualifier to Zama16b.
* The dependency table records selected ISA relationships. Read `chapter`
  as `src/<chapter>.adoc` in the ISA snapshot. Join each `subject` to the
  extension name after the profile prefix. A plus requires both terms.
  Commas list all targets. Internal ISA components can occur without a
  separate profile ID. `comprises` expands a bundle, `requires` gives
  prerequisites, `implies` gives included functionality and `adds` lists
  operations for a combination. `uses` flags context for review.
  These notes do not compute full ISA or configuration closure.
* Both tables require `status=open`. No status records an option choice.
  Empty categories remain visible. Counts include group and advisory rows.

## Decision table

| Input or condition | Treatment | Basis |
|---|---|---|
| Mandatory group or member absent | Reject even if a related group remains | P1 fault and both mandatory sections |
| RV64G pass, inherited result or extra evidence column | Reject. No result imports | P1 and [coverage rule](../../../../docs/FORMAL_VERIFICATION_PLAN.md) |
| U option in an S review | Keep its U ID and record any future selection separately. The inheritance clause covers mandatory extensions only | 3.1.2.2, lines 225 to 230 |
| Localized, development, expansion, transitory | Keep respectively 2, 5, 8, 0 U options and 0, 0, 8, 0 privileged S options. No default selection or exclusive choice | Both optional sections |
| Crypto option | Expand Zvkng or Zvksg with Zvkg. Neither selects Zvbc. Zkn and Zks are outside the options | 3.1.1.3.1 and vector-crypto lines 856 to 995 |
| Zacas or Zabha | Keep instruction choices separate from Ziccamoc memory support. Together they add byte and halfword CAS | 3.1.1.3.2 and zabha lines 27 to 35 |
| Sha | Require all eight members. H alone leaves seven missing. Apply Shvsatpa and Shgatpa to every supported satp scheme, including optional ones | 3.1.2.2, lines 295 to 329 |
| Sv57 | Also require Sv48 and Sv39. Include Bare in hgatp separately | supervisor lines 1763 and 1816, profile lines 327 to 329 |
| Svadu | Retain mandatory Svade behavior when hardware updates are disabled. Resolve ADUE controls per translation stage before any proof | supervisor lines 2247 to 2259, machine lines 2172 to 2189 |
| Supm, Ssnpm or selected Sspm | Require support for both specified lengths. Leave the active length open. Resolve the profile's PME spelling against [PMM in the manual](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/zpm.adoc#L219-L238) before binding | Profile lines 134 to 135, 286 to 287 and 388 to 389 |
| Unimplemented encodings | Keep advice separate from optional Ssstrict. Apply the profile to the claiming environment. A guest needs a separate claim | 3.1.1.4, 3.1.2.4 and lines 359 to 382 |

## Reproduce

Run these offline examples from the fork root with Python 3.11 or later.

```sh
p=SpinalLean/profiles/rva23/index
python3 -B "$p/check.py"
python3 -B -m unittest discover -s "$p" -v
```

The command checks membership, grouping, inheritance, scope and open
statuses. Local digests detect other edits after newline normalization.
They do not authenticate the checker or establish that a summary is correct.
The tests modify disposable copies. See the [review record](../../../plan/results/P1/review.md).

For an optional source audit, use this Bash block from the fork root.
Only the downloads need a network. The verifier also accepts a local copy
with the paths in the hash list.

```bash
(
  set -eu
  p=SpinalLean/profiles/rva23/index
  d=$(mktemp -d)
  trap 'rm -rf "$d"' EXIT
  mkdir "$d/isa"
  profile=0273f3c921b6342634923f67c33bb8ca48df8138
  manual=584390d9d872835b1bc45ab9ea946b56db3ad485
  while read -r hash file; do
    case "$file" in
      *.pdf) url="https://github.com/riscv/riscv-profiles/releases/download/rva23-rvb23-ratified/$file" ;;
      isa/*) url="https://raw.githubusercontent.com/riscv/riscv-isa-manual/$manual/src/${file#isa/}" ;;
      *) url="https://raw.githubusercontent.com/riscv/riscv-profiles/$profile/src/$file" ;;
    esac
    curl -fsSL "$url" -o "$d/$file"
  done < "$p/sources.sha256"
  python3 -B "$p/verify_sources.py" "$d"
)
```

The audit matches source hashes and locates each named extension bullet.
A reviewer must still check the unnamed requirements, summaries, dependency
notes and conditions against the text. P2 and P3 cover later expansion and
configuration checks. No proof, model, implementation or platform is tested.
