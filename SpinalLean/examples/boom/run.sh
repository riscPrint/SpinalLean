#!/usr/bin/env bash
# Usage: run.sh BOOM_GIT_REPOSITORY NEW_OUTPUT_DIRECTORY. Run it under scripts/with-lock.sh boom.
# Reads the pinned commit from the repository. Never builds or writes there.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
export BO1_FORK=$(cd "$here/../../.." && pwd)
pin() { python3 -B -c 'import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$here/pin.json" "$1"; }
mkdir "$2"
out=$(cd "$2" && pwd)
commit=$(pin commit)
[ "$(git -C "$1" rev-parse --verify "$commit^{tree}")" = "$(pin tree)" ] || { echo "tree differs from pin.json" >&2; exit 1; }
emitter=core/src/main/scala/spinal/core/internals/lean
git -C "$BO1_FORK" diff --quiet HEAD -- "$emitter" SpinalLean/backend || { echo "commit emitter changes first" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/boom"
git -C "$1" archive "$commit" | tar -x -C "$work/boom"
cp -R "$here/survey" "$work/survey"
python3 -B "$here/bo1.py" static "$work/boom"
(cd "$work/survey" && BO1_BOOM="$work/boom" sbt -batch "runMain bo1.Survey $out")
python3 -B "$here/bo1.py" collect "$out" "$(git -C "$BO1_FORK" rev-parse "HEAD:$emitter")" > "$out/evidence.json"
