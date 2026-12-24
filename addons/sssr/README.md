# SSSR with denoiser as a Godot 4.4 add-on (trial)

> Not switched on. The empty file `.gdignore` in this folder keeps Godot from loading it; delete it to try the add-on.
> Copied 2026-12-24 from a separate test project. `test/` holds its room and measuring scripts (their paths still point at that project).
> "project/", "ext/", "tools/" and "out/" below mean that project; the pictures and films are not kept here.

AMD FidelityFX SSSR 1.5 and its Reflection Denoiser 1.3, running in Godot 4.4.1 Forward+ through CompositorEffects.
No engine change and no compiled library: GDScript plus AMD's shaders compiled to `.spv`.

- `project/addons/sssr/` the add-on. `project/room/` the test hall and the path tracer. `tools/final.sh` all runs, `tools/build_shaders.py` the shader build.
- `out/compare.jpg` seven views side by side. `out/moving.mp4` moving box, flickering fire, fire out at 4 s, camera moving from 6 s.

## Result

"Error" is the mean difference from the path-traced picture on pixels where reflections matter. Mean of 7 views (6 where marked *).

| | brightness (1 = correct) | error |
|---|---|---|
| Godot, sky reflection only | 1.60 | 69% |
| Godot SSR, 512 steps | 1.37 | 42% |
| Godot SSR, 512 steps + reflection probe * | 1.14 | 24% |
| SSSR, AMD's own settings and code | 1.35 | 41% |
| SSSR, our fixes, misses show the sky | 1.28 | 31% |
| SSSR, our fixes, misses show a picture of the room * | 1.00 | 11% |

What a missed ray shows matters more than which method is used. Indoors, a sky fallback makes armour and blades shine sky-blue, in Godot's SSR and in SSSR alike.

The path tracer was checked against a separate direct calculation (endless metal floor, smooth sky, roughness 0.05 to 0.8): equal within 0.2%.
On the same case SSSR is within 0.6% for an even sky. With a varying sky it is up to 6% off at roughness 0.6, because AMD leaves out a masking term.

## Use

```gdscript
var core := SSSREffect.Core.new()
compositor.compositor_effects = SSSREffect.pair(core)          # on the camera
core.set_sky(RenderingServer.sky_bake_panorama(sky.get_rid(), 1.0, false, Vector2i(512, 256)))  # nothing is drawn before this
material.set_shader_parameter("sssr_tex", core.output); material.set_shader_parameter("sssr_on", 1.0)
# at the end: RenderingServer.call_on_render_thread(core.free_all)
```

`set_sky` takes any all-round picture. `room_panorama()` in `project/room/room.gd` makes one of a room. It is a still picture: make a new one when the light changes.

Materials must be ShaderMaterials that include `sssr.gdshaderinc`. StandardMaterial3D cannot take part.

