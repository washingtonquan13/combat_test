# Vitruvian's own eye, in Godot

A port of the eye that comes with the Vitruvian character (CC0), made to look as it does in Blender's Cycles. Everybody made in
the body lab wears it in the game since 2027-01-01 (`docs/systems/unit.md`, "Vitruvian's own eyes"); brobpy's eye stays for any face not fitted to this one.

The shaders live in `systems/unit_system/eye/`. Here is what makes the eye and what shows it in the lab:

- `build_eye.py` makes `eye.json` and the pictures from the Blender file's pieces. Its output is not in git.
- `vitruvian_eye.gd` `make(folder, side, radius)` puts one eye together. `eye_shade.gd` tells it where the face is: again each time the
  lids or the eye move.
- `eye_white` the mirror, `eye_within` the light that goes into the white and out again, `eye_seen` the iris and pupil through the glass,
  `eye_shadow` the shadow the ball casts, `tear` the wet strip along the lids.
- `eye_white_body.gdshaderinc` is the white's own material. Its occlusion node traces rays in Blender; here 24 points round the lids' edge
  stand in for it.
- `eye_look.gdshaderinc` holds all a person may have that Vitruvian does not: iris colour, glow, colour and redness of the white, turn of
  the iris, size and shape of the pupil. Left alone, it is Vitruvian's.

## Known

- What the lids do to the light is left to the renderer, so beside them the white is about three times as light as in Blender. A traced
  lid shadow is in f8200eaa: it took 130 ms each time lids or eyes moved.
- For the face's reflection, `eye_shade.gd` keeps the face's triangles in a tree of boxes. The bake (`godot/new_eyes.gd`) saves that tree with the
  face, and the game refits it with compiled code (`addons/eye_follow`).
- The peach ring beside the iris is fainter than in Blender, and the wet strip does not bend what is behind it.
- Numbers set by hand: `lamp_wide` (Godot does not tell a shader how wide a lamp is), `LOST` in `tear`, `skin`.
- `eye_edge`: where the lids' edge is and how much a point sees past it; for the white (Vitruvian's own darkening) and for `lid_light`.
- `lid_light` (eye_look, 0 to 1, default 0) is OURS, not Vitruvian's: light from all round and from lamps reaches the white and the iris
  only as far as the lids leave room. It stands in for the traced lid shadow. It adds 0.01 ms or less with both eyes 30 cm away.

`lamp_soft`: 0 mirrors a lamp as a sharp disc, as Vitruvian's does; above 0 it is the ordinary soft highlight (GGX) at that roughness. The hero's test uses 0.16.

Ours, off by default: `pupil_colour`, `pupil_glow`, `white_glow`, `iris_pattern` and `pupil_pattern` (pictures multiplied over iris and pupil, each with a strength), `pupil_kind` 1 a dragon's slit, 2 a heart, blended from round by `pupil_kind_blend`. The shapes are Quilez' public ones, solved for how far out they end each way, so the fibres follow them. A glowing pupil needs a `pupil_colour` of its own. `reports/eyes/hero/j_extras.png` shows them.
