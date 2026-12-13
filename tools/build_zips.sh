#!/usr/bin/env bash
# Builds one zip per addon listed in tools/addons.txt into the folder given as $1 (default: dist).
# A zip holds what a player extracts into Windower's addons/ folder: <top folder>/files. Tests, screenshots, saved data and
# older zips are left out.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:-dist}"
rm -rf "$out"; mkdir -p "$out"
out="$(cd "$out" && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
grep -v '^\s*#' tools/addons.txt | while IFS='|' read -r tag folder inner top zipname; do
    [ -z "$tag" ] && continue
    src="$folder"; [ "$inner" != "." ] && src="$folder/$inner"
    [ -d "$src" ] || { echo "missing folder $src" >&2; exit 1; }
    rm -rf "$tmp/stage"; mkdir -p "$tmp/stage/$top"
    skipdata='./data/*'; [ "$inner" != "." ] && skipdata='./__none__/*'      # saved data is left out of a plain addon; an overlay's data/ is part of it
    ( cd "$src" && find . -type f \
        ! -name '*.zip' ! -path './t/*' ! -path './tests/*' ! -path './screenshots/*' ! -path "$skipdata" ! -name '.gitignore' ! -name '.DS_Store' \
        -print0 | sort -z | xargs -0 -I{} cp --parents {} "$tmp/stage/$top" )
    ( cd "$tmp/stage" && zip -qr -X "$out/$zipname" "$top" )
    echo "$tag  $zipname  $(unzip -Z1 "$out/$zipname" | grep -vc '/$') files"
done
