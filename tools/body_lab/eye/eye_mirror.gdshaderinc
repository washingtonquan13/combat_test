// What a perfect mirror on the eye shows: the sky where the face is not in the way, and each lamp as the disc it is.
uniform sampler2D faces : filter_nearest, repeat_disable; // the face's triangles as they are now, in the eye's own space: eye_shade.gd
uniform int count = 0;
uniform float lamp_wide = 0.1745; // a lamp's radius as seen from here, in radians: Godot does not tell a shader
varying float open_sky;

bool face_in_way(vec3 at, vec3 way) {
	int wide = textureSize(faces, 0).x / 3;
	for (int i = 0; i < count; i++) {
		ivec2 cell = ivec2(i % wide * 3, i / wide);
		vec3 p = texelFetch(faces, cell, 0).xyz;
		vec3 u = texelFetch(faces, cell + ivec2(1, 0), 0).xyz - p;
		vec3 v = texelFetch(faces, cell + ivec2(2, 0), 0).xyz - p;
		vec3 h = cross(way, v);
		float flat_ = dot(u, h);
		if (abs(flat_) < 1e-9) {
			continue;
		}
		vec3 from = at - p;
		float s = dot(from, h) / flat_;
		vec3 q = cross(from, u);
		float t = dot(way, q) / flat_;
		if (s >= -0.001 && t >= -0.001 && s + t <= 1.001 && dot(v, q) / flat_ > 0.02) {
			return true;
		}
	}
	return false;
}

float grows(float head_on, float facing) {
	return head_on + (1.0 - head_on) * pow(1.0 - clamp(facing, 0.0, 1.0), 5.0);
}

// The part of Godot's own reflection to take away, so that this much is left: its formula (Lazarov's) is a fit, some way off at 0.
float too_much(float wanted, float specular, float roughness, float facing) {
	vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	float a = min(r.x * r.x, exp2(-9.28 * clamp(facing, 0.0, 1.0))) * r.x + r.y;
	vec2 env = vec2(-1.04, 1.04) * a + r.zw;
	float f0 = 0.16 * specular * specular;
	return 1.0 - clamp(wanted / (env.x * f0 + env.y * clamp(50.0 * f0, 0.0, 1.0)), 0.0, 1.0);
}

// How bright a lamp of this width is where the mirror shows it, for each unit of light it gives.
float lamp_in_mirror(vec3 normal, vec3 view, vec3 light) {
	vec3 way = reflect(-view, normal);
	float off = acos(clamp(dot(way, light), -1.0, 1.0));
	vec3 over = dFdx(way);
	vec3 down_by = dFdy(way);
	float soft = max(sqrt(max(dot(over, over), dot(down_by, down_by))), 1e-4); // how much of the surroundings one pixel shows
	float wide = sin(lamp_wide);
	float part = min(1.0, PI * wide * wide / (soft * soft)); // a pixel that shows more than the lamp is only partly lit by it
	return clamp((lamp_wide - off) / soft + 0.5, 0.0, 1.0) * part / (PI * wide * wide);
}
