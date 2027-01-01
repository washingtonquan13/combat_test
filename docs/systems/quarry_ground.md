# Quarry ground (Terrain3D)

The goblin quarry's ground is a Terrain3D 1.1.0 node, `world/goblin_quarry/terrain3d/quarry_terrain3d.tscn`, with a 0.25 m vertex spacing and 12 regions of 256 vertices each. The region files (`terrain3d*.res`) are the source of truth for heights and paint. The owner is `quarry_terrain3d.gd`: it supplies the camera and builds the `GroundBody` collider from the regions at load. The look comes from Terrain3D's own shader, with no override and no code added on top: `quarry_t3d_material_native.tres` and the 15 texture slots of `quarry_t3d_assets_native.tres`. What the built-in shader has no setting for (rock strata, sky occlusion, puddles, seeps, wheel ruts) is painted into the colour map, which it reads as a tint (RGB, white is neutral) and a roughness offset (alpha, 0.5 is neutral). `quarry_t3d_ground.gdshader`, the old override, and its material and assets are retired but kept: they only fit the paint in `terrain3d/paint_base/`, because they read the colour map as masks.

The addon is our own build of Terrain3D 1.1.0 against godot-cpp 4.4: 1.1 officially needs Godot 4.5, but the only call missing in 4.4 is `instance_teleport`, replaced by `instance_reset_physics_interpolation` (the same thing for the clipmap). `terrain.gdextension` therefore says `compatibility_minimum` 4.4. The C# wrappers are left out. A second patch adds `Terrain3D.bake_displacement(region)`, which answers with the signal `displacement_baked`: how far each vertex is drawn from its stored height. `get_height` and `get_surface_height` know nothing of displacement. Nothing in the game asks for it since 2026-12-31 (Emberlight's map did). Both patches and how to build: `godot_patches/terrain3d/`.

