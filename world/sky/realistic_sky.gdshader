// =============================================================================
// realistic_sky.gdshader: physically based sky with volumetric clouds.
//
// Owner doc: docs/systems/sky.md (structure, update costs, tuning, limits).
//
// This file is the composite only. The maths lives in two includes:
//   world/sky/sky_atmosphere.gdshaderinc  Hillaire 2020 atmosphere (LUTs baked
//       by the SkyAtmosphereLuts node, world/sky/sky_atmosphere_luts.gd).
//       MIT, Copyright (c) 2020 Epic Games, Inc.; notice in that file.
//   world/sky/sky_clouds.gdshaderinc      volumetric cumulus (after Clay John's
//       godot-volumetric-cloud-demo and Hillaire's TileableVolumeNoise). MIT;
//       notices in that file.
// The atmosphere include must come first: the clouds call its atmo_* exports.
//
// Pass structure kept from the GDQuest stylized sky (MIT, Copyright (c)
// 2023-present GDQuest, https://github.com/gdquest-demos/godot-4-stylized-sky):
// the expensive work in the half-res pass, the sun disk composited over
// HALF_RES_COLOR in the full pass. No GDQuest code or art remains.
//
// PASSES
//   half-res (screen and cubemap): atmosphere (sky-view LUT) behind the
//       clouds: COLOR = bg * a + rgb, a = cloud transmittance. The clouds'
//       cubemap branch is the cheap march (cloud_cubemap_* uniforms).
//   full (screen): HALF_RES_COLOR + sun disk (hidden by clouds) + night
//       stars + dither.
//   full (cubemap): HALF_RES_COLOR only (the DirectionalLight gives the sun's
//       specular).
//
// TIME AND POSITION ARE NEVER USED: either forces the radiance cubemap to
// redraw every frame. Cloud motion comes from the `sky_cloud_clock` global
// (screen, every frame) and the `cloud_time` uniform (cubemap, stepped), and
// the LUTs from SkyAtmosphereLuts, all driven by world/sky/sky_driver.gd.
// =============================================================================

shader_type sky;
render_mode use_half_res_pass;

#include "res://world/sky/sky_atmosphere.gdshaderinc"
#include "res://world/sky/sky_clouds.gdshaderinc"

// -----------------------------------------------------------------------------
// EXPOSURE
// -----------------------------------------------------------------------------
group_uniforms exposure;
// Sun irradiance per unit of LIGHT0_ENERGY: the sky's single brightness knob
// (sky + clouds together). Tune against Environment.tonemap_exposure.
uniform float sky_exposure : hint_range(0.0, 20.0, 0.01) = 5.0;
// How much of LIGHT0_COLOR tints the sun above the atmosphere. 0 = white sun
// (the atmosphere alone reddens it, physically right), 1 = full light colour.
uniform float light_color_amount : hint_range(0.0, 1.0, 0.01) = 0.5;
// Used only when no DirectionalLight3D is visible to the sky.
uniform vec3 fallback_sun_direction = vec3(0.0, 0.6, -0.8);
uniform float fallback_sun_energy : hint_range(0.0, 10.0, 0.01) = 0.0;

