// =============================================================================
// sky_clouds.gdshaderinc: volumetric cumulus layer for the realistic sky.
//
// Owner doc: docs/systems/sky.md. Include AFTER the atmosphere include
// (world/sky/sky_atmosphere.gdshaderinc, or world/sky/dev/atmo_stub.gdshaderinc
// in the dev shader). For atmosphere data this file calls ONLY:
//   atmo_sun_transmittance(altitude_m, sun_dir)   air transmittance to the sun
//   atmo_cloud_ambient(altitude_m, sun_dir)       upper-hemisphere sky fluence
//                                                 (2*PI*L for a uniform sky)
//   atmo_aerial(view_dir, dist_m, sun_dir, out T) air in-scatter in front of
//                                                 the cloud + air transmittance
//   atmo_sky(view_dir, sun_dir)                   sky radiance along a direction
//                                                 (legacy lighting's ambient only)
// All four are per unit sun irradiance.
//
// Exports:
//   vec4 clouds_render(vec3 ray_origin_m, vec3 view_dir, vec3 sun_dir,
//                      vec3 sun_irradiance, vec2 screen_uv, float time_s)
//     rgb = radiance added in front of the background (cloud light seen
//           through the air, plus the air in-scatter in front of the cloud
//           that the cloud's opacity would otherwise remove), already
//           multiplied by sun_irradiance;
//     a   = transmittance of the clouds (1 = clear).
//     Composite: COLOR = background * a + rgb.
//     time_s: pass the `cloud_time` uniform (seconds, set by script). Never TIME.
//
// -----------------------------------------------------------------------------
// ORIGIN AND LICENCES
//
// 1. Clay John, godot-volumetric-cloud-demo (clouds.gdshader)
//    https://github.com/clayjohn/godot-volumetric-cloud-demo
//    Ported from it (re-written for kilometres, our uniforms and textureLod):
//      cloud_remap()                  remap()
//      cloud_hg()                     henyey_greenstein()
//      cloud_mix_gradients()          mixGradients() (top used in cloud_shape;
//                                     the base is a fixed ramp after the remap)
//                                     (stratus / stratocumulus / cumulus
//                                     constants and type weights unchanged)
//      cloud_density()                density(): Perlin-Worley shape remap,
//                                     height gradient, coverage remap and
//                                     *= coverage, detail erosion flipped from
//                                     wispy (bottom) to billowy (top), final
//                                     pow((1-h)*0.8+0.5)
//      cloud_light_energy()           march()'s light march: 6 cone samples
//                                     offset by (sun_dir + v_j * j) * step at
//                                     mip j, one long sample at 18 steps on a
//                                     coarse mip, dual Beer max(exp(-d),
//                                     0.7 exp(-0.25 d)), max of three HG lobes
//                                     (0.6, 0.4 - 1.4 sun_y, -0.2)
//      wind / evolution               shape and weather drift with the wind,
//                                     erosion moves against it and rises
//    Changed: the cone vectors are our own (the demo's RANDOM_VECTORS were not
//    copied); TIME -> cloud_time; per-step lighting is integrated with
//    Hillaire 2016's energy-conserving form instead of the demo's
//    "* alpha" accumulation; the demo's ambient (ground colour to white)
//    is replaced by sky fluence with height and density occlusion; aerial
//    perspective by atmo_aerial(); mips chosen from pixel footprint;
//    early exit; cheap shape test before erosion and light march.
//    The demo credits A. Schneider, "The Real-Time Volumetric Cloudscapes of
//    Horizon: Zero Dawn" (SIGGRAPH 2015) for the method.
//
//    MIT License
//    Copyright (c) 2007-2021 Juan Linietsky, Ariel Manzur.
//    Copyright (c) 2014-2021 Godot Engine contributors.
//
//    Permission is hereby granted, free of charge, to any person obtaining a copy
//    of this software and associated documentation files (the "Software"), to deal
//    in the Software without restriction, including without limitation the rights
//    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//    copies of the Software, and to permit persons to whom the Software is
//    furnished to do so, subject to the following conditions:
//
//    The above copyright notice and this permission notice shall be included in
//    all copies or substantial portions of the Software.
//
//    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//    SOFTWARE.
//
// 2. Sébastien Hillaire, TileableVolumeNoise
//    https://github.com/sebh/TileableVolumeNoise
//    Ported: the channel layout of the two noise textures (baked by
//    tools/sky/make_cloud_noise.py, also a port of it) and the shape remap in
//    cloud_shape():  fbm = 0.625 G + 0.25 B + 0.125 A;
//                    base = remap(R, -(1 - fbm), 1, 0, 1)
//    and the detail octave weights 0.625 / 0.25 / 0.125 in cloud_density().
//
//    MIT License
//    Copyright (c) 2017 Sébastien Hillaire
//    (Same permission notice and warranty disclaimer as above.)
//
// 3. Ours: weather layering (two scales of coverage), shape-noise contrast
//    (cloud_shape_floor), erosion fading with distance, pixel-footprint mips,
//    height + density ambient occlusion, adaptive ray steps with a coarse
//    empty-space stride, aerial composite.
//
// -----------------------------------------------------------------------------
// UNITS: km inside the cloud code, metres at the atmosphere contract.
// UPDATE COST: any uniform change (cloud_time included) re-renders the
// radiance cubemap. Step cloud_time coarsely from the script (see
// docs/systems/sky.md); the cubemap pass uses the cheap march below.
// =============================================================================

// -----------------------------------------------------------------------------
// TEXTURES
// -----------------------------------------------------------------------------
group_uniforms cloud_textures;
// 128^3 RGBA: R Perlin-Worley, GBA Worley fBm (world/sky/noise/cloud_shape_128.png)
uniform sampler3D cloud_shape_noise : filter_linear_mipmap, repeat_enable;
// 32^3 RGB Worley fBm (world/sky/noise/cloud_detail_32.png)
uniform sampler3D cloud_detail_noise : filter_linear_mipmap, repeat_enable;
// Seamless 2D noise, .r used (world/sky/cloud_weather_noise.tres). Read at
// three scales: coverage, large-scale banks/clearings, cloud type.
uniform sampler2D cloud_weather_map : filter_linear_mipmap, repeat_enable;
// 64x64 blue noise, .r (world/sky/blue_noise_64.tres)
uniform sampler2D cloud_blue_noise : filter_nearest, repeat_enable;
// 64^3 inverted cellular billow (world/sky/cloud_billow_noise.tres), .r.
// Body and erosion noise of the procedural shape (cloud_shape_mode 1).
uniform sampler3D cloud_billow_noise : filter_linear, repeat_enable;

// -----------------------------------------------------------------------------
// TIME AND WIND
// -----------------------------------------------------------------------------
group_uniforms cloud_wind;
// Seconds. Set by script (game clock); passed to clouds_render as time_s.
// Each change re-renders the radiance cubemap: step it coarsely. Read only
// by the cubemap pass; the visible sky reads sky_cloud_clock below.
uniform float cloud_time = 0.0;
// The same clock, set every frame by SkyDriver (project shader global). A
// non-texture global lives in a shared buffer and never marks the sky dirty
// (MaterialStorage::global_shader_parameter_set), so the visible sky moves
// smoothly while the radiance cubemap still redraws only per cloud_time step.
global uniform float sky_cloud_clock;
// Drift of the cloud field, km/h along world x and z.
uniform vec2 cloud_wind_kmh = vec2(18.0, 6.0);
// Erosion noise speed against the wind and upward (km/h): clouds boil and
// change shape instead of sliding as rigid stamps (Clay John's demo).
uniform float cloud_evolve_kmh : hint_range(0.0, 20.0, 0.1) = 3.0;

// -----------------------------------------------------------------------------
// SHAPE
// -----------------------------------------------------------------------------
group_uniforms cloud_shape;
uniform float cloud_bottom_km : hint_range(0.2, 8.0, 0.05) = 1.5;
uniform float cloud_thickness_km : hint_range(0.2, 8.0, 0.05) = 2.0;
// Coverage scale (Schneider/Clay John cloud_coverage): 0 clear .. 1 overcast.
uniform float cloud_coverage : hint_range(0.0, 1.0, 0.01) = 0.6;
// Shape-noise contrast: the remapped Perlin-Worley base is stretched from
// [floor, 1] to [0, 1] (see cloud_shape). 0 = off.
uniform float cloud_shape_floor : hint_range(0.0, 0.95, 0.01) = 0.75;
// Coverage map repeat (km): size of a cloud group. 15..40.
uniform float cloud_weather_scale_km : hint_range(4.0, 200.0, 0.5) = 24.0;
// Second, large read of the map: clear stretches and denser banks (km).
uniform float cloud_weather_large_km : hint_range(20.0, 1000.0, 1.0) = 60.0;
// 0 = no large-scale variation; 1 = large clear stretches.
uniform float cloud_weather_variation : hint_range(0.0, 1.0, 0.01) = 0.8;
// Weather contrast: coverage = smoothstep(0.5 - c, 0.5 + c, map).
uniform float cloud_weather_contrast : hint_range(0.05, 0.5, 0.01) = 0.22;
// Cloud type: -1 all stratus, 0 map-driven, +1 all cumulus.
uniform float cloud_type_bias : hint_range(-1.0, 1.0, 0.01) = 0.35;
// Noise repeats (km). Shape 4..12 (Clay John 12.5), detail 0.5..1.5 (1.0).
uniform float cloud_shape_scale_km : hint_range(1.0, 40.0, 0.1) = 7.0;
uniform float cloud_detail_scale_km : hint_range(0.1, 5.0, 0.05) = 0.9;
// Erosion strength (Clay John 0.4, Schneider 0.2).
uniform float cloud_erosion : hint_range(0.0, 1.0, 0.01) = 0.4;
// Footprint LOD: erosion falls to cloud_far_erosion of its strength as the
// detail mip goes from 1 to 4 (the erosion noise is then averaged away and
// only thins the mass), so far clouds read as whole masses, not popcorn.
uniform float cloud_far_erosion : hint_range(0.0, 1.0, 0.01) = 0.35;
// Weather coverage below this makes no cloud (fades in over +0.1). Without
// it the coverage remap leaves the odd noise peak standing where the map
// is thin: tiny loose puffs floating beside the real clouds.
uniform float cloud_puff_cut : hint_range(0.0, 0.6, 0.005) = 0.35;
// Flat bases: the bottom of the height gradient is applied after the
// coverage remap, as a sharp ramp over this fraction of the layer, so every
// cloud is cut at the condensation level (the top stays in the remap and
// rounds). 0.05 x 2 km = 100 m.
uniform float cloud_base_ramp : hint_range(0.005, 0.3, 0.005) = 0.05;
// Extinction per km at density 1. Density after the coverage remap is small
// (scaled by coverage), so this is higher than real cumulus' 50..120 /km.
uniform float cloud_extinction : hint_range(1.0, 1000.0, 1.0) = 160.0;
// Rays are cut here; the layer thins to nothing over the last quarter.
uniform float cloud_max_distance_km : hint_range(10.0, 300.0, 1.0) = 90.0;

