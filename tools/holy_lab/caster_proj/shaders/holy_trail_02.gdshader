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

#include "holy_common.gdshaderinc"
#include "holy_trail.gdshaderinc"

uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // noise_grunge_03, PoE srgb
HCURVE_U(c_phase);   // PoE: Alpha Curve [0:1 1:0S]
HCURVE_U(c_scale);   // PoE: Scale Curve [0:0 .06947:12.31S 1:17.3S]
HCURVE_U(c_var);     // PoE: Variance Curve [0:2.439 1:4.792S]
HCURVE_U(c_c2c);     // PoE: Adjustment Curve [0:0 .8012:1F 1:1S]
HCURVE_U(c_lr);
HCURVE_U(c_lg);
HCURVE_U(c_lb);
HCURVE_U(c_la);
uniform float var_freq = 4.0;
uniform vec2 rand_range = vec2(0.7999999523162842, 1.1999999284744263);
uniform float lut_mult = 5.0;
uniform float lut_limit = 100.0;

void vertex() {
	HOLY_TRAIL_BEGIN
	// LocalTransform, mat order: Scale (7), VarianceScale (16), CurlNoise (18).
	pos = holy_trail_scale(pos, piv, HCURVE(c_scale, t_phase));
	pos = holy_trail_varscale(pos, piv, t_uvsq.x, var_freq, t_seed, HCURVE(c_var, t_phase));
	pos = holy_trail_curl(pos, t_phase, t_seed, HOLY_T);
	HOLY_TRAIL_END
}

void fragment() {
	float T = HOLY_T;
	// PoE Trail_UVSelect: rot .5, tile (.1, .5), scroll (.1, 0),
	// "UV Random Offset per Trail" 1: uv*tile + (seed - .5) * 2 * 400 (scalar, both axes).
	vec2 uv = holy_trail_uvselect(t_uvn, 0.5, vec2(0.10000000149011612, 0.5), vec2(0.10000000149011612, 0.0),
			(t_seed - 0.5) * 2.0 * 400.0, T);
	// PoE BasicColourLod, lod 2.
	vec4 tx = textureLod(tex_base, uv, 2.0);
	vec4 albedo = vec4(holy_srgb(tx.rgb), tx.a) * t_vc;
	vec3 emissive = vec3(0.0);
	// @Texturing, mat order.
	albedo.w = holy_lum_alpha(albedo, 0.0, 0.6000000238418579);
	albedo.w = holy_trail_phase_mask(albedo.w, HCURVE(c_phase, t_phase), 0.5);
	albedo.w = holy_trail_width_mask(albedo.w, t_uvn.y, 1.0, 0.1860000044107437, 0.25);
	albedo.w = holy_trail_dist_mask(albedo.w, t_dist, 100.0, 0.5);
	emissive = max(vec3(HCURVE(c_c2c, albedo.w)), vec3(0.0));
	albedo.w = holy_sat(albedo.w);
	vec3 h = holy_hs(vec3(t_seed, holy_nid(10.0) + synced_seed, holy_nid(100.0)));
	emissive *= mix(rand_range.x, rand_range.y, holy_ss(0.0, 0.0, h.z));
	emissive = HLOOKUP(c_lr, c_lg, c_lb, c_la, emissive.x, lut_mult, lut_limit);
	// @PreLighting_Final: DarkenTex_PreLight, scale 0.
	albedo.rgb *= 0.0;

	ALBEDO = albedo.rgb + emissive;
	ALPHA = albedo.w;
}
