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
#include "res://tools/poe_lib/lab_graphs/caster_proj_graphs.gdshaderinc"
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
	poeg_vtx_trailphase_scale(pos, piv, t_phase, c_scale);
	poeg_vtx_trailphase_variancescale(pos, piv, t_uvsq, t_phase, t_seed, var_freq, c_var);
	poeg_vtx_curlnoise(pos, t_phase, t_seed, POE_T, vec2(0.25, 0.75), vec2(0.5, 3.5), vec3(0.0, 0.0, 1.0));
	// WorldTransform_Final.
	poeg_cameradepthbias(pos, CAMERA_POSITION_WORLD, cam_bias_cm);
	HOLY_TRAIL_END
}

void fragment() {
	float T = POE_T;
	vec2 uv = UV;
	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	vec3 emissive = vec3(0.0);
	// @PixelInit/UVSetup: Trail_UVSelect, rot .5, scroll (1, 0), tile (.25, 1), no random offset.
	poeg_trail_uvselect(uv, t_uvn, t_seed, T, 0.5, vec2(1.0, 0.0), vec2(0.25, 1.0), false);
	// @Texturing_Init.
	poeg_basiccolour(albedo, uv, t_vc, tex_base, true);
	// @Texturing, mat order.
	poeg_luminancealpha(albedo, 0.5, 0.0);
	poeg_alpha_trailphase_mask(albedo, t_phase, c_phase, 0.0);
	poeg_alpha_trailwidth_mask(albedo, t_uvn, vec2(1.0, 0.0), 0.25);   // Smoothstep default (1, 0)
	// MASK_TextureStatic: affect 1 (alpha), op 1 (subtract), tiling (.25, .25, .5, .5).
	poeg_mask_texturestatic(albedo, emissive, uv, t_wp, t_seed, 7.0, T, 1, tex_mask, vec2(0.0), 0,
			vec4(0.25, 0.25, 0.5, 0.5), vec2(1.0), vec4(0.0), vec4(0.0), 0.0, c_remap, 1);
	poeg_alpha_trailgradient_mask(albedo, t_uvn, c_grad, 1.0);
	// @Texturing_Final.
	poeg_alpha_multiply(albedo, 2.0);
	// @PreLighting: PostFX_TrailPhase_Blur (screen delta into the blur buffer).
	vec2 blur = vec2(0.0);
	poeg_postfx_trailphase_blur(blur, albedo, t_tan, VERTEX, PROJECTION_MATRIX, VIEW_MATRIX, t_phase, blur_xyz, c_blur);
	// Lab glue: screen-space y sign of the render target.
	vec2 p0 = poe_project(PROJECTION_MATRIX, VERTEX);
	float ysg = sign(dFdy(p0.y) * dFdy(SCREEN_UV.y) + dFdx(p0.y) * dFdx(SCREEN_UV.y));
	blur.y *= ysg == 0.0 ? 1.0 : ysg;
	ALBEDO = vec3(blur, 0.0);
}
