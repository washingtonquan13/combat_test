#!/usr/bin/env bash
# LAB ONLY: Water Blade renders into <out_dir> (reports/water_blade/<run>).
#   tools/water_lab/blade/render.sh stills <out_dir>
#   tools/water_lab/blade/render.sh video  <out_dir>
# stills -> <ms>_game.png, <ms>_close.png, strip_<phase>.png, sheet.png
# video  -> f####.png (close camera, 1280x720, 30 fps), sheet.png, video.mp4
set -euo pipefail
MODE="$1"; OUT="$2"; shift 2
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(cd "$HERE/../../.." && pwd)"
FFMPEG="${FFMPEG:-C:/Users/Quan Washington/AppData/Local/Programs/Python/Python312/Lib/site-packages/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe}"
GODOT="${GODOT:-/d/godot_4.4.1_custom/godot/bin/godot.windows.editor.x86_64.console.exe}"
rm -rf "$OUT"; mkdir -p "$OUT"
start=$(date +%s)
timeout 420 "$GODOT" --path "$PROJ" --position 1960,40 --resolution 320x180 --fixed-fps 30 \
	"res://tools/water_lab/blade/blade_$MODE.tscn" -- "$OUT" "$@" > "$OUT/render.log" 2>&1 \
	|| { echo "render failed, see $OUT/render.log"; tail -5 "$OUT/render.log"; exit 1; }
grep -iE "error|BLADE" "$OUT/render.log" | head -30 || true
python -I "$HERE/make_sheet.py" "$OUT"
if [ "$MODE" = video ]; then
	"$FFMPEG" -y -loglevel error -framerate 30 -i "$OUT/f%04d.png" \
		-c:v libx264 -pix_fmt yuv420p -crf 18 "$OUT/video.mp4"
fi
echo "done in $(( $(date +%s) - start )) s"
