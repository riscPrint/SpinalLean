#!/usr/bin/env bash
# Never overlay a developer's checkout.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
dest=${1:?usage: scripts/prepare-rocket.sh NEW_DIRECTORY}
[[ ! -e "$dest" && ! -L "$dest" ]] || { echo "Choose a new directory" >&2; exit 2; }
rev=24c1ddd6887cbe7310a72ec9b8a6468bd069519b
mkdir -p -- "$dest"
dest=$(cd "$dest" && pwd)
git -C "$dest" init -q
git -C "$dest" fetch --no-tags --depth=1 https://github.com/riscPrint/spinal-boom.git "$rev"
git -C "$dest" checkout -q --detach "$rev"
[[ $(git -C "$dest" rev-parse HEAD) == "$rev" ]]
for path in formal/spinallean src/test/scala/boom/spinallean; do
  [[ ! -e "$dest/$path" ]]
  mkdir -p "$dest/$(dirname "$path")"
  cp -R "$root/SpinalLean/rocket/$path" "$dest/$path"
done
echo "Prepared pinned BOOM sources with the SpinalLean fixture in $dest"