## Tools (all in `tools/quarry/`)
| Tool | What it changes | How to re-run |
|---|---|---|
| `build_terrain3d.gd` | A one-off import from the old bake's dump, plus `--check` and `--stills` | `--check` after any edit |
| `sculpt_terrain3d.gd` | Heights, on steep ground only | Re-runnable: it always sculpts from `terrain3d/sculpt_base/` |
| `paint_terrain3d.gd` | **Retired.** It painted masks for the old override, so running it now would break the native paint | Don't run it |
| `native_ground.gd` | `--pack [slot ...]` writes `terrain3d/textures_native/*.res` (albedo + height, normal + roughness, occlusion baked into the normal). `--assets` writes the native assets and material, which hold every tint, tile size and material setting | Re-runnable. `--assets` has to run windowed: Terrain3D only takes material settings while it draws |
| `repaint_native.gd` + `.py` | The whole paint: which texture lies where, and the tint and roughness. The `.gd` moves the maps in and out of the region files, the `.py` holds the rules | Re-runnable: it always starts from `paint_base/`. `--export=<dir>`, then `python tools/quarry/repaint_native.py <dir>`, then `--write=<dir> --out=<dir>` for a preview or `--write=<dir> --real` for the game. `--restore` puts `paint_base/` back. Hand work in the region files is kept (see "Painting by hand") |
| `reshape_native.py` | The land's shape: benches, cut faces, rounded rims, level paths. Reads and writes the same work folder as `repaint_native.py`, and needs the mask picture from `sculpt_terrain3d.gd -- --dry ... --masks <png>`. The game uses `ease=2.5` | Re-runnable: `repaint_native.gd` exports the heights from `height_base/`. Run it before the paint, which reads the new heights |
| `reseat_dressing.gd` | `terrain.scn`: every rock, bush, tree and collider moves up or down with the ground under it, and the ivy is grown again | `--real` after every reshape, windowed. It remembers the heights it last seated on in `height_seat/`, so a second run moves nothing twice |
| `make_pebbles.gd` | The chips' and stones' meshes, `litter/pebble_*.res` and `stone_*.res`. Headless. Then `native_ground.gd --assets` | Only to change the shapes |
| `low_litter.gd` | The slabs', lumps' and bark's low meshes, `litter/{slab,lump}_*.res` and `bark*.res`, from the scans in `world/goblin_quarry/meshes/`. Headless. Then `native_ground.gd --assets` | Only to change the shapes |
| `low_nettle.gd` | The nettles, `meshes/nettle_plant_*.res`. Headless. The bake calls its `low()` too, so a re-bake makes the same plants | Only to change the shapes |
| `low_clump.gd` | The grass clumps and celandine, `meshes/grass_medium_0*.res` and `celandine_01_*.res`. Headless; the bake calls its `low()` too | Only to change the shapes |
| `low_vine.gd` | The ivy's meshes inside `terrain.scn`, nothing else in it. Windowed. The bake and `reseat_dressing.gd` call its `low()` too, so ivy grown again is already low and this needn't be run | Only on a `terrain.scn` with the old vines |
| `scatter_native.py` + `.gd` | Loose stone, rubble at cliff feet, half-buried slabs and bark, on Terrain3D's instancer. The `.py` picks the places from the work folder's heights and paint, the `.gd` puts them in the region files. The pieces are `terrain3d/litter/*.tscn`, written by `native_ground.gd --assets` (`LITTER`) | After **every** repaint: a repaint rewrites the region files, which drops the instances. Headless is fine |
| `close_cave_slot.gd` | Closes the slot the first bake cut through the north cliff for the cave, set back so the mouth lies in a hollow (2026-12-27). The cliff is whole there now: `CliffMouth` opens the picture of it (pits.md). Writes region (-1, -2) alone | `--close`, headless, ONCE after every reshape and repaint, which put the slot back; before the litter |
| `decal_textures.py` + `ground_decals.gd` | Ground marks. The `.py` draws the five marks (`decal_textures.py <dir>`), the `.gd` packs them into `world/goblin_quarry/decals/` and writes `ground_dressing.tscn` | `--from=<dir>`, windowed, after every reshape |
| `regen_grass.gd` | Grass tufts and meadow plants, and the two maps rocks read to blend into the ground (`meshes/ground_height.res`, `meshes/ground_paint.res`). Grass grows only where the region files are painted with the `turf` slot, so moving grass means repainting (`GRASS_SPOTS` in `repaint_native.py`) | After every repaint, windowed |
| `pack_cc0_textures.gd` | Packs `assets/level/quarry/textures/cc0/<id>/` into Terrain3D's layout. `--assign` writes `quarry_t3d_assets_cc0.tres` | Re-runnable |
| `ground_look_ab.gd` | Nothing in `--stills` mode (an in-memory A/B with GPU ms). `--set` writes the material. A variant can swap `assets=`, `material=` and `data=<dir>`, and set `node.<p>=`, `mat.<p>=` and `tex.<slot or all>.<p>=` | Re-runnable |

`ground_look_ab.gd --stills` caveat: a variant that follows one with `assets=` can render untextured (a grey checker, and a bench near 3 ms). Put asset variants last, and throw away any still that shows the checker.

Run order, all from one work folder `<w>`:
1. `repaint_native.gd -- --export=<w>`
2. `reshape_native.py <w> <masks.png> ease=2.5`
3. `repaint_native.py <w>`
4. `repaint_native.gd -- --write=<w> --heights --real`
5. `scatter_native.py <w>`, then `scatter_native.gd -- --from=<w> --real`
6. `reseat_dressing.gd -- --real` (windowed)
7. `regen_grass.gd` (windowed)
8. `build_terrain3d.gd -- --check`, then the suites `goblin_quarry_routes`, `raid_camp_gate` and `ladder_climb`

For paint alone, skip 2 and 6. No nav rebake is needed (see `navigation_authoring.md`). `sculpt_terrain3d.gd --sculpt` belongs to the old land: only its mask picture is still used.

