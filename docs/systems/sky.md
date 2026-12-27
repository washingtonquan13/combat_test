# Sky

**Files:** `world/sky/realistic_sky.gdshader` (~150 lines: composite, sun disk, stars, dither), `world/sky/sky_atmosphere.gdshaderinc` (atmosphere, `atmo_*`), `world/sky/sky_paint.gdshaderinc` (lights the painted clouds, `paint_*`, and the cloud clock), `world/sky/sky_wind.gdshaderinc` (the clouds' shape and wind, `wind_*`, shared with their shadow), `world/sky/cloud_shadow.gdshader` + `cloud_shadow_map.gd` (cloud shadows on the ground), `assets/sky/stars/` (the baked star list and Milky Way) + `tools/sky/bake_stars.py` that makes them, `world/sky/sky_atmosphere_luts.gd` (`SkyAtmosphereLuts` node: bakes the atmosphere LUTs on the GPU), `world/sky/sky_driver.gd` (`SkyDriver` node: owns the LUT node, steps `cloud_time`; with a `profile` it is the day/night rig), `world/sky/quarry_day_sky.tres` and `world/sky/quarry_dusk_sky.tres` (ShaderMaterial per mood). Dev benches: `world/sky/dev/`. Used by `world/goblin_quarry/quarry_environment.tres`; the rig sets the dusk look from `world/sky/profiles/temperate.tres` (`dusk_environment.tres` is no longer loaded by the game, only by dev tools); `goblin_quarry.gd` `_add_sky_driver()` creates the `SkyDriver` at runtime with that profile (not saved in the scene).
**Autoloads owned:** none

## Purpose
Draws the sky background and feeds the Environment's sky ambient light and reflections: a Hillaire 2020 LUT atmosphere (Rayleigh/Mie/ozone with multiple scattering), wind-blown cloud layers lit live by the sun and moon, a sun disk with limb darkening, the real night stars and Milky Way, and dither. In normal play the camera looks down and the sky is mostly off-screen, so its main job is the radiance cubemap (ambient + reflections). It also has to hold up in cutscenes and for a camera that looks up.
It does **not** own the sun: direction, colour and energy come from the scene's first DirectionalLight3D (`LIGHT0_*`), so the dusk swap that moves and recolours the sun moves the sky with it. It does not own fog, tonemapping or exposure (Environment).

## Structure
- `realistic_sky.gdshader` includes `sky_atmosphere.gdshaderinc` **first**, then `sky_paint.gdshaderinc` (the clouds call `atmo_sun_transmittance` and the other `atmo_*` exports).
- Atmosphere exports: `atmo_sky(dir, sun)` (sky-view LUT read, ground disc below the horizon), `atmo_below_horizon`, `atmo_sun_transmittance(alt_m, sun)`, `atmo_cloud_ambient(alt_m, sun)`, `atmo_aerial(dir, dist_m, sun, out T)` (`atmo_cloud_ambient` and `atmo_aerial` have had no caller since the 3D clouds went). Its four LUT samplers (`atmo_transmittance_lut`, `atmo_multiscatter_lut`, `atmo_ambient_lut`, `atmo_skyview_lut`) are filled by `SkyAtmosphereLuts`, which compiles the include's `ATMO_CORE` block as compute GLSL (RenderingDevice, Forward+ only).
- **No 3D clouds.** The volumetric cumulus layer was deleted on 2026-12-19 (user: the painted sky looks far better, and the camera never flies through clouds). Storms would be another painted sky. The last commit that has the old clouds is `5657bd26` (`sky_clouds.gdshaderinc`, its noise, `cloud_shape_ab.gd`).
- Composite (half-res pass, screen and cubemap): `COLOR = air * a + rgb`, `ALPHA = 1 - a`, where rgb and a (transmittance) come from `paint_clouds`. Full screen pass: `HALF_RES_COLOR` + sun disk x `atmo_sun_transmittance` x cloud gaps (clamped 60000) + stars + dither. Full cubemap pass: `HALF_RES_COLOR` only.
- **Clouds** (`sky_paint.gdshaderinc` + `sky_wind.gdshaderinc`, included after the atmosphere), drawn in the half-res pass between the air and the sun and moon. One seamless sheet of raw noise (R high streaks, G low deck, B torn scraps under it, A gap mask) is read on curved shells at `WIND_KM` (9, 2.8, 1.2, 2.8 km), each repeating every `WIND_TILE` km and sliding its own way and speed with the wind, so layers pass over each other and gaps drift through. The sheet gives **thickness** only; sun and moon light it live. `paint_amount` 0 = a clear sky (no texture read).
- `sun_irr = mix(1, LIGHT0_COLOR, light_color_amount) * LIGHT0_ENERGY * sky_exposure`.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Sky look per mood (all uniforms) | `world/sky/quarry_day_sky.tres`, `world/sky/quarry_dusk_sky.tres` | No (resources) |
| Painted sky of an area | a `SkyPainting` resource (`world/sky/sky_painting.gd`, files in `world/sky/paintings/`) given to `SkyDriver.painting` | No (resources) |
| Time on show (rig) | `SkyDriver._shown` (clock seconds: live `GameClock.seconds`, or a pin, or a time-lapse between) | No (the clock is saved; pins are not) |
| Script pins | `SkyDriver._pins` ([holder, hour], last wins) | No |
| Cloud clock | shader global `sky_cloud_clock` (visible sky, every frame) and uniform `cloud_time` (cubemap, stepped), both set by `SkyDriver` (`sky_driver.gd` `_process`, one static clock for all drivers) | No |

## Derived / cached state
- Atmosphere LUTs (`Texture2DRD`, owned by `SkyAtmosphereLuts`): all rebaked when atmosphere settings change; the sky-view LUT rebaked when the sun's height or `atmo_camera_altitude_m` changes. Each bake bumps `atmo_lut_epoch` (a uniform change, so the cubemap redraws).
- The radiance cubemap (Godot's) is a cache of this shader. It redraws when any uniform changes (so once per `cloud_time` step), when the DirectionalLight3D changes, and on screen resize. With `Sky.process_mode = INCREMENTAL` the redraw is spread over several frames. The first drawing is therefore kept for about 14 frames, so the LUTs must be bound and baked before it: `SkyDriver.snap()` (run from `_ready`) calls `SkyAtmosphereLuts.refresh()`. An area is added after the frame's `_process` calls and drawn in that same frame; LUTs left to their own `_process` came too late, read as white, and lit the whole area 3x too bright through the fade-in. Check an arrival frame by frame, as the player sees it, with `tools/sky/arrival_in_game.gd`.

## Public surface
- **Calls in:** none. Assign a material to `Environment.sky.sky_material`; change uniforms with `set_shader_parameter`. Any scene using this sky needs a `SkyDriver` (exports `world_environment`, `sun`, `time_step` = 1 s) or the LUTs stay unbound and the clouds frozen.
- `SkyDriver` follows environment swaps: each frame it points the LUT node at whatever sky material the WorldEnvironment holds.
- **Rig (`profile` set):** `pin(hour, holder)` / `unpin(holder)` (script pins, cutscenes; step 11 wires them), `@export pinned_hour` (area pin, -1 = live), `pin_hour()`, `snap()` (go to the target now and step the sky), `shown_seconds()`. Every SkyDriver joins group `SkyDriver.GROUP` (`&"sky_rig"`); the debug Time tab finds the focused rig through it. See "Day/night rig" below.
- **Painted sky:** `SkyDriver.painting` (needs a `profile`). The rig writes the resource's fields to the material on each sky step. Null = a clear sky. The quarry uses `uneasy.tres`: restless overcast with drifting gaps and dark scraps (user's pick, 12-19; the moving version approved the same day).
- **New painted sky:** copy `uneasy.tres` and change the wind, gaps, scraps, thickness and light; the sheet can be shared. A different sheet: `python -P tools/sky/paint_sheet.py <out.png>`, imported VRAM compressed, high quality, mipmaps on, `detect_3d/compress_to=0`. Stills without the painting: `sky_stills.gd --no-painting`.
- **Cloud shadows:** `CloudShadowMap` (child of `SkyDriver`) draws the low deck, scraps and gaps from above into a 1024 px picture, using the same shape code as the visible clouds, and lends it to the ground light as its projector. It redraws twice a second (or after a time skip) and slides with the wind in between. A drawing is lent two frames after it was asked for (`LEND_AFTER`): the engine copies the picture when it is lent, and sooner it could copy the old one. Patches fade to an even shade as the light sinks from 12° to 4°. It tints that light only, so it shades terrain, props and characters alike and leaves ambient and lamps alone. Godot 4.4 has no projector on a directional light: this needs the patched engine (`D:/godot_4.4.1_cloth`, built by `godot_patches/build.sh`: `cloud_shadow.patch`, beside `light_group.patch` and `sheen.patch`), which adds `RenderingServer.light_directional_set_projector_transform(light, world_to_uv)`. On a stock engine nothing is cast and nothing breaks. Gameplay light checks (`shadows.gd`) don't see cloud shadow.
- **Sun under a painted sky:** size, edge, glare, glow through cloud and lit cloud edges are `SkyPainting` fields, so they replace the area material's sun values
- **Signals:** none.

## Depends on
- `LIGHT0_DIRECTION / LIGHT0_COLOR / LIGHT0_ENERGY / LIGHT0_SIZE / LIGHT0_ENABLED`: the quarry's `DirectionalLight3D`, only at `sky_tod` 0 (no rig). With the rig the light is LIGHT_ONLY and the sky takes the body from `sky_tod_*` and the globals.
- With the rig: `GameClock` (`seconds`, `time_skipped`), `WorldManager.focused_viewport()`, `ScreenFade.is_covered()`, all looked up by path (`/root/...`) so tools without them still run.
- RenderingDevice (Forward+/Mobile) for the LUT bake.

## Update-cost rules (read before editing the shader)
| Rule | Why |
|---|---|
| Never use `TIME` or `POSITION` anywhere (shader or includes) | Either makes the radiance cubemap redraw every frame |
| Cloud motion = clock (seconds) x `wind_speed` (km per real second at the usual clock rate) toward `wind_to_deg`. The clock runs `SkyDriver.cloud_clock_rate` (6) clock s per real s, from `delta`; it is set apart from the day speed on purpose (20, the day rate, reads as a time-lapse). The visible pass reads the `sky_cloud_clock` global (project setting, set every frame); the cubemap pass reads `cloud_time`, stepped once per `time_step` real seconds whatever the rate | Every material uniform change redraws the cubemap; a non-texture global does not (it lives in a shared buffer, `MaterialStorage::global_shader_parameter_set`) |
| `Sky.process_mode = INCREMENTAL (2)`, `radiance_size = 256 (3)` | Cubemap filtering spread over frames |
| Expensive work only in the half-res pass; full pass only composites | The half-res pass runs over the whole screen every frame |
| Cubemap: the same clouds read blurred, no sun disk, no stars, no dither | The DirectionalLight gives the sun's specular |

## Tuning
1. `sky_exposure` against `Environment.tonemap_exposure` under AgX: the single brightness knob for sky + clouds.
2. `light_color_amount` (0 = atmosphere alone colours the sun; 1 = the light's colour on top). High values clip near the sun at dusk.
3. Atmosphere: `atmo_rayleigh_strength`, `atmo_mie_strength`, `atmo_ozone_strength`, `atmo_density`, `atmo_mie_g`, `atmo_ground_albedo` (**linear**), `atmo_haze_strength` (low haze; blends the ground disc into the horizon).
4. Clouds: the `SkyPainting` fields (`world/sky/sky_painting.gd`).
5. Sun: `sun_angular_diameter_deg` (2.0; the real 0.53 is a 5 px speck at 1280x720), `sun_disk_intensity`, `limb_darkening`, `sun_aureole_strength` (0.3; 1+ washes about 10° of sky) and `sun_aureole_width_deg` (1.5, exp falloff outside the disc). The aureole is added in the visible pass only, times sun irradiance, air transmittance and cloud clearance, so reflections and ambient are unchanged.

## Mood values (2026-12-11, stage 8; day exposure and haze from stage 21)
| | `sky_exposure` | `light_color_amount` | ozone / density | sun disk / dither |
|---|---|---|---|---|
| day | 3.75 | 0.3 | 1 / 1 | 200 / 0.008 |
| dusk | 5 (SKY-27; grade on) | 0.2 | 1 / 1 | 80 / 0.02 |
`atmo_haze_strength`: day 0, dusk 4.
Dusk uses ozone 1 / density 1 / colour 0.2 / exposure 4 because only that cleared the near-sun clipping (`reports/sky/*_x_all.png`).

Sun (`DirectionalLight3D`): day `light_color (1,0.93,0.8)`, `light_energy 2.3`, elevation about 38°; dusk `DUSK_SUN_COLOR (1,0.5,0.28)`, `light_energy 2.5`, elevation 3° / yaw -115.51° (SKY-26; was (1,0.86,0.72), 4.0, 11.59°) (constants in `world/goblin_quarry.gd`, applied by `_go_dusk()`).

## Measured cost (2026-12-11, dev PC, 1920x1080, camera 25° up, median GPU ms of 400 frames)
| Case | day | dusk |
|---|---|---|
| no sky (colour background) | 6.53 | 9.26 |
| after6 (old single-file shader) | 7.97 | 10.75 |
| after8 (includes), static sun, INCREMENTAL | 8.37 | 10.95 |
| after8, sun 1°/s, INCREMENTAL | 8.48 | 11.27 |
| after8, REALTIME static / 1°/s | 8.51 / 8.41 | 10.97 / 11.02 |
| no sky, stage 10 run | 6.59 | 9.27 |
| after10 (SKY-18), static sun, INCREMENTAL | 9.09 | 11.51 |
| after10, sun 1°/s, INCREMENTAL | 9.28 | 11.78 |
Sky cost about 2.5 ms day / 2.2 ms dusk after10 (after8: 1.8 / 1.7; after6: 1.4 / 1.6); the rise is SKY-17's 35 m near step plus SKY-18's finer far step. The frame is CPU-bound (16-19 ms median); max frame spikes of about 30 ms appear in both modes.

Stage 25 (SKY-21 defaults, legacy lighting), `tools/sky/sky_stills.gd --quarry --bench`: SubViewport 1920x1080, median GPU ms of 400 frames with the sky, then with a colour background. Not the same camera as the table above (that one was 25° up from the play view), so compare the sky cost column only roughly.
| View | day sky / no sky / cost | dusk sky / no sky / cost |
|---|---|---|
| hilltop view c (4° up) | 4.65 / 2.68 / 1.97 | 5.35 / 3.47 / 1.88 |
| char_up (camp, 1.6 m, 45° up) | 3.96 / 2.18 / 1.78 | 3.77 / 2.22 / 1.55 |
(Readings above this line are with the old 3D clouds, deleted 2026-12-19.) So the sky costs about 1.6-2.0 ms now: below after10 (2.5 / 2.2), above after6 (1.4 / 1.6). The gap to after6 is most likely the march step count (`cloud_steps_zenith` / `_horizon` 72 / 128, cubemap 20, vs 124f04cd's `clouds_samples` 32, cubemap 12), not the step switches: they are all 0 and skipped. Not measured in isolation.

Painted sky (2026-12-19, quarry, `sky_stills.gd --quarry --view b --bench`, same method): day 0.57 ms, night 0.61 ms (stars and Milky Way included; 0.44 ms with no clouds, looking up); the 3D clouds, deleted since, cost 2.88 ms at night. Cloud shadows are not in these numbers: live at 1080p a redraw frame takes about 2 ms longer, twice a second, and frames between cost nothing measurable.

Plan step 10 (2026-12-11, day/night rig, `reports/sky/step10/bench.gd`, logs beside it): hilltop view c, SubViewport 1920x1080, vsync off, `--fixed-fps 60`, live = the GameClock walked 1 clock s per real s (sky step every 2 s). Sky cost = median GPU ms with the sky minus the same frames with a colour background. Spike = per step, the worst GPU frame of the 6 after it minus the steady median (GPU times lag a frame or two).
| Case | N | sky median / p95 / max | no sky | sky cost | step spike median / max (N steps) | budget |
|---|---|---|---|---|---|---|
| static, old path (`sky_tod` 0), day | 600 | 4.52 / 4.76 / 5.08 | 2.57 | 1.95 | - | pass |
| live day | 1800 | 4.53 / 4.78 / 5.06 | 2.56 | 1.97 | 0.28 / 0.50 (15) | pass |
| live dusk | 1800 | 5.55 / 5.81 / 6.07 | 3.54 | 2.01 | 0.41 / 0.53 (15) | pass (max at the line) |
| live night, full moon | 1800 | 4.68 / 4.95 / 5.19 | 2.60 | 2.09 | 0.41 / 0.47 (14) | pass (at the line) |
| live -9° (moon weight 0.01-0.09) | 1800 | 6.76 / 7.03 / 7.44 | 2.60 | **4.16** | 0.48 / 0.69 (15) | **FAIL** |
| live -12° (weight 0.58-0.76) | 1800 | 6.79 / 7.13 / 16.0 | 2.68 | **4.12** | 0.49 / 5.07 (15, one outlier) | **FAIL** |
| frozen -12° (no steps) | 600 | 6.70 / 6.95 / 7.22 | 2.60 | **4.10** | - | **FAIL** |
| live -15° (weight 1) | 1800 | 4.76 / 5.03 / 5.30 | 2.61 | 2.16 | 0.39 / 0.54 (15) | marginal fail |
| static day, 45° up | 600 | 2.93 / 3.16 / 3.34 | 1.18 | 1.75 | - | pass |
| live -12°, 45° up | 1800 | 5.24 / 5.55 / 6.06 | 1.26 | **3.99** | 0.51 / 0.82 (15) | **FAIL** |
- **Step spikes are mostly not the sky:** with a colour background the same step frames spike 0.3-0.5 ms (the light turning redraws shadows), so the sky's own share is about 0-0.1 ms.
- **Twilight cross-fade:** any moon weight between 0 and 1 ran the half-res atmosphere and cloud march twice (`realistic_sky.gdshader` `sky()`), so the cost was +2.1 ms whether the weight was 0.01 or 0.7. The window (sun -15° to -9°, smoothstep tails) lasts about 108 real s per dusk and per dawn. **Fixed (2026-12-11):** (1) `sky()` calls `clouds_render_two` for 0 < weight < 1: the legacy branch marches the density once and lights each sample from both bodies (`legacy_body` per body per pixel, `legacy_source` per body per sample; transmittance and opacity are shared). (2) A body whose cloud light is exactly 0 skips its light march (`LegacyBody.lit`); the sky's sun is held at -5° (`sky_sun_min_deg`) = `cloud_afterglow_end_deg`, where the afterglow run-out is now forced to exactly 0 (asin rounding left 1e-7). The atmosphere is one sky-view LUT read per body, nothing to share. Day / dusk stills max diff 0 vs `reports/sky/step8/rig`; evening strip max diff 1/255 on one pixel each at -10° and -13°, 0 elsewhere.
- **After the fix** (`reports/sky/xfade/bench.sh`, 300 live frames, frozen 600; logs in `reports/sky/xfade/ab_before`, `ab_after`). The bench was run back to back on the old shader (HEAD copy in `reports/sky/xfade/before_src/`, `--shader`) and the new, cloud clock rate 1 for both. This session ran 0.1-0.2 ms slower across the board than the table above (old shader, live day 2.13 vs 1.97).

| Case | old shader | new shader |
|---|---|---|
| live day | 2.13 | 2.01 |
| live dusk | 2.14 | 2.03 |
| live night | 2.24 | 2.28 |
| live -9° | 4.38 | **2.49** |
| live -12° | 4.41 | **2.55** |
| frozen -12° | 4.31 | **2.43** |
| live -15° | 2.25 | 2.31 |

  The cross-fade is now night + 0.2-0.3 ms: the moon's light march (4 taps per sample) and its per-pixel setup (`atmo_sky` taps) still run per body. The rest over 2.1 is the single-body night cost itself (night and -15° are 2.2-2.3 in this session).
- **Moon + stars** (night, rig frozen, 6 alternating rounds of 300 frames): camera on the moon +0.045 ms, view c +0.019 ms. Budget 0.05: pass.
- **Rest skip** (`GameClock.advance`, 12 jumps of 1-8 h): worst of the 8 frames after a skip over the higher of the old / new steady median: median +0.32 ms, max +6.85 ms (one night-to-night jump, CPU frame 26 ms; not reproduced in the other 11, cause not looked into). Skipping into the cross-fade lands at once on its +2.1 ms steady cost.
- **LUT bakes** (RD timestamps around forced bakes, 60 each): one sky-view LUT about 0.02 ms, both about 0.02 ms, all four (a settings change, e.g. a skip) about 0.93 ms.

## Day/night paths and moods (plan step 3, 2026-12-11)

- **Celestial** (`world/sky/celestial.gd`): pure static maths.
  - The sun runs on one tilted circle about `DEFAULT_POLE` (0.328, 0.731, -0.599), which is `normalize(dusk x day)` of the two approved quarry poses. Both poses lie on the path to within 0.00001°.
  - Latitude 46.9°. Noon is 43.1° high. Declination 0 gives sunrise at 06:00 and sunset at 18:00, so the sun is up 36 of 72 minutes.
  - The approved poses occur at `DAY_HOUR` 13.708 (day, 38°) and `DUSK_HOUR` 17.707 (dusk, 3°). These and `DEFAULT_POLE` are typed-in constants: if an approved pose changes, re-derive them.
  - Day fraction 0 is midnight and the hour angle is `TAU*(f - 0.5)`. The sky turns clockwise around the visible pole.
- **Moon:** the point opposite the sun, pulled by phase within ±45° of hour angle (real motion would be ±180°), and lifted 5° toward the pole.
  - It is up at midnight in every phase: 33° at new moon, 48° at full. A near-new moon is up only 77% of the night, so the rig keeps a light floor.
  - Light the disc from `moon_lit_fraction(phase)`, not from the angle between sun and moon (the track is squeezed).
  - The phase is `fract(days / 8)` (`GameClock.moon_phase()`).
- **Stars:** `star_angle(seconds)` gives one turn per game day plus 1/96 turn of drift per day, running the same way as the sun.
- **SkyMood** (`world/sky/sky_mood.gd`): every value that differs between the shipped day and dusk looks (17 fields, found by walking every uniform and Environment property), plus night fields (ambient colour, sky contribution, stars, moon energy). Fields are named after the Environment property, shader uniform or light property they drive, so the rig can `set()` them directly.
- **SkyTimeProfile** (`world/sky/sky_time_profile.gd`): moods keyed on sun elevation, blended linearly and exact at each key; it also holds the path settings. `world/sky/profiles/temperate.tres` has the day key (38°) and the dusk key (3°), copied from the shipped files, so sampling at those elevations reproduces today's values bit for bit (27 fields checked). Step 9 added six night and twilight keys below 3° (see "Night and twilight").
- The scripts refer to each other by preload, not `class_name`, so headless `--script` runs work before a rescan.
- **Shader inputs (plan step 7):** `realistic_sky.gdshader` gains `sky_tod` (int, default 0).
  - At 0 every pass runs the old code: max diff 0 against HEAD (day and dusk, screen and cubemap).
  - At 1 the light leaves `LIGHT0` (DirectionalLight3D `sky_mode` LIGHT_ONLY), so `LIGHT0_SIZE` is ignored.
    - Two bodies: the sun (`sky_tod_body_*`) and the moon (`sky_tod_moon_body_*`), mixed by `sky_tod_moon_weight` (0 = sun alone, the day path unchanged; 1 = moon alone, no sun disc; between, air and clouds are lit by both and mixed, so the hand-over has no pop).
    - The visible passes take the directions from the globals `sky_sun_dir` / `sky_moon_dir`, raised to at least `sky_tod_sun_min_deg` / `sky_tod_moon_min_deg` (see "Night and twilight"). The globals are in `project.godot`, with defaults equal to the day sun, and stay the real directions (the moon disc's terminator uses them).
    - The cubemap pass takes `sky_tod_body_dir` / `sky_tod_moon_body_dir`. Globals do not redraw the cubemap, so the rig steps these material uniforms.
    - Irradiance is `*_color` (sRGB `source_color`: pass a Color) × `*_energy` × `sky_exposure`.
    - `SkyAtmosphereLuts.body_direction_override` (ZERO = follow the light) points the sky-view LUT at the sun; `second_body_direction` (ZERO = none) bakes `atmo_skyview_lut_2` for the moon. `atmo_sky` reads the bake made nearest its body's elevation (`atmo_skyview_mu`).
    - The grade (`sky_grade_*`) follows the real sun even while the moon lights the sky, so the afterglow's warm side stays where the sun set. A negative `sky_tint_toward_sun` (range now -1..10) dims the sun-side horizon band instead of warming it.
  - **Moon disc** (full pass only), from `sky_moon_dir` and `sky_moon_phase` (0 new, 0.5 full).
    - Sphere-normal terminator lit from the phase, toward the sun projected onto the disc. Lit-fraction tint. The unlit side covers nothing, so it takes the sky's colour: masking the sky over the whole disc drew a dark circle (12-19). `moon_sky_mask` hides part of the sky's glow under the lit side only; `moon_contrast` deepens the seas; `moon_earthshine` is 0.
    - × transmittance × cloud clearance, like the sun disc. Radiance is `moon_disc_intensity` × `sky_exposure`, independent of body energy.
    - Only pixels inside the disc cone do the work.
  - **Stars** are the real ones (2026-12-19): 5,044 naked-eye stars at their true places, brightness and colour, plus 17,000 invented fainter ones, denser along the Milky Way. `bake_stars.py` sorts them into 64 x 64 cells per cube face, so a pixel reads one cell (20 stars at most) from `star_catalogue`. Re-bake: `python -P tools/sky/bake_stars.py <stars.6.json> assets/sky/stars`, then import. Its layout constants are mirrored in the shader (`STAR_*`, `GALAXY_*`).
    - Every star is a point of the same width in screen pixels (`stars_point_size`), so it stays round and sharp at any resolution and zoom; brighter stars are brighter, and those above magnitude 2.6 get a faint glow (`stars_glow`), never a bigger disc. `stars_contrast` 0.8 is a little flatter than measured, so faint stars survive the game's bright night. They twinkle mostly near the horizon.
    - The Milky Way (`milky_way.png`, `stars_milky_way`) is painted from noise with its bright clouds and dark rift at their real places, and fades out near the horizon. It is faint at midnight on day 0 (the winter side) and strong about 48 days later.
    - The sky turns about `sky_star_pole` by `sky_star_angle` (`star_frame`); at angle 0 Orion is due south. Stars fade with sky luminance (`stars_fade_luminance`) rather than sun height, and are hidden near the moon and by cloud. `sky_tod` 0 keeps the old random `stars()`.
  - Cost at 1920x1080 night (median GPU ms of 5 rounds): off 2.331, stars 2.373, moon 2.353, both 2.384, so about +0.05 ms, at the step budget (noise about 0.02). Day at tod 1 matches tod 0 (2.561 vs 2.566).

## Day/night rig (plan step 8, 2026-12-11)

`SkyDriver` with a `profile` (`SkyTimeProfile`) drives the light, the Environment and the sky material from one time, `_shown`.
- **Owns copies.** In `_ready` it duplicates the WorldEnvironment's Environment, Sky and sky material, so the shared `.tres` files are never written. It sets the light to `sky_mode` LIGHT_ONLY and the material to `sky_tod` 1.
- **Time on show.** Target: a script pin (latest wins), else `pinned_hour`, else `GameClock.seconds`. A pin's hour is placed on the clock's current day, so moon phase and stars keep the real day. A pin change snaps while `ScreenFade.is_covered()`; otherwise it time-lapses there at `lapse_hours_per_second` (4), the short way round. `GameClock.time_skipped` snaps. Pins are not saved.
- **Every frame** (`_process`, values only written when they change):
  - `SkyTimeProfile.sample(sun elevation)` -> the Environment fields (`SkyMood.ENVIRONMENT_FIELDS`).
  - **One ground light.** Above `sun_fade_to_deg` (-1°) it is the sun: mood `light_energy` × smoothstep from -1° to `sun_fade_from_deg` (2°), mood colour and fog energy. Below it the moon (direction raised to at least `moon_light_min_elevation_deg` 20°, colour `moon_light_color` (0.62,0.74,1)): `moon_energy` × max(lit fraction, `moon_lit_floor` 0.25), ramped in over `moon_ramp_deg` (3°). The direction is the energy-weighted blend of the two (`_blend_dir`, lifted over the zenith), so the hand-off at -1° has no direction pop. Energy never drops below `light_energy_floor` (0.02), because Shadows (`shadows.gd` `_casts`) only reads a shadowed light with energy above 0; Shadow Step and obscurity stay alive at night (shadows then come from the moon). The light is turned only when its direction moves (1e-5), so a held time keeps the authored basis.
  - **Focused world only:** the globals `sky_sun_dir`, `sky_moon_dir`, `sky_star_angle`. With no world focused (tools, menu) every rig writes. Resident worlds keep processing their own light and Environment.
- **Sky step** (every `sky_step_seconds`, 2 real s, while the time moves; at once on a snap, a skip, or any frame that moves more than `sky_step_seconds` of clock time, e.g. each time-lapse frame; also when SDFGI goes on or off, since that decides who gets the ambient light): `SkyMood.MATERIAL_FIELDS`, the sun body (`sky_tod_body_dir` / `_color` / `_energy`), the moon body (`sky_tod_moon_body_*`), `sky_tod_moon_weight`, `sky_moon_phase` (from the shown time), and the two LUT directions. Each step redraws the radiance cubemap and may rebake the sky-view LUTs, which is why it is coarse. The moon weight is 1 - smoothstep over `sky_moon_below_deg` (-12°) ± `sky_moon_blend_deg` (3°); the moon's light on the clouds is scaled by `moon_cloud_scale` (0.5). Sun body energy = mood `light_energy` × 2^`sun_sky_stops`; moon body energy = mood `moon_sky_energy` × max(lit fraction, `moon_lit_floor`). While the light is the sun alone (`_light_is_sun`) the sky gets the light's exact direction, so by day the body colour, energy and direction equal the light's.
- **Identity (`reports/sky/step8/`):** pinned at `DAY_HOUR` / `DUSK_HOUR` the rig writes exactly the shipped values (float32; `value_probe.gd`). Stills against HEAD (`--fixed-fps 60`) differ only in isolated pixels on grass-blade edges and single sky pixels, which move with any change in resource loading (see the step 8 report).
- **Stills:** `tools/sky/sky_stills.gd --quarry` pins the rig at `DAY_HOUR` / `DUSK_HOUR` for `--mood day|dusk`; `--tod <hour>` pins any hour; `--timelapse` saves `<out>_hHHMM.png` for 12 hours; `--video <frames>` (with `--fixed-fps 30`) saves one whole day as that many JPG frames for a video, clouds drifting in step, `--from <hour>` sets the start, `--every <n>` saves only every nth frame; `--span <hours>` films that much instead of 24, `--cam "hour:yaw:pitch:fov;..."` moves the camera between poses, `--drift <x>` slows the clouds; `--moons` saves eight nights at `--tod` with the camera on the moon (`<out>_moon0..7.png`); `--paint k=v,k=v` changes the area's painting for that run only; `--hours "h,h,..."` pins those hours instead; `--elevs "deg,..."` pins sun elevations on the evening side (`--dawn`: morning side) and saves `<out>_e+DD.DD.png`; `--day N` moves the clock N days (moon phase). `--set` / `--variants` freeze the rig after the pin (profile cleared) so overrides stick.

## The natural timeline (2026-12-26, what the quarry runs)

`world/sky/profiles/natural.tres`, written by `tools/sky/natural_keys.py` (`python -I tools/sky/natural_keys.py`; change the curves there, not the keys). User: the old transition was "unrealistic and it felt jarring". It replaces `temperate.tres`, described in the next section and kept in the project.

Why the old one jarred: its brightness terms ran on separate schedules. The sun's fixed ground fade (2° to -1°), the moon's ramp, ambient, exposure and the sky's stops each had their own, so the evening sky dimmed, brightened again until -5° and dimmed again, the ground fell to almost nothing at -2°, and strong purple and pink were painted on top.

- **`light_in_keys`** (`SkyTimeProfile`): the keys hold the whole of the ground light. SkyDriver's own ramps (`sun_fade_*`, `moon_ramp_deg`, `sky_moon_below_deg`, `sky_moon_blend_deg`) are not used.
- **Sunlight** is worked out: air mass by sun height (Kasten and Young 1989) and an optical depth per colour. `SEEN_DIM` (0.45) and `SEEN_RED` (0.52) are the shares of the dimming and the reddening that are shown, for the eye getting used to them. The day key is the approved day look.
- **The sky gets the sun as it is above the air** (`sky_sun_color`, `sky_sun_energy`): the atmosphere dims and reddens it itself. Given the ground light it did so twice, and went black at sunset.
- **Sun to moon in the sky** runs from 0° to -13° (`sky_moon_from_deg`, `sky_moon_to_deg`), so the moon's sky is up before the sun's is gone, on the side away from the sun too.
- **The blue floor colour** (`FLOOR`, `SKY_SHARE`, `AMBIENT`) comes in from 12° and is strongest between 0° and -4°: the land is readable in blue light before the sun is up and after it is down. The first version kept the ground at night level until just before sunrise, which the user called unrealistic (12-26).
- **The painted colours of the old dusk** (violet overhead, orange round the sun, rose away from it: `ZENITH`, `HORIZON`, `AWAY`, `TOWARD_SUN`, `SKY_SATURATION`, `GRADE`) build from 20° and are gone by -13°. The user missed them in the first version and chose this one from a film of old, new and combined.
- 19 keys, blended linearly, set close enough that the curves they sample stay smooth.
- **Measured** (quarry, Emberlight LOW, screen brightness of 255): sunset, wide view looking west, 16:30 to 20:00: ups and downs of the sky beyond its net change 80 -> 18, darkest ground 3 -> 15. Sunrise, looking east, 04:00 to 07:30: 75 -> 7. At the real clock rate the first version's ground changed at most 0.13 from one frame to the next.
- **Left:** clouds go pink quickly about 1.5° before sunrise. At 0° the land is calmer than the old fiery red.

## Night and twilight, `temperate.tres` (plan step 9, 2026-12-11; replaced in the quarry 12-26)

Goal (user): a readable moonlit blue night, natural twilight, no pops; day and dusk unchanged. Twelve keys below the dusk key in `profiles/temperate.tres` (dawn uses the same keys, by elevation): the six named keys below plus in-between keys `tw_1`, `tw_3`, `tw_4`, `tw_6`, `tw_7`, `tw_8` that pin the seen sky's fade (fix round 7). Generator: `reports/sky/step9/r19m_keys.py` (= `r19m_head.py` overrides + `r19_keys.py` on top of `r18_keys.py`), then `mk.py` and `keys.py` (untracked). The table is r18; round 7 changes are listed after it.

| field | night -18 | switch -12 | nautical -9 | twilight -5 | civil -2 | sunset 0 |
|---|---|---|---|---|---|---|
| `tonemap_exposure` | 2.6 | 2.5 | 2.4 | 2.3 | 2.0 | 1.9 |
| `sky_exposure` | 5.75 | 5.6 | 6 | 6 | 6 | 6 |
| `ambient_light_energy` | 1.1 | 1.7 | 2.0 | 1.7 | 1.5 | 1.45 |
| `ambient_light_color` | (0.12,0.2,0.55) | (0.12,0.2,0.52) | (0.14,0.2,0.42) | (0.15,0.2,0.4) | (0.16,0.2,0.38) | (0.3,0.28,0.4) |
| `ambient_light_sky_contribution` | 0.3 | 0.35 | 0.35 | 0.5 | 0.85 | 0.85 |
| `adjustment_saturation` | 0.75 | 0.75 | 0.8 | 0.9 | 1.0 | 1.0 |
| `atmo_haze_strength` | 0 | 0.3 | 0.6 | 1.8 | 3 | 3.5 |
| `stars_intensity` | 1.5 | 0.8 | 0.5 | 0.2 | 0 | 0 |
| `light_color` | (0.55,0.65,1) | (0.6,0.65,0.9) | (0.85,0.55,0.55) | (1,0.5,0.35) | (1,0.5,0.35) | (1,0.5,0.3) |
| `moon_energy` | 0.3 | 0.3 | 0.28 | 0.22 | 0.12 | 0.05 |
| `sun_sky_stops` | 4.95 | 4.5 | 4.7 | 5.2 | 2.6 | 0.75 |
| `moon_sky_energy` | 0.45 | 0.38 | 0.45 | 0 | 0 | 0 |
| `sky_grade_amount` | 0 | 0.35 | 0.5 | 0.8 | 1 | 1 |
| `sky_tint_toward_sun` | 0 | -0.95 | -0.85 | -0.6 | 1 | 2.5 |

Other fields (contrast 1.05-1.1, fog albedo, `light_color_amount`, fog light energy, grade tints) are in the generator. Why:
- **Ambient stays source SKY.** In Godot, COLOR drops the sky cubemap entirely; the blue floor is `ambient_light_color` / `_energy` mixed in by a sky contribution below 1. This is how night ground stays readable and blue without a bright moon.
- **Bounced light (SDFGI) and the ambient floor.** The quarry's Environment has `sdfgi_enabled` with occlusion (+1 to 2 ms at 1080p). SDFGI reads the sky only from its cubemap and passes over the ambient colour, energy and sky contribution, which left dusk and night almost black. With it on, `SkyDriver` hands the three to the sky shader (`ambient_in_cubemap`, `ambient_in_cubemap_floor`), which mixes them into the cubemap pass, and sets the Environment's own to neutral. `BOUNCED_FLOOR_LIFT` brightens the night floor for the sky that hollows cannot see. Reflections read the same cubemap, so they take the floor colour too. Bodies and what they carry are left out of what light bounces off (`CharacterModel.leave_out_of_bounce`, called by `Unit.light_as_body`). Known: ground close behind a tent goes darker than it should at dusk. Compare on and off only with time frozen: moving clouds change the light between pictures.
- **Night raises `tonemap_exposure`** (1.9 at sunset to 2.6) instead of lighting the scene, so night reads as night and only the floor is lifted. `sky_exposure` is trimmed at night so the sky does not brighten with it.
- **The sky's sun is held at -5° or above** (`SkyDriver.sky_sun_min_deg`): the LUTs only resolve twilight to about there. Deeper twilight is dimmed by `sun_sky_stops` instead of moving the sun.
- **The moon is raised to 20°** (`moon_light_min_elevation_deg`, ground and sky): a low real moon gave black ground and a black dawn sky.
- **Sun and moon are cross-faded in the sky**, not switched: weight over -12° ± 3°. Between 0 and 1 the atmosphere is read once per body (a second sky-view LUT bake, `atmo_skyview_lut_2`) and the painted clouds are lit once per body.
- **Moonlit clouds** take half the moon's sky light (`moon_cloud_scale` 0.5): at full strength they read as day cumulus.
- **Seen sky vs sky light (`SkyMood.sun_light_stops`, round 7):** the clear sky had its own cliff at -4.5° to -5° (39/255 per degree): the LUT twilight falloff steepens while `sun_sky_stops` ramped linearly from -2° to -5° and the sun then freezes at the -5° clamp. The in-between keys reshape `sun_sky_stops` (0: 0.65, -1: 1.3, -2: 2.5, -3: 3.56, -4: 4.73, -5: 6.27, -6: 6.06, -7: 5.84, -8: 5.6, -9: 5.36). Raising the stops also dims the radiance cubemap and so the scene (reflections dominate the ground there), so `sun_light_stops` = r18's interpolated stops minus the new ones goes to the shader as `sky_tod_body_light_scale` = 2^stops, applied to the sun irradiance in the cubemap pass only (`realistic_sky.gdshader`). Scene light stays r18's; 0 (all day/dusk keys) = scale 1. View c foreground rows are identical to r18.
- **Camp ground at night (round 7):** with r18 the camp ground (`lum.py` ground column) rose from 42-44 at -3/-6 to 57-59 at -12/-18: below -6 the moon comes out of the quarry's shadow (light 1.4 -> 8-15 lin x1000) and `ambient_light_energy` peaked at 2.0 (-9), while fire and reflections stayed flat. Fix: ambient peaks at -6 and falls through the night, moon trimmed: `ambient_light_energy` -3: 1.57, -4: 1.63 (r18's, kept explicit), -5: 2.0, -6: 2.2, -7: 2.05, -8: 1.85, -9: 1.65, -12: 0.85, -18: 0.45; `moon_energy` -12: 0.24, -18: 0.2. Camp ground (mean of two runs, ±2 flicker) -1 46.5, -3 41.9, -6 47.0, -9 47.0, -11 46.9, -12 43.6, -13 43.8, -15 44.6, -18 43.8. A first try that raised -3/-4 ambient to about 2.7 made the view c foreground brighten from -2 to -4 (critic FAIL); with r18's values there it is flat (17.2 -> 16.7).
- **Negative `sky_tint_toward_sun`** dims the sun-side horizon band in deep twilight (no hot spot under the horizon).
- **Status: ACCEPTED by the user as good enough (2026-12-11), critic still FAILs smoothness; the open bumps below are known issues.** Suggested follow-up: move the sun's ground fade (`sun_fade_from`) and the other fixed ramps onto the profile keys so one timeline drives every brightness term. Fix round 7 (`reports/sky/step9/final7/`, recipe `final7.sh`, profile r19m) closed the -3°/-4° cloud drop (view c sky luminance per degree now at most about 10 from +2° to -8°; final6 had 31.6) and the camp night brightening (camp ground -6 46.2 -> -18 44.4; final6 41.7 -> 59.1). Cold critic (Fable) round 7a FAILed smoothness on the view c ground: a +1.5° -> +1° drop (the sun's ground fade, `sun_fade_from` 2°, unchanged since final6) and a -2° -> -4° foreground rise (from the first ambient overrides; fixed in 7b); camp and night readability PASSed. Re-check of 7b: FAIL on smoothness again (2 and 3 PASS): the +1.5° -> +1° sun ground fade remains, and the camp ground dips at -3° (41.6 -> 35.0 -> 39.4 at -1/-3/-6) because ambient now peaks at -6 while -3 keeps r18's 1.57. Still open: the far-plain band (view c rows below the horizon) brightens from -2° to -5° as the seen sky fades more slowly; moon cloud light switching on at -10° to -11°; dawn horizon hot spot; sunrise blowout. Day/dusk identity vs `reports/sky/step8/rig` on the final r19m profile (`reports/sky/step9/id4`): views a, c, sun_near max diff 0, 0 differing pixels.
- Placeholders from step 8 that stay on the rig (not per key): moon colour, moon min elevation, lit floor, ramps, `sky_sun_min_deg`, switch angle and blend, `moon_cloud_scale`. Per key: `moon_energy`, `sun_sky_stops`, `moon_sky_energy`.

## Licences and credits
| Source | Licence | Used |
|---|---|---|
| Sébastien Hillaire, "A Scalable and Production Ready Sky and Atmosphere Rendering Technique" (EGSR 2020) and its reference code | MIT, Copyright (c) 2020 Epic Games, Inc.; notice in `sky_atmosphere.gdshaderinc` | Transmittance / multiple-scattering / sky-view LUTs, aerial perspective |
| GDQuest godot-4-stylized-sky | MIT | Half-res / full pass layout only; no code or art remains |
| NASA Scientific Visualization Studio, CGI Moon Kit (Ernie Wright, 2019): LROC WAC colour map, `assets/sky/moon/moon_color_2k.jpg` (2048x1024) | Public domain (NASA media; credit "NASA's Scientific Visualization Studio") | Moon disc albedo (`moon_albedo_map`) |
| d3-celestial `stars.6.json` (Olaf Frohn), from the XHIP / Hipparcos catalogue (VizieR V/137D) | BSD 3-Clause; text in `assets/sky/stars/LICENSE.txt` | Real star positions, brightness and colour in `star_catalogue.tres` |
| Faint stars and `milky_way.png` | ours (made by `tools/sky/bake_stars.py`) | Star density and the Milky Way |
| Cloud sheet, `world/sky/paintings/uneasy_sheet.png` | ours (made by `tools/sky/paint_sheet.py`) | Cloud layers and their ground shadows |
| Noise textures | ours (FastNoiseLite weather map; blue noise by our void-and-cluster script, since deleted) | Weather map, jitter tile |

## Assumptions and invariants
- The first DirectionalLight3D is the sun and `LIGHT0_DIRECTION` points *toward* the sun.
- The camera is treated as standing at `atmo_camera_altitude_m` (300 m) for the whole sky.

## Known issues / limits
| # | Issue | Evidence | Status |
|---|---|---|---|
| SKY-11 | Volumetric fog drew over the sky (grey-brown sky); `volumetric_fog_sky_affect = 0` in both envs, so the fog does not haze the sky — the atmosphere does that itself | env `.tres` | WORKAROUND |
| SKY-12 | Dusk retune (AgX): env `ambient_light_energy` 0.5->3.0, `tonemap_exposure` 1.4->1.8, `volumetric_fog_density` 0.011->0.008; sky `sky_exposure` 5->8, `light_color_amount` 0.8->0.65, `ozone_strength` 1->1.5, `forward_lobe_g` 0.8->0.7, `detail_strength` 0.25->0.15. Overhead is now blue (purple-grey at sun 3°), horizon keeps gold. Pass 2: the play camera was dark and orange because the light there is the grazing dusk sun, not ambient; dusk sun `light_energy` 1.7->4.0 (`DUSK_SUN_ENERGY`, colour and angle unchanged), so ambient 3.0->1.0 and exposure 1.8->1.6. Play camera now warm and readable with long shadows, face lit warm, fire core not clipping | `reports/sky/dusk_*_after3*.png`, `reports/sky/tonemap/*_v3.png` | FIXED (check in game) |
| SKY-13 | Dusk read as hazy afternoon at sun 11.6° (lavender-grey sky, white horizon haze). Sky only, sun untouched: `mie_strength` 2->1, `ozone_strength` 1.5->0.6, `atmosphere_density` 1->2.2 (longer horizon path reddens it), `sky_exposure` 8->6, `light_color_amount` 0.65->0.85. Horizon now an orange band. Environment unchanged | `world/sky/quarry_dusk_sky.tres`; `reports/sky/dusk_*_after4*.png` | FIXED (check in game) |
| SKY-16 | Stage 8: shader split into `sky_atmosphere.gdshaderinc` (LUT atmosphere) + `sky_clouds.gdshaderinc`; old single-scattering atmosphere, `sun_transmittance`, flat-ground branch (`visible_ground_cutoff`) and old cloud march deleted; `SkyDriver` added; `cloud_offset_km` -> `cloud_wind_kmh` (18, 6) + `cloud_time`; cloud planet radius 6371 -> 6360; blue noise `L8` -> `Lum8`. Dusk: ozone 2 -> 1, density 1.3 -> 1, `light_color_amount` 0.6 -> 0.2, `sky_exposure` 7 -> 4 (clears near-sun clipping). **Open:** dusk at sun 11.6° now reads as late afternoon (blue zenith, white-gold horizon) rather than dusk; warm only near sun 3°. Close clouds overhead (view b) show a dark smeared blob inside the body and visible blue-noise grain on edges (static noise, no temporal accumulation). Sharp horizon edge still OPEN and a little worse: the sky's ground disc meets the sky in a step of 19/255 over 2 rows at dusk (after6 9) and 31 at sun 3° (after6 22), column mean, `*_c_after8*.png`. Far band now reads as separate cumulus (froth reduced, by eye). Tops at sun 3° still about as bright as the sides (open). Godot reports 1 leaked RD texture at exit (LUT node) | `realistic_sky.gdshader`, both includes, `sky_driver.gd`, both sky `.tres`, `blue_noise_64.tres`, `goblin_quarry.gd`; `reports/sky/*_after8*.png` | DONE (dusk mood + near-cloud blob OPEN) |
| SKY-22 | Dusk reads as late afternoon (blue zenith, white-cream clouds) at sun 11.6°; the legacy cloud lighting did not change that, and 0.15 ambient does not turn dusk bellies black | `reports/sky/r25_dusk_*.png` | FIXED by SKY-26 |
| SKY-24 | Heavy horizon haze band: stays with `atmo_haze_strength` 0, so it comes from the environment side (fog in `quarry_environment.tres` / `dusk_environment.tres`), not the sky shader | `reports/sky/day_c_r17_*.png` | OPEN (env files, not sky) |
| SKY-25 | Sun read as a speck (0.53° disc, about 5 px at 1280x720). Disc now 2.0° (limb darkening and soft edge kept) plus an aureole: `sun_aureole_strength` 0.3, `sun_aureole_width_deg` 1.5, visible pass only, hidden by clouds like the disc. Tried aureole 1 and 4 at width 2.5 (white blob about 10° wide, washes the sky) and 0.1 / 1.5 (barely there) and 0.3 / 3 (too wide). Shader defaults and both sky `.tres` set; no glow or env change. cliff_top is pixel-identical to r25 | `realistic_sky.gdshader`; `reports/sky/r27_sun_strip.png` (1280x720, `sky_stills.gd --view sun_near --size --variants`) | DONE |
| SKY-26 | Dusk as dusk, not late afternoon (user approved). `goblin_quarry.gd`: `DUSK_SUN_ELEVATION_DEG` 11.59 -> 3 (yaw unchanged), `DUSK_SUN_COLOR` (1,0.86,0.72) -> (1,0.5,0.28), `DUSK_SUN_ENERGY` 4.0 -> 2.5. Dusk sky `sky_exposure` 4 -> 6.4 (the lower sun's transmittance darkens the sky). `dusk_environment.tres` not changed: camp stays readable (fire, tents, crates, palisade), though at 3° the camp floor sits in the cliff/palisade shadow and is lit by ambient. 5° (colour (1,0.62,0.38), energy 3.0, exposure 5.3) reads as golden hour. Tried, left off: dusk `atmo_ozone_strength` 2.5 (violet zenith, purple cast on the ground; candidate if the user wants more violet). The camp view shows no character: the raid units were not in frame. Day cliff_top pixel-identical to r27 | `world/goblin_quarry.gd`, `world/sky/quarry_dusk_sky.tres`; `tools/sky/sky_stills.gd` (`--view camp`, `sun_elev`/`sun_color`/`sun_energy`/`env.*` variant keys); `reports/sky/r28_dusk_strip.png` | DONE (check in game) |
| SKY-27 | Dusk sky colour art-directed (user approved): physics alone gave a grey-lavender zenith and a pale horizon at sun 3°. New `sky_grade_*` uniforms in `realistic_sky.gdshader`, visible pass only: the clear-sky atmosphere (`atmo_sky * sun_irr`, recomputed at full res) is recoloured and the difference added times the cloud transmittance (`clear`). So clouds keep their own lighting (thin cloud edges take some of the tint), and the radiance cubemap, ambient and ground never see it (camp and ground pixels unchanged across variants). Tints are hue only (luminance-normalised): `sky_zenith_tint`, `sky_horizon_tint` (sun side), `sky_horizon_tint_away`, `sky_horizon_tint_width`, `sky_tint_toward_sun` (band brightness toward the sun), `sky_grade_saturation`. The grade fades by sun elevation: full at `sky_grade_full_deg` 5, zero at `sky_grade_zero_deg` 20. Defaults are neutral (amount 0); dusk `.tres` values: zenith (0.5,0.4,1), horizon (1,0.45,0.15), away (1,0.4,0.6), width 0.2, toward sun 3, saturation 1.5. Washout check: `sky_exposure` 6.4 -> 5 deepens the zenith under AgX (shipped); grade A (milder, saturation 1.2) is in the strip. Day cliff_top pixel-identical to r27 | `realistic_sky.gdshader`, `quarry_dusk_sky.tres`; `sky_stills.gd` (`r:g:b` vec3 variant values); `reports/sky/r29_dusk_grade_strip.png` | DONE (check in game) |
| SKY-28 | Clouds moved in a visible jump once a second (user: "choppy"). **Cause:** the visible sky read `cloud_time`, which `SkyDriver` stepped at 1 Hz so the radiance cubemap would not redraw every frame. **Fix:** the visible pass reads a new project shader global `sky_cloud_clock`, set every frame; a non-texture global never marks the sky dirty, so the cubemap still redraws only per `cloud_time` step (it keeps that clock: only ambient and reflections see it). One static clock is shared by all `SkyDriver`s so resident worlds don't fight over the global. Probe (sky only, wind x170 for a measurable shift): consecutive frames that change 0/59 -> 59/59, frame time 0.83 -> 0.85 ms | `realistic_sky.gdshader`, `sky_clouds.gdshaderinc`, `sky_driver.gd`, `project.godot` `[shader_globals]` | FIXED (check in game) |
| SKY-33 | Cloud shadows could jump once: at low sun, at the sun-to-moon hand-off, or after a time skip | `cloud_shadow_map.gd`: patches fade out at low light; a drawing is lent only once finished. Checked at 8 hours of the day; film of the ground from above shows no jump | FIXED (12-19) |
| SKY-2, SKY-4, SKY-6, SKY-10, SKY-14, SKY-15, SKY-17, SKY-18, SKY-19, SKY-20, SKY-21, SKY-23, SKY-29, SKY-30, SKY-31, SKY-32 | Faults, tests and tuning of the 3D clouds. Full text in this file at `5657bd26` | deleted with the 3D clouds | GONE (12-19) |
| SKY-3 | Single scattering atmosphere: no multiple scattering in the air, so twilight after sunset is too dark and the horizon slightly too saturated | `integrate_scattering` | SUPERSEDED by SKY-16 (Hillaire multiple-scattering LUT) |
| SKY-5 | The low deck and scraps shadow the ground. Still missing: the high layer, volumetric fog and the atmosphere (no god rays) | `cloud_shadow_map.gd` | LIMIT |
| SKY-7 | Sun disk radiance is clamped (`sun_disk_intensity`, max 60000) instead of physical ~15000x irradiance, to stay in fp16 and keep bloom sane | `sky()` | WORKAROUND |
| SKY-8 | With `atmosphere_at_half_res` the horizon line and the sun's Mie glow are upsampled from half res | `sky()` | SUPERSEDED by SKY-16 (atmosphere always from the sky-view LUT in the half-res pass) |
| SKY-9 | `HALF_RES_COLOR` is assumed valid in the cubemap full pass | `sky()` cubemap branch | Renders show sky-lit ambient as expected; not checked in isolation |

## Tests
None automated. Before/after stills in `reports/sky/` (`<mood>_<a|b|c>_<before|after>[_sun3].png`: a = play camera 45° / 25 m, b = looking up, c = horizon; sun3 = dusk sun at 3°; `after2` = after the SKY-12 dusk retune; `after3` = dusk sun 4.0 + SKY-2 detail fade; `after4` = SKY-2 `textureLod` fix + SKY-13 dusk sky; `after5` = SKY-14 clouds + dusk; `after6` = SKY-15 sky ambient, blue noise, dusk play view; `after8`/`after9`/`after10` = SKY-16/17/18). 2x crops of view c before/after `after4`: `cloud_edge_crop_2x_before_after.png` (dusk), `cloud_band_crop_2x_before_after.png` (day); `day_cloud_crop_2x_before_after5.png` = view b day cloud, `after4` vs `after5`. `day_cloud_crop_2x_before_after6.png` and `dusk_tower_crop_2x_before_after6.png` = `after5` vs `after6`. Character checks under AgX in `reports/sky/tonemap/` (`<mood>_<face|half|play|fire>[_sun3].png`; `_v3` = after the dusk sun change).

