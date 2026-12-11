// =============================================================================
// realistic_sky.gdshader: physically based sky with volumetric clouds.
//
// Owner doc: docs/systems/sky.md (update costs, tuning, known limits).
//
// -----------------------------------------------------------------------------
// ORIGIN AND LICENCES
//
// 1. Structure from the GDQuest stylized sky (MIT code):
//    https://github.com/gdquest-demos/godot-4-stylized-sky (sky/stylized_sky.gdshader)
//
//    MIT License
//
//    Copyright (c) 2023-present GDQuest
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
//    What we kept: the pass layout (clouds raymarched in the half-res pass and
//    composited in the full pass with HALF_RES_COLOR), the cloud_ray_march()
//    loop shape (N view samples, at each one an inner loop of shadow samples
//    toward the sun, skipped where density is zero) and cloud_density() as
//    smoothstep(1 - clouds_density +/- clouds_smoothness, shape * noise * height
//    curve), with the uniform names clouds_samples, shadow_sample,
//    clouds_density and clouds_smoothness.
//    What we changed: the flat projected slab is now a spherical shell in
//    kilometres; the gradient sky, sun scatter tint, astro texture, high clouds,
//    shooting stars and Voronoi stars are gone; no GDQuest textures or art are
//    used (its art is CC-BY-NC-SA): the shape and noise samplers are fed with
//    our own NoiseTexture2D / NoiseTexture3D resources and the CurveTexture
//    height curve is an analytic function; the cloud lighting is replaced with
//    the Nubis-style model below; TIME is not used anywhere.
//
// 2. Atmosphere: "Rayleigh/Mie/Ozone based atmospheric scatter" on
//    godotshaders.com (CC0), a port of Fewes' MinimalAtmosphere.
//    https://godotshaders.com/shader/rayleigh-mie-ozone-based-atmospheric-scatter/
//    Ported: the constants, density profiles, phase functions,
//    sphere_intersection, integrate_optical_depth, absorb and
//    integrate_scattering. Changed: sample counts are uniforms (16 x 4 in view,
//    fewer in the cubemap) instead of 64 x 8; the ray stops at the ground and
//    the ground is shaded; light rays blocked by the planet are dark; the
//    1/0 infinity constant is replaced by a large finite number.
//
// 3. Cloud lighting: our own implementation of ideas from Guerrilla's Nubis
//    talks (Schneider 2015, 2017): Beer transmittance toward the sun, the
//    "powder" darkening, dual-lobe Henyey-Greenstein phase, a multiple
//    scattering approximation (octaves of attenuated extinction / phase, as in
//    Wrenninge et al. and Hillaire 2016), height-based ambient, a few
//    sun-ward shadow samples with growing steps, and energy-conserving
//    integration per step (Hillaire 2016).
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
//    Meteoros' max()-of-two-lobes silver lining was read but not used; the dual
//    lobe here is a weighted mix of a forward and a back lobe.
//
// -----------------------------------------------------------------------------
// PASSES (see docs/systems/sky.md for the update-cost rules)
//
//   half-res pass (screen):   clouds (+ atmosphere if atmosphere_at_half_res)
//                             written premultiplied, ALPHA = cloud opacity.
//   full pass (screen):       composite HALF_RES_COLOR, sun disk with limb
//                             darkening (hidden by clouds), night stars, dither.
//   half-res pass (cubemap):  atmosphere + low-sample clouds for ambient /
//                             reflections.
//   full pass (cubemap):      composite only. No sun disk (the DirectionalLight
//                             already gives the sun's specular), no stars, no
//                             dither.
//
// UNITS: the atmosphere works in metres (its scattering constants are per
// metre); the clouds work in kilometres. Radiance is relative: everything is
// "per unit of sun irradiance" and then scaled by sun_irradiance() below.
//
// TIME IS NEVER USED: using it anywhere forces the radiance cubemap to redraw
// every frame. Wind is cloud_offset_km, set rarely from a script.
// POSITION is never used for the same reason (camera_altitude_m is a uniform).
// =============================================================================

shader_type sky;
render_mode use_half_res_pass;

// -----------------------------------------------------------------------------
// EXPOSURE
// -----------------------------------------------------------------------------
group_uniforms exposure;
// Sun irradiance per unit of LIGHT0_ENERGY. The sky's single brightness knob.
// Physical value is PI (3.14): Godot lights omit the 1/PI of Lambert, so a
// light of energy E lights a white surface to radiance E, which is a physical
// irradiance of PI * E. Raise it to brighten sky + clouds together; tune against
// Environment.tonemap_exposure. Realistic range 2..8.
uniform float sky_exposure : hint_range(0.0, 20.0, 0.01) = 5.0;
// How much of LIGHT0_COLOR tints the sun above the atmosphere. 0 = white sun
// (the atmosphere alone reddens it, physically right), 1 = full light colour
// (the light's tint is counted twice, but the dusk swap's orange carries over).
uniform float light_color_amount : hint_range(0.0, 1.0, 0.01) = 0.5;
// Used only when no DirectionalLight3D is visible to the sky.
uniform vec3 fallback_sun_direction = vec3(0.0, 0.6, -0.8);
uniform float fallback_sun_energy : hint_range(0.0, 10.0, 0.01) = 0.0;

