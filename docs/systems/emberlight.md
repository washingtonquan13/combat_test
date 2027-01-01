# Emberlight (bounced light and reflections)

**Files:** `systems/light_system/ember_world.gd`; the add-on `addons/emberlight/` (passes, reflections, its own README)
**Autoloads owned:** none. GameSettings makes and frees the one node.

## Purpose
On by default (LOW), in every area, indoors and out. Light that comes back from walls, the ground and the sky replaces the area's flat ambient light and Godot's own bounced light (SDFGI); on HIGH smooth surfaces mirror the room too. It does not own the sun, the sky, materials or environments: it reads them.

Only the picture gives light back: what the camera sees of lit walls, people and leaves. Until 2026-12-31 a map of the area (AMD Brixelizer) answered for what is out of view; it cost about 10 ms more in the quarry and is gone.

## Stored light

`addons/stored_light`, since 2026-12-31: what the picture does not show gets its light from a grid of spherical harmonics (three bands) instead of the sky or a flat colour. Only areas with a file in `world/stored_light/` have it: so far shelter floor 1. The file says what each point sees; the light itself is worked out anew in the same frame whenever a lamp or the sky changes, from whatever lamps there are, so lamps that move or are born in play count too. Floor 1 against path tracing: bounced light 0.92 to 1.04 of the right brightness, mean error 15 to 18 %; without it 0.21 to 0.28 and 75 to 80 %. Up to 0.5 ms in frames where lamps change, nothing otherwise, the lookup 0.01 ms. Baking: `tools/light_bake/README.md`.

Limits: doors (as they stood at the bake) and people neither block nor bounce light in the grid; 64 lamps an area; a lamp nearer than half a metre to a wall bounces up to 20 % too little; reflections do not use it yet. The quarry was tried and left out: 0.83 of the right brightness against 0.97 without, 41 MB, 0.8 ms all the time because campfires flicker.

## Contact shadows

`contact_shadows.gd`, made by GameSettings, puts AMD's CACAO (`addons/cacao`, see its README) in the place of Godot's SSAO for the camera on screen, with Emberlight on or off. Whether an area has any, how wide and how strong, is its Environment's `ssao_*`. The quarry's radius is 0.4 m: the cascades already darken what is wider, and 1.4 m did it twice. 0.27 ms in the quarry at 1920 x 1080.

## State it owns (source of truth)
| State | Where | Persisted? (save key) |
|---|---|---|
| OFF, LOW (bounced light), HIGH (reflections too) | `GameSettings.global_illumination` (settings.md) | `[display] global_illumination` in settings.cfg, default LOW. Older files may hold 3 and 4, read as LOW and HIGH |
| `ambient_floor` (1.0): how much of the flat ambient stays where no other light comes. 1: an unlit room is as dark as without Emberlight. It gives way where light arrives | ember_world.gd | no |

## Derived / cached state
- **The sun or moon:** the strongest DirectionalLight3D, read every frame, only to notice that the sky has changed. **The sky:** read back from the card (`sky_bake_panorama`, 128 x 64) into a small cube when the sun or the ambient light has changed, and once more 3 s later, because Godot draws its cubemap over several frames. What is shown glides to each new reading, a small share ten times a second (`_glide`): taken at once, a reading near sunset was a visible step. A jump of the sun (over 2°: a time-lapse, a skip) is taken at once.
- **Shaders:** a changed copy of each material's shader, kept for the session once made (`_made`), so switching and travelling do not compile them again.

## What a ray meets that the picture does not show
- **Off the picture, upwards:** the sky cube. An area without a sky gets its flat ambient light instead (`_flat_ambient`, the colour it has without Emberlight), the same all round: shelter floors and every area on `combat_environment.tres` (0.09, 0.10, 0.13), spider cave (0.32, 0.36, 0.42) x 1.6. Nothing is set up per area. One function gives this light, `unseen()` in `gather.glsl.txt`, with the place, its normal and the direction at hand.
- **Off the picture, below the horizon; behind something; on a side the picture does not show:** an unseen surface, which gives back 0.3 of the light the place itself had a frame ago. What a ray passes behind is taken to be as deep as it is wide on the picture along the ray, so a house blocks it and somebody standing far in front does not.

