// PoE beamhit_r2.mat: 0 forceadditive, 1 mask_texturestatic, 2 scale_overlife (emitter ls),
// 3 vtx_posrotoffset, 4 mask_animated_particle, 5 channeltochannel (alpha), 6 alpha_lifetime_mask_texturing,
// 7 channeltochannel (to rgb), 8 channel_lookupcolor, 9 disablelighting.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_mask : filter_linear_mipmap, repeat_enable;   // PoE smoke_puff_02, not srgb
PCURVE_U(c_remap);    // PoE mask_texturestatic: Texture Remap
PCURVE_U(c_anim);     // PoE mask_animated_particle: Animation Control
PCURVE_U(c_ashape);   // PoE mask_animated_particle: Mask Shape
PCURVE_U(c_c2c_a);    // PoE channeltochannel 5: Adjustment Curve
PCURVE_U(c_alife);    // PoE alpha_lifetime_mask_texturing: Alpha Mask Curve
PCURVE_U(c_c2c_rgb);  // PoE channeltochannel 7: Adjustment Curve (default [0:0 1:1])
PCURVE_U(c_lr); PCURVE_U(c_lg); PCURVE_U(c_lb); PCURVE_U(c_la);

void vertex() {
	SB_BEGIN
	// @LocalTransform 3: RZ [-pi, pi].
	sb_posrotoffset(p, n, INSTANCE_CUSTOM.z, node_hash, vec2(0.0), vec2(0.0),
			vec2(-3.1415927410125732, 3.1415927410125732), vec2(0.0), vec2(0.0), vec2(0.0));
	SB_END
}

void fragment() {
	// INFERRED: ALB before node 1 = (1, 1, 1, 1) (no basiccolour node).
	vec4 alb = vec4(1.0);
	// @Texturing 1: mip / rotation / collapse / scroll / offset / muddle None, tiling 1 -> uv = UV.
	// Texture Channel 1 -> remap path. INFERRED: the remap samples the R channel.
	vec4 t = textureLod(tex_mask, (UV - 0.5) * vec2(1.0) + 0.5, 0.0);
	alb.a = poe_sat(max(PCURVE(c_remap, t.r) - poe_sat(-0.0), 0.0));
	// 4: type 2 radial on VertexUV, ramp 1, op 6 with scalar None (0) -> multiply.
	float m9 = pow(length((v_vuv - 0.5) * 2.0), 1.0);
	float m12 = m9 + (PCURVE(c_anim, v_cus.y) - 0.5) * 2.0;
	float m17 = PCURVE(c_ashape, m12) - poe_sat(-0.0);
	alb.a = poe_sat(mix(alb.a * poe_sat(m17), poe_sat(alb.a - (1.0 - poe_sat(m17))), poe_sat(0.0)));
	// 5: alpha -> alpha, op 2.
	alb.a = poe_sat(alb.a * max(PCURVE(c_c2c_a, alb.a), 0.0));
	// 6: erosion 0.
	alb.a = sb_alpha_lifetime(alb.a, PCURVE(c_alife, v_cus.y), 0.0);
	// 7: rgb = max(curve(a), 0).
	alb.rgb = max(vec3(PCURVE(c_c2c_rgb, alb.a)), 0.0);
	alb.a = poe_sat(alb.a);
	// 8: lookup on R, x 12.94, HDR limiter 100.
	alb.rgb = PLOOKUP(c_lr, c_lg, c_lb, c_la, alb.r, 12.9399995803833, 100.0);
	alb.a = poe_sat(alb.a);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
