# Emberlight: bounced light for Godot 4.4

> Not switched on. The empty file `.gdignore` in this folder keeps Godot from loading it; delete it to try the add-on.
> Copied 2026-12-24 from a separate test project. `test/` holds its room and measuring scripts (their paths still point at that project).
> "project/", "ext/", "tools/" and "out/" below mean that project; the pictures and films are not kept here.
> Needs `addons/emberlight_map` beside it. Snapshot of work in progress.

A test build of our own bounced light. No engine change. It joins two methods:

- **On screen:** radiance cascades (Alexander Sannikov's method, written from his public paper and talk). Few-direction probes near a surface, finer ones farther out, merged from far to near.
- **Off screen:** AMD's Brixelizer distance fields as a map of the place. A ray the picture cannot answer goes on through the map; what it hits is lit in the same frame.

Folders: `project/addons/emberlight/` (the method), `project/addons/emberlight_map/` (compiled library for the map, source in `ext/src`), `project/room/` (test room, yard, people, path-traced reference), `project/addons/brixelizer/` (Brixelizer GI, only for comparison), `tools/` (scripts that made the numbers, paths fixed to this folder), `stage_1/` (the first version, unchanged).

Films in `out/`: `comparison.mp4` (AMD default, AMD corrected, Emberlight, reference; made **before** the patch fixes), `patches_fixed.mp4` (before, after, reference), `people.mp4` (Godot's own, Emberlight, reference, with moving people).

## How one frame goes

1. Depth and normals are copied, the last frame's lit picture is averaged into smaller sizes.
2. The map is brought up to date: one of its four size levels a call, twice a frame when something moves, so the finest level is never late.
3. The store: 16 x 8 x 16 points a metre apart, and a grid four times wider, each with the light arriving from 64 directions. It is worked out anew, never averaged. Every hit adds what the store held a frame earlier, so bounces go on without end. A store point only counts where it can really be seen from the hit.
4. Four cascades, far to near. A ray looks in the picture first (light of the last frame, only if the same surface was there), then in the map.
5. Each pixel blends its probes; the last pass blends in earlier frames only as far as this frame's probes agree, so changing light is not held back.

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
| **Emberlight** | being measured again after the speed work |  |  |  |  |  |  |

| Yard | yard | from above | tent | away |
|---|---|---|---|---|
| Godot SDFGI | 1.27 48% | 1.30 35% | 1.10 65% | 1.29 40% |
| Brixelizer GI, corrected | .84 33% | .91 17% | .90 43% | .85 27% |
| **Emberlight** | being measured again |  |  |  |

Settings were chosen in the room; the yard ran unchanged. "Corrected" = brightness sums put right and the clamps that throw away rare bright samples removed.

- **Reaction** (frames to 90 %): lamp in view 3 to 6, lamp behind the camera 4 to 5, moved box 10 in view, 16 out of view. Godot's own needs about 41, corrected Brixelizer 122 to 129 with the lamp in view and about 870 behind the camera.
- **Dark corridor behind a 5 cm wall:** no measurable leak (.00048 with Godot's own).
- **Closed white room (80 %):** .9475 against .9546, steady from 60 to 600 frames, black 40 frames after the lamp goes off.
- **Slow pan:** same frame-to-frame change as the picture without bounced light. Still camera: none.
- **Leaves and grass:** bush 1.09 / 27 %, grass .90 / 38 %. They are not in the map; the picture alone knows them.

## People

Two of our dressed people, idle, walk and run. Three ways to tell the map about them:

| | both in view | both at the picture's edge | in motion, on the bodies |
|---|---|---|---|
| not in the map | 6% | 15% | 14% |
| capsule per limb | 5% | 9% | 14% |
| mesh rebuilt each frame | 5% | 9% | 14% |

Recommended: the rebuilt mesh, from a coarse copy of the dressed body (about 3000 triangles). It costs the same on the graphics card as capsules and never sits outside the skin; capsules left a dark patch in an armpit. The price is processor time: 0.12 ms a person against 0.05. "Not in the map" is as good while everybody is in view, but their soft shadow goes missing as soon as they leave it.

Two faults were found and mended on the way: rays read last frame's light where a body no longer was (wrong bright spots), and the map was up to a frame late (dark patches behind a runner).

> Newer than this table: about 5.3 ms in the empty room and 7.9 ms with ten people. The work goes on.

## Cost at 1920 x 1080, RX 5700 XT, run alone (whole frame, graphics card)

| people | no bounced light | not in the map | capsules | mesh |
|---|---|---|---|---|
| 0 | 0.8 ms | 13.1 | | |
| 1 | 1.2 | 14.3 | 15.4 | 15.5 |
| 4 | 2.1 | 17.5 | 19.9 | 19.8 |
| 10 | 6.0 | 24.1 | 29.3 | 29.2 |

So Emberlight takes 12 ms in the empty room and 23 ms with ten people. The patch fixes about doubled it. Same machine, whole frame: Godot's own 4.1 ms, Brixelizer GI 4.8 ms (another run, busier card: the empty frame took 1.9 ms there). The third cascade is the largest part (4 to 11 ms), because it now traces its own rays near edges. Video memory: 374 MB more than without. **Too dear for 60 pictures a second as it stands**; nothing has been made cheaper yet. When the map's grid moves, colours are worked out again on the processor: 15 to 70 ms, which would be felt as a hitch.

## Known faults

- Small light and dark smudges right on the joints of walls; the ceiling strip beside a wall about 27 % too bright and the red wall about 13 % too bright with the lamp off (they show when brightened).
- Creases in clothes, collars and small contact shadows are softer than they should be.
- Light on thin sheets has ragged edges; grass near a fire borrows its neighbours' light.
- The map knows one colour a mesh and no holes in textures.
- Hair does not block light in the reference, so hair was not judged.

## Sources and licences

AMD FidelityFX Brixelizer, MIT, notice in `project/addons/emberlight_map/LICENSE_AMD_FidelityFX.txt`; `map_march` follows its traversal. godot-cpp, MIT. Radiance cascades: Alexander Sannikov's published paper; no code taken. The people are light copies from our own game (`project/people/`).