// -----------------------------------------------------------------------------
// ATMOSPHERE (Rayleigh / Mie / ozone single scattering)
// -----------------------------------------------------------------------------
group_uniforms atmosphere;
// Camera height above sea level used for the whole sky (POSITION is not used).
// Higher = darker zenith, lower horizon dip. Realistic range 0..3000 m.
uniform float camera_altitude_m : hint_range(0.0, 5000.0, 1.0) = 300.0;
// Multipliers on Earth's scattering coefficients. 1 = clear Earth sky.
// Rayleigh: blue sky (0.5..2). Mie: haze and the glow around the sun (0.5..5;
// hazy summer air 2..4). Ozone: deep blue at dusk (0..2).
uniform float rayleigh_strength : hint_range(0.0, 5.0, 0.01) = 1.0;
uniform float mie_strength : hint_range(0.0, 10.0, 0.01) = 1.0;
uniform float ozone_strength : hint_range(0.0, 5.0, 0.01) = 1.0;
// Scales all three at once (thicker / thinner air). Realistic 0.5..2.
uniform float atmosphere_density : hint_range(0.0, 5.0, 0.01) = 1.0;
// Mie forward scattering. 0.76 (clean air) .. 0.9 (haze). Fewes used 0.85.
uniform float mie_anisotropy : hint_range(0.0, 0.95, 0.01) = 0.8;
// Ground seen below the horizon (diffuse albedo, sRGB). Feeds the lower half
// of the ambient light and reflections. Realistic 0.05..0.3 linear.
uniform vec3 ground_albedo : source_color = vec3(0.36, 0.36, 0.30);
// Samples: view ray x light ray at each view sample. Fewes: 64 x 8.
uniform int atmosphere_view_samples : hint_range(4, 64, 1) = 16;
uniform int atmosphere_light_samples : hint_range(1, 8, 1) = 4;
uniform int cubemap_view_samples : hint_range(4, 64, 1) = 12;
uniform int cubemap_light_samples : hint_range(1, 8, 1) = 3;
// true: the atmosphere is computed in the half-res pass together with the
// clouds (4x cheaper, slightly soft horizon line). false: per pixel.
uniform bool atmosphere_at_half_res = true;
// true: the screen clouds are marched per pixel in the full pass instead of
// the half-res pass (4x the cost; the cubemap keeps its half-res clouds).
uniform bool clouds_full_res = false;

// -----------------------------------------------------------------------------
// CLOUDS: SHAPE / DENSITY
// -----------------------------------------------------------------------------
group_uniforms clouds;
// 2D coverage ("weather") map: where clouds are. Seamless NoiseTexture2D.
uniform sampler2D cloud_shape_sampler : filter_linear_mipmap, repeat_enable;
// 3D billow noise (inverted Worley FBM), used twice: at large scale for the
// cloud body and at small scale to erode edges. Seamless NoiseTexture3D.
uniform sampler3D cloud_noise_sampler : filter_linear, repeat_enable;
// View samples through the layer (GDQuest default 16). 24..48 for cutscenes.
uniform int clouds_samples : hint_range(4, 96, 2) = 32;
// Shadow samples toward the sun at each view sample (GDQuest default 4).
uniform int shadow_sample : hint_range(1, 8, 1) = 4;
uniform int cubemap_clouds_samples : hint_range(2, 64, 2) = 12;
uniform int cubemap_shadow_sample : hint_range(1, 8, 1) = 2;
// Step inside a cloud near the camera; up to 4 x samples steps in all.
uniform float fine_step_km : hint_range(0.01, 0.5, 0.005) = 0.04;
// Distance (km) at which the fine step has doubled (it grows linearly).
uniform float fine_step_falloff_km : hint_range(1.0, 50.0, 0.5) = 6.0;
// Empty air is walked every coarse_stride-th fine step; a hit backs up and
// walks finely, and coarse_stride empty fine steps in a row return to coarse.
uniform int coarse_stride : hint_range(2, 32, 1) = 8;
// How far outside a cloud (in coverage units) a coarse step starts the fine
// walk. Higher misses fewer thin clouds and costs more steps.
uniform float detect_margin : hint_range(0.0, 0.3, 0.005) = 0.12;
// Per-pixel start offset of the march, against banding. 0 = none.
uniform float jitter_amount : hint_range(0.0, 1.0, 0.01) = 0.2;
// Jitter pattern: interleaved gradient noise (true) or white noise (false).
uniform bool jitter_ign = true;
// Blue-noise jitter (overrides jitter_ign on screen passes): a 64x64
// void-and-cluster tile (world/sky/blue_noise_64.tres, made by a script, not
// downloaded). No clumps (white noise) and no crosshatch (IGN) on sharp rims.
uniform bool jitter_blue = false;
uniform sampler2D blue_noise_tex : filter_nearest, repeat_enable;
// Coverage: 0 = clear sky, 0.3 = scattered fair-weather cumulus, 0.6 = broken,
// 0.9 = overcast.
uniform float clouds_density : hint_range(0.0, 1.0, 0.01) = 0.4;
// Edge softness of the coverage threshold. 0.02 crisp .. 0.25 wispy.
uniform float clouds_smoothness : hint_range(0.005, 0.5, 0.005) = 0.08;
// How fast density climbs past the coverage threshold. 1 = a slow ramp over
// the whole coverage range (soft cotton edges); 3..6 = the cloud reaches full
// density a short way in, so edges read crisp and the erosion carves them.
uniform float cloud_edge_gain : hint_range(1.0, 10.0, 0.1) = 1.0;
// Density below this is cut and the rest rescaled: removes the thin tail of
// the edge smoothstep, which over kilometres of a tall cloud added up to a
// pale halo around it and to sparse specks on the rims. 0 = off.
uniform float density_floor : hint_range(0.0, 0.5, 0.005) = 0.0;
// Layer altitude. Fair-weather cumulus: base 1..2 km, 1..3 km thick.
// Stratocumulus: base 0.5..1.5 km, 0.3..1 km thick.
uniform float cloud_bottom_km : hint_range(0.2, 8.0, 0.05) = 1.5;
uniform float cloud_thickness_km : hint_range(0.1, 8.0, 0.05) = 2.0;
// Size of one repeat of the coverage map. Cumulus fields: 20..60 km.
uniform float cloud_scale_km : hint_range(2.0, 200.0, 0.5) = 32.0;
// Size of one repeat of the 3D noise for the cloud body (2..8 km) and for
// edge erosion (0.3..2 km).
uniform float body_scale_km : hint_range(0.5, 20.0, 0.1) = 4.0;
uniform float detail_scale_km : hint_range(0.1, 5.0, 0.05) = 1.5;
// How much the body noise breaks up the coverage blobs (0..1) and how much
// the detail noise erodes the edges (0..1; Nubis-style remap).
uniform float body_strength : hint_range(0.0, 1.0, 0.01) = 0.55;
uniform float detail_strength : hint_range(0.0, 1.0, 0.01) = 0.25;
// Detail erosion fades out between these distances (km) along the view ray,
// where its features shrink below a pixel. 0 / 0 = never fade. (Stage 4 set
// 2-6 km against grain that turned out to be the mip bug in SKY-2; with
// textureLod the erosion holds up to the horizon.)
uniform float detail_fade_start_km : hint_range(0.0, 90.0, 0.5) = 0.0;
uniform float detail_fade_end_km : hint_range(0.0, 90.0, 0.5) = 0.0;
// Low-frequency weather mask: the coverage map read a second time at this
// much larger scale scales coverage up and down, so the cloud field has
// clear patches and denser banks instead of even same-size blobs to the
// horizon. weather_variation 0 = off, 1 = clear to doubled.
uniform float weather_scale_km : hint_range(20.0, 600.0, 1.0) = 150.0;
uniform float weather_variation : hint_range(0.0, 1.0, 0.01) = 0.6;
// Wind: offset of the whole cloud field in km. Set from a script, and only
// rarely (each change redraws the radiance cubemap). Never animate with TIME.
uniform vec2 cloud_offset_km = vec2(0.0);
// Extinction per km at density 1. Real cumulus 40..120 /km (very opaque);
// 15..40 reads softer at these sample counts.
uniform float cloud_extinction : hint_range(1.0, 200.0, 0.5) = 12.0;
// Rays are cut at this distance; the horizon cloud bank fades out before it.
uniform float cloud_max_distance_km : hint_range(5.0, 300.0, 1.0) = 90.0;
// Aerial perspective: clouds fade into the sky behind them over this distance
// (km, e-folding). 20..60 for hazy air.
uniform float cloud_haze_km : hint_range(1.0, 200.0, 0.5) = 35.0;