// -----------------------------------------------------------------------------
// PROCEDURAL SHAPE (SKY-19): the stage-5..8 density of commit 124f04cd
// -----------------------------------------------------------------------------
// 0 = Perlin-Worley (Clay John / Hillaire remap, the SKY-18 shape above).
// 1 = procedural: weather-map coverage x billow body x a flat-based cumulus
//     profile, cut by a narrow smoothstep threshold (the crisp, wide,
//     flat-based clouds of after6). Uses the cloud_proc_* uniforms below
//     instead of cloud_coverage .. cloud_extinction; wind, march, lighting
//     and the atmosphere are shared.
group_uniforms cloud_procedural;
// 2 = cumulus fields (SKY-20, option; mode 1 is the default): see the cloud_cu_* group below.
uniform int cloud_shape_mode : hint_range(0, 2, 1) = 1;
// Coverage threshold: 1 - density is the cut on coverage x body x profile.
uniform float cloud_proc_density : hint_range(0.0, 1.0, 0.01) = 0.5;
// Half-width of the cut: the edge sharpness (after6: 0.04).
uniform float cloud_proc_smoothness : hint_range(0.005, 0.5, 0.005) = 0.04;
// Interior ramp: density reaches 1 this many times faster than linear.
uniform float cloud_proc_edge_gain : hint_range(1.0, 10.0, 0.1) = 2.5;
// Density below this is removed (cleans the thin skirt).
uniform float cloud_proc_floor : hint_range(0.0, 0.5, 0.005) = 0.05;
// Coverage map repeat and its large-scale banks / clearings (km).
uniform float cloud_proc_scale_km : hint_range(2.0, 200.0, 0.5) = 32.0;
uniform float cloud_proc_weather_km : hint_range(20.0, 600.0, 1.0) = 80.0;
uniform float cloud_proc_weather_variation : hint_range(0.0, 1.0, 0.01) = 0.9;
// Billow body and erosion repeats (km) and strengths.
uniform float cloud_proc_body_km : hint_range(0.5, 20.0, 0.1) = 2.5;
uniform float cloud_proc_body_strength : hint_range(0.0, 1.0, 0.01) = 0.8;
uniform float cloud_proc_detail_km : hint_range(0.1, 5.0, 0.05) = 0.8;
uniform float cloud_proc_detail_strength : hint_range(0.0, 1.0, 0.01) = 0.45;
// Erosion fades out between these distances (km): far clouds keep the body.
uniform float cloud_proc_detail_fade_start_km : hint_range(0.0, 90.0, 0.5) = 10.0;
uniform float cloud_proc_detail_fade_end_km : hint_range(0.0, 90.0, 0.5) = 30.0;
// Extinction per km at density 1 (procedural density is 0..1, not scaled
// by coverage, hence far lower than cloud_extinction).
uniform float cloud_proc_extinction : hint_range(1.0, 200.0, 0.5) = 30.0;
// Light march for the procedural shape: step and extinction scale. Its
// density is ~5x the PW density at 1/5 the extinction, so the PW light
// march (60 m, x1) leaves every point fully sunlit: no shaded body, no rim.
// 124f04cd used 80 m doubling steps at x2.5.
uniform float cloud_proc_light_step_km : hint_range(0.01, 0.5, 0.005) = 0.1;
uniform float cloud_proc_light_scale : hint_range(0.1, 8.0, 0.05) = 4.0;
// SKY-21 mode-1 evolution steps (each 0 = off; all shipped off, SKY-21).
// Step 1, rims: 124f04cd's lighting back on the procedural shape. Sun light is
// a sum of Beer octaves (1, .5 e^-.5o, .25 e^-.25o) instead of the flat
// max(Beer, 0.7 soft Beer), plus powder on thin edges away from the sun and a
// darker base. 0..1 blends from the after11 lighting.
uniform float cloud_proc_rim : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float cloud_proc_rim_sun_gain : hint_range(0.0, 20.0, 0.05) = 5.0;
uniform float cloud_proc_rim_powder : hint_range(0.0, 1.0, 0.01) = 0.6;
uniform float cloud_proc_rim_base_dark : hint_range(0.0, 1.0, 0.01) = 0.4;
// Cool shadow: ambient saturation in mode 1 when the rim step is on.
uniform float cloud_proc_rim_ambient_saturation : hint_range(0.0, 1.0, 0.01) = 0.75;
// Step 2, vertical build: top height = thickness x mix(lo, hi, coverage).
// Needs cloud_thickness_km = old thickness x hi (2.0 x 1.6 = 3.2 in the sky
// .tres files): the after11 profile then sits in the lower 1/hi of the layer.
uniform float cloud_proc_build : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform vec2 cloud_proc_build_range = vec2(0.6, 1.6);
// Step 3, fine billows on near clouds (km repeat, strength, fade km).
uniform float cloud_proc_fine_strength : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float cloud_proc_fine_km : hint_range(0.05, 2.0, 0.01) = 0.3;
uniform vec2 cloud_proc_fine_fade_km = vec2(3.0, 9.0);
// Step 3b: far field, the body bulges flatten toward cloud_proc_far_body
// between these distances (km); (0, 0) = off.
uniform float cloud_proc_far_smooth_start_km : hint_range(0.0, 110.0, 0.5) = 0.0;
uniform float cloud_proc_far_smooth_end_km : hint_range(0.0, 110.0, 0.5) = 0.0;
uniform float cloud_proc_far_body : hint_range(0.0, 1.0, 0.01) = 0.6;
uniform float cloud_proc_far_smooth_amount : hint_range(0.0, 1.0, 0.01) = 0.7;
// Step 4, no stray puffs: cells whose coverage stays under this are removed.
uniform float cloud_proc_min_coverage : hint_range(0.0, 1.0, 0.01) = 0.0;
// SKY-21 round 14 (each 0 = off).
// B: coverage map read at the pixel footprint's mip (far cells were 4+
// texels per pixel at lod 0: the horizon speckle). Multiplier on the footprint.
uniform float cloud_proc_weather_lod : hint_range(0.0, 4.0, 0.05) = 0.0;
// A: base kept flat: body noise and erosion fade in over this fraction of
// the nominal profile above the base.
uniform float cloud_proc_base_protect : hint_range(0.0, 0.6, 0.01) = 0.0;
// A: big domes: top height x (0.55 + 0.9 billow) at this repeat (km).
uniform float cloud_proc_dome_amount : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float cloud_proc_dome_km : hint_range(1.0, 40.0, 0.1) = 7.0;
// A: width cap: coverage x a breakup field at this repeat (km).
uniform float cloud_proc_breakup : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float cloud_proc_breakup_km : hint_range(2.0, 100.0, 0.5) = 14.0;
// C: upper half of each cloud cut with a sharper edge (x smoothness).
uniform float cloud_proc_crisp : hint_range(0.0, 1.0, 0.01) = 0.0;
// D: body noise weakened near the coverage edge (lobes there detach as puffs).
uniform float cloud_proc_edge_body : hint_range(0.0, 1.0, 0.01) = 0.0;
// B: far softening: past 30..90 km the edge cut widens and the interior ramp
// slows, so sub-pixel far cloud reads as soft haze, not hit/miss dots.
// Round 16: peak coverage multiplier of the weather bank (2.0 = after13).
uniform float cloud_proc_bank_max : hint_range(1.0, 3.0, 0.01) = 2.0;
// Round 16: 1 = no erosion at the base, full above 35 % of the built height.
uniform float cloud_proc_erosion_flip : hint_range(0.0, 1.0, 1.0) = 0.0;
uniform float cloud_proc_far_soft : hint_range(0.0, 1.0, 0.01) = 0.0;
// SKY-21 round 15: bounded inside-ness minus 3D billows (replaces the
// thresholded product, whose interior sat far above the cut: a slab).
uniform float cloud_proc_sdf : hint_range(0.0, 1.0, 1.0) = 0.0;
uniform float cloud_proc_sdf_range : hint_range(0.05, 1.0, 0.01) = 0.35;
uniform float cloud_proc_sdf_tower_km : hint_range(1.0, 40.0, 0.1) = 9.0;
uniform float cloud_proc_sdf_h_min : hint_range(0.0, 3.0, 0.01) = 0.3;
uniform float cloud_proc_sdf_h_max : hint_range(0.1, 5.0, 0.01) = 2.2;
uniform float cloud_proc_sdf_top_km : hint_range(0.05, 3.0, 0.01) = 0.6;
uniform float cloud_proc_sdf_side_gain : hint_range(0.5, 10.0, 0.1) = 3.0;
uniform float cloud_proc_sdf_b1_km : hint_range(0.1, 10.0, 0.05) = 2.2;
uniform float cloud_proc_sdf_b2_km : hint_range(0.05, 5.0, 0.05) = 0.7;
uniform float cloud_proc_sdf_amp1 : hint_range(0.0, 1.0, 0.01) = 0.45;
uniform float cloud_proc_sdf_amp2 : hint_range(0.0, 1.0, 0.01) = 0.2;
uniform float cloud_proc_sdf_edge : hint_range(0.005, 0.5, 0.005) = 0.08;

