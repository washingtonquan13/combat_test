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
//       stars + dither; with sky_tod 1 also the moon disc, and the stars turn
//       about the pole.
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
#include "res://world/sky/sky_paint.gdshaderinc"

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
// Extra brightness of the band toward the sun (0 = none; below 0 dims it,
// for deep twilight, where the sky's sun is held at the rig's
// sky_sun_min_deg and its glow would stay as bright as at that elevation).
uniform float sky_tint_toward_sun : hint_range(-1.0, 10.0, 0.01) = 0.0;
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
// How far the disc's rim melts into the glare, in disc radii (0 = a crisp rim).
uniform float sun_edge_softness : hint_range(0.0, 1.0, 0.01) = 0.0;
// Wide glare over the aureole, same units; cloud in front takes it down.
uniform float sun_glare_strength : hint_range(0.0, 10.0, 0.001) = 0.0;
uniform float sun_glare_width_deg : hint_range(0.5, 60.0, 0.1) = 9.0;

// -----------------------------------------------------------------------------
// STARS (visible pass only, only while the sun is below the horizon)
// -----------------------------------------------------------------------------
group_uniforms stars;
// 0 = off. 0.5..3 for a night sky.
uniform float stars_intensity : hint_range(0.0, 10.0, 0.01) = 0.0;
// Grid cells per unit direction; more = more, smaller stars. 100..400.
uniform float stars_density : hint_range(20.0, 800.0, 1.0) = 220.0;
// sky_tod 1 only: stars fade out as the sky behind them brightens, gone at
// this luminance (linear, before exposure). Replaces the sun-height gate.
// The Milky Way's brightness, times stars_intensity (sky_tod 1).
uniform float stars_milky_way : hint_range(0.0, 1.0, 0.001) = 0.1;
uniform float stars_fade_luminance : hint_range(0.001, 5.0, 0.001) = 0.3;
// sky_tod 1 only: the axis the star field turns about (Celestial.DEFAULT_POLE).
uniform vec3 sky_star_pole = vec3(0.3281443898, 0.7306294003, -0.5987503127);

// -----------------------------------------------------------------------------
// TIME OF DAY (SKY day/night, docs/systems/sky.md "Day/night paths and moods")
// -----------------------------------------------------------------------------
// 0 = the sky follows LIGHT0 (every scene and tool before the day/night rig;
// the code path is unchanged). 1 = the rig drives it: the visible passes read
// the sky_sun_dir / sky_moon_dir / sky_star_angle globals (smooth, never
// redraw the radiance cubemap), the cubemap pass the stepped sky_tod_body_*
// uniforms below, and the moon disc and turning stars are drawn.
group_uniforms time_of_day;
uniform int sky_tod : hint_range(0, 1) = 0;
// The sun as the sky's body, as LIGHT0 would give it: direction toward it
// (cubemap pass only; the LUT bake must use the same one), colour and energy
// (both passes; mixed with light_color_amount and scaled by sky_exposure
// exactly like LIGHT0_COLOR / LIGHT0_ENERGY).
uniform vec3 sky_tod_body_dir = vec3(-0.695772, 0.615662, 0.369949);
// sRGB like DirectionalLight3D.light_color (source_color makes it linear, as
// the engine does for LIGHT0_COLOR).
uniform vec3 sky_tod_body_color : source_color = vec3(1.0, 0.93, 0.8);
uniform float sky_tod_body_energy : hint_range(0.0, 10.0, 0.001) = 2.3;
// The cubemap pass (the sky's light on the scene) scales the sun's
// irradiance by this on top (SkyMood.sun_light_stops); 1 = the seen sky's.
uniform float sky_tod_body_light_scale = 1.0;
// The moon as the sky's body, the same three, and its weight: 0 = the sun
// lights the sky alone (the day path, unchanged), 1 = the moon alone (no sun
// disc); between, both are drawn (atmosphere and clouds) and mixed, so the
// hand-over has no pop. The moon's direction needs its own sky-view bake
// (atmo_skyview_lut_2).
uniform vec3 sky_tod_moon_body_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 sky_tod_moon_body_color : source_color = vec3(0.62, 0.74, 1.0);
uniform float sky_tod_moon_body_energy : hint_range(0.0, 10.0, 0.001) = 0.0;
uniform float sky_tod_moon_weight : hint_range(0.0, 1.0, 0.001) = 0.0;
// The moon's light on the clouds relative to its light on the air: full
// moonlit cloud reads as day cumulus on a night sky.
uniform float sky_tod_moon_cloud_scale : hint_range(0.0, 2.0, 0.01) = 1.0;
// The visible passes light the sky from the sun / moon raised to at least
// these elevations (the rig's sky_sun_min_deg and
// moon_light_min_elevation_deg; the cubemap's sky_tod_body_dir comes raised
// already). -90 = as they are.
uniform float sky_tod_sun_min_deg : hint_range(-90.0, 90.0, 0.1) = -90.0;
uniform float sky_tod_moon_min_deg : hint_range(-90.0, 90.0, 0.1) = -90.0;
global uniform vec3 sky_sun_dir;
global uniform vec3 sky_moon_dir;
global uniform float sky_star_angle;

