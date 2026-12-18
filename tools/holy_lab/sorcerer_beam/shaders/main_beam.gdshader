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
	poeg_vtx_posrotoffset(p, n, INSTANCE_CUSTOM.z, node_hash, vec2(-1.5707963705), vec2(0.0),
			vec2(4.5378561020), vec2(0.0), vec2(0.0), vec2(25.0));
	SB_END
}

void fragment() {
	// @UVSetup 5, 6, 13.
	vec2 uv = UV;
	poeg_uv_ctrls(uv, vec4(-0.758, 0.693, 0.0, -1.0), vec2(0.0));
	poeg_scroll_uvs(uv, POE_T, vec2(0.0, 0.589));
	// INFERRED param order (TEX; sampler; freq; scroll; I): freq None -> 1, variance 0.
	poeg_muddletex(uv, POE_T, 0.0, tex_muddle, true, 1.0, vec2(0.264, 0.94), -0.33);
	// @Texturing_Init 3.
	vec4 alb;
	poeg_basiccolour(alb, uv, v_vc, tex_base, true);
	vec3 em0 = vec3(0.0);   // unused emissive slot (no node writes it)
	// @Texturing 8 addmask: G channel on VertexUV (rotate 0).
	poeg_addmask(alb, v_vuv, 0.0, tex_mask, true);
	// 9 mask_fresnelstatic (op 2, rgb only): x = pow(dot(normalize(wp - cam), N), 1) + 0.
	poeg_mask_fresnelstatic(alb, v_wp, v_wn, CAMERA_POSITION_WORLD, c_fres, 1.0);
	// 10 col_rgb_mult (1, 1, 1) x 5.
	poeg_col_rgb_mult(alb, vec3(1.0), 5.0);
	// 11 channeltochannel 1 -> 1 (alpha).
	poeg_channeltochannel(alb, em0, 1, c_c2c, 1, 3);
	// 12 gritty: tile [1, 5], scroll [.01, .061], seed intensity None (0), SS None,
	// alpha pow 1, RGB None, Final .627.
	poeg_addgrittyness_albedo_tex(alb, uv, POE_T, v_cus.z, v_vc.w, vec2(0.0), vec2(1.0, 5.0), vec2(0.01, 0.061), 0.0,
			tex_grit, true, 1.0, vec2(1.0, 0.0), vec2(1.0, 0.0), false, true, 0.16, false, 0.627);
	// 14 luminancealpha c .064, s .08.
	poeg_luminancealpha(alb, 0.08, 0.064);
	// 16 channel_lookupcolor on R, x 3.12, HDR limiter 10.
	poeg_channel_lookupcolor(alb, em0, c_lr, c_lg, c_lb, c_la, 0, 3.12, 10.0);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
