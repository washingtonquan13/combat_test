// Where the lids' edge is, and how much of its surroundings a point of the ball sees past it.
const int EDGE = 24;
uniform vec3 lid_edge[EDGE]; // round the lids' opening, in ball radii (eye_shade.gd)
uniform int edge_points = 0;

// What a lid hides falls off with the way to its edge. The two numbers are fitted to traced rays on Vitruvian's face, lids open and
// half shut: there this is within 0.1 of them, and the white's colour within 3 to 4 %.
float past_edge(vec3 at) {
	float hidden = 0.0;
	for (int i = 0; i < edge_points; i++) {
		vec3 a = lid_edge[i] - at;
		vec3 b = lid_edge[(i + 1) % edge_points] - at;
		a -= at * dot(a, at);
		b -= at * dot(b, at);
		float far_a = length(a);
		float far_b = length(b);
		float share = acos(clamp(dot(a, b) / max(far_a * far_b, 1e-6), -1.0, 1.0)) / TAU;
		hidden += share * 2.847 * exp(-0.5 * (far_a + far_b) / 0.137);
	}
	return clamp(1.0 - hidden, 0.0, 1.0);
}

// How much light lid_light leaves here. Right at the edge the sum above runs to nothing, where a traced shadow never does: it ends at a third.
float lids_leave(vec3 at, float much) {
	float seen = past_edge(at);
	return mix(1.0, sqrt(seen * seen + 0.1) / sqrt(1.1), much);
}