// -----------------------------------------------------------------------------
// CUMULUS FIELDS (cloud_shape_mode 2, SKY-20)
// -----------------------------------------------------------------------------
// Placement: a cell field (weather map at cloud_cu_cell_km) pushed up or down
// by a cluster field (cloud_cu_cluster_km), cut by a sharp threshold, so
// clouds come in groups with open sky between. A blurred read of the cell
// field (cloud_cu_gate_lod mips up) must also clear the threshold: a cell
// smaller than the blur averages away, so there are no stray lone puffs.
// Profile: flat base; the top height follows local coverage (big cells
// tower, small ones stay low), rounded by a dome falloff. Then three billow
// scales erode it from the outside in (inverted cellular = billowy bulges).
group_uniforms cloud_cumulus;
uniform float cloud_cu_cell_km : hint_range(4.0, 120.0, 0.5) = 16.0;
uniform float cloud_cu_cluster_km : hint_range(20.0, 600.0, 1.0) = 110.0;
// How much the cluster field raises / lowers the cell field.
uniform float cloud_cu_cluster_amount : hint_range(0.0, 2.0, 0.01) = 1.0;
uniform float cloud_cu_threshold : hint_range(0.2, 0.9, 0.005) = 0.62;
// Coverage goes 0 -> 1 over this much of the field above the threshold.
uniform float cloud_cu_range : hint_range(0.02, 0.5, 0.005) = 0.3;
// Minimum-size gate: mip offset of the blurred read and its slack below the
// threshold (bigger slack = smaller cells survive).
uniform float cloud_cu_gate_lod : hint_range(0.0, 8.0, 0.1) = 4.0;
uniform float cloud_cu_gate_slack : hint_range(0.0, 0.3, 0.005) = 0.05;
// Far field: the cell field is read this many mips blurrier per doubling of
// distance past cloud_cu_far_km, and the threshold drops by cloud_cu_far_merge
// there, so far cells merge into banks instead of dots.
uniform float cloud_cu_far_km : hint_range(2.0, 100.0, 0.5) = 10.0;
uniform float cloud_cu_far_merge : hint_range(0.0, 0.2, 0.005) = 0.06;
// Top height (fraction of cloud_thickness_km) = top_max * coverage^power;
// the dome falloff never gets thinner than top_min.
uniform float cloud_cu_top_min : hint_range(0.02, 1.0, 0.01) = 0.12;
uniform float cloud_cu_top_max : hint_range(0.1, 1.0, 0.01) = 1.0;
uniform float cloud_cu_top_power : hint_range(0.2, 3.0, 0.05) = 0.5;
// Mips of blur on the cell field everywhere (smooth cell outlines).
uniform float cloud_cu_cell_lod : hint_range(0.0, 6.0, 0.1) = 2.0;
// Dome: density falls to 0 over this fraction of the top height.
uniform float cloud_cu_dome : hint_range(0.05, 1.0, 0.01) = 0.8;
// Flat base: ramp over this fraction of the layer.
uniform float cloud_cu_base_ramp : hint_range(0.005, 0.2, 0.005) = 0.03;
// Billow scales (km repeat of the 64^3 billow texture; ~4 bulges per repeat)
// and how deep each erodes.
uniform float cloud_cu_mass_km : hint_range(1.0, 40.0, 0.1) = 6.0;
uniform float cloud_cu_mass_erosion : hint_range(0.0, 1.0, 0.01) = 0.9;
uniform float cloud_cu_mid_km : hint_range(0.3, 10.0, 0.05) = 2.4;
uniform float cloud_cu_mid_erosion : hint_range(0.0, 1.0, 0.01) = 0.8;
uniform float cloud_cu_fine_km : hint_range(0.1, 3.0, 0.01) = 0.6;
uniform float cloud_cu_fine_erosion : hint_range(0.0, 1.0, 0.01) = 0.5;
// Fine / mid scales fade out as the footprint (km) grows past these
// (start, end): the far field does not speckle.
uniform vec2 cloud_cu_fine_fade_km = vec2(0.04, 0.1);
uniform vec2 cloud_cu_mid_fade_km = vec2(0.15, 0.45);
// Interior ramp after erosion and extinction per km at density 1.
uniform float cloud_cu_edge_gain : hint_range(1.0, 10.0, 0.1) = 2.0;
uniform float cloud_cu_extinction : hint_range(1.0, 400.0, 1.0) = 60.0;
// Light march: step, extinction (sees mass + mid billows: creases shade).
uniform float cloud_cu_light_step_km : hint_range(0.01, 0.5, 0.005) = 0.09;
uniform float cloud_cu_light_extinction : hint_range(1.0, 400.0, 1.0) = 30.0;
// Lighting for form: sun gain, soft (multiple-scatter) Beer lobe weight,
// ambient gain and saturation (shadow side blue-grey).
uniform float cloud_cu_sun_gain : hint_range(0.0, 20.0, 0.05) = 6.0;
uniform float cloud_cu_soft_weight : hint_range(0.0, 1.0, 0.01) = 0.45;
uniform float cloud_cu_ambient_gain : hint_range(0.0, 4.0, 0.01) = 1.0;
uniform float cloud_cu_ambient_saturation : hint_range(0.0, 1.0, 0.01) = 0.7;

// -----------------------------------------------------------------------------
// MARCH
// -----------------------------------------------------------------------------
group_uniforms cloud_march;
// View steps looking straight up / grazing the horizon (Clay John 54 / 96).
uniform int cloud_steps_zenith : hint_range(8, 256, 1) = 72;
uniform int cloud_steps_horizon : hint_range(8, 256, 1) = 128;
// Cubemap (ambient / reflections): steps and light samples.
uniform int cloud_cubemap_steps : hint_range(4, 64, 1) = 20;
uniform int cloud_cubemap_light_samples : hint_range(0, 6, 1) = 2;
// Light march: samples (max 6) and the step between them (Clay John: layer
// thickness / 36 = 69 m).
uniform int cloud_light_samples : hint_range(0, 6, 1) = 6;
uniform float cloud_light_step_km : hint_range(0.01, 0.5, 0.005) = 0.06;
// Weight of the long-range sample (18 steps out) in the light optical depth;
// raises the shadow of a big mass on its far side. Clay John: 1.
uniform float cloud_light_long_weight : hint_range(0.0, 8.0, 0.05) = 3.0;
// Step inside cloud: max(cloud_step_km, distance * cloud_step_ratio), so
// near clouds get short steps and far ones about a pixel's worth of depth.
// Empty space is crossed cloud_empty_stride times faster; on a hit the march
// backs up one empty stride and continues at the fine step.
// The near floor sets the edge grain: the jittered start moves each pixel by
// up to a step, so one step's optical depth at an edge (70 m x 160 /km x
// edge density) showed as blue-noise speckle. 35 m halves it; only clouds
// nearer than 3.5 km take the extra steps (farther, distance * ratio wins).
uniform float cloud_step_km : hint_range(0.01, 1.0, 0.005) = 0.035;
// Far ratio 0.005: at 0.01 a horizon ray took 0.6..1.1 km steps through
// 1 km shape features, so each jittered pixel hit or missed a different
// lump (the speckled froth band above the horizon).
uniform float cloud_step_ratio : hint_range(0.0, 0.05, 0.0005) = 0.005;
uniform float cloud_empty_stride : hint_range(1.0, 6.0, 0.1) = 2.0;
// Angular size (radians) of one march pixel, for texture mips: about
// vertical FOV / (screen height / 2) for the half-res pass.
uniform float cloud_pixel_angle : hint_range(0.0001, 0.02, 0.0001) = 0.0025;
// Extra mip bias in addition to the footprint (+ = smoother).
uniform float cloud_lod_bias : hint_range(-2.0, 4.0, 0.05) = 0.0;
// The noise mips follow the step as well as the pixel: footprint =
// max(distance * pixel angle, step * this). A sample then stands for the
// stretch of ray it covers, not a point inside it.
uniform float cloud_step_lod : hint_range(0.0, 2.0, 0.05) = 0.5;
// 0 = no jitter, 1 = one step of blue-noise jitter.
uniform float cloud_jitter : hint_range(0.0, 1.0, 0.01) = 1.0;

// -----------------------------------------------------------------------------
// LIGHTING
// -----------------------------------------------------------------------------
group_uniforms cloud_lighting;
uniform float cloud_albedo : hint_range(0.5, 1.0, 0.001) = 0.98;
// Gain on sunlight in-scatter (stands in for the missing orders of scattering).
uniform float cloud_sun_gain : hint_range(0.0, 10.0, 0.05) = 5.0;
// Clay John's three HG lobes, max()-combined.
uniform float cloud_phase_forward_g : hint_range(0.0, 0.95, 0.01) = 0.8;
uniform float cloud_phase_back_g : hint_range(-0.9, 0.0, 0.01) = -0.2;
// Dual Beer: the softer lobe (extinction * soft_scale, energy soft_weight)
// fakes multiple scattering so dense cores do not go black. 0.25 / 0.7 = demo.
uniform float cloud_beer_soft_scale : hint_range(0.01, 1.0, 0.01) = 0.25;
uniform float cloud_beer_soft_weight : hint_range(0.0, 1.0, 0.01) = 0.7;
// Light-march extinction relative to the view march.
uniform float cloud_light_extinction_scale : hint_range(0.1, 4.0, 0.05) = 1.0;
// Sky ambient: gain, share at the base vs the top of the layer, occlusion by
// the cloud above the sample, and saturation (0 = grey of the same
// luminance, 1 = sky hue). Shadow sides are lit mostly by sunlight scattered
// many times inside the cloud, which is neutral, not by sky colour.
uniform float cloud_ambient_strength : hint_range(0.0, 8.0, 0.01) = 1.6;
uniform float cloud_ambient_bottom : hint_range(0.0, 1.0, 0.01) = 0.6;
uniform float cloud_ambient_occlusion : hint_range(0.0, 4.0, 0.01) = 1.0;
uniform float cloud_ambient_saturation : hint_range(0.0, 1.0, 0.01) = 0.5;
// Schneider "powder" (dark creases facing the sun). 0 = off (Clay John).
uniform float cloud_powder : hint_range(0.0, 1.0, 0.01) = 0.0;
group_uniforms;

// =============================================================================
// HELPERS
// =============================================================================

// Must match the atmosphere include's planet (ATMO_RB in
// sky_atmosphere.gdshaderinc; the dev stub's 6371 is 0.2% off, harmless).
const float CLOUD_PLANET_RADIUS_KM = 6360.0;
const vec3 CLOUD_PLANET_CENTER_KM = vec3(0.0, -6360.0, 0.0);
const float CLOUD_INV_4PI = 0.0795774715459;
// Asymmetry of cumulus droplet scattering (Mie, visible light), for the
// diffuse transmission of sky light through the cloud above a sample.
const float CLOUD_DIFFUSE_G = 0.85;

// Our own cone offsets (unit-ish, spread around the sun direction); scaled by
// the sample index, as in Clay John's light march.
const vec3 CLOUD_CONE[6] = vec3[6](
	vec3(0.42, -0.35, 0.21),
	vec3(-0.31, 0.27, 0.45),
	vec3(0.12, 0.48, -0.37),
	vec3(-0.46, -0.18, -0.24),
	vec3(0.29, 0.14, -0.49),
	vec3(-0.08, -0.44, 0.33));

// Clay John: remap()
float cloud_remap(float v, float lo, float hi, float new_lo, float new_hi) {
	return new_lo + ((v - lo) / (hi - lo)) * (new_hi - new_lo);
}

// Clay John: henyey_greenstein()
float cloud_hg(float cos_theta, float g) {
	float g2 = g * g;
	return CLOUD_INV_4PI * (1.0 - g2) / pow(1.0 + g2 - 2.0 * g * cos_theta, 1.5);
}

// Clay John: mixGradients() (stratus / stratocumulus / cumulus).
vec4 cloud_mix_gradients(float cloud_type) {
	const vec4 STRATUS = vec4(0.02, 0.05, 0.09, 0.11);
	const vec4 STRATOCUMULUS = vec4(0.02, 0.2, 0.48, 0.625);
	const vec4 CUMULUS = vec4(0.01, 0.0625, 0.78, 1.0);
	float stratus = 1.0 - clamp(cloud_type * 2.0, 0.0, 1.0);
	float stratocumulus = 1.0 - abs(cloud_type - 0.5) * 2.0;
	float cumulus = clamp(cloud_type - 0.5, 0.0, 1.0) * 2.0;
	return STRATUS * stratus + STRATOCUMULUS * stratocumulus + CUMULUS * cumulus;
}

vec2 cloud_sphere_hits(vec3 o, vec3 d, float r) {
	vec3 oc = o - CLOUD_PLANET_CENTER_KM;
	float b = dot(oc, d);
	float c = dot(oc, oc) - r * r;
	float disc = b * b - c;
	if (disc < 0.0) {
		return vec2(-1.0);
	}
	disc = sqrt(disc);
	return vec2(-b - disc, -b + disc);
}

float cloud_height_fraction(vec3 p_km) {
	return (length(p_km - CLOUD_PLANET_CENTER_KM) - CLOUD_PLANET_RADIUS_KM - cloud_bottom_km)
			/ cloud_thickness_km;
}