// -----------------------------------------------------------------------------
// CLOUDS: LIGHTING (Nubis-style)
// -----------------------------------------------------------------------------
group_uniforms cloud_lighting;
// Single-scattering albedo. Water clouds are ~0.99..1.0.
uniform float cloud_albedo : hint_range(0.5, 1.0, 0.001) = 0.98;
// Dual-lobe Henyey-Greenstein: a forward lobe (silver lining around the sun,
// g 0.6..0.85) mixed with a back lobe (glow on clouds opposite the sun,
// g 0.1..0.4) by back_lobe_weight (0.1..0.5).
uniform float forward_lobe_g : hint_range(0.0, 0.95, 0.01) = 0.8;
uniform float back_lobe_g : hint_range(0.0, 0.9, 0.01) = 0.3;
uniform float back_lobe_weight : hint_range(0.0, 1.0, 0.01) = 0.3;
// Multiple scattering approximation: sum of octaves, each with energy scaled
// by ms_energy^i, extinction by ms_extinction^i and phase g by
// ms_eccentricity^i. 1 octave = single scattering (dark, inky cores).
// Typical 3 octaves of 0.5 / 0.5 / 0.5.
uniform int ms_octaves : hint_range(1, 6, 1) = 3;
// Gain on the sun's in-scattering. The octave sum stands in for multiple
// scattering but leaves dense cloud short of the real ~albedo/PI brightness
// on its lit side (it read grey-olive next to the sky); 2..3 makes sunlit
// sides white while shadowed sides and bases stay dark.
uniform float cloud_sun_gain : hint_range(0.5, 6.0, 0.05) = 1.0;
uniform float ms_energy : hint_range(0.0, 1.0, 0.01) = 0.5;
uniform float ms_extinction : hint_range(0.0, 1.0, 0.01) = 0.5;
uniform float ms_eccentricity : hint_range(0.0, 1.0, 0.01) = 0.5;
// Nubis "powder" term: darkens thin edges and creases when looking away from
// the sun. 0 = off, 0.5..1 = Nubis-like. powder_depth_km: how deep into the
// cloud it takes to brighten up (0.02..0.2).
uniform float powder_strength : hint_range(0.0, 1.0, 0.01) = 0.6;
uniform float powder_depth_km : hint_range(0.005, 0.5, 0.005) = 0.06;
// Ambient (sky + ground light) on the clouds. 1 = sky dome radiance as
// computed; 1..3 makes up for light bounced between clouds. ambient_bottom:
// ambient at the cloud base relative to the top (0.2..0.6, darker bases).
uniform float ambient_strength : hint_range(0.0, 4.0, 0.01) = 1.5;
uniform float ambient_bottom : hint_range(0.0, 1.0, 0.01) = 0.35;
// Ground bounce lighting the cloud bases (ground_albedo * sun). 0 = off: the
// cloud ambient is sky light only (SKY-15: ground colour turned shadow sides olive).
uniform float cloud_ground_bounce : hint_range(0.0, 1.0, 0.01) = 0.0;
// Share of the cloud ambient taken from the sky 20 degrees above the horizon,
// side-on to the sun, instead of the zenith: the dome average is paler than
// the zenith, so shadow sides come out blue-grey, not navy (warm at dusk).
uniform float ambient_horizon_weight : hint_range(0.0, 1.0, 0.01) = 0.5;
// Flat dark bases: all light (sun and ambient) scaled by 1 - base_darkness at
// the very base, back to 1 at base_darkness_height (fraction of the layer).
uniform float base_darkness : hint_range(0.0, 1.0, 0.01) = 0.4;
uniform float base_darkness_height : hint_range(0.01, 1.0, 0.01) = 0.3;
// First shadow step toward the sun; each later step is twice as long
// (a cheap cone: near samples for self-shadow, far ones for big masses).
// Extra extinction for the light march only. The view march runs thinner
// than real cumulus (cloud_extinction ~12/km, not 50+) so edges stay smooth
// without TAA; this puts the self-shadowing back.
uniform float shadow_extinction_scale : hint_range(1.0, 6.0, 0.05) = 2.5;
uniform float shadow_step_km : hint_range(0.01, 1.0, 0.005) = 0.08;

// -----------------------------------------------------------------------------
// SUN DISK
// -----------------------------------------------------------------------------
group_uniforms sun;
// Angular diameter in degrees (the real sun is 0.53). The larger of this and
// the light's angular distance (LIGHT0_SIZE) is used.
uniform float sun_angular_diameter_deg : hint_range(0.1, 5.0, 0.01) = 0.53;
// Disk radiance as a multiple of the sun's irradiance. The physical value is
// ~15000 (irradiance / solid angle), far past what fp16 and the tonemapper
// need; 50..500 is plenty to saturate and bloom.
uniform float sun_disk_intensity : hint_range(0.0, 5000.0, 1.0) = 200.0;
// Linear limb darkening coefficient u: I(mu) = 1 - u (1 - mu). Sun ~0.6.
uniform float limb_darkening : hint_range(0.0, 1.0, 0.01) = 0.6;

