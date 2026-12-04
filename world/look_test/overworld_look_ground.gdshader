shader_type spatial;

// Bench ground for the overworld look test only: packed earth near the road
// (which runs along Z through the origin), dry grass and bare dirt further
// out, meeting with a broken edge. The real ground is morrow_ground.gdshader.

uniform vec3 packed : source_color = vec3(0.30, 0.25, 0.19);
uniform vec3 dirt : source_color = vec3(0.36, 0.29, 0.20);
uniform vec3 grass_dry : source_color = vec3(0.37, 0.34, 0.21);
uniform vec3 grass_green : source_color = vec3(0.24, 0.28, 0.15);
uniform float road_half = 5.0;

varying vec3 wp;

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	return noise(p) * 0.5 + noise(p * 2.3 + 4.1) * 0.27 + noise(p * 5.1 + 9.7) * 0.15 + noise(p * 11.0 + 2.2) * 0.08;
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wp.xz;
	float broad = fbm(p * 0.07);
	float mid = fbm(p * 0.35 + 13.0);
	float fine = fbm(p * 2.2 + 31.0);
	// Trodden ground: by the road and in front of the wall line (z near 0).
	float trod = max(1.0 - smoothstep(road_half, road_half + 9.0, abs(p.x) + (mid - 0.5) * 8.0),
			1.0 - smoothstep(2.0, 9.0, abs(p.y) + (mid - 0.5) * 6.0));
	float grass = smoothstep(0.42, 0.50, broad * 0.6 + mid * 0.4 + (fine - 0.5) * 0.25) * (1.0 - trod);
	vec3 g = mix(grass_dry, grass_green, smoothstep(0.45, 0.7, fbm(p * 0.12 + 50.0)));
	vec3 col = mix(dirt, packed, trod);
	col *= 0.85 + 0.3 * fine;
	col = mix(col, g * (0.8 + 0.4 * fine), grass);
	ALBEDO = col;
	ROUGHNESS = 0.95;
}
