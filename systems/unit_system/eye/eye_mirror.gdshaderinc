// What a perfect mirror on the eye shows: the sky where the face is not in the way, and each lamp as the disc it is.
// the face as it is now, in the socket's space, from eye_shade.gd: its points, its triangles by point, and the tree of boxes round them
uniform sampler2D face_points : filter_nearest, repeat_disable;
uniform sampler2D face_triangles : filter_nearest, repeat_disable;
uniform sampler2D face_boxes : filter_nearest, repeat_disable;
uniform int boxes = 0;
uniform mat3 eye_turned = mat3(1.0); // from the eye's own space to the socket's
uniform float lamp_wide = 0.1745; // a lamp's radius as seen from here, in radians: Godot does not tell a shader
varying float open_sky;

vec4 nth(sampler2D list, int i) {
	return texelFetch(list, ivec2(i & 63, i >> 6), 0);
}

bool meets(int triangle, vec3 at, vec3 way) {
	vec3 corners = nth(face_triangles, triangle).xyz;
	vec3 p = nth(face_points, int(corners.x)).xyz;
	vec3 u = nth(face_points, int(corners.y)).xyz - p;
	vec3 v = nth(face_points, int(corners.z)).xyz - p;
	vec3 h = cross(way, v);
	float flat_ = dot(u, h);
	if (abs(flat_) < 1e-9) {
		return false;
	}
	vec3 from = at - p;
	float s = dot(from, h) / flat_;
	vec3 q = cross(from, u);
	float t = dot(way, q) / flat_;
	return s >= -0.001 && t >= -0.001 && s + t <= 1.001 && dot(v, q) / flat_ > 0.02;
}

bool face_in_way(vec3 at, vec3 way) {
	vec3 by = 1.0 / mix(way, vec3(1e-7), lessThan(abs(way), vec3(1e-7)));
	int i = 0;
	for (int tried = 0; tried < boxes; tried++) {
		if (i >= boxes) {
			break;
		}
		vec4 low = nth(face_boxes, i * 2);
		vec4 high = nth(face_boxes, i * 2 + 1);
		vec3 a = (low.xyz - at) * by;
		vec3 b = (high.xyz - at) * by;
		vec3 enters = min(a, b);
		vec3 leaves = max(a, b);
		if (min(leaves.x, min(leaves.y, leaves.z)) < max(max(enters.x, 0.02), max(enters.y, enters.z))) {
			i = int(low.w);
			continue;
		}
		if (high.w >= 0.0) {
			int first = int(high.w) >> 3;
			int many = int(high.w) & 7;
			for (int k = 0; k < many; k++) {
				if (meets(first + k, at, way)) {
					return true;
				}
			}
		}
		i++;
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

// The usual highlight of a slightly rough surface, which fades outwards: Trowbridge and Reitz's spread of its slopes (GGX) with Smith's
// shadowing (Heitz 2014), for each unit of light, before the surface's own share (Fresnel).
float lamp_spread(vec3 normal, vec3 view, vec3 light, float rough) {
	float a2 = pow(max(rough, 0.01), 4.0);
	float n_l = clamp(dot(normal, light), 0.0, 1.0);
	float n_v = max(dot(normal, view), 1e-4);
	float n_h = clamp(dot(normal, normalize(view + light)), 0.0, 1.0);
	float below = n_h * n_h * (a2 - 1.0) + 1.0;
	float slopes = a2 / (PI * below * below);
	float hidden = 0.5 / max(n_l * sqrt(n_v * n_v * (1.0 - a2) + a2) + n_v * sqrt(n_l * n_l * (1.0 - a2) + a2), 1e-5);
	return slopes * hidden * n_l;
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
