# Plan: overworld lookdev and implementation

Approved 2026-11-28. Status: Phase 0 built (scene split, hand zones, editor
view); Phase 1 next. It replaces the earlier "paint the world's condition"
draft, whose painted map survives only as Phase 5.


> **11-28:** the overworld is now the tile world (`world/tile_overworld.tscn`, see `docs/systems/overworld_kit.md`). The Morrow steps below are history; the kit and look phases carry over.

## Context

The live overworld (`world/morrow_overworld.tscn`) is written whole by Python
stages. It has painted-on roads, extruded box buildings, cylinder-and-cone
trees and noise terrain. Your verdict: it reads as a 2010 Roblox map, nothing
looks placed on purpose, and the basics are missing (real roads, highways,
sidewalks, buildings, grass, trees, destroyed variants, believable terrain).

Your decisions, which this plan follows:

- **Map scale only.** Far camera, fast avatar, as now.
- **I model the kit** in Blender. No asset pack.
- **You place.** I deliver kit pieces and small composed vignette scenes; you
  compose the map in the Godot editor.
- **First finished corner: the rebuilt town gate** (car wall, gate, market).

Outcome: a kit and a look that hold up at the overworld camera, an overworld
scene you can edit by hand without a generator wiping it, and one corner
finished to the bar before anything is scaled up.

## What the camera actually sees (drives every choice below)

The overworld camera sits 40–160 m from the ground at 60° (default about
80 m; `morrow_overworld.py` line 446). At 80 m one screen pixel covers about
10 cm. So:

- Detail under about 25 cm is invisible. The look comes from **silhouette,
  roofline clutter, ground transitions, shadow shapes and colour hierarchy**,
  not fine texture.
- Forms are modelled slightly chunky and exaggerated so they survive distance.
- Texture density is fixed at one value for the whole kit (proposed 64 px/m)
  so nothing looks sharper or blurrier than its neighbour. Mismatched density
  and visible tiling are a large part of the "bad textures" read.

## Phase 0: make hand placement possible (small, code only)

1. **Split ownership of the scene.** `tools/blockout/morrow_overworld.py`
   writes `world/morrow/morrow_generated.tscn` instead. A new hand-owned
   `world/morrow_overworld.tscn` instances it and holds a `Places` node for
   everything you place. Regeneration can no longer touch your work.
   `data/areas/overworld.tres` keeps its path.
2. **See the world in the editor.** Terrain, city and forest are built at
   run time (`world/morrow/morrow_terrain.gd`, `morrow_city.gd`,
   `morrow_forest.gd`), so the three builders are `@tool` and build in the editor too.
3. **Hand zones.** A `HAND_ZONES` table in `tools/blockout/morrow_layout.py`
   (polygon, optional flat pad height). Inside a zone the stages place no
   generated buildings or trees, and `morrow_terrain.py` flattens the pad with
   the code that already flattens door pads. First zone: the town gate.
4. **Drop to ground.** Godot's own Snap Object to Floor (Page Down), which
   works against the terrain's collision now that it is built in the editor;
   snap settings are in `docs/systems/overworld_kit.md`. No custom script.

## Phase 1: lookdev bench (the gate on my modelling)

A visual-only scene, `world/look_test/overworld_look.tscn`, following
`world/look_test/quarry_look.gd`: a 60 m slab with the overworld camera,
sun and fog.

1. **Reference board.** Six to ten reference images for the gate corner,
   found by web search with no project context, shown to you as links. You
   pick the two or three that are the target. Style only; nothing from
   Fallout or Megaten is copied.
2. **Five proof pieces**, modelled in Blender: one car-wall segment, the gate,
   one market stall, one wrecked car, one road-with-sidewalk slab.
3. **Light and air for the corner**: sun angle and colour, fog, ambient,
   starting from `world/goblin_quarry/quarry_environment.tres` (ACES, SSAO,
   volumetric fog). Blurred shadows only (the soft-shadow GPU hang rule).
4. **Verdict.** Stills at 40, 80 and 160 m and the tactical view, rendered on
   the patched Godot in Forward+. A cold critic compares them with the chosen
   references, two passes. Then you see them.

**Stop rule.** If the proof pieces fail the critic twice, or you reject them,
I stop and bring you the failure with options rather than build 60 more
pieces at that quality. My Blender modelling is unproven at this bar; this
phase exists to find that out cheaply.

## Phase 2: one material system

One shader for all kit pieces, `assets/level/overworld_kit/kit_surface.gdshader`,
grown from `assets/level/quarry/weathered.gdshader` (vertex-colour grime,
moss, streaks, AO already work there):

- Edge wear from curvature baked into vertex colour in Blender.
- Ground-contact dirt: a gradient by height above the piece's base, so
  nothing sits clean on the ground.
