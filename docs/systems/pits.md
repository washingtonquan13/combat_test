# Pits

**Files:** `systems/pit_system/`: `space.gd` (`Space`), `pit.gd` (`Pit`), `open_pit_effect.gd` (`OpenPitEffect`), `pit_targeting.gd` (`PitTargeting`), `mouth_light.gd` (`MouthLight`), `cutout_effect.gd`, `cliff_mouth.gd` (`CliffMouth`), `pit_wall`, `pit_lip` and `pit_shell` shaders, `pit_rock.gdshaderinc`, `pit_ground.tres`; `systems/world_system/layered_ground.gdshaderinc`
**Autoloads owned:** none.

## Purpose
A hole opened in the ground while the game runs. Units on it fall in, stand on its floor, and climb out by the ladder movement. Used by the spell Create Pit.

## Create Pit (`data/abilities/create_pit.tres`, Tiefling Wizard)
Pathfinder's spell with GURPS-style numbers.
- **Cast:** 15 m, attack action, 3 FP; 3 m wide. Aimed only where `Pit.fits`: fixed ground or floor of any kind (height map, box or mesh), at most 0.8 m of slope across the mouth, nothing fixed standing there (nor a low thing like a bench: `LOW_STEP`), no other pit in the same floor within 4 m (centre to centre), and a layer free (see Spaces).
- **Depth** comes from the caster's Spellcasting skill (`OpenPitEffect.depth_for`; untrained is plain IQ), the first spell to read it: 3 m, and one more for every two levels above 12, up to 6 m. FP cost is the same at every depth.

| Spellcasting | Depth | ST to jump out (measured in the quarry) | Fall, at 10 HP |
|---|---|---|---|
| to 13 | 3 m | 6 by the wall, 8 anywhere | none |
| 14-15 | 4 m | 9 | 1d6 |
| 16-17 | 5 m | 13 | 1d6 |
| 18 up | 6 m | 16 | 1d6 |

- **Falling in:** everyone on the mouth, any side, rolls Dodge (decided with the cast, `OpenPitEffect.resolve`). Made it: they leap to the nearest free ground beside it; none free, or cannot dodge (asleep, Downed): they fall. Fliers and those hanging on something are left alone. The fall hurts from 4 m (`ArcFlight.SAFE_FALL`).
- **Things on the mouth** fall in too: props and what rests on them, items lying there, the dead. Surfaces on it are gone (surfaces.md).
- **Climbing out** costs three quarters of the climber's own Move for a turn (`Ladder.turn_share`), so a slow unit can always do it.
- **Jumping out** is the ordinary Jump, unchanged: as in BG3 there is no jump height of its own, only the range by ST (measured straight, up included) and an arc that must clear the rim. Depth is what makes it hard.
- **Ending:** kept up for 2 FP a minute (`data/statuses/create_pit.tres`), one per caster. When it ends, or the caster dies, the floor rises and lifts everything out.

## Spaces (`space.gd`)
Everything is in a space: the ordinary world (`Space.WORLD`, 0), or a pit, by the pit's instance id. It is kept in the thing's `space` meta; `Space.of(thing)` reads it and only `Space.enter(thing, space)` changes it. Two things can stand at one place and share nothing, because they are in different spaces. So a pit can reach down into a room below without a hole in that room's ceiling, and neither knows of the other.

**The floor is not cut.** The ground's collision, its bake and its drawing stay whole. The mouth is the one way across.

- **Solidity:** each pit has a physics layer of its own (`Pit.layer`, one of `Space.LAYERS`, layers 24-29). `enter` swaps layer 1 for it, in the layer and mask of every body the thing has. Code that casts a ray for a unit asks with `Space.mask_in(space, mask)`.
- **Six at most overlapping.** Only pits whose boxes overlap (one under another) need different layers; pits apart share them. With all six taken, `fits` refuses a seventh.
- **Navigation:** a grid per pit, and the mouth is kept from walkers in the ordinary grid as a standing body is (navigation.md).
- **Surfaces and clouds:** grids per pit (surfaces.md).

| Question | Asked of |
|---|---|
| Which space is a point in, for who looks at it | `Space.of_point(point, seen_by)`: a pit, if they are in it or stand over its mouth; else the world |
| The same, when the player has pointed | `Space.meaning(space, what)`: the click's own space counts |
| What a unit could do from somewhere else | `Space.as_if(unit, space, what)` |
| First thing on a line between two known spaces | `Space.ray`, in pieces through the mouth (`pieces`) |
| First thing under the mouse, or straight down | `Space.pick` (interaction.md) |
| How far apart, is it heard | `Space.distance`, `Space.hears`: by the mouth |
| Can a hand, a blast or a blow get there | `Space.hand`, `Space.reaches`, `Space.blow_reaches` (abilities.md) |

New code that compares positions, or casts a ray on layer 1, has to ask one of these if a pit can be involved.

**Who changes space, and when**