// -----------------------------------------------------------------------------
// MOON DISC (sky_tod 1, visible pass only)
// -----------------------------------------------------------------------------
group_uniforms moon;
// GameClock.moon_phase(): 0 = new, 0.25 = first quarter, 0.5 = full.
uniform float sky_moon_phase : hint_range(0.0, 1.0, 0.001) = 0.5;
// Angular diameter in degrees (real 0.52; game-sized, so its face reads).
uniform float moon_angular_diameter_deg : hint_range(0.1, 6.0, 0.01) = 3.6;
// Radiance of the full moon's lit face, in light-energy units (times
// sky_exposure, like the sun). 0 = no moon.
uniform float moon_disc_intensity : hint_range(0.0, 50.0, 0.01) = 0.09;
// Contrast of the dark seas (power on the albedo map about its mean).
uniform float moon_contrast : hint_range(0.5, 4.0, 0.01) = 2.6;
// How much of the night sky's own glow the disc hides, so the seas stay dark
// (a real moon hides none: the air's light lies in front of it).
uniform float moon_sky_mask : hint_range(0.0, 1.0, 0.01) = 0.55;
uniform vec3 moon_color = vec3(1.0, 0.96, 0.9);
// Faint blue floor on the unlit part (earthshine), fraction of the lit face.
uniform float moon_earthshine : hint_range(0.0, 0.2, 0.001) = 0.0;
// Albedo: NASA SVS CGI Moon Kit LROC colour map (equirectangular, 0 deg
// longitude at the centre; public domain), its near side facing the viewer.
uniform sampler2D moon_albedo_map : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
// Scales the map so the near side's mean equals the old noise maria's (the
// map's near-side mean linear luminance is 0.396; 0.82 / 0.396).
uniform float moon_albedo_scale : hint_range(0.0, 4.0, 0.01) = 2.07;
// Steps of the moon disc's own cloud transmittance march (0 = use the
// half-res composite's clearance, which is faded by aerial perspective and
// half-res; see clouds_transmittance()).
uniform int moon_cloud_steps : hint_range(0, 48) = 16;
// Aureole: forward scatter by haze around the moon, like the sun's, as a
// fraction of the lit face's radiance; fades with the lit share and the
// clouds in front.
uniform float moon_aureole_strength : hint_range(0.0, 1.0, 0.001) = 0.035;
uniform float moon_aureole_width_deg : hint_range(0.1, 20.0, 0.1) = 2.5;
// The clouds' moonlight is sky_tod_moon_cloud_scale away from the moon and
// rises to 1 inside this forward-scatter cone (exp falloff, degrees).
uniform float moon_cloud_lobe_deg : hint_range(0.0, 60.0, 0.1) = 10.0;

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
	float inner = 0.95 - sun_edge_softness;
	float outer = 1.05 + 0.5 * sun_edge_softness;
	if (angle > radius * outer) {
		return 0.0;
	}
	float r = clamp(angle / radius, 0.0, 1.0);
	float limb = 1.0 - limb_darkening * (1.0 - sqrt(1.0 - r * r));
	return limb * (1.0 - smoothstep(inner, outer, angle / radius));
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

float sky_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	uvec3 u = uvec3(ivec3(i) + ivec3(4096));
	float a = mix(hash3(u).x, hash3(u + uvec3(1u, 0u, 0u)).x, f.x);
	float b = mix(hash3(u + uvec3(0u, 1u, 0u)).x, hash3(u + uvec3(1u, 1u, 0u)).x, f.x);
	float c = mix(hash3(u + uvec3(0u, 0u, 1u)).x, hash3(u + uvec3(1u, 0u, 1u)).x, f.x);
	float d = mix(hash3(u + uvec3(0u, 1u, 1u)).x, hash3(u + uvec3(1u, 1u, 1u)).x, f.x);
	return mix(mix(a, b, f.y), mix(c, d, f.y), f.z);
}

