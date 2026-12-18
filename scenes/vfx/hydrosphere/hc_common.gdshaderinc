// Water bolt: shared noise + depth helpers. Original code (hash value noise).

float wb_hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.11, 0.17, 0.13));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float wb_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(wb_hash(i), wb_hash(i + vec3(1.0, 0.0, 0.0)), f.x),
			mix(wb_hash(i + vec3(0.0, 1.0, 0.0)), wb_hash(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(wb_hash(i + vec3(0.0, 0.0, 1.0)), wb_hash(i + vec3(1.0, 0.0, 1.0)), f.x),
			mix(wb_hash(i + vec3(0.0, 1.0, 1.0)), wb_hash(i + vec3(1.0, 1.0, 1.0)), f.x), f.y),
		f.z);
}

float wb_fbm(vec3 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 3; i++) {
		s += a * wb_noise(p);
		p = p * 2.03 + vec3(1.7, 9.2, 3.1);
		a *= 0.5;
	}
	return s / 0.875;
}

// View-space linear distance of the opaque scene at a screen uv (Vulkan NDC z 0..1).
float wb_scene_depth(sampler2D dt, vec2 uv, mat4 inv_proj) {
	float d = textureLod(dt, uv, 0.0).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

// Screen-space refraction that refuses to pull colour from geometry in front
// of the water surface (falls back to the unshifted uv).
vec3 wb_refract(sampler2D st, sampler2D dt, vec2 uv, vec2 off, float frag_depth, mat4 inv_proj, float lod) {
	vec2 ruv = clamp(uv + off, vec2(0.001), vec2(0.999));
	if (wb_scene_depth(dt, ruv, inv_proj) < frag_depth) {
		ruv = uv;
	}
	// lod doubles as a small 5-tap blur radius (screen mips alone proved too sharp)
	vec2 px = vec2(lod * 0.0025, lod * 0.0045);
	vec3 c = textureLod(st, ruv, lod).rgb * 0.4;
	c += textureLod(st, ruv + vec2(px.x, px.y * 0.3), lod).rgb * 0.15;
	c += textureLod(st, ruv - vec2(px.x, px.y * 0.3), lod).rgb * 0.15;
	c += textureLod(st, ruv + vec2(-px.x * 0.3, px.y), lod).rgb * 0.15;
	c += textureLod(st, ruv - vec2(-px.x * 0.3, px.y), lod).rgb * 0.15;
	return c;
}