// Per-pixel drift state, filled once in clouds_render().
struct CloudWind {
	vec2 weather_uv;   // offset of the coverage map (uv units, wrapped)
	vec2 large_uv;
	vec3 shape_uvw;    // offset of the shape noise (wrapped)
	vec3 detail_uvw;   // offset of the erosion noise (wrapped)
	vec3 drift_km;     // procedural shape: field offset (km)
	vec3 evolve_km;    // procedural shape: erosion offset (km)
};

CloudWind cloud_wind_at(float time_s) {
	CloudWind w;
	vec2 drift = cloud_wind_kmh * (time_s / 3600.0);  // km
	vec2 wind_dir = length(cloud_wind_kmh) > 1e-4 ? normalize(cloud_wind_kmh) : vec2(1.0, 0.0);
	float evolve = cloud_evolve_kmh * (time_s / 3600.0);
	// Sampling at p - drift moves the field along +wind.
	w.weather_uv = fract(-drift / cloud_weather_scale_km);
	w.large_uv = fract(-drift / cloud_weather_large_km);
	w.shape_uvw = fract(vec3(-drift.x, 0.0, -drift.y) / cloud_shape_scale_km);
	vec3 det = vec3(-drift.x + wind_dir.x * evolve, -evolve, -drift.y + wind_dir.y * evolve);
	w.detail_uvw = fract(det / cloud_detail_scale_km);
	// Wrapped at 600 km (a whole number of every procedural repeat in use
	// would be better; 600 keeps float precision and jumps once per 33 h).
	w.drift_km = mod(vec3(-drift.x, 0.0, -drift.y), 600.0);
	w.evolve_km = mod(det, 600.0);
	return w;
}

// -----------------------------------------------------------------------------
// Procedural shape (cloud_shape_mode 1), ported from 124f04cd's
// cloud_height_curve / cloud_coverage / cloud_density.
// -----------------------------------------------------------------------------

// Cumulus profile: flat base, rounded top; denser coverage grows taller.
float cloud_proc_profile(float h, float coverage) {
	float top = mix(0.45, 1.0, clamp(coverage, 0.0, 1.0));
	return smoothstep(0.0, 0.08, h) * (1.0 - smoothstep(top * 0.35, top, h));
}

float cloud_proc_coverage(vec2 xz, float lod) {
	float shape = textureLod(cloud_weather_map, xz / cloud_proc_scale_km, lod).r;
	float bank = 1.0;
	if (cloud_proc_weather_variation > 0.0) {
		float weather = textureLod(cloud_weather_map, xz / cloud_proc_weather_km + vec2(0.37, 0.71), 0.0).r;
		bank = mix(1.0, cloud_proc_bank_max * smoothstep(0.25, 0.75, weather), cloud_proc_weather_variation);
		shape *= bank;
	}
	// Step 4: a cell whose blurred coverage (~1 km blur) stays under the
	// minimum is a stray puff: fade it out. Big cells keep their full edge.
	if (cloud_proc_min_coverage > 0.0) {
		float blurred = textureLod(cloud_weather_map, xz / cloud_proc_scale_km, max(lod, 4.0)).r * bank;
		shape *= smoothstep(cloud_proc_min_coverage - 0.04, cloud_proc_min_coverage + 0.04, blurred);
	}
	if (cloud_proc_breakup > 0.0) {
		float brk = textureLod(cloud_weather_map, xz / cloud_proc_breakup_km + vec2(0.61, 0.13), 0.0).r;
		shape *= mix(1.0, smoothstep(0.3, 0.55, brk), cloud_proc_breakup);
	}
	return shape;
}

// Billow with crease polarity: the texture is inverted cellular (high at
// cell centres), so 1 - r is low at centres (puffs bulge) and high in creases.
float proc_billow(vec3 q) {
	return 1.0 - textureLod(cloud_billow_noise, q, 0.0).r;
}

// Base protection for the SDF branch: 0 at the base, 1 above 25 % of H.
float proc_sdf_base_weight(vec3 p_km, float h, CloudWind w) {
	vec3 p = p_km + w.drift_km;
	float c = clamp((cloud_proc_coverage(p.xz, 0.0) - (1.0 - cloud_proc_density)) / cloud_proc_sdf_range, 0.0, 1.0);
	float tower = textureLod(cloud_weather_map, p.xz / cloud_proc_sdf_tower_km + vec2(0.19, 0.53), 0.0).r;
	float H = mix(cloud_proc_sdf_h_min, cloud_proc_sdf_h_max, sqrt(c)) * mix(0.45, 1.0, smoothstep(0.35, 0.7, tower));
	return smoothstep(0.0, 0.25, h * cloud_thickness_km / max(H, 1e-3));
}

// Density before erosion and floor: narrow smoothstep cut plus interior ramp.
float cloud_proc_shape(vec3 p_km, float h, CloudWind w) {
	if (h <= 0.0 || h >= 1.0) {
		return 0.0;
	}
	vec3 p = p_km + w.drift_km;
	float wlod = 0.0;
	if (cloud_proc_weather_lod > 0.0) {
		float foot = length(p_km.xz) * cloud_pixel_angle * cloud_proc_weather_lod;
		wlod = max(log2(foot / (cloud_proc_scale_km / 512.0)), 0.0);
	}
	float shape = cloud_proc_coverage(p.xz, wlod);
	float threshold = 1.0 - cloud_proc_density;
	// Cheap reject: body and profile are <= 1.
	if (shape <= threshold - cloud_proc_smoothness) {
		return 0.0;
	}
	if (cloud_proc_sdf > 0.5) {
		float c = clamp((shape - threshold) / cloud_proc_sdf_range, 0.0, 1.0);
		float tower = textureLod(cloud_weather_map, p.xz / cloud_proc_sdf_tower_km + vec2(0.19, 0.53), 0.0).r;
		float tf = mix(0.45, 1.0, smoothstep(0.35, 0.7, tower));
		float H = mix(cloud_proc_sdf_h_min, cloud_proc_sdf_h_max, sqrt(c)) * tf;
		float y = h * cloud_thickness_km;
		if (y >= H + 0.7) {
			return 0.0;
		}
		float v = min(y / 0.08, (H - y) / cloud_proc_sdf_top_km);
		float sd = min(min(v, c * cloud_proc_sdf_side_gain), 1.0);
		float a = smoothstep(0.0, 0.25, y / max(H, 1e-3));
		float b1 = proc_billow(p / cloud_proc_sdf_b1_km);
		float b2 = proc_billow(p / cloud_proc_sdf_b2_km);
		sd -= a * (cloud_proc_sdf_amp1 * b1 + cloud_proc_sdf_amp2 * b2);
		float e = smoothstep(0.0, cloud_proc_sdf_edge, sd);
		return e * clamp(0.35 + 2.0 * sd, 0.0, 1.0);
	}
	float body = textureLod(cloud_billow_noise, p / cloud_proc_body_km, 0.0).r;
	if (cloud_proc_far_smooth_end_km > cloud_proc_far_smooth_start_km) {
		// Step 3b: far body bulges are a few pixels wide (speckle): flatten
		// them toward a mid value with distance (camera sits near xz = 0).
		float d = length(p_km.xz);
		body = mix(body, cloud_proc_far_body, smoothstep(cloud_proc_far_smooth_start_km, cloud_proc_far_smooth_end_km, d)
				* cloud_proc_far_smooth_amount);
	}
	float prof;
	float hn = h;
	float top = 1.0;
	if (cloud_proc_build > 0.0) {
		// Step 2: the after11 profile lives in the lower 1/hi of the layer;
		// its height scales with coverage (lo..hi), base stays flat.
		hn = mix(h, h * cloud_proc_build_range.y, cloud_proc_build);
		float cov = smoothstep(threshold, threshold + 0.6, shape);
		float s = mix(1.0, mix(cloud_proc_build_range.x, cloud_proc_build_range.y, cov), cloud_proc_build);
		top = mix(0.45, 1.0, clamp(shape, 0.0, 1.0)) * s;
	} else {
		top = mix(0.45, 1.0, clamp(shape, 0.0, 1.0));
	}
	if (cloud_proc_dome_amount > 0.0) {
		// Round 14 A: a few big domes instead of a lid.
		float dome = textureLod(cloud_billow_noise, vec3(p.x, 0.0, p.z) / cloud_proc_dome_km, 0.0).r;
		top *= mix(1.0, 0.55 + 0.9 * dome, cloud_proc_dome_amount);
	}
	prof = smoothstep(0.0, 0.08, hn) * (1.0 - smoothstep(top * 0.35, top, hn));
	float bw = cloud_proc_body_strength;
	if (cloud_proc_base_protect > 0.0) {
		bw *= mix(0.25, 1.0, smoothstep(0.0, cloud_proc_base_protect, hn));
	}
	if (cloud_proc_edge_body > 0.0) {
		bw *= mix(1.0 - cloud_proc_edge_body, 1.0, smoothstep(0.0, 0.2, shape - threshold));
	}
	float x = shape * mix(1.0, body, bw) * prof;
	float sm = cloud_proc_smoothness;
	if (cloud_proc_crisp > 0.0) {
		sm *= mix(1.0, 0.3, cloud_proc_crisp * smoothstep(0.25, 0.7, hn / max(top, 1e-3)));
	}
	float gain = cloud_proc_edge_gain;
	if (cloud_proc_far_soft > 0.0) {
		float far = smoothstep(30.0, 90.0, length(p_km.xz)) * cloud_proc_far_soft;
		sm *= 1.0 + 3.0 * far;
		gain *= 1.0 - 0.6 * far;
	}
	float edge = smoothstep(threshold - sm, threshold + sm, x);
	if (edge <= 0.0) {
		return 0.0;
	}
	return edge * clamp(gain * (x - threshold + sm)
			/ (1.0 - threshold + sm), 0.0, 1.0);
}

// Erosion weight by height: after11 erodes the base most (wispy). With
// base_protect the base stays flat and erosion rises with height.
float proc_erosion_height(float h) {
	if (cloud_proc_erosion_flip > 0.5) {
		return smoothstep(0.0, 0.35, mix(h, h * cloud_proc_build_range.y, cloud_proc_build));
	}
	if (cloud_proc_base_protect <= 0.0) {
		return mix(1.0, 0.6, h);
	}
	float hn = mix(h, h * cloud_proc_build_range.y, cloud_proc_build);
	return smoothstep(0.0, cloud_proc_base_protect, hn);
}