// One star at most per cell of a grid on the cube's faces, kept clear of the
// cell's edges so none is cut. share = how many cells hold one, sigma = the
// point's angular size (radians).
vec3 star_layer(vec3 dir, float cells, float share, float sigma, float power, float flicker, uint seed) {
	vec3 a = abs(dir);
	uint face;
	vec3 q;
	if (a.x >= a.y && a.x >= a.z) {
		face = dir.x > 0.0 ? 0u : 1u;
		q = vec3(dir.y, dir.z, dir.x);
	} else if (a.y >= a.z) {
		face = dir.y > 0.0 ? 2u : 3u;
		q = vec3(dir.x, dir.z, dir.y);
	} else {
		face = dir.z > 0.0 ? 4u : 5u;
		q = vec3(dir.x, dir.y, dir.z);
	}
	vec2 g = (q.xy / abs(q.z) * 0.5 + 0.5) * cells;
	vec2 cell = clamp(floor(g), vec2(0.0), vec2(cells - 1.0));
	uvec3 id = uvec3(uvec2(cell), face + seed * 8u);
	vec3 r = hash3(id);
	if (r.x > share) {
		return vec3(0.0);
	}
	vec3 r2 = hash3(id + uvec3(0u, 0u, 4096u));
	vec2 at = ((cell + 0.2 + 0.6 * r.yz) / cells * 2.0 - 1.0);
	vec3 s = normalize(vec3(at, sign(q.z)));
	vec3 d = normalize(q) - s;
	// Few bright, many faint; the bright ones look a little bigger.
	float mag = pow(r2.x, power);
	float size = sigma * (1.0 + 0.9 * mag);
	float point = exp(-dot(d, d) / (2.0 * size * size));
	// Orange through white to blue, mostly near white.
	float temp = r2.y * 2.0 - 1.0;
	temp *= abs(temp);
	vec3 tint = temp < 0.0 ? mix(vec3(1.0), vec3(1.0, 0.62, 0.36), -temp)
			: mix(vec3(1.0), vec3(0.58, 0.74, 1.0), temp);
	float wink = 1.0 + flicker * sin(sky_cloud_clock * (0.5 + 0.9 * r2.z) + 40.0 * r.y);
	return tint * point * (0.06 + mag) * wink;
}

// The night sky of sky_tod 1, in the stars' own frame. low = 1 near the
// horizon, where the air makes them twinkle most.
vec3 star_field(vec3 dir, float px_angle, float low) {
	float sigma = max(px_angle * 0.5, 0.0004);
	// The band: a great circle, broken up by cloud-like noise with a dark
	// rift along it, brightest toward one end.
	const vec3 POLE = vec3(0.52, 0.36, 0.775);
	const vec3 CORE = vec3(0.83, -0.4, -0.389);
	float lat = dot(dir, POLE);
	float core = 0.5 + 0.5 * dot(dir, CORE);
	float band = exp(-lat * lat / mix(0.018, 0.045, core));
	float flicker = mix(0.12, 0.45, low);
	vec3 sum = star_layer(dir, 16.0, 0.22, sigma * 1.15, 5.0, flicker, 1u) * 5.0;
	sum += star_layer(dir, 56.0, mix(0.16, 0.4, band), sigma, 5.0, flicker, 2u) * 0.9;
	sum += star_layer(dir, 130.0, mix(0.1, 0.5, band), sigma * 0.85, 2.0, 0.0, 3u) * 0.22;
	if (band > 0.01 && stars_milky_way > 0.0) {
		float n = 0.0;
		float amp = 0.5;
		vec3 p = dir * 4.0;
		for (int i = 0; i < 5; i++) {
			n += amp * sky_noise(p);
			p = p * 2.1 + vec3(7.3, 1.7, 4.1);
			amp *= 0.5;
		}
		float rift = exp(-pow((lat + 0.05 * (n - 0.5)) / 0.045, 2.0)) * smoothstep(0.38, 0.6, n);
		float glow = band * mix(0.35, 1.0, core * core) * smoothstep(0.2, 0.75, n) * (1.0 - 0.75 * rift);
		sum += mix(vec3(0.62, 0.74, 1.0), vec3(1.0, 0.86, 0.72), core * core * band) * glow * stars_milky_way;
	}
	return sum;
}

