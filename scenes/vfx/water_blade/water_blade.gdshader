shader_type spatial;
// Water Blade (water_blade.gd): a held sword of clear water. One shared
// material; each blade's phase comes in as instance uniforms.
//   UV.y   0 at the pommel .. 1 at the tip
//   COLOR.r 1 on the blade, 0 on the hilt (grip, guard, pommel)
//   COLOR.g 1 on a cutting edge .. 0 on the spine
// form:     summon front, 0 = nothing .. 1 = whole; the water forms from the
//           hilt up to the tip with a foam line at the front
// dissolve: dismiss, 0 = whole .. 1 = gone; loses its shape, tip first
// sway:     from water_blade.gd, blade-local (x = across the flat, y = across
//           the edges, in metres): xy the tip's inertial lag (bends the blade
//           by t^2, so the tip trails a swing and springs back), zw the
//           restless tip's wobble (last ~20%)
// clock:    the script's time, so it can follow the tip (the bead sits on it)
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://scenes/vfx/hydrosphere/hc_common.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

instance uniform float form = 1.0;
instance uniform float dissolve = 0.0;
instance uniform vec4 sway = vec4(0.0);
instance uniform float clock = 0.0;

uniform vec3 deep_col : source_color = vec3(0.04, 0.30, 0.52);
uniform vec3 rim_col : source_color = vec3(0.70, 0.92, 1.0);
uniform vec3 foam_col : source_color = vec3(0.93, 0.97, 1.0);
uniform float rim_strength = 1.9;
uniform float edge_strength = 1.1;
uniform float core_strength = 0.35;
uniform float caustic_strength = 0.45;
uniform float refract_strength = 0.06;
uniform float ripple_amp = 0.14;
uniform float edge_wave_amp = 0.13;
uniform float flow_speed = 0.55;
uniform vec3 sun_dir = vec3(0.45, 0.74, 0.5);

// the blade's span along +Y (water_blade.gd BLADE_BASE, Y1) and the sideways
// flow wave's size at the tip (water_blade.gd mirrors these to find the tip)
const float BASE_Y = 0.03;
const float TIP_Y = 0.82;
const float FLOW_AMP = 0.0055;

varying vec3 obj;

