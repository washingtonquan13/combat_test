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
`VitruvianBody` makes a `hair_wind.gd` beside the hair's springs. The springs are `HairSprings` (`addons/hair_springs`, compiled; 2026-12-31), which moves the locks by the rules of Godot 4.4's SpringBoneSimulator3D for a tenth of its cost: that one asked where every capsule of the body is again for every joint. `HairBody.take_over` hands it the baked SpringBoneSimulator3D's settings and leaves that node at rest as the record of the bake. `HairSprings.blow` adds the wind to each lock's gravity, in the hair skeleton's own space, and `rows` gives the guides' shader its bones. The push grows with the square of the speed, is stronger for stiff hair (or braids would hang like wire), is scaled by the hairstyle's own `wind` in `hair_swing.json` (1 when absent, less for heavy twists) and tumbles a little differently on each lock. Hair further than 18 m from the camera is left hanging.

## Depends on
SurfaceManager (fire cells), WorldManager (which world a body is in), SkyPainting (direction).

## Assumptions and invariants
- The clock is physics ticks, so gusts are the same at any frame rate.
- What spawns an explosion places it after adding it, so the blast is told at the end of the frame.

## Feathers and groomed hair (2026-12-26)
- `feather_air.gd` sits under a feathered skeleton and tells `feathers.gdshader` / `wing_feathers.gdshader` the wind at the body and how fast each part under the feathers moves.
- Hair marked `groomed` in `hair_swing.json` was shaped hanging: `hair_wind.gd` leaves its own weight out, and only wind and movement bend it.

## Hair of single thin cards (2026-12-28, not worn in the game yet)
- The rules by which hair moves in the shader are in `tools/body_lab/godot/hair_moves.gdshaderinc`, shared by the sheets (`hair_sheets_v2.gdshaderinc`) and the guides below.
- `hair_guides.gd` swings about 1,500 guide hairs once a frame in a small off-screen picture (`tools/body_lab/hair/hair_guides.gdshader`); each of the hundred thousand hairs reads how far its two nearest guides have gone. `hair_strands_wind.gd` tells `guides` the wind like it tells `parts`.
- `round_head` (wind goes round a head, not through it) stands in `addons/hair_springs/src/hair_springs.cpp` and in the shader, and must stay the same in both.
- `hair_wind.gd` `pressed`: the share of a wind lost on hair it blows straight against the head. `most_a_metre`: the most push a lock takes for each metre it is long, so short hair does not fold over flat. The guides' material has the same two. Both are 0 for all hair worn today, which moves as before.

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
