shader_type spatial;
// Water bolt ball. Mesh: unit-diameter sphere (radius 0.5). Travel is local -Z,
// so the teardrop tail grows along +Z. Refracts the screen, fresnel rim,
// sharp GGX specular, living surface (vertex wobble + internal flow normals).
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://tools/water_lab/water_bolt/water_common.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

uniform vec3 shallow_col : source_color = vec3(0.72, 0.92, 1.0);
uniform vec3 deep_col : source_color = vec3(0.30, 0.62, 0.82);
uniform float refract_strength = 0.06;
uniform float wobble = 0.05;        // radial displacement, fraction of radius
uniform float wobble_freq = 2.2;
uniform float wobble_lo = 0.06;     // silhouette slosh, fraction of radius
uniform float flow_speed = 1.6;
uniform float stretch = 0.0;        // 0 sphere .. ~0.4 teardrop
uniform float rim_glow = 0.08;
uniform float fade = 1.0;
uniform float seed = 0.0;
uniform vec3 sun_dir = vec3(0.45, 0.74, 0.5); // world, toward the sun
uniform float glint = 2.5;
uniform float spark = 0.0;
uniform float swirl = 0.0;     // internal churn: the flow field turns about local Y, faster low down
uniform float dip = 0.0;       // centre crater pushed into the top (local Y), 0 = none
uniform float merge_bump = 0.0;    // bulges/ripples where arriving water merges, 0 = none
uniform float absorb_rate = 18.0; // merges per second
uniform float caustic = 0.08;  // internal caustic glint strength   // camera-relative highlight (always visible), for small fast slugs

varying vec3 obj_n;

void vertex() {
	vec3 n = normalize(VERTEX);
	float t = TIME * flow_speed + seed * 13.0;
	float w = wb_fbm(n * wobble_freq + vec3(0.0, t, -t * 0.6)) - 0.5;
	// low-frequency silhouette wobble (the whole blob sloshes)
	float wl = wb_noise(n * 1.1 + vec3(t * 0.7, -t * 0.5, seed)) - 0.5;
	vec3 p = n * 0.5 * (1.0 + w * 2.0 * wobble + wl * 2.0 * wobble_lo);
	// arriving water: short-lived bulges that settle into a ripple ring
	vec3 tilt = vec3(0.0);
	if (merge_bump > 0.0) {
		for (int i = 0; i < 6; i++) {
			float tc = TIME * absorb_rate / 6.0 + float(i) / 6.0 + seed;
			float cell = floor(tc);
			float a = fract(tc);
			float hz = fract(sin(cell * 12.9898 + float(i) * 78.233) * 43758.545) * 2.0 - 1.0;
			float hp = fract(sin(cell * 39.346 + float(i) * 11.135) * 24634.633) * TAU;
			vec3 sd = vec3(sqrt(1.0 - hz * hz) * cos(hp), hz, sqrt(1.0 - hz * hz) * sin(hp));
			float ang = acos(clamp(dot(n, sd), -1.0, 1.0));
			float bump = exp(-ang * ang / 0.06) * (1.0 - a) * smoothstep(0.0, 0.15, a);
			float rd = (ang - a * 1.2) * 5.0;   // (no pow() on a negative base: NaN)
			float ring = sin(rd * 2.8) * exp(-rd * rd) * (1.0 - a);
			float h = merge_bump * (bump * 0.9 + ring * 0.35);
			p += n * 0.5 * h;
			tilt += (n - sd) * h * 2.0;
		}
	}
	p.y -= dip * (1.0 - smoothstep(0.0, 0.42, length(p.xz))) * smoothstep(-0.1, 0.3, n.y);
	// ragged tail: tail length varies around the rim and in time
	float rag = wb_noise(vec3(n.x * 4.0, n.y * 4.0, t * 2.5));
	float zs = 1.0 + stretch * (1.4 + 2.2 * rag);
	p.z = p.z > 0.0 ? p.z * zs : p.z * (1.0 - stretch * 0.15);
	float pinch = smoothstep(0.0, 0.5 * zs, p.z);
	p.xy *= 1.0 - stretch * 1.4 * pow(pinch, 1.5);
	VERTEX = p;
	vec3 nn = n;
	if (n.z > 0.0) {
		nn.z /= zs;
		nn.xy *= 1.0 + stretch * 1.2 * pinch;
	}
	NORMAL = normalize(nn + tilt);
	obj_n = n;
}

void fragment() {
	float t = TIME * flow_speed + seed * 13.0;
	// internal flow: bend the normal by a scrolling noise gradient
	float sa = swirl * (t * 0.8 + obj_n.y * 2.0);
	vec3 on = vec3(obj_n.x * cos(sa) - obj_n.z * sin(sa), obj_n.y, obj_n.x * sin(sa) + obj_n.z * cos(sa));
	vec3 q = on * 1.5 + vec3(0.0, -t * 1.2, t * 0.5);
	float e = 0.09;
	float n0 = wb_fbm(q);
	vec3 g = vec3(wb_fbm(q + vec3(e, 0.0, 0.0)) - n0,
			wb_fbm(q + vec3(0.0, e, 0.0)) - n0,
			wb_fbm(q + vec3(0.0, 0.0, e)) - n0) / e;
	vec3 N = normalize(NORMAL + normalize(mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX) * g + vec3(1e-5)) * 0.18 * length(g));
	float ndv = clamp(dot(N, VIEW), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	float thick = ndv;
	vec2 off = vec2(N.x, -N.y) * refract_strength * (0.5 + thick);
	vec3 refr = wb_refract(screen_tex, depth_tex, SCREEN_UV, off, -VERTEX.z, INV_PROJECTION_MATRIX, 2.2);
	vec3 absorb = mix(shallow_col, deep_col, thick * 0.6);
	vec3 body = refr * absorb * 1.15;
	// travelling internal caustic glints
	float c = smoothstep(0.6, 0.85, wb_fbm(on * 4.5 + vec3(t * 0.7, -t, 0.3 * t)));
	body += shallow_col * c * caustic;
	vec3 rim = vec3(0.75, 0.92, 1.0) * pow(1.0 - ndv, 2.2) * rim_glow;
	// small sharp sun glint
	vec3 L = normalize((VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz);
	vec3 R = reflect(-VIEW, N);
	float gl = pow(max(dot(R, L), 0.0), 500.0) * glint;
	float sp = pow(max(dot(N, normalize(vec3(0.35, 0.45, 0.82))), 0.0), 60.0) * spark;
	EMISSION = body * (1.0 - fres) + rim + vec3(1.0, 0.98, 0.95) * (gl + sp);
	ALBEDO = vec3(0.0);
	ROUGHNESS = 0.14;
	SPECULAR = 0.6;
	METALLIC = 0.0;
	NORMAL = N;
	ALPHA = fade;
}
