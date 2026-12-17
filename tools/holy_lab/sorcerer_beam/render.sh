#!/usr/bin/env bash
# LAB ONLY: one holy fire beam render -> frames, sheet.png and video.mp4 in <out_dir>.
#   tools/holy_lab/sorcerer_beam/render.sh <out_dir> [video flags...]
# Iteration: render.sh <dir> --half
#            render.sh <dir> --half --view=close --from=0.5 --to=2
# Flags go to sorcerer_beam_video.gd (see its header). Prints the wall time.
set -euo pipefail
OUT="$1"; shift
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(cd "$HERE/../../.." && pwd)"
GODOT="${GODOT:-/d/godot_4.4.1_custom/godot/bin/godot.windows.editor.x86_64.console.exe}"
FFMPEG="${FFMPEG:-C:/Users/Quan Washington/AppData/Local/Programs/Python/Python312/Lib/site-packages/imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v7.1.exe}"
rm -rf "$OUT"; mkdir -p "$OUT"
start=$(date +%s)
timeout 580 "$GODOT" --path "$PROJ" --position 1960,40 --resolution 320x180 --fixed-fps 30 \
	res://tools/holy_lab/sorcerer_beam/sorcerer_beam_video.tscn -- "$OUT" "$@" > "$OUT/render.log" 2>&1 \
	|| { echo "render failed, see $OUT/render.log"; tail -5 "$OUT/render.log"; exit 1; }
grep -iE "error|HOLY BEAM VIDEO" "$OUT/render.log" | head -5
# The Siren lab's sheet maker reads the same moments.tsv format.
python -I "$HERE/../../water_lab/siren_orb/make_sheet.py" "$OUT"
first=$(ls "$OUT" | grep -m1 -E '^f[0-9]{4}\.png$' | sed 's/^f0*\([0-9]\)/\1/; s/\.png$//; s/^f//')
"$FFMPEG" -y -loglevel error -framerate 30 -start_number "${first:-0}" -i "$OUT/f%04d.png" \
	-c:v libx264 -pix_fmt yuv420p -crf 18 "$OUT/video.mp4"
echo "done in $(( $(date +%s) - start )) s"
