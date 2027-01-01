shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;
// Feathers laid on a body, each a strip that bends from its quill. UV2.x = the feather's length in metres, UV2.y = the row
// of points from the quill, 0 to 4, plus the feather's own beat, 0 to 1. feather_air.gd says how the air and the body move.

uniform sampler2D feather_picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D feather_bumps : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D feather_flow : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float roughness = 0.72;
uniform vec3 backlight : source_color = vec3(0.16, 0.11, 0.07);
uniform float softness : hint_range(0.0, 3.0) = 1.0; // how easily they bend

uniform float rows = 4.0; // parts a feather is cut into, quill to tip
uniform float along_picture = 1.0; // -1 where the picture's upright runs from tip to quill

const int PARTS = 7;
uniform vec3 wind = vec3(0.0); // metres a second, in the skeleton's space like all below
uniform float beat = 0.0; // runs on with the wind
uniform vec3 part_from[PARTS]; // each part of the body is a line between two joints
uniform vec3 part_to[PARTS];
uniform vec3 part_move[PARTS]; // metres a second at part_from
uniform vec3 part_spin[PARTS]; // radians a second

vec3 body_moves(vec3 at) {
	vec3 sum = vec3(0.0);
	float all = 0.0;
	for (int i = 0; i < PARTS; i++) {
		vec3 line = part_to[i] - part_from[i];
		vec3 off = at - part_from[i];
		vec3 near = off - line * clamp(dot(off, line) / max(dot(line, line), 1e-6), 0.0, 1.0);
		float share = 1.0 / pow(dot(near, near) + 1e-4, 2.0);
		sum += (part_move[i] + cross(part_spin[i], off)) * share;
		all += share;
	}
	return sum / all;
}

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	float t = floor(UV2.y) / rows;
	float own = fract(UV2.y);
	vec3 out_ = normalize(NORMAL);
	vec3 along = normalize(BINORMAL) * along_picture;
	vec3 aside = normalize(cross(along, out_));
	vec3 air = wind - body_moves(VERTEX);
	float speed = length(air);
	vec3 push = air * (0.02 + speed / 200.0) * softness;
	float force = length(push);
	// Air from the tip gets under a feather, air from the quill lays it flat; the body behind it allows little of that.
	float lift = 0.95 * max(0.0, -dot(push, along)) + 0.45 * dot(push, out_) - 0.12 * max(0.0, dot(push, along));
	float sway = 0.6 * dot(push, aside);
	// A ruffle runs over the coat with the air, and every feather trembles to its own beat.
	float wave = sin(beat * 1.3 - dot(VERTEX, air / max(speed, 0.01)) * 16.0 + own * 1.8);
	float tremble = sin(beat * (3.2 + own * 1.6) + own * 40.0);
	lift += min(force, 0.9) * (0.36 * wave + 0.16 * tremble);
	sway += min(force, 0.9) * 0.2 * sin(beat * (2.1 + own) + own * 25.0);
	lift = lift > 0.0 ? 1.15 * (1.0 - exp(-lift / 1.15)) : max(lift, -0.05);
	sway = clamp(sway, -0.5, 0.5);
	float bent = pow(t, 1.4);
	float l = UV2.x * t;
	float a = lift * bent;
	float b = sway * bent;
	VERTEX += l * (out_ * sin(a) + aside * sin(b) - along * (2.0 - cos(a) - cos(b)));
	NORMAL = normalize(out_ * cos(a) - along * sin(a));
	BINORMAL = normalize(BINORMAL - NORMAL * dot(BINORMAL, NORMAL));
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	vec4 seen = texture(feather_picture, UV);
	ALBEDO = seen.rgb * COLOR.rgb;
	ROUGHNESS = roughness;
	NORMAL_MAP = texture(feather_bumps, UV).rgb;
	vec4 flow = texture(feather_flow, UV);
	ANISOTROPY = 0.6 * flow.a;
	ANISOTROPY_FLOW = flow.rg * 2.0 - 1.0;
	BACKLIGHT = backlight;
	ALPHA = seen.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(feather_picture, 0));
}
