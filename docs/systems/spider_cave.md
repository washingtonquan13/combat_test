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

## The columns

The two columns in the Well (`COLUMNS` in `cave_volume.py`) are bodies of their own in `rock.scn` (`Column1`, `Column2`, each with its mesh under it), so the camera's `WallCutaway` fades one that stands in front of a party member. They still block units, paths and sight. `columns()` cuts them out of the rock 0.2 m over the floor and closes the rock behind them with lids, which are drawn but not solid; a scrap of one shows beside `Column2` at floor level. The rest of the rock never fades.

## The way out

The rock stops at `MOUTH_Z`, where the tunnel is open. `LevelGeometry/Outside` (`outside_view.gd`, `outside_view.gdshader`) is a sheet in the gap's own shape, seen only from inside, that shows the real quarry from its cave mouth. Nothing stands behind it: each pixel follows the camera's ray out to the ground or a dome (8 m) and looks up what was seen there, so the view shifts behind the gap.

- **Pictures:** nine hours of the day in `outside_pictures.jpg` (imported as a Texture2DArray, one strip an hour), blended by `GameClock.hour()`. Made by `tools/cave/outside_pictures.py` from four square 90 degree views an hour, taken 1.6 m over the quarry at (-14, 3.5, -74.6) with the sky pinned to that hour and Emberlight on.
- **Daylight:** the lamp in the mouth and the shaft through the roof are scaled and tinted by the hour from `light`, the average of each picture (18:00 toned down by hand), so the cave is darker at night. Their energy in the scene is for noon.
- **Outline:** the way out's mouse-over shape (`QuarryExit/Opening`) is taken from the sheet when the area loads.
- The bake writes the sheet (`outside_sheet.res`) from the gap's outline.

## Webs

`data/surfaces/spider_web.tres` is Web that never runs out, laid by a `FixedSurfaceLayer` (`webs.tscn`). It holds and slows people and burns. Giant spiders have the Web Walker advantage (`IgnoreStatusBehavior`, statuses.md): it neither holds nor slows them.

## Known issues

| ID | Issue |
|---|---|
| CAVE-1 | The pictures in the way out are still: they don't follow changes to the quarry, or its weather and people. Take them again after reshaping the ground round the mouth. |
| CAVE-2 | A ledge or slope of the cave itself between the camera and a unit still hides it (its outline shows). Only the two columns fade. |
| CAVE-3 | About 2 to 3 ms of GPU time more than the old cave (21 to 22 ms against 18.5 to 20 at 1280x720 on the dev PC). |