## History: the old shader and sculpt (2026-12-11, stage 3)
A cold critic failed stage 2: the cliffs still read as drapes (tent and shark-fin peaks, organ-pipe folds, smeared faces, grass caps like cloth), with a new spike on the pit rim. Stage 3 is below; stage 2's numbers follow it.
- **Sculpt:** the `DEFAULTS`, run windowed. New in stage 3:
  - `open_m=1.5`: a morphological open then close on the base, so fins and thin peaks lose their tops and runnels fill. 3 m flattened more but cut the town-to-pit-camp route, so it was turned back.
  - `peak_m=1.5`: no sample may end above (or below) what the base had within 1.5 m. This removed the pit rim spike.
  - `despike=2`: a worked sample may not stand above or below all 8 neighbours.
  - `strata=0` and `crease=0`: the old bands and creases are off.
  - `terrace` (flat ledges, hard risers, 1.5-3 m wandering bands, dip) is built but **off**. On the 0.25 m grid a ledge on a face steeper than about 60 degrees is less than a sample deep, so its riser steps in plan and renders as saw teeth: vertical fluting on the faces and a jagged lip. Any low-pass that hides the teeth (`terrace_aa_m`) also erases the ledges, and fading them out on steep ground (`terrace_max_slope`) leaves nothing on the cliffs.
  - 377,205 samples moved, by 2 m at most; 0 of 146 seats moved. Over 45 degrees: 82,686 to 83,291 samples; over 70 degrees: 14,712 to 20,166.
  - `--check` passed (heights -6.23..19.73 m, 0 of 50k rays missed, nav triangles p99 0.06 m, max 0.61 m). Routes 8/11 (the same 3 failures), raid_camp_gate 4/4, ladder_climb 28/28.