// A body's light spread by the cloud in front of it: nothing in clear sky,
// widest and strongest through thin cloud, gone behind thick.
float cloud_glow(float through, float angle, float radius) {
	float off = max(angle - radius, 0.0);
	return sqrt(through) * (1.0 - through)
			* (0.7 * exp(-off / radians(1.6)) + 0.3 * exp(-off / radians(6.0)));
}

// v rotated by angle (radians, right-hand) about the unit axis k (Rodrigues).
vec3 rotate_about(vec3 v, vec3 k, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return v * c + cross(k, v) * s + k * dot(k, v) * (1.0 - c);
}

// Moon disc radiance (rgb, before moon_disc_intensity, exposure,
// transmittance and clouds) and coverage (a, for masking the stars). A sphere
// lit from a direction set by the phase alone: the phase angle comes from
// sky_moon_phase, only the side the light falls from comes from the sun (its
// direction projected onto the disc), because Celestial compresses the
// moon's track and the true sun-moon angle no longer matches the phase.
vec4 moon_disc(vec3 dir, vec3 m, vec3 sun_dir, float px_angle) {
	float radius = radians(moon_angular_diameter_deg) * 0.5;
	float angle = 2.0 * asin(clamp(length(dir - m) * 0.5, 0.0, 1.0));
	if (angle > radius * 1.05) {
		return vec4(0.0);
	}
	// Disc frame: e right, f up (world up projected), q in disc radii.
	vec3 up = abs(m.y) < 0.999 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
	vec3 e = normalize(cross(m, up));
	vec3 f = cross(e, m);
	vec2 q = vec2(dot(dir, e), dot(dir, f)) / sin(radius);
	float nz = sqrt(max(1.0 - dot(q, q), 0.0));
	vec3 n = e * q.x + f * q.y - m * nz;
	// Toward the sun from the moon: +m at new (far side lit), -m at full.
	vec3 s = sun_dir - m * dot(sun_dir, m);
	s = dot(s, s) > 1e-8 ? normalize(s) : f;
	float ph = 6.2831853 * sky_moon_phase;
	vec3 l = m * cos(ph) + s * abs(sin(ph));
	// Soft terminator, biased by the phase so the limb (n.l = 0 at both new
	// and full) is dark at new and lit at full, with no rim either way.
	float lit = smoothstep(-0.05, 0.05, dot(n, l) - 0.06 * cos(ph));
	// Lit share of the disc (Celestial.moon_lit_fraction): crescents read
	// dimmer per area than the full moon (its opposition surge).
	float k = 0.5 - 0.5 * cos(ph);
	vec3 face = moon_color * mix(0.55, 1.0, k) * (0.8 + 0.2 * nz);
	vec3 earthshine = vec3(0.55, 0.7, 1.0) * moon_earthshine;
	// Albedo map: the near side (0 deg longitude) faces the viewer, lunar
	// north toward f (up), east toward e (right), as seen from the northern
	// hemisphere. Mip from the pixel's angular size (px_angle, radians;
	// the cone test is not uniform control flow, so no implicit
	// derivatives): the map's texels per lunar radian at the disc centre.
	vec2 qc = q / max(length(q), 1.0);
	float lon = atan(qc.x, max(nz, 1e-4));
	float lat = asin(clamp(qc.y, -1.0, 1.0));
	vec2 uv = vec2(0.5 + lon * 0.15915494, 0.5 - lat * 0.31830989);
	float texels = px_angle / sin(radius) * float(textureSize(moon_albedo_map, 0).x) * 0.15915494;
	vec3 albedo = textureLod(moon_albedo_map, uv, log2(max(texels, 1.0))).rgb * moon_albedo_scale;
	albedo = 0.82 * pow(albedo / 0.82, vec3(moon_contrast));
	float cover = 1.0 - smoothstep(0.95, 1.05, angle / radius);
	// The unlit side covers nothing: it takes the sky's own colour, as the
	// air in front of it glows like the air beside it.
	return vec4(mix(earthshine, face, lit) * albedo * cover, cover * lit);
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

// d (unit) raised to at least min_deg of elevation, keeping its azimuth.
vec3 at_least_deg(vec3 d, float min_deg) {
	float s = sin(radians(min_deg));
	if (d.y >= s) {
		return d;
	}
	vec2 h = dot(d.xz, d.xz) < 1e-8 ? vec2(0.0, -1.0) : normalize(d.xz);
	float c = cos(radians(min_deg));
	return vec3(h.x * c, s, h.y * c);
}

void sky() {
	vec3 sun_dir;
	vec3 sun_irr;
	vec3 moon_dir = vec3(0.0, 1.0, 0.0);
	vec3 moon_irr = vec3(0.0);
	float mw = 0.0;
	if (sky_tod == 0) {
		sun_dir = LIGHT0_ENABLED ? normalize(LIGHT0_DIRECTION) : normalize(fallback_sun_direction);
		sun_irr = LIGHT0_ENABLED
				? mix(vec3(1.0), LIGHT0_COLOR, light_color_amount) * LIGHT0_ENERGY * sky_exposure
				: vec3(fallback_sun_energy * sky_exposure);
	} else {
		sun_dir = normalize(AT_CUBEMAP_PASS ? sky_tod_body_dir
				: at_least_deg(normalize(sky_sun_dir), sky_tod_sun_min_deg));
		sun_irr = mix(vec3(1.0), sky_tod_body_color, light_color_amount) * sky_tod_body_energy * sky_exposure;
		if (AT_CUBEMAP_PASS) {
			sun_irr *= sky_tod_body_light_scale;
		}
		mw = sky_tod_moon_weight;
		if (mw > 0.0) {
			moon_dir = normalize(AT_CUBEMAP_PASS ? sky_tod_moon_body_dir
					: at_least_deg(normalize(sky_moon_dir), sky_tod_moon_min_deg));
			moon_irr = mix(vec3(1.0), sky_tod_moon_body_color, light_color_amount)
					* sky_tod_moon_body_energy * sky_exposure;
		}
	}
	// The light's angular size: none in tod 1 (the rig's light is LIGHT_ONLY).
	float light_size = sky_tod == 0 ? LIGHT0_SIZE : 0.0;
	bool draw_sun = mw < 1.0;
	vec3 dir = EYEDIR;

	if (AT_HALF_RES_PASS) {
		// Smooth clock on screen, stepped clock in the cubemap (see the
		// sky_cloud_clock comment in sky_clouds.gdshaderinc).
		float clock = AT_CUBEMAP_PASS ? cloud_time : sky_cloud_clock;
		vec3 eye = vec3(0.0, atmo_camera_altitude_m, 0.0);
		vec3 bg = vec3(0.0);
		vec4 c = vec4(0.0, 0.0, 0.0, 1.0);
		// The clouds' moonlight: sky_tod_moon_cloud_scale overall, full in
		// the forward-scatter cone around the moon (thin cloud in front of
		// it glows, as it does around the sun).
		float moon_cloud = sky_tod_moon_cloud_scale;
		// Screen only (the cubemap's ambient keeps the plain scale), centred
		// on the moon as seen, not the raised light direction.
		if (mw > 0.0 && moon_cloud_lobe_deg > 0.0 && !AT_CUBEMAP_PASS) {
			float a = 2.0 * asin(clamp(length(dir - normalize(sky_moon_dir)) * 0.5, 0.0, 1.0));
			moon_cloud = mix(moon_cloud, 1.0, exp(-a / radians(moon_cloud_lobe_deg)));
		}
		if (mw > 0.0 && mw < 1.0) {
			// Cross-fade: both bodies. The clouds' density march is shared
			// (one march lit by both); the atmosphere is one sky-view LUT
			// read per body, nothing to share.
			bg = mix(atmo_sky(dir, sun_dir) * sun_irr, atmo_sky(dir, moon_dir) * moon_irr, mw);
			c = clouds_render_two(eye, dir, sun_dir, sun_irr,
					moon_dir, moon_irr * moon_cloud, mw, SCREEN_UV, clock);
		} else if (mw < 1.0) {
			bg = atmo_sky(dir, sun_dir) * sun_irr;
			c = clouds_render(eye, dir, sun_dir, sun_irr, SCREEN_UV, clock);
		} else {
			vec4 cm = clouds_render(eye, dir, moon_dir, moon_irr * moon_cloud, SCREEN_UV, clock);
			bg = mix(bg, atmo_sky(dir, moon_dir) * moon_irr, mw);
			c = vec4(mix(c.rgb, cm.rgb, mw), cm.a);
		}
		// Painted layers: behind the 3D clouds, in front of the sun and stars.
		if (paint_amount > 0.0) {
			float lod = AT_CUBEMAP_PASS ? 3.0 : 0.5;
			vec4 p = vec4(0.0, 0.0, 0.0, 1.0);
			if (mw < 1.0) {
				p = paint_clouds(dir, sun_dir, sun_irr, clock, lod);
			}
			if (mw > 0.0) {
				vec4 pm = paint_clouds(dir, moon_dir, moon_irr * moon_cloud, clock, lod);
				p = vec4(mix(p.rgb, pm.rgb, mw), pm.a);
			}
			bg = paint_air(bg, dir) * p.a + p.rgb;
			c.rgb += bg * c.a;
			c.a *= p.a;
			bg = vec3(0.0);
		}
		COLOR = bg * c.a + c.rgb;
		ALPHA = 1.0 - c.a;
	} else if (AT_CUBEMAP_PASS) {
		COLOR = HALF_RES_COLOR.rgb;
	} else {
		vec3 color = HALF_RES_COLOR.rgb;
		float clear = 1.0 - HALF_RES_COLOR.a;
		// One pixel's angular size (radians), here in uniform control flow.
		float px_angle = length(fwidth(dir));
		if (clear > 0.0) {
			// The grade follows the real sun even while the moon lights the
			// sky, so the afterglow's warm side stays where the sun set.
			vec3 grade_sun = sky_tod == 0 ? sun_dir : normalize(sky_sun_dir);
			float amount = sky_grade_amount * (1.0 - smoothstep(radians(sky_grade_full_deg),
					radians(sky_grade_zero_deg), asin(clamp(grade_sun.y, -1.0, 1.0))));
			if (amount > 0.0) {
				vec3 base = mw < 1.0 ? atmo_sky(dir, sun_dir) * sun_irr : vec3(0.0);
				if (mw > 0.0) {
					base = mix(base, atmo_sky(dir, moon_dir) * moon_irr, mw);
				}
				color += sky_grade_delta(base, dir, grade_sun, amount) * clear;
			}
			// Painted cloud in front of this pixel, at full resolution.
			float painted = paint_transmittance(dir, sky_cloud_clock);
			float sun_clear = min(clear, painted);
			float disk = draw_sun ? sun_disk(dir, sun_dir, light_size) : 0.0;
			if (disk > 0.0) {
				vec3 t = atmo_sun_transmittance(atmo_camera_altitude_m, dir);
				// Cloud takes the disc down faster than the sky round it, so
				// it goes from a glare to a pale coin to nothing.
				color += min(disk * sun_disk_intensity * sun_irr * t * sun_clear
						* mix(1.0, painted * painted, paint_amount) * (1.0 - mw), vec3(60000.0));
			}
			if (sun_aureole_strength > 0.0 && draw_sun) {
				float radius = max(radians(sun_angular_diameter_deg), light_size) * 0.5;
				float angle = 2.0 * asin(clamp(length(dir - sun_dir) * 0.5, 0.0, 1.0));
				float halo = exp(-max(angle - radius, 0.0) / radians(sun_aureole_width_deg));
				if (halo > 1e-4) {
					vec3 t = atmo_sun_transmittance(atmo_camera_altitude_m, dir);
					color += sun_aureole_strength * halo * sun_irr * t * sun_clear * (1.0 - mw);
				}
				if (sun_glare_strength > 0.0) {
					float glare = exp(-max(angle - radius, 0.0) / radians(sun_glare_width_deg));
					color += sun_glare_strength * glare * sun_irr * sun_clear * (1.0 - mw)
							* atmo_sun_transmittance(atmo_camera_altitude_m, sun_dir);
				}
				if (painted < 1.0 && angle < 0.6) {
					color += paint_glow * cloud_glow(painted, angle, radius) * sun_irr
							* atmo_sun_transmittance(atmo_camera_altitude_m, sun_dir) * (1.0 - mw);
				}
			}
			if (sky_tod == 0) {
				if (stars_intensity > 0.0 && sun_dir.y < 0.05 && dir.y > 0.0) {
					float night = 1.0 - smoothstep(-0.1, 0.05, sun_dir.y);
					vec3 t = atmo_sun_transmittance(atmo_camera_altitude_m, dir);
					color += stars(dir) * stars_intensity * night * t * clear;
				}
			} else {
				// Moon and stars. Both fade by the same transmittance and
				// cloud clearance as the sun disk.
				// The work runs only where it shows (a cone test for the
				// moon, the star hash's 1.5% hit rate), so the whole-screen
				// cost is a dot, a rotation and a hash.
				float sky_lum = dot(color, vec3(0.2126, 0.7152, 0.0722));
				vec3 m = normalize(sky_moon_dir);
				float moon_cover = 0.0;
				if (moon_disc_intensity > 0.0
						&& dot(dir, m) > cos(radians(moon_angular_diameter_deg) * 0.53)) {
					vec4 moon = moon_disc(dir, m, normalize(sky_sun_dir), px_angle);
					vec3 t = atmo_sun_transmittance(atmo_camera_altitude_m, dir);
					// The disc's own cloud transmittance at full resolution:
					// the composite's clearance is half-res and never below
					// ~5% (its opacity carries the clouds' haze fade), which
					// left a bright blocky disc behind thick cloud.
					float moon_t = moon_cloud_steps > 0
							? clouds_transmittance(vec3(0.0, atmo_camera_altitude_m, 0.0), dir,
									sky_cloud_clock, moon_cloud_steps)
							: -1.0;
					moon_t = moon_t < 0.0 ? clear : moon_t * painted;
					color *= 1.0 - moon_sky_mask * moon.a * moon_t * painted * painted * mw;
					color += moon.rgb * moon_disc_intensity * sky_exposure * t * moon_t;
					moon_cover = moon.a;
				}
				// Only while the moon lights the sky (mw): by day it would be
				// lost in the sky's own glow.
				if (moon_aureole_strength > 0.0 && moon_disc_intensity > 0.0 && mw > 0.0) {
					float radius = radians(moon_angular_diameter_deg) * 0.5;
					float angle = 2.0 * asin(clamp(length(dir - m) * 0.5, 0.0, 1.0));
					float halo = exp(-max(angle - radius, 0.0) / radians(moon_aureole_width_deg));
					if (halo > 1e-3) {
						// Lit share of the disc (Celestial.moon_lit_fraction).
						float lit = 0.5 - 0.5 * cos(6.2831853 * sky_moon_phase);
						vec3 t = atmo_sun_transmittance(atmo_camera_altitude_m, dir);
						color += moon_aureole_strength * halo * lit * moon_color
								* moon_disc_intensity * sky_exposure * t * clear * mw;
					}
					if (painted < 1.0 && angle < 0.6) {
						float lit = 0.5 - 0.5 * cos(6.2831853 * sky_moon_phase);
						color += paint_moon_glow * cloud_glow(painted, angle, radius) * lit * moon_color
								* (1.0 - 0.25 * moon_cover * painted * painted)
								* moon_disc_intensity * sky_exposure * mw
								* atmo_sun_transmittance(atmo_camera_altitude_m, m);
					}
				}
				if (stars_intensity > 0.0 && dir.y > 0.0) {
					// Stars also go out fast behind thin cloud: a night cloud
					// is too dark to hide a point light by its own glow.
					float fade = clamp(1.0 - sky_lum / stars_fade_luminance, 0.0, 1.0);
					// None close to the moon, whose glare would drown them.
					float off = length(dir - m) / radians(moon_angular_diameter_deg);
					fade *= mix(1.0, smoothstep(0.8, 3.0, off), mw);
					fade *= fade * (1.0 - moon_cover) * smoothstep(0.3, 1.0, min(clear, painted));
					if (fade > 0.0) {
						// The field turns by sky_star_angle, so look up the
						// direction turned back by it.
						vec3 s = star_field(rotate_about(dir, normalize(sky_star_pole), -sky_star_angle),
								px_angle, 1.0 - smoothstep(0.1, 0.6, dir.y));
						vec3 t = atmo_sun_transmittance(atmo_camera_altitude_m, dir);
						color += s * stars_intensity * fade * t * min(clear, painted);
					}
				}
			}
		}
		// Relative dither: hides 8-bit banding in dusk gradients after
		// tonemapping (difference of two uniforms, triangular-ish).
		vec3 r = hash3(uvec3(floatBitsToUint(SCREEN_UV), 11u));
		color *= 1.0 + (r.x - r.y) * dither_strength;
		COLOR = color;
	}
}
