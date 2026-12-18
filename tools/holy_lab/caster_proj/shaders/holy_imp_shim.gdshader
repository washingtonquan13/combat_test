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
#include "res://tools/poe_lib/lab_graphs/caster_proj_graphs.gdshaderinc"
#include "holy_sprite.gdshaderinc"

uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // zoom_distort_2, PoE srgb false
PCURVE_U(c_shape);   // PoE: Mask Shape [0:1S 1:0]
PCURVE_U(c_alife);   // PoE: Alpha Mask Curve [0:1 1:0]
uniform float cam_bias_cm = 10.0;                       // PoE: CameraDepthBias
uniform vec4 shim_ctrl = vec4(1.0, 0.0, 1.0, 0.0);      // PoE: Individual CTRLs
uniform float shim_multi = 0.25;                        // PoE: Shimmer Multi

void vertex() {
	HOLY_SPRITE_BEGIN
	// @WorldTransform_Final.
	poeg_cameradepthbias(wp, CAMERA_POSITION_WORLD, cam_bias_cm);
	HOLY_SPRITE_END
}

void fragment() {
	float phase = v_cus.y;
	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	// @Texturing_Init (texture not sRGB).
	poeg_basiccolour(albedo, UV, v_vc, tex_base, false);
	// @Texturing, mat order. MASK_UVs_Static: Mask Type 2 (radial), Operation 6, ramp 1, scalar 1.
	poeg_mask_uvs_static(albedo, UV, c_shape, 1.0, 1.0);
	poeg_alpha_lifetime_mask_texturing(albedo, phase, c_alife, 0.0);
	poeg_shimmer(albedo);
	// @Texturing_Final.
	poeg_shimmermulti(albedo, shim_multi, shim_ctrl);
	// Buffer write: signed = xy - zw (siren_distort convention; post scales by 0.05).
	ALBEDO = vec3(albedo.xy - albedo.zw, 0.0);
}
