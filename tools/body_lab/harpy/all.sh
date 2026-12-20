#!/bin/sh
# build, rest sheet, poses, pose sheets
T="C:/Godot Projects/combat_test/tools/body_lab"; R="C:/Godot Projects/combat_test/reports/body_lab/harpy_leg"
cd "$T" && sh harpy/go.sh | grep -v png
sh harpy/pose.sh --blend "$R/harpy_leg_test.blend"
cd "$R/pose"; S="$T/harpy/sheet.py"
python -X utf8 "$S" ../p1.png 5 stand/h_body.png crouch/h_body.png step/h_body.png grab/h_body.png strike/h_body.png stand/side.png crouch/side.png step/side.png grab/side.png strike/side.png
python -X utf8 "$S" ../p2.png 5 stand/leg.png crouch/leg.png step/leg.png grab/leg.png strike/leg.png stand/back.png crouch/back.png step/back.png grab/back.png strike/back.png
