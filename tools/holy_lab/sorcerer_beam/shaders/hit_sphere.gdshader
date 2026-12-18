// PoE hit_sphere_render.mat: 0 forceadditive, 1 colour (emitter), 2 basiccolourdispersion,
// 3-4 scale (emitter ls), 5 fresnelfade, 6 fadecenter_byalpha, 7 addgrittyness_albedo_tex,
// 8 alpha_smoothstep_prelight, 9 softalphaparticle_prelight, 10 rgbmult_albedo_hdr_prelight,
// 11 nolighting, 12 meshparticle_randomorientation (emitter ro).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE noise_cell_2, srgb
uniform sampler2D tex_grit : filter_linear_mipmap, repeat_enable;   // PoE noise_grain_03, srgb

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	float seed = v_cus.z;
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 wn = normalize(v_wn);
	// @Texturing_Init 2: dispersed (lod 0, [.02, .02]); alb = (rgb, 1) * VC.
	vec4 alb;
	poeg_basiccolourdispersion(alb, UV, v_vc, tex_base, true, vec2(0.02), 0.0);
	// @Texturing 7: tile [2, 1], scroll None, SS [.5, .33], alpha pow .35, RGB pow .35, Final 1.
	poeg_addgrittyness_albedo_tex(alb, UV, POE_T, seed, v_vc.w, vec2(0.5, 0.33), vec2(2.0, 1.0), vec2(0.0), 1.0,
			tex_grit, true, 0.35, vec2(1.0, 0.0), vec2(1.0, 0.0), false, true, 0.35, true, 1.0);
	// @PreLighting 5: fresnelfade F .1366, I 2, InvertMask None.
	poeg_fresnelfade(alb, cam, v_wp, wn, 2.0, 0.1366);
	// 6 fadecenter_byalpha: Center .006, FadeIn 2, Scale 1.5, Steepness .5.
	poeg_fadecenter_byalpha(alb, v_vc.w, cam, v_wp, wn, 0.5, 0.006, 2.0, 1.5);
	// 8 alpha_smoothstep_prelight: centre None (0), steepness .9.
	poeg_alpha_smoothstep_prelight(alb, 0.9, 0.0);
	// 9 softalphaparticle_prelight: Distance 10.
	poeg_softalphaparticle_prelight(alb, VERTEX, SCREEN_UV, INV_PROJECTION_MATRIX, depth_tex, 10.0);
	// 10 rgbmult_albedo_hdr_prelight: (1, .7163873, .3581395) x .4.
	poeg_rgbmult_albedo_hdr_prelight(alb, vec3(1.0, 0.7163873, 0.3581395), 0.4);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
