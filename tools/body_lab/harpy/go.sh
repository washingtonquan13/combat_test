#!/bin/sh
# build, render grey, make the sheet
R="C:/Godot Projects/combat_test/reports/body_lab"; T="C:/Godot Projects/combat_test/tools/body_lab"
python -X utf8 "$T/harpy/make_leg.py" "$R/humans/female.npz" "$R/harpy_leg/harpy.npz" || exit 1
cd "$T/sculpt" && timeout 400 python run_blender.py ../harpy/prev.py --in "$R/harpy_leg/harpy.npz" --out "$R/harpy_leg/prev" "$@" 2>&1 | grep -iE "error|line " 
cd "$R/harpy_leg/prev" && ls
python -X utf8 "$T/harpy/sheet.py" ../s.png 4 front.png side.png q.png back.png foot_q.png foot_side.png foot_top.png foot_under.png
