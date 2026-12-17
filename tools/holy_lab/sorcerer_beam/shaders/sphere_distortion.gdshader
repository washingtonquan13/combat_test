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
	float d1 = poe_sat(poe_depth_distance_cm(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX, VERTEX) * 0.002);
	// INFERRED: ViewDir = normalize(pos - cam) (siren precedent).
	float d3 = -dot(normalize(v_wp - CAMERA_POSITION_WORLD), normalize(v_wn));
	float d4 = PCURVE(c_blur, poe_sat(1.0 - d3));
	float d5 = (1.0 - d4) * 0.88 * alb.w;
	vec2 d8 = (poe_project_world(PROJECTION_MATRIX, VIEW_MATRIX, v_wp)
			- poe_project_world(PROJECTION_MATRIX, VIEW_MATRIX, v_ppos)) * 4.0;
	ALBEDO = vec3(d1 * d5 * d8, 0.0);
	ALPHA = 1.0;
}
