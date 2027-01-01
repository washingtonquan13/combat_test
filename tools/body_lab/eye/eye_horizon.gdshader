shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Round each point of the eyeball, in 16 directions, which part of the quarter circle from the surface to straight up is free of the
// face: where it begins and where it ends (the widest part, if there are several). Every triangle of the face covers a stretch of it; all stretches together are what is shut.
// Two directions to each of eight tiles, four by two.
#include "eye_round.gdshaderinc"
#include "eye_dome.gdshaderinc"
uniform sampler2D faces : filter_nearest, repeat_disable; // three points a triangle, in units of the ball's radius from its middle
uniform int count = 0;
uniform int bits = 64;

// Only the face near the eye is given; the rest of the head shuts out what comes from farther behind than an eye can see: 20 degrees.
const float HEAD = -0.342;

// bits `from` up to, not with, `to`
uint stretch(int from, int to) {
	from = clamp(from, 0, 32);
	to = clamp(to, 0, 32);
	if (to <= from) {
		return 0u;
	}
	uint below_to = to == 32 ? 0xFFFFFFFFu : (1u << uint(to)) - 1u;
	return below_to & ~((1u << uint(from)) - 1u);
}

void fragment() {
	vec2 tile = floor(UV * vec2(4.0, 2.0));
	vec3 n = map_to_round(fract(UV * vec2(4.0, 2.0)));
	float first = (tile.x + tile.y * 4.0) * 2.0;
	float out_to = 1.0; // the glass stands out in front of the ball
	if (n.z > 0.72) {
		for (int i = 0; i < halvings; i++) {
			out_to = dome_at(out_to * length(n.xy)).x / n.z;
		}
	}
	vec3 a;
	vec3 b;
	round_frame(n, a, b);
	vec2 way[2];
	uint low_half[2];
	uint high_half[2];
	float highest[2];
	for (int k = 0; k < 2; k++) {
		float turn = (first + float(k) + 0.5) / 16.0 * TAU;
		way[k] = vec2(cos(turn), sin(turn));
		vec3 flat_way = a * way[k].x + b * way[k].y;
		float most = length(vec2(flat_way.z, n.z));
		float begins = most > -HEAD ? clamp(asin(HEAD / most) - atan(flat_way.z, n.z), 0.0, 0.5 * PI) : 0.0;
		float from = sin(begins) * sin(begins);
		highest[k] = from;
		low_half[k] = stretch(0, int(round(from * 64.0)));
		high_half[k] = stretch(0, int(round(from * 64.0)) - 32);
	}
	mat3 to_flat = transpose(mat3(a, b, n));
	int wide = textureSize(faces, 0).x / 3;
	for (int i = 0; i < count; i++) {
		ivec2 at = ivec2(i % wide * 3, i / wide);
		vec3 p[3];
		p[0] = to_flat * (texelFetch(faces, at, 0).xyz - n * out_to);
		p[1] = to_flat * (texelFetch(faces, at + ivec2(1, 0), 0).xyz - n * out_to);
		p[2] = to_flat * (texelFetch(faces, at + ivec2(2, 0), 0).xyz - n * out_to);
		if (max(p[0].z, max(p[1].z, p[2].z)) <= 0.0) {
			continue;
		}
		for (int k = 0; k < 2; k++) {
			vec3 side_of = vec3(way[k].x * p[0].y - way[k].y * p[0].x, way[k].x * p[1].y - way[k].y * p[1].x, way[k].x * p[2].y - way[k].y * p[2].x);
			float ends[2];
			ends[0] = 0.0;
			ends[1] = 0.0;
			int ahead = 0;
			int behind = 0;
			float ahead_far = 0.0;
			float ahead_high = 0.0;
			float behind_far = 0.0;
			float behind_high = 0.0;
			for (int e = 0; e < 3; e++) {
				int f = (e + 1) % 3;
				if ((side_of[e] < 0.0) != (side_of[f] < 0.0)) {
					vec3 w = mix(p[e], p[f], side_of[e] / (side_of[e] - side_of[f]));
					float out_ = dot(w.xy, way[k]);
					if (out_ >= 0.0) {
						ends[ahead] = max(w.z, 0.0) * w.z / max(out_ * out_ + w.z * w.z, 1e-12);
						ahead_far = out_;
						ahead_high = w.z;
						ahead++;
					} else {
						behind_far = -out_;
						behind_high = w.z;
						behind++;
					}
				}
			}
			if (ahead == 0) {
				continue;
			}
			if (ahead == 1) { // it lies across the way straight up, or straight down
				if (behind == 0 || (ahead_high * behind_far + behind_high * ahead_far) <= 0.0) {
					continue;
				}
				ends[1] = 1.0;
			}
			float from = min(ends[0], ends[1]);
			float to = max(ends[0], ends[1]);
			highest[k] = max(highest[k], to);
			int bit_from = int(round(from * 64.0));
			int bit_to = int(round(to * 64.0));
			low_half[k] |= stretch(bit_from, bit_to);
			high_half[k] |= stretch(bit_from - 32, bit_to - 32);
		}
	}
	vec4 free = vec4(0.0);
	for (int k = 0; k < 2; k++) {
		// the widest free stretch: under an overhang there can be one below it and one above
		int best_from = 0;
		int best_to = 0;
		int begun = 0;
		for (int i = 0; i <= bits; i++) {
			bool shut = i == bits || ((i < 32 ? low_half[k] >> uint(i) : high_half[k] >> uint(i - 32)) & 1u) == 1u;
			if (shut) {
				if (i - begun > best_to - best_from) {
					best_from = begun;
					best_to = i;
				}
				begun = i + 1;
			}
		}
		float from = float(best_from) / 64.0;
		float to = float(best_to) / 64.0;
		if (best_to == 64 && abs(highest[k] - from) < 0.02) {
			from = highest[k]; // the usual case, to the full
		}
		free[k * 2] = asin(sqrt(from)) / (0.5 * PI);
		free[k * 2 + 1] = asin(sqrt(to)) / (0.5 * PI);
	}
	COLOR = free;
}
