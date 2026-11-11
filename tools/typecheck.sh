#!/usr/bin/env bash
# Types every module of the library with the pinned compiler (tools/setup.sh first) on the three targets its
# consumers build for, with and without -D hscriptPos. Modules that need what a build may lack are typed only
# where they can be: hscript.Live and hscript.LiveClass need -D hscriptPos (they #error without it);
# hscript.JsInterp is JS only, hscript.Colorizer JS with -D hscriptPos only.
set -euo pipefail
cd "$(dirname "$0")/.."
export HAXE_STD_PATH=.haxe/std
for pos in "" "-D hscriptPos"; do
  for t in "--interp" "-hl /dev/null" "-js /dev/null"; do
    case "$t,$pos" in
      "-js /dev/null,-D hscriptPos") skip="" ;;
      "-js /dev/null,") skip="'hscript.Colorizer','hscript.Live','hscript.LiveClass'" ;;
      *",-D hscriptPos") skip="'hscript.JsInterp','hscript.Colorizer'" ;;
      *) skip="'hscript.JsInterp','hscript.Colorizer','hscript.Live','hscript.LiveClass'" ;;
    esac
    echo "== $t $pos"
    # shellcheck disable=SC2086
    .haxe/haxe -cp . $pos --macro "include('hscript', true, [$skip])" --no-output $t
  done
done
