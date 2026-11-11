#!/usr/bin/env bash
# Runs the tests under test/src with the pinned compiler (tools/setup.sh first), with and without -D hscriptPos,
# on --interp, on JS under Node and on HashLink, with extraParams.hxml (what haxelib passes a consumer).
# HashLink is the `hl` on PATH, or the one in $HL.
set -euo pipefail
cd "$(dirname "$0")/.."
export HAXE_STD_PATH=.haxe/std
HL=${HL:-$(command -v hl || true)}
[ -n "$HL" ] || { echo "test/run.sh: no HashLink: put hl on PATH or set HL" >&2; exit 1; }
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

for pos in "" "-D hscriptPos"; do
  echo "== interp $pos"
  .haxe/haxe -cp . -cp test/src -main TestMain $pos $(cat extraParams.hxml) --interp
  echo "== js (node) $pos"
  .haxe/haxe -cp . -cp test/src -main TestMain $pos $(cat extraParams.hxml) -js "$out/test.js"
  timeout 120 node "$out/test.js"
  echo "== hl $pos"
  .haxe/haxe -cp . -cp test/src -main TestMain $pos $(cat extraParams.hxml) -hl "$out/test.hl"
  timeout 120 "$HL" "$out/test.hl"
done
