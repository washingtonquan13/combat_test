# The Vitruvian body, and what we changed

Part of [Making characters](README.md). Paths are from `reports/body_lab/` unless they start with `tools/`.

**Source:** the bare mesh of [CharMorph-Vitruvian](https://github.com/Upliner/CharMorph-Vitruvian) (CC0), kept in `vitruvian_src/`. We took its skin mesh, its named body shapes and its face shapes, and built the rest on top. The source files are never edited.

**Two bases.** `tools/body_lab/base/make_humans.py` writes `humans/male.npz` (1.80 m) and `humans/female.npz` (1.68 m): the same points and faces, neutral, soles on the floor.

**Axes.** Build files: metres, z up, front = -y. Model files (`.glb`): y up, front = +z, the person's left = +x.

**Skin pictures** (tiles): 0 head, 1 torso, 2 arms and hands, 3 legs and feet, 7 mouth, 8 eyelids.

## What we changed

| Change | Why | Where |
|---|---|---|
| Our own skeleton, on Godot's humanoid names | The game's clips and equipment fit everyone | `tools/body_lab/rig/make_rig.py`, `skin.py` |
| Correction shapes for shoulders and hips | Bones alone pinch a raised arm or thigh | `tools/body_lab/rig/fixes.py`, `flesh.py` |
| Body shape sliders | The library has no bust or seat control that did what we needed | `bodyshape/shape.py` |
| Longer arms, elbow joint moved | Arms were 38% of height, a real person's are 42 to 44%; the elbow bent 3 to 4 cm too high | `bodyshape/limbs.py` |
| Trunk stood upright at rest | The sculpt leans back 3.3 degrees (men) and 2.6 (women), and every clip inherited it | `UPRIGHT` in `tools/body_lab/godot/make_glb.py` |
| Men's heads 6% smaller | The scans came out 3 to 6% larger than real heads (ANSUR II survey); the women's were right | `bodyshape/head_size.py` |
| Neckline shares its points | Thin gaps showed between head and body | `bodyshape/neckline.py`, `heads/scripts/subd.py` |
| Finer skin on head, torso and arms | Smooth outlines close up | `heads/scripts/subd.py` |
| Body skin eased to the face's colour | The face comes from a scan, the body from the library | `man_tone.py`, `tone_woman.py` |
| Finer face skin: pores and creases a little darker and duller, faint variation in blood and pigment | The colour pictures were smooth as plastic close up | `heads/skin_detail/all.sh` |
| Ears that glow with the light behind the head | Thin skin lets light through | `heads/thin_pass/thin.py`, `tools/body_lab/godot/skin.gdshader` |
| Creases that come and go with an expression | A scowl or smile on smooth skin looks like a mask | `heads/wrinkles/draw.py`, `FaceDriver.CREASES` |

### Shape sliders
`python -I bodyshape/shape.py female|male SETTINGS.json OUT.npz`

- **Library sliders** (about -1 to 1) are Vitruvian's own shapes: `waist`, `hips`, `ribs`, `shoulders`, `muscle`, `heavy`, `lean`, `glutes`, `thighs`, `biceps` and so on (`LIB` in the script).
- **Our sliders** are centimetres and have limits (`LIMIT`): `seat_depth`, `seat_height`, `under_seat`, `back_thigh`, `outer_thigh`, `lower_back`, `belly`, `bust`, `upper_arm`, `forearm`.
- An unknown slider or a value past its limit stops the script.
- Head, neck and feet never move. Hands only go along with the arm.
- Shapes that move joints are left out, apart from arm length, which moves skin and joints together.

Settings in use: `bodyshape/settings/{f,m}_{slim,regular,athletic}.json`. `bodyshape/types3.py` finds their numbers. The aim is the proportion of stylised game heroes, not of tape measurements: a woman's shoulder joints stand 27 to 31 cm apart at 168 cm tall, slim to athletic. Average real shoulders looked broad on her. `shoulder_in` moves the shoulder joints inward with the skin; `limbs.py` settles the arm that follows.

`bash bodyshape/trial.sh NAME SETTINGS.json`, from the project root (`SEX=male` for a man), makes the body and cuts shirt, trousers and boots to it. A person can then use the shape by name.

### The same face in another body type
A person on another shape is a build of its own, `cast/FACE_TYPE` (`m1_slim`). From the project root:

1. `bash reports/body_lab/cast/scripts/builds.sh [FACE_TYPE ...]` builds them (all 14 in about 15 minutes).
2. `bake_person.gd -- --id=m1_slim --face=m1` bakes the body. The pictures of the face stay the face's, and no hair is baked in.
3. Hair: `body.sh`, `fit.py` and `bake_hair.tscn` as for any person (see "Hair of single thin cards"), with `m1_slim` as the wearer.
4. `bash reports/body_lab/clothes/outfit_type.sh m1_slim` fits the outfit, then `bake_outfit.gd -- --id=m1_slim`.
5. A `CharacterPreset` in `data/characters/body_types/`, named in the other two's `other_physiques`.

Check that the head is the same: only points of the neck below the collar may move (up to 11 mm, to meet the shoulders).

### Joint corrections
`fixes.py` poses the limb in a set of directions, lets the flesh settle round the bones, and keeps the difference as a shape. In between, the shapes mix by how near the limb points to each direction; at rest they add nothing. They belong to one body shape: after a change of shape they are worked out again.

### Soft areas
Chest, belly, seat and outer thighs arrive a little after the body and settle. One setup for everybody, men and women; only the degree differs (2026-12-27).

- **Where:** painted once, from what the library's own sliders move (`AREAS` in [`rig/soft.py`](../../tools/body_lab/rig/soft.py)). Every body has the same points in the same order, so it fits all of them.
- **How much:** by one rule from the finished shape: how far the area stands out from the flat of its own edge, less what bone and muscle alone give, less again for `muscle` and `tone`. A `soft.json` in the person's `stage` changes one person: `{"amount": 1.2, "Belly": 0.5}`.
- **How:** each area has twins of the bones it hangs on, and its share of their weights. The game shifts only the twins, so a still body is the same as without them, in every pose. A point then follows up to eight bones; with four, the soft shares came out uneven.
- **Clothes** take the share of the skin under them (`soft.py` runs over `model.glb`, `worn.glb` and the outfit pieces), so cloth and skin stay together.
- **Spring:** [`soft_body.gd`](../../systems/unit_system/soft_body.gd). 3.4 to 4.2 swings a second: at about 2 to 3 it ran in time with the steps and never settled. The most any area moves is 3 cm times its amount; Naomi's chest moves about 1.2 cm at a walk.
- `shape_person.sh` runs `soft.py` at its end. For new numbers only, run `soft.py` over the finished files again (it first takes its own work out) and bake; nothing else needs rebuilding.

### The neckline
Head and body are one mesh until they are saved as two files. **Whatever is done to one side of that line must be done to the other**, or they are no longer the same line.

- The head's skin was made finer with the torso attached, then joined to the body that had not been made finer. The head had up to twice the points there, and gaps showed between.
- `subd.py` no longer adds points where two skin pictures meet. New heads need nothing more.
- For heads made before 2026-12-25, `neckline.py` gives the body the head's own points. It runs at the end of the shared build and leaves the head alone, so its hair and expressions stay as they were.
- Joint corrections fade out within 45 mm of the line, because the head file has none.
- Check: `python harpy_body/neck_all.py cast/ID/build/model.glb` must report 0 points without a partner.

### Head size
`head_size.py STAGE 0.94` scales about the head joint and fades out over 6 cm of neck. Eyes, teeth, brows, face shapes and hair scale too. It runs late in the build, so hair made on an already smaller head must not be scaled again; `shape_person.sh` handles the `_v2` hairstyles. Look at the hair after every rebuild of a man.

## Lessons
- **Open mouths show the lower teeth, as Vitruvian's own do.** Until 2026-12-26 our recipes for open jaw, "aa" and "O" also raised the lower lip (`Lips_Dn_Raised`, `Lips_Push_Up`), and the lip pass set the lower teeth 5 mm too low for a textbook bite. The teeth are Vitruvian's own set, put in whole and never bent by the face fit; only the lining stretches. Compare any new face shape with the default head first.
- **Posture is fixed at its source**, in the skeleton's rest or in the clip, never by a correction while the game runs.
- **Clips are finished on this skeleton**, with every bone used, hands included. Mixamo's hands are stiff.
- **Do not rest the collarbones "as made".** It was tried and the shoulders drooped.
- **Measure the baked `body.scn`**, not only the working file. An old picture in a hair folder once kept overriding newer work.

### Finer skin
- It is made from each face's own bump picture. The average colour stays exactly the same.
- Dark skin takes it at full strength. Light skin takes half, with most of the large creases left out: at full strength they read as old age.
- It always starts from the originals in `heads/skin_detail/before/`, so running it twice does not apply it twice. A new skin or shine picture has to be put there first.

### Expression creases
- `heads/wrinkles/squeeze.py` measures where each face shape squeezes the skin and which way a crease would run there. `draw.py` draws the creases along that, in one picture for every head.
- Each person's four strengths (forehead, scowl, eyes, smile) are `wrinkles` in the stage's `skin.json`. Smile folds age a face soonest: the women and Kenji have about half of the hero's. Scowls bear nearly all of it.

### Two smiles
- ARKit has one smile, and at the strength a conversation wants it parts the lips just enough to show a dipping sliver of teeth. Our heads have two of their own: `smileClosed` (lips shut) and `smileOpen` (teeth), each with a left and a right.
- Both are recipes over Vitruvian's own mouth shapes, in `heads/arkit_pass/recipes.py`. The big one is let down where the lip would rise above the gum.
- `heads/smile_pass/add.sh ID HEADFOLDER` adds them to a finished head and changes nothing else.
- The hero's and Tomas's rows of teeth sat to one side of the face; `teeth.py` centres them between nose, eyes and chin.

### Eyes

Vitruvian's own eye, in place of the one we bought (2027-01-01; in the game on all seven people and the harpy).
- The eye itself: `tools/body_lab/eye/README.md`. Its shaders and what runs it in the game: `systems/unit_system/eye/`.
- Lids, lashes, tear corner, teeth and every face shape are fitted to it per person in `reports/body_lab/heads/eye_unit/ID/`.
- `bake_person.gd` puts that on whoever has such a folder (`godot/new_eyes.gd`) and leaves the rest as they were. Bake the face's own body first, then its other body types with `--face=ID`.

### Beards

Owner: `tools/body_lab/beard/`. `bake_beards.tscn` puts its results into the game (docs/systems/unit.md, Beards and stubble): run it in a window, not headless. Stubble worn by itself is its own picture (`groom.py ... only_stubble=1`), since the one under a beard is too faint alone.

A generated model of a bearded face is only the guide, because its own hairs are 0.4 to 0.7 mm wide and a real one is about 0.1 mm. `take.py` and `read.py` turn it into maps (where, how high, which way), `field.py` turns a head into pictures, `groom.py` grows single hairs from the maps and paints the stubble under them from the same map of density, and `groom.gdshader` draws them. A hair is kept as a place in the face picture and a height over the skin, so any beard fits any head that shares those coordinates and moves with its face shapes.

- `grooms.json` holds the settings for each hair type. Judge a type against its own concept. Coily hair stays dense, matte and tightly coiled: no long combed locks, no straight strays, no gloss.
- Beards do not connect to the sideburns: `burn_top` and `burn_fade` end them beside the ear.
- Hairs share locks (`lock_*`), or the beard reads as an even carpet.
- `least_pixels` is 0.4. Wider hairs shimmer more; thinner gains nothing at 4x MSAA.
- Cost on the development PC at 1920x1080, shadow included: 0.6 to 2.1 ms at 0.6 m, about 0.1 ms or less from 4 m.

### Hair of single thin cards
In the game since 2026-12-28 as `HairStyle` (docs/systems/unit.md), so that any style fits any of the heads. It replaces the hair sheets. Eight styles: twists, swept back, waves, box braids, bob, short layers, long waves and shaved; each person's own groom and settings are described in `reports/body_lab/cast/hair/single/ID/README.md`.
- `tools/body_lab/hair/strips.py STRANDS.npz FROM_STAGE TO_STAGE OUT_DIR` turns a groom (made on the FROM head) into a thin card for each hair and carries it to the TO head by the skin's shared layout. Hairline, ears and nape are thinned out on the FROM head, so all heads get the same hair. No painted scalp is needed under it.
- `tools/body_lab/hair/twists.py LINES.npz SCALP.npz HEAD_STAGE OUT.npz` grooms two-strand twists for it, along lines traced from the generated model: short coily hairs lying round two strands, loose frizz, hair combed from the parting to each root, and short hair for the scalp and the fade. Short coily hair must point every way: lying alike, neighbours light up together as grey smudges. Every hair keeps its place on its twist and follows that twist's own guide, so a twist swings as one cord.
- `tools/body_lab/skin/bare_scalp.py HEAD_STAGE SCALP.npz SIZE OUT.png` takes painted hair off a skin sheet: the scalp gets the colour of the bare skin round it and the forehead's fine grain. A head that wears hair of single cards needs this, or the old paint shows between the hairs.
- `tools/body_lab/hair/body/body.sh WORK OUT_DIR BODY.scn` then makes what the hair stays out of, from that person's own skin and shirt. Run it again for other clothes.
- `hair_strips.gdshader` draws it; fewer and wider hairs are drawn from afar. Those shorter lists must be stored in four bytes a number: for a mesh without points Godot 4.4 writes two and reads four, so `bake_hair.gd` puts them right (`_put_lists_right`; without it hair is scrambled as soon as one zooms out). Short and loose hairs lie on open skin and are drawn by `hair_soft.gdshader`, see-through: each only as strong as it covers a pixel, or it would stand there as a black speck. With light scattering in the skin the engine keeps one depth a pixel after the solid things are drawn, so this shader also smooths its own edges and looks at the pixels beside it before it counts as hidden. A shaved fade is made as clippers make it: as many hairs, ever shorter. How it moves: `docs/systems/wind.md`.
- Measured for one head at 1080p on an RX 5700 XT in a 10 m/s wind: about 3.2 ms at 1 m, 0.95 at 2.5 m, 0.33 at 6 m (the sheets: 1.56, 0.73, 0.26). The twists: about 5.6 and 2.1 at 1 and 2.5 m (measured on a busy PC; to be measured again).
- `pack.py STRIPS_DIR CARDS_DIR` writes every hair and every place along it once, in a picture; the mesh holds only the order of its corners, and the shader (`hair_cards*.gdshader`, the same code with PACKED) builds the ribbons. About 350 MB become 40 to 60, and look the same.
- `fit.py CARDS_DIR STRIPS_DIR FROM_STAGE TO_STAGE BODY_DIR X.bin` makes the small volume that moves a packed style onto another head, about 10 seconds. It is within 0.6 mm of carrying every hair by itself where hair meets skin. BODY_DIR is what `body.sh` wrote for the wearer.
- `bake_hair.tscn` puts all of it into `assets/characters/hair/` (not in git). `looks.json` has each person's hair colour and each cut's shine and springs.

### The same hair in few triangles (2027-01-01)
The two-strand twists are worn from `twists_cards`: 37,412 triangles instead of the 3,188,802 in `twists`, which is kept as what it is made from (`folder` in `data/characters/hair/twists.tres` says which): a tube for each twist, three fins through it with its loose hairs, and one shell over the skin with all the short hair. The pictures on them are drawn from the single hairs themselves, and light, colour, fits and movement are the old ones. For hair in cords only (twists, braids); loose hair needs another way to make cards.
- `bake_picture_cards.gd -- dump STYLE_FOLDER WHO DIR`, `picture_cards.py DIR HEAD_STAGE CARDS_DIR`, `bake_picture_cards.gd -- bake CARDS_DIR STYLE_FOLDER NEW_FOLDER` (both Godot steps `--headless -s`). It starts from the baked `cut.res`; the groom's own files are not needed.
- `hair_pictured*.gdshader` (`hair_strips.gdshaderinc` with PICTURED) draws it. A picture holds only the middle way of curly neighbours, so the shine is spread there (`spread`), or each twist shows one bright line down its length. Every corner knows how far it is from its twist's middle, so that a bent twist stays round.
- Box braids are worn the same way since 2027-01-01: 41,770 triangles instead of 4.49 million. `tools/body_lab/hair/woven.py` finds where the weave of each braid stands and lays a tube along it that follows its lobes, so the weave stays in the outline.
- Loose hair goes another way, `locks.py`: neighbouring hairs are gathered into locks on flat cards, drawn by `hair_locks.gdshader`. The hairs of a lock thin out one by one towards its end, and the last half of each lock is drawn once more, see-through, by `hair_locks_tips.gdshader`; without that the ends look cut. First worn: the short layers (Thea, the harpy), 66,078 triangles instead of 2.51 million, built with `loose=1 turn=17 gap=60`. The bob (Yuna): 70,814 instead of 3.01 million, `loose=1 dark=0.03 few=0.8 light=3 turn=17 gap=60`.
- Swept back (Kenji): 73,179 instead of 2.53 million, `loose=1 cap=75 lone=9 locks=1600 turn=21 gap=65 singles=[[[40,-5,-8],[120,34,12.5]],[[-120,-10,-14],[-40,34,24]]] spots=[[-30,130,-69,20,1],[-38,8,-87,30,1]]`. Waves (Tomas): 72,058 instead of 3.47 million, `loose=1 locks=1800 cap=60 turn=20 gap=60 roots=0 ends_lone=0.4 shadow_round=1 shadow_out=0.045 singles=[[[60,-5,-12],[110,44,22]],[[-110,-5,-15],[-60,47,20]]] each=3 spots=[[0,128,-60,45,1],[45,115,-30,40,1]]`. `spots` has since also lifted the shell a little at those places, so a rebuild of these two comes out slightly different there.
- Long waves (Ines): 94,675 instead of 3.89 million, `loose=1 locks=1850 turn=20 gap=70 light=3 roots=0 ends_lone=0.4 shadow_round=1 shadow_out=0.045 edge=[145,184,5,35,2.0] each=3 spots=[[25,115,66,30,0],[20,138,30,40,0],[-38,85,-90,36,1]] trim=[["inner",229,0.18,1]]`. `edge` keeps the outermost hairs along a stretch of the hairline single (angle from and to, height from and to, depth in degrees); `trim` cuts one card narrower, here one that drew a stray hair across the forehead, and its number holds only for exactly these settings.
- All seven styles together: 455,986 triangles instead of 23.1 million. The old folders are kept: the new ones are made from them.
- What the settings are for: `singles` keeps the hairs in a box as single ones (sideburns; in a lock they end as a solid hook), `spots` closes bare places, `ends_lone` how much light the see-through ends let through (in light hair too much of it makes pale blotches), `shadow_round` and `shadow_out` look for shadow straight out of the head (a lock's own outside may point into the hair, and it turns black). Close from the side the ends are stringier than the old single hairs; accepted 2027-01-01.

## Open
- Head size should become a slider applied first, before face shapes, hair and collars. Parked.
- The men show two short dark slits at the front of the shirt collar, where skin under the shirt is left out too close to its edge.
