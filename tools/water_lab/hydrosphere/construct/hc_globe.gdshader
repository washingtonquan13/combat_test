shader_type spatial;
// Hydrosphere construct globe: a clear, living body of water.
//   body     one screen-texture refraction (normal-driven offset; magnifies
//            and bends the ground and sky behind it), tinted by absorption
//            that deepens with the path length through the middle
//   shape    two displacement layers: a slow large wobble + smaller lumps,
//            normals rebuilt from the displaced surface so the outline and
//            the refraction both live
//   skin     thin bright fresnel rim + faint wispy strands that flow over it
// Reactions (unchanged behaviour):
//   hits[4]  flinch from a hit: xyz = object-space direction of the struck
//            side scaled by strength, w = seconds since the hit (< 0 off).
//   ice      0..1 frost reaction: cold white rime patches + icy rim.
//   charge   0..1 lightning reaction: crawling electric filaments inside.
//   gulp     0..1 water reaction: brighter, clearer, faster churn.
// Mesh: unit-diameter sphere (radius 0.5). Tail (stretch) grows along +Z.
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://tools/water_lab/hydrosphere/construct/hc_common.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

// absorption per unit thickness (red goes first, so deep water is blue-green)
uniform vec3 absorb_coef = vec3(0.62, 0.34, 0.2);
uniform float density = 1.45;
uniform vec3 scatter_col : source_color = vec3(0.16, 0.3, 0.38);
uniform vec3 sky_col : source_color = vec3(0.78, 0.88, 0.97);
uniform vec3 rim_col : source_color = vec3(0.85, 0.95, 1.0);
uniform float refract_strength = 0.075;
uniform float refract_blur = 0.7;
uniform float wobble = 0.04;       // small lumps (script-driven)
uniform float wobble_lo = 0.08;    // large slow wobble (script-driven)
uniform float lumps = 0.035;       // always-on lumpiness
uniform float perfectness : hint_range(0.0, 1.0) = 0.0; // 1 = smooth sphere (idle shape only; hits still ripple)
uniform float flow_speed = 1.2;
uniform float stretch = 0.0;
uniform float rim_glow = 0.55;
uniform float strands = 0.16;
uniform float fade = 1.0;
uniform float seed = 0.0;
uniform vec3 sun_dir = vec3(0.45, 0.74, 0.5);
uniform float glint = 2.5;
uniform float spark = 0.35;
uniform float dip = 0.0;
uniform float merge_bump = 0.0;
uniform float absorb_rate = 14.0;
uniform float time = 0.0;          // accumulated delta, set by the script

uniform vec4 hits[4];
uniform float ice = 0.0;
uniform float charge = 0.0;
uniform float gulp = 0.0;

varying vec3 obj_n;

// radial displacement of the unit direction n (fraction of the radius)
float shape_h(vec3 n, float t) {
	float big = wb_noise(n * 1.25 + vec3(t * 0.32, -t * 0.22, seed)) - 0.5;
	float big2 = wb_noise(n * 1.9 - vec3(t * 0.21, seed * 0.7, t * 0.27)) - 0.5;
	// lumps: two smooth octaves only (more read as crumpled foil, not water)
	float lump = wb_noise(n * 2.7 + vec3(seed, t * 0.75, -t * 0.5)) - 0.5;
	lump += (wb_noise(n * 4.4 - vec3(t * 0.5, seed, t * 0.6)) - 0.5) * 0.35;
	return ((big * 1.4 + big2 * 0.8) * wobble_lo * 1.6 + lump * 2.2 * (wobble * 1.4 + lumps)) * (1.0 - perfectness);
}

