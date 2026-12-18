shader_type spatial;
// Wall of Water: a thin upright sheet of water along a line. Mesh: a tube
// cross-section swept along the line (local +X), UV.x = 0..1 along it,
// UV.y = height fraction (0 foot .. 1 crest), UV2.x = across (-1 back ..
// +1 front, cos over the crest), UV2.y = crest roll (sin over the crest,
// 0 on the faces). Heights come per sample from `levels` (R level 0..1,
// G foot y, B top y, A spill). mode 0 water, 1 ice, 2 electrified water.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://scenes/vfx/hydrosphere/hc_common.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D levels : filter_linear, repeat_disable;

uniform int mode = 0;
uniform float length_m = 4.0;
uniform float half_thick = 0.1;
uniform float time = 0.0;
uniform float seed = 0.0;
uniform float ice = 0.0;          // 0..1 frozen front, foot to crest
uniform float frozen_at = 0.0;    // the moment the water stood still
uniform float charge = 0.0;       // electrified flicker 0..1
uniform float fade = 1.0;
uniform float refract_strength = 0.06;
uniform vec3 tint : source_color = vec3(0.6, 0.8, 0.92);
uniform vec3 foam_col : source_color = vec3(0.9, 0.95, 1.0);
uniform vec3 ice_col : source_color = vec3(0.72, 0.86, 0.96);
uniform vec3 charge_col : source_color = vec3(0.62, 0.48, 1.0);

varying vec3 lpos;      // local: x along, y height above the foot, z across
varying float hv;       // 0 foot .. 1 crest (crest roll counts as 1)
varying float lev;
varying float hgt;
varying float crestv;

float frozen_here(float x, float y, float h) {
	if (mode != 1) {
		return 0.0;
	}
	float front = ice * (h + 0.4) - 0.2 + (wb_noise(vec3(x * 2.1, 0.0, seed)) - 0.5) * 0.35;
	return 1.0 - smoothstep(front - 0.08, front + 0.02, y);
}

void vertex() {
	vec4 L = textureLod(levels, vec2(UV.x, 0.5), 0.0);
	lev = L.r;
	float h = max(L.b - L.g, 0.05);
	hgt = h;
	float v = UV.y;
	float x = UV.x * length_m;
	// water stands still where it freezes (the ice visual keeps the pose
	// the water had: same time base, frozen at frozen_at)
	float t = mode == 1 ? frozen_at : time;
	float alive = mode == 1 ? 0.6 : 1.0;
	float y = h * lev * v;
	float crest = (sin(x * 2.3 - t * 1.7 + seed) * 0.05 + sin(x * 5.1 + t * 2.9) * 0.025
			+ (wb_noise(vec3(x * 1.7, t * 0.9, seed)) - 0.5) * 0.08) * alive;
	y += crest * v * v * lev;
	// fuller at the foot (it pours into a churning base) and at the rolled crest
	float th = half_thick * (1.0 + 0.9 * (1.0 - v) * (1.0 - v) * (1.0 - v) + 0.25 * UV2.y);
	// pinched at the ends and where it falls away
	float ends = sqrt(clamp(min(x, length_m - x) / 0.18, 0.0, 1.0));
	th *= ends * smoothstep(0.0, 0.5, lev);
	float rip = (sin(x * 3.1 + y * 1.4 - t * 2.1) * 0.012 + (wb_noise(vec3(x * 1.4, y * 1.1 + t * 1.6, seed)) - 0.5) * 0.04) * alive;
	float z = UV2.x * th + rip * (1.0 - UV2.y);
	y += UV2.y * th * 0.9;
	VERTEX = vec3(x, L.g + y, z);
	NORMAL = normalize(vec3(0.0, UV2.y + 0.15 * (1.0 - v), UV2.x));
	lpos = vec3(x, y, z);
	hv = clamp(v + UV2.y * 0.2, 0.0, 1.0);
	crestv = UV2.y;
}