// -----------------------------------------------------------------------------
// SKY GRADE (SKY-27): art-directed colour on the clear sky, visible pass only
// -----------------------------------------------------------------------------
// Physics alone gives a pale dusk. The grade recolours the atmosphere behind
// the clouds (weighted by cloud transmittance, so clouds keep their own
// lighting) in the screen pass only: the radiance cubemap, hence ambient and
// reflections on the ground, never sees it. It fades with sun elevation, full
// at or below sky_grade_full_deg, zero at or above sky_grade_zero_deg, so a high
// sun is untouched. Tints are hue only (normalised to luminance 1); brightness
// comes from sky_tint_toward_sun and sky_grade_saturation. Neutral by default.
group_uniforms sky_grade;
uniform float sky_grade_amount : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float sky_grade_full_deg : hint_range(-10.0, 45.0, 0.1) = 5.0;
uniform float sky_grade_zero_deg : hint_range(-10.0, 60.0, 0.1) = 20.0;
uniform vec3 sky_zenith_tint = vec3(1.0);
// Horizon hue in the sun's azimuth half, and on the far side.
uniform vec3 sky_horizon_tint = vec3(1.0);
uniform vec3 sky_horizon_tint_away = vec3(1.0);
// Height of the horizon band (radians of elevation, e-folding).
uniform float sky_horizon_tint_width : hint_range(0.01, 1.5, 0.01) = 0.2;
// Extra brightness of the band toward the sun (0 = none).
uniform float sky_tint_toward_sun : hint_range(0.0, 10.0, 0.01) = 0.0;
// Saturation of the graded sky (1 = as rendered).
uniform float sky_grade_saturation : hint_range(0.0, 3.0, 0.01) = 1.0;

// -----------------------------------------------------------------------------
// SUN DISK
// -----------------------------------------------------------------------------
group_uniforms sun;
// Angular diameter in degrees (the real sun is 0.53; 2.0 since SKY-25 so it
// reads as a disc at game resolutions). The larger of this and
// the light's angular distance (LIGHT0_SIZE) is used.
uniform float sun_angular_diameter_deg : hint_range(0.1, 5.0, 0.01) = 2.0;
// Disk radiance as a multiple of the sun's irradiance. 50..500 is plenty to
// saturate and bloom (the physical ~15000 is far past fp16 needs).
uniform float sun_disk_intensity : hint_range(0.0, 5000.0, 1.0) = 200.0;
// Linear limb darkening coefficient u: I(mu) = 1 - u (1 - mu). Sun ~0.6.
uniform float limb_darkening : hint_range(0.0, 1.0, 0.01) = 0.6;
// Aureole (SKY-25): a tight white-hot halo around the disk, visible pass only
// (reflections and ambient keep the bare sky). Radiance as a multiple of the
// sun's irradiance at the disk's edge, falling off as exp(-angle / width)
// outside it; hidden by clouds like the disk. 0 = off. 1+ washes ~10 deg.
uniform float sun_aureole_strength : hint_range(0.0, 50.0, 0.01) = 0.3;
uniform float sun_aureole_width_deg : hint_range(0.1, 20.0, 0.05) = 1.5;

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
// Relative dither against 8-bit banding after tonemapping, visible pass only.
uniform float dither_strength : hint_range(0.0, 0.05, 0.001) = 0.008;
group_uniforms;

// PCG 3D hash (Jarzynski & Olano 2020).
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

// Disk with linear limb darkening and a soft edge. The angle comes from the
// chord length, which keeps precision at tiny angles where acos(dot) does not.
float sun_disk(vec3 dir, vec3 sun_dir, float light_size) {
	float radius = max(radians(sun_angular_diameter_deg), light_size) * 0.5;
	float angle = 2.0 * asin(clamp(length(dir - sun_dir) * 0.5, 0.0, 1.0));
	if (angle > radius * 1.05) {
		return 0.0;
	}
	float r = clamp(angle / radius, 0.0, 1.0);
	float limb = 1.0 - limb_darkening * (1.0 - sqrt(1.0 - r * r));
	return limb * (1.0 - smoothstep(0.95, 1.05, angle / radius));
}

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

