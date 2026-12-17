// PoE main_beam_render.mat (lightbeamcenter): 0 forcealphablendnogi, 1 disablelighting,
// 2 lifetimedata_to_vertexcolor (emitter "a"), 3 basiccolour, 4 vtx_posrotoffset, 5 uv_ctrls,
// 6 scroll_uvs, 7 scale_xyz_overlife (p_scale (.4, 2.08, .4), over-life curves all 1),
// 8 addmask, 9 mask_fresnelstatic, 10 col_rgb_mult, 11 channeltochannel, 12 addgrittyness_albedo_tex,
// 13 muddletex, 14 luminancealpha, 15 disablezwrites, 16 channel_lookupcolor.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;     // PoE noise_cell_painted_01, srgb
uniform sampler2D tex_muddle : filter_linear_mipmap, repeat_enable;   // PoE supercaustics_seamless, srgb
uniform sampler2D tex_mask : filter_linear_mipmap, repeat_enable;     // PoE gradient_fill_03, srgb
uniform sampler2D tex_grit : filter_linear_mipmap, repeat_enable;     // PoE noise_caustic_011, srgb
PCURVE_U(c_fres);   // PoE mask_fresnelstatic: Mask Shape
PCURVE_U(c_c2c);    // PoE channeltochannel: Adjustment Curve
PCURVE_U(c_lr); PCURVE_U(c_lg); PCURVE_U(c_lb); PCURVE_U(c_la);   // PoE: Color Look Up RGB

void vertex() {
	SB_BEGIN
	// @LocalTransform 4: RX -pi/2, RZ 4.537856, TZ 25.
	sb_posrotoffset(p, n, INSTANCE_CUSTOM.z, node_hash, vec2(-1.5707963705), vec2(0.0),
			vec2(4.5378561020), vec2(0.0), vec2(0.0), vec2(25.0));
	SB_END
}

void fragment() {
	// @UVSetup 5, 6, 13.
	vec2 uv = sb_uv_ctrls(UV, vec4(-0.758, 0.693, 0.0, -1.0));
	uv = uv + POE_T * vec2(0.0, 0.589);
	// INFERRED param order (TEX; sampler; freq; scroll; I): freq None -> 1, variance 0.
	uv = poe_muddletex(tex_muddle, true, uv, 1.0, vec2(0.264, 0.94), -0.33, 0.0, POE_T);
	// @Texturing_Init 3.
	vec4 t = texture(tex_base, uv);
	vec4 alb = vec4(poe_srgb(t.rgb), t.a) * v_vc;
	// @Texturing 8 addmask: G channel on VertexUV (rotate 0).
	float mk = poe_srgb(texture(tex_mask, poe_rotate_uv(v_vuv, 0.0)).rgb).g;
	alb.a = poe_sat(alb.a * mk);
	// 9 mask_fresnelstatic (op 2, rgb only): x = pow(dot(normalize(wp - cam), N), 1) + 0.
	float fx = pow(dot(normalize(v_wp - CAMERA_POSITION_WORLD), normalize(v_wn)), 1.0);
	alb.rgb = alb.rgb * poe_sat(PCURVE(c_fres, fx) - poe_sat(-0.0));
	alb.a = poe_sat(alb.a);
	// 10 col_rgb_mult (1, 1, 1) x 5.
	alb.rgb = vec3(1.0) * alb.rgb * 5.0;
	// 11 channeltochannel 1 -> 1 (alpha).
	alb.a = poe_sat(max(PCURVE(c_c2c, alb.a), 0.0));
	// 12 gritty: tile [1, 5], scroll [.01, .061], seed intensity None (0), SS None,
	// alpha pow 1, RGB None, Final .627.
	sb_gritty(alb, tex_grit, true, uv, vec2(1.0, 5.0), vec2(0.01, 0.061), 0.0, v_cus.z, vec2(0.0),
			true, 1.0, false, 0.16, 0.627, POE_T);
	// 14 luminancealpha c .064, s .08.
	sb_lumalpha(alb, 0.064, 0.08);
	// 16 channel_lookupcolor on R, x 3.12, HDR limiter 10.
	alb.rgb = PLOOKUP(c_lr, c_lg, c_lb, c_la, alb.r, 3.12, 10.0);
	alb.a = poe_sat(alb.a);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
