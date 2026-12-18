#!/usr/bin/env bash
# LAB ONLY: Water Blade stills into <out_dir> (reports/water_blade/<run>).
#   tools/water_lab/blade/render.sh <out_dir>
# -> <ms>_game.png, <ms>_close.png, strip_<phase>.png, sheet.png
set -euo pipefail
OUT="$1"; shift
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(cd "$HERE/../../.." && pwd)"
GODOT="${GODOT:-/d/godot_4.4.1_custom/godot/bin/godot.windows.editor.x86_64.console.exe}"
rm -rf "$OUT"; mkdir -p "$OUT"
start=$(date +%s)
timeout 300 "$GODOT" --path "$PROJ" --position 1960,40 --resolution 320x180 --fixed-fps 30 \
	"res://tools/water_lab/blade/blade_stills.tscn" -- "$OUT" "$@" > "$OUT/render.log" 2>&1 \
	|| { echo "render failed, see $OUT/render.log"; tail -5 "$OUT/render.log"; exit 1; }
grep -iE "error|BLADE" "$OUT/render.log" | head -30 || true
python -I "$HERE/make_sheet.py" "$OUT"
echo "done in $(( $(date +%s) - start )) s"
