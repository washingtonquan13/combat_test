shader_type spatial;
// The cones. One full-screen quad, drawn after the level: each floor-like
// pixel's world position is rebuilt from depth and turned red if any eye
// sees it: inside that NPC's range and cone (measured from its body, as
// detection measures them) and nearer the eye than what its depth map
// holds in that direction. All eyes merge into one red area, as in BG3.
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled, ambient_light_disabled;

const int MAX_EYES = 8;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D normal_texture : hint_normal_roughness_texture, filter_nearest, repeat_disable;
uniform sampler2D eye_depth[MAX_EYES] : filter_linear, repeat_disable;
uniform mat4 eye_view[MAX_EYES];
uniform mat4 eye_projection[MAX_EYES];
uniform vec3 eye_position[MAX_EYES];
// The NPC's feet: range, facing and the near circle are measured from
// here, the way detection_manager.gd measures them.
uniform vec3 eye_body[MAX_EYES];
uniform vec3 eye_forward[MAX_EYES];
uniform float eye_range[MAX_EYES];
uniform float eye_half_angle_cos[MAX_EYES];
// Within this distance detection ignores facing (proximity_radius).
uniform float eye_proximity[MAX_EYES];
uniform int eye_count = 0;
uniform vec4 tint : source_color = vec4(0.85, 0.08, 0.05, 0.4);
// Along the surface normal, in metres, before the depth test: keeps a
// surface from shadowing itself.
uniform float push = 0.08;
// Only surfaces whose normal points at least this far up are painted:
// the floor, as in BG3, not walls or the bodies standing in the cone.
uniform float min_up = 0.6;

bool seen_by(int i, vec3 world) {
	vec3 from_body = world - eye_body[i];
	if (length(from_body) > eye_range[i]) {
		return false;
	}
	float flat_dist = length(from_body.xz);
	bool close = flat_dist <= eye_proximity[i];
	if (!close && dot(from_body.xz / max(flat_dist, 1e-4), eye_forward[i].xz) < eye_half_angle_cos[i]) {
		return false;
	}
	float dist = length(world - eye_position[i]);
	vec4 clip = eye_projection[i] * eye_view[i] * vec4(world, 1.0);
	vec3 ndc = clip.xyz / max(clip.w, 1e-6);
	if (clip.w <= 0.0 || any(greaterThan(abs(ndc.xy), vec2(1.0)))) {
		// Outside the eye's picture there is nothing to test against:
		// only the near circle behind and beside the NPC counts.
		return close;
	}
	vec2 uv = ndc.xy * 0.5 + 0.5;
	uv.y = 1.0 - uv.y;
	float stored = textureLod(eye_depth[i], uv, 0.0).r * eye_range[i];
	return dist <= stored + 0.02;
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	if (depth <= 0.0) {
		discard;
	}
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 view_pos = view.xyz / view.w;
	vec3 view_normal = normalize(textureLod(normal_texture, SCREEN_UV, 0.0).xyz * 2.0 - 1.0);
	vec3 world = (INV_VIEW_MATRIX * vec4(view_pos, 1.0)).xyz;
	vec3 world_normal = normalize(mat3(INV_VIEW_MATRIX) * view_normal);
	if (world_normal.y < min_up) {
		discard;
	}
	world += world_normal * push;
	bool seen = false;
	for (int i = 0; i < MAX_EYES; i++) {
		if (i >= eye_count) {
			break;
		}
		if (seen_by(i, world)) {
			seen = true;
			break;
		}
	}
	if (!seen) {
		discard;
	}
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
