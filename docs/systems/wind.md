# Wind

**Files:** `systems/wind_system/wind.gd` (the answer), `systems/wind_system/wind_zone.gd` (an area's wind), `systems/unit_system/hair_wind.gd` (hair that listens)
**Autoloads owned:** none; `Wind` is static.

## Purpose
How the air moves at a place, for whatever should look blown about. It is looks only: no rule may read it. Today only hair on the Vitruvian people listens.

## State it owns (source of truth)
| State | Where | Persisted? |
|---|---|---|
| The WindZones in the tree | `Wind._zones` | no, each zone adds and removes itself |
| Blasts still travelling | `Wind._blasts` | no, gone in about a second |

## Derived / cached state
Heat over fire is not stored: `Wind.fire_at` asks SurfaceManager which cells near the feet burn. `hair_wind.gd` asks 5 times a second and eases between answers.

## Public surface
- **`Wind.at(world, place)`**: metres a second from zones and blasts. Worlds are apart: a gust in the quarry is not felt in another resident area.
- **`Wind.fire_at(context, feet, height)`**: hot air over burning ground; costs surface lookups, so not every tick.
- **`Wind.blast(world, centre, radius, speed)`**: air thrown outward, with a front that arrives later further away and reaches 2.5 radii. While it passes, the area's own wind is pushed aside, so a blast is as strong against the wind as with it. `fireball_blast.gd` calls it (Explosive Fireball).
- **`WindZone`**: put one in an area's scene. `speed` (3 a breeze, 8 fresh, 14 a storm), `gusts`, `size` for a box or zero for everywhere. With `clouds` set to the area's SkyPainting it blows the way the clouds go. No zone means still air. The quarry has one at 4.5; the shelter has none. A storm is the same zone with a higher speed.

## How hair takes it
`VitruvianBody` makes a `hair_wind.gd` beside the hair's springs. Godot 4.4's SpringBoneSimulator3D has no outside force, so the wind is added to each lock's gravity, turned into the hair skeleton's own space. It goes on the joints' own gravity (`set_individual_config`): setting a whole lock's gravity restarts that lock's simulation, and doing so every tick leaves it no momentum. The push grows with the square of the speed, is stronger for stiff hair (or braids would hang like wire), is scaled by the hairstyle's own `wind` in `hair_swing.json` (1 when absent, less for heavy twists) and tumbles a little differently on each lock. Hair further than 18 m from the camera is left hanging.

## Depends on
SurfaceManager (fire cells), WorldManager (which world a body is in), SkyPainting (direction).

## Assumptions and invariants
- The clock is physics ticks, so gusts are the same at any frame rate.
- What spawns an explosion places it after adding it, so the blast is told at the end of the frame.

## Feathers and groomed hair (2026-12-26)
- `feather_air.gd` sits under a feathered skeleton and tells `feathers.gdshader` / `wing_feathers.gdshader` the wind at the body and how fast each part under the feathers moves.
- Hair marked `groomed` in `hair_swing.json` was shaped hanging: `hair_wind.gd` leaves its own weight out, and only wind and movement bend it.

## Lifecycle
Nothing to save or reset.

## Known issues
| # | Issue | Evidence | Status |
|---|---|---|---|
| WIND-1 | Nothing raises the wind when a storm comes; there is no weather yet | `wind_zone.gd` | OPEN |
| WIND-2 | Only the fireball pushes air. Lightning, thrown bodies, fast projectiles do not | `fireball_blast.gd` | OPEN |
| WIND-3 | Grass, cloth and smoke do not listen (feathers do: `feather_air.gd`) | — | OPEN |

## Tests
`tests/project/test_wind_moves_hair.gd`: still air, a blast's arrival and end, hair blowing downwind whichever way the head faces, and hanging again after.