// -----------------------------------------------------------------------------
// STARS (visible pass only, only while the sun is below the horizon)
// -----------------------------------------------------------------------------
group_uniforms stars;
// 0 = off. 0.5..3 for a night sky.
uniform float stars_intensity : hint_range(0.0, 10.0, 0.01) = 0.0;
// Grid cells per unit direction; more = more, smaller stars. 100..400.
uniform float stars_density : hint_range(20.0, 800.0, 1.0) = 220.0;

// -----------------------------------------------------------------------------
// OUTPUT
// -----------------------------------------------------------------------------
group_uniforms output_settings;
// Relative dither against 8-bit banding after tonemapping, applied in the
// visible pass only. ~1/255 per stop of AgX; 0.004..0.02.
uniform float dither_strength : hint_range(0.0, 0.05, 0.001) = 0.008;
// Visible half-res pass only: directions further below the horizon than this
// (EYEDIR.y) skip the atmosphere and clouds and get a flat lit-ground colour.
// The half-res pass runs over the whole screen even where terrain covers the
// sky, and in normal play most of the screen looks down, so this saves most
// of the sky's cost. -1 disables it (e.g. for a level with a visible void).
uniform float visible_ground_cutoff : hint_range(-1.0, 0.0, 0.01) = -0.2;

group_uniforms;

// =============================================================================
// SHARED HELPERS
// =============================================================================

// PCG 3D hash (Jarzynski & Olano 2020). Integer, so no sin() precision issues.
uvec3 pcg3d(uvec3 v) {
	v = v * 1664525u + 1013904223u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	return v;
}

vec3 hash3(uvec3 v) {
	return vec3(pcg3d(v)) * (1.0 / 4294967295.0);
}

// Per-pixel random in [0,1). Screen passes: from SCREEN_UV's bits (exact per
// pixel, static on screen). Cubemap: from the direction's bits.
float pixel_noise(vec2 screen_uv, vec2 frag, vec3 dir, bool cubemap) {
	if (cubemap) {
		return hash3(floatBitsToUint(dir)).x;
	}
	if (jitter_blue) {
		return texelFetch(blue_noise_tex, ivec2(floor(frag)) & ivec2(63), 0).r;
	}
	if (jitter_ign) {
		// Interleaved gradient noise (Jimenez 2014): neighbours differ evenly,
		// so the residual dither is fine-grained instead of white-noise clumps.
		return fract(52.9829189 * fract(dot(floor(frag), vec2(0.06711056, 0.00583715))));
	}
	return hash3(uvec3(floatBitsToUint(screen_uv), 7u)).x;
}

// Returns (near, far) distances along the ray, or (-1, -1) on a miss.
// From the CC0 atmosphere shader.
vec2 sphere_intersection(vec3 ray_start, vec3 ray_dir, vec3 sphere_center, float sphere_radius) {
	ray_start -= sphere_center;
	float a = dot(ray_dir, ray_dir);
	float b = 2.0 * dot(ray_start, ray_dir);
	float c = dot(ray_start, ray_start) - (sphere_radius * sphere_radius);
	float d = b * b - 4.0 * a * c;
	if (d < 0.0) {
		return vec2(-1.0);
	}
	d = sqrt(d);
	return vec2(-b - d, -b + d) / (2.0 * a);
}

// =============================================================================
// ATMOSPHERE (ported from the CC0 Rayleigh/Mie/Ozone shader, metres)
// =============================================================================

const float BIG = 1e30;
const float PLANET_RADIUS = 6371000.0;
const vec3 PLANET_CENTER = vec3(0.0, -PLANET_RADIUS, 0.0);
const float ATMOSPHERE_HEIGHT = 100000.0;
const float RAYLEIGH_HEIGHT = ATMOSPHERE_HEIGHT * 0.08;
const float MIE_HEIGHT = ATMOSPHERE_HEIGHT * 0.012;

// Sea-level scattering / absorption coefficients per metre (R, G, B).
const vec3 C_RAYLEIGH = vec3(5.802, 13.558, 33.100) * 1e-6;
const vec3 C_MIE = vec3(3.996, 3.996, 3.996) * 1e-6;
const vec3 C_OZONE = vec3(0.650, 1.881, 0.085) * 1e-6;

vec2 planet_intersection(vec3 ray_start, vec3 ray_dir) {
	return sphere_intersection(ray_start, ray_dir, PLANET_CENTER, PLANET_RADIUS);
}

vec2 atmosphere_intersection(vec3 ray_start, vec3 ray_dir) {
	return sphere_intersection(ray_start, ray_dir, PLANET_CENTER, PLANET_RADIUS + ATMOSPHERE_HEIGHT);
}

float phase_rayleigh(float costh) {
	return 3.0 * (1.0 + costh * costh) / (16.0 * PI);
}

// Cornette-Shanks style fit used by Fewes.
float phase_mie(float costh, float g) {
	g = min(g, 0.9381);
	float k = 1.55 * g - 0.55 * g * g * g;
	float kcosth = k * costh;
	return (1.0 - k * k) / ((4.0 * PI) * (1.0 - kcosth) * (1.0 - kcosth));
}

float atmosphere_height(vec3 p) {
	return distance(p, PLANET_CENTER) - PLANET_RADIUS;
}

// (rayleigh, mie, ozone) relative density at height h.
vec3 density_atmosphere(float h) {
	return vec3(
		exp(-max(0.0, h / RAYLEIGH_HEIGHT)),
		exp(-max(0.0, h / MIE_HEIGHT)),
		max(0.0, 1.0 - abs(h - 25000.0) / 15000.0));
}

vec3 absorb(vec3 optical_depth) {
	return exp(-(
		optical_depth.x * C_RAYLEIGH * rayleigh_strength +
		optical_depth.y * C_MIE * mie_strength * 1.1 +
		optical_depth.z * C_OZONE * ozone_strength
	) * atmosphere_density);
}

// Optical depth from ray_start to the top of the atmosphere along ray_dir.
vec3 integrate_optical_depth(vec3 ray_start, vec3 ray_dir, int sample_count) {
	float ray_length = atmosphere_intersection(ray_start, ray_dir).y;
	float step_size = ray_length / float(sample_count);
	vec3 optical_depth = vec3(0.0);
	for (int i = 0; i < sample_count; i++) {
		vec3 p = ray_start + ray_dir * (float(i) + 0.5) * step_size;
		optical_depth += density_atmosphere(atmosphere_height(p)) * step_size;
	}
	return optical_depth;
}

