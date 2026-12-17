// PoE holy_ribbons_r1.mat: 0 forcealpha, 1 groupseed, 2 chaintotrail (FaceCam, W [26.25, 33.75]),
// 3 custom_muddletexture, 4 mask_texturestatic (a), 5-6 mask_uvs_static, 7 softalphaparticle,
// 8-9 spec / gloss tweaks (lighting only), 10 darkentex_prelight, 11 channeltochannel (a -> SSS),
// 12 sssmult, 13 channeltochannel (a -> EM), 14 mask_animated_particle (EM), 15 emissivemulti_fromalpha,
// 16 mask_uvs_static (EM), 17 channel_lookupcolor, 18 alpha_multiply, 19 disablezwrites,
// 20 renderorder_02, 21 alpha_lifetime_mask_texturing.
// NOT IN SOURCE: no lighting in the lab (unshaded); nodes 8, 9, 11, 12 only feed lighting and are skipped.
// INFERRED: ALB init (1, 1, 1, 1), EM 0; output = ALB.rgb + EM; pixel UV = chaintotrail VertexUV.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
#include "sb_ribbon.gdshaderinc"
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D tex_cm : filter_linear_mipmap, repeat_enable;     // PoE Noise_077 (custom muddle)
uniform sampler2D tex_mask : filter_linear_mipmap, repeat_enable;   // PoE noise_caustic_06
PCURVE_U(c_shape); PCURVE_U(c_sol); PCURVE_U(c_cm); PCURVE_U(c_remap); PCURVE_U(c_m1); PCURVE_U(c_m0);
PCURVE_U(c_c2c); PCURVE_U(c_anim); PCURVE_U(c_ashape); PCURVE_U(c_m2);
PCURVE_U(c_lr); PCURVE_U(c_lg); PCURVE_U(c_lb); PCURVE_U(c_la); PCURVE_U(c_alife);

void vertex() {
	SB_RIBBON_VERTEX(26.25, 33.75, c_shape, c_sol, true)
}

void fragment() {
	float seed = group_seed;
	float phase = v_cus.y;
	// @PixelInit 3.
	vec2 tmp5 = sb_custom_muddle(tex_cm, PCURVE(c_cm, v_vuv.x), v_vuv, seed, node_hash, POE_T);
	vec2 md = (tmp5 - 0.5) * 2.0;
	vec2 uv = v_vuv;
	vec4 alb = vec4(1.0);
	vec3 em = vec3(0.0);
	// @Texturing 4: tiling [1.99, 1.99, 1.32, 1.32], scroll [-2.75, -2.25, 0, 0],
	// offset [-5, 5, -5, 5], Muddle Data 1, MI .02.
	float s = sb_masktex_s(tex_mask, uv, seed, vec4(1.9900000095367432, 1.9900000095367432, 1.3200000524520874, 1.3200000524520874),
			vec4(-2.75, -2.25, 0.0, 0.0), vec4(-5.0, 5.0, -5.0, 5.0), md, 0.019999999552965164, POE_T);
	alb.a = poe_sat(alb.a * SB_MASKTEX(c_remap, s));
	// 5: type 1, Muddle Data 1, MI .37.
	alb.a = poe_sat(alb.a * SB_MASK_UVS(c_m1, sb_mask_uvs_x(v_vuv, 1, md, 0.3700000047683716)));
	// 6: type None.
	alb.a = poe_sat(alb.a * SB_MASK_UVS(c_m0, sb_mask_uvs_x(v_vuv, 0, vec2(-1.0), 0.0)));
	// 7: soft 20.
	alb.a = poe_soft(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX, VERTEX, 20.0) * alb.a;
	// 13: alpha -> EM.
	em = max(vec3(PCURVE(c_c2c, alb.a)), 0.0);
	alb.a = poe_sat(alb.a);
	// 14: EM, type None, op 2 (scalar .55 only feeds the alpha path).
	em = em * SB_MASK_ANIM_X(c_anim, c_ashape, v_vuv.x, phase);
	// 16: EM, type None.
	em = em * SB_MASK_UVS(c_m2, sb_mask_uvs_x(v_vuv, 0, vec2(-1.0), 0.0));
	// 17: x 2.5, limiter 500.
	em = PLOOKUP(c_lr, c_lg, c_lb, c_la, em.x, 2.5, 500.0);
	// 21: erosion .15.
	alb.a = sb_alpha_lifetime(alb.a, PCURVE(c_alife, phase), 0.14999999105930328);
	// @Texturing_Final 18: x 1.5.
	alb.a = poe_sat(alb.a * 1.5);
	// @PreLighting 15: Intensity None (0), SS [1, -.114], power 1.
	float k = poe_ss(1.0, -0.11400000005960464, 1.0 - pow(alb.a, 1.0));
	em = mix(em, em * 0.0, k);
	// @PreLighting_Final 10.
	alb.rgb = 0.0 * alb.rgb;
	ALBEDO = alb.rgb + em;
	ALPHA = alb.a;
}
