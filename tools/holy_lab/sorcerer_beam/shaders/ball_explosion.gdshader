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
	vec2 uv = sb_muddle_byalpha(UV, poe_muddletex(tex_muddle, false, UV, 0.7, vec2(0.0, 0.0311), 2.0, seed, POE_T),
			vc.w, 1.2, 0.0);
	// @Texturing_Init 2: lod 0, FadeCenter 1, FadeSteepness .5 (srgb slot).
	vec4 t = textureLod(tex_base, uv, 0.0);
	vec3 trgb = poe_srgb(t.rgb);
	float l = poe_luma(trgb);
	float c = poe_sat(1.0 - l * l * 1.0);
	vec4 alb = vec4(trgb * vc.rgb, l) * poe_ss(c, 0.5, vc.w);
	vec3 em = vec3(0.0);
	// @PreLighting 5 glowalpha: Angle .4, Glow SS None (0, 0), I 4, RGB (1, .397272, .084).
	float g0 = mix(1.0, 1.0 - alb.a, 0.4);
	em = em + 4.0 * (poe_ss(0.0, 0.0, poe_sat(g0)) * vec3(1.0, 0.397271990776062, 0.08399999141693115));
	// 6 fresnelfade (1, 1).
	sb_fresnelfade(alb, CAMERA_POSITION_WORLD, v_wp, normalize(v_wn), 1.0, 1.0);
	// 7 softalphaparticle_prelight: Distance 20.
	alb.a = poe_soft(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX, VERTEX, 20.0) * alb.a;
	// 8 emissive x 2.
	em = em * 2.0;
	ALBEDO = alb.rgb + em;
	ALPHA = alb.a;
}