| Who | When | Where |
|---|---|---|
| Units on the mouth as it opens | at once, then they fall | `Pit._drop_units` |
| Things on the mouth as it opens | one a physics frame | `Pit._drop_things`, `_physics_process` |
| Climbers | in: as they take one of its ladders; out: once off it, outside the mouth | `Pit._physics_process` |
| Fliers, crawlers | in: over the mouth, up to 0.5 m above the ground; out: outside the mouth, or 1.2 m above it | `Pit._physics_process` |
| Jumps, throws of a unit, shoves, falls | on landing; the curve is swept in the pit's space near the mouth (`Space.swept_in`) | `ArcFlight` |
| A flier coming down over the mouth | as it passes the mouth | `UnitMovement` (land) |
| Tumbling props, the dead | in: over the mouth; out: by the mouth alone | `Pit._physics_process` |
| Limbs of a limp body | each by itself, its mask only, so a body can lie half over the edge | `Pit._take_limbs` |
| Items in flight | where their curve crosses the mouth | `GroundItem` |
| What is summoned, put down, dropped or spilled | the space of the place, or of what it came out of | the effect, `Carried`, `GroundItem`, `Breakable` |
| Party members who travel | back to the world | `PartyManager` |

## How it works
- **Opening:** `open()` measures the ground round the mouth, builds the shaft (a StaticBody3D on the pit's layer), places the ladders, registers its grid (`NavigationGrid.register_space`) and lets fall what stood there. The meshes are made on another thread.
- **Way out:** up to eight `Ladder`s with `shown = false`, each only where the ground at its top is level with the pit. `Ladder.base_space` is the pit; the top is in the world. Routes, preview, AI and clips are the ladder's own. Fliers go through the mouth and crawlers over the rim without one (`UnitMovement._through_mouth`).
- **Falling:** `ArcFlight.fly`, so its fall damage rule holds (none under 4 m).
- **Closing** (`close()`): the ladders stop working and its surfaces go. The floor rises over 1.5 s with whoever and whatever is there; one still in the air is waited for and lifted after. Then everyone is put on the ground over it, back in the world (`_let_everyone_out`), and the shaft and its grid are freed. Leaving the tree any other way lets everyone out the same.
- **Not saved:** what is in a pit is saved on the ground above it (`Pit.out_of`).

## Picture
- **The mouth:** `CutoutEffect`, a CompositorEffect before the transparent pass, resets the depth of whatever lies within 0.3 m of the ground inside the mouth (stones and tufts go too), so what is drawn later shows: the shaft and what is in it (`_draw_late`: transparency 0.002, and their shaders swapped behind the material's RID for copies that write depth; `Pit.prepare` makes those during the cast). An unseen shell hides the shaft from every side but the mouth. From below the floor the ceiling is whole.
- **What it is cut through** (2026-12-27): `pit_ground.tres` holds the scanned textures, tiles and tints: soil with stones, rock, rubble on the bottom. The top is the ground the pit was opened in: `Pit._take_the_ground` asks Terrain3D for the texture and tone that most of the edge shows (rock there: no soil under it). Any other floor breaks off as a 0.25 m grey slab. `_into_rock` says where the rock starts, about 1 m down and uneven; the wall's shape (`_set_back`: slumped soil, rock in blocks, up to 0.3 m behind the edge, inside `SHELL`) and its paint both go by it. The look only: the solid shaft is as it was. The material is loaded in `Pit.prepare`, while the spell is cast.
- **`layered_ground.gdshaderinc`** is the shared part, for any surface Terrain3D can't be (walls, roofs, holes): Terrain3D's height blend and its texture packing, laid on from three sides. Only pits use it so far.
- **A mouth in a cliff** (`CliffMouth`, 2026-12-27; the quarry's way into the spider cave): the same `CutoutEffect`, laid on its side. The cliff's mesh and collision stay whole, so nobody walks in: it is the look of a way out, and the exit's own collider takes the click. It reads the cliff's heights from Terrain3D's data, cuts a slab that follows them (0.35 m in front, 2.6 m behind) and makes 11 m of bent tunnel that starts on the cliff. The edge is `corners` plus noise; the hover outline (`opening`, an `ExitOpening`) takes the same edge. A lamp on render layer 9, which only the tunnel is on, brings the daylight in: as strong as the sun or moon is now. Terrain3D's own holes were tried on the same mouth: they drop whole 0.25 m grid points, which on a 75 degree cliff is about a metre of height each, so the edge comes out as spikes. They do open the collision, so a tunnel to walk into needs them.
- **One effect for each world** (`CutoutEffect.shared(world)`): areas can stay loaded behind the one shown, and a camera must not draw another area's holes.
- **Layers:** each pit has a render layer too (`Space.LOOKS`, render layers 3-8, matched to its physics layer). Its walls, who and what is in it, and the lights they carry are on that layer alone. Lamps outside and decals of the room below leave it out, and no lamp outside casts the shadow of anyone in it (`_keep_out`).
- **Light from outside** (`MouthLight`): the floor over a pit is whole for the lamps too, so it would shade all of it. The four strongest lamps at the mouth, the sun counted, have a twin each on the pit's layer alone. It shines past the collar, a floor with the mouth in it that casts shadows and is never drawn. The sun's twin is a spotlight 15 m off with no falloff. Rays from the mouth to the lamp say how much of a twin's light to give (walls, cliffs); leaves have no collision and don't count.
- **Background light** (`MouthLight._dark`): a ReflectionProbe that sees nothing, on the pit's layer alone, takes the place of the background light the more the deeper (none is left 3.5 m down), whatever makes it: flat light, the sky, SDFGI or Emberlight. Its colour is a small part of what shines in, sent back by the rock, so a pit without sun or lamps over it is black at the bottom.
- **Light from inside** (`MouthLight.add_inside`): the two strongest lights in the pit (carried, or of a fire or other surface in it) have a twin each for the world outside: a spotlight where the lamp is, turned to the mouth and just wide enough for it, past the same collar, so its patch on a ceiling has the mouth's outline. Its shadow bias is a little under zero: it lights none of what shades it, and floor touching the collar stays dark. A wide faint light in the mouth (`_glow`) stands for what the lit walls send out. Both show only while the camera is over the floor, so none of it is seen in the room below. A character's own rig lights are left out.
- **What hangs from the pit** (surfaces, clouds: `_dress_what_hangs_here`) is on the pit's layer too: its lights and decals leave the room below alone. Heat haze is not drawn in a pit: it bends the engine's copy of the screen, where the mouth is still floor.
- **The depth copy:** `CutoutEffect` also writes the pit's walls into the engine's copy of the depth inside the mouth, so flames, fog and soft particles measure against them.
- **Fog of war:** what shows through a mouth is as dark as the floor at the mouth (`sight_darken.gdshader`, `Pit.mouths_in`, up to 8).
- **Someone in the room below** who stands behind the pit as the camera sees it is not drawn (`_leave_out`).
- **X-ray:** the silhouettes' depth picture is told where the mouths are, up to 8, so a unit seen through a mouth is in view and one behind its rim shows as a silhouette (camera.md).

## Known issues
| # | Issue | Status |
|---|---|---|
| PIT-1 | Only height map ground (the quarry); box and mesh floors were refused. | FIXED: the floor is not cut, any flat fixed floor works |
| PIT-2 | Opening rebuilt the whole ground tile in one frame. | FIXED: the ground is not touched |
| PIT-3 | Surfaces and items on the mouth stayed in the air. | FIXED: items fall in, surfaces go |
| PIT-4 | Not in a save: who was in it comes back on the ground above (`Pit.out_of`) and the spell is over. Pits close on load. | BY DESIGN |
| PIT-5 | Emberlight was untried with pits: it hid the hole and lost those who fell in. | FIXED: `ember_world.gd` runs the camera's own passes after its own, its shader copies write depth (so `_keeps_depth` leaves them be), and it leaves out what is in a pit |
| PIT-6 | Two pits in one floor cannot touch: the second is refused. The user wants a rule for it later. | LATER |
| PIT-7 | The gap uses the compositor of the current camera; a camera's own compositor replaces the area's. | OPEN |
| PIT-8 | The AI never casts Create Pit. It fights into, out of and round pits (ai.md). | OPEN |
| PIT-9 | From the normal camera the near rim hides whoever stands at the bottom of a 4 m pit. Their x-ray silhouette shows. | OPEN |
| PIT-10 | The shade of leaves and other things without collision does not reach into a pit, so its sunlit wall is too bright beside a bush. | OPEN |
| PIT-11 | A big crate thrown up out of a 4 m pit can fall back in though the preview says the way is clear. | OPEN |
| PIT-12 | Fire or fog in the room below may show in the shaft's picture. | OPEN, not confirmed |
| PIT-13 | A 3 m wide pit has room for two or three people. | OPEN |
| PIT-14 | `Space.of_point` counts anyone from 1 m under the mouth upward as over it, so one who clings under that floor, within 1 m of it, can look in. | OPEN |
| PIT-15 | Water effects that bend what is behind them read the engine's copy of the screen, which still has the floor over the mouth. | OPEN |
| PIT-16 | Lights of projectiles and explosions hang from the scene, not the pit: in a pit they still light the room below and get no twin. | OPEN |
| PIT-17 | A fire in a pit leaves a barely visible grey tint on the floor in front of the near rim. Cause not found. | OPEN |
| PIT-18 | Plants taller than 0.3 m that grow where the mouth opens stay in the air over it. | OPEN |

## Tests
None in the suite yet. Local only: `reports/cutout_lab/spell.sh` casts it headless in the quarry (dodge, props, climb price, jump, save, two pits, closing), `cast.sh` films it. The probes beside them (`clicks`, `blasts`, `bodies`, `movers`, `ai_pit`, `notice`, `camera`, `pit_surfaces`) each try one side of the spaces.
