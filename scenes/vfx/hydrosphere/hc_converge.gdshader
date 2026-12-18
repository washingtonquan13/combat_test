shader_type particles;
// Water orb FORM: water condenses out of the air and converges on the orb from
// every direction (above, sides, below). Particles come in streaks of `chain`
// consecutive indices: GPUParticles spawns indices in order, so the followers
// of a streak leave a moment after its head and trail it along the same path,
// each a little thinner -> a tapering liquid streak. Every particle is a
// segment stretched along its own motion; the path accelerates inward
// (s^2.2) so streaks lengthen as they speed up and merge into the surface.
// Position is analytic in the particle's age (frame-rate independent).
// Emitter origin = orb centre. Draw mesh: the bolt's stream drop.
render_mode disable_velocity, disable_force;

uniform float r_min = 1.8;         // where streaks condense (distance from centre)
uniform float r_max = 3.2;
uniform float orb_radius = 0.6;    // where they end (just inside the surface)
uniform float swirl = 0.9;         // radians a streak curls on the way in
uniform int chain = 5;             // particles per streak
uniform float seg_back = 0.06;
uniform float size_min = 0.45;
uniform float size_max = 0.9;
uniform float drop_chance = 0.3;   // fraction of streaks that are lone droplets
uniform float opacity = 0.6;
uniform float seed = 0.0;
uniform float wiggle = 0.06;       // lateral wobble of a streak (m), dies out as it merges

float h1(uint n) {
	n = (n << 13u) ^ n;
	n = n * (n * n * 15731u + 789221u) + 1376312589u;
	return float(n & 0x7fffffffu) / float(0x7fffffff);
}

vec3 rot(vec3 v, vec3 k, float a) {
	return v * cos(a) + cross(k, v) * sin(a) + k * dot(k, v) * (1.0 - cos(a));
}

// USERDATA2: xyz = inbound direction (unit, centre -> start), w = start radius
// USERDATA3: xyz = curl axis, w = curl sign/amount
vec3 path(float s, vec4 u2, vec4 u3) {
	float e = pow(s, 2.2);
	float r = mix(u2.w, orb_radius * 0.8, e);
	vec3 d = rot(u2.xyz, u3.xyz, u3.w * swirl * e);
	vec3 side = normalize(cross(d, u3.xyz) + vec3(1e-4));
	return d * r + side * wiggle * sin(s * 11.0 + u3.w * 7.0) * (1.0 - e);
}

void start() {
	{
		uint k = INDEX % uint(chain);
		uint sid = INDEX / uint(chain);
		// new directions every emission cycle
		uint cyc = uint(floor(TIME / LIFETIME + 0.5));
		uint b = sid * 7919u + cyc * 104729u + uint(seed * 1000.0);
		float z = h1(b) * 2.0 - 1.0;
		float ph = h1(b + 1u) * TAU;
		vec3 d = vec3(sqrt(1.0 - z * z) * cos(ph), z, sqrt(1.0 - z * z) * sin(ph));
		vec3 t = normalize(cross(d, abs(d.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
		vec3 ax = rot(t, d, h1(b + 2u) * TAU);
		USERDATA2 = vec4(d, mix(r_min, r_max, h1(b + 3u)));
		USERDATA3 = vec4(ax, h1(b + 4u) * 2.0 - 1.0);
		bool lone = h1(b + 5u) < drop_chance;
		float taper = 1.0 - float(k) / float(chain) * 0.8;
		float sz = mix(size_min, size_max, h1(b + 6u)) * taper;
		if (lone) {
			sz = k == 0u ? sz * 1.3 : 0.0;
		}
		CUSTOM = vec4(float(k), 0.0, sz, 0.0);
		USERDATA1 = vec4(EMISSION_TRANSFORM[3].xyz, 0.0);
		COLOR = vec4(1.0, 1.0, 1.0, 0.0);
	}
}

void process() {
	CUSTOM.y += DELTA / LIFETIME;
	float s = clamp(CUSTOM.y, 0.0, 1.0);
	if (CUSTOM.y >= 1.0 || CUSTOM.z <= 0.0) {
		ACTIVE = false;
	}
	vec3 p0 = path(max(s - seg_back, 0.0), USERDATA2, USERDATA3);
	vec3 p2 = path(min(s + 0.01, 1.0), USERDATA2, USERDATA3);
	vec3 dv = p2 - p0;
	vec3 y = length(dv) > 1e-5 ? normalize(dv) : vec3(0.0, 1.0, 0.0);
	vec3 x = normalize(cross(y, abs(y.y) > 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0)));
	vec3 z = cross(x, y);
	// condenses (grows in) and thickens a little as it nears the orb
	float sz = CUSTOM.z * smoothstep(0.0, 0.25, s) * mix(0.7, 1.1, s);
	sz *= 1.0 + 0.25 * sin(s * 23.0 + CUSTOM.x * 2.1 + USERDATA3.w * 5.0);
	float yl = max(length(dv) * 1.2 / 0.052, sz);
	TRANSFORM = mat4(vec4(x * sz, 0.0), vec4(y * yl, 0.0), vec4(z * sz, 0.0),
			vec4(USERDATA1.xyz + 0.5 * (p0 + p2), 1.0));
	COLOR = vec4(1.0, 1.0, 1.0, opacity * smoothstep(0.0, 0.2, s) * (1.0 - smoothstep(0.9, 1.0, s)));
}
