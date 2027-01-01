// How high the face stands round each point of the eyeball's surface: drawn by eye_horizon.gdshader from the face as it is now, in 16
// directions, four to each of four tiles. Laid out like eye_light.gdshaderinc's map, by direction from the ball's middle.
const float MAP_EDGE = 1.7453293; // 100 degrees from the front

vec2 round_to_map(vec3 way) {
	float out_from_front = min(acos(clamp(way.z, -1.0, 1.0)) / MAP_EDGE, 1.0) * 0.5;
	vec2 flat_way = way.xy / max(length(way.xy), 1e-5) * out_from_front;
	return vec2(0.5 + flat_way.x, 0.5 - flat_way.y);
}

vec3 map_to_round(vec2 uv) {
	vec2 flat_way = vec2(uv.x - 0.5, 0.5 - uv.y);
	float from_front = length(flat_way) * 2.0 * MAP_EDGE;
	return vec3(flat_way / max(length(flat_way), 1e-6) * sin(from_front), cos(from_front));
}

void round_frame(vec3 n, out vec3 a, out vec3 b) {
	a = normalize(cross(n, abs(n.y) < 0.985 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	b = cross(n, a);
}
