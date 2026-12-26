# Pits

**Files:** `systems/pit_system/`: `pit.gd` (`Pit`), `open_pit_effect.gd` (`OpenPitEffect`), `pit_targeting.gd` (`PitTargeting`), `cutout_effect.gd`, `pit_wall`, `pit_lip` and `pit_shell` shaders, `pit_rock.gdshaderinc`
**Autoloads owned:** none.

## Purpose
A hole opened in the ground while the game runs. Units on it fall in, stand on its floor, and climb out by the ladder movement. Used by the spell Create Pit.

## Create Pit (`data/abilities/create_pit.tres`, Tiefling Wizard)
Pathfinder's spell with GURPS-style numbers.
- **Cast:** 15 m, attack action, 3 FP; 3 m wide. Aimed only where `Pit.fits`: height map ground, at most 0.8 m of slope across the mouth, nothing fixed standing there, no other pit.
- **Depth** comes from the caster's Spellcasting skill (`OpenPitEffect.depth_for`; untrained is plain IQ), the first spell to read it: 3 m, and one more for every two levels above 12, up to 6 m. FP cost is the same at every depth.

| Spellcasting | Depth | ST to jump out (measured in the quarry) | Fall, at 10 HP |
|---|---|---|---|
| to 13 | 3 m | 6 by the wall, 8 anywhere | none |
| 14-15 | 4 m | 9 | 1d6 |
| 16-17 | 5 m | 13 | 1d6 |
| 18 up | 6 m | 16 | 1d6 |

- **Falling in:** everyone on the mouth, any side, rolls Dodge (decided with the cast, `OpenPitEffect.resolve`). Made it: they leap to the nearest free ground beside it; none free, or cannot dodge (asleep, Downed): they fall. Fliers and those hanging on something are left alone. The fall hurts from 4 m (`ArcFlight.SAFE_FALL`).
- **Props and the dead** on the mouth fall in by their own physics (`MovableProp.let_go`, `Corpse.fall_again`).
- **Climbing out** costs three quarters of the climber's own Move for a turn (`Ladder.turn_share`), so a slow unit can always do it.
- **Jumping out** is the ordinary Jump, unchanged: as in BG3 there is no jump height of its own, only the range by ST (measured straight, up included) and an arc that must clear the rim. Depth is what makes it hard.
- **Ending:** kept up for 2 FP a minute (`data/statuses/create_pit.tres`), one per caster. When it ends, or the caster dies, the floor rises and lifts everything out.

## How it works
- **Ground:** `open()` gives each HeightMapShape3D tile it lies on a copy with a gap for every pit open in it (`_tiles_cut` keeps the original) (NaN: no ground for Jolt and the navigation grid alike), adds a solid shaft (StaticBody3D) and calls `NavigationGrid.invalidate_region`. `close()` lifts whoever is inside and puts the tiles' own shapes back.
- **Way out:** up to eight `Ladder`s with `shown = false`, each only where the ground at its top is level with the pit. Routes, preview, AI and clips are the ladder's own.
- **Falling:** `ArcFlight.fly`, so its fall damage rule holds (none under 4 m).
- **Picture:** `CutoutEffect`, a CompositorEffect before the transparent pass, resets the depth of whatever lies within 0.3 m of the ground inside the mouth (stones and tufts go too), so what is drawn later shows: the shaft and the units in it (`_draw_late`: transparency 0.002, and their shaders swapped behind the material's RID for copies that write depth). An unseen shell hides the shaft from every side but the mouth. About 0.1 ms in the lab scene.

## Known issues
| # | Issue | Status |
|---|---|---|
| PIT-1 | Only height map ground (the quarry). Box and mesh floors (the shelter) are refused. | OPEN |
| PIT-2 | Opening takes one frame of about 57 ms (was 130), measured headless; the ground tile is rebuilt whole. | OPEN |
| PIT-3 | Surfaces (grease, water, fire) and dropped things that are not props on the mouth do not fall in. | OPEN |
| PIT-4 | Not in a save: who was in it comes back on the ground above (`Pit.out_of`) and the spell is over. | BY DESIGN |
| PIT-5 | Emberlight also swaps material shaders; the two together are untried. | OPEN |
| PIT-6 | Two pits that overlap are not one pit. The user wants a rule for it later. | LATER |
| PIT-8 | The AI neither casts it nor plans around it; its routes do use the way out. | OPEN |
| PIT-7 | The gap uses the compositor of the current camera; a camera's own compositor replaces the area's. | OPEN |

## Tests
None in the suite yet. Local only: `reports/cutout_lab/spell.sh` casts it headless in the quarry (dodge, props, climb price, jump, save, two pits, closing), `cast.sh` films it.
