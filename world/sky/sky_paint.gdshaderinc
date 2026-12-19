// =============================================================================
// sky_paint.gdshaderinc: authored ("painted") cloud layers for realistic_sky.
//
// Owner doc: docs/systems/sky.md. Include after sky_atmosphere.gdshaderinc.
// The clouds are flat sheets the wind carries over the viewer
// (sky_wind.gdshaderinc): streaks high up, a thick low deck, torn scraps under
// it. They hold cloud THICKNESS only, never colour or light, so the sun and
// moon light them live at any hour. They sit between the air and the sun and
// moon, and move by the cloud clock, never TIME.
// =============================================================================

group_uniforms painted_sky;
// Seconds, set by SkyDriver. Each change re-renders the radiance cubemap: step
// it coarsely. Read only by the cubemap pass; the visible sky reads
// sky_cloud_clock below.
uniform float cloud_time = 0.0;
// The same clock, set every frame by SkyDriver (project shader global). A
// non-texture global lives in a shared buffer and never marks the sky dirty
// (MaterialStorage::global_shader_parameter_set), so the visible sky moves
// smoothly while the radiance cubemap still redraws only per cloud_time step.
global uniform float sky_cloud_clock;
// 0 = off (clear sky, no texture read).
uniform float paint_amount : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float paint_sun : hint_range(0.0, 4.0, 0.01) = 1.0;
uniform float paint_ambient : hint_range(0.0, 4.0, 0.01) = 1.0;
// 0 = grey cloud shade, 1 = as blue as the air.
uniform float paint_ambient_saturation : hint_range(0.0, 1.0, 0.01) = 0.5;
// The thick parts' self shade, per unit of depth toward the sun.
uniform float paint_shade : hint_range(0.0, 2.0, 0.01) = 0.35;
// Clouds dissolve into the air below about this elevation.
uniform float paint_haze_deg : hint_range(0.1, 30.0, 0.1) = 3.0;
// Pale veil on the clear sky near the horizon, its height and its hue.
uniform float paint_veil : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float paint_veil_deg : hint_range(1.0, 90.0, 0.5) = 20.0;
uniform vec3 paint_veil_tint = vec3(1.0);
// Glow of the sun / the moon spread by the painted cloud in front of it
// (the sun's in sun light, the moon's as a share of its lit face).
uniform float paint_glow : hint_range(0.0, 10.0, 0.01) = 0.6;
uniform float paint_moon_glow : hint_range(0.0, 4.0, 0.01) = 1.1;
// Bright cloud edges close to the body (the tight part of the silver lining).
uniform float paint_lining : hint_range(0.0, 10.0, 0.01) = 1.3;
group_uniforms;

#include "res://world/sky/sky_wind.gdshaderinc"

// Raw noise of layer i where the ray d meets its curved sheet.
vec4 wind_tap(vec3 d, int i, float clock, float ang, float finer, float faster) {
	float s = max(d.y, 0.004);
	float es = 6371.0 * s;
	float km = WIND_KM[i];
	float dist = 2.0 * 6371.0 * km / (es + sqrt(es * es + 2.0 * 6371.0 * km));
	vec2 flat_dir = d.xz / max(length(d.xz), 1e-5);
	float foot = dist * ang;
	return wind_at(d.xz * dist, flat_dir * foot / (s + 0.02),
			vec2(-flat_dir.y, flat_dir.x) * foot, i, clock, finer, faster);
}

// How much cloud the sky holds here: none at the horizon, gaps that drift.
float wind_place(vec3 d, float clock) {
	float el = degrees(asin(clamp(d.y, 0.0, 1.0)));
	float gap = wind_tap(d, 3, clock, 0.004, 1.0, 1.0).a;
	return smoothstep(4.5, 16.0, el) * wind_cover(gap);
}

// Depth of the high layer, the low layer and the scraps.
vec3 wind_depth_at(vec3 d, float place, float clock, float lod) {
	float ang = 0.0012 * exp2(lod);
	float hi = wind_tap(d, 0, clock, ang, 1.0, 1.0).r;
	float lo = wind_tap(d, 1, clock, ang, 1.0, 1.0).g;
	// Finer streaks that slip past the big shapes, so the forms keep changing.
	lo += 0.3 * wind_tap(d, 1, clock, ang, 3.7, 1.2).g;
	return vec3(wind_high_depth(hi), wind_low_depth(lo, place),
			wind_scraps > 0.0 ? wind_scrap_depth(wind_tap(d, 2, clock, ang, 1.0, 1.0).b) : 0.0);
}

