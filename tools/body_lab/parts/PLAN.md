# Demonoid parts — plan

## What a part is
A part is a separate layer on top of a base human. The base mesh is never changed. A part is a recipe script
(`parts/harpy_legs.py`) that writes `reports/body_lab/parts/{body}_{part}.npz`, holding: the ring (a closed loop of base
vertex numbers per side where it joins the body), the base vertices it drops, its new vertices, its quads (numbers below
`base_n` are base vertices, the rest are its own), cage weights over named bones, new bones and moved bone heads, UVs in
tile 10, and a claw flag per face. `parts/assemble.py` `get(body, parts)` lays parts on the base and returns a rig shaped
like `rig/build.py`'s. With no parts it returns today's body, unchanged.

## Skeleton rule
All 52 humanoid bones keep their names, so Godot retargeting and every animation still work. A part may move a bone's
head (harpy: Foot starts at the raised bird heel and runs to the toe pad; Toes starts amid the three front toe roots) and
keeps the human bind directions. New bones are appended after the 72, with the Left/Right prefix: In1–3, Mid1–4, Out1–4,
Back1–3 per leg, the last of each being the claw. Front toes hang from Toes, the back toe from Foot.

## Seam weight rule
Kept base vertices keep their weights exactly, and none may weigh on a bone the part moved (asserted). New skin in the
first 12 cm below the ring takes weights from the closest point of the full base surface, the dropped skin included,
then eases into the cage weights. A few smoothing rounds on new skin only, then the usual trim to 4 weights. Correction
shapes carry over through the kept map; new vertices get none.

## Skin plan (later)
- A creature-amount mask painted in 3D, starting mid-thigh, well away from the ring, so the change of skin never lines up
  with the mesh seam.
- Variant sheets per creature (harpy grey, harpy dark, ...), picked like skin tones.
- Part UVs live in tile 10 and up (the body uses 0–4, 7, 8).
- Claws are their own glossy surface (the claw flag), not painted skin.
- An SSS sheet for the part, so thin toe webbing and shins scatter like the body does.

## Concept-B harpy (all four parts, first textured pass)
Target: `reports/body_lab/parts/concepts/harpy_concept_b.webp`. Parts, applied in this order (`PARTSET` in
`paint_parts.py`):
- `harpy_legs` — the raptor leg (above). UVs by `cards.box_uv` in tile 10 at 4096 (one chart per face group).
- `harpy_hands` — reshapes her own hand into a raptor talon-hand (longer, thinner, knobbly fingers fanned out, splayed thumb, a cuff at each claw root); Tripo hand was a shape reference only. Runs before `harpy_arms`, which builds on `harpy_hands.shaped`.
- `harpy_arms` — curved talon cones on the last finger bones (tile 12, claw flag, grey-horn root to black tip) and forearm body-feather cards. The last row is a full, flat cuff whose tips reach 3-5 cm onto the back of the hand, so feathers cover the skin-to-scale seam.
- `harpy_thighs` — body-feather cards from the hip to the knee. The last row hangs past `SEAM` with staggered tips, over the knee's skin-to-scute seam. No bottoms: a feather coat covers the hips, seat and crotch. Its top edge (`waist_edge`) dips under the navel, rises over the hip bones and runs down to a point at the spine, with sparse down a few cm above it. The tile 1 skin under it is painted brown along the same edge. The display scene cuts the shorts off at `BRIEFS_Z` 1.09; the top stays.
- Tile 2 paint: transverse scute plates along the finger tops and back of the hand; scales start at the wrist joint and darken into the feathers.
- `harpy_wings` — Wing1–3 bones per side under UpperChest; a skinned wing limb (tile 13: back skin fading into small feathers) that starts inside the back and swells out of the shoulder blade, blended from UpperChest to Wing1; flight feathers with one bone each (tertials on Wing1, secondaries on Wing2, primaries on Wing3), coverts whose tips follow the nearest flight bone, scapulars, and a short body-feather fringe at each root. Rest pose is folded; `harpy_wings.spread_pose(r, amount)` opens the wing for flight (`export_harpy.py spread[:amount]` writes the posed mesh). Coverts lie close over the flight feathers so the fold reads as one closed mass. Still open from review: feather paint lacks definition.
A part may have no ring: it drops nothing and keeps its own weights (`assemble.py`). Feather cards come from
`cards.py`: every card samples one cell of the shared feather atlas, tile 11 (flight, covert and body cells).

Textures are all procedural (`paint_parts.py legs talons feathers base`): the leg sheet (scutes, net scales, claws),
the talon sheet, the feather atlas (colour + alpha), and harpy copies of the base female's tiles 2 and 3 (tan scaly hands,
brown under the forearm and thigh feathers). The base sheets are only read, never written.
`export_harpy.py` writes `female_harpy_mesh.npz` (vertices, quads, UDIM UVs, claw flag). `live_harpy.py` builds the
'Harpy' scene in the live Blender from it, linking the Skin scene's eyes and lights without changing them; its cloth copy
and the skin tuck under the cloth are display-only.

## Lab "Parts" pickers
A Parts section in the body lab: one picker per slot (legs: human / harpy; later arms, wings, tails, heads), a variant
picker for the skin sheet, and the creature-amount slider for the fade.

## Steps
1. Part file + assembler; no parts = exact body; harpy matches the approved shape. (done)
2. Bend test in the rig's own poses: seam, knee, hip and shoulder numbers; grey pictures. (done)
3. Concept-B parts (arms, thighs, wings) and procedural sheets; Blender preview. (done)
4. Godot: export a variant GLB of the assembled harpy and see it walk. DONE 12-20: `godot/make_glb.py female harpy` writes
   `female_harpy.glb` (162 bones; wing and feather bones rest as made, turned with their parent; shorts cut at 1.09 m and the
   top's back panel dropped, as in live_harpy.py; tiles 10-13 as surfaces harpy_legs/feather/talon/wing). `body_look.dress`
   sees the harpy_feather surface and uses her parts/sheets (feather = alpha scissor, both sides).
   `body_stage --bodies=female_harpy --dress=1` films her dressed; `--stills --only=female_harpy` for stills.
   Not exported yet: the scalp hair (Blender curves), so she is bald in Godot.
5. Lab picker: switch parts live in the body lab.
6. Colour fade only: the creature-amount mask and variant colour, no relief yet.
7. Scale relief and claws: scale normals/height, glossy claw surface, SSS sheet.

The male version comes only after the user approves the female harpy.
