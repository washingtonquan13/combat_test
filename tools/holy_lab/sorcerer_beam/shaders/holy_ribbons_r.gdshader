// PoE holy_ribbons_r.mat: 0 forcealpha, 1 lifetimedata_to_vertexcolor (ch3 [0:0 1:0]; VC.w is read
// by no later node), 2 groupseed, 3 chaintotrail (FaceCam, W [20.25, 27.75]), 4 perparticle_vmove
// [1, 20], 5 custom_muddletexture, 6-7 mask_uvs_static, 8 softalphaparticle, 9 darkentex_prelight,
// 10 channeltochannel (a -> EM), 11 mask_uvs_static (EM), 12 channel_lookupcolor,
// 13 alpha_lifetime_mask_texturing, 14 mask_texturestatic (EM), 15 disablezwrites, 16 disablelighting.
// INFERRED: ALB before the first node = (1, 1, 1, 1), EM = 0; unlit output = ALB.rgb + EM;
// ribbon pixel UV = chaintotrail VertexUV (gpos, u).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
#include "sb_ribbon.gdshaderinc"
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D tex_cm : filter_linear_mipmap, repeat_enable;     // PoE Noise_077 (custom muddle)
uniform sampler2D tex_mask : filter_linear_mipmap, repeat_enable;   // PoE Noise_076
PCURVE_U(c_shape); PCURVE_U(c_sol); PCURVE_U(c_cm); PCURVE_U(c_m1); PCURVE_U(c_m0); PCURVE_U(c_c2c);
PCURVE_U(c_m2); PCURVE_U(c_lr); PCURVE_U(c_lg); PCURVE_U(c_lb); PCURVE_U(c_la); PCURVE_U(c_alife);
PCURVE_U(c_remap);

void vertex() {
	SB_RIBBON_VERTEX(20.25, 27.75, c_shape, c_sol, true)
}

void fragment() {
	float seed = group_seed;   // PoE groupseed: RandomSeed = group member 0's seed
	float phase = v_cus.y;
	// @PixelInit 5.
	vec2 tmp5 = sb_custom_muddle(tex_cm, PCURVE(c_cm, v_vuv.x), v_vuv, seed, node_hash, POE_T);
	// @UVSetup 4: vmove [1, 20], steepness None, Force Integers 0.
	vec2 uv = v_vuv;
	float hv = poe_hs(vec3(node_hash, seed, node_hash)).y;
	uv.y = uv.y + poe_fit(poe_ss(0.0, 0.0, hv), 0.0, 1.0, 1.0, 20.0);
	vec4 alb = vec4(1.0);
	vec3 em = vec3(0.0);
	// @Texturing 6: type 1, Muddle Data 1, MI .32.
	alb.a = poe_sat(alb.a * SB_MASK_UVS(c_m1, sb_mask_uvs_x(v_vuv, 1, (tmp5 - 0.5) * 2.0, 0.3199999928474426)));
	// 7: type None (0), no muddle data.
	alb.a = poe_sat(alb.a * SB_MASK_UVS(c_m0, sb_mask_uvs_x(v_vuv, 0, vec2(-1.0), 0.0)));
	// 8: soft, Distance 20.
	alb.a = poe_soft(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX, VERTEX, 20.0) * alb.a;
	// 10: alpha -> emissive.
	em = max(vec3(PCURVE(c_c2c, alb.a)), 0.0);
	alb.a = poe_sat(alb.a);
	// 11: EM mask, type None.
	em = em * SB_MASK_UVS(c_m2, sb_mask_uvs_x(v_vuv, 0, vec2(-1.0), 0.0));
	// 12: lookup on EM.x, x 20, HDR limiter 500.
	em = PLOOKUP(c_lr, c_lg, c_lb, c_la, em.x, 20.0, 500.0);
	// 13: erosion 0.
	alb.a = sb_alpha_lifetime(alb.a, PCURVE(c_alife, phase), 0.0);
	// 14: Noise_076 remap -> EM; tiling [.625, .625, .375, .375], scroll [0, .5, 0, 0],
	// offset [0, 0, -5, 5], no muddle data.
	float s = sb_masktex_s(tex_mask, uv, seed, vec4(0.625, 0.625, 0.375, 0.375), vec4(0.0, 0.5, 0.0, 0.0),
			vec4(0.0, 0.0, -5.0, 5.0), vec2(-1.0), 0.0, POE_T);
	em = em * SB_MASKTEX(c_remap, s);
	alb.a = poe_sat(alb.a);
	// @PreLighting_Final 9: rgb x 0.
	alb.rgb = 0.0 * alb.rgb;
	ALBEDO = alb.rgb + em;
	ALPHA = alb.a;
}