float cloud_proc_density_full(vec3 p_km, float h, float base, CloudWind w, float t_km) {
	float density = base;
	float sdf_a = cloud_proc_sdf > 0.5 ? proc_sdf_base_weight(p_km, h, w) : 1.0;
	float sdf_k = cloud_proc_sdf > 0.5 ? 0.5 : 1.0;
	float weight = cloud_proc_detail_fade_end_km > cloud_proc_detail_fade_start_km
			? 1.0 - smoothstep(cloud_proc_detail_fade_start_km, cloud_proc_detail_fade_end_km, t_km) : 1.0;
	if (weight > 0.0) {
		float detail = textureLod(cloud_billow_noise, (p_km + w.evolve_km) / cloud_proc_detail_km, 0.0).r;
		// More erosion at the base (wispy) than at the top (billowy).
		float erosion = detail * cloud_proc_detail_strength * sdf_k * sdf_a * weight * proc_erosion_height(h);
		density = clamp((density - erosion) / max(1.0 - erosion, 1e-3), 0.0, 1.0);
	}
	// Step 3: a finer billow octave on near clouds only.
	if (cloud_proc_fine_strength > 0.0) {
		float fw = 1.0 - smoothstep(cloud_proc_fine_fade_km.x, cloud_proc_fine_fade_km.y, t_km);
		if (fw > 0.0) {
			float fine = textureLod(cloud_billow_noise, (p_km + w.evolve_km * 1.3) / cloud_proc_fine_km, 0.0).r;
			float erosion = fine * cloud_proc_fine_strength * sdf_a * fw * proc_erosion_height(h);
			density = clamp((density - erosion) / max(1.0 - erosion, 1e-3), 0.0, 1.0);
		}
	}
	if (cloud_proc_floor > 0.0) {
		density = max(density - cloud_proc_floor, 0.0) / (1.0 - cloud_proc_floor);
	}
	return density;
}

// -----------------------------------------------------------------------------
// Cumulus fields (cloud_shape_mode 2). q = position in the drifting field (km).
// -----------------------------------------------------------------------------

float cloud_cu_cluster(vec2 q) {
	return textureLod(cloud_weather_map, q / cloud_cu_cluster_km + vec2(0.37, 0.71), 0.0).r;
}

// Coverage 0..1 from the cell field (blurred by distance) and the cluster
// value; gate = apply the minimum-size gate (view march only).
float cloud_cu_coverage(vec2 q, float cluster, float t_km, bool gate) {
	float far = clamp(log2(max(t_km, 1e-3) / cloud_cu_far_km), 0.0, 3.0);
	float thr = cloud_cu_threshold - cloud_cu_far_merge * far / 3.0;
	far += cloud_cu_cell_lod;
	float lift = (cluster - 0.5) * cloud_cu_cluster_amount;
	vec2 uv = q / cloud_cu_cell_km;
	float cov = (textureLod(cloud_weather_map, uv, far).r + lift - thr) / cloud_cu_range;
	if (cov <= 0.0) {
		return 0.0;
	}
	if (gate) {
		float g = textureLod(cloud_weather_map, uv, far + cloud_cu_gate_lod).r + lift;
		cov *= smoothstep(thr - cloud_cu_gate_slack, thr - cloud_cu_gate_slack + 0.03, g);
	}
	return clamp(cov, 0.0, 1.0);
}

float cloud_cu_erode(float s, float e) {
	return clamp((s - e) / max(1.0 - e, 1e-3), 0.0, 1.0);
}

// Profile x mass and mid billows (what the light march sees). foot = footprint (km).
float cloud_cu_shape(vec3 q, float h, float cov, float foot) {
	// Top follows coverage down to 0 at the cell edge: each cell is a dome,
	// tall where the cell is big, low where it is small.
	// cov (2 - cov) is a quarter circle: rounded heads, not cones.
	float top = cloud_cu_top_max * pow(cov * (2.0 - cov), cloud_cu_top_power);
	if (h <= 0.0 || h >= top) {
		return 0.0;
	}
	float dome = clamp((top - h) / (max(top, cloud_cu_top_min) * cloud_cu_dome), 0.0, 1.0);
	dome = dome * (2.0 - dome);
	float s = dome * smoothstep(0.0, cloud_cu_base_ramp, h);
	float m = textureLod(cloud_billow_noise, q / cloud_cu_mass_km + vec3(0.13, 0.0, 0.57), 0.0).r;
	s = cloud_cu_erode(s, (1.0 - m) * cloud_cu_mass_erosion);
	float mid_w = 1.0 - smoothstep(cloud_cu_mid_fade_km.x, cloud_cu_mid_fade_km.y, foot);
	if (s > 0.0 && mid_w > 0.0) {
		float b = textureLod(cloud_billow_noise, q / cloud_cu_mid_km + vec3(0.71, 0.29, 0.05), 0.0).r;
		// Less mid erosion low down: the base stays a clean flat sheet.
		s = cloud_cu_erode(s, (1.0 - b) * cloud_cu_mid_erosion * mid_w * smoothstep(0.0, 0.15, h));
	}
	return s;
}

// Light-march / occlusion density at any point (cluster reused from the view sample).
float cloud_cu_density_at(vec3 p_km, CloudWind w, float cluster, float t_km, float foot) {
	float h = cloud_height_fraction(p_km);
	if (h <= 0.0 || h >= 1.0) {
		return 0.0;
	}
	vec3 q = p_km + w.drift_km;
	float cov = cloud_cu_coverage(q.xz, cluster, t_km, false);
	if (cov <= 0.0) {
		return 0.0;
	}
	return clamp(cloud_cu_shape(q, h, cov, foot) * cloud_cu_edge_gain, 0.0, 1.0);
}

// View density: shape plus the fine (cauliflower) erosion, fading with footprint.
float cloud_cu_density_full(vec3 p_km, float h, float s, CloudWind w, float foot, bool cubemap) {
	float fine_w = cubemap ? 0.0 : 1.0 - smoothstep(cloud_cu_fine_fade_km.x, cloud_cu_fine_fade_km.y, foot);
	if (fine_w > 0.0) {
		float f = textureLod(cloud_billow_noise, (p_km + w.evolve_km) / cloud_cu_fine_km, 0.0).r;
		s = cloud_cu_erode(s, (1.0 - f) * cloud_cu_fine_erosion * fine_w * smoothstep(0.0, 0.1, h));
	}
	return clamp(s * cloud_cu_edge_gain, 0.0, 1.0);
}

float cloud_cu_light(vec3 p_km, vec3 sun_dir, CloudWind w, int samples, float cluster, float t_km, float foot) {
	float lss = cloud_cu_light_step_km;
	float sum = 0.0;
	vec3 lp = p_km;
	for (int j = 0; j < samples; j++) {
		lp += (sun_dir + CLOUD_CONE[j] * float(j)) * lss;
		sum += cloud_cu_density_at(lp, w, cluster, t_km, foot + lss * float(j) * 0.5);
	}
	sum += cloud_light_long_weight * cloud_cu_density_at(p_km + sun_dir * 18.0 * lss, w, cluster, t_km, 1.0);
	float optical = sum * lss * cloud_cu_light_extinction;
	return max(exp(-optical), exp(-optical * cloud_beer_soft_scale) * cloud_cu_soft_weight);
}

float proc_rim_amount() {
	return cloud_shape_mode == 1 ? cloud_proc_rim : 0.0;
}

float cloud_ext() {
	return cloud_shape_mode == 2 ? cloud_cu_extinction
			: (cloud_shape_mode == 1 ? cloud_proc_extinction : cloud_extinction);
}

// Weather at a horizontal position: x = coverage 0..1, y = cloud type 0..1.
vec2 cloud_weather(vec2 xz, CloudWind w) {
	float m = textureLod(cloud_weather_map, xz / cloud_weather_scale_km + w.weather_uv, 0.0).r;
	float big = textureLod(cloud_weather_map, xz / cloud_weather_large_km + w.large_uv + vec2(0.37, 0.71), 0.0).r;
	float coverage = smoothstep(0.5 - cloud_weather_contrast, 0.5 + cloud_weather_contrast, m);
	// Large scale: clear stretches (big < 0.42) to full banks (big > 0.68).
	coverage *= mix(1.0, smoothstep(0.42, 0.68, big), cloud_weather_variation);
	// Type: taller cumulus where the bank is dense, flatter at its fringe.
	float cloud_type = clamp(0.5 * m + 0.5 * big + cloud_type_bias, 0.0, 1.0);
	return vec2(coverage, cloud_type);
}

// Shape density before erosion (Clay John density() steps 1-4, Hillaire's
// shape remap). Returns 0 outside clouds; used alone for light samples.
float cloud_shape(vec3 p_km, float h, vec2 weather, CloudWind w, float lod) {
	if (h <= 0.0 || h >= 1.0 || weather.x <= 0.0) {
		return 0.0;
	}
	float wc = clamp(cloud_coverage * weather.x, 0.0, 1.0);
	wc *= smoothstep(cloud_puff_cut, cloud_puff_cut + 0.1, wc);
	// Top of the type's gradient only; the base ramp comes after the remap.
	vec4 g4 = cloud_mix_gradients(weather.y);
	float g = 1.0 - smoothstep(g4.z, g4.w, h);
	// Cheap reject: the remap below can only exceed 0 if g > 1 - wc.
	if (g <= 1.0 - wc - 0.0) {
		// base <= 1, so base * g <= g <= 1 - wc: empty.
		return 0.0;
	}
	vec4 n = textureLod(cloud_shape_noise, p_km / cloud_shape_scale_km + w.shape_uvw, lod);
	float fbm = n.g * 0.625 + n.b * 0.25 + n.a * 0.125;
	float base = cloud_remap(n.r, -(1.0 - fbm), 1.0, 0.0, 1.0);
	// Ours: our baked texture's remapped base sits in 0.82..0.97 (p10..p99),
	// so without this the cloud shape is just the height gradient cut by the
	// weather map (flat-topped, wall-sided loaves at range).
	base = clamp(cloud_remap(base, cloud_shape_floor, 1.0, 0.0, 1.0), 0.0, 1.0);
	base = cloud_remap(base * g, 1.0 - wc, 1.0, 0.0, 1.0);
	base *= smoothstep(0.0, cloud_base_ramp, h);
	return max(base, 0.0) * wc;
}

// Full density: shape plus detail erosion (Clay John density() steps 5-6).
float cloud_density(vec3 p_km, float h, float base, CloudWind w, float lod) {
	vec3 d = textureLod(cloud_detail_noise, p_km / cloud_detail_scale_km + w.detail_uvw, lod).rgb;
	float hfbm = d.r * 0.625 + d.g * 0.25 + d.b * 0.125;
	// Wispy at the base, billowy at the top.
	hfbm = mix(hfbm, 1.0 - hfbm, clamp(h * 4.0, 0.0, 1.0));
	// Clay John scales the threshold by h (no erosion at the very base); we
	// keep some there so flat bases still break up.
	float erosion = cloud_erosion * mix(1.0, cloud_far_erosion, smoothstep(1.0, 4.0, lod - cloud_lod_bias));
	base = cloud_remap(base, hfbm * erosion * mix(0.35, 1.0, h), 1.0, 0.0, 1.0);
	return pow(clamp(base, 0.0, 1.0), (1.0 - h) * 0.8 + 0.5);
}

// Shape density at any point (weather looked up there).
float cloud_shape_at(vec3 p_km, CloudWind w, float lod) {
	float h = cloud_height_fraction(p_km);
	if (h <= 0.0 || h >= 1.0) {
		return 0.0;
	}
	if (cloud_shape_mode == 1) {
		return cloud_proc_shape(p_km, h, w);
	}
	return cloud_shape(p_km, h, cloud_weather(p_km.xz, w), w, lod);
}

