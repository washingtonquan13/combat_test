// energy_waveup.mat on the fx_spherewave03 dome (water_drips.pet, Additive, upright).
// Chain: DisableLighting -> BasicColour energy -> Mask_AlbedoLuminance (centre 1 - alpha, steep 0.8, power 1) ->
// UV_CTRLs (0.5, 0.5) -> Scroll_UVs (-0.15, -1) -> VTX_V_Mask (scale 1.354, move -0.05) ->
// AddGrittyness (albedo power 0.5) -> RGBMult (0.75, 1.25, 1.5) x3.
shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grit : filter_linear_mipmap, repeat_enable;

varying float v_alpha;
varying float v_seed;

void vertex() {
	v_alpha = COLOR.a;
	v_seed = INSTANCE_CUSTOM.x;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	float a = v_alpha;
	vec2 uv = (UV - 0.5) * 1.5 + 0.5;
	uv += vec2(-0.15, -1.0) * TIME + vec2(v_seed);
	vec3 base = texture(tex, uv).rgb;
	float lum = luma(base);
	float m = poe_ss(1.0 - a, 0.8, lum);
	float vm = clamp(4.0 * UV.y * (1.0 - UV.y) * 1.354 - 0.05, 0.0, 1.0);
	vm = vm * vm;
	float g = pow(texture(grit, v_world.xz).a, 0.5);
	ALBEDO = base * g * vec3(0.75, 1.25, 1.5) * 3.0;
	ALPHA = clamp(m * vm * a, 0.0, 1.0);
}
