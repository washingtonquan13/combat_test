shader_type particles;
// Water orb FORM: streams of water climb from a ring on the ground and spiral
// up into the orb. Same segment idea as the bolt's gather: each particle is a
// piece of its stream stretched over the gap to its neighbours, so a stream
// reads as one continuous ribbon. Position is analytic in age (frame-rate
// independent). Emitter origin = orb centre. Draw mesh: water_drop sphere.
render_mode disable_velocity, disable_force;

uniform float ground_rel = -2.7;   // ground height relative to the orb centre
uniform float ring_radius = 1.6;   // where the streams leave the ground
uniform float orb_radius = 0.6;    // where they end (just inside the surface)
uniform float spin = 2.2;          // radians turned on the way up
uniform int arms = 5;
uniform float stream_width = 0.02;
uniform float seg_back = 0.1;
uniform float size_min = 0.7;
uniform float size_max = 1.3;
uniform float seed = 0.0;

float h1(uint n) {
	n = (n << 13u) ^ n;
	n = n * (n * n * 15731u + 789221u) + 1376312589u;
	return float(n & 0x7fffffffu) / float(0x7fffffff);
}

vec3 path(float s, vec4 c, vec4 u) {
	float arm = c.x;
	float th = (arm + fract(sin(arm * 7.3 + seed) * 951.7) * 0.5) / float(arms) * TAU + spin * s;
	// leaves the ground wide, swings in and climbs; the climb is quick at the
	// end so streams arrive from below and the sides
	float r = mix(ring_radius, orb_radius * 0.85, pow(s, 0.8));
	float y = mix(ground_rel, -orb_radius * 0.3, smoothstep(0.0, 1.0, s));
	vec3 p = vec3(cos(th) * r, y, sin(th) * r);
	vec3 side = vec3(-sin(th), 0.0, cos(th));
	p += (side * (u.y - 0.5) + vec3(0.0, u.z - 0.5, 0.0)) * stream_width * 0.6;
	return p;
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
	vec3 p0 = path(max(s - seg_back, 0.0), CUSTOM, USERDATA2);
	vec3 p2 = path(min(s + 0.012, 1.0), CUSTOM, USERDATA2);
	vec3 dv = p2 - p0;
	vec3 y = length(dv) > 1e-5 ? normalize(dv) : vec3(0.0, 1.0, 0.0);
	vec3 x = normalize(cross(y, abs(y.y) > 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0)));
	vec3 z = cross(x, y);
	// thin where it leaves the ground, fuller as it joins the orb
	float sz = CUSTOM.z * mix(0.4, 1.0, smoothstep(0.0, 0.9, s)) * smoothstep(0.0, 0.08, s);
	float yl = max(length(dv) * 1.3 / 0.052, sz);
	TRANSFORM = mat4(vec4(x * sz, 0.0), vec4(y * yl, 0.0), vec4(z * sz, 0.0),
			vec4(USERDATA1.xyz + 0.5 * (p0 + p2), 1.0));
	COLOR = vec4(1.0, 1.0, 1.0, smoothstep(0.0, 0.1, s) * (1.0 - smoothstep(0.93, 1.0, s)));
}
