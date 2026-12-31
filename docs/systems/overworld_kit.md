# Overworld kit and hand placement

**Owner:** the overworld (areas_bootstrap.md). Plan: `docs/plans/overworld_regions.md`.

## The grown city (the live overworld since 12-31)

`data/areas/overworld.tres` loads `world/bellay_overworld.tscn`, hand-owned:
doors, districts, people, light, camera. The city is not in the scene.
`world/bellay_overworld.gd` (extends `overworld.gd`) puts it up on opening as
`City` (`world/bellay_city.gd`, BellayCity) from `assets/level/bellay/`.
1280 m square to walk, centred on the origin, river at height 0.

- **Where the layout comes from:** a Blender model outside the project, exported
  to `city_data.res` (BellayData: `plan` = what stands where, `parts` = height,
  ground, roads, highway, kerbs, wear). Never edit it by hand. The mover is
  `tools/overworld_lab/bellay_to_game/` (untracked, like the lab it reads).
- **Paved roads are meshes** on the terrain (`road.gdshader`), never painted;
  dirt trails are painted ground. Wall, roof and road textures are Poly Haven
  scans (CC0), packed in `scans/`.
- **Stops:** `City/Ground` holds what may be stood on (terrain, roads, highway
  and bridge decks) and is the only place a chaser grows (`ground_node()`),
  above `water_height()`. `City/Edge` is the water's edge and the map's, on layer
  22 (`BellayCity.SHORE`); `fit_avatar()` puts it in the mask of the party's
  avatars and chasers. A map with neither uses its `Ground` and `Edge` nodes.
- **Chaser distance:** the map has no fog, so `CHASER_AT` (100 m) sets it.
- **Saves:** `PartyManager` writes `overworld_map` beside `overworld_position`;
  a place saved on another map is dropped and the party stands at `Start`.
