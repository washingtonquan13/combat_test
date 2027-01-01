# Emberlight (bounced light and reflections)

**Files:** `systems/light_system/ember_world.gd`; the add-on `addons/emberlight/` (passes, reflections, its own README) and `addons/emberlight_map/` (the library with the map of the room)
**Autoloads owned:** none. GameSettings makes and frees the one node.

## Purpose
On by default (LOW), in every area, indoors and out. Light that comes back from walls, the ground and the sky replaces the area's flat ambient light and Godot's own bounced light (SDFGI); on HIGH smooth surfaces mirror the room too. It does not own lamps, the sun, the sky, materials or environments: it reads them.

## State it owns (source of truth)
| State | Where | Persisted? (save key) |
|---|---|---|
| OFF, LOW (bounced light), HIGH (reflections too), ON_SCREEN or ON_SCREEN_HIGH (the same two without the map, see "On screen only") | `GameSettings.global_illumination` (settings.md) | `[display] global_illumination` in settings.cfg, default LOW |
| `ambient_floor` (1.0): how much of the flat ambient stays where no other light comes. 1: an unlit room is as dark as without Emberlight. It gives way where light arrives | ember_world.gd | no |

## Derived / cached state
- **The map:** every solid mesh of the area as triangles with one colour a surface (`_place_geometry`), made when it starts. A piece whose transform changes (a door, a dragged crate) is handed over anew each frame and put back after `SETTLE` seconds at rest. A freed node is taken out. Materials with cut-out holes (leaves, grass, fences) are not in it, nor are thin modelled strands such as grass blades (`_is_strands`): in cells of 20 cm they became solid blocks and made black blotches.
- **Leaves (`EmberWorld.leaves_in_map`, on since 2026-12-31):** trees and bushes made of cut-out cards go into the map as haze, not as surfaces: how much leaf there is in each cell, and its colour. A ray grows thinner on its way through and picks up the light on the leaves (`leaf_march`, `leaf_over` in `map.glslinc`). How much sun gets to a leaf is worked out once for each cell of the map and kept 8 to 15 frames (`leaf_sun`); the cells widen with distance, or far rays never share an answer. `_leaves` takes the nearest version of a plant only, and `_cut_out` finds the picture that cuts the holes. The library measures the leaf area once a mesh (`add_leaves`) and paints the cells on the same thread as the colours. The switch is read when an area's light is made ready. Against path-traced pictures of a dense test wood the bounced light on the ground went from 1.05 to 1.85 times too bright to 0.99 to 1.01. Cost at 1600 x 900: about 4 ms a frame on the overworld from the normal camera (15.8 to 20.0), 1.6 to 2.6 ms in the test wood; first start on a machine about 3 s longer while the driver prepares the shaders. Left out: plants under `SCATTER_SIZE` (grass), the shades a plant's material or instance puts on its leaves, plants that move or are taken away (single ones stay where they stood), and plants painted with Terrain3D's instancer, which are no nodes.
- **Scattered things** (MultiMeshes of `SCATTER_SIZE` or more: rocks, trunks): only those within the map's reach, in squares of `PATCH` metres that come and go with the camera (`_feed_scatter`). Where a group's things stand has to come from the card. `_ask_places` asks with `buffer_get_data_async` and the answer arrives some frames later (`_take_places`). Never use `MultiMesh.get_instance_transform()` here: its first call for a group holds the game until the card has finished everything, 10 to 30 ms each in the quarry raid (measured 12-31: scripts 30 ms a frame while loading, 7.6 since). The overworld has 58,000 groups, so a small one is asked for when the map first gets there.
- **The ground:** Terrain3D as tiles of `GROUND_TILE` metres with one colour each, worked out on worker threads (`_place_ground`). The heights they read belong to the terrain, so when it leaves the tree the threads are stopped and waited for first; before that, leaving an area while its light was being made ready could crash the game. Its heights are the ones drawn, displacement included: Terrain3D works those out (`bake_displacement`, our patch, quarry_ground.md). With the stored heights, dips drawn lower counted as buried and went black.
- **The sun or moon:** the strongest DirectionalLight3D, read every frame. **The sky:** read back from the card (`sky_bake_panorama`, 128 x 64) into a small cube when the sun or the ambient light has changed, and once more 3 s later, because Godot draws its cubemap over several frames. What is shown glides to each new reading, a small share ten times a second (`_glide`): taken at once, a reading near sunset was a visible step. A jump of the sun (over 2°: a time-lapse, a skip) is taken at once.
- **Seen from high up** (the overworld) the map's cells and the store's points are up to 4 times as wide (`_scale`).
- **People:** the nearest `MAX_PEOPLE` visible units, one capsule a limb read from their bones each frame (`LIMBS`), one mean colour a body.
- **Lamps:** read every frame from the area's OmniLight3Ds, so a lamp that dims, moves or goes out is followed. The nearest `MAX_LAMPS`.
- **Shaders:** a changed copy of each material's shader, kept for the session once made (`_made`), so switching and travelling do not compile them again.

