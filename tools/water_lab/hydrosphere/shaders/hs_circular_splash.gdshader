// water_circular_splash.mat (unlit, Additive on every emitter that uses it).
// Chain: BasicColour -> NoLighting -> MuddleTex2 muddle_double (freq 1, 0.093 / 0.261) -> SoftAlpha ->
// DarkenTex 1 -> MuddleTex_ByAlpha (freq 1, 0.1 -> 0) -> ZBias 0.125.
shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#define PET_SOFT_FADE
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D muddle2 : filter_linear_mipmap, repeat_enable;
uniform sampler2D flow_tex : filter_linear_mipmap, repeat_enable;

varying float v_alpha;
varying float v_seed;

void vertex() {
	v_alpha = COLOR.a;
	v_seed = INSTANCE_CUSTOM.x;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	float a = v_alpha;
	vec2 uv = UV;
	vec4 m = texture(muddle2, uv + v_seed);
	uv += (m.rg - 0.5) * 0.0932 + (m.a - 0.5) * 0.2609 * (m.rg - 0.5) * 2.0;
	uv += (texture(flow_tex, uv + v_seed).rg - 0.5) * fit_range(clamp(a, 0.0, 1.0), 0.0, 1.0, 0.1, 0.0);
	vec3 c = texture(tex, uv).rgb * 1.0;
	float soft = face == 0 ? soft_fade(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX, 0.2) : 1.0; // flat sprites exempt, see hs_splash
	ALBEDO = c;
	ALPHA = clamp(a * soft, 0.0, 1.0);
}