vec3 grade_hue(vec3 c) {
	return c / max(dot(c, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
}

// The graded clear sky minus the plain one (added under the clouds' clear).
vec3 sky_grade_delta(vec3 bg, vec3 dir, vec3 sun_dir, float amount) {
	float h = exp(-max(dir.y, 0.0) / sky_horizon_tint_width);
	vec2 dxz = dir.xz;
	vec2 sxz = sun_dir.xz;
	float s = (length(dxz) > 1e-4 && length(sxz) > 1e-4)
			? dot(normalize(dxz), normalize(sxz)) * 0.5 + 0.5 : 0.5;
	vec3 band = mix(grade_hue(sky_horizon_tint_away), grade_hue(sky_horizon_tint), s);
	vec3 tint = mix(grade_hue(sky_zenith_tint), band, h) * (1.0 + sky_tint_toward_sun * s * s * h);
	vec3 g = bg * tint;
	float l = dot(g, vec3(0.2126, 0.7152, 0.0722));
	g = max(mix(vec3(l), g, sky_grade_saturation), vec3(0.0));
	return (g - bg) * amount;
}

void sky() {
	vec3 sun_dir = LIGHT0_ENABLED ? normalize(LIGHT0_DIRECTION) : normalize(fallback_sun_direction);
	vec3 sun_irr = LIGHT0_ENABLED
			? mix(vec3(1.0), LIGHT0_COLOR, light_color_amount) * LIGHT0_ENERGY * sky_exposure
			: vec3(fallback_sun_energy * sky_exposure);
	vec3 dir = EYEDIR;

	if (AT_HALF_RES_PASS) {
		vec3 bg = atmo_sky(dir, sun_dir) * sun_irr;
		// Smooth clock on screen, stepped clock in the cubemap (see the
		// sky_cloud_clock comment in sky_clouds.gdshaderinc).
		float clock = AT_CUBEMAP_PASS ? cloud_time : sky_cloud_clock;
		vec4 c = clouds_render(vec3(0.0, atmo_camera_altitude_m, 0.0), dir, sun_dir, sun_irr,
				SCREEN_UV, clock);
		COLOR = bg * c.a + c.rgb;
		ALPHA = 1.0 - c.a;
	} else if (AT_CUBEMAP_PASS) {
		COLOR = HALF_RES_COLOR.rgb;
	} else {
		vec3 color = HALF_RES_COLOR.rgb;
		float clear = 1.0 - HALF_RES_COLOR.a;
		if (clear > 0.0) {
			float amount = sky_grade_amount * (1.0 - smoothstep(radians(sky_grade_full_deg),
					radians(sky_grade_zero_deg), asin(clamp(sun_dir.y, -1.0, 1.0))));
			if (amount > 0.0) {
				color += sky_grade_delta(atmo_sky(dir, sun_dir) * sun_irr, dir, sun_dir, amount) * clear;
			}
			float disk = sun_disk(dir, sun_dir, LIGHT0_SIZE);
			if (disk > 0.0) {
				vec3 t = atmo_sun_transmittance(atmo_camera_altitude_m, dir);
				color += min(disk * sun_disk_intensity * sun_irr * t * clear, vec3(60000.0));
			}
			if (sun_aureole_strength > 0.0) {
				float radius = max(radians(sun_angular_diameter_deg), LIGHT0_SIZE) * 0.5;
				float angle = 2.0 * asin(clamp(length(dir - sun_dir) * 0.5, 0.0, 1.0));
				float halo = exp(-max(angle - radius, 0.0) / radians(sun_aureole_width_deg));
				if (halo > 1e-4) {
					vec3 t = atmo_sun_transmittance(atmo_camera_altitude_m, dir);
					color += sun_aureole_strength * halo * sun_irr * t * clear;
				}
			}
			if (stars_intensity > 0.0 && sun_dir.y < 0.05 && dir.y > 0.0) {
				float night = 1.0 - smoothstep(-0.1, 0.05, sun_dir.y);
				vec3 t = atmo_sun_transmittance(atmo_camera_altitude_m, dir);
				color += stars(dir) * stars_intensity * night * t * clear;
			}
		}
		// Relative dither: hides 8-bit banding in dusk gradients after
		// tonemapping (difference of two uniforms, triangular-ish).
		vec3 r = hash3(uvec3(floatBitsToUint(SCREEN_UV), 11u));
		color *= 1.0 + (r.x - r.y) * dither_strength;
		COLOR = color;
	}
}
