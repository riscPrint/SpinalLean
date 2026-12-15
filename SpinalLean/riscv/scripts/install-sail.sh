#!/usr/bin/env bash
# Build the pinned Sail compiler in a private opam root. The user's opam root is not used.
# Needs: opam, git, a C compiler, gmp, pkg-config and z3.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
export OPAMROOT=$BUILD/opam OPAMYES=1 OPAMNOENVNOTICE=1
unset OPAMSWITCH OPAM_SWITCH_PREFIX
[[ -f $OPAMROOT/config ]] || opam init --bare --no-setup --disable-sandboxing --bypass-checks default \
  "git+https://github.com/ocaml/opam-repository.git#$OPAM_REPOSITORY_REV"
[[ -d $OPAMROOT/sail/.opam-switch ]] || opam switch create sail --no-switch --packages="ocaml-base-compiler.$OCAML_VERSION"
# The version string does not name the commit. Read the source that opam recorded for each package.
from_pin() {
  local p
  for p in libsail sail_maker sail_lean_backend sail; do
    grep -qF "git+$SAIL_REPO#$SAIL_REV" "$OPAMROOT"/sail/.opam-switch/packages/$p.*/opam 2>/dev/null || return 1
  done
}
if ! from_pin; then
  opam pin add --switch=sail --no-action "git+$SAIL_REPO#$SAIL_REV"
  opam install --switch=sail --assume-depexts sail
fi
from_pin || { echo "Sail was not built from $SAIL_REV" >&2; exit 1; }
"$OPAMROOT/sail/bin/sail" --version
opam list --switch=sail --installed --columns=name,version --normalise > "$BUILD/opam-packages.txt"