// Transmittance from p to the sun; 0 if the planet is in the way (added:
// the original let sunlight pass through the Earth).
vec3 sun_transmittance(vec3 p, vec3 sun_dir, int sample_count) {
	if (planet_intersection(p, sun_dir).x > 0.0) {
		return vec3(0.0);
	}
	return absorb(integrate_optical_depth(p, sun_dir, sample_count));
}

// In-scattered radiance per unit sun irradiance along a view ray, plus the
// view transmittance. Fewes' non-uniform sample distribution (dense near the
// camera) is kept.
vec3 integrate_scattering(vec3 ray_start, vec3 ray_dir, float ray_length, vec3 light_dir,
		int view_samples, int light_samples, out vec3 transmittance) {
	float ray_height = atmosphere_height(ray_start);
	float distribution_exponent = 1.0 + clamp(1.0 - ray_height / ATMOSPHERE_HEIGHT, 0.0, 1.0) * 8.0;

	vec2 hit = atmosphere_intersection(ray_start, ray_dir);
	ray_length = min(ray_length, hit.y);
	if (hit.x > 0.0) {
		ray_start += ray_dir * hit.x;
		ray_length -= hit.x;
	}

	float costh = dot(ray_dir, light_dir);
	float phase_r = phase_rayleigh(costh);
	float phase_m = phase_mie(costh, mie_anisotropy);

	vec3 optical_depth = vec3(0.0);
	vec3 rayleigh = vec3(0.0);
	vec3 mie = vec3(0.0);
	float prev_t = 0.0;

	for (int i = 0; i < view_samples; i++) {
		// Sample at the end of each segment (Fewes started at t = 0 with a
		// zero-length first step, which wastes one of our few samples).
		float t = pow(float(i + 1) / float(view_samples), distribution_exponent) * ray_length;
		float step_size = t - prev_t;
		// Midpoint of the segment.
		vec3 p = ray_start + ray_dir * (0.5 * (t + prev_t));
		vec3 local_density = density_atmosphere(atmosphere_height(p));
		optical_depth += local_density * step_size;

		vec3 view_t = absorb(optical_depth);
		vec3 light_t = sun_transmittance(p, light_dir, light_samples);

		rayleigh += view_t * light_t * phase_r * local_density.x * step_size;
		mie += view_t * light_t * phase_m * local_density.y * step_size;
		prev_t = t;
	}

	transmittance = absorb(optical_depth);
	return (rayleigh * C_RAYLEIGH * rayleigh_strength + mie * C_MIE * mie_strength) * atmosphere_density;
}

vec3 camera_position_m() {
	return vec3(0.0, camera_altitude_m, 0.0);
}

// Sky radiance straight up: the stand-in for "the sky dome" when lighting the
// ground and the clouds' ambient. Cheap fixed sample count.
vec3 zenith_radiance(vec3 sun_dir) {
	vec3 t;
	return integrate_scattering(camera_position_m(), vec3(0.0, 1.0, 0.0), BIG, sun_dir, 6, 2, t);
}

// Full atmosphere along a view direction, per unit sun irradiance, without
// the sun disk. Rays that hit the ground stop there and see a lit ground.
vec3 atmosphere(vec3 dir, vec3 sun_dir, int view_samples, int light_samples, out vec3 transmittance) {
	vec3 origin = camera_position_m();
	vec2 ground = planet_intersection(origin, dir);
	bool hits_ground = ground.x > 0.0;
	float len = hits_ground ? ground.x : BIG;
	vec3 radiance = integrate_scattering(origin, dir, len, sun_dir, view_samples, light_samples, transmittance);
	if (hits_ground) {
		vec3 p = origin + dir * len;
		vec3 n = normalize(p - PLANET_CENTER);
		vec3 sun_t = sun_transmittance(p, sun_dir, light_samples);
		// Lambert ground under the sun plus a uniform sky dome (PI * L_zenith).
		vec3 irradiance = sun_t * max(dot(n, sun_dir), 0.0) + PI * zenith_radiance(sun_dir);
		radiance += transmittance * ground_albedo * irradiance / PI;
		transmittance = vec3(0.0);
	}
	return radiance;
}

// =============================================================================
// CLOUDS: DENSITY (GDQuest structure, kilometres)
// =============================================================================

const float PLANET_RADIUS_KM = PLANET_RADIUS / 1000.0;
const vec3 PLANET_CENTER_KM = vec3(0.0, -PLANET_RADIUS_KM, 0.0);

// Replaces GDQuest's cloud_curves CurveTexture: cumulus-like profile, flat
// base, rounded top. Where coverage is high the clouds also grow taller.
float cloud_height_curve(float h, float coverage) {
	float top = mix(0.45, 1.0, clamp(coverage, 0.0, 1.0));
	float base = smoothstep(0.0, 0.08, h);
	float cap = 1.0 - smoothstep(top * 0.35, top, h);
	return base * cap;
}

// GDQuest's cloud_density(): smoothstep(1 - clouds_density +/- smoothness,
// shape * noise * height_curve), with a 3D body noise in place of its 2D
// noise and, for view samples, Nubis-style detail erosion.
float cloud_coverage(vec2 xz) {
	float shape = textureLod(cloud_shape_sampler, xz / cloud_scale_km, 0.0).r;
	if (weather_variation > 0.0) {
		// Offset so the mask does not line up with the field it scales.
		float weather = textureLod(cloud_shape_sampler, xz / weather_scale_km + vec2(0.37, 0.71), 0.0).r;
		shape *= mix(1.0, 2.0 * smoothstep(0.25, 0.75, weather), weather_variation);
	}
	return shape;
}

