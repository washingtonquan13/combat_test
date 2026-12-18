// PoE distortion_render.mat: 0 lifetimedata_to_vertexcolor (emitter "a" [0:0 .2145:.09271/S 1:0]),
// 1 basiccolour, 2 shimmer, 3 shimmermulti.
// Shimmer output goes to PoE's distortion buffer. NOT IN SOURCE: the lab has no distortion post
// pass; drawn additively as ALBEDO = (x+ - x-, y+ - y-, 0), materials.gd meta post_layer "shim"
// (siren / caster precedent).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE poison_shimmer, srgb

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	// @Texturing_Init 1.
	vec4 alb;
	poeg_basiccolour(alb, UV, v_vc, tex_base, true);
	// @Texturing 2 shimmer. INFERRED: RGBToTbn(rgb) = rgb 2 - 1.
	poeg_shimmer(alb);
	// @Texturing_Final 3 shimmermulti: x .7 x (1, 1, 1, 1).
	poeg_shimmermulti(alb, 0.7, vec4(1.0));
	ALBEDO = vec3(alb.xy - alb.zw, 0.0);
	ALPHA = 1.0;
}
