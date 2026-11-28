# Overworld kit and hand placement

**Owner:** the overworld (areas_bootstrap.md). Plan: `docs/plans/overworld_regions.md`.

## Who owns which scene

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
- The camera is 40-160 m away: detail under about 25 cm is not seen. Model
  silhouette and roofline, slightly chunky.
- No nav grid and no combat on the overworld; pieces need collision only.
