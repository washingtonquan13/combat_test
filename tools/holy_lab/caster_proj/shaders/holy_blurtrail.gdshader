// LAB ONLY. PoE2 blurtrail_01_r.trl material (trail T0). Its only screen
// output that matters is PostFX_TrailPhase_Blur's BlurOffset; it is rendered
// into the distortion buffer the siren way (blend_add, ALBEDO = screen delta),
// materials.gd tags it meta post_layer "blur".
// NOT IN SOURCE: the holy lab has no post pass to consume the buffer.
// INFERRED: like the siren blur materials, the albedo colour is not drawn to
// the frame (the mat's ForceAlpha colour is not shown).
// Stack (PoE mat order): Trail_UVSelect, BasicColour, ForceAlpha, LuminanceAlpha,
// Alpha_Multiply, Alpha_TrailPhase_Mask, Alpha_TrailWidth_Mask,
// MASK_TextureStatic (subtract), DisableZWrites, RenderOrder_01,
// VTX_TrailPhase_Scale, Alpha_TrailGradient_Mask, PostFX_TrailPhase_Blur,
// CameraDepthBias, VTX_TrailPhase_VarianceScale, VTX_CurlNoise.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, world_vertex_coords;

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "holy_trail.gdshaderinc"

uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // noise_caustic_011, PoE srgb
uniform sampler2D tex_mask : filter_linear_mipmap, repeat_enable;   // noise_caustic_01
PCURVE_U(c_phase);   // PoE: Alpha Curve [0:0S .0991:1S 1:0]
PCURVE_U(c_remap);   // PoE: Texture Remap [0:1 .84:0F 1:0]
PCURVE_U(c_scale);   // PoE: Scale Curve [0:13.51 1:13.51S]
PCURVE_U(c_grad);    // PoE: TrailGradient Alpha Curve [0:1 .5839:1F 1:0]
PCURVE_U(c_blur);    // PoE: Blur Phase [0:1S 1:0S]
PCURVE_U(c_var);     // PoE: Variance Curve [0:2.144 1:2.144]
uniform float var_freq = 8.0;
uniform float cam_bias_cm = 50.0;
uniform vec3 blur_xyz = vec3(50.0, 0.0, 0.0);   // PoE: Blur Intensity (XYZ), TBN space cm

void vertex() {
	HOLY_TRAIL_BEGIN
	// LocalTransform, mat order: Scale (10), VarianceScale (14), CurlNoise (15).
	pos = holy_trail_scale(pos, piv, PCURVE(c_scale, t_phase));
	pos = holy_trail_varscale(pos, piv, t_uvsq.x, var_freq, t_seed, PCURVE(c_var, t_phase));
	pos = holy_trail_curl(pos, t_phase, t_seed, POE_T);
	// PoE CameraDepthBias (WorldTransform_Final): pos += normalize(cam - pos) * 50 cm.
	pos += normalize(CAMERA_POSITION_WORLD - pos) * cam_bias_cm * 0.01;
	HOLY_TRAIL_END
}

void fragment() {
	float T = POE_T;
	// PoE Trail_UVSelect: rot .5, tile (.25, 1), scroll (1, 0). "UV Random
	// Offset per Trail" unset: SelectFloat2 condition 0 -> O = 0.
	vec2 uv = holy_trail_uvselect(t_uvn, 0.5, vec2(0.25, 1.0), vec2(1.0, 0.0), 0.0, T);
	// PoE BasicColour (@Texturing_Init).
	vec4 tx = texture(tex_base, uv);
	vec4 albedo = vec4(poe_srgb(tx.rgb), tx.a) * t_vc;
	// @Texturing, mat order.
	albedo.w = holy_lum_alpha(albedo, 0.0, 0.5);                          // LuminanceAlpha c 0 s .5
	albedo.w = holy_trail_phase_mask(albedo.w, PCURVE(c_phase, t_phase), 0.0);
	albedo.w = holy_trail_width_mask(albedo.w, t_uvn.y, 1.0, 0.0, 0.25); // Smoothstep default (1, 0)
	// PoE MASK_TextureStatic: affect 1 (alpha), op 1 (subtract), tex channel 1,
	// tiling (.25, .25, .5, .5), scroll/offset/rotation 0.
	vec3 h = poe_hs(vec3(poe_nid(7.0) + synced_seed, t_seed, poe_nid(100.0)));
	vec2 muv = poe_mask_uv(uv - 0.5, h, vec4(0.25, 0.25, 0.5, 0.5), vec2(1.0), vec4(0.0), vec4(0.0), vec2(0.0), T);
	float r = PCURVE(c_remap, textureLod(tex_mask, muv, 0.0).r);
	albedo.w = poe_sat(poe_sat(albedo.w - max(r, 0.0)));
	// PoE Alpha_TrailGradient_Mask, er 1. INFERRED: TrailGradient = UV.x (0 tip .. 1 tail).
	float g = PCURVE(c_grad, t_uvn.x);
	albedo.w = mix(albedo.w * g, poe_sat(albedo.w - (1.0 - g)), 1.0);
	// @Texturing_Final: Alpha_Multiply x2, saturated.
	albedo.w = poe_sat(albedo.w * 2.0);
	// @PreLighting: PostFX_TrailPhase_Blur.
	//   k = sat(a) * TBN * (50, 0, 0) cm * sat(BlurPhase(phase))
	//   BlurOffset += (Project(p) - Project(p + k)).xy / 0.05
	// The siren post multiplies by 0.05 again, so the screen delta is stored.
	vec3 kw = t_tan * blur_xyz.x * 0.01 * poe_sat(albedo.w) * poe_sat(PCURVE(c_blur, t_phase));
	vec2 p0 = poe_project(PROJECTION_MATRIX, VERTEX);
	vec2 v = p0 - poe_project(PROJECTION_MATRIX, VERTEX + mat3(VIEW_MATRIX) * kw);
	float ysg = sign(dFdy(p0.y) * dFdy(SCREEN_UV.y) + dFdx(p0.y) * dFdx(SCREEN_UV.y));
	v.y *= ysg == 0.0 ? 1.0 : ysg;
	ALBEDO = vec3(v, 0.0);
}
