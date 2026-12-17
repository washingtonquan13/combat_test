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
	vec4 d = poe_dispersed(tex_base, UV, vec2(0.02), 0.0);
	vec4 alb = vec4(poe_srgb(d.rgb), 1.0) * v_vc;
	// @Texturing 7: tile [2, 1], scroll None, SS [.5, .33], alpha pow .35, RGB pow .35, Final 1.
	sb_gritty(alb, tex_grit, true, UV, vec2(2.0, 1.0), vec2(0.0), 1.0, seed, vec2(0.5, 0.33), true, 0.35,
			true, 0.35, 1.0, POE_T);
	// @PreLighting 5: fresnelfade F .1366, I 2, InvertMask None.
	sb_fresnelfade(alb, cam, v_wp, wn, 0.1366, 2.0);
	// 6 fadecenter_byalpha: Center .006, FadeIn 2, Scale 1.5, Steepness .5.
	float e = pow(v_vc.w, 2.0);
	float dv = dot(normalize(cam - v_wp), wn);
	float f3 = mix(1.0, 1.0 - dv, (1.0 - e) * 1.5);
	alb.a = poe_ss(0.006, 0.5, poe_sat(f3) * alb.a);
	// 8 alpha_smoothstep_prelight: centre None (0), steepness .9.
	alb.a = poe_sat(poe_ss(0.0, 0.9, alb.a));
	// 9 softalphaparticle_prelight: Distance 10.
	alb.a = poe_soft(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX, VERTEX, 10.0) * alb.a;
	// 10 rgbmult_albedo_hdr_prelight: (1, .7163873, .3581395) x .4.
	sb_rgbmult_hdr(alb, vec3(1.0, 0.7163873, 0.3581395), 0.4);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
