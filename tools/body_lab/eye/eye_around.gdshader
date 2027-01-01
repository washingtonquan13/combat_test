shader_type canvas_item;
render_mode unshaded, blend_disabled;
// From eye_horizon.gdshader's picture, for each point of the eyeball: in alpha how much of the light from all round comes straight in;
// in red whether a sheet of the face lies inside the ball there, which the light within cannot cross.
#include "eye_past_lids.gdshaderinc"
uniform sampler2D faces : filter_nearest, repeat_disable; // as in eye_horizon.gdshader
uniform int count = 0;
const float DEEP = 0.35; // how far in to look, in radii: 4 mm, past which little of the light gets

bool sheet_beneath(vec3 at) {
	int wide = textureSize(faces, 0).x / 3;
	for (int i = 0; i < count; i++) {
		ivec2 cell = ivec2(i % wide * 3, i / wide);
		vec3 p = texelFetch(faces, cell, 0).xyz;
		vec3 u = texelFetch(faces, cell + ivec2(1, 0), 0).xyz - p;
		vec3 v = texelFetch(faces, cell + ivec2(2, 0), 0).xyz - p;
		vec3 h = cross(-at, v);
		float flat_ = dot(u, h);
		if (abs(flat_) < 1e-9) {
			continue;
		}
		vec3 from = at - p;
		float s = dot(from, h) / flat_;
		vec3 q = cross(from, u);
		float t = dot(-at, q) / flat_;
		float deep = dot(v, q) / flat_;
		if (s >= 0.0 && t >= 0.0 && s + t <= 1.0 && deep > 0.0 && deep < DEEP) {
			return true;
		}
	}
	return false;
}

void fragment() {
	vec3 n = map_to_round(UV);
	float open = 0.0;
	for (int k = 0; k < 16; k++) {
		vec2 free = free_between(UV, k);
		vec2 share = sin(free) * sin(free); // of the light from all round, what comes from below each
		open += (share.y - share.x) / 16.0;
	}
	COLOR = vec4(vec3(sheet_beneath(n) ? 1.0 : 0.0), open);
}