## On screen only
Settings, Display, Global illumination: "Low, on screen" and "High, on screen" (`EmberWorld.on_screen`, built 2026-12-31). Only the picture gives light back. There is no map, no store, no lamps, bodies, plants or ground handed over, and the library is not needed. The full version stays beside it until the two have been compared indoors.

What a ray meets that the picture does not show (`OffScreen.FILL` in the effect, `FILL` in its shaders):
- **Off the picture, upwards:** the sky cube. An area without a sky gets its flat ambient light instead (`_flat_ambient`, the colour it has without Emberlight), the same all round: shelter floors and every area on `combat_environment.tres` (0.09, 0.10, 0.13), spider cave (0.32, 0.36, 0.42) x 1.6. Nothing is set up per area.
- **Off the picture, below the horizon; behind something; on a side the picture does not show:** an unseen surface, which gives back 0.3 of the light the place itself had a frame ago (the share the full version takes for leaves). What a ray passes behind is taken to be as deep as it is wide on the picture along the ray, so a house blocks it and somebody standing far in front does not.

Reflections are AMD's on-screen ones, with the sky or that flat light for what is not on the picture, behind houses too.

Quarry, 1920 x 1080, bounced light against the full version: 1.59 times as bright when every unseen direction was sky, 1.35 now (under eaves 2.55 to 1.44, house wall 2.20 to 1.46, bushes 2.27 to 1.43). Ground in the shadow of something off the picture stays 1.38 times too bright: the picture does not know what stands there. In the shelter bounced light is about 0.4 of the full version's, because lit walls and ceilings out of view give nothing back.

## Public surface
- **Calls in:** GameSettings `_apply_global_illumination`; going between any two of them makes the node anew, and the old one's memory is given back before the new one takes any.
- **Signals in:** WorldManager `world_focused` (start), `world_loading` (let go); SceneTree `node_added` (materials of new things, only while on).
- **Signals out:** none. `left_out` lists the materials that could not take part, and why.

## How the materials take part
No material, resource or node is changed. `RenderingServer.material_set_shader` puts the changed copy behind the material's RID: the same code plus one call at the end of `fragment()`. Its values stay where they are, and changes the game makes to them still arrive. When Emberlight lets go the original goes back. A StandardMaterial3D does not say which shader it uses; Godot hands it to any node in the group `_native_shader_source_visualizer` (`_shader_of`), one a frame.

Water and glass (see-through, roughness under 0.6) take another call, `ember_clear`: the light belongs to what lies behind them, but it tells how much of the sky the place sees, so a stream in a gorge does not mirror a sky it cannot see. Rough see-through things (hair) keep Godot's light. Left out: unshaded shaders and those that only add or take (X-ray, path lines, sight darkness).

On LOW a rough surface mirrors the bounced light instead of the open sky (`ember_rough_only`); without that, walls in shade turned grey-blue.

**Other 3D views** (a screen with a world of its own) can share materials with the area, and the changed copy would light them from the picture of the area. A view of another size is told apart by that. A full-screen one must have `OWN_LIGHT_LAYER` (1 << 30) in its camera's `cull_mask`; the character creator's does (2026-12-28, the level showed as a ghost on its wall when levelling up).