float cloud_density(vec3 p_km, float h, float detail_weight) {
	vec3 p = p_km + vec3(cloud_offset_km.x, 0.0, cloud_offset_km.y);
	float shape = cloud_coverage(p.xz);
	float body = textureLod(cloud_noise_sampler, p / body_scale_km, 0.0).r;
	float body_noise = mix(1.0, body, body_strength);
	float x = shape * body_noise * cloud_height_curve(h, shape);

	float threshold = 1.0 - clouds_density;
	float edge = smoothstep(threshold - clouds_smoothness, threshold + clouds_smoothness, x);
	if (edge <= 0.0) {
		return 0.0;
	}
	// Interior ramp (added): denser toward the core instead of a uniform blob.
	float density = edge * clamp(cloud_edge_gain * (x - threshold + clouds_smoothness) / (1.0 - threshold + clouds_smoothness), 0.0, 1.0);

	if (detail_weight > 0.0) {
		float detail = textureLod(cloud_noise_sampler, p / detail_scale_km, 0.0).r;
		// Erode more at the bottom (wispy bases) than at the top (billowy).
		float erosion = detail * detail_strength * detail_weight * mix(1.0, 0.6, h);
		density = clamp((density - erosion) / max(1.0 - erosion, 1e-3), 0.0, 1.0);
	}
	if (density_floor > 0.0) {
		density = max(density - density_floor, 0.0) / (1.0 - density_floor);
	}
	return density;
}

// True if p is in or near a cloud: the coverage test of cloud_density()
// loosened by detect_margin, so a coarse step that lands just outside a cloud
// thinner than the step still starts the fine walk.
bool near_cloud(vec3 p_km, float h) {
	vec3 p = p_km + vec3(cloud_offset_km.x, 0.0, cloud_offset_km.y);
	float shape = cloud_coverage(p.xz);
	float body = textureLod(cloud_noise_sampler, p / body_scale_km, 0.0).r;
	float x = shape * mix(1.0, body, body_strength) * cloud_height_curve(h, shape);
	return x > 1.0 - clouds_density - clouds_smoothness - detect_margin;
}

// =============================================================================
// CLOUDS: LIGHTING (Nubis ideas, our implementation)
// =============================================================================

// Ported from Meteoros (MIT, notice above).
float henyey_greenstein(float cos_angle, float eccentricity) {
	float numerator = 1.0 - eccentricity * eccentricity;
	float denominator = pow(1.0 + eccentricity * eccentricity - 2.0 * eccentricity * cos_angle, 1.5);
	return (numerator / denominator) * (1.0 / (4.0 * PI));
}

// Forward silver-lining lobe mixed with a back lobe. eccentricity_scale < 1
// flattens both for the higher multiple-scattering octaves.
float dual_lobe_phase(float cos_angle, float eccentricity_scale) {
	float forward = henyey_greenstein(cos_angle, forward_lobe_g * eccentricity_scale);
	float back = henyey_greenstein(cos_angle, -back_lobe_g * eccentricity_scale);
	return mix(forward, back, back_lobe_weight);
}

// Light reaching a point inside the cloud from the sun, given the optical
// depth toward the sun: Beer per octave, with each octave carrying less
// energy, seeing less extinction and a flatter phase (multiple scattering).
float sun_scattering(float optical_depth, float cos_angle) {
	float result = 0.0;
	float energy = 1.0;
	float extinction = 1.0;
	float eccentricity = 1.0;
	for (int i = 0; i < ms_octaves; i++) {
		result += energy * exp(-optical_depth * extinction) * dual_lobe_phase(cos_angle, eccentricity);
		energy *= ms_energy;
		extinction *= ms_extinction;
		eccentricity *= ms_eccentricity;
	}
	return result;
}

// Optical depth toward the sun from p: GDQuest's inner shadow loop, with
// steps that double in length (a cheap cone) and the cheap density.
float sun_optical_depth(vec3 p_km, vec3 sun_dir, int samples) {
	float depth = 0.0;
	float step_km = shadow_step_km;
	float t = 0.0;
	for (int i = 0; i < samples; i++) {
		vec3 sp = p_km + sun_dir * (t + 0.5 * step_km);
		float h = (length(sp - PLANET_CENTER_KM) - PLANET_RADIUS_KM - cloud_bottom_km) / cloud_thickness_km;
		if (h > 1.0 || h < 0.0) {
			break;  // left the layer: nothing more to shadow us
		}
		depth += cloud_density(sp, h, 0.0) * step_km;
		t += step_km;
		step_km *= 2.0;
	}
	return depth * cloud_extinction * shadow_extinction_scale;
}

// Entry / exit distances (km) of a ray from the camera through the cloud
// shell, or (-1, -1) when it misses.
vec2 cloud_layer_span(vec3 origin, vec3 dir) {
	float r_bottom = PLANET_RADIUS_KM + cloud_bottom_km;
	float r_top = r_bottom + cloud_thickness_km;
	float r_cam = length(origin - PLANET_CENTER_KM);
	vec2 top = sphere_intersection(origin, dir, PLANET_CENTER_KM, r_top);
	vec2 bottom = sphere_intersection(origin, dir, PLANET_CENTER_KM, r_bottom);
	vec2 planet = sphere_intersection(origin, dir, PLANET_CENTER_KM, PLANET_RADIUS_KM);
	float t0;
	float t1;
	if (r_cam < r_bottom) {
		// Below the layer: the ground blocks downward rays.
		if (planet.x > 0.0) {
			return vec2(-1.0);
		}
		t0 = bottom.y;
		t1 = top.y;
	} else if (r_cam < r_top) {
		// Inside the layer.
		t0 = 0.0;
		t1 = bottom.x > 0.0 ? bottom.x : top.y;
	} else {
		// Above the layer.
		if (top.x < 0.0) {
			return vec2(-1.0);
		}
		t0 = top.x;
		t1 = bottom.x > 0.0 ? bottom.x : top.y;
	}
	t1 = min(t1, cloud_max_distance_km);
	if (t1 <= t0) {
		return vec2(-1.0);
	}
	return vec2(t0, t1);
}

