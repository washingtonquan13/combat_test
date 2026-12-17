// PoE shockwave_render.mat: 0 forceadditive, 1 nolighting, 2 colour (emitter "a"), 3-4 scale (emitter
// ls), 5 basiccolourdispersion, 6 luminancealpha, 7 rgbmult_albedo_hdr, 8-9 muddletex_byalpha,
// 10 disablezwrites, 11 addgrittyness_albedo (@PreLighting), 12 meshparticle_randomorientation
// (emitter ro), 13 alpha_smoothstep_prelight, 14 mask_static.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;     // PoE ring_3_7, not srgb
uniform sampler2D tex_muddle1 : filter_linear_mipmap, repeat_enable;  // PoE zoom_distort_2, not srgb
uniform sampler2D tex_muddle2 : filter_linear_mipmap, repeat_enable;  // PoE caustics, not srgb
uniform sampler2D tex_grit : filter_linear_mipmap, repeat_enable;     // PoE Noise_028, not srgb
PCURVE_U(c_mask);   // PoE mask_static: Mask Shape

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	float seed = v_cus.z;   // INFERRED: FromVertexVariance = RandomSeed
	// @UVSetup 8: MuddleTex(zoom_distort_2; None; None (1); None (0); .3), FadeIn .1, Reverse 0.
	vec2 uv = sb_muddle_byalpha(UV, poe_muddletex(tex_muddle1, false, UV, 1.0, vec2(0.0), 0.3, seed, POE_T),
			v_vc.w, 0.1, 0.0);
	// 9: MuddleTex(caustics; None; 2; [.1, 0]; .75), FadeIn .6584, Reverse 0.
	uv = sb_muddle_byalpha(uv, poe_muddletex(tex_muddle2, false, uv, 2.0, vec2(0.1, 0.0), 0.75, seed, POE_T),
			v_vc.w, 0.6584, 0.0);
	// @Texturing_Init 5: dispersed (lod 1, [.01, .01]); alb = (rgb, 1) VC.
	vec4 d = poe_dispersed(tex_base, uv, vec2(0.01), 1.0);
	vec4 alb = vec4(d.rgb, 1.0) * v_vc;
	// @Texturing 6: centre 0, steepness .9.
	sb_lumalpha(alb, 0.0, 0.9);
	// 7: (1, .3877957, .02610717) x 4, saturation 0.
	sb_rgbmult_hdr(alb, vec3(1.0, 0.38779565691947937, 0.026107171550393105), 4.0);
	// 14 mask_static: type 2 (radial, length((VertexUV - .5) 2)), ramp 1, op 2; normals terms 0.
	float mt = pow(length((v_vuv - 0.5) * 2.0), 1.0);
	alb.a = poe_sat(alb.a * poe_sat(PCURVE(c_mask, mt) - poe_sat(-0.0)));
	// @PreLighting 11: tile 3, scroll [0, .115], seed intensity default (1), SS [.0745, .1118],
	// alpha pow .939, RGB None, Final 1.
	sb_gritty(alb, tex_grit, false, uv, vec2(3.0), vec2(0.0, 0.115), 1.0, seed, vec2(0.0745, 0.1118),
			true, 0.939, false, 1.0, 1.0, POE_T);
	// 13: centre .099, steepness .202.
	alb.a = poe_sat(poe_ss(0.099, 0.202, alb.a));
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
