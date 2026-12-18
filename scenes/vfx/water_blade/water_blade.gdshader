shader_type spatial;
// Water Blade (water_blade.gd): a held sword of clear water. One shared
// material; each blade's phase comes in as instance uniforms.
//   UV.y   0 at the pommel .. 1 at the tip
//   COLOR.r 1 on the blade, 0 on the hilt (grip, guard, pommel)
//   COLOR.g 1 on a cutting edge .. 0 on the spine
// form:     summon front, 0 = nothing .. 1 = whole; the water forms from the
//           hilt up to the tip with a foam line at the front
// dissolve: dismiss, 0 = whole .. 1 = gone; loses its shape, tip first
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://scenes/vfx/hydrosphere/hc_common.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

instance uniform float form = 1.0;
instance uniform float dissolve = 0.0;

uniform vec3 deep_col : source_color = vec3(0.04, 0.30, 0.52);
uniform vec3 rim_col : source_color = vec3(0.70, 0.92, 1.0);
uniform vec3 foam_col : source_color = vec3(0.93, 0.97, 1.0);
uniform float rim_strength = 1.9;
uniform float edge_strength = 1.1;
uniform float core_strength = 0.35;
uniform float caustic_strength = 0.45;
uniform float refract_strength = 0.06;
uniform float ripple_amp = 0.14;
uniform vec3 sun_dir = vec3(0.45, 0.74, 0.5);

varying vec3 obj;

void vertex() {
	obj = VERTEX;
	float blade = COLOR.r;
	// liquid ripples running up the water: the cross-section breathes
	// (scaled about the blade's axis, so faceted corners never split)
	float rip = sin(UV.y * 48.0 - TIME * 7.0) * 0.6 + sin(UV.y * 21.0 + TIME * 4.3) * 0.4;
	float s = 1.0 + rip * ripple_amp * mix(0.5, 1.0, blade);
	VERTEX.x *= s;
	VERTEX.z *= mix(1.0, s, blade);
	// the forming front bulges as water arrives
	float d = form * 1.12 - 0.04 - UV.y;
	float bulge = exp(-d * d / 0.0016) * (1.0 - step(0.999, form));
	VERTEX.x *= 1.0 + bulge * 0.9;
	VERTEX.z *= 1.0 + bulge * 0.35 * blade;
	// dismiss: loses its shape - a position-only wobble that grows
	vec3 q = obj * 16.0 + vec3(0.0, TIME * 3.0, 0.0);
	vec3 wob = vec3(wb_noise(q), wb_noise(q + 11.3), wb_noise(q + 23.7)) - 0.5;
	VERTEX += wob * dissolve * 0.05;
	VERTEX.xz *= 1.0 + dissolve * 0.8;
}

void fragment() {
	float blade = COLOR.r;
	float edge = COLOR.g;
	// --- shape: summon front and dismiss erosion
	float rag = wb_noise(obj * 34.0 + vec3(0.0, TIME * 2.0, 0.0)) - 0.5;
	float d = form * 1.12 - 0.04 - (UV.y + rag * 0.05);
	float mask = smoothstep(-0.004, 0.012, d);
	float foam = (1.0 - smoothstep(0.0, 0.07, d)) * (1.0 - step(0.999, form));
	float er = wb_fbm(obj * 13.0 + vec3(0.0, TIME * 1.6, 0.0)) + 0.12 - dissolve * 1.25 - UV.y * 0.35 * dissolve;
	mask *= smoothstep(0.0, 0.03, er);
	foam = max(foam, (1.0 - smoothstep(0.0, 0.10, er)) * step(0.001, dissolve));
	if (mask < 0.01) {
		discard;
	}
	// --- surface: ripple normals running up the blade
	vec3 q = obj * vec3(70.0, 24.0, 70.0) + vec3(0.0, -TIME * 3.2, 0.0);
	vec2 bump = vec2(wb_noise(q), wb_noise(q + 17.3)) - 0.5;
	vec3 N = normalize(NORMAL + vec3(bump, 0.0) * 0.45);
	float ndv = clamp(dot(N, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 2.2);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	// --- body: what's behind, bent and tinted by how much water it crosses
	vec2 off = vec2(N.x, -N.y) * refract_strength;
	vec3 refr = wb_refract(screen_tex, depth_tex, SCREEN_UV, off, -VERTEX.z, INV_PROJECTION_MATRIX, 1.0);
	float thick = mix(mix(1.3, 0.35, edge), 1.0, 1.0 - blade) * mix(0.6, 1.0, ndv);
	vec3 absorb = exp(-vec3(0.62, 0.34, 0.2) * thick * 2.6);
	// faint caustic shimmer: bright veins drifting up inside the water
	float c = wb_fbm(obj * vec3(46.0, 13.0, 46.0) + vec3(0.0, -TIME * 0.9, TIME * 0.3));
	float caustic = pow(1.0 - abs(c * 2.0 - 1.0), 10.0);
	// the spine glows a little, the cutting edges catch light: reads as a
	// sword shape from the game camera
	float core = (1.0 - edge) * blade;
	float edge_line = smoothstep(0.82, 0.97, edge) * blade;
	vec3 L = normalize((VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz);
	float glint = pow(max(dot(reflect(-VIEW, N), L), 0.0), 120.0) * 2.5;
	vec3 e = refr * absorb * (1.0 - fres)
		+ deep_col * core * core_strength
		+ rim_col * (rim * rim_strength + edge_line * edge_strength)
		+ rim_col * caustic * caustic_strength
		+ vec3(glint);
	// the foam line glows white, so the forming front reads from afar
	e = mix(e, foam_col * 1.3, foam * 0.85);
	if (any(isnan(e)) || any(isinf(e))) {
		e = deep_col;
	}
	EMISSION = clamp(e, vec3(0.0), vec3(4.0));
	ALBEDO = foam_col * foam;
	ROUGHNESS = mix(0.06, 0.5, foam);
	SPECULAR = mix(0.4, 0.5, foam);
	NORMAL = N;
	ALPHA = mask * clamp(0.9 + rim * 0.1 + foam, 0.0, 1.0);
}