void vertex() {
	vec3 n = normalize(VERTEX);
	float t = time * flow_speed + seed * 13.0;
	// displaced surface + its normal from two nearby displaced points
	vec3 ax = abs(n.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 t1 = normalize(cross(n, ax));
	vec3 t2 = cross(n, t1);
	float e = 0.05;
	vec3 na = normalize(n + t1 * e);
	vec3 nb = normalize(n + t2 * e);
	vec3 p0 = n * (1.0 + shape_h(n, t));
	vec3 pa = na * (1.0 + shape_h(na, t));
	vec3 pb = nb * (1.0 + shape_h(nb, t));
	vec3 sn = normalize(cross(pa - p0, pb - p0));
	if (dot(sn, n) < 0.0) {
		sn = -sn;
	}
	vec3 p = p0 * 0.5;
	vec3 tilt = vec3(0.0);
	if (merge_bump > 0.0) {
		for (int i = 0; i < 6; i++) {
			float tc = time * absorb_rate / 6.0 + float(i) / 6.0 + seed;
			float cell = floor(tc);
			float a = fract(tc);
			float hz = fract(sin(cell * 12.9898 + float(i) * 78.233) * 43758.545) * 2.0 - 1.0;
			float hp = fract(sin(cell * 39.346 + float(i) * 11.135) * 24634.633) * TAU;
			vec3 sd = vec3(sqrt(1.0 - hz * hz) * cos(hp), hz, sqrt(1.0 - hz * hz) * sin(hp));
			float ang = acos(clamp(dot(n, sd), -1.0, 1.0));
			float bump = exp(-ang * ang / 0.06) * (1.0 - a) * smoothstep(0.0, 0.15, a);
			float rd = (ang - a * 1.2) * 5.0;
			float ring = sin(rd * 2.8) * exp(-rd * rd) * (1.0 - a);
			float h = merge_bump * (bump * 0.9 + ring * 0.35);
			p += n * 0.5 * h;
			tilt += (n - sd) * h * 2.0;
		}
	}
	// hit flinch: dent + a ripple ring running round to the far side
	for (int i = 0; i < 4; i++) {
		float age = hits[i].w;
		float amp = length(hits[i].xyz);
		if (age < 0.0 || amp < 1e-4) {
			continue;
		}
		vec3 hd = hits[i].xyz / amp;
		float ang = acos(clamp(dot(n, hd), -1.0, 1.0));
		float dent = -amp * exp(-ang * ang / 0.35) * exp(-age / 0.16) * cos(age * 16.0);
		float front = age * 4.2;                       // radians per second
		float rd = (ang - front) * 3.0;
		float ring = amp * 0.45 * sin(rd * 3.0) * exp(-rd * rd) * exp(-age / 0.45);
		float h = dent + ring;
		p += n * 0.5 * h;
		tilt += (n - hd) * h * 1.5;
	}
	p.y -= dip * (1.0 - smoothstep(0.0, 0.42, length(p.xz))) * smoothstep(-0.1, 0.3, n.y);
	float rag = wb_noise(vec3(n.x * 4.0, n.y * 4.0, t * 2.5));
	float zs = 1.0 + stretch * (1.4 + 2.2 * rag);
	p.z = p.z > 0.0 ? p.z * zs : p.z * (1.0 - stretch * 0.15);
	float pinch = smoothstep(0.0, 0.5 * zs, p.z);
	p.xy *= 1.0 - stretch * 1.4 * pow(pinch, 1.5);
	VERTEX = p;
	vec3 nn = sn;
	if (n.z > 0.0) {
		nn.z /= zs;
		nn.xy *= 1.0 + stretch * 1.2 * pinch;
	}
	NORMAL = normalize(nn + tilt);
	obj_n = n;
}

void fragment() {
	float t = time * flow_speed * (1.0 + gulp) + seed * 13.0;
	// fine surface ripple: small normal perturbation from a flowing fbm
	vec3 q = obj_n * 2.2 + vec3(0.0, -t * 0.6, t * 0.35);
	float e = 0.09;
	float n0 = wb_fbm(q);
	vec3 g = vec3(wb_fbm(q + vec3(e, 0.0, 0.0)) - n0,
			wb_fbm(q + vec3(0.0, e, 0.0)) - n0,
			wb_fbm(q + vec3(0.0, 0.0, e)) - n0) / e;
	vec3 N = normalize(NORMAL + (VIEW_MATRIX * (MODEL_MATRIX * vec4(g, 0.0))).xyz * 0.035);
	float ndv = clamp(dot(N, VIEW), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	// path length through a sphere ~ ndv; the middle is the thick part
	float thick = ndv;

	// REFRACTION: one screen read; the offset grows toward the silhouette (a lens)
	vec2 off = vec2(N.x, -N.y) * refract_strength * (0.55 + 0.9 * (1.0 - ndv));
	vec3 refr = wb_refract(screen_tex, depth_tex, SCREEN_UV, off, -VERTEX.z, INV_PROJECTION_MATRIX, refract_blur);
	// flattened into the puddle (dip) it is thin water: clearer
	vec3 trans = exp(-absorb_coef * density * (1.0 - 0.45 * gulp) * (1.0 - 0.9 * dip) * (0.35 + 1.9 * thick));
	vec3 body = refr * trans * (1.0 + 0.2 * gulp) + scatter_col * (1.0 - trans.g) * 0.35;

	// STRANDS: thin wispy filaments flowing over the skin, strongest off-centre
	vec3 sq = obj_n * vec3(2.0, 3.2, 2.0) + vec3(t * 0.15, -t * 0.42, -t * 0.1);
	float f1 = wb_fbm(sq);
	float f2 = wb_fbm(sq * 1.7 + vec3(4.1, t * 0.2, 1.3));
	float s1 = pow(1.0 - clamp(abs(f1 - 0.5) * 16.0, 0.0, 1.0), 3.0);
	float s2 = pow(1.0 - clamp(abs(f2 - 0.5) * 20.0, 0.0, 1.0), 3.0);
	float wisp = (s1 + 0.6 * s2) * (0.3 + 0.7 * pow(1.0 - ndv, 1.5));

	// sky sheen on upward-facing skin, thin rim at the silhouette
	vec3 Nw = normalize((INV_VIEW_MATRIX * vec4(N, 0.0)).xyz);
	float up = 0.5 + 0.5 * Nw.y;
	vec3 refl = sky_col * (fres * (0.55 + 0.45 * up) + pow(1.0 - ndv, 2.5) * 0.08 * up);
	vec3 rim = rim_col * (pow(1.0 - ndv, 7.0) * rim_glow + smoothstep(0.9, 0.99, 1.0 - ndv) * rim_glow * 0.5);
	vec3 L = normalize((VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz);
	vec3 R = reflect(-VIEW, N);
	float gl = pow(max(dot(R, L), 0.0), 500.0) * glint;
	float sp = pow(max(dot(N, normalize(vec3(0.35, 0.45, 0.82))), 0.0), 80.0) * spark;
	vec3 em = body * (1.0 - fres) + refl + rim + rim_col * wisp * strands * (1.0 + gulp)
			+ vec3(1.0, 0.98, 0.95) * (gl + sp);
	vec3 alb = vec3(0.0);
	float rough = 0.08;

	// FROST: rime creeps over the skin in patches; the water goes cold and pale
	if (ice > 0.001) {
		float rn = wb_fbm(obj_n * 5.0 + seed) * 0.65 + wb_noise(obj_n * 23.0) * 0.35;
		float rime = smoothstep(1.0 - ice * 0.45, 1.08 - ice * 0.45, rn + 0.25 * (1.0 - ndv));
		vec3 cold = mix(em, em * vec3(0.8, 0.95, 1.1) + vec3(0.12, 0.18, 0.24) * ice, ice);
		em = mix(cold, vec3(0.32, 0.4, 0.46), rime * 0.6);
		em += vec3(0.5, 0.75, 1.0) * pow(1.0 - ndv, 3.0) * ice * 0.45;
		alb = vec3(0.8, 0.88, 0.95) * rime * 0.3;
		rough = mix(rough, 0.7, rime);
	}
	// LIGHTNING: filaments of charge crawl through the water
	if (charge > 0.001) {
		vec3 on = obj_n;
		float tt = time * 7.0;
		float c1 = wb_fbm(on * 3.0 + vec3(tt, -tt * 0.7, tt * 0.4));
		float c2 = wb_fbm(on * 5.5 - vec3(tt * 0.6, tt, -tt * 0.3) + 9.0);
		float fil = pow(1.0 - clamp(abs(c1 - 0.5) * 8.0, 0.0, 1.0), 3.0)
				+ 0.6 * pow(1.0 - clamp(abs(c2 - 0.5) * 9.0, 0.0, 1.0), 3.0);
		vec3 ec = vec3(0.55, 0.72, 1.0);
		em += ec * (fil * 1.5 * charge * (0.4 + 0.6 * thick) + charge * 0.12 * thick);
		em += vec3(0.8, 0.88, 1.0) * pow(1.0 - ndv, 2.0) * charge * 0.35;
	}
	EMISSION = em;
	ALBEDO = alb;
	ROUGHNESS = rough;
	SPECULAR = 0.5;
	METALLIC = 0.0;
	NORMAL = N;
	ALPHA = fade;
}