- **Cost:** about 560 MB more graphics memory than the tile world (3.3 GB with
  the game's own, 2.75 GB before, 1600x900). A trip holds both areas for a
  moment.

| Door | Target | Where |
|---|---|---|
| Shelter | shelter | The bulkhead (-566, 126) |
| OldQuarry | goblin_quarry | Round clearing east of it (-384, 141); the placeholder NPC stands beside it |
| Inn | inn | Town south of the river (-253, 212) |
| ArenaGate | test_arena | Mill yard (-252, 296) |
| MarketHall | test_area_2 | Market (77, 319) |
| OldDocks | test_area_3 | South bank (-4, 164) |
| CathedralSteps | cathedral_of_shadows | Courthouse square (104, -388) |

All but the first two are stand-ins. Districts, with the tile world's names,
danger and enemies: The Ruins (north of the river), Ruin Edge (the town south of
it), The Wilds (the rest). No safe district.

## The tile world (live 11-28 to 12-31, kept)

`world/tile_overworld.tscn`, hand-owned, no longer loaded by the game.
It instances the pieces `tools/overworld_kit/build_tile_world.py` writes to
`assets/level/overworld_kit/tile_world/` (one StaticBody3D each, Mesh +
Collision). A rebuild replaces the pieces, never the scene. The map is
3.2 km square, centred on the origin; the walled town is at (-1000, 1000).

| Node | What | Notes |
|---|---|---|
| `Ground/` land, roads, apron | Walkable land | Encounters spawn only on `Ground`. `Land` is the goblin quarry's ground over the whole map, 100 chunks with trimesh collision; the roads are painted into its shader from `road_map.png`. You wade the riverbed. |
| `River` | The quarry's water | Every wet cell, and the river on past the map's edge as a ribbon. No collision. |
| `Trees` | The quarry's tree models, 47k | 60 m chunks. Tiers by camera distance to the chunk's centre: whole model to 120 m, the bark's first LOD to 240 m, its lowest (firs and firm drop the bark) to 360 m, a coloured cone to 3 km. Only the lowest LOD casts shadows, out to 240 m. Visibility ranges with no fade and no margin: a fading instance draws in the transparent pass and skips the depth prepass (11 of 19 ms in the dense wood), and without a fade Godot reads the margin as hysteresis, which leaves trees missing under their own shadows after a load or a door. Bushes on the see-through layer. No collision. Cost on the dev PC at 1080p: about 5 ms at game height, 7.6 ms over the densest wood. |
| `Growth` | Burnt stubs | Cones in the blast zones. Collision off. |
| buildings, town, sites, rubble, site_rubble | Obstacles | Outside `Ground`: no encounter spawns on roofs. |
| `SpawnPoints` | `Start` + five doors | Door node names are the back-links; do not rename. |
| `Inn/SafeSpot` | Rest spot | In town. |
| `Districts` | Walled Town (safe), The Ruins, Ruin Edge, The Wilds | Squares, smallest wins. Names are placeholders. |
| `Edge` | Walls at +-1605 | |

Doors, all placed on flat clear ground found by ray probe:

| Door | Target | Where |
|---|---|---|
| MarketHall | test_area_2 | Town (-980, 978) |
| ArenaGate | test_arena | Power station approach (979, 923) |
| CathedralSteps | cathedral_of_shadows | City (-201, -604) |
| OldDocks | test_area_3 | River bank (258, 1000) |
| OldQuarry | goblin_quarry | Forest (607, -973) |

### Rebuilding

1. `blender -b --factory-startup --python tools/overworld_kit/build_tile_world.py`
   writes `tile_world.glb`, `road_map.png`, `views.json` and `dressing.bin`
   (`write_dressing`: per cell height, ground paint, river bed/damp/flow,
   scorch; the live trees; the river past the edge).
2. `godot --headless --path . --import`
3. `godot --headless --path . --script res://tools/kits/make_pieces.gd -- <glb> <dir> 1.0 res://assets/level/overworld_kit/map_materials`
   makes the `.tscn` pieces.
4. `godot --path . --script res://tools/overworld_kit/make_tile_dressing.gd`,
   **windowed** (headless saves MultiMesh transforms as zero), makes
   `land.scn`, `river.scn`, `trees.scn`, `land_material.tres`, `river_material.tres`.

The ground shader is the quarry's: `world/goblin_quarry/quarry_ground.gdshaderinc`
holds the body; `quarry_ground.gdshader` includes it, and
`assets/level/overworld_kit/tile_ground.gdshader` includes it with
`ROAD_MAP` defined (road overlay, scorch from UV2.x).

Root: `avatar_speed_scale` 8 (twice Morrow's, for twice the map),
`deck_cutaway_radius` 0. Camera 40-130 m, tactical 1000-1800 m. Sun, sky
and air are copied from the look bench (`world/look_test/tile_world_look.gd`);
fog 120-520 m, shadows to 300 m, blurred.

## Who owns which scene (Morrow, the previous map)

| Scene | Written by | Edit by hand? |
|---|---|---|
| `world/morrow/morrow_generated.tscn` | `tools/blockout/morrow_overworld.py` | Never; rerun the generator |
| `world/morrow_overworld.tscn` | You, in the editor | Yes. It inherits the generated scene |

Everything placed by hand goes under `Places` in `world/morrow_overworld.tscn`
(one child per place, for example `Places/TownGate`). Regenerating rewrites
only the generated scene, so `Places` is never touched. Do not move or
delete inherited nodes (`Districts`, `Ground`, `SpawnPoints`, the camera):
scripts and tests find them by path.

## Hand zones

`HAND_ZONES` in `tools/blockout/morrow_layout.py`: `(name, polygon, flat)`.
Inside a zone the city stage places no buildings, the overworld stage no
trees or rocks, and (when `flat`) the terrain stage levels the ground to
its mean height and blends it out over 40 m. After adding a zone, rerun
`morrow_terrain.py`, `morrow_city.py`, `morrow_overworld.py`, in that order.

| Zone | Ground (x, z) | Height |
|---|---|---|
| TownGate | 580-708, -64-64 (on the east highway) | 10.47 |

## Placing in the editor

- The terrain, city and forest builders are `@tool`, so they show in the
  editor. They build unsaved children; nothing they make is written to the
  scene.
- Snap (3D toolbar, Configure Snap): translate 4 m (1 m with Shift held for
  fine work), rotate 15 degrees.
- Drop to the ground: select the piece and press Page Down (Snap Object to
  Floor). It ray-casts against collision, which the terrain has in the
  editor. Not yet checked by hand in the editor (11-28).

## Kit rules (from the plan; no pieces exist yet)

- Pivot at ground centre, 4 m grid, one texel density for every piece
  (proposed 64 px/m).
- The camera is 40-130 m away: detail under about 25 cm is not seen. Model
  silhouette and roofline, slightly chunky.
- No nav grid and no combat on the overworld; pieces need collision only.
