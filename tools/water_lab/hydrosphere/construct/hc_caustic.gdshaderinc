// Hydrosphere construct: what sunlight does after passing through the globe.
// A water sphere is a ball lens: its ground footprint (the projected sphere,
// stretched along the light) goes dimmer, because the light that fell there is
// bent inward into a smaller bright focus. The focus has a hot rim (spherical
// aberration caustic) and is filled with a fine rippling net from the wobbling
// surface; faint streaks run from the focus out to the footprint edge.
// Plane-local coords are centred on where the ray through the globe centre lands.
uniform float time = 0.0;
uniform float seed = 0.0;
uniform float strength = 1.0;           // 0..1 globe presence
uniform float radius = 1.1;             // globe radius, metres
uniform vec2 light_axis = vec2(1.0, 0.0); // horizontal direction the light travels
uniform float stretch = 1.35;           // footprint elongation along light_axis
uniform float focus = 0.42;             // focus radius / globe radius

varying vec2 lp;

vec2 c_hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float n_val(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(c_hash2(i).x, c_hash2(i + vec2(1, 0)).x, f.x),
			mix(c_hash2(i + vec2(0, 1)).x, c_hash2(i + vec2(1, 1)).x, f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) {
		s += a * n_val(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return s;
}

// footprint coords in globe radii: x along the light (unstretched), y across
vec2 c_frame() {
	vec2 ax = normalize(light_axis);
	vec2 q = vec2(dot(lp, ax) / stretch, dot(lp, vec2(-ax.y, ax.x)));
	return q / radius;
}

// wobbling radius in globe radii, angle-dependent like the globe surface
float c_rho(vec2 q, float t, float amt) {
	float ang = atan(q.y, q.x);
	vec2 ring = vec2(cos(ang), sin(ang)) * 1.6;
	float w = fbm(ring + vec2(t * 0.35, seed)) - 0.5;
	return length(q) * (1.0 + amt * w);
}

void vertex() {
	lp = VERTEX.xz;
}
