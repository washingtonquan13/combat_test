#!/bin/bash
# GPU=gpu.sh bash body.sh WORK HAIR_DIR res://.../body.scn [Skin0,Body1,Body2,Shirt]     from the project folder
# The body one person's hair stays out of, from that person's own baked meshes. HAIR_DIR is what strips.py wrote; it gets body_shape.res and
# body_goes.res (for hair_guides.gdshader), body_shape.json and hair_shapes.json (capsules for the springs). About a minute.
set -e; H=tools/body_lab/hair/body; W="$1"; S="$2"; mkdir -p "$W"; export OPENBLAS_NUM_THREADS=2 PYTHONUTF8=1; G="${GODOT:-/d/godot_4.4.1_cloth/godot/bin/godot.windows.editor.x86_64.console.exe}"
nice timeout 100 "$G" --headless --path . -s "$H/body_shape.gd" -- dump "$3" "$W" "${4:-Skin0,Body1,Body2,Shirt}" "$H/idle.json" </dev/null 2>&1 | grep "corners\|correction\|SCRIPT"
nice python -I "$H/body_shape.py" "$W"
${GPU:+bash "$GPU"} timeout 60 "$G" --path . --position 1960,40 --resolution 200x100 -s "$H/body_shape.gd" -- pack "$W" "$S" </dev/null 2>&1 | grep "^shape\|^goes\|ERROR: C"
cp "$W/body_shape.json" "$S/"; nice python -I "$H/fit_shapes.py" "$W" "$S"
