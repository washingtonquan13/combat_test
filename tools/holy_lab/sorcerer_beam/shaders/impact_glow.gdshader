// PoE art/.../impact_glow_render.mat: 0 forcealpha, 1 disablelighting, 2 colour (emitter),
// 3 basiccolour, 4 luminancealpha, 5 disablezwrites, 6 col_rgb_mult,
// 7 perparticle_alphamulti @Texturing_Final.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE glow_flare_01, srgb
uniform vec3 col = vec3(1.0, 0.6290697, 0.275);                      // PoE: Col_RGB_Mult
uniform float col_mult = 2.0;                                        // PoE: Multiplier
uniform vec2 var_mm = vec2(0.2, 1.0);                                // PoE: 00. Min & Max Variance

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	vec4 t = texture(tex_base, UV);
	vec4 alb = vec4(poe_srgb(t.rgb), t.a) * v_vc;
	sb_lumalpha(alb, 0.0, 0.0);
	alb.rgb = col * alb.rgb * col_mult;
	// PoE perparticle_alphamulti: a *= fit(SS(0, 0)(seed), 0..1 -> min..max) (steepness None = 0).
	alb.a = alb.a * poe_fit(poe_ss(0.0, 0.0, v_cus.z), 0.0, 1.0, var_mm.x, var_mm.y);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
