// LAB ONLY. PoE2 light_proj_trail_02_r.trl material (trail T2).
// Stack (PoE mat order): DisableLighting, Trail_UVSelect, BasicColourLod,
// LuminanceAlpha, Alpha_TrailPhase_Mask, Alpha_TrailWidth_Mask,
// Alpha_TrailDistance_Mask, VTX_TrailPhase_Scale, HDR, ChannelToChannel,
// Channel_Randomness, Channel_LookUpColor, DarkenTex_PreLight, ForceAlpha,
// DisableZWrites, RenderOrder_01, VTX_TrailPhase_VarianceScale,
// Lightning_Flicker (writes PixelTmp1.z, which nothing reads: dead),
// VTX_CurlNoise.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, world_vertex_coords;

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/caster_proj_graphs.gdshaderinc"
#include "holy_trail.gdshaderinc"

uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // noise_grunge_03, PoE srgb
PCURVE_U(c_phase);   // PoE: Alpha Curve [0:1 1:0S]
PCURVE_U(c_scale);   // PoE: Scale Curve [0:0 .06947:12.31S 1:17.3S]
PCURVE_U(c_var);     // PoE: Variance Curve [0:2.439 1:4.792S]
PCURVE_U(c_c2c);     // PoE: Adjustment Curve [0:0 .8012:1F 1:1S]
PCURVE_U(c_lr);
PCURVE_U(c_lg);
PCURVE_U(c_lb);
PCURVE_U(c_la);
uniform float var_freq = 4.0;
uniform vec2 rand_range = vec2(0.7999999523162842, 1.1999999284744263);
uniform float lut_mult = 5.0;
uniform float lut_limit = 100.0;

void vertex() {
	HOLY_TRAIL_BEGIN
	// LocalTransform, mat order: Scale (7), VarianceScale (16), CurlNoise (18).
	poeg_vtx_trailphase_scale(pos, piv, t_phase, c_scale);
	poeg_vtx_trailphase_variancescale(pos, piv, t_uvsq, t_phase, t_seed, var_freq, c_var);
	poeg_vtx_curlnoise(pos, t_phase, t_seed, POE_T, vec2(0.25, 0.75), vec2(0.5, 3.5), vec3(0.0, 0.0, 1.0));
	HOLY_TRAIL_END
}

void fragment() {
	float T = POE_T;
	vec2 uv = UV;
	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	vec3 emissive = vec3(0.0);
	// @PixelInit/UVSetup: Trail_UVSelect, rot .5, scroll (.1, 0), tile (.1, .5),
	// "UV Random Offset per Trail" 1: + (seed - .5) * 2 * 400 (scalar, both axes).
	poeg_trail_uvselect(uv, t_uvn, t_seed, T, 0.5, vec2(0.10000000149011612, 0.0), vec2(0.10000000149011612, 0.5), true);
	// @Texturing_Init: BasicColourLod, lod 2.
	poeg_basiccolourlod(albedo, uv, t_vc, 2.0, tex_base, true);
	// @Texturing, mat order.
	poeg_luminancealpha(albedo, 0.6000000238418579, 0.0);
	poeg_alpha_trailphase_mask(albedo, t_phase, c_phase, 0.5);
	poeg_alpha_trailwidth_mask(albedo, t_uvn, vec2(1.0, 0.1860000044107437), 0.25);
	poeg_alpha_traildistance_mask(albedo, t_dist, vec2(0.0), 100.0, 0.5);
	poeg_channeltochannel(albedo, emissive, 2, c_c2c, 1, 3);   // alpha -> emissive, replace
	poeg_channel_randomness(albedo, emissive, t_seed, 10.0, rand_range);
	poeg_channel_lookupcolor(albedo, emissive, c_lr, c_lg, c_lb, c_la, 2, lut_mult, lut_limit);
	// @PreLighting_Final.
	poeg_darkentex_prelight(albedo, 0.0);

	ALBEDO = albedo.rgb + emissive;
	ALPHA = albedo.w;
}
