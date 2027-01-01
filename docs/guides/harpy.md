# The harpy: our first creature

Part of [Making characters](README.md). Paths are from `reports/body_lab/` unless they start with `tools/` or `systems/`. She is the game's harpy since 2026-12-26 (`data/characters/harpy.tres`). Into the game: `tools/body_lab/godot/bake_harpy.gd` (`-- --only=body` or `wings`) bakes her body and wings, `make_harpy_clips.gd` her stand and walk. The baked files stay out of git; without them the game shows the old model.

The one to use is `harpy_body/versions/slim` (since 2026-12-29; the slim body type, otherwise the same as `versions/unfitted` before it): rust feathers, vampire fangs, long bird legs, clawed hands, long pointed ears, wings. `versions/chosen` is a second body, kept as a fallback.

## What she is made of

| Part | Made from | Where |
|---|---|---|
| Torso, thighs, upper arms | Our plain female body ([Vitruvian body](vitruvian_body.md)) | `harpy_body/plain.py` |
| Head, eyes, mouth, face shapes | Her own scan, same steps as the other people; without ears, fangs and eyes of a harpy she is the seventh of them (`vitruvian_w7`) | `heads/head7` |
| Ears | The shared head mesh, drawn out to a point | `cast/harpy/ears/point.py` |
| Teeth | Vitruvian's own teeth, unbent, with its fantasy fangs at 1.9 | `heads/teeth_pass/harpy.py` |
| Hair | Traced from its own generated model | `cast/hair/h7/` |
| Forearms, scaled hands, talons | Fitted to a generated upper body | `harpy_upper/` |
| Shins and bird feet | Taken from her first generated model, joined under the thigh feathers | `harpy_body/coat_shape.py` |
| Feathers on the body | About 4,100 cards, their pictures grown from curves like hair | `harpy_body/coat_groom.py`, `coat_build.py` |
| Wings | A generated wing, cut into single feathers, on our bones | `wings/sculpt/` |

## What we learned about creatures
1. **Shape creature parts from a generated sculpt, and fit our bones to it.** Wings built piece by piece in code looked mechanical.
2. **The torso can stay our plain body.** Fitting it to the sculpt narrowed her by about 6 cm and she looked better without.
3. **Keep the head a separate pass**, with the same steps as every other head. Then she gets speech, blinking and expressions for free.
4. **A join should disappear.** Lumps at the wing roots were rejected twice. The wing now lies on her back, with small feathers over the edge.
5. **Give a creature its own stance.** On a human idle she was a person in a costume.

## Build it again

Run from `reports/body_lab/`. A full rebuild has not been run as one script; these are the single steps.

1. **Skin and feathers:** `bash harpy_body/coat.sh 123` bakes the skin pictures (1 torso, 2 arms, 3 legs), then lays the feathers. Name only the pictures that changed; with none it redoes just the feathers. Torso and arms together take about five minutes.
2. **Her version:** `LOGS=DIR python harpy_body/variant.py NAME plain concept` writes `harpy_body/versions/NAME/{coat,build}`: own body, longer legs, rust colour, feet planned again for idle and walk. `DIR` holds `clog_idle.json` and `clog_walk.json`, the recorded clips. The neckline is closed at the end.
3. **Mouth and fangs:** `python -I heads/teeth_pass/harpy.py OLD_STAGE NEW_STAGE build_plainteeth/model.glb Fantasy_VampireTeeth.npz OUT.glb`; steps in `heads/teeth_pass/README.md`. `FANGS` is their length.
4. **Arms clear of the hips:** `coat/arms.json` = `{"idle": 7.0, "walk": 4.0}`, degrees outward.
5. **Wings**, from `wings/sculpt`: `AWAY=.010,.016,0 LIFT=0.10175 BACK=<version>/shape.npz TINT=<version>/tint.npz WOUT=<version>/wings.glb python build.py`. `BACK` is the back they lie on, `LIFT` how much taller than our body she stands.

6. **Soft areas:** `python -I ../../tools/body_lab/rig/soft.py V/shape.npz humans/female_rig.npz - V/coat/model.json V/coat/model.glb V/build/model.glb`, with `V` her version's folder.

7. **Another body type:** `harpy_body/reshape.py FROM TO SHAPE` moves a finished version to a shape from `bodyshape/settings/`, then `bodyshape/neckline.py`, step 6 and step 5 again.
8. **Hair:** the thin-card styles everybody wears, fitted to her own head and ears. Skin colours work on her too.

Check the wings against her back with the same settings they were built with (step 5). Without them the check reports 13 to 15 mm of overlap that is not there.

If the head is rebuilt, the ears must be drawn out again: `ears/point.py` with `44 .62 .5 .6`.

### Skin where two pictures meet
Head, torso and arms each have their own picture. In `coat_build.py`, colour and shine are led to one value over 40 mm: to the head's at the neck, to the middle between both at the shoulders. Torso and arms carry the same skin relief and shine as other people's; without them the bare skin looked flat beside the face.

### Wings
- 23 bones a side, 9 groups of feathers with two bones each; neighbouring groups are blended. Span 2.09 m.
- `beat.py`: five strokes that differ, hard on the way down, the wrist folding first on the way up. `build.py`: fold and join.
- **After any change to their movement** run `bash wings/sculpt/dump.sh`. It must report 0 mm into her body in every pose. Attacks and other clips are not covered yet.

### Eyes
Vitruvian's own eye, as on everybody, with settings: an amber iris on black. The iris colours are in `cast/harpy/stage/eye.json`; her black whites, the strength of the iris and how it takes the glow are `OWN` in `tools/body_lab/godot/new_eyes.gd`. Her fit, with the teeth and fangs, is in `heads/eye_unit/harpy`.

`glow` makes the irises give off light. What each value does stands in [`eye_glow.gd`](../../systems/unit_system/eye_glow.gd):

| She is | The eyes |
|---|---|
| idle | swell, hold, fade, then rest 1 to 3 seconds |
| talking or negotiating | the same with shorter rests |
| fighting | one swell after another |
| using an ability that is no attack | held bright |
| down or dead | dark |

This is a tribute to the flickering demon sprites of classic Shin Megami Tensei. The glow swells and is held; it never flashes. It has the colour of the iris. Any Vitruvian person can have it: put `glow` in their `eye.json` and bake them.

### Snarl
In a fight she bares her teeth: `snarl` in [`face_driver.gd`](../../systems/unit_system/face_driver.gd), worn from `fight_expression`, which `bake_harpy.gd` sets. It comes and goes with the fight, and gives way to talk and to anything a scene asks of her face.

### Idle
`cast/harpy/stance.gd`: a crouch with the left foot forward and claws up. The head hangs still in the air, then turns in quick flicks.

## Look at it
- Stills: `bash cast/harpy/look.sh OUTDIR --show=stance --still=ANGLE,ANGLE --size=METRES --high=METRES --wingpose=fold:0.8`
- Film: `LOOK=--look bash cast/harpy/film.sh OUTDIR --show=stance|walk|wings --turn=ANGLE`
- `--dark=0.12 --bloom --glow --long=510` shows the eyes: idle, talking, fighting, using a power.

These scripts still use a graphics queue script in a temporary folder.

## Open
- The walk is still human. It should start from the crouch.
- Feathers are greyer at the knees and ragged on the back; a talon comes near the other leg in the walk.
- For the game: a walk of her own (hers is still the people's), attack clips, wing contact in fights. Not yet watched: flying forward and landing.
