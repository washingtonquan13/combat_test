# Vitruvian's own eye, in Godot

A port of the eye that comes with the Vitruvian character (CC0), made to look as it does in Blender's Cycles. Nothing in the game uses it
yet: people there still have the eye described in `docs/guides/vitruvian_body.md`, which stays.

- `build_eye.py` makes `eye.json` and the pictures from the Blender file's pieces. Its output is not in git.
- `vitruvian_eye.gd` `make(folder, side, radius)` puts one eye together. `eye_shade.gd` tells it where the face is: again each time the
  lids or the eye move.
- `eye_white` the mirror, `eye_within` the light that goes into the white and out again, `eye_seen` the iris and pupil through the glass,
  `eye_shadow` the shadow, `tear` the wet strip along the lids, `eye_horizon` and `eye_around` how much of the light the lids leave.
- `eye_look.gdshaderinc` holds all a person may have that Vitruvian does not: iris colour, glow, colour and redness of the white, turn of
  the iris, size and shape of the pupil. Left alone, it is Vitruvian's.

## Known

- Not fit for play yet: working out the lids' shadow anew takes about 130 ms for both eyes, each time lids or eyes move.
- Against Blender: the peach ring beside the iris is fainter; the top of the iris goes black under a high lamp; the last half millimetre
  beside the lids is too light in even light; the wet strip does not bend what is behind it.
- Numbers set by hand: `lamp_wide` (Godot does not tell a shader how wide a lamp is), `LOST` in `tear`, `DEEP` in `eye_around`, `skin`.