void vertex() {
	obj = VERTEX;
	float blade = COLOR.r;
	float len = TIP_Y - BASE_Y;
	float t = clamp((VERTEX.y - BASE_Y) / len, 0.0, 1.0) * blade;
	// water runs up the blade and back down over the hilt
	float dir = mix(-1.0, 1.0, blade);
	// liquid ripples running along the water: the cross-section breathes
	// (scaled about the blade's axis, so faceted corners never split)
	float rip = sin(UV.y * 48.0 - TIME * 7.0 * dir) * 0.6 + sin(UV.y * 21.0 - TIME * 4.3 * dir) * 0.4;
	float s = 1.0 + rip * ripple_amp * mix(0.5, 1.0, blade);
	VERTEX.x *= s;
	// unstable outline: waves run up each cutting edge on their own (the
	// phase differs per side, both copies of a corner share it), so the
	// silhouette never holds a straight line; the spine (z = 0) stays put
	float side = sign(VERTEX.z);
	float ew = sin(t * 31.0 - TIME * 8.5 + side * 1.9) * 0.55
		+ sin(t * 12.0 - TIME * 5.1 + side * 4.1) * 0.3
		+ sin(t * 57.0 - TIME * 13.0 + side * 0.7) * 0.15;
	VERTEX.z *= mix(1.0, s + ew * edge_wave_amp, blade);
	// the forming front bulges as water arrives
	float d = form * 1.12 - 0.04 - UV.y;
	float bulge = exp(-d * d / 0.0016) * (1.0 - step(0.999, form));
	VERTEX.x *= 1.0 + bulge * 0.9;
	VERTEX.z *= 1.0 + bulge * 0.35 * blade;
	// the centreline moves as a whole (no corner splits). flow: a sideways
	// wave carried hilt -> tip; lag: the tip trails by t^2; wobble: the
	// last fifth wanders. o = offset (x, z), dodt its slope along t.
	float k1 = 10.0;
	float k2 = 8.5;
	float a1 = t * k1 - clock * 6.0 + 1.1;
	float a2 = t * k2 - clock * 5.2;
	vec2 o = vec2(0.3 * sin(a1), sin(a2)) * FLOW_AMP * t;
	vec2 dodt = vec2(0.3 * (sin(a1) + t * k1 * cos(a1)), sin(a2) + t * k2 * cos(a2)) * FLOW_AMP;
	o += sway.xy * t * t;
	dodt += sway.xy * 2.0 * t;
	float u = clamp((t - 0.78) / 0.22, 0.0, 1.0);
	float wt = u * u * (3.0 - 2.0 * u);
	o += sway.zw * wt * wt;
	dodt += sway.zw * 2.0 * wt * 6.0 * u * (1.0 - u) / 0.22;
	o *= blade;
	dodt *= blade;
	VERTEX.x += o.x;
	VERTEX.z += o.y;
	// a bent blade is no longer: pull the bend's arc length back along Y
	VERTEX.y -= blade * 0.6667 * dot(sway.xy, sway.xy) / len * t * t * t;
	// normals of the sheared surface (tangent along y is (dox, 1, doz))
	vec2 dody = dodt / len;
	NORMAL = normalize(vec3(NORMAL.x, NORMAL.y - dot(NORMAL.xz, dody), NORMAL.z));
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
	// --- surface: ripples carried along the water (up the blade, down over
	// the hilt): fine ripples plus long streaks, both in the water's own
	// space so they ride the bend
	float dir = mix(-1.0, 1.0, blade);
	float fy = obj.y - TIME * flow_speed * dir;
	vec3 q = vec3(obj.x * 70.0, fy * 24.0, obj.z * 70.0);
	vec3 q2 = vec3(obj.x * 38.0, fy * 7.0, obj.z * 38.0);
	vec2 bump = vec2(wb_noise(q), wb_noise(q + 17.3)) - 0.5;
	bump += (vec2(wb_noise(q2 + 5.1), wb_noise(q2 + 31.7)) - 0.5) * 0.8;
	vec3 N = normalize(NORMAL + vec3(bump, 0.0) * 0.4);
	float ndv = clamp(dot(N, VIEW), 0.0, 1.0);
	// seen edge-on, every facet of the thin blade is at a grazing angle at
	// once, so a silhouette rim lights the whole blade into one long bright
	// line: the rim and edge lines belong to a blade seen across its flat,
	// edge-on it is a deep look through its width of water instead
	vec3 flat_axis = normalize(mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX) * vec3(1.0, 0.0, 0.0));
	float graze = (1.0 - smoothstep(0.1, 0.45, abs(dot(flat_axis, VIEW)))) * blade;
	float rim = pow(1.0 - ndv, 2.2) * (1.0 - 0.8 * graze);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0) * (1.0 - 0.6 * graze);
	// --- body: what's behind, bent and tinted by how much water it crosses
	vec2 off = vec2(N.x, -N.y) * refract_strength;
	vec3 refr = wb_refract(screen_tex, depth_tex, SCREEN_UV, off, -VERTEX.z, INV_PROJECTION_MATRIX, 1.0);
	float thick = mix(mix(1.3, 0.35, edge), 1.0, 1.0 - blade) * mix(0.6, 1.0, ndv) + graze * 1.2;
	vec3 absorb = exp(-vec3(0.62, 0.34, 0.2) * thick * 2.6);
	// faint caustic shimmer: bright veins carried along inside the water
	float c = wb_fbm(vec3(obj.x * 46.0, fy * 13.0, obj.z * 46.0) + vec3(0.0, 0.0, TIME * 0.3));
	float caustic = pow(1.0 - abs(c * 2.0 - 1.0), 10.0);
	// flow lines: thin bright threads streaming along the length
	float fl = wb_noise(vec3(obj.z * 130.0 + obj.x * 50.0, fy * 1.6, 2.7));
	float threads = pow(1.0 - abs(fl * 2.0 - 1.0), 7.0) * (1.0 - graze);
	// the spine glows a little, the cutting edges catch light: reads as a
	// sword shape from the game camera
	float core = (1.0 - edge) * blade;
	float edge_line = smoothstep(0.82, 0.97, edge) * blade * (1.0 - graze);
	vec3 L = normalize((VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz);
	float glint = pow(max(dot(reflect(-VIEW, N), L), 0.0), 120.0) * 2.5;
	vec3 e = refr * absorb * (1.0 - fres)
		+ deep_col * core * core_strength
		+ rim_col * (rim * rim_strength + edge_line * edge_strength)
		+ rim_col * (caustic * caustic_strength + threads * 0.22)
		+ vec3(glint);
	// the foam line glows white, so the forming front reads from afar
	e = mix(e, foam_col * 1.3, foam * 0.85);
	if (any(isnan(e)) || any(isinf(e))) {
		e = deep_col;
	}
	EMISSION = clamp(e, vec3(0.0), vec3(2.5));
	ALBEDO = foam_col * foam;
	ROUGHNESS = mix(0.06, 0.5, foam);
	// the sky's grazing reflection would light an edge-on blade white too
	SPECULAR = mix(0.4, 0.5, foam) * (1.0 - 0.7 * graze);
	NORMAL = N;
	ALPHA = mask * clamp(0.9 + rim * 0.1 + foam, 0.0, 1.0);
}