Reflections are AMD's on-screen ones, with the sky or that flat light for what is not on the picture, behind houses too.

Against the version with the map, quarry, 1920 x 1080: bounced light 1.35 times as bright (under eaves 1.44, house wall 1.46, bushes 1.43). Ground in the shadow of something off the picture is 1.38 times too bright: the picture does not know what stands there. In the shelter it is about 0.4 of that version's, because lit walls and ceilings out of view give nothing back.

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
- Any part missing or failing (script, include, shader, video memory) only leaves it off, with one warning. It asks the card for `ROOM_NEEDED` MB first, because the engine itself goes down when an upload finds no memory.
- How much it shows depends on how light the surfaces are. The shelter's walls use `world/shelter/shelter_wall.tres` (light, 12-24): with it lit parts are 7-13 % brighter, against 4-6 % with the old dark grid.
- The picture is kept before see-through things are drawn: SightMask's darkness is one of them and would otherwise count as dark walls.
- SDFGI and SSIL on the area's Environment are switched off while it runs and put back after (`_hush`); Godot would write over its light or add it twice. SkyDriver gives the ambient light to the sky's cubemap while SDFGI is on and to the Environment while it is off, and steps at once when that changes (sky.md). VoxelGI and reflection probes must not reach the area (the pits' own probes do not).

## Lifecycle
Off: no node, no passes, no changed shader. On: starts a few frames after an area gets the focus, frees everything when another area loads. Nothing of it is in a save.

Getting ready is spread over many frames, in the light the area had: at most `BUDGET` ms of script a frame (`BUDGET_UNSEEN` behind a black screen), a few shaders a frame. Then all of it changes in one frame. Measured 12-31: 3 to 7 s after switching in the quarry, under 1 s in the shelter and overworld once their shaders are made; the first time after an update takes longer, while Godot compiles them.

## Cost
RX 5700 XT, 1920 x 1080, 12-31, on the card, ms:

| | Low | High |
|---|---|---|
| quarry | 1.2 (rays 0.55, `resolve` 0.41, `prepare` 0.12, `keep` 0.10, `gather` 0.03) | 3.9 |
| shelter | 0.9 | 4.6 |
| overworld | 1.2 | 2.8 |

Video memory in the overworld: about 140 MB on Low, 290 on High.

## Known issues
| # | Issue | Evidence | Status |
|---|---|---|---|
| EMB-1 | Only the nearest 16 lamps were known. | — | MOOT 12-31: no lamps are handed over, every light on the picture counts |
| EMB-2 | Meshes that join after the start were not in the map. | — | MOOT 12-31: no map |
| EMB-3 | A StandardMaterial3D that switches a feature on or off meanwhile gets Godot's own shader back until the area is entered again. | `_take` | NEW |
| EMB-4 | With the whole machine out of memory the engine can still go down while it starts. | `_room_on_the_card` | NEW |
| EMB-5 | Once the game went down while Emberlight was switched off and on again at once, with another program drawing on the same card. Fourteen repeats did not bring it back; cause unknown, short memory suspected. | — | NOT REPRODUCED |
| EMB-6 | When there is too little video memory it stays off although the setting says Low or High; only the console says so. | `_give_up` | NEW |
| EMB-7 | Untried with pits. | `_hang_on`, `_changed` | FIXED: the camera's own passes run after these and the shader copies write depth. A pit's bounced light is the light at its mouth, fading with depth (pits.md) |
| EMB-8 | HIGH stops the game for about 3.5 s the first time it starts in a large area. Thought to be Godot compiling the shaders again with motion vectors, which the reflections need. | — | NEW |
| EMB-9 | Grass and leaves were not in the map. | — | MOOT 12-31: no map, they count as far as they are on the picture |
| EMB-10 | Light changes at the picture's edges as lit things come into view or leave it, and a room lit from out of view is too dark. Inside a building that stands in an area with a sky, directions off the picture still count as sky. Test room with a day sky outside, against the path-traced reference (12-31): bounced light 1.69 times too bright and blue, mean error 91 %. | `gather.glsl.txt` | NEW, lies in the method |

## Tests
None of its own; every_script_parses covers the scripts. It needs a graphics card, so headless runs never make it.
