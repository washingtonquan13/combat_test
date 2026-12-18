// PoE sphere_distortion_render.mat (mid_sphere_td): 0 colour (emitter: a [0:1 1:0/S]),
// 1-2 scale (emitter ls), 3 addvertexcolour, 4 postfx/blur_sphere2.
// Only output that reaches the screen is BlurOffset. NOT IN SOURCE: the lab has no blur post
// pass; drawn additively as ALBEDO = (BlurOffset, 0), meta post_layer "shim" (caster blurtrail
// precedent). INFERRED: the albedo colour is not drawn (no blend / lighting nodes in the mat).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
PCURVE_U(c_blur);   // PoE blur_sphere2 [0:0 .1309:.6402/S 1:1]

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	// @Texturing 3 addvertexcolour. INFERRED: ALB before it = 1 (no basiccolour node).
	vec4 alb = v_vc * vec4(1.0);
	// @PreLighting 4 blur_sphere2, Blur_intensity 4.
	// INFERRED: ViewDir = normalize(pos - cam) (siren precedent).
	vec2 blur;
	poeg_blur_sphere2(blur, alb, VERTEX, SCREEN_UV, INV_PROJECTION_MATRIX, depth_tex, v_wp, v_wn,
			CAMERA_POSITION_WORLD, v_ppos, PROJECTION_MATRIX, VIEW_MATRIX, c_blur, 0.88);
	ALBEDO = vec3(blur, 0.0);
	ALPHA = 1.0;
}