vec3 paint_air(vec3 bg, vec3 dir) {
	float l = dot(bg, vec3(0.2126, 0.7152, 0.0722));
	float el = degrees(asin(clamp(dir.y, 0.0, 1.0)));
	return mix(bg, l * paint_veil_tint, paint_veil * paint_amount * exp(-el / paint_veil_deg));
}

// What shows through the painted clouds at dir (for the discs
// and the stars).
float paint_transmittance(vec3 dir, float clock) {
	if (paint_amount <= 0.0 || dir.y <= 0.0) {
		return 1.0;
	}
	float el = degrees(asin(clamp(dir.y, 0.0, 1.0)));
	vec3 a = (1.0 - exp(-wind_depth_at(dir, wind_place(dir, clock), clock, 0.0)))
			* (1.0 - exp(-el / paint_haze_deg)) * paint_amount;
	return (1.0 - a.x) * (1.0 - a.y) * (1.0 - a.z);
}

// The painted clouds lit by one body: rgb to add, a = what shows through.
vec4 paint_clouds(vec3 dir, vec3 body_dir, vec3 irr, float clock, float lod) {
	if (dir.y <= 0.0) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	float place = wind_place(dir, clock);
	vec3 tau = wind_depth_at(dir, place, clock, lod);
	float el = degrees(asin(clamp(dir.y, 0.0, 1.0)));
	vec3 a = (1.0 - exp(-tau)) * (1.0 - exp(-el / paint_haze_deg)) * paint_amount;
	if (max(max(a.x, a.y), a.z) < 0.002) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	// Depth the light crossed: own depth plus three looks toward the body.
	vec3 side = body_dir - dir * dot(body_dir, dir);
	side = side / max(length(side), 0.15);
	vec3 ts = tau * 0.5;
	ts += wind_depth_at(normalize(dir + side * 0.012), place, clock, lod) * 0.3;
	ts += wind_depth_at(normalize(dir + side * 0.030), place, clock, lod + 1.0) * 0.4;
	ts += wind_depth_at(normalize(dir + side * 0.065), place, clock, lod + 2.0) * 0.5;
	float c = dot(dir, body_dir);
	// Silver lining: a broad glow plus a tight one around the body.
	float fwd = 0.35 * pow(max(c, 0.0), 6.0) + paint_lining * pow(max(c, 0.0), 60.0);
	vec3 sun = irr * atmo_sun_transmittance(3000.0, body_dir) * 0.31831 * paint_sun;
	vec3 up = atmo_sky(normalize(vec3(dir.x, 2.0, dir.z)), body_dir) * irr;
	vec3 low = atmo_sky(normalize(vec3(dir.x, 0.15, dir.z) + vec3(0.001)), body_dir) * irr;
	vec3 amb = mix(up, low, 0.6);
	amb = mix(vec3(dot(amb, vec3(0.2126, 0.7152, 0.0722))), amb, paint_ambient_saturation) * paint_ambient;
	vec3 hi = sun * (0.55 * exp(-ts.x * paint_shade) + fwd * exp(-ts.x)) + amb;
	vec3 lo = sun * (0.55 * exp(-ts.y * paint_shade) + fwd * exp(-ts.y)) + amb * mix(1.0, 0.7, a.y);
	// The scraps hang under the deck, in its shadow.
	vec3 scrap = sun * (0.55 * exp(-ts.z * paint_shade) + fwd * exp(-ts.z)) * (1.0 - 0.85 * a.y)
			+ amb * mix(0.7, 0.42, a.y);
	// Scraps in front of the low layer, that in front of the high one.
	return vec4(scrap * a.z + (1.0 - a.z) * (lo * a.y + hi * a.x * (1.0 - a.y)),
			(1.0 - a.x) * (1.0 - a.y) * (1.0 - a.z));
}
