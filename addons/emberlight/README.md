# Emberlight: bounced light for Godot 4.4

> In the game it is on by default in every area: Settings, Display, "Global illumination" (Low: bounced light, High: reflections too). How the game uses it: `docs/systems/emberlight.md`. Needs `addons/emberlight_map`.
> Copied 2026-12-24 from a separate test project. `test/` holds its room and measuring scripts (their paths still point at that project).
> Since 2026-12-31 it also runs without the map: `core.off_screen = OffScreen.FILL`, with `core.sky` a small cube of what stands for all that is not on the picture. What it takes behind things and below the horizon: `docs/systems/emberlight.md`, "On screen only". Quarry, 1080 lines: 1.3 ms instead of 10.8.
> The numbers below were measured with the map.
> "project/", "ext/", "tools/" and "out/" below mean that project; the pictures and films are not kept here.

A test build of our own bounced light. No engine change. It joins two methods:

- **On screen:** radiance cascades (Alexander Sannikov's method, written from his public paper and talk). Few-direction probes near a surface, finer ones farther out, merged from far to near.
- **Off screen:** AMD's Brixelizer distance fields as a map of the place. A ray the picture cannot answer goes on through the map; what it hits is lit in the same frame.

Folders: `project/addons/emberlight/` (the method), `project/addons/emberlight_map/` (compiled library for the map, source in `ext/src`), `project/room/` (test room, yard, people, path-traced reference), `project/addons/brixelizer/` (Brixelizer GI, only for comparison), `tools/` (scripts that made the numbers, paths fixed to this folder), `stage_1/` (the first version, unchanged).

Films in `out/`: `comparison.mp4` (AMD default, AMD corrected, Emberlight, reference; made **before** the patch fixes), `patches_fixed.mp4` (before, after, reference), `people.mp4` (Godot's own, Emberlight, reference, with moving people).

`people_campfire.mp4` shows the yard, `compare.jpg` still pictures of all methods.

## How one frame goes

1. Depth and normals are copied, with four smaller distance pictures, in one pass; the last frame's lit picture is averaged into smaller sizes in another (the two largest only for reflections).
2. The map is brought up to date: one of its four size levels a call, twice a frame when something moves, so the finest level is never late.
3. The store: 16 x 8 x 16 points a metre apart, and a grid four times wider, each with the light arriving from 64 directions. It is worked out anew, never averaged. Every hit adds what the store held a frame earlier, so bounces go on without end. A store point only counts where it can really be seen from the hit.
4. Four cascades, far to near. A ray looks in the picture first (light of the last frame, only if the same surface was there). Rays the picture cannot answer go on a list and are traced through the map together (`far`). Rays that find no good coarser probe on their own surface go on a second list and are followed to the end (`own`).
5. Each pixel blends its four nearest probes, or the nine around it where none lies on its own surface (among leaves); in the same pass earlier frames are blended in, only as far as this frame's probes agree, so changing light is not held back.

Which points of the store a spot on a surface can see is remembered for 8 to 15 frames, one answer for each 12 cm of surface. So is whether the sun and each lamp reach a spot where a ray ends (`map_reach`), for half a map cell of surface at a time; the light itself is not remembered, so a lamp that flickers does so at once. Store points no ray has asked for in 30 frames are renewed only now and then. The nearest probes are 8 pixels apart at 720 lines, 10 at 1080 (`probe_spacing`, 0 = automatic).

## What a game material needs

    uniform sampler2D gi_diffuse : hint_default_black, filter_nearest, repeat_disable;
    // in fragment(), after ALBEDO and METALLIC
    vec4 seen = texture(gi_diffuse, SCREEN_UV);
    bool cam = PROJECTION_MATRIX[3][3] == 0.0;   // not in shadow or SDFGI passes
    EMISSION += cam ? seen.rgb * ALBEDO * (1.0 - METALLIC) : vec3(0.0);
    AO = cam ? seen.a : 1.0; AO_LIGHT_AFFECT = 0.0;

What the game must hand over: every solid mesh with **one** colour (the map holds no textures), moving things and people each frame, lamps, sun, a small sky cube. SSIL must be off (it adds the same light a second time, 20 % in the test). SSAO and fog are fine. Metal gets no bounced reflection from this; that is the reflections' job (see Reflections).

## Results (bounced light alone against the path-traced reference: brightness, mean error)

| Room | main | lamp off | box | tent | crates | turned | leaves |
|---|---|---|---|---|---|---|---|
| Godot SDFGI | .96 31% | 1.08 83% | .97 29% | .93 31% | .96 27% | 1.07 35% | 1.15 23% |
| Brixelizer GI, as AMD ships it | 2.66 195% | 1.72 149% | 2.10 136% | 2.55 186% | 2.29 144% | 1.82 147% | 1.49 70% |
| Brixelizer GI, corrected | .78 27% | .61 55% | .69 37% | .91 25% | .88 17% | .73 41% | .73 30% |
| Emberlight, one bounce only | .83 20% | .77 33% | .79 24% | .69 35% | .73 28% | .70 33% | .75 27% |
| Emberlight, later bounces from Brixelizer's own cache | .92 12% | .86 24% | .88 15% | .89 14% | .92 9% | .86 17% | .89 13% |
| **Emberlight** | 1.01 7% | 1.02 14% | 1.00 7% | 1.04 9% | 1.06 8% | 1.06 10% | 1.10 13% |

| Yard | yard | from above | tent | away |
|---|---|---|---|---|
| Godot SDFGI | 1.27 48% | 1.30 35% | 1.10 65% | 1.29 40% |
| Brixelizer GI, corrected | .84 33% | .91 17% | .90 43% | .85 27% |
| **Emberlight** | 0.98 17% | 0.99 8% | 0.96 33% | 0.96 13% |

Settings were chosen in the room; the yard ran unchanged. "Corrected" = brightness sums put right and the clamps that throw away rare bright samples removed.

- **Reaction** (frames to 90 %): lamp in view 3 to 5, lamp behind the camera 3 to 4, moved box 9 in view, 15 out of view. Godot's own needs about 41, corrected Brixelizer 122 to 129 with the lamp in view and about 870 behind the camera.
- **Dark corridor behind a 5 cm wall:** no measurable leak (.00048 with Godot's own).
- **Closed white room (80 %):** .9479 against .9546, steady from 60 to 600 frames, black 40 frames after the lamp goes off.
- **Slow pan:** same frame-to-frame change as the picture without bounced light. Still camera: none.
- **Door slammed in one frame**, seen from the dark side: 15.6, 8.1, 5.5, 4.6, 4.0, 3.7 % of the light left in the first six frames, 0.8 % after eleven. Without `map_reach` 12.3, 3.9, 1.6 in the first three.
- **Leaves and grass:** bush 1.10 / 27 %, grass .91 / 38 %. They are not in the map; the picture alone knows them.

## People

Two of our dressed people, idle, walk and run. Three ways to tell the map about them:

| | both in view | both at the picture's edge | in motion, on the bodies |
|---|---|---|---|
| not in the map | 6% | 15% | 14% |
| capsule per limb | 5% | 9% | 14% |
| mesh rebuilt each frame | 5% | 9% | 14% |

Recommended: the rebuilt mesh, from a coarse copy of the dressed body (about 3000 triangles). It costs the same on the graphics card as capsules and never sits outside the skin; capsules left a dark patch in an armpit. The price is processor time: 0.12 ms a person against 0.05. "Not in the map" is as good while everybody is in view, but their soft shadow goes missing as soon as they leave it.

Three faults were found and mended on the way: rays from the gap between arm and side were taken as blocked and black, because the picture shows only the front of an arm (now the map, which knows the body, decides); rays read last frame's light where a body no longer was (wrong bright spots), and the map was up to a frame late (dark patches behind a runner).

## Cost at 1920 x 1080, RX 5700 XT, run alone

Emberlight itself, all passes added up, map included:

| people | before the speed work | now | with `fan_below = 4` |
|---|---|---|---|
| 0 | 12.2 ms | 3.9 | 4.3 |
| 1 | | 4.4 | 4.9 |
| 4 | | 5.1 | 5.7 |
| 10 | 24.9 | 6.5 | 7.3 |

**Default since 2026-12-31: `fan_below = 0`, one ray in every cascade.** Room, yard, leaves, people, pan and wind score the same as with 2 (within 1 to 2 points), and the quarry at 1080p costs 3 ms less. Before that: `fan_below = 2`: where cascade 2 finds no neighbours, one ray is followed instead of four. `fan_below = 4` switches back to four. (The last column was measured before the mending of the armpits, which adds 0.1 ms with four people and 0.3 with ten.) The price at 1080p: error 6.15 instead of 6.01 %, slow pan .109 instead of .106; see `out/choice_one_ray.png`.

People also cost the processor about 0.12 to 0.2 ms each, depending on how busy the machine is. Whole-frame times vary more from run to run than these sums, because the drawing itself does. Video memory: about 365 MB more than without.

**Processor time when the map moves along with the camera** (yard, 12 m/s, 360 frames, `follow=1`):

| | typical | worst | frames over 1 ms |
|---|---|---|---|
| before | 1.7 ms | 105 (every fourth frame 70 to 100) | 360 |
| now | 0.5 | 1.6 to 2.4 over four runs | 8 to 14 |
| now, map standing still | 0.5 | 1.4 | 3 |

What changed: surface colours are worked out by a thread of their own, one size level at a time, and the old ones stay in use, in their old place, until the new ones are ready. AMD's `ffxBrixelizerBakeUpdate` cleared 8 MB of job lists each frame; now only the head (marked "Emberlight:" in `ext/ffx/src/components/brixelizer/ffx_brixelizer.cpp`). Setting up the map still does the colours in one go, during loading.

Moving the map also used to make the light jump, because the store's points were read one place off for up to four frames. Now a point keeps its place while the grid moves, and points that come in are worked out at once. Test (`tools/shift.sh`: only the map's centre moves, up to 6 m away from the lit things): largest jump of the whole picture's light in one frame 1.09 -> 0.10 % with the lamp in view, 3.96 -> 1.58 % with it behind the camera.

## Reflections

`reflections/`: AMD's SSSR answers the rays that meet something in the picture. The others go on through Emberlight's map and take light there. Off unless asked for.

    core.reflections = EmberlightReflections.new(core)
    core.reflections.set_sky(RenderingServer.sky_bake_panorama(sky, 1.0, false, Vector2i(512, 256)))   # again when the sky changes
    core.reflections.glowing = [[from, to, radius, linear colour], ...]   # flames and bulbs: they are not in the map
    core.reflections.active = false                                       # off

Materials take both results through one include, `emberlight.gdshaderinc`, and one call at the end of `fragment()`: `ember_light_and_mirror(SCREEN_UV, PROJECTION_MATRIX, VIEWPORT_SIZE, IRRADIANCE, RADIANCE)`. It takes the place of the lines under "What a game material needs". Not with SDFGI, VoxelGI or reflection probes.

Two more in the include: `RADIANCE.a *= ember_rough_only(ROUGHNESS)` after the call when there are no reflections (rough surfaces mirror the bounced light, smooth ones Godot's sky), and `ember_clear(...)` in place of the call for water and glass. With the map, a ray that ends on the sky takes the handed-over sky, not the picture: the sun's disc in the picture would count a second time.

Two things for games: `EmberlightEffect.pair(core, true)` keeps the picture before anything see-through is drawn (fog or darkness laid over the picture would count as dark walls), and `ember_floor` in the include leaves a little flat light where hardly any arrives. If the card runs out of memory `core.failed` becomes true and the passes stop; call `free_all()`.

1. It runs before the opaque pass, right after the bounced light. What it sees in the picture is one frame old.
2. Rays it is unsure of go on a list with how sure it was. `reflect.glsl.txt` starts them in the map a little before the picture lost them and blends by that sureness, so there is no seam and no double light.
3. Surfaces too rough for rays (`max_roughness`) take the bounced light instead of the sky.
4. The denoiser follows things that move by themselves with Godot's movement picture and keeps 3 frames of history on them (`follow_things`).

Error against a path-traced reference, over surfaces that reflect, 1280 x 720, mean of 11 views. The still picture of the room was path traced too, the best one possible:

| | no reflections | sky | still picture of the room | map |
|---|---|---|---|---|
| all views | 31 % | 46 % | 15.9 % | **6.4 %** |
| armour, fire behind the camera | 30 % | | 22.0 % | 7.2 % |
| puddle, fire above the picture | 55 % | | 44.3 % | 8.4 % |
| person walking in shiny armour, the body alone | | | 51 % | 40 % (32 % standing still) |

A fire going out behind the camera: 90 % gone after 4 frames in armour, 3 in a puddle. Still camera: .007 to .054 % change per frame.

Whole frame at 1920 x 1080, RX 5700 XT, run alone, ms:

| | no reflections | still picture | map |
|---|---|---|---|
| hall | 6.3 | 7.6 | 8.9 |
| puddle | 6.4 | 8.2 | 10.0 |
| nearly all shiny | 6.3 to 6.5 | 10.0 to 10.3 | 14.0 to 16.0 |

Video memory: about 190 MB more. Cheaper, not the default: `variance_limit = 0.001` (same error, 0.7 to 0.9 ms less, more flicker), `guided = false` (error 6.7 %, 1.0 to 1.5 ms less, still more flicker).

Faults:

- What is seen through the map is matt and has one colour a mesh. Metal seen in metal is too bright (a hall of 90 % metal: 29 %).
- The map's cells are 20 cm: corners go round, small gaps close, a person in a puddle is a blurred shape without clear arms.
- Walking armour is softer, a little grainy and darker than it should be (.73 on the body).
- Shiny things can show grain or speckles while the light flickers, the camera turns or somebody walks past.
- A flame's reflection has a soft, ragged edge for some frames after a leg has passed in front of it.

The compiled shaders are in `reflections/shaders/`, their source with our changes in `reflections/src/` (`build_shaders.py` makes them from AMD's SDK).

## Known faults

- A person far away (about 130 pixels tall or less) still has some brownish, too dark spots at the hand, the elbow and between the thighs: one probe covers all of it there. The black patches are mended (`out/armpit.jpg`, bounced light alone, brightened): body pixels with less than 40 % of their light went from 4.3 to 1.7 % with a person standing, from 0.65 to 0.44 % with people crossing.
- Small light and dark smudges right on the joints of walls; the ceiling strip beside a wall about 27 % too bright and the red wall about 13 % too bright with the lamp off (they show when brightened).
- When the edge of the store's near grid passes over lit things (6 to 7 m from the map's centre), single spots there can still jump, by up to a fifth of the picture's mean light in the test above.
- Creases in clothes, collars and small contact shadows are softer than they should be.
- Light on thin sheets has ragged edges; grass near a fire borrows its neighbours' light.
- The map knows one colour a mesh and no holes in textures. Leaves can be given to it as haze instead (`map.add_leaves()` before `setup()`, `map.add_static_leaves()`, `core.leaves = true`); mirrors do not see them yet.
- Hair does not block light in the reference, so hair was not judged.

## Sources and licences

AMD FidelityFX SSSR and its denoiser, MIT, notice in `reflections/LICENSE_AMD_FidelityFX.txt`; our changes are listed in `reflections/src/build_shaders.py`. AMD FidelityFX Brixelizer, MIT, notice in `project/addons/emberlight_map/LICENSE_AMD_FidelityFX.txt`; `map_march` follows its traversal. godot-cpp, MIT. Radiance cascades: Alexander Sannikov's published paper; no code taken. The people are light copies from our own game (`project/people/`).