// distance to the nearest cell border (0 on a line), animated cells
vec2 sw_hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float sw_edge(vec2 p, float t) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int yy = -1; yy <= 1; yy++) {
		for (int xx = -1; xx <= 1; xx++) {
			vec2 o = vec2(float(xx), float(yy));
			vec2 hh = sw_hash2(i + o + seed);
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
	if (lev < 0.03) {
		discard;
	}
	float x = lpos.x;
	float y = lpos.y;
	float fr = frozen_here(x, y, hgt);
	float t = mix(time, frozen_at, fr);
	// falling streaks: noise stretched down the face, scrolling down
	float streak = wb_noise(vec3(x * 7.0, (y + t * 2.6) * 0.55, seed));
	float streak2 = wb_noise(vec3(x * 15.0 + 3.1, (y + t * 3.4) * 0.9, seed + 1.0));
	// ripple bands pushed across the sheet by the flow
	float band = sin(y * 9.0 + t * 7.0 + streak * 5.0);
	vec3 N = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 bend = vec3((streak - 0.5) * 0.9 + (streak2 - 0.5) * 0.4, band * 0.18, 0.0);
	N = normalize(N + (VIEW_MATRIX * vec4(bend * mix(1.0, 0.35, fr), 0.0)).xyz);
	float ndv = clamp(abs(dot(N, VIEW)), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);

	// foam: the rolling crest and the churning foot
	float churn = wb_fbm(vec3(x * 3.0, y * 2.0 - t * 1.5, seed + 4.0));
	float crest_foam = smoothstep(0.55, 1.0, crestv) + smoothstep(0.82, 1.0, hv) * 0.6;
	float foot_foam = 1.0 - smoothstep(0.08, 0.35 + churn * 0.25, y);
	float foam = clamp((crest_foam + foot_foam) * smoothstep(0.35, 0.7, churn + 0.2), 0.0, 1.0);
	// thin bright streak lines (water sheeting down)
	float lines = smoothstep(0.66, 0.8, streak) * 0.5 + smoothstep(0.72, 0.85, streak2) * 0.35;
	// caustic light caught inside the sheet
	vec2 cp = vec2(x * 1.4, y * 0.35 + t * 0.5) * 1.6;
	cp += 0.3 * vec2(sin(cp.y * 1.3 + t * 0.9), cos(cp.x * 1.1 - t * 0.7));
	float e1 = sw_edge(cp, t * 0.9);
	float caus = exp(-pow(e1 / 0.16, 2.0)) * smoothstep(0.2, 0.7, streak + 0.3);

	vec2 off = vec2(N.x, -N.y) * refract_strength * (1.0 + foot_foam);
	float lod = mix(1.0, 3.5, fr);
	vec3 refr = wb_refract(screen_tex, depth_tex, SCREEN_UV, off, -VERTEX.z, INV_PROJECTION_MATRIX, lod);
	vec3 trans = exp(-vec3(0.55, 0.28, 0.16) * (0.5 + 0.8 * (1.0 - hv)));
	vec3 water = refr * trans * mix(vec3(1.0), tint, 0.5) + vec3(0.1, 0.22, 0.3) * 0.3;
	water += vec3(0.7, 0.9, 1.0) * (lines * 0.34 + caus * 0.06);
	float foam_amt = foam * (1.0 - fr);
	vec3 col = water * (1.0 - fres) * (1.0 - foam_amt * 0.7) + vec3(0.76, 0.86, 0.95) * fres * 0.75;
	col += foam_col * foam_amt * 0.55;

	// ice: clouded, cracked, frosted where it caught; streaks stand still
	vec2 kp = vec2(x, y) * 1.3;
	float crack = exp(-pow(sw_edge(kp + 7.0, 1.0) / 0.035, 2.0));
	float crack2 = exp(-pow(sw_edge(kp * 2.3 + 3.0, 2.0) / 0.03, 2.0));
	float frost = wb_fbm(vec3(x * 5.0, y * 5.0, seed + 9.0));
	vec3 icy = refr * 0.45 * ice_col + ice_col * (0.18 + 0.3 * frost + 0.25 * fres)
			+ vec3(0.92, 0.97, 1.0) * (crack * 0.55 + crack2 * 0.3 + lines * 0.25 + foam * 0.5);
	col = mix(col, icy, fr);

	// electrified: the water carries violet light in its streaks
	if (mode == 2) {
		float buzz = charge * (0.35 + lines * 1.4 + caus * 0.8);
		col += charge_col * buzz * 0.6;
	}

	EMISSION = col;
	ALBEDO = vec3(0.0);
	ROUGHNESS = mix(0.04, 0.35, max(foam_amt, fr * 0.6));
	SPECULAR = 0.6;
	NORMAL = N;
	float scene = wb_scene_depth(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX);
	float soft = clamp((scene + VERTEX.z) / 0.05, 0.0, 1.0);
	float a = mix(0.5, 0.95, max(fres, foam_amt)) + lines * 0.08;
	a = mix(a, 0.88 + 0.1 * crack, fr);
	ALPHA = clamp(a, 0.0, 1.0) * fade * mix(0.3, 1.0, soft) * smoothstep(0.03, 0.15, lev);
}
