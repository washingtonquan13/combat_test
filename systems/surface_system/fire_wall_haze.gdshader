shader_type spatial;
// The Wall of Fire's heat haze: camera-facing sheets that redraw what is
// behind them with a rising, wobbling offset. Drawn before the flames
// (lower priority), so the fire stays sharp and the world behind and above
// it shimmers. Each sheet comes and goes with the fire under it (colour =
// lit at, died at; fire_wall_presence.gdshaderinc).
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D smoke_noise : repeat_enable, filter_linear_mipmap;
uniform float strength = 0.006;
uniform float rise_speed = 1.4;

#include "res://systems/surface_system/fire_wall_presence.gdshaderinc"

// Shimmer on `clock` (the presence include's) rather than TIME, so a
// burning ground's pause and time scale hold it (fire_ground.gd).
uniform bool use_clock = false;

varying vec2 sheet_uv;
varying vec3 world_pos;
varying float presence;

void vertex() {
	vec3 up = normalize(MODEL_MATRIX[1].xyz);
	float height = length(MODEL_MATRIX[1].xyz);
	float width = length(MODEL_MATRIX[0].xyz);
	vec3 foot = MODEL_MATRIX[3].xyz;
	vec3 to_camera = CAMERA_POSITION_WORLD - foot;
	vec3 flat_to_camera = normalize(to_camera - up * dot(to_camera, up));
	vec3 right = normalize(cross(up, flat_to_camera));
	sheet_uv = vec2(VERTEX.x + 0.5, VERTEX.y);
	presence = fire_wall_presence(COLOR.rg);
	vec3 world = foot + right * VERTEX.x * width + up * VERTEX.y * height;
	world_pos = world;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
}

void fragment() {
	vec2 q = vec2(dot(world_pos.xz, vec2(0.7, 0.7)), world_pos.y);
	vec2 s = q * vec2(1.1, 0.7) + vec2(0.0, -(use_clock ? clock : TIME) * rise_speed * 0.7);
	vec2 n = vec2(texture(smoke_noise, s).r, texture(smoke_noise, s * 1.37 + 0.41).r) - 0.5;
	float u = sheet_uv.x;
	float v = sheet_uv.y;
	float mask = smoothstep(0.0, 0.25, u) * smoothstep(1.0, 0.75, u) * smoothstep(0.0, 0.2, v) * smoothstep(1.0, 0.55, v);
	mask *= presence;
	vec2 offset = n * strength * mask;
	ALBEDO = textureLod(screen_texture, SCREEN_UV + offset, 0.0).rgb;
	ALPHA = mask;
}
