// PoE ball_explosion_render.mat (mid_sphere_nds): 0 forceadditive, 1 lifetimedata_to_vertexcolor
// (ch3 [0:1 1:0], applied here), 2 luminancealphasmoothstep2, 3 muddletex_byalpha, 4 hdr,
// 5 glowalpha, 6 fresnelfade, 7 softalphaparticle_prelight, 8 emissive_mult_prelight,
// 9 meshparticle_randomorientation (emitter ro), 10 scale_overlife (emitter ls).
// INFERRED: no lighting node, but the lab is unlit; output = albedo + emissive.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;     // PoE noise_smoke_01, srgb
uniform sampler2D tex_muddle : filter_linear_mipmap, repeat_enable;   // PoE muddle_double, not srgb
PCURVE_U(c_alpha);   // PoE lifetimedata_to_vertexcolor: Lifetime Control

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	float seed = v_cus.z;
	// @VertexInit 1: VC.w = curve(phase).
	vec4 vc = vec4(v_vc.rgb, PCURVE(c_alpha, v_cus.y));
	// @UVSetup 3: MuddleTex(muddle_double; None; .7; [0, .0311]; 2), FadeIn 1.2, Reverse 0.
	vec2 uv = UV;
	poeg_muddletex_byalpha(uv, POE_T, vc.w, seed, tex_muddle, false, 0.7, vec2(0.0, 0.0311), 2.0, 1.2, 0.0);
	// @Texturing_Init 2: lod 0, FadeCenter 1, FadeSteepness .5 (srgb slot).
	vec4 alb;
	poeg_luminancealphasmoothstep2(alb, uv, vc, tex_base, true, 0.0, 1.0, 0.5);
	vec3 em = vec3(0.0);
	// @PreLighting 5 glowalpha: Angle .4, Glow SS None (0, 0), I 4, RGB (1, .397272, .084).
	poeg_glowalpha(alb, em, 4.0, vec2(0.0), 0.4, vec3(1.0, 0.397271990776062, 0.08399999141693115));
	// 6 fresnelfade (1, 1).
	poeg_fresnelfade(alb, CAMERA_POSITION_WORLD, v_wp, normalize(v_wn), 1.0, 1.0);
	// 7 softalphaparticle_prelight: Distance 20.
	poeg_softalphaparticle_prelight(alb, VERTEX, SCREEN_UV, INV_PROJECTION_MATRIX, depth_tex, 20.0);
	// 8 emissive x 2.
	poeg_emissive_mult_prelight(em, 2.0);
	ALBEDO = alb.rgb + em;
	ALPHA = alb.a;
}
