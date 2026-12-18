// LAB ONLY. PoE2 light_proj_trail_01.trl material (trail T1).
// Stack (PoE mat order): Trail_UVSelect, BasicColour, ForceAlpha, LuminanceAlpha,
// Alpha_Multiply, Alpha_TrailPhase_Mask, Alpha_TrailWidth_Mask, DisableZWrites,
// RenderOrder_01, VTX_TrailPhase_Scale, DarkenTex_PreLight, DisableLighting,
// Alpha_TrailDistance_Mask, ChannelToChannel, Channel_Randomness,
// Channel_LookUpColor, HDR, IndirectLightMult (no-op unlit),
// Color_TrailPhase_AlbedoMulti_Tex, Color_TrailPhase_EmissiveMulti_Tex.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, world_vertex_coords;

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/caster_proj_graphs.gdshaderinc"
#include "holy_trail.gdshaderinc"

uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // noise_grunge_04, PoE srgb
PCURVE_U(c_phase);   // PoE: Alpha Curve [0:.4959S .05113:1 1:0S]
PCURVE_U(c_scale);   // PoE: Scale Curve [0:1.05 .2242:18F 1:0S]
PCURVE_U(c_c2c);     // PoE: Adjustment Curve [0:0 .375:.7843S 1:1S]
PCURVE_U(c_lr);
PCURVE_U(c_lg);
PCURVE_U(c_lb);
PCURVE_U(c_la);
PCURVE_U(c_amul);    // PoE: AlbedoMulti Controls [0:1 Custom 1:0]
PCURVE_U(c_emul);    // PoE: EmissiveMulti Controls [0:1 Custom 1:0]
uniform vec2 rand_range = vec2(0.7999999523162842, 1.0);   // PoE: Randomness Value
uniform float lut_mult = 5.0;
uniform float lut_limit = 100.0;

void vertex() {
	HOLY_TRAIL_BEGIN
	// LocalTransform.
	poeg_vtx_trailphase_scale(pos, piv, t_phase, c_scale);
	HOLY_TRAIL_END
}

void fragment() {
	float T = POE_T;
	vec2 uv = UV;
	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	vec3 emissive = vec3(0.0);
	// @PixelInit/UVSetup: Trail_UVSelect, rot .5, scroll 0, tile (.35, .35), no random offset.
	poeg_trail_uvselect(uv, t_uvn, t_seed, T, 0.5, vec2(0.0), vec2(0.3499999940395355), false);
	// @Texturing_Init.
	poeg_basiccolour(albedo, uv, t_vc, tex_base, true);
	// @Texturing, mat order.
	poeg_luminancealpha(albedo, 0.3499999940395355, 0.0);
	poeg_alpha_trailphase_mask(albedo, t_phase, c_phase, 0.3499999940395355);
	poeg_alpha_trailwidth_mask(albedo, t_uvn, vec2(1.0, 0.0), 0.25);
	poeg_alpha_traildistance_mask(albedo, t_dist, vec2(0.0), 100.0, 0.0);
	poeg_channeltochannel(albedo, emissive, 2, c_c2c, 1, 3);   // alpha -> emissive, replace
	poeg_channel_randomness(albedo, emissive, t_seed, 14.0, rand_range);
	poeg_channel_lookupcolor(albedo, emissive, c_lr, c_lg, c_lb, c_la, 2, lut_mult, lut_limit);
	poeg_color_trailphase_albedomulti_tex(albedo, t_phase, c_amul);
	poeg_color_trailphase_emissivemulti_tex(emissive, t_phase, c_emul);
	// @Texturing_Final.
	poeg_alpha_multiply(albedo, 2.0);
	// @PreLighting_Final.
	poeg_darkentex_prelight(albedo, 0.0);

	ALBEDO = albedo.rgb + emissive;
	ALPHA = albedo.w;
}
