shader_type particles;
// Water bolt FORM: a few spiralling streams flow into the emitter origin.
// Each particle is a segment of its stream stretched to span the gap to its
// neighbours, so the stream draws as one continuous tapered ribbon. Position is analytic in the particle's age (age += DELTA /
// LIFETIME), so it is frame-rate independent. Draw mesh: water_drop sphere.
render_mode disable_velocity, disable_force;

uniform float start_radius = 1.5;
uniform float spin = 0.8;          // radians turned over the life (sign alternates per arm)
uniform vec3 fwd = vec3(1.0, 0.0, 0.0);   // horizontal cast direction
uniform int arms = 4;
uniform float stream_width = 0.025;
uniform float seg_back = 0.12;    // stream length each particle spans (in age units)
uniform float size_min = 1.0;
uniform float size_max = 2.2;
uniform float seed = 0.0;

float h1(uint n) {
	n = (n << 13u) ^ n;
	n = n * (n * n * 15731u + 789221u) + 1376312589u;
	return float(n & 0x7fffffffu) / float(0x7fffffff);
}

vec3 rot(vec3 v, vec3 k, float a) {
	return v * cos(a) + cross(k, v) * sin(a) + k * dot(k, v) * (1.0 - cos(a));
}

vec3 path(float s, vec4 c, vec4 u) {
	float arm = c.x;
	// start bearings spread over the front +-65 deg around fwd
	float th = atan(fwd.z, fwd.x) + ((arm + 0.5) / float(arms) - 0.5) * 1.75 + (u.x - 0.5) * 0.06;
	// streams come from above the cast point and the sides, never the floor
	float ph = 0.25 + fract(sin(arm * 12.9 + seed) * 43758.5) * 0.75;
	vec3 d0 = vec3(cos(th) * cos(ph), sin(ph), sin(th) * cos(ph));
	vec3 ax = normalize(vec3(0.15, 1.0, 0.1));
	vec3 d = rot(d0, ax, spin * s * (mod(arm, 2.0) < 0.5 ? 1.0 : -1.0));
	float r = start_radius * pow(1.0 - s, 1.35);
	vec3 side = normalize(cross(d, ax) + vec3(1e-4));
	vec3 off = (side * (u.y - 0.5) + cross(d, side) * (u.z - 0.5)) * 0.6 * stream_width * (1.0 - s);
	return u.w * vec3(0.0) + d * r + off;
}

void start() {
	{
		uint b = INDEX * 7919u + RANDOM_SEED;
		CUSTOM = vec4(float(INDEX % uint(arms)), 0.0, mix(size_min, size_max, h1(b + 3u)), 0.0);
		USERDATA1 = vec4(EMISSION_TRANSFORM[3].xyz, 0.0);
		USERDATA2 = vec4(h1(b), h1(b + 1u), h1(b + 2u), 0.0);
		COLOR = vec4(1.0, 1.0, 1.0, 0.0);
	}
}

void process() {
	CUSTOM.y += DELTA / LIFETIME;
	float s = clamp(CUSTOM.y, 0.0, 1.0);
	if (CUSTOM.y >= 1.0) {
		ACTIVE = false;
	}
	vec3 p = path(s, CUSTOM, USERDATA2);
	vec3 p0 = path(max(s - seg_back, 0.0), CUSTOM, USERDATA2);
	vec3 p2 = path(min(s + 0.012, 1.0), CUSTOM, USERDATA2);
	vec3 dv = p2 - p0;
	vec3 y = length(dv) > 1e-5 ? normalize(dv) : vec3(0.0, 1.0, 0.0);
	vec3 x = normalize(cross(y, abs(y.y) > 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0)));
	vec3 z = cross(x, y);
	// width tapers: hair-thin far out, thickest as it joins the ball
	float sz = CUSTOM.z * mix(0.35, 1.0, smoothstep(0.0, 0.8, s)) * smoothstep(0.0, 0.12, s);
	// segment spans p0..p2 (mesh is 0.052 tall at scale 1), overlapping its neighbours
	float len = length(dv) * 1.3;
	float yl = max(len / 0.052, sz);
	TRANSFORM = mat4(vec4(x * sz, 0.0), vec4(y * yl, 0.0), vec4(z * sz, 0.0),
			vec4(USERDATA1.xyz + 0.5 * (p0 + p2), 1.0));
	COLOR = vec4(1.0, 1.0, 1.0, smoothstep(0.0, 0.15, s) * (1.0 - smoothstep(0.92, 1.0, s)));
}