- **Without SDFGI, VoxelGI or probes:** `RADIANCE = sssr_radiance(SCREEN_UV, PROJECTION_MATRIX, VIEWPORT_SIZE);`
- **With any of those on** (the game's quarry has SDFGI): they write over RADIANCE. Use `sssr_emission()`, described in the include and used in `room/surface.gdshader`.
  It equals the first way within 0.1% and was seen to survive SDFGI. The highlights of lamps must then come from the material's own `light()`.

## Changes to AMD's code

Each can be switched back in `Core`.

| Fault | Cause | Setting |
|---|---|---|
| Black pixels where shiny meets rough | one pixel of four traces for the others; if it is not shiny they get nothing | `fix_edges` |
| Dotted gaps showing sky in far puddles | hits compared with half-size depth, 1.5 cm tolerance | `exact_hits`, `thickness` 0.15 m |
| Glow of small lamps lost (0.08 instead of 0.44) | the blur leaves out neighbours of another brightness | `even_blur` (gives 0.48) |
| Fine grain that never averages out | both random numbers move by the same step | `better_noise` |
| Old light leaves later than needed | last frame's average used | `fresh_average` |

Also: roughness limit 0.65 instead of 0.447, and an unset value on an early return is now set. Above the limit Godot's own reflection takes over smoothly.

## Denoiser: noise and lag

Whole hall, 1280x720, 60 fps. "Fire" is mostly in puddles (smooth), "lamp" mostly on rougher things.

| | flicker per frame, still picture | 90% of fire change | 90% of lamp change |
|---|---|---|---|
| Godot SSR | 0 | at once | at once |
| AMD's way, history 32 | 0.011% | 4 frames | 21 frames |
| ours, `history` 32 (default) | 0.014% | 3 | 26 |
| `history` 16 (before `even_blur`) | 0.020% | 3 | 18 |
| `history` 8 (before `even_blur`) | 0.034% | 3 | 12 |
| `history` 64 (before `even_blur`) | 0.007% | 3 | 17 |

The lamp figures rest on few picture blocks (18 to 34), so read them as rough. `stability` between 0.4 and 0.95 changed little.
Moving box: the picture differs from a still one at the same place by 0.4% (hall) and 0.9% (puddle), so there is hardly any ghosting. `last_motion` gave no gain there.

## Cost

RX 5700 XT, 1920x1080, ms added to the frame (hall / puddle view).

| | ms |
|---|---|
| Godot SSR, 64 steps (its default; finds almost nothing here) | 0.7 / 0.8 |
| Godot SSR, 512 steps, high roughness quality | 4.5 / 5.3 |
| SSSR, AMD's settings | 1.4 / 1.9 |
| SSSR, ours | 1.7 / 2.0 |
| SSSR, whole screen shiny | 4.8 |

By pass, ours, hall view: prepare 0.17, depth pyramid 0.22, classify 0.14, trace 0.35, reproject 0.19, blur 0.06, blend over time 0.17, compose 0.14, keep picture 0.06.
Video memory: about 200 MB more at 1920x1080 (Godot SSR: 40 MB).

## Faults that remain

- Only what is on screen can be reflected. Things behind the camera, behind other things or past the edge come from the fallback picture. Near the screen edge it fades over to it.
- The room picture is taken from one point, so its reflections sit in slightly wrong places: the fire's streak on the armour is missing, and red shows under the box in the film.
- Under a box standing in a puddle a bright strip of sky shows if the sky is the fallback.
- When the fire goes out, a glowing outline stays in the puddle for about 5 frames.
- See-through flames are almost missing from the reflection, as in Godot's SSR: rays hit the wall behind them. The flames in the pictures are solid.
- Reflections of leaves are blurred to smudges.
- With MSAA 4x it works, but faint light pixels show along the edges of the blade.
- Other views (portraits) are kept out by comparing picture sizes. One of exactly the same size would show wrong reflections.
- Worse than Godot's SSR: it lags, needs its own materials, uses more memory. Better: contact, colour of metals, blur by roughness, brightness of glows (Godot's is about twice too bright), and less time than Godot needs for a comparable reach.
- Not tried: the game itself, changing window size while running, split screen or VR, 3D scaling, mobile and compatibility renderers.

## Could the denoiser clean up bounced light (Emberlight)?

Small trial: one ray per pixel over the half-sphere, same denoiser, material treated as fully rough.

- Flicker falls from 52% to 0.25% per frame.
- It loses light: about 0.8 of the brightness of its own long average, and differs from it by 17 to 23%. AMD's own blur is worse (0.7; 24 to 33%).
- Cost 4.8 ms for the whole screen at 1920x1080, of which the denoiser is 2.0 ms.
- Its blur reaches only a few pixels and its movement tracking is meant for reflections.

So it can, but it darkens and needs work on the lost light. It was not run on Emberlight itself.

## Licence

AMD FidelityFX SDK, MIT: `project/addons/sssr/LICENSE_AMD_FidelityFX.txt`. Keep that file with the add-on.
