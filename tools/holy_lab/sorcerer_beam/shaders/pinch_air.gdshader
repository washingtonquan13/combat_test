// PoE pinch_air_render.mat (cone_lod1): 0 forceadditive, 1 addvertexcolouralpha, 2 disablelighting,
// 3 perparticle_umove, 4 perparticle_vmove, 5 uv_ctrls, 6 scroll_uvs, 7 scale (p_scale),
// 8 luminancealphasmoothstep2, 9 rgbmult_albedo_hdr_prelight, 10 mask_uvs_static, 11 fresnelfade,
// 12 fx_cyl_ctrls, 13 color_lifetime_emissivemulti_prelighting, 14 vtx_posrotoffset,
// 15 scale_xyz (p_scale), 16 muddle.
// p_scale (materials.gd) = Scale .98 x Scale_XYZ (1, 2.63, 1) = (.98, 2.5774, .98).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE noise_caustic_013, not srgb
PCURVE_U(c_mask);   // PoE: Mask Shape
PCURVE_U(c_em);     // PoE: Emissive Multiplier Curve

void vertex() {
	SB_BEGIN
	float seed = INSTANCE_CUSTOM.z;
	// @LocalTransform 12 fx_cyl_ctrls, then 14 vtx_posrotoffset (node order).
	poeg_fx_cyl_ctrls(p, vec2(-1.0, 0.501), vec2(-1.0), vec2(1.0), vec2(-0.642, 0.0), vec2(0.746, -0.212));
	poeg_vtx_posrotoffset(p, n, seed, node_hash, vec2(1.5707963705), vec2(0.0), vec2(0.7679448724),
			vec2(0.0), vec2(0.0), vec2(14.0));
	SB_END
}

void fragment() {
	float seed = v_cus.z;
	// @UVSetup 3, 4, 5, 6, 16.
	vec2 uv = UV;
	poeg_perparticle_umove(uv, seed, node_hash, vec2(0.0), vec2(1.0, 2.0));
	poeg_perparticle_vmove(uv, seed, node_hash, vec2(0.0), vec2(1.0, 2.0));
	poeg_uv_ctrls(uv, vec4(0.44, 2.0, 0.0, 0.0), vec2(0.0));
	poeg_scroll_uvs(uv, POE_T, vec2(0.0, 2.0));
	poeg_muddle(uv, POE_T, vec4(24.832, 6.144, 9.12, 0.524));
	// @Texturing_Init 8: FadeCenter .66, FadeSteepness .704, lod 0.
	vec4 alb;
	poeg_luminancealphasmoothstep2(alb, uv, v_vc, tex_base, false, 0.0, 0.66, 0.704);
	vec3 em0 = vec3(0.0);   // unused emissive slot of mask_uvs_static
	// @Texturing 1: a *= VC.w.
	alb.a = alb.a * v_vc.w;
	// @Texturing 10 mask_uvs_static: type 1 (VertexUV.y), channel alpha, all influences None.
	poeg_mask_uvs_static(alb, em0, v_vuv, vec2(-1.0), 1, c_mask, 0.0, 1, 1.0);
	// @PreLighting 9, 11, 13.
	poeg_rgbmult_albedo_hdr_prelight(alb, vec3(1.0, 0.5010691, 0.0985758), 5.0);
	poeg_fresnelfade(alb, CAMERA_POSITION_WORLD, v_wp, normalize(v_wn), 1.504, 0.139);
	vec3 em = sb_em_lifetime(vec3(0.0), PCURVE(c_em, v_cus.y));
	ALBEDO = alb.rgb + em;
	ALPHA = alb.a;
}
