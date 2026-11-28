#!/usr/bin/env bash
# Runs the tests under test/src with the pinned compiler (tools/setup.sh first), with and without -D hscriptPos,
# on --interp, on JS under Node and on HashLink, with full DCE and haxelib's extraParams.hxml.
# HashLink is the `hl` on PATH, or the one in $HL. Set HL_C_DIR to also run the C target.
set -euo pipefail
cd "$(dirname "$0")/.."
export HAXE_STD_PATH=.haxe/std
HL=${HL:-$(command -v hl || true)}
[ -n "$HL" ] || { echo "test/run.sh: no HashLink: put hl on PATH or set HL" >&2; exit 1; }
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

for mode in default positions; do
  args=(-cp . -cp test/src -main TestMain -dce full)
  if [ "$mode" = positions ]; then
    args+=(-D hscriptPos)
  fi
  echo "== interp ($mode)"
  timeout 120 .haxe/haxe "${args[@]}" extraParams.hxml --interp
  echo "== js (node, $mode)"
  timeout 120 .haxe/haxe "${args[@]}" extraParams.hxml -js "$out/test.js"
  timeout 120 node "$out/test.js"
  echo "== js (node, $mode, without extraParams.hxml)"
  timeout 120 .haxe/haxe "${args[@]}" -js "$out/test.js"
  timeout 120 node "$out/test.js"
  echo "== hl/jit ($mode)"
  timeout 120 .haxe/haxe "${args[@]}" extraParams.hxml -hl "$out/test.hl"
  timeout 120 "$HL" "$out/test.hl"
  if [ -n "${HL_C_DIR:-}" ]; then
    echo "== hl/c ($mode)"
    mkdir -p "$out/$mode"
    timeout 120 .haxe/haxe "${args[@]}" extraParams.hxml -D no-compilation -hl "$out/$mode/main.c"
    timeout 120 "${CC:-cc}" -I "$HL_C_DIR/src" -I "$out/$mode" "$out/$mode/main.c" \
      -L "$HL_C_DIR" -Wl,-rpath,"$HL_C_DIR" -lhl -lm -o "$out/$mode/test"
    timeout 120 "$out/$mode/test"
  fi
done
