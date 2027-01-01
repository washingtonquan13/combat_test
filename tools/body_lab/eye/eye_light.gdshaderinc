// How much of its surroundings a point of the ball sees past the lids (eye_shade.gd), by direction from the ball's middle.
uniform sampler2D lid_shade : hint_default_white, filter_linear, repeat_disable;
// Is a sheet of the face inside the ball here? Blender's light cannot cross it: what goes in on one side does not come out on the other.
float sheet_under(vec2 map) {
	return textureLod(lid_shade, map, 0.0).r;
}
float under_lids(vec3 at) {
	vec3 way = normalize(at);
	float out_from_front = min(acos(clamp(way.z, -1.0, 1.0)) / 1.7453293, 1.0) * 0.5;
	vec2 flat_way = way.xy / max(length(way.xy), 1e-5) * out_from_front;
	return texture(lid_shade, vec2(0.5 + flat_way.x, 0.5 - flat_way.y)).a;
}
