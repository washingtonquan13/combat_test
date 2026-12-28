# Spider cave

The area under the goblin quarry's south cliff (`world/spider_cave.tscn`). A sinkhole: the way in comes out high on a balcony over a deep round chamber, the Well, with daylight falling through its broken roof onto a mound of fallen rock. Rebuilt whole on 2026-12-27.

## Layout

The balcony, bridge and nest are at height 0; the Well's floor is 6 m down. Two levels, joined in a loop:

| Way | From, to | What it is for |
|---|---|---|
| Bridge | balcony, nest | Shortest, narrow, webbed, under two spiders. A shove sends anyone off it. |
| Shelf | balcony, Well floor | Down the west wall, open to the Well all the way. |
| Passage | tunnel, grotto | Out of sight: comes out under the balcony. No web. |
| Ramp | Well floor, nest | Rubble slope up the east side, webbed. |

`tests/world/test_spider_cave_routes.gd` walks each one and fails if it has to take the long way round.

## How it is made

1. `tools/cave/cave_volume.py --out DIR` (45 s) shapes the rock as a volume and writes the wall mesh, floor heights and paint, loose stones and web cells. The layout is the named lines at its top (`TUNNEL`, `SHELF`, `PASSAGE`, `RAMP`, `BRIDGE`, `MOUND`, `GROTTO`, `WEBS`). It checks every place is joined by open air, and takes away rock left floating.
2. `tools/cave/bake_spider_cave.gd` (headless, 2 s) turns that into `world/spider_cave/rock.scn`, the Terrain3D floor in `world/spider_cave/ground/` and `webs.tscn`. **It overwrites anything painted by hand.**
3. `tools/cave/snap_cave.gd` takes pictures.

- **Floor:** Terrain3D, 0.25 m, with the quarry's textures in its own assets file, so the quarry's settings don't leak in. `cave_ground.gd` builds the collider from the region data, as the quarry does (navigation_authoring.md).
- **Walls and roof:** Terrain3D can't overhang, so they are a mesh. `cave_wall.gdshader` lays the same scanned textures by the same height blend through `layered_ground.gdshaderinc` (pits.md), so dirt and stones run up from the floor onto the wall.
- **Seen from above:** the walls are one-sided to the camera, so it looks in through the roof. Roofs are weathered very little: any lip that faces up would be left hanging in the air.
- **Holes** open in the floor as in the quarry (`Pit`).

## Webs

`data/surfaces/spider_web.tres` is Web that never runs out, laid by a `FixedSurfaceLayer` (`webs.tscn`). It holds and slows people and burns. Giant spiders have the Web Walker advantage (`IgnoreStatusBehavior`, statuses.md): it neither holds nor slows them.

## Known issues

| ID | Issue |
|---|---|
| CAVE-1 | The way out to the quarry is a lit end of tunnel, not an opening with the quarry behind it. |
| CAVE-2 | A column can stand between the camera and a unit on the Well floor; the unit then shows only as an outline. |
| CAVE-3 | About 2 to 3 ms of GPU time more than the old cave (21 to 22 ms against 18.5 to 20 at 1280x720 on the dev PC). |
