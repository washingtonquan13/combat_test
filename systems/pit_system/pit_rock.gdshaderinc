// Bare rock from noise, for the pit's walls and its lip.
float f_hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec3 f_noise(vec2 p) { // value noise with its own exact slope
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0), du = 30.0 * f * f * (f * (f - 2.0) + 1.0);
	float a = f_hash(i), b = f_hash(i + vec2(1, 0)), c = f_hash(i + vec2(0, 1)), d = f_hash(i + vec2(1, 1));
	return vec3(a + (b - a) * u.x + (c - a) * u.y + (a - b - c + d) * u.x * u.y,
		du * (vec2(b - a, c - a) + (a - b - c + d) * u.yx));
}
float rock(vec3 p) { float a = 0.0, s = 0.5; for (int i = 0; i < 5; i++) { a += s * mix(f_noise(p.xy + p.z * 1.7).x, f_noise(p.zy + p.x * 1.3 + 7.0).x, 0.5); p *= 2.1; s *= 0.5; } return a; }

void rock_surface(vec3 w, mat4 view, inout vec3 normal, out vec3 colour) {
	vec3 p = w * 2.6;
	float r = rock(p), e = 0.03;
	vec3 g = vec3(rock(p + vec3(e, 0.0, 0.0)) - r, rock(p + vec3(0.0, e, 0.0)) - r, rock(p + vec3(0.0, 0.0, e)) - r) / e;
	normal = normalize(normal - (view * vec4(g * 0.8, 0.0)).xyz);
	colour = mix(vec3(0.05, 0.04, 0.035), vec3(0.30, 0.25, 0.20), smoothstep(0.25, 0.75, r)) * (0.8 + 0.2 * sin(w.y * 9.0 + r * 8.0));
}
