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
	vec2 uv = sb_muddle_byalpha(UV, poe_muddletex(tex_muddle, false, UV, 0.7, vec2(0.2), 2.0, seed, POE_T),
			v_vc.w, 1.0, 0.0);
	// @Texturing_Init 3: frame = trunc(seed 2^2) / (2^2 - 1), SampleFlipbookOnce2 size 2.
	vec4 alb = poe_flipbook(tex_base, uv, trunc(seed * 4.0) / 3.0, vec2(2.0)) * v_vc;
	// @Texturing 4, 6, 8, 9.
	sb_lumalpha(alb, 0.0, 0.0);
	alb.rgb = col * alb.rgb * col_mult;
	// PoE albedomulti_byalpha: range [.2, 1] -> values [0, 1], boost 1, alpha power 1.
	float f1 = poe_fit(pow(poe_sat(v_vc.w), 1.0), 0.2, 1.0, 0.0, 1.0);
	float f2 = poe_fit(poe_sat(f1), 0.0, 1.0, 0.0, 1.0);
	alb.rgb = alb.rgb * (poe_sat(f2) * 1.0);
	// PoE gritty: tile .5, scroll .1, seed intensity 2, SS None, alpha pow .5, RGB None, Final 1.
	sb_gritty(alb, tex_grit, true, uv, vec2(0.5), vec2(0.1), 2.0, seed, vec2(0.0), true, 0.5,
			false, 0.35, 1.0, POE_T);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