// Clay John's light march: optical depth (unitless density sum * step) toward
// the sun through a widening cone, then dual Beer.
float cloud_light_energy(vec3 p_km, vec3 sun_dir, CloudWind w, int samples, float lod) {
	bool proc = cloud_shape_mode == 1;
	float lss = proc ? cloud_proc_light_step_km : cloud_light_step_km;
	float sum = 0.0;
	vec3 lp = p_km;
	for (int j = 0; j < samples; j++) {
		lp += (sun_dir + CLOUD_CONE[j] * float(j)) * lss;
		sum += cloud_shape_at(lp, w, lod + float(j) * 0.5);
	}
	// Long sample, coarse mip: the far side of a big mass.
	sum += cloud_light_long_weight * cloud_shape_at(p_km + sun_dir * 18.0 * lss, w, lod + 3.0);
	float optical = sum * lss * cloud_ext()
			* (proc ? cloud_proc_light_scale : cloud_light_extinction_scale);
	float soft = max(exp(-optical), exp(-optical * cloud_beer_soft_scale) * cloud_beer_soft_weight);
	if (proc && cloud_proc_rim > 0.0) {
		float oct = (exp(-optical) + 0.5 * exp(-0.5 * optical) + 0.25 * exp(-0.25 * optical)) / 1.75;
		return mix(soft, oct, cloud_proc_rim);
	}
	return soft;
}

// Entry / exit (km) of the view ray through the shell; (-1, -1) = miss.
vec2 cloud_span(vec3 o, vec3 d) {
	float r_bottom = CLOUD_PLANET_RADIUS_KM + cloud_bottom_km;
	float r_top = r_bottom + cloud_thickness_km;
	float r_cam = length(o - CLOUD_PLANET_CENTER_KM);
	vec2 top = cloud_sphere_hits(o, d, r_top);
	vec2 bottom = cloud_sphere_hits(o, d, r_bottom);
	vec2 planet = cloud_sphere_hits(o, d, CLOUD_PLANET_RADIUS_KM);
	float t0;
	float t1;
	if (r_cam < r_bottom) {
		if (planet.x > 0.0) {
			return vec2(-1.0);
		}
		t0 = bottom.y;
		t1 = top.y;
	} else if (r_cam < r_top) {
		t0 = 0.0;
		t1 = bottom.x > 0.0 ? bottom.x : top.y;
	} else {
		if (top.x < 0.0) {
			return vec2(-1.0);
		}
		t0 = top.x;
		t1 = bottom.x > 0.0 ? bottom.x : top.y;
	}
	t1 = min(t1, cloud_max_distance_km);
	return t1 > t0 ? vec2(t0, t1) : vec2(-1.0);
}

float cloud_pixel_jitter(vec2 screen_uv, vec3 dir) {
	if (AT_CUBEMAP_PASS) {
		uvec3 v = floatBitsToUint(dir) * 1664525u + 1013904223u;
		v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
		v ^= v >> 16u;
		v.x += v.y * v.z;
		return float(v.x) * (1.0 / 4294967295.0);
	}
	// Pixel index of this pass from screen_uv (SCREEN_UV spans 0..1 in every
	// screen pass; fwidth gives one pixel of it).
	vec2 px = floor(screen_uv / max(fwidth(screen_uv), vec2(1e-6)));
	return texelFetch(cloud_blue_noise, ivec2(px) & ivec2(63), 0).r;
}

// =============================================================================
// ENTRY POINT
// =============================================================================

// =============================================================================
// SKY-21 round 18: after6 (124f04cd realistic_sky.gdshader) cloud lighting,
// cloud_light_legacy = 1 (the shipped default) lights mode 1 exactly as after6
// did, with the after6 quarry_day_sky.tres values hard-coded. This branch
// ignores cloud_albedo, cloud_ambient_*, cloud_phase_*, cloud_sun_gain,
// cloud_beer_*, cloud_proc_extinction, cloud_proc_rim* and atmo_aerial;
// cloud_coverage only matters at <= 0 (clouds off).
//
// 4. henyey_greenstein() is ported from Meteoros (cloudRayMarch.comp):
//    https://github.com/AmanSachan1/Meteoros
//
//    MIT License
//
//    Copyright (c) 2017 Aman Sachan
//
//    Permission is hereby granted, free of charge, to any person obtaining a copy
//    of this software and associated documentation files (the "Software"), to deal
//    in the Software without restriction, including without limitation the rights
//    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//    copies of the Software, and to permit persons to whom the Software is
//    furnished to do so, subject to the following conditions:
//
//    The above copyright notice and this permission notice shall be included in
//    all copies or substantial portions of the Software.
//
//    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//    SOFTWARE.
//
// =============================================================================
uniform int cloud_light_legacy : hint_range(0, 1, 1) = 1;
// after6's ambient_strength, legacy branch only.
uniform float cloud_legacy_ambient : hint_range(0.0, 8.0) = 0.15;
// 1: the legacy sun colour is the transmittance LUT at each sample's own
// altitude (redder bases, whiter tops at a low sun) instead of once per
// pixel at mid-layer.
uniform int cloud_legacy_lut_sun : hint_range(0, 1, 1) = 0;
// Afterglow end (legacy branch): the sun elevation at which the clouds' held
// last light reaches zero (see the afterglow in clouds_render). Keep it at or
// above the day/night rig's sky_sun_min_deg: below that the sky's sun stops
// moving, so the fade would freeze.
uniform float cloud_afterglow_end_deg : hint_range(-12.0, 0.0, 0.1) = -5.0;
// How fast the held light falls below the layer's sunset, in stops per
// degree, before the linear run-out to cloud_afterglow_end_deg. It must beat
// the rig's sun_sky_stops rise (about 1.3 stops a degree from -2 to -5) or the
// clouds would stay lit while the sky around them darkens.
uniform float cloud_afterglow_stops_per_deg : hint_range(0.0, 8.0, 0.05) = 1.5;

// B3 dusk lighting (legacy branch only). The fix fades in as the sun drops
// through its elevation window (degrees, .y = zero, .x = full). While its
// weight is 0 the old expression runs, so the day look (sun above .y) is
// unchanged bit for bit.
// 1: low-sun bellies. The sun comes in from the side, so the fixed 0.4 base
// darkening comes off the sun term (by cloud_b3_belly_lift), and the base
// ambient is the low sky ring the base sees (warm toward the sun) instead
// of the zenith-side mix (the flat purple), weighted by cloud_b3_belly_fill.
// On (user approved 2026-12-11, SKY-31).
uniform int cloud_b3_belly : hint_range(0, 1, 1) = 1;
uniform vec2 cloud_b3_belly_sun_deg = vec2(3.0, 10.0);
uniform float cloud_b3_belly_lift : hint_range(0.0, 1.0, 0.01) = 0.75;
uniform float cloud_b3_belly_fill : hint_range(0.0, 2.0, 0.01) = 0.6;
// Diagnostic: 1 = sun term only, 2 = ambient term only.
uniform int cloud_b3_debug : hint_range(0, 2, 1) = 0;

// Ported from Meteoros (MIT, notice above).
float legacy_henyey_greenstein(float cos_angle, float eccentricity) {
	float numerator = 1.0 - eccentricity * eccentricity;
	float denominator = pow(1.0 + eccentricity * eccentricity - 2.0 * eccentricity * cos_angle, 1.5);
	return (numerator / denominator) * (1.0 / (4.0 * PI));
}

// Forward silver-lining lobe mixed with a back lobe. eccentricity_scale < 1
// flattens both for the higher multiple-scattering octaves.
// after6: forward_lobe_g 0.8, back_lobe_g 0.3, back_lobe_weight 0.45.
float legacy_dual_lobe_phase(float cos_angle, float eccentricity_scale) {
	float forward = legacy_henyey_greenstein(cos_angle, 0.8 * eccentricity_scale);
	float back = legacy_henyey_greenstein(cos_angle, -0.3 * eccentricity_scale);
	return mix(forward, back, 0.45);
}

// Light reaching a point inside the cloud from the sun, given the optical
// depth toward the sun: Beer per octave, with each octave carrying less
// energy, seeing less extinction and a flatter phase (multiple scattering).
// after6: ms_octaves 3, ms_energy 0.8, ms_extinction 0.5, ms_eccentricity 0.5.
float legacy_sun_scattering(float optical_depth, float cos_angle) {
	float result = 0.0;
	float energy = 1.0;
	float extinction = 1.0;
	float eccentricity = 1.0;
	for (int i = 0; i < 3; i++) {
		result += energy * exp(-optical_depth * extinction) * legacy_dual_lobe_phase(cos_angle, eccentricity);
		energy *= 0.8;
		extinction *= 0.5;
		eccentricity *= 0.5;
	}
	return result;
}

// Optical depth toward the sun from p: GDQuest's inner shadow loop, with
// steps that double in length (a cheap cone) and the cheap density.
// after6: shadow_step_km 0.08, shadow_sample 4, cloud_extinction 30,
// shadow_extinction_scale 2.5. Density = mode-1 shape + floor, no detail
// (after6 cloud_density(sp, h, 0.0)).
float legacy_sun_optical_depth(vec3 p_km, vec3 sun_dir, CloudWind w) {
	float depth = 0.0;
	float step_km = 0.08;
	float t = 0.0;
	for (int i = 0; i < 4; i++) {
		vec3 sp = p_km + sun_dir * (t + 0.5 * step_km);
		float h = cloud_height_fraction(sp);
		if (h > 1.0 || h < 0.0) {
			break;  // left the layer: nothing more to shadow us
		}
		float d = cloud_proc_shape(sp, h, w);
		if (cloud_proc_floor > 0.0) {
			d = max(d - cloud_proc_floor, 0.0) / (1.0 - cloud_proc_floor);
		}
		depth += d * step_km;
		t += step_km;
		step_km *= 2.0;
	}
	return depth * 30.0 * 2.5;
}

// Legacy branch: one light body's per-pixel terms (the sun's, or the moon's
// in the sun-to-moon cross-fade). Everything in the march that depends on the
// body is here or in legacy_source(); density, transmittance and opacity do
// not, so two bodies share one march (clouds_render_two).
struct LegacyBody {
	vec3 dir;
	vec3 sun_light;
	vec3 ambient_top;
	vec3 ambient_base;
	float powder_amount;
	float belly_w;
	bool belly_on;
	float cos_theta;
	// The sun term can be non-zero. False when sun_light is exactly 0 (the
	// afterglow has run out: the sky's sun held at the rig's -5 deg through
	// the whole cross-fade): the light march is skipped, the term is 0.
	bool lit;
};

