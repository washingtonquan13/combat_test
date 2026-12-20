#!/bin/sh
# bend test: pose, render grey, one sheet
R="C:/Godot Projects/combat_test/reports/body_lab"; T="C:/Godot Projects/combat_test/tools/body_lab"
cd "$T/sculpt" && timeout 550 python run_blender.py ../harpy/pose_leg.py --woman "$R/humans/female.npz" --harpy "$R/harpy_leg/harpy.npz" --out "$R/harpy_leg/pose" "$@" 2>&1 | grep -iE "error|line |\[pose"