- World-space variation so repeated pieces do not match.
- A small set of shared tiling textures (rust, painted metal, concrete, brick,
  asphalt, tarp, wood) at the one fixed density. Existing Poly Haven sets in
  `assets/level/quarry/textures/` and `assets/level/morrow/` are reused where
  they fit.
- Later, the same shader reads the region map (Phase 5) for moss and bleed.

Ground: `world/morrow/morrow_ground.gdshader` gains the quarry ground's
height-blend and relief/occlusion maps (`world/goblin_quarry/quarry_ground.gdshaderinc`
pieces, `tools/quarry/terrain_relief.py`), so layers meet with a broken edge
instead of a soft smear.

## Phase 3: the town gate corner

**Kit** (Blender sources in `art_src/overworld_kit/`, exported glb to
`assets/level/overworld_kit/settlement/`, turned into `.tscn` pieces with
collision by `tools/kits/make_pieces.gd`). Pivots at ground centre, 4 m grid.

- Car wall: straight (8 m), corner, end cap, patched section, low section.
- Gate: frame with sliding scrap door, two flanking towers, walkway.
- Watch post, floodlight mast, generator with cable runs, water tank.
- Market: three stall types, awning strips, crate and barrel clusters, a
  cooking fire, signboards.
- Wrecks: three cars, a bus, a stripped truck; each also as wall filler.
- Approach road: broken asphalt slabs with kerb and sidewalk remnants, a
  checkpoint barrier.
- The blend rule, one of each, touching: a terminal kiosk (machine anchor)
  and a wired shrine with offerings (myth anchor).

**Vignettes** (composed scenes in `world/overworld/vignettes/`): main gate,
two wall runs, market row, watch post, queue of wrecks on the approach,
shrine-and-terminal corner. Clutter is dressed large to small inside each.

**Assembly.** I place a first arrangement in the gate hand zone so there is
something to judge and move; it lives in your `Places` node and is yours to
rearrange. A door into the town uses the existing `overworld_door` scene and
an `OverworldDistrict` marks the safe ground.

## Phase 4: the base world kit (after the gate is accepted)

Same pipeline, same shader. Order by how much each fixes the current look:

1. **Roads.** A `@tool` `RoadPath` (a `Path3D` you draw) that sweeps a profile
   along the curve and follows the terrain: street with kerbs and sidewalks,
   dirt track, highway deck on piers. Junctions, ramps and a collapsed span
   are modelled kit pieces the paths end into. You draw the line; the mesh is
   the tedious part. `tools/blockout/decks_mesh.py` is prior art for the sweep.
2. **Buildings.** Stackable modules on an 8 m bay (ground floor, mid floor,
   roof cap, corner) in three families: brick low-rise, concrete office,
   house. Each family gets intact, damaged, shell and rubble-pile states,
   made by fracturing the intact build offline in Blender and saving it
   static. Delivered as whole-building scenes and whole-block vignettes so
   placing a street is a few drops, not hundreds.
3. **Trees and grass.** Reuse the quarry tree meshes (`tools/quarry/plant_gen.gd`)
   and add dead, burnt and fallen versions. Grass at this distance is mostly
   the ground shader's far colour (already built for the quarry) plus large
   tuft patches near the avatar ("Morrow grass", change 11 in
   `docs/plans/bg3_grass_proposal.md`).
4. **Terrain.** An erosion pass and stronger landforms in
   `tools/blockout/morrow_terrain.py`, with cliffs and banks cut where roads
   and the river meet slopes.

The generated city boxes stay only as far backdrop until block vignettes
replace them, zone by zone.

## Phase 5: regions and the bleed (after Phase 4)

The painted four-channel map (Ruin, Growth, Settlement, Bleed) from the
earlier draft survives, with a narrower job: it drives the ground shader,
kit shader tint and moss, fog and light, encounter tables and music. It no
longer chooses or places objects. Bleed regions keep the three bands
(fringe, bleed, core with a visible source landmark) and get their own kit.

## Housekeeping

- `docs/plans/overworld_regions.md` is rewritten to match this plan.
- New `docs/systems/overworld_kit.md` (grid, pivots, density, how to add a
  piece), updated in the same commit as each phase.
- No Meshy or Tripo spend. No commits of `reports/` or the listed
  never-commit files.

## Verification

- **Phase 0:** regenerate Morrow, confirm a test node under `Places`
  survives; open the scene in the editor and confirm terrain is visible;
  walk the overworld in game to confirm doors, districts and encounters
  still work.
- **Look phases:** stills at 40 / 80 / 160 m and tactical on the patched
  Godot (Forward+), judged by the cold critic against the chosen references,
  then by you.
- **Cost:** frame time at the gate corner on the dev PC with
  `tools/_probe/frame_cost_probe`, reported with each look pass.
- **In game:** you walk to the gate. That is the real test.