LegacyBody legacy_body(vec3 view_dir, vec3 sun_dir, float base_m, float top_m) {
	LegacyBody b;
	b.dir = sun_dir;
	float mid_m = 0.5 * (base_m + top_m);
	b.sun_light = atmo_sun_transmittance(mid_m, sun_dir);
	// Afterglow: with the sun below 2 deg the clouds also take the sun
	// raised by 0.8 and 1.6 deg, so their light fades across about a
	// degree or two, not the few tenths the bare transmittance and earth shadow
	// give (no refraction, sun disc or multiple scattering in them). Off
	// (0) from 2 deg up, so the dusk key is untouched.
	//
	// Below the layer's own sunset (the earth's shadow edge at mid-layer,
	// about -1.6 deg at 2.5 km) all three samples would go dark within
	// the shadow edge's 0.26 deg, which was a one-step cut from lit to
	// silhouette near -3 deg. So the samples hold at that sunset and the
	// held light falls with the sky's own fluence at the layer (ambient
	// LUT, valid for any sun) and by cloud_afterglow_stops_per_deg, and
	// runs out to zero at cloud_afterglow_end_deg: what lights a cloud after its sunset is
	// the twilight sky toward the sun, which dims as the sky does.
	float e0 = asin(clamp(sun_dir.y, -1.0, 1.0));
	float glow_k = 1.0 - smoothstep(radians(0.5), radians(2.0), e0);
	if (glow_k > 0.0) {
		vec2 hz = dot(sun_dir.xz, sun_dir.xz) > 1e-8 ? normalize(sun_dir.xz) : vec2(0.0, -1.0);
		float r_mid = ATMO_RB + max(mid_m * 0.001, ATMO_RADIUS_OFFSET);
		float s_mid = ATMO_RB / r_mid;
		// Top of atmo_earth_shadow's smoothstep, plus 0.1 deg.
		float e_hold = asin(-sqrt(max(0.0, 1.0 - s_mid * s_mid)) + 0.0046) + radians(0.1);
		float es = max(e0, e_hold);
		float e1 = es + radians(0.8) * glow_k;
		float e2 = es + radians(1.6) * glow_k;
		vec3 t0 = e0 >= e_hold ? b.sun_light
				: atmo_sun_transmittance(mid_m, vec3(hz.x * cos(es), sin(es), hz.y * cos(es)));
		b.sun_light = (t0
				+ atmo_sun_transmittance(mid_m, vec3(hz.x * cos(e1), sin(e1), hz.y * cos(e1)))
				+ atmo_sun_transmittance(mid_m, vec3(hz.x * cos(e2), sin(e2), hz.y * cos(e2)))) / 3.0;
		if (e0 < e_hold) {
			const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
			float f_now = dot(atmo_ambient_fluence(r_mid, sin(e0)), LUMA);
			float f_hold = dot(atmo_ambient_fluence(r_mid, sin(e_hold)), LUMA);
			// The run-out is complete at cloud_afterglow_end_deg. The 1e-5
			// rad (0.0006 deg) takes in the rig's sun held exactly there
			// (sky_sun_min_deg), whose asin comes back a few ulps either
			// side of radians(end): without it the light stayed ~1e-7, not
			// 0, and the light march below could not be skipped.
			float x = e0 <= radians(cloud_afterglow_end_deg) + 1e-5 ? 1.0
					: clamp((e_hold - e0) / max(e_hold - radians(cloud_afterglow_end_deg), 1e-4), 0.0, 1.0);
			b.sun_light *= clamp(f_now / max(f_hold, 1e-12), 0.0, 1.0) * (1.0 - x)
					* exp2(-cloud_afterglow_stops_per_deg * degrees(e_hold - e0));
		}
	}
	vec3 sky_ambient = atmo_sky(vec3(0.0, 1.0, 0.0), sun_dir);
	vec2 flat_side = vec2(-sun_dir.z, sun_dir.x);  // horizontal, 90 degrees from the sun
	flat_side = dot(flat_side, flat_side) > 1e-6 ? normalize(flat_side) : vec2(1.0, 0.0);
	vec3 side = vec3(flat_side.x * 0.94, 0.342, flat_side.y * 0.94);
	vec3 horizon_sky = atmo_sky(normalize(side), sun_dir);
	sky_ambient = mix(sky_ambient, horizon_sky, 0.5);
	b.ambient_top = sky_ambient * cloud_legacy_ambient;
	b.ambient_base = sky_ambient * 0.6 * cloud_legacy_ambient;
	b.powder_amount = 0.6 * clamp(0.5 - 0.5 * dot(view_dir, sun_dir), 0.0, 1.0);
	// B3 weights: 0 with the sun high, 1 near / below the horizon. The *_on
	// flags depend on the sun only (same for every pixel): off, the old
	// expressions run unchanged.
	b.belly_w = 1.0 - smoothstep(sin(radians(cloud_b3_belly_sun_deg.x)),
			sin(radians(cloud_b3_belly_sun_deg.y)), sun_dir.y);
	b.belly_on = cloud_b3_belly == 1 && b.belly_w > 0.0;
	if (b.belly_on) {
		// The low sky ring the base looks out at: 8 deg up, 45 / 135 deg
		// either side of the sun (off the Mie peak).
		vec2 sf = dot(sun_dir.xz, sun_dir.xz) > 1e-6 ? normalize(sun_dir.xz) : vec2(1.0, 0.0);
		vec2 sp = vec2(-sf.y, sf.x);
		vec2 d1 = (sf + sp) * 0.70711;
		vec2 d2 = (sf - sp) * 0.70711;
		vec3 ring = 0.25 * (atmo_sky(vec3(d1.x * 0.99, 0.139, d1.y * 0.99), sun_dir)
				+ atmo_sky(vec3(d2.x * 0.99, 0.139, d2.y * 0.99), sun_dir)
				+ atmo_sky(vec3(-d1.x * 0.99, 0.139, -d1.y * 0.99), sun_dir)
				+ atmo_sky(vec3(-d2.x * 0.99, 0.139, -d2.y * 0.99), sun_dir));
		b.ambient_base = mix(b.ambient_base, ring * cloud_b3_belly_fill * cloud_legacy_ambient, b.belly_w);
	}
	b.cos_theta = dot(view_dir, sun_dir);
	b.lit = cloud_legacy_lut_sun == 1 || any(notEqual(b.sun_light, vec3(0.0)));
	return b;
}

// Legacy branch: one sample's in-scattered source for one body (after6
// cloud_ray_march() sample body, verbatim apart from names).
vec3 legacy_source(LegacyBody b, vec3 p, float h, float sigma_t, float sigma_s,
		float base_m, float top_m, CloudWind w) {
	vec3 sun_term = vec3(0.0);
	if (b.lit) {
		float light_depth = legacy_sun_optical_depth(p, b.dir, w);
		float powder = mix(1.0, 1.0 - exp(-2.0 * sigma_t * 0.06), b.powder_amount);
		vec3 leg_sun = cloud_legacy_lut_sun == 1
				? atmo_sun_transmittance(mix(base_m, top_m, clamp(h, 0.0, 1.0)), b.dir) : b.sun_light;
		sun_term = leg_sun * legacy_sun_scattering(light_depth, b.cos_theta) * powder * 3.0;
	}
	// Isotropic ambient: phase 1/4PI over a 4PI dome cancels out.
	vec3 ambient = mix(b.ambient_base, b.ambient_top, clamp(h, 0.0, 1.0));
	if (cloud_b3_debug != 0) { sun_term *= float(cloud_b3_debug == 1); ambient *= float(cloud_b3_debug == 2); }
	// Energy-conserving step (Hillaire 2016).
	// after6: base_darkness 0.4, base_darkness_height 0.3.
	float base_light = mix(1.0 - 0.4, 1.0, smoothstep(0.0, 0.3, h));
	if (b.belly_on) {
		float sun_light = mix(1.0 - 0.4 * (1.0 - cloud_b3_belly_lift * b.belly_w), 1.0, smoothstep(0.0, 0.3, h));
		return (sun_term * sun_light + ambient * base_light) * sigma_s;
	}
	return (sun_term + ambient) * base_light * sigma_s;
}

