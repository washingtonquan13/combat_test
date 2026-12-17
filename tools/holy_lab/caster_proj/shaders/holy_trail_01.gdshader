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
	pos = holy_trail_scale(pos, piv, PCURVE(c_scale, t_phase));
	HOLY_TRAIL_END
}

void fragment() {
	float T = POE_T;
	// PoE Trail_UVSelect: rot .5, tile (.35, .35), scroll 0, no random offset in this graph.
	vec2 uv = holy_trail_uvselect(t_uvn, 0.5, vec2(0.3499999940395355), vec2(0.0), 0.0, T);
	vec4 tx = texture(tex_base, uv);
	vec4 albedo = vec4(poe_srgb(tx.rgb), tx.a) * t_vc;
	vec3 emissive = vec3(0.0);
	// @Texturing, mat order.
	albedo.w = holy_lum_alpha(albedo, 0.0, 0.3499999940395355);
	albedo.w = holy_trail_phase_mask(albedo.w, PCURVE(c_phase, t_phase), 0.3499999940395355);
	albedo.w = holy_trail_width_mask(albedo.w, t_uvn.y, 1.0, 0.0, 0.25);
	albedo.w = holy_trail_dist_mask(albedo.w, t_dist, 100.0, 0.0);
	// PoE ChannelToChannel (alpha -> emissive): emissive = max(curve(a), 0), a = sat(a).
	emissive = max(vec3(PCURVE(c_c2c, albedo.w)), vec3(0.0));
	albedo.w = poe_sat(albedo.w);
	// PoE Channel_Randomness: h = HS(seed, gid + synced, pass); emissive *= lerp(.8, 1, SS(0, 0)(h.z)).
	vec3 h = poe_hs(vec3(t_seed, poe_nid(14.0) + synced_seed, poe_nid(100.0)));
	emissive *= mix(rand_range.x, rand_range.y, poe_ss(0.0, 0.0, h.z));
	albedo.w = poe_sat(albedo.w);
	// PoE Channel_LookUpColor, selection 2 -> reads emissive.x, writes emissive.
	emissive = PLOOKUP(c_lr, c_lg, c_lb, c_la, emissive.x, lut_mult, lut_limit);
	albedo.w = poe_sat(albedo.w);
	// PoE Color_TrailPhase_AlbedoMulti_Tex / EmissiveMulti_Tex.
	albedo.rgb *= max(PCURVE(c_amul, t_phase), 0.0);
	emissive *= max(PCURVE(c_emul, t_phase), 0.0);
	// @Texturing_Final: Alpha_Multiply x2, saturated.
	albedo.w = poe_sat(albedo.w * 2.0);
	// @PreLighting_Final: DarkenTex_PreLight, scale 0.
	albedo.rgb *= 0.0;

	ALBEDO = albedo.rgb + emissive;
	ALPHA = albedo.w;
}
