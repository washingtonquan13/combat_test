#!/usr/bin/env bash
# LAB ONLY: water orb renders into <out_dir> (reports/water_orb/<run> by convention).
#   tools/water_lab/water_orb/render.sh stills <out_dir>
#   tools/water_lab/water_orb/render.sh video  <out_dir> [--half] [--close] [--casts=N]
# stills -> <ms>_game.png, <ms>_close.png, sheet.png
# video  -> f####.png, sheet.png, video.mp4
set -euo pipefail
MODE="$1"; OUT="$2"; shift 2
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(cd "$HERE/../../.." && pwd)"
GODOT="${GODOT:-/d/godot_4.4.1_custom/godot/bin/godot.windows.editor.x86_64.console.exe}"
FFMPEG="${FFMPEG:-C:/Users/Quan Washington/AppData/Local/Programs/Python/Python312/Lib/site-packages/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe}"
rm -rf "$OUT"; mkdir -p "$OUT"
start=$(date +%s)
timeout 300 "$GODOT" --path "$PROJ" --position 1960,40 --resolution 320x180 --fixed-fps 30 \
	"res://tools/water_lab/water_orb/water_orb_$MODE.tscn" -- "$OUT" "$@" > "$OUT/render.log" 2>&1 \
	|| { echo "render failed, see $OUT/render.log"; tail -5 "$OUT/render.log"; exit 1; }
grep -iE "error|WATER ORB" "$OUT/render.log" | head -20 || true
python -I "$HERE/../water_bolt/make_sheet.py" "$OUT"
if [ "$MODE" = video ]; then
	"$FFMPEG" -y -loglevel error -framerate 30 -i "$OUT/f%04d.png" \
		-c:v libx264 -pix_fmt yuv420p -crf 18 "$OUT/video.mp4"
fi
echo "done in $(( $(date +%s) - start )) s"
