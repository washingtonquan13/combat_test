// =============================================================================
// sky_paint.gdshaderinc: authored ("painted") cloud layers for realistic_sky.
//
// Owner doc: docs/systems/sky.md. Include after sky_atmosphere.gdshaderinc.
// A 360-degree painting of the upper half of the sky holds cloud THICKNESS
// only (R = high layer, G = low layer), never colour or light, so the sun and
// moon light it live at any hour. It sits between the air and the sun and moon.
// Made by tools/sky/paint_sky.py. Mapping: u = azimuth atan(x, z) / TAU,
// v = 1 - (elevation / 90 deg)^(2/3) (more texels near the horizon).
// Each layer turns slowly about the zenith (the cloud clock, never TIME).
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
uniform sampler2D paint_map : filter_linear_mipmap, repeat_enable, hint_default_black;
// Optical depth where the painting is white: high layer, low layer.
uniform vec2 paint_depth = vec2(0.8, 4.0);
// Turn of each layer, degrees per cloud-clock hour.
uniform vec2 paint_turn_deg_h = vec2(2.0, 5.0);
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

vec2 paint_uv(vec3 d) {
	float el = asin(clamp(d.y, 0.0, 1.0)) * 0.63661977;
	return vec2(atan(d.x, d.z) * 0.15915494, 1.0 - pow(el, 0.6666667));
}

vec2 paint_depth_at(vec3 d, float clock, float lod) {
	vec2 uv = paint_uv(d);
	uv.y = clamp(uv.y, 0.001, 0.998);
	vec2 turn = paint_turn_deg_h * clock / (3600.0 * 360.0);
	return vec2(textureLod(paint_map, uv - vec2(turn.x, 0.0), lod).r,
			textureLod(paint_map, uv - vec2(turn.y, 0.0), lod).g) * paint_depth;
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
	vec2 a = (1.0 - exp(-paint_depth_at(dir, clock, 0.0)))
			* (1.0 - exp(-el / paint_haze_deg)) * paint_amount;
	return (1.0 - a.x) * (1.0 - a.y);
}

// The painted clouds lit by one body: rgb to add, a = what shows through.
vec4 paint_clouds(vec3 dir, vec3 body_dir, vec3 irr, float clock, float lod) {
	if (dir.y <= 0.0) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	vec2 tau = paint_depth_at(dir, clock, lod);
	float el = degrees(asin(clamp(dir.y, 0.0, 1.0)));
	vec2 a = (1.0 - exp(-tau)) * (1.0 - exp(-el / paint_haze_deg)) * paint_amount;
	if (max(a.x, a.y) < 0.002) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	// Depth the light crossed: own depth plus three looks toward the body.
	vec3 side = body_dir - dir * dot(body_dir, dir);
	side = side / max(length(side), 0.15);
	vec2 ts = tau * 0.5;
	ts += paint_depth_at(normalize(dir + side * 0.012), clock, lod) * 0.3;
	ts += paint_depth_at(normalize(dir + side * 0.030), clock, lod + 1.0) * 0.4;
	ts += paint_depth_at(normalize(dir + side * 0.065), clock, lod + 2.0) * 0.5;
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
	// Low layer in front of the high one.
	return vec4(lo * a.y + hi * a.x * (1.0 - a.y), (1.0 - a.x) * (1.0 - a.y));
}
