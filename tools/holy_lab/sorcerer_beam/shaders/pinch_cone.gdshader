// PoE pinch_cone_render.mat (cone_lod1): 0 forceadditive, 1 addvertexcolouralpha, 2 disablelighting,
// 3 perparticle_umove, 4 perparticle_vmove, 5 uv_ctrls, 6 scroll_uvs, 7 scale (p_scale),
// 8 luminancealphasmoothstep2, 9 rgbmult_albedo_hdr_prelight, 10 mask_uvs_static, 11 fresnelfade,
// 12 addgrittyness_albedo_tex (by alpha), 13 fx_cyl_ctrls, 14 emissivemulti [0:1 1:1] (identity),
// 15 vtx_posrotoffset, 16 scale_xyz (p_scale).
// p_scale (materials.gd) = Scale .56 x Scale_XYZ (1, 4.2, 1) = (.56, 2.352, .56).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE Noise_075, not srgb
uniform sampler2D tex_grit : filter_linear_mipmap, repeat_enable;   // PoE noise_wave_2_5, srgb
PCURVE_U(c_mask);   // PoE: Mask Shape

void vertex() {
	SB_BEGIN
	float seed = INSTANCE_CUSTOM.z;
	// @LocalTransform 13 fx_cyl_ctrls, then 15 vtx_posrotoffset.
	sb_fx_cyl(p, vec2(-1.0, 1.0), vec2(-1.0, 0.0), vec2(0.8, 0.041), vec2(-1.0), vec2(1.0));
	sb_posrotoffset(p, n, seed, node_hash, vec2(1.5707963705), vec2(0.0), vec2(0.0),
			vec2(0.0), vec2(0.0), vec2(14.0));
	SB_END
}

void fragment() {
	float seed = v_cus.z;
	// @UVSetup 3, 4, 5 (scale [1, 0] -> (2, 1)), 6.
	vec2 uv = sb_uvmove(UV, seed, node_hash);
	uv = sb_uv_ctrls(uv, vec4(1.0, 0.0, 0.0, 0.0));
	uv = uv + POE_T * vec2(0.0, 1.0);
	// @Texturing_Init 8: FadeCenter .5 (default), FadeSteepness None, lod 2.
	vec4 alb = sb_lumss2(tex_base, uv, 2.0, 0.5, 0.0, v_vc);
	// @Texturing 1, 10, 12.
	alb.a = alb.a * v_vc.w;
	float m = poe_sat(PCURVE(c_mask, pow(poe_sat(v_vuv.y), 1.0)) - poe_sat(-0.0));
	alb.a = poe_sat(alb.a * m);
	// 12: tile [4, 2], scroll [0, 1.767], SS [.5, .307], alpha only; Grittyness by Alpha:
	// exp = fit(fit(VC.w, AR [1, 0] -> 0..1), 0..1 -> .688..0.09). Seed intensity default (1).
	vec3 g = poe_srgb(texture(tex_grit, uv * vec2(4.0, 2.0) + POE_T * vec2(0.0, 1.767) + (seed - 0.5) * 2.0).rgb);
	float gs = max(poe_ss(0.5, 0.307, poe_luma(g)), 0.0);   // NOT IN SOURCE: max 0 (GLSL pow)
	float ge = poe_fit(poe_fit(v_vc.w, 0.0, 1.0, 0.0, 1.0), 0.0, 1.0, 0.688, 0.09);
	alb.a = alb.a * poe_sat(pow(gs, ge));
	alb.rgb = alb.rgb * 1.0;
	// @PreLighting 9, 11 (14 is the identity curve on EM = 0).
	sb_rgbmult_hdr(alb, vec3(1.0, 0.5307074, 0.2243746), 10.0);
	sb_fresnelfade(alb, CAMERA_POSITION_WORLD, v_wp, normalize(v_wn), 0.2, 1.2);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
