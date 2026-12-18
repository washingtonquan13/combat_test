shader_type spatial;
// Hydrosphere construct: the thin wet patch under the hovering globe, where
// its drips land. Blotchy dark glossy film with rings spreading from drip
// points. `radius` sizes it, `cover` fades it, `rain` scales ripple rate.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://tools/water_lab/hydrosphere/construct/hc_common.gdshaderinc"

uniform vec3 center = vec3(0.0);
uniform float radius = 1.2;
uniform float drip_r = 0.8;      // where drips land
uniform float cover = 1.0;
uniform float rain = 1.0;
uniform float time = 0.0;
uniform float seed = 0.0;
uniform float pool = 0.0;        // 0 thin film .. 1 standing water (after the collapse)

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 rel = wpos.xz - center.xz;
	float d = length(rel);
	float blot = wb_fbm(vec3(wpos.xz * 1.3, seed));
	float edge = d / max(radius, 0.01) + (blot - 0.5) * 0.7;
	float wet = 1.0 - smoothstep(0.75, 1.0, edge);
	// splatter dots just outside the edge
	vec2 cell = floor(wpos.xz * 7.0);
	float h = wb_hash(vec3(cell, seed + 2.0));
	vec2 dc = (cell + 0.5 + (vec2(h, fract(h * 13.0)) - 0.5) * 0.6) / 7.0;
	float dot_ = step(0.82, h) * (1.0 - smoothstep(0.018, 0.03, length(wpos.xz - dc)))
			* (1.0 - smoothstep(0.9, 1.4, edge));
	wet = max(wet, dot_);
	// ripples: rings from drip points cycling in time
	vec2 grad = vec2(0.0);
	for (int i = 0; i < 7; i++) {
		float per = 0.7 + 0.3 * fract(float(i) * 0.618);
		float tc = time * rain / per + float(i) * 0.37 + seed;
		float cyc = floor(tc);
		float aa = fract(tc);
		float hx = fract(sin(cyc * 12.9898 + float(i) * 78.233) * 43758.545);
		float hz = fract(sin(cyc * 39.346 + float(i) * 11.135) * 24634.633);
		float rr = sqrt(hx) * drip_r;
		vec2 c = vec2(cos(hz * TAU), sin(hz * TAU)) * rr;
		vec2 v = rel - c;
		float dd = length(v);
		float ringr = aa * 0.45;
		float x = (dd - ringr) / 0.05;
		float amp = (1.0 - aa) * (1.0 - aa) * exp(-x * x);
		grad += normalize(v + vec2(1e-4)) * cos(x * 2.4) * amp;
	}
	vec3 nw = normalize(vec3(-grad.x * 0.35, 1.0, -grad.y * 0.35));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = 0.04 + 0.96 * pow(1.0 - ndv, 5.0);
	ALBEDO = mix(vec3(0.02, 0.022, 0.025), vec3(0.015, 0.03, 0.04), pool);
	float film = 0.3 + 0.7 * smoothstep(0.35, 0.8, blot) + pool;
	EMISSION = vec3(0.55, 0.64, 0.74) * (fres * 0.12 + 0.01 * film + length(grad) * 0.05) * wet * cover;
	ROUGHNESS = 0.3;
	SPECULAR = 0.3;
	ALPHA = clamp(wet * cover * mix(0.6, 0.8, pool), 0.0, 1.0);
}
