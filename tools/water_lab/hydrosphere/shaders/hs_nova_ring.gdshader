// nova_aoe_water.mat (water_nova.pet, AlphaBlend, flat on the ground).
// Chain: DisableLighting -> BasicColour aoe_ring -> Collapse_UVs (-2.5 -> 5 over alpha) ->
// Mask_AlbedoLuminance (centre 0.15 -> 0 over alpha, steep 0.1, power 0.5) -> RGBMult (1, 1.45, 2) x0.6 ->
// AlbedoAdd_Tex shockwave (colour 1.5 x3, intensity 1.3, smoothstep (0.7, 0.4), muddle 2/0.025, by alpha 0.15..1) ->
// AlbedoAdd_Tex cellnoise (tile 2, scroll 1, colour (1.25, 1.5, 1.5) x3, smoothstep (1, 0.627), muddle 1/2).
shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"
#include "res://tools/water_lab/hydrosphere/shaders/hs_collapse.gdshaderinc"

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D shock : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;
uniform sampler2D muddle : filter_linear_mipmap, repeat_enable;

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	float a = v_alpha;
	vec2 uv = collapse_uvs(UV, a, -2.5, 5.0, 1.0);
	vec3 base = texture(tex, uv).rgb;
	float lum = luma(base);
	float centre = mix(0.15, 0.0, clamp(a, 0.0, 1.0));
	float alpha = clamp(pow(clamp(poe_ss(centre, 0.1, lum), 0.0, 1.0), 0.5), 0.0, 1.0) * a;
	vec3 col = base * vec3(1.0, 1.45, 2.0) * 0.6;
	vec2 suv = UV + (texture(muddle, UV * 2.0).rg - 0.5) * 0.025;
	float sw = poe_ss(0.7, 0.4, clamp(texture(shock, suv).r * 1.3, 0.0, 1.0));
	float by_a = clamp(fit_range(a, 0.15, 1.0, 0.0, 1.0), 0.0, 1.0);
	col += vec3(1.5) * 3.0 * sw * by_a;
	alpha = max(alpha, sw * by_a * a);
	vec2 cuv = UV * 2.0 + vec2(1.0) * TIME * 0.1;
	cuv += (texture(muddle, UV + TIME * 0.05).rg - 0.5) * 2.0 * 0.1;
	col += vec3(1.25, 1.5, 1.5) * 3.0 * poe_ss(1.0, 0.6273, texture(cells, cuv).r) * alpha;
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