## Assumptions and invariants
- Any part missing or failing (library, script, include, shader, video memory) only leaves it off, with one warning. It asks the card for `ROOM_NEEDED` MB first, because the engine itself goes down when an upload finds no memory.
- How much it shows depends on how light the surfaces are. The shelter's walls use `world/shelter/shelter_wall.tres` (light, 12-24): with it lit parts are 7-13 % brighter, against 4-6 % with the old dark grid.
- The picture is kept before see-through things are drawn: SightMask's darkness is one of them and would otherwise count as dark walls.
- SDFGI and SSIL on the area's Environment are switched off while it runs and put back after (`_hush`); Godot would write over its light or add it twice. SkyDriver gives the ambient light to the sky's cubemap while SDFGI is on and to the Environment while it is off, and steps at once when that changes (sky.md). VoxelGI and reflection probes must not reach the area (the pits' own probes do not).

## Lifecycle
Off: no node, no passes, no changed shader. On: starts a few frames after an area gets the focus, frees everything when another area loads. Nothing of it is in a save.

Getting ready is spread over many frames, in the light the area had: at most `BUDGET` ms of script a frame (`BUDGET_UNSEEN` behind a black screen), a few shaders a frame, the map painting itself on its own thread. Then all of it changes in one frame. Measured 12-26: quarry about 10 s the first time after an update (Godot compiles the shaders; up to 18 s seen) and 6 s after that, overworld 17 and 6 s, small areas 1 to 2 s; the change itself 0.1 to 0.2 s in the quarry and overworld.

## Cost
RX 5700 XT, 1280 x 720, 12-26, on the card: quarry 5.5 ms more than with SDFGI (about 17 to 22), overworld 4.2 ms (2.5 to 6.7). Video memory: about 320 MB more; in the quarry none, since SDFGI's goes.

At 1920 x 1080 in the quarry, standing, 12-31: about 11.0 ms for all passes: rays that go on alone (`own`) 3.3 (6.3 before they stopped fanning out into four, `fan_below`), rays through the map (`far`) 2.7, the store 2.2, the map 1.2. Remembering whether a light reaches a surface (`map_reach`) saved 0.5 of it, and light lingers a few frames longer after a door shuts. Leaves are about 4 of it (5.5 before `leaf_sun`).

On screen only, same place: 1.30 ms (rays 0.57, `resolve` 0.47, `prepare` 0.12, `keep` 0.10) against 10.7 to 10.9; overworld 1.3 against 7.3, shelter 0.9 against 7.1, spider cave 0.6 against 5.5. Its reflections add 3.9 ms in the shelter, 1.6 in the overworld and 1.4 in the cave. Ready 3 to 7 s after switching in the quarry (the full version about 40), and 13 s after the quarry first shows when the game starts with it, against 22 to 32. Video memory: about 280 MB less.

## Known issues
| # | Issue | Evidence | Status |
|---|---|---|---|
| EMB-1 | Only OmniLight3D and at most 16 of them, plus the sun. A spot light's bounce is only known where the camera sees it. B7 has 22 lamps; the farthest are left out. | `_lamps` | NEW |
| EMB-2 | Meshes that join after the start (dropped loot, spawned props) take light but are not in the map. | `_place_geometry` | NEW |
| EMB-3 | A StandardMaterial3D that switches a feature on or off meanwhile gets Godot's own shader back until the area is entered again. | `_take` | NEW |
| EMB-4 | With the whole machine out of memory the engine can still go down while it starts. | `_room_on_the_card` | NEW |
| EMB-5 | Once the game went down while Emberlight was switched off and on again at once, with another program drawing on the same card. Fourteen repeats did not bring it back; cause unknown, short memory suspected. | — | NOT REPRODUCED |
| EMB-6 | When there is too little video memory it stays off although the setting says Low or High; only the console says so. | `_give_up` | NEW |
| EMB-7 | Untried with pits. | `_hang_on`, `_changed`, `_in_a_pit` | FIXED: the camera's own passes run after these, the shader copies write depth, and what is in a pit is neither in the map nor among the moving things. A pit's bounced light is the light at its mouth, fading with depth (pits.md) |

| EMB-8 | HIGH stops the game for about 3.5 s the first time it starts in a large area. Thought to be Godot compiling the shaders again with motion vectors, which the reflections need. | — | NEW |
| EMB-9 | Grass and leaves take the light but are not in the map, so they neither block nor colour it off screen. | `_has_holes`, `_leaves` | Trees and bushes: FIXED (`leaves_in_map`). Grass and Terrain3D-painted plants: open |
| EMB-10 | On screen only: light changes at the picture's edges as lit things come into view or leave it, and a room lit from out of view is darker than in the full version. Inside a building that stands in an area with a sky, directions off the picture still count as sky. | `gather.glsl.txt` | NEW, lies in the method |

## Tests
None of its own; every_script_parses covers the scripts. It needs a graphics card, so headless runs never make it.