// GDQuest's cloud_ray_march(), relit. Returns premultiplied radiance per unit
// sun irradiance (rgb) and opacity (a).
vec4 cloud_ray_march(vec3 dir, vec3 sun_dir, int samples, int shadow_samples, float jitter) {
	if (clouds_density <= 0.0) {
		return vec4(0.0);
	}
	vec3 origin = vec3(0.0, camera_altitude_m / 1000.0, 0.0);
	vec2 span = cloud_layer_span(origin, dir);
	if (span.x < 0.0) {
		return vec4(0.0);
	}

	// Once per pixel: the sun's colour at cloud height (reddens at dusk) and
	// the ambient at the top / bottom of the layer.
	vec3 mid_m = vec3(0.0, (cloud_bottom_km + 0.5 * cloud_thickness_km) * 1000.0, 0.0);
	vec3 sun_light = sun_transmittance(mid_m, sun_dir, 4);
	vec3 sky_ambient = zenith_radiance(sun_dir);
	if (ambient_horizon_weight > 0.0) {
		vec2 flat_side = vec2(-sun_dir.z, sun_dir.x);  // horizontal, 90 degrees from the sun
		flat_side = dot(flat_side, flat_side) > 1e-6 ? normalize(flat_side) : vec2(1.0, 0.0);
		vec3 side = vec3(flat_side.x * 0.94, 0.342, flat_side.y * 0.94);
		vec3 side_t;
		vec3 horizon_sky = integrate_scattering(camera_position_m(), normalize(side), BIG, sun_dir, 6, 2, side_t);
		sky_ambient = mix(sky_ambient, horizon_sky, ambient_horizon_weight);
	}
	vec3 ground_bounce = cloud_ground_bounce * ground_albedo * sun_light * max(sun_dir.y, 0.0) / PI;
	vec3 ambient_top = sky_ambient * ambient_strength;
	vec3 ambient_base = (sky_ambient * ambient_bottom + ground_bounce) * ambient_strength;

	float cos_angle = dot(dir, sun_dir);
	// Powder only matters away from the sun (Nubis).
	float powder_amount = powder_strength * clamp(0.5 - 0.5 * cos_angle, 0.0, 1.0);

	// Two-speed march (Nubis): coarse steps through empty air with the cheap
	// density; on a hit, back up one step and walk the cloud with fine steps,
	// returning to coarse ones after a run of empty samples. A uniform step
	// over a 30+ km horizontal span is thicker than the clouds, which made the
	// per-pixel jitter show as grain on every cloud edge.
	//
	// SKY-2 (stage 5): every sample sits on ONE grid of distances shared by
	// all pixels, sample k at t(k) = F * (exp((k + jitter) * fine / F) - 1),
	// so the step is fine_step_km * (1 + t / F): longer far away, where a
	// pixel covers more cloud. Coarse steps are every coarse_stride-th grid
	// point, so neighbouring pixels sample a cloud at the same depths. (The
	// blocky speckle of SKY-2 itself was the mip bug fixed by textureLod.)
	float F = fine_step_falloff_km;
	float k_scale = F / fine_step_km;  // grid index per unit of ln(1 + t / F)
	int stride = max(coarse_stride, 1);
	int k_first = int(ceil(k_scale * log(1.0 + span.x / F) - jitter));
	int k_last = int(floor(k_scale * log(1.0 + span.y / F) - jitter));
	// First coarse grid point at or after the layer entry.
	int k = ((k_first + stride - 1) / stride) * stride;
	vec3 transmittance = vec3(1.0);
	vec3 radiance = vec3(0.0);
	float opacity = 0.0;
	float first_hit = -1.0;
	bool fine = false;
	int empty_run = 0;
	// Next grid point not yet walked finely: a coarse hit never backs up past
	// it, or the march would walk (and add up) the same cloud twice.
	int walked_k = k_first;

	for (int i = 0; i < samples * 4; i++) {
		if (k > k_last) {
			break;
		}
		float t = F * (exp((float(k) + jitter) / k_scale) - 1.0);
		vec3 p = origin + dir * t;
		float h = (length(p - PLANET_CENTER_KM) - PLANET_RADIUS_KM - cloud_bottom_km) / cloud_thickness_km;
		if (!fine) {
			if (near_cloud(p, clamp(h, 0.0, 1.0))) {
				fine = true;
				empty_run = 0;
				k = max(walked_k, k - stride + 1);
			} else {
				k += stride;
			}
			continue;
		}
		float detail_weight = detail_fade_end_km > detail_fade_start_km
				? 1.0 - smoothstep(detail_fade_start_km, detail_fade_end_km, t) : 1.0;
		float density = cloud_density(p, clamp(h, 0.0, 1.0), detail_weight);
		float step_km = fine_step_km * (1.0 + t / F);
		k++;
		if (density <= 0.0) {
			empty_run++;
			if (empty_run >= stride) {
				// Back to coarse steps, on the coarse grid.
				fine = false;
				walked_k = k;
				k = ((k + stride - 1) / stride) * stride;
			}
		} else {
			empty_run = 0;
			if (first_hit < 0.0) {
				first_hit = t;
			}
			float sigma_t = density * cloud_extinction;
			float sigma_s = sigma_t * cloud_albedo;

			float light_depth = sun_optical_depth(p, sun_dir, shadow_samples);
			float powder = mix(1.0, 1.0 - exp(-2.0 * sigma_t * powder_depth_km), powder_amount);
			vec3 sun_term = sun_light * sun_scattering(light_depth, cos_angle) * powder * cloud_sun_gain;
			// Isotropic ambient: phase 1/4PI over a 4PI dome cancels out.
			vec3 ambient = mix(ambient_base, ambient_top, clamp(h, 0.0, 1.0));

			// Energy-conserving step (Hillaire 2016).
			float base_light = mix(1.0 - base_darkness, 1.0, smoothstep(0.0, base_darkness_height, h));
			vec3 source = (sun_term + ambient) * base_light * sigma_s;
			float step_t = exp(-sigma_t * step_km);
			// Aerial perspective per sample: far cloud fades into the sky
			// behind it, and the layer fades out before cloud_max_distance_km
			// so the cut never shows. (It used to be one factor from the
			// first hit for the whole ray: a pixel that clipped a small near
			// wisp came out far brighter and more opaque than its neighbour,
			// SKY-2's speckle and horizontal dashes.)
			float fade = exp(-t / cloud_haze_km)
					* (1.0 - smoothstep(cloud_max_distance_km * 0.7, cloud_max_distance_km, t));
			radiance += fade * transmittance * (source - source * step_t) / sigma_t;
			opacity += fade * transmittance.g * (1.0 - step_t);
			transmittance *= step_t;
			if (transmittance.g < 0.01) {
				break;
			}
		}
	}

	if (first_hit < 0.0) {
		return vec4(0.0);
	}
	return vec4(radiance, opacity);
}

// =============================================================================
// SUN
// =============================================================================

struct Sun {
	vec3 direction;   // toward the sun
	vec3 irradiance;  // colour * energy * sky_exposure (above the atmosphere)
};

