# Pits

**Files:** `systems/pit_system/`: `pit.gd` (`Pit`), `cutout_effect.gd`, `pit_wall`, `pit_lip` and `pit_shell` shaders, `pit_rock.gdshaderinc`
**Autoloads owned:** none.

## Purpose
A hole opened in the ground while the game runs. Units on it fall in, stand on its floor, and climb out by the ladder movement. First step of a Create Pit spell; **no spell, item or area uses it yet.**

## How it works
- **Ground:** `open()` gives each HeightMapShape3D tile it lies on a copy with a gap (NaN: no ground for Jolt and the navigation grid alike), adds a solid shaft (StaticBody3D) and calls `NavigationGrid.invalidate_region`. `close()` lifts whoever is inside and puts the tiles' own shapes back.
- **Way out:** up to four `Ladder`s with `shown = false`, each only where the ground at its top is level with the pit. `climb_cost` is their `required_move`. Routes, preview, AI and clips are the ladder's own.
- **Falling:** `ArcFlight.fly`, so its fall damage rule holds (none under 4 m).
- **Picture:** `CutoutEffect`, a CompositorEffect before the transparent pass, resets the depth of whatever lies within 0.3 m of the ground inside the mouth (stones and tufts go too), so what is drawn later shows: the shaft and the units in it (`_draw_late`: transparency 0.002, and their shaders swapped behind the material's RID for copies that write depth). An unseen shell hides the shaft from every side but the mouth. About 0.1 ms in the lab scene.

## Known issues
| # | Issue | Status |
|---|---|---|
| PIT-1 | Only height map ground (the quarry). Box and mesh floors (the shelter) are refused. | OPEN |
| PIT-2 | Opening takes about 130 ms, one visible hitch. | OPEN |
| PIT-3 | Crates and props on the mouth stay in the air; nothing refuses a blocked spot. | OPEN |
| PIT-4 | Not in a save. | OPEN |
| PIT-5 | Emberlight also swaps material shaders; the two together are untried. | OPEN |
| PIT-6 | Two pits that overlap are not one pit. The user wants a rule for it later. | LATER |
| PIT-7 | The gap uses the compositor of the current camera; a camera's own compositor replaces the area's. | OPEN |

## Tests
None yet. `reports/cutout_lab/walk.sh` (local only) walks a unit through falling, climbing out, going back in and closing.
