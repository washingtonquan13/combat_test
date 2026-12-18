// AoE L1 nova_aoe_water: ForegroundAlphaBlend, unlit, flat on the ground.
// Re-expressed from textures/water_dump_01_aoe/nova_aoe_water.mat and the graph
// decodes (notes/siren_parity_ground_post.md); no PoE code. Mat order:
//   BasicColour aoe_ring (mat overrides the slot to srgb false).
//   Collapse_UVs (-2.5, 5).
//   Mask_AlbedoLuminance (centre by alpha, SS(., 0.1), power 0.5).
//   RGBMult_Albedo_HDR (0.7969, 0.8989, 1) x 0.6, 1 degree hue remap.
//   AlbedoAdd_Tex shockwave, by alpha.
//   HeightTerrainProject 0.1 (vertex lift: emitter side).
// ForegroundAlphaBlend's blend state is engine code (not on disk): read as a
// plain alpha blend drawn late, depth-tested, no depth write.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/siren_graphs.gdshaderinc"

uniform sampler2D tex_a : filter_linear_mipmap, repeat_disable;   // aoe_ring (srgb false in the mat)
uniform sampler2D tex_b : filter_linear_mipmap, repeat_enable;    // shockwave (srgb false)
uniform sampler2D tex_c : filter_linear_mipmap, repeat_enable;    // muddle (srgb false)
uniform float clock = 0.0;
uniform vec3 albedo_col = vec3(0.7969165, 0.8989055, 1.0);   // srgb-flagged colour
uniform float albedo_gain = 0.6;
uniform vec2 collapse = vec2(-2.5, 5.0);
uniform vec4 add_col = vec4(0.7969165, 0.9181703, 1.0, 1.5042365);   // srgb-flagged rgb, w multiplier
uniform float add_int = 1.3;
uniform vec2 add_ss = vec2(0.7, 0.4);
uniform vec4 add_muddle = vec4(2.0, 0.025, 0.5, 0.5);   // freq, intensity, scroll

varying vec4 v_col;

void vertex() {
	v_col = COLOR;
}

void fragment() {
	float va = v_col.a;
	vec4 albedo = vec4(0.0);
	// ---- UVSetup: Collapse_UVs (-2.5, 5).
	vec2 uv = UV;
	float f;
	poeg_collapse_uvs(uv, f, va, collapse);
	// ---- Texturing_Init: BasicColour (slot srgb false); Collapse_UVs grey;
	// Mask_AlbedoLuminance (centre FitRange(vc.w; 0.15..0), SS(., 0.1), power 0.5).
	poeg_basiccolour(albedo, uv, v_col, tex_a, false);
	poeg_collapse_uvs_texinit(albedo, f);
	poeg_mask_albedoluminance(albedo, va, 0.1, vec2(0.15, 0.0), 0.5);
	// ---- Texturing: RGBMult_Albedo_HDR (srgb-flagged colour) x 0.6.
	poeg_rgbmult_albedo_hdr(albedo, 0.0, pow(albedo_col, vec3(2.2)), albedo_gain);
	// ---- PreLighting: AlbedoAdd_Tex shockwave on the collapsed uv, muddled, by alpha.
	poeg_albedoadd_tex(albedo, uv, va, clock, vec4(pow(add_col.rgb, vec3(2.2)), add_col.w), add_ss, tex_b,
			add_muddle, tex_c, true, 0.0, add_int, true);
	// HeightTerrainProject alpha x walkability: engine data, read as x 1.
	ALBEDO = albedo.rgb;
	ALPHA = clamp(albedo.a, 0.0, 1.0);
}