- **Shader (stage 3):** `slope_rock_hard=1` (the rock/grass change snaps at one slope, and the soil, grass and blade cover are gone above it), `slope_rock_noise=0` (no rock blobs from the slope noise), `strata_amount=1` (a tone per rock bed and a seam at its foot, keyed on world height with the sculpt's dip and wandering band height), `relief_fade_range=(0.75, 0.9)` (the stale old relief is gone on all re-sculpted rock). GPU 5.46 ms at the 25 m view (render-only bench, not a solo timing).
- **Verdict:** a heightmap alone does not get the cliffs to read as rock. The faces still fall in folds and the peaks are softer but still tents. The next step is rock meshes on the faces (asset work, not started).
- **Stills:** `final2_*` and `compare_before_final_final2.png` (before | final | final2; there are no `before_` stills for stream25 and camp25). The sky differs between them because the sky work changed in between.
- **Stage 2 sculpt** (`window_m=6`, `minmax_blur_m=1.5`, `contrast=3`, `sharpen=1`, `strata=0.8`, `strata_step=1.4`, `crease=0.12`, `max_delta=2`):
  - 403,584 samples moved, by 2 m at most.
  - Protected ground moved by 0.002 m at most, and 0 of 146 seats moved.
  - Ground over 45 degrees went from 82,686 to 112,849 samples. Ground over 70 degrees went from 14,712 to 24,194.
  - `build_terrain3d.gd --check` passed: the nav triangles' error from the drawn ground has a p99 of 0.08 m and a max of 0.70 m.
  - Test results matched their baselines: routes 8/11 (the same 3 failures as before), raid_camp_gate 4/4 and ladder_climb 28/28.
- **Paint:** the `DEFAULTS` (`damp=0.85`, `wear_blend=0.8`): 7,809 samples were made damper and 6,730 were trodden. The effect is subtle.
- **Material:** `slope_rock=1`, `relief_steep_fade=1`, `detile_rotation=1`, `puddle_amount=0.7`, plus the stage 3 values above.
- **Assets:** `quarry_t3d_assets_cc0.tres` (river_small_rocks on the bed only).
- **Cost:** GPU time for the ground alone at the 25 m view, 1080p, on an RX 5700 XT:
  - with every new feature on: 5.51 ms;
  - with them all off on the sculpted ground: 5.43 ms;
  - each feature by itself adds 0.0-0.1 ms.
- **Dropped:**
  - `macro_amount`: it put pale grey-blue blotches on the camp square and the paths.
  - `quarry_wall` on rock: its grain is fine and even, and it loses the old rock's fractures.
  - `Ground054` on dirt: it raised hummocks across the grass at 25 m, through the height blend.
  - `forest_ground_04` on soil: no visible change.
  - `Grass004`: its roughness reads 0.26, too glossy, and it was not tried.
- **Stills:** `reports/terrain3d/look/`:
  - `before_*` / `final_*` / `final2_*`, and `compare_before_final_final2.png`;
  - `sculpt_only_*`;
  - `feature_<name>_<view>`, with `feature_none_*` as the reference;
  - `paint_*` / `nopaint_*`.

## Sculpt (`sculpt_terrain3d.gd`)
The bake's cliffs drape: the lip is rounded, the foot has a long skirt and the face is even. The method is described in the script's header. In short:
- **Lip and toe:** an S-curve on the height up the wall, measured between the local min and max over a window. The curve's pivot is noise-jittered.
- **Rock form:** an open then close (`open_m`), a no-new-peaks clamp (`peak_m`) and a despike pass.
- **Strata / terraces:** terraced beds with a tilt and jitter (both off now: see Current state).
- **Creases:** ridged noise stretched down the fall line (off now).
- **Limits:** the change is clamped to `max_delta` and faded out by the protect mask.

Parameters are `key=value` (the defaults are in `DEFAULTS`):
- the face: `face_lo/face_hi`, `zone_m`;
- the lip and toe: `window_m`, `min_relief`, `contrast`, `sharpen`, `lip_jitter`;
- strata: `strata*`;
- creases: `crease*`;
- `max_delta`;
- protection: `feather`, `protect_floors`, `node_r`, `path_pad`, `dressing_r`;
- `seed`.

`--dry --masks <png>` writes a debug image: R is protect, G is the worked zone and B is the change.

**Protected areas.** These are read from `bake_goblin_quarry.gd`'s constants at run time, so they move when the bake's layout moves:
- every road and path at its bake width, plus `path_pad`;
- the ramp, the stream with its banks, the pond, and the log bridge;
- the ladder, the shaman's ledge, the shelf, the knolls and the pit camp;
- the worked benches and the cave mouth;
- the raid camp's square, and every `KEEP_OUT` circle;
- every ground-standing node of `goblin_quarry.tscn` (read from its SceneState, with no scripts run);
- the Obstacles rock colliders of `terrain.scn`;
- all flat ground.

Run windowed, the tool also protects the MultiMesh dressing. Headless, MultiMesh transforms read as zero, and it says so. The run reports any protected seat whose ground moved by more than 1 cm.

**Known limits:**
- The old bake's `terrain_relief`/`terrain_masks` maps were made for the old heights. The shader's `relief_steep_fade` fades them on steep ground.
- Vines and plants on cliff faces (`terrain.scn` dressing) aren't re-seated. With `dressing_r` and a windowed run they are protected instead, which leaves small unsculpted islands.

## Shader uniforms added (all off, or the old values, by default)
| Uniform | Feature |
|---|---|
| `slope_rock`, `slope_rock_full`, `slope_rock_none`, `slope_rock_noise` | Rock comes up on steep ground through the height blend. Not on paths or the riverbed |
| `relief_steep_fade`, `relief_fade_range` | Fades the stale old relief and masks on steep ground, over a normal.y range |
| `slope_rock_hard` | Snaps the slope rock edge to one line and clears the other layers and grass cover above it |
| `strata_amount`, `strata_band`, `strata_band_freq`, `strata_dip`, `strata_seam` | Rock beds on steep rock: a tone per bed and a seam at its foot |
| `detile_freq`, `detile_rotation` | Untiling: how fast the placements wander, and a turn per placement (no extra texture reads) |
| `macro_amount`, `macro_scale`, `macro_dry`, `macro_lush` | Slow brightness and tint variation over the valley, against the 25 m carpet look |
| `wet_amount`, `wet_darken`, `wet_rough` | Damp (colour-map B): how much it darkens and how glossy it gets. These were constants before |
| `puddle_amount`, `puddle_threshold`, `puddle_noise` | Standing water in damp low spots: flat, dark and glossy |

Expected cost is small next to the 4.9 ms ground at 1080p. Macro variation adds 2 fetches of the small variation texture, puddles add a value noise, and detile rotation is ALU only. Slope rock reads the rock triplanar on any steep pixel that didn't read it before. Measure with `ground_look_ab.gd --stills`.

## Textures
The CC0 sets are `quarry_wall` (planned for rock, rejected, see above) and `river_small_rocks` (for the bed), plus three candidates for soil, grass and dirt: `forest_ground_04`, `Grass004` and `Ground054`. All are Poly Haven or ambientCG, and each folder has its own `LICENSE.txt`. `pack_cc0_textures.gd --pack` prints each set's height range. The blend compares heights across layers, so a narrow range can be stretched with `--normalize-height`. The live assets change only through `ground_look_ab.gd --set assets=<path>` after an A/B.

## Plan: rocks and clutter on Terrain3D's instancer (not built)
Today the bake's dressing is MultiMeshInstance3D batches in `terrain.scn` (Clutter, named `<mesh>_<x>_<y>[_so|_ns]`), placed on the old heights. Obstacles StaticBody3D colliders stand under the rocks.
1. **Assets.** Make one Terrain3D mesh asset per dressing mesh (`assets.set_mesh_asset`). Move the shadow-only (`_so`) and no-shadow (`_ns`) variants to the asset's `cast_shadows` setting. Map visibility ranges onto the asset's LOD ranges.
2. **Import.** For each batch, call `get_instancer().add_multimesh(mesh_id, multimesh, global_transform)`, as Terrain3D's `extras/3rd_party/import_sgt.gd` does. Set each asset's `height_offset` to 0, because the transforms already carry their height. Then hide the old batches, and remove them only once the result is approved.
3. **Re-seat.** After a sculpt, snap each instance to the new height and normal. The instancer keeps transforms per region cell, so a re-run after every sculpt keeps dressing on the ground. This is what the sculpt's dressing protection currently stands in for.
4. **Collision.** Terrain3D's instancer has no collision, so the Obstacles colliders stay as nodes. They need the same re-seat, or a rebuild from the instancer's transforms at load, the way `GroundBody` is built.
5. **Caveats:**
   - The see-through/cutaway layers the camera's wall cutaway uses must be checked on instancer meshes.
   - Grass (`grass.scn`) stays out: it has its own per-blade shader and trample.
   - The windowed-only MultiMesh read (headless transforms are zero) applies to the import as well.

## Painting by hand
Open `quarry_terrain3d.tscn`, select the terrain node and use Terrain3D's own brushes. Save the scene: the paint goes into the region files.
- **Paint / Spray:** which texture lies where. Paint sets the base texture, Spray blends a second one over it. A spot holds two textures, so a third at an edge gives steps.
- **Angle and scale** (in Paint's settings): turns or resizes the texture. "Dynamic" angle follows the stroke, which suits paths and rock beds.
- **Color / Wetness:** a tint, which can only darken, and gloss. Wetness alone doesn't darken, so use both for damp ground.
- **Slope and texture filters** keep a stroke on flat ground, on cliffs, or on one texture.

**Hand work survives a repaint.** `repaint_native.gd` keeps what it last wrote in `terrain3d/paint_last/`. On the next `--write`, any point of colour, texture or height that differs from that is yours, and is laid over the new paint. It prints how many points it kept.
- `--write=<w> --fresh` drops all hand work. `--seed` makes `paint_last/` again from the ground as it stands, which also makes the hand work so far look like the tool's own, so the next repaint would lose it.
- Three things aren't kept: litter placed with the Instancer brush (the scatter step clears it), ground marks moved by hand (a rerun of `ground_decals.gd` writes its tables again), and grass, which grows only where turf is painted.
- After sculpting by hand, rerun steps 6 to 8 of the run order.

## Current state (2026-12-19)
- **Shader:** Terrain3D 1.1's own, with nothing added to it. `quarry_terrain3d.tscn` uses `quarry_t3d_material_native.tres` and `quarry_t3d_assets_native.tres` (15 textures, `textures_native/`).
- **Shape:** reworked by `reshape_native.py`. The layout (routes, raid camp, ladder, cave) is the old one; the cliffs, pit benches and rims are new. The heights run from -7.40 to 22.12 m. Worn paths are sunk a little (`small=1.0`), and soil is banked round the big trees' roots (`roots`, `ELDERS`), because their undersides are open. The land before it is in `height_base/`.
- **Paint:** `repaint_native.py`. Gravel lies along the crown of paths and over the smooth dry ground (`chips`), and a steep bump under 3 square metres stays soil (`rock_min`), because rock texture smears on it. Only two textures ever meet at a visible edge, because a vertex holds two: a third gives jigsaw steps.
- **Rocks match the cliffs.** `cliff_tint` in `quarry_rock.gdshader` is measured against the rendered cliff, not copied from `cliff_rock`'s tint, which the colour map and macro variation darken by about half. The cave mouth's tunnel has its own tints in `world/goblin_quarry/cave_mouth_rock.tres`. Change the cliff's tint and both need matching again.
- **Litter:** about 14,300 pieces, no twigs (the user had them taken out). Chips (6,447) have 20 triangles and stones (1,721) have 24: `make_pebbles.gd` makes four shapes of each from code, and they wear the scanned cliff rock from three sides. `scatter_native.gd` deals a kind's places out among its shapes (`--deal` does it to pieces already placed). There were ten times as many until 2027-01-01 (`LOOSE` in `scatter_native.py`; the ground's texture carries the gravel), each a scan of 400 triangles, 33 million in all; never scatter a scan. The bake's own 757 loose stones round the pit are low too (`PIT_STONES`, 20 and 24 triangles, saved over `meshes/rock_07_0.res` and `rock_09_0.res`); the movable boulders keep the scan as `props/boulder_mesh.res`. They have no collision and don't block movement. Loose stone is darker than the cliffs (`dim` in `LITTER`), or it glares in the shade. They sit on the default visibility layer, like the old clutter.
- **Slabs, lumps, bark:** 997 slabs have 130 to 140 triangles each, 726 lumps 149 or 150, 502 pieces of bark 18. `low_litter.gd` makes them from the scans (535 to 2,500 triangles) and keeps each scan's box and origin, so the placed pieces stay put: 2.9 million triangles became 0.25. The rocks keep the scan's texture layout, so they wear the same rock material; the bark is an arched plate with the scan baked onto it and its ragged outline cut by alpha. The spider cave's `slab_a`, `slab_b` and `lump_a` are the same meshes. The scans themselves stay for the big rocks. Most of the bark can't be seen: the drawn ground is pushed up by its texture (`disp`) and covers 107 of the 120 pieces nearest the start.
- **Nettles:** 2,426 plants of six shapes, 32 to 143 triangles each, 263,000 in all. `low_nettle.gd` fits them to the scan by least squares: a leaf is six triangles folded along its rib and bent half way, on a two-triangle petiole, with a three-sided stem through them. They wear the scan's own texture. The scans had 1,088 to 3,912 triangles a plant, 7.8 million in all, and no stem on five of the six. `terrain.scn` refers to the meshes by path, so saving over them changes every placed plant; keep the size and origin.
- **Grass clumps and celandine:** 1,727 plants of 27 shapes, at most 150 triangles each, 222,000 in all (the scans had up to 3,998, 2.3 million in all). `low_clump.gd` makes them from the scan: blades become tapered strips with joints where they bend most, a clump with too many blades keeps the widest-spread ones and broadens them, celandine leaves lose corners, and a flower is a four-triangle card with the texture's own flower picture. Six tiny shapes (28 to 79 triangles) are the scan unchanged.
- **Ivy:** 59 meshes, one a 24 m tile, built into `terrain.scn`; 112,516 triangles in all, at most 6,048 a mesh (it was 626,024 and 34,008). Each card is a length of stem with its leaves, drawn in the picture; there is no stem geometry. `plant_gen.gd` lays a card as eight triangles; `low_vine.gd` makes it two, cut to the leaves, and drops cards that others hide (28 % of them, which uncovers 3 % of the ivy's area).
- **Grass** grows only where turf is painted: about a tenth of the old amount (about 10,000 clumps, from 105,000). The user looked at it on 2026-12-19 and kept it.
- **Left out:** standing water. Terrain3D has none, so puddles are dark, slightly glossy paint. Separate water surfaces can come with rain, if the game gets it.
- **Cost:** the ground alone at 25 m, 1080p: 11.8 ms with the litter, 10.9 ms without (the old shader 8.7 ms). Reported, not a limit.
- **Checks:** `--check` fails only on collider against drawn ground: 0.0179 m at most, limit 0.01 m (0.0121 m before the reshape). The routes suite has the same 3 failures as before this work. `raid_camp_gate` and `ladder_climb` pass.
- **Displacement:** on in `quarry_terrain3d.tscn` (`tessellation_level=4`, `displacement_scale=1`), with each texture's strength in `disp` in `native_ground.gd`. A texture moves the drawn ground up or down by at most disp x tile x 4 cm: about 20 cm on cliffs, 3-7 cm where units walk. Only the drawing moves; collision and navigation don't. It shows close up, mostly on rock edges, and not at 25 m. It adds about 2.1 ms to the ground (10.8 to 12.9 ms in the same run).
- **Wet and dry:** `wetness` on `quarry_terrain3d.gd`, 0 dry to 1 just after rain. Nothing in the game changes it yet.
  - It darkens each texture asset's colour and lowers its roughness (`WET_SOIL`, `WET_OTHER`), and does the same to the litter banks and the ground marks. Loose and scanned rocks read the `ground_wetness` shader global. Plants, trees, tents and walls stay dry.
  - One change costs about 0.17 ms on the CPU, so it can move every frame. At 0 everything is back to its saved values.
  - The editor shows no preview, because saving there would write wet values into the assets.
  - It needs `free_editor_textures = false` in the scene, which keeps about 113 MB more video memory in use.
- **Changing a texture setting from a script:** `free_editor_textures` must be false before the terrain enters the tree, as it is in our scene. Otherwise Terrain3D empties `assets.texture_list` after loading, and the change does nothing.
- **Banks:** low mounds whose edges melt into the ground: rubble at cliff feet (about 3,600), gravel shoulders beside paths (84), stone spills where textures meet (166). `LITTER` entries with a `bank` key in `native_ground.gd` make them: each wears a ground texture through Godot's own material, projected in world space at the ground's scale, and fades by the texture's height, so stones drop out one by one. `tone` matches the mound to what it lies on. A mound has 144 triangles (it had 720; 2.8 million in all became 0.56): four rings that wander in and out, so no long straight edge shows where one hangs over a ledge.
  - The opacity is baked and clamped in `<slot>_bank.res`. Godot doesn't clamp a material's alpha, and above 1 the blend subtracts the ground behind it (black and blue fringes).
  - They are drawn only: no collision, no effect on navigation. Cost about 0.8 ms in the 25 m view.
- **Ground marks:** 42 `Decal` nodes in `ground_dressing.tscn`, a child of `quarry_terrain3d.tscn`: ash at both campfires and two dead ones, cart ruts along the roads (none where the road fords the stream), drag marks at the quarry face, crates and cave, cracked mud, spills under crates and barrels. Placed by the tables in `ground_decals.gd`, leaning with the ground. They skip the unit render layer, so they never paint a character, and fade out 50-65 m from the camera.
  - To move one by hand, edit the scene. A rerun of `ground_decals.gd` writes the tables again and loses hand edits.
  - After a change to the ground's heights, rerun it: the marks keep the height they were placed at.
