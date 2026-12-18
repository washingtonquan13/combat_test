// PoE flames_render.mat: 0 forcealpha, 1 disablelighting, 2 colour (emitter),
// 3 flipbookrandompick_basic, 4 luminancealpha, 5 disablezwrites, 6 col_rgb_mult,
// 7 muddletex_byalpha (@UVSetup), 8 albedomulti_byalpha, 9 addgrittyness_albedo_tex.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;    // PoE fire_flameFB_05 (2x2), not srgb
uniform sampler2D tex_muddle : filter_linear_mipmap, repeat_enable;  // PoE turbulent_flow, not srgb
uniform sampler2D tex_grit : filter_linear_mipmap, repeat_enable;    // PoE noise_caustic_010, srgb
uniform vec3 col = vec3(1.0, 0.6623256, 0.3023256);                   // PoE: Col_RGB_Mult
uniform float col_mult = 3.0;                                         // PoE: Multiplier

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	float seed = v_cus.z;
	// @UVSetup 7: PoE MuddleTex(turbulent_flow; None; .7; [.2, .2]; 2), variance =
	// FromVertexVariance (INFERRED: RandomSeed); uv = lerp(muddled, uv, pow(VC.w, 1)) (Reverse None = 0).
	vec2 uv = UV;
	poeg_muddletex_byalpha(uv, POE_T, v_vc.w, seed, tex_muddle, false, 0.7, vec2(0.2), 2.0, 1.0, 0.0);
	// @Texturing_Init 3: frame = trunc(seed 2^2) / (2^2 - 1), SampleFlipbookOnce2 size 2.
	vec4 alb;
	poeg_flipbookrandompick_basic(alb, uv, v_vc, seed, tex_base, 2.0);
	// @Texturing 4, 6, 8, 9.
	poeg_luminancealpha(alb, 0.0, 0.0);
	poeg_col_rgb_mult(alb, col, col_mult);
	// PoE albedomulti_byalpha: range [.2, 1] -> values [0, 1], boost 1, alpha power 1.
	poeg_albedomulti_byalpha(alb, v_vc.w, 1.0, vec2(0.2, 1.0), vec2(0.0, 1.0), 1.0);
	// PoE gritty: tile .5, scroll .1, seed intensity 2, SS None, alpha pow .5, RGB None, Final 1.
	poeg_addgrittyness_albedo_tex(alb, uv, POE_T, seed, v_vc.w, vec2(0.0), vec2(0.5), vec2(0.1), 2.0,
			tex_grit, true, 0.5, vec2(1.0, 0.0), vec2(1.0, 0.0), false, true, 0.35, false, 1.0);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
