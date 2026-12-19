#!/usr/bin/env bash
# LAB ONLY: water spells over the real Water surface, into <out_dir>
# (reports/water_unified/<run>).  tools/water_lab/unified/render.sh <out_dir>
# [--puddle: puddle_ab.gd, the Water surface vs the old VFX puddle]
set -euo pipefail
OUT="$1"; shift
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(cd "$HERE/../../.." && pwd)"
GODOT="${GODOT:-/d/godot_4.4.1_custom/godot/bin/godot.windows.editor.x86_64.console.exe}"
rm -rf "$OUT"; mkdir -p "$OUT"
SCENE=unified_stills
if [ "${1:-}" = --puddle ]; then SCENE=puddle_ab; shift; fi
timeout 300 "$GODOT" --path "$PROJ" --position 1960,40 --resolution 320x180 --fixed-fps 30 \
	"res://tools/water_lab/unified/$SCENE.tscn" -- "$OUT" "$@" > "$OUT/render.log" 2>&1 \
	|| { echo "render failed, see $OUT/render.log"; tail -5 "$OUT/render.log"; exit 1; }
grep -iE "error|WATER UNIFIED|PUDDLE AB" "$OUT/render.log" | head -30 || true
[ "$SCENE" = puddle_ab ] || python -I "$HERE/make_sheet.py" "$OUT"