// The march. two = also light from a second body (moon_*), legacy branch
// only (clouds_render_two); the result is then mixed by moon_weight.
vec4 clouds_march(vec3 ray_origin_m, vec3 view_dir, vec3 sun_dir, vec3 sun_irradiance,
		bool two, vec3 moon_dir, vec3 moon_irradiance, float moon_weight, vec2 screen_uv, float time_s) {
	// Jitter first: fwidth needs uniform control flow.
	float jitter = cloud_pixel_jitter(screen_uv, view_dir);
	if (cloud_coverage <= 0.0) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	vec3 origin = ray_origin_m * 0.001;
	vec2 span = cloud_span(origin, view_dir);
	if (span.x < 0.0) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	bool cubemap = AT_CUBEMAP_PASS;
	bool proc = cloud_shape_mode == 1;
	bool cu = cloud_shape_mode == 2;
	float ext = cloud_ext();
	CloudWind w = cloud_wind_at(time_s);

	// Once per pixel: sunlight at the base and top of the layer (keeps the
	// low-sun gold base / paler top), and the sky fluence at mid-layer.
	float base_m = cloud_bottom_km * 1000.0;
	float top_m = (cloud_bottom_km + cloud_thickness_km) * 1000.0;
	vec3 sun_base = atmo_sun_transmittance(base_m, sun_dir);
	vec3 sun_top = atmo_sun_transmittance(top_m, sun_dir);
	vec3 sky_e = atmo_cloud_ambient(0.5 * (base_m + top_m), sun_dir);
	float sky_lum = dot(sky_e, vec3(0.2126, 0.7152, 0.0722));
	float rim = proc_rim_amount();
	float amb_sat = cu ? cloud_cu_ambient_saturation
			: mix(cloud_ambient_saturation, cloud_proc_rim_ambient_saturation, rim);
	vec3 ambient_in = mix(vec3(sky_lum), sky_e, amb_sat)
			* CLOUD_INV_4PI * cloud_ambient_strength * (cu ? cloud_cu_ambient_gain : 1.0);
	float sun_gain = cu ? cloud_cu_sun_gain : mix(cloud_sun_gain, cloud_proc_rim_sun_gain, rim);
	// Powder (Nubis): thin edges darker only when looking away from the sun.
	float rim_powder = rim * cloud_proc_rim_powder * clamp(0.5 - 0.5 * dot(view_dir, sun_dir), 0.0, 1.0);

	// Legacy (after6): once per pixel, the sun's colour at mid-layer and the
	// ambient at the top / bottom of the layer. after6 used zenith radiance
	// mixed 0.5 with the sky 20 deg up at 90 deg from the sun
	// (ambient_horizon_weight 0.5), ambient_strength 3.5, ambient_bottom 0.6,
	// no ground bounce; powder_strength 0.6.
	bool legacy = proc && cloud_light_legacy == 1;
	LegacyBody b0;
	LegacyBody b1;
	if (legacy) {
		b0 = legacy_body(view_dir, sun_dir, base_m, top_m);
		if (two) {
			b1 = legacy_body(view_dir, moon_dir, base_m, top_m);
		}
	}
	vec3 radiance_two = vec3(0.0);
	float leg_opacity = 0.0;

	float cos_theta = dot(view_dir, sun_dir);
	// Clay John: max of three lobes, the middle one tracking sun elevation.
	float phase = max(cloud_hg(cos_theta, cloud_phase_forward_g),
			max(cloud_hg(cos_theta, clamp(0.4 - 1.4 * sun_dir.y, -0.9, 0.9)),
				cloud_hg(cos_theta, cloud_phase_back_g)));

	int steps = cubemap ? cloud_cubemap_steps
			: int(mix(float(cloud_steps_horizon), float(cloud_steps_zenith), clamp(abs(view_dir.y) * 2.0, 0.0, 1.0)));
	int light_n = cubemap ? cloud_cubemap_light_samples : cloud_light_samples;
	float lod_extra = cubemap ? cloud_lod_bias + 1.5 : cloud_lod_bias;
	vec3 transmittance = vec3(1.0);
	vec3 radiance = vec3(0.0);
	float depth_sum = 0.0;
	float weight_sum = 0.0;
	float fade_start = cloud_max_distance_km * 0.75;
	float shape_texel = cloud_shape_scale_km / 128.0;
	float detail_texel = cloud_detail_scale_km / 32.0;
	float step_scale = cubemap ? 3.0 : 1.0;
	float stride = cubemap ? 1.0 : cloud_empty_stride;

	// Start jittered by up to one (empty-space) step: hides the slice grid.
	float first = max(cloud_step_km, span.x * cloud_step_ratio) * step_scale * stride;
	float t = span.x + first * (jitter * cloud_jitter + (1.0 - cloud_jitter) * 0.5);
	int fine_left = 0;  // fine steps left before striding again
	for (int i = 0; i < steps; i++) {
		if (t > span.y) {
			break;
		}
		float step_km = max(cloud_step_km, t * cloud_step_ratio) * step_scale;
		vec3 p = origin + view_dir * t;
		float h = cloud_height_fraction(p);
		// Footprint mips: a pixel covers t * pixel_angle km.
		float footprint = max(t * cloud_pixel_angle, step_km * cloud_step_lod);
		float lod_shape = max(log2(footprint / shape_texel), 0.0) + lod_extra;
		float lod_detail = max(log2(footprint / detail_texel), 0.0) + lod_extra;

		float base;
		float cu_cluster = 0.0;
		vec3 cu_q = p + w.drift_km;
		if (cu) {
			cu_cluster = cloud_cu_cluster(cu_q.xz);
			float cov = (h > 0.0 && h < 1.0) ? cloud_cu_coverage(cu_q.xz, cu_cluster, t, !cubemap) : 0.0;
			base = cov > 0.0 ? cloud_cu_shape(cu_q, h, cov, footprint) : 0.0;
		} else if (proc) {
			base = cloud_proc_shape(p, h, w);
		} else {
			vec2 weather = cloud_weather(p.xz, w);
			base = cloud_shape(p, h, weather, w, lod_shape);
		}
		if (base <= 0.0) {
			if (fine_left > 0) {
				fine_left--;
				t += step_km;
			} else {
				t += step_km * stride;
			}
			continue;
		}
		if (fine_left == 0 && stride > 1.0) {
			// Entered from a coarse stride: back up and re-enter finely.
			fine_left = int(stride) + 2;
			t = max(t - step_km * (stride - 1.0), span.x);
			continue;
		}
		fine_left = int(stride) + 2;
		float t_here = t;
		t += step_km;
		float density = cu ? cloud_cu_density_full(p, h, base, w, footprint, cubemap)
				: proc ? cloud_proc_density_full(p, h, base, w, cubemap ? 1e6 : t_here)
				: (cubemap ? base : cloud_density(p, h, base, w, lod_detail));
		if (!legacy) {
			density *= 1.0 - smoothstep(fade_start, cloud_max_distance_km, t_here);
		}
		if (density <= 1e-4) {
			continue;
		}
		if (legacy) {
			// after6 cloud_ray_march() sample body, verbatim apart from names.
			float sigma_t = density * 30.0;
			float sigma_s = sigma_t * 0.98;
			vec3 source = legacy_source(b0, p, h, sigma_t, sigma_s, base_m, top_m, w);
			float step_t = exp(-sigma_t * step_km);
			// Aerial perspective per sample (after6 cloud_haze_km 35).
			float fade = exp(-t_here / 35.0)
					* (1.0 - smoothstep(cloud_max_distance_km * 0.7, cloud_max_distance_km, t_here));
			radiance += fade * transmittance * (source - source * step_t) / sigma_t;
			if (two) {
				vec3 source_two = legacy_source(b1, p, h, sigma_t, sigma_s, base_m, top_m, w);
				radiance_two += fade * transmittance * (source_two - source_two * step_t) / sigma_t;
			}
			leg_opacity += fade * transmittance.g * (1.0 - step_t);
			weight_sum += 1.0;
			transmittance *= step_t;
			if (transmittance.g < 0.01) {
				break;
			}
			continue;
		}
		float sigma_t = density * ext;
		float sigma_s = sigma_t * cloud_albedo;

		// Sun: air transmittance at this height x cloud self-shadow x phase.
		float energy = cu ? cloud_cu_light(p, sun_dir, w, light_n, cu_cluster, t_here, footprint)
				: cloud_light_energy(p, sun_dir, w, light_n, lod_shape);
		if (cloud_powder > 0.0) {
			energy *= mix(1.0, 1.0 - exp(-2.0 * sigma_t * cloud_light_step_km), cloud_powder);
		}
		vec3 sun_air = mix(sun_base, sun_top, clamp(h, 0.0, 1.0));
		vec3 sun_in = sun_air * energy * phase * sun_gain;

		// Ambient: sky fluence, less at the base, less under more cloud.
		float above = cu ? cloud_cu_density_at(p + vec3(0.0, 0.25 * cloud_thickness_km, 0.0), w, cu_cluster, t_here, 1.0)
				: cloud_shape_at(p + vec3(0.0, 0.25 * cloud_thickness_km, 0.0), w, lod_shape + 1.0);
		// Sky light reaching a point under cloud has scattered many times on
		// the way down, so it falls off as diffuse (two-stream) transmission
		// through a conservative slab, 1 / (1 + 0.75 (1 - g) tau), not as
		// direct Beer exp(-tau): with tau ~ 40 under a cumulus core Beer gave
		// e^-40 and the base rendered as bare air (the dark smear).
		float tau_above = above * ext * cloud_ambient_occlusion * 0.25 * cloud_thickness_km;
		float ao = 1.0 / (1.0 + 0.75 * (1.0 - CLOUD_DIFFUSE_G) * tau_above);
		vec3 amb_in = ambient_in * mix(cloud_ambient_bottom, 1.0, clamp(h, 0.0, 1.0)) * ao;

		// Energy-conserving step (Hillaire 2016).
		vec3 source = (sun_in + amb_in) * sigma_s;
		if (rim > 0.0) {
			source *= mix(1.0, 1.0 - exp(-2.0 * sigma_t * 0.06), rim_powder)
					* mix(1.0 - cloud_proc_rim_base_dark * rim, 1.0, smoothstep(0.0, 0.3, h));
		}
		float step_t = exp(-sigma_t * step_km);
		radiance += transmittance * (source - source * step_t) / sigma_t;
		float absorbed = transmittance.g * (1.0 - step_t);
		depth_sum += t_here * absorbed;
		weight_sum += absorbed;
		transmittance *= step_t;
		if (transmittance.g < 0.01) {
			break;
		}
	}

	if (legacy) {
		// after6 composite: sky * (1 - opacity) + radiance, per unit irradiance.
		if (two) {
			return weight_sum > 0.0
					? vec4(mix(radiance * sun_irradiance, radiance_two * moon_irradiance, moon_weight), 1.0 - leg_opacity)
					: vec4(0.0, 0.0, 0.0, 1.0);
		}
		return weight_sum > 0.0 ? vec4(radiance * sun_irradiance, 1.0 - leg_opacity) : vec4(0.0, 0.0, 0.0, 1.0);
	}
	float a = transmittance.g;
	if (weight_sum <= 0.0) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	// Aerial perspective at the cloud's opacity-weighted depth (Hillaire):
	// the cloud is seen through the air in front of it, and that air's own
	// in-scatter stays where the cloud hides the sky behind it.
	vec3 air_t;
	vec3 air_in = atmo_aerial(view_dir, depth_sum / weight_sum * 1000.0, sun_dir, air_t);
	vec3 rgb = (radiance * air_t + air_in * (1.0 - a)) * sun_irradiance;
	return vec4(rgb, a);
}

vec4 clouds_render(vec3 ray_origin_m, vec3 view_dir, vec3 sun_dir, vec3 sun_irradiance, vec2 screen_uv, float time_s) {
	return clouds_march(ray_origin_m, view_dir, sun_dir, sun_irradiance,
			false, vec3(0.0, 1.0, 0.0), vec3(0.0), 0.0, screen_uv, time_s);
}

// The clouds' true transmittance along view_dir (0 = opaque), for a body
// seen through them (the moon disc). The legacy composite's alpha is not
// that: its opacity is faded by the after6 aerial perspective (exp(-t / 35)),
// so an opaque cloud 2-3 km away still lets ~7% of what is behind it through.
// Same density as the legacy march (mode 1 shape and detail, sigma_t =
// density * 30), at `steps` evenly spaced unjittered samples; -1 outside
// mode 1 (the caller keeps the composite's alpha).
float clouds_transmittance(vec3 ray_origin_m, vec3 view_dir, float time_s, int steps) {
	if (cloud_shape_mode != 1) {
		return -1.0;
	}
	if (cloud_coverage <= 0.0) {
		return 1.0;
	}
	vec3 origin = ray_origin_m * 0.001;
	vec2 span = cloud_span(origin, view_dir);
	if (span.x < 0.0) {
		return 1.0;
	}
	CloudWind w = cloud_wind_at(time_s);
	float step_km = (span.y - span.x) / float(steps);
	float tau = 0.0;
	for (int i = 0; i < steps; i++) {
		float t = span.x + (float(i) + 0.5) * step_km;
		vec3 p = origin + view_dir * t;
		float h = cloud_height_fraction(p);
		float base = cloud_proc_shape(p, h, w);
		if (base <= 0.0) {
			continue;
		}
		tau += cloud_proc_density_full(p, h, base, w, t) * 30.0 * step_km;
		if (tau > 6.0) {
			break;
		}
	}
	return exp(-tau);
}

// Two bodies at once (the sun-to-moon cross-fade, 0 < moon_weight < 1):
// rgb = mix(sun's, moon's, moon_weight), a = the shared transmittance. The
// shipped legacy branch marches the density once and lights each sample
// from both bodies (as Unreal / Frostbite do for a second atmospheric
// light); the other branches render once per body.
vec4 clouds_render_two(vec3 ray_origin_m, vec3 view_dir, vec3 sun_dir, vec3 sun_irradiance,
		vec3 moon_dir, vec3 moon_irradiance, float moon_weight, vec2 screen_uv, float time_s) {
	if (cloud_shape_mode == 1 && cloud_light_legacy == 1) {
		return clouds_march(ray_origin_m, view_dir, sun_dir, sun_irradiance,
				true, moon_dir, moon_irradiance, moon_weight, screen_uv, time_s);
	}
	vec4 c = clouds_render(ray_origin_m, view_dir, sun_dir, sun_irradiance, screen_uv, time_s);
	vec4 cm = clouds_render(ray_origin_m, view_dir, moon_dir, moon_irradiance, screen_uv, time_s);
	return vec4(mix(c.rgb, cm.rgb, moon_weight), cm.a);
}
