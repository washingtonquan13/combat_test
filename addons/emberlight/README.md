# Emberlight: bounced light for Godot 4.4

Our own bounced light, from the picture itself: what the camera sees of lit surfaces lights the rest. No engine change, no compiled library. The method is radiance cascades (Alexander Sannikov's, written from his public paper and talk): few-direction probes near a surface, finer ones farther out, merged from far to near.

In the game it is on by default in every area: Settings, Display, "Global illumination" (Low: bounced light, High: reflections too). How the game uses it, what it costs there and what is open: `docs/systems/emberlight.md`.

History: copied 2026-12-24 from a test project of its own; until 2026-12-31 a map of the place (AMD Brixelizer, `addons/emberlight_map`, in git) answered for what is out of view.

## How one frame goes

1. Depth and normals are copied, with four smaller distance pictures, in one pass (`prepare`); the last frame's lit picture is averaged into smaller sizes in another (`keep`; the two largest only for reflections).
2. Four cascades, far to near (`cascade`). A ray looks in the picture and takes the light of the last frame, only if the same surface was there. What it meets out of sight is taken for a surface that gives back 0.3 of the light at the probe; what share of it left the picture upwards is kept.
3. `gather` adds up the nearest cascade at each probe and gives that share its light: `unseen(pos, nrm, dir)`, today the sky cube `core.sky`. This is the one place to change for a better answer.
4. Each pixel blends its four nearest probes, or the nine around it where none lies on its own surface (among leaves); in the same pass earlier frames are blended in, only as far as this frame's probes agree, so changing light is not held back (`resolve`).

The nearest probes are 8 pixels apart at 720 lines, 10 at 1080 (`probe_spacing`, 0 = automatic).

## Use

    var core := EmberlightEffect.Core.new()
    core.sky = cube                                     # RID of a small cube map, linear: the light from every direction the picture does not show
    compositor.compositor_effects = EmberlightEffect.pair(core)

Materials take it through one include, `emberlight.gdshaderinc`, and one call at the end of `fragment()`: `ember_light_and_mirror(SCREEN_UV, PROJECTION_MATRIX, VIEWPORT_SIZE, IRRADIANCE, RADIANCE)`. Two more in the include: `RADIANCE.a *= ember_rough_only(ROUGHNESS)` after the call when there are no reflections (rough surfaces mirror the bounced light, smooth ones Godot's sky), and `ember_clear(...)` in place of the call for water and glass.

- SSIL and SDFGI must be off: they add the same light a second time. SSAO and fog are fine. Metal gets no bounced reflection from this; that is the reflections' job.
- `EmberlightEffect.pair(core, true)` keeps the picture before anything see-through is drawn (fog or darkness laid over the picture would count as dark walls).
- `ember_floor` in the include leaves a little flat light where hardly any arrives.
- If the card runs out of memory `core.failed` becomes true and the passes stop. Call `free_all()` on the render thread when done.

## Reflections

`reflections/`: AMD's SSSR with its denoiser answers the rays that meet something in the picture, a still all-round picture the rest. Off unless asked for. Not with SDFGI, VoxelGI or reflection probes.

    core.reflections = EmberlightReflections.new(core)
    core.reflections.set_sky(RenderingServer.sky_bake_panorama(sky, 1.0, false, Vector2i(512, 256)))   # again when the sky changes
    core.reflections.active = false                                       # off

1. It runs before the opaque pass, right after the bounced light. What it sees in the picture is one frame old.
2. Surfaces too rough for rays (`max_roughness`) take the bounced light instead of the sky.
3. The denoiser follows things that move by themselves with Godot's movement picture and keeps 3 frames of history on them (`follow_things`).

Error against a path-traced reference, over surfaces that reflect, 1280 x 720, mean of 11 views in the test room: no reflections 31 %, sky 46 %, a still picture of the room itself (path traced, the best possible) 15.9 %. Cheaper, not the default: `variance_limit = 0.001`, `guided = false`; both flicker more.

The compiled shaders are in `reflections/shaders/`, their source with our changes in `reflections/src/` (`build_shaders.py` makes them from AMD's SDK).

## Known faults

- Light changes at the picture's edges as lit things come into view or leave it. A room lit from out of view is too dark, ground in the shadow of something out of view too bright.
- Small things far away have some too dark spots: one probe covers all of a hand or an elbow there.
- Creases in clothes, collars and small contact shadows are softer than they should be.
- Light on thin sheets has ragged edges; grass near a fire borrows its neighbours' light.
- Shiny things can show grain or speckles while the light flickers, the camera turns or somebody walks past.

## Test room

`test/` holds the room, the yard, a path-traced reference and the measuring scripts, for a project of their own (`project.godot.txt`; the scripts' paths still point at `D:/BrowserDownloads/emberlight_1224`). `mode=none|sdfgi|brix|stage1|emberlight|ref`: `brix` needs `addons/brixelizer`; `stage1` is the first version, kept in `stage_1/`, and needs it as `addons/emberlight_stage1` with the class named `EmberlightStage1`. What measured the map is gone, and so are the people, whose mesh helper was in its library.

## Sources and licences

AMD FidelityFX SSSR and its denoiser, MIT, notice in `reflections/LICENSE_AMD_FidelityFX.txt`; our changes are listed in `reflections/src/build_shaders.py`. Radiance cascades: Alexander Sannikov's published paper; no code taken.
