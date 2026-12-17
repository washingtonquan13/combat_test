// LAB ONLY. PoE2 imp_shim_01_r.mat (light_proj_impact.pet, emitter E1), face lock Camera.
// Screen distortion: draws no colour. Writes the signed shimmer offset into an
// additive float target, the siren_distort convention (material meta
// post_layer = "shim"). NOT IN SOURCE: the holy lab has no distortion post pass
// yet; the lab owner must route this material to one (siren_post.gd LAYER_SHIM style).
// Stack (PoE mat order): BasicColour, Scale_OverLife [process], MASK_UVs_Static,
// Alpha_Lifetime_Mask_Texturing, Shimmer, ShimmerMulti, Rotate_Local [process],
// CameraDepthBias.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "holy_sprite.gdshaderinc"

uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // zoom_distort_2, PoE srgb false
PCURVE_U(c_shape);   // PoE: Mask Shape [0:1S 1:0]
PCURVE_U(c_alife);   // PoE: Alpha Mask Curve [0:1 1:0]
uniform float cam_bias_cm = 10.0;                       // PoE: CameraDepthBias
uniform vec4 shim_ctrl = vec4(1.0, 0.0, 1.0, 0.0);      // PoE: Individual CTRLs
uniform float shim_multi = 0.25;                        // PoE: Shimmer Multi

void vertex() {
	HOLY_SPRITE_BEGIN
	wp = holy_cam_bias(wp, CAMERA_POSITION_WORLD, cam_bias_cm);
	HOLY_SPRITE_END
}

void fragment() {
	float phase = v_cus.y;
	// PoE BasicColour (@Texturing_Init): tex * VertexColor.
	vec4 albedo = texture(tex_base, UV) * v_vc;
	// PoE MASK_UVs_Static, Mask Type 2 (radial), Operation 6, scalar 1:
	//   m = sat(Shape(pow(sat(len(2 uv - 1)), 1)) - 0); a = sat(lerp(a m, sat(a - (1 - m)), 1)).
	float r = poe_sat(length(UV * 2.0 - 1.0));
	float m = poe_sat(PCURVE(c_shape, pow(r, 1.0)) - 0.0);
	albedo.w = poe_sat(mix(albedo.w * m, poe_sat(albedo.w - (1.0 - m)), 1.0));
	// PoE Alpha_Lifetime_Mask_Texturing, erosion 0.
	float l = max(PCURVE(c_alife, v_cus.y), 0.0);
	albedo.w = poe_sat(mix(albedo.w * l, albedo.w - (1.0 - l), 0.0));
	// PoE Shimmer: v = RGBToTbn(albedo.xy) * w; albedo = (max(v, 0), max(-v, 0)).
	vec2 v = (albedo.xy * 2.0 - 1.0) * albedo.w;
	vec4 sh = vec4(max(v, vec2(0.0)), max(-v, vec2(0.0)));
	// PoE ShimmerMulti (@Texturing_Final): albedo * 0.25 * CTRLs.
	sh = sh * shim_multi * shim_ctrl;
	// Buffer write: signed = xy - zw (siren_distort convention; post scales by 0.05).
	ALBEDO = vec3(sh.xy - sh.zw, 0.0);
}
