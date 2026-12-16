// caustics.mat: BasicColour caustics + Shimmer (screen distortion), lighting off.
// The engine's Shimmer pass offsets the scene by (rg - 0.5) x alpha; the strength is not in the data,
// so `strength` here is a chosen value (approximation).
shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float strength = 0.06;

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	vec4 c = texture(tex, UV * vec2(2.0, 1.0));
	float rim = clamp(dot(NORMAL, normalize(-VERTEX)), 0.0, 1.0);
	vec2 off = (c.rg - 0.5) * 2.0 * v_alpha * c.a * strength * rim;
	ALBEDO = textureLod(screen_tex, SCREEN_UV + off, 0.0).rgb;
	ALPHA = clamp(v_alpha * 4.0, 0.0, 1.0) * smoothstep(0.0, 0.3, rim);
}
