// marker_ring.mat (exposure_marker.pet, Additive, flat on the ground on the tessellated sprite).
// Chain: DisableLighting -> BasicColour marker_ring -> Collapse_UVs (-5 -> 1 over alpha, offset 0.8) ->
// RGBMult (1.1, 1.65, 2) x1.5 -> MuddleTex_ByAlpha (freq 2, -0.1 -> 0) ->
// AlbedoMulti_Tex noise_caustic_02 (tile 1, scroll 0.25, colour 5, smoothstep (1, 0.65), muddle 1/2) ->
// Mask_Radial (ground projected, freq 0.3, (0.45, 0.85)).
shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"
#include "res://tools/water_lab/hydrosphere/shaders/hs_collapse.gdshaderinc"

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D caustic : filter_linear_mipmap, repeat_enable;
uniform sampler2D muddle : filter_linear_mipmap, repeat_enable;
uniform sampler2D flow_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 centre_world = vec3(0.0);

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	float a = v_alpha;
	vec2 uv = collapse_uvs(UV, a, -5.0, 1.0, 0.8);
	uv += (texture(flow_tex, UV * 2.0).rg - 0.5) * fit_range(clamp(a, 0.0, 1.0), 0.0, 1.0, -0.1, 0.0);
	vec3 col = texture(tex, uv).rgb * vec3(1.1, 1.65, 2.0) * 1.5;
	vec2 cuv = v_world.xz * 1.0 + vec2(0.25) * TIME;
	cuv += (texture(muddle, v_world.xz * 1.0 + vec2(0.5) * TIME).rg - 0.5) * 2.0 * 0.1;
	float cn = texture(caustic, cuv).r;
	col *= vec3(5.0) * poe_ss(1.0, 0.65, cn);
	float dist_units = length(v_world.xz - centre_world.xz) * 100.0;
	float radial = poe_ss(0.45, 0.85, clamp(sin(dist_units * 0.3) * 0.5 + 0.5, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(a * radial, 0.0, 1.0);
}
