// How much of a lamp's disc a point of the eyeball sees past the face.
#include "eye_round.gdshaderinc"
uniform sampler2D horizon : filter_linear, repeat_disable; // eye_horizon.gdshader

// where the free part begins and ends, as angles from the surface
vec2 free_between(vec2 uv, int k) {
	vec2 half_texel = vec2(2.0, 1.0) / vec2(textureSize(horizon, 0));
	uv = clamp(uv, half_texel, 1.0 - half_texel);
	int tile = k / 2;
	vec4 two = textureLod(horizon, (uv + vec2(float(tile % 4), float(tile / 4))) / vec2(4.0, 2.0), 0.0);
	return (k % 2 == 0 ? two.xy : two.zw) * 0.5 * PI;
}

float disc_above(float high, float line, float wide) {
	float over = clamp((high - line) / max(wide, 1e-4), -1.0, 1.0);
	return 0.5 + (over * sqrt(1.0 - over * over) + asin(over)) / PI;
}

float past_lids(vec3 point, vec3 lamp, float wide) {
	vec3 n = normalize(point);
	vec3 a;
	vec3 b;
	round_frame(n, a, b);
	float turn = atan(dot(lamp, b), dot(lamp, a)) / TAU * 16.0 - 0.5;
	turn += turn < 0.0 ? 16.0 : 0.0;
	int k = int(turn);
	vec2 uv = round_to_map(n);
	vec2 open = mix(free_between(uv, k % 16), free_between(uv, (k + 1) % 16), fract(turn));
	float high = asin(clamp(dot(lamp, n), -1.0, 1.0));
	// nothing is above straight up: a free part that goes that far has no end there
	float end = open.y > 0.499 * PI ? 0.0 : disc_above(high, open.y, wide);
	return max(disc_above(high, open.x, wide) - end, 0.0);
}