Sun get_sun(bool enabled, vec3 direction, vec3 color, float energy) {
	Sun sun;
	if (enabled) {
		sun.direction = normalize(direction);
		sun.irradiance = mix(vec3(1.0), color, light_color_amount) * energy * sky_exposure;
	} else {
		sun.direction = normalize(fallback_sun_direction);
		sun.irradiance = vec3(fallback_sun_energy * sky_exposure);
	}
	return sun;
}

// Disk with linear limb darkening and a one-texel-ish soft edge. The angle
// is taken from the chord length, which keeps precision at tiny angles
// where acos(dot) does not.
float sun_disk(vec3 dir, vec3 sun_dir, float light_size) {
	float radius = max(radians(sun_angular_diameter_deg), light_size) * 0.5;
	float angle = 2.0 * asin(clamp(length(dir - sun_dir) * 0.5, 0.0, 1.0));
	if (angle > radius * 1.05) {
		return 0.0;
	}
	float r = clamp(angle / radius, 0.0, 1.0);
	float mu = sqrt(1.0 - r * r);
	float limb = 1.0 - limb_darkening * (1.0 - mu);
	float edge = 1.0 - smoothstep(0.95, 1.05, angle / radius);
	return limb * edge;
}

// =============================================================================
// STARS
// =============================================================================

float stars(vec3 dir) {
	vec3 cell = floor(dir * stars_density);
	ivec3 c = ivec3(cell) + ivec3(4096);
	vec3 rnd = hash3(uvec3(uint(c.x), uint(c.y), uint(c.z)));
	if (rnd.x < 0.985) {
		return 0.0;
	}
	vec3 star_dir = normalize((cell + 0.25 + 0.5 * rnd) / stars_density);
	float d = length(dir - star_dir) * stars_density;
	float brightness = pow(rnd.y, 8.0) * 4.0 + 0.05;
	return brightness * exp(-d * d * 30.0);
}

// =============================================================================
// COMPOSITE
// =============================================================================

void sky() {
	Sun sun = get_sun(LIGHT0_ENABLED, LIGHT0_DIRECTION, LIGHT0_COLOR, LIGHT0_ENERGY);
	vec3 dir = EYEDIR;

	if (AT_HALF_RES_PASS) {
		// Clouds (and the atmosphere when atmosphere_at_half_res, always in
		// the cubemap), premultiplied; ALPHA = cloud opacity.
		bool include_atmosphere = atmosphere_at_half_res || AT_CUBEMAP_PASS;
		int view_n = AT_CUBEMAP_PASS ? cubemap_view_samples : atmosphere_view_samples;
		int light_n = AT_CUBEMAP_PASS ? cubemap_light_samples : atmosphere_light_samples;
		int cloud_n = AT_CUBEMAP_PASS ? cubemap_clouds_samples : clouds_samples;
		int shadow_n = AT_CUBEMAP_PASS ? cubemap_shadow_sample : shadow_sample;

		if (!AT_CUBEMAP_PASS && dir.y < visible_ground_cutoff) {
			// Hidden by terrain in practice: flat lit ground, no marching.
			COLOR = include_atmosphere
					? ground_albedo * max(sun.direction.y, 0.0) / PI * sun.irradiance
					: vec3(0.0);
			ALPHA = 0.0;
		} else {
			vec3 sky_color = vec3(0.0);
			if (include_atmosphere) {
				vec3 view_t;
				sky_color = atmosphere(dir, sun.direction, view_n, light_n, view_t);
			}
			vec4 clouds = vec4(0.0);
			if (AT_CUBEMAP_PASS || !clouds_full_res) {
				float jitter = 0.5 + (pixel_noise(SCREEN_UV, FRAGCOORD.xy, dir, AT_CUBEMAP_PASS) - 0.5) * jitter_amount;
				clouds = cloud_ray_march(dir, sun.direction, cloud_n, shadow_n, jitter);
			}

			COLOR = (sky_color * (1.0 - clouds.a) + clouds.rgb) * sun.irradiance;
			ALPHA = clouds.a;
		}
	} else if (AT_CUBEMAP_PASS) {
		// Everything already done at half resolution; no sun disk, stars or
		// dither in the ambient / reflection cubemap.
		COLOR = HALF_RES_COLOR.rgb;
	} else {
		vec3 color = HALF_RES_COLOR.rgb;
		float clear = 1.0 - HALF_RES_COLOR.a;
		if (clouds_full_res && dir.y >= visible_ground_cutoff) {
			float jitter = 0.5 + (pixel_noise(SCREEN_UV, FRAGCOORD.xy, dir, false) - 0.5) * jitter_amount;
			vec4 clouds = cloud_ray_march(dir, sun.direction, clouds_samples, shadow_sample, jitter);
			color = color * (1.0 - clouds.a) + clouds.rgb * sun.irradiance;
			clear = 1.0 - clouds.a;
		}

		if (!atmosphere_at_half_res) {
			vec3 view_t;
			color += atmosphere(dir, sun.direction, atmosphere_view_samples, atmosphere_light_samples, view_t)
					* sun.irradiance * clear;
		}

		// Sun disk, dimmed by the air in front of it and hidden by clouds.
		float disk = sun_disk(dir, sun.direction, LIGHT0_SIZE);
		if (disk > 0.0 && clear > 0.0) {
			vec3 view_t = sun_transmittance(camera_position_m(), dir, atmosphere_light_samples);
			vec3 disk_radiance = disk * sun_disk_intensity * sun.irradiance * view_t * clear;
			color += min(disk_radiance, vec3(60000.0));  // stay inside fp16
		}

		// Stars fade in as the sun sets below the horizon.
		if (stars_intensity > 0.0 && sun.direction.y < 0.05 && dir.y > 0.0) {
			float night = 1.0 - smoothstep(-0.1, 0.05, sun.direction.y);
			vec3 star_t = absorb(integrate_optical_depth(camera_position_m(), dir, 2));
			color += stars(dir) * stars_intensity * night * star_t * clear;
		}

		// Relative dither: hides 8-bit banding in the dusk gradients after
		// tonemapping. Triangular-ish (difference of two uniforms).
		vec3 r = hash3(uvec3(floatBitsToUint(SCREEN_UV), 11u));
		color *= 1.0 + (r.x - r.y) * dither_strength;

		COLOR = color;
	}
}
