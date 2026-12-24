# Emberlight: bounced light for Godot 4.4

> Not switched on. The empty file `.gdignore` in this folder keeps Godot from loading it; delete it (and the one in `addons/emberlight_map`, which it needs) to try the add-on.
> Copied 2026-12-24 from a separate test project. `test/` holds its room and measuring scripts (their paths still point at that project).
> "project/", "ext/", "tools/" and "out/" below mean that project; the pictures and films are not kept here.

A test build of our own bounced light. No engine change. It joins two methods:

- **On screen:** radiance cascades (Alexander Sannikov's method, written from his public paper and talk). Few-direction probes near a surface, finer ones farther out, merged from far to near.
- **Off screen:** AMD's Brixelizer distance fields as a map of the place. A ray the picture cannot answer goes on through the map; what it hits is lit in the same frame.

Folders: `project/addons/emberlight/` (the method), `project/addons/emberlight_map/` (compiled library for the map, source in `ext/src`), `project/room/` (test room, yard, people, path-traced reference), `project/addons/brixelizer/` (Brixelizer GI, only for comparison), `tools/` (scripts that made the numbers, paths fixed to this folder), `stage_1/` (the first version, unchanged).

Films in `out/`: `comparison.mp4` (AMD default, AMD corrected, Emberlight, reference; made **before** the patch fixes), `patches_fixed.mp4` (before, after, reference), `people.mp4` (Godot's own, Emberlight, reference, with moving people).

`people_campfire.mp4` shows the yard, `compare.jpg` still pictures of all methods.

## How one frame goes

1. Depth and normals are copied, the last frame's lit picture is averaged into smaller sizes.
2. The map is brought up to date: one of its four size levels a call, twice a frame when something moves, so the finest level is never late.
3. The store: 16 x 8 x 16 points a metre apart, and a grid four times wider, each with the light arriving from 64 directions. It is worked out anew, never averaged. Every hit adds what the store held a frame earlier, so bounces go on without end. A store point only counts where it can really be seen from the hit.
4. Four cascades, far to near. A ray looks in the picture first (light of the last frame, only if the same surface was there). Rays the picture cannot answer go on a list and are traced through the map together (`far`). Rays that find no good coarser probe on their own surface go on a second list and are followed to the end (`own`).
5. Each pixel blends its probes; in the same pass earlier frames are blended in, only as far as this frame's probes agree, so changing light is not held back.

Which points of the store a spot on a surface can see is remembered for 8 to 15 frames, one answer for each 12 cm of surface. Store points no ray has asked for in 30 frames are renewed only now and then. The nearest probes are 8 pixels apart at 720 lines, 10 at 1080 (`probe_spacing`, 0 = automatic).

## What a game material needs

    uniform sampler2D gi_diffuse : hint_default_black, filter_nearest, repeat_disable;
    // in fragment(), after ALBEDO and METALLIC
    vec4 seen = texture(gi_diffuse, SCREEN_UV);
    bool cam = PROJECTION_MATRIX[3][3] == 0.0;   // not in shadow or SDFGI passes
    EMISSION += cam ? seen.rgb * ALBEDO * (1.0 - METALLIC) : vec3(0.0);
    AO = cam ? seen.a : 1.0; AO_LIGHT_AFFECT = 0.0;

What the game must hand over: every solid mesh with **one** colour (the map holds no textures), moving things and people each frame, lamps, sun, a small sky cube. SSIL must be off (it adds the same light a second time, 20 % in the test). SSAO and fog are fine. Metal gets no bounced reflection from this; that is SSSR's job.

## Results (bounced light alone against the path-traced reference: brightness, mean error)

| Room | main | lamp off | box | tent | crates | turned | leaves |
|---|---|---|---|---|---|---|---|
| Godot SDFGI | .96 31% | 1.08 83% | .97 29% | .93 31% | .96 27% | 1.07 35% | 1.15 23% |
| Brixelizer GI, as AMD ships it | 2.66 195% | 1.72 149% | 2.10 136% | 2.55 186% | 2.29 144% | 1.82 147% | 1.49 70% |
| Brixelizer GI, corrected | .78 27% | .61 55% | .69 37% | .91 25% | .88 17% | .73 41% | .73 30% |
| Emberlight, one bounce only | .83 20% | .77 33% | .79 24% | .69 35% | .73 28% | .70 33% | .75 27% |
| Emberlight, later bounces from Brixelizer's own cache | .92 12% | .86 24% | .88 15% | .89 14% | .92 9% | .86 17% | .89 13% |
| **Emberlight** | 1.01 6% | 1.02 13% | 1.00 7% | 1.04 9% | 1.05 8% | 1.05 10% | 1.10 13% |

| Yard | yard | from above | tent | away |
|---|---|---|---|---|
| Godot SDFGI | 1.27 48% | 1.30 35% | 1.10 65% | 1.29 40% |
| Brixelizer GI, corrected | .84 33% | .91 17% | .90 43% | .85 27% |
| **Emberlight** | 0.98 17% | 0.99 8% | 0.96 33% | 0.96 13% |

Settings were chosen in the room; the yard ran unchanged. "Corrected" = brightness sums put right and the clamps that throw away rare bright samples removed.

- **Reaction** (frames to 90 %): lamp in view 3 to 5, lamp behind the camera 3 to 4, moved box 8 in view, 15 out of view. Godot's own needs about 41, corrected Brixelizer 122 to 129 with the lamp in view and about 870 behind the camera.
- **Dark corridor behind a 5 cm wall:** no measurable leak (.00048 with Godot's own).
- **Closed white room (80 %):** .9479 against .9546, steady from 60 to 600 frames, black 40 frames after the lamp goes off.
- **Slow pan:** same frame-to-frame change as the picture without bounced light. Still camera: none.
- **Door slammed in one frame**, seen from the dark side: 12.4, 3.9, 1.6, 0.7, 0.3, 0.1 % of the light left in the first six frames, then none. The same without the remembered answers.
- **Leaves and grass:** bush 1.10 / 27 %, grass .91 / 38 %. They are not in the map; the picture alone knows them.

## People

Two of our dressed people, idle, walk and run. Three ways to tell the map about them:

| | both in view | both at the picture's edge | in motion, on the bodies |
|---|---|---|---|
| not in the map | 6% | 15% | 14% |
| capsule per limb | 5% | 9% | 14% |
| mesh rebuilt each frame | 5% | 9% | 14% |

Recommended: the rebuilt mesh, from a coarse copy of the dressed body (about 3000 triangles). It costs the same on the graphics card as capsules and never sits outside the skin; capsules left a dark patch in an armpit. The price is processor time: 0.12 ms a person against 0.05. "Not in the map" is as good while everybody is in view, but their soft shadow goes missing as soon as they leave it.

Two faults were found and mended on the way: rays read last frame's light where a body no longer was (wrong bright spots), and the map was up to a frame late (dark patches behind a runner).

## Cost at 1920 x 1080, RX 5700 XT, run alone

Emberlight itself, all passes added up, map included:

| people | before the speed work | now | with one ray in cascade 2 |
|---|---|---|---|
| 0 | 12.2 ms | 4.3 | 3.9 |
| 1 | | 4.9 | 4.4 |
| 4 | | 5.7 | 4.9 |
| 10 | 24.9 | 7.3 | 6.1 |

Now, empty room / ten people: copy .14 / .14, map .20 / .64, store .63 / .78, the four cascades on the picture .55 / .62, map rays .93 / 1.54, own rays 1.14 / 2.89, final blend .56 / .57, keep .13 / .13. People also cost the processor 0.12 ms each. The whole frame varies more from run to run than these sums, because the drawing itself does. Video memory: about 365 MB more than without.

**On by default since 2026-12-24:** `fan_below = 2` follows one ray instead of four where cascade 2 finds no neighbours (the last column; 3 turns it off). Error at 1080p 6.15 instead of 6.01 %, slow pan .109 instead of .106; see `out/choice_one_ray.png`.

When the map's grid moves, colours are worked out again on the processor: 15 to 70 ms, which would be felt as a hitch. Not mended yet.

## Known faults

- A person far away (about 130 pixels tall or less) gets hard dark patches where an arm meets the body: the probes sit too far apart for it.
- Small light and dark smudges right on the joints of walls; the ceiling strip beside a wall about 27 % too bright and the red wall about 13 % too bright with the lamp off (they show when brightened).
- Creases in clothes, collars and small contact shadows are softer than they should be.
- Light on thin sheets has ragged edges; grass near a fire borrows its neighbours' light.
- The map knows one colour a mesh and no holes in textures.
- Hair does not block light in the reference, so hair was not judged.

## Sources and licences

AMD FidelityFX Brixelizer, MIT, notice in `project/addons/emberlight_map/LICENSE_AMD_FidelityFX.txt`; `map_march` follows its traversal. godot-cpp, MIT. Radiance cascades: Alexander Sannikov's published paper; no code taken. The people are light copies from our own game (`project/people/`).
