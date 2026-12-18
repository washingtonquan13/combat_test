shader_type spatial;
// Wall of Water: the wet strip at its foot. Mesh: a strip along local +X,
// UV.x = 0..1 along, VERTEX.z = across in metres, laid on the ground (the
// script bakes its heights); `levels` as water_sheet_wall.gdshader. Dark glossy
// wet ground with a churning foam line against the sheet and caustic
// light thrown on the near ground; `spill` (A channel) spreads it wide
// where the water just fell. mode 1 (ice): a frosted rim, no motion.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://scenes/vfx/hydrosphere/hc_common.gdshaderinc"

uniform sampler2D levels : filter_linear, repeat_disable;
uniform int mode = 0;
uniform float length_m = 4.0;
uniform float half_thick = 0.1;
uniform float time = 0.0;
uniform float seed = 0.0;
uniform float cover = 1.0;

varying vec3 lpos;
varying float lev;
varying float spill;

void vertex() {
	vec4 L = textureLod(levels, vec2(UV.x, 0.5), 0.0);
	lev = L.r;
	spill = L.a;
	VERTEX.y += 0.025;
	lpos = vec3(UV.x * length_m, 0.0, VERTEX.z);
}

vec2 sg_hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float sg_edge(vec2 p, float t) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int yy = -1; yy <= 1; yy++) {
		for (int xx = -1; xx <= 1; xx++) {
			vec2 o = vec2(float(xx), float(yy));
			vec2 hh = sg_hash2(i + o + seed);
			vec2 pt = o + 0.5 + 0.38 * sin(t + TAU * hh);
			float d = length(pt - f);
			if (d < d1) {
				d2 = d1;
				d1 = d;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return d2 - d1;
}

void fragment() {
	float x = lpos.x;
	float d = abs(lpos.z);
	float t = mode == 1 ? 0.0 : time;
	float blot = wb_fbm(vec3(x * 1.4, lpos.z * 1.4, seed));
	float reach = (0.35 + 0.35 * blot) * clamp(lev * 1.5, 0.0, 1.0) + spill * (0.6 + 0.6 * blot);
	float ends = smoothstep(-0.3, 0.2, min(x, length_m - x));
	float wet = (1.0 - smoothstep(reach * 0.6, reach + 0.02, d)) * ends;
	// churn against the sheet
	float churn = wb_fbm(vec3(x * 4.0, lpos.z * 4.0 - t * 0.8 * sign(lpos.z), seed + 3.0));
	float foam = (1.0 - smoothstep(half_thick * 1.6, half_thick * 1.6 + 0.12 + 0.18 * churn, d)) * smoothstep(0.3, 0.65, churn + 0.15);
	foam *= clamp(lev * 2.0, 0.0, 1.0) + spill * 0.6;
	// caustic light from the sheet onto the ground beside it
	vec2 p = vec2(x, lpos.z) * 2.0;
	p += 0.28 * vec2(sin(p.y * 1.3 + t * 0.9 + seed), cos(p.x * 1.1 - t * 0.7));
	float e = sg_edge(p, t * 0.9);
	float caus = exp(-pow(e / 0.09, 2.0)) * (1.0 - smoothstep(0.15, 1.1, d)) * lev;
	// ripple rings where the falling water hits the ground
	float ring = sin(d * 30.0 - t * 9.0 + blot * 6.0) * (1.0 - smoothstep(0.1, 0.6, d)) * lev;
	vec3 nw = normalize(vec3(0.0, 1.0, ring * 0.12 * sign(lpos.z)));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = 0.04 + 0.96 * pow(1.0 - ndv, 5.0);
	vec3 col;
	if (mode == 1) {
		float frost = wb_fbm(vec3(x * 6.0, lpos.z * 6.0, seed + 7.0));
		ALBEDO = mix(vec3(0.05, 0.06, 0.07), vec3(0.75, 0.86, 0.95), foam * 0.8 + frost * 0.2);
		col = vec3(0.55, 0.7, 0.82) * fres * 0.15;
	} else {
		ALBEDO = mix(vec3(0.02, 0.025, 0.03), vec3(0.85, 0.92, 1.0), foam * 0.7);
		col = vec3(0.55, 0.66, 0.76) * fres * 0.2 + vec3(0.6, 0.85, 1.0) * caus * 0.22;
	}
	EMISSION = col * wet * cover;
	ROUGHNESS = mix(0.15, 0.6, foam);
	SPECULAR = 0.4;
	ALPHA = clamp(wet * cover * mix(0.6, 0.9, foam), 0.0, 1.0);
}
