// LAB ONLY. PoE2 explosion_flare_r.mat (light_proj_impact.pet, emitter E6), face lock Camera.
// Stack (PoE mat order): ForceAdditive, DisableLighting, Scale_OverLife [process],
// MASK_TextureStatic, ChannelToChannel, Color_Lifetime_AlbedoMulti_Texturing,
// Vibrance_Albedo, SoftAlphaParticle, ZBias, Rotate_Local [process],
// Alpha_Lifetime_Mask_PreLight.
// PoE: ForceAdditive = SrcAlpha/One -> blend_add; DisableLighting -> unshaded
// (pixel = albedo + emissive, alpha = albedo.w).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "holy_sprite.gdshaderinc"

uniform sampler2D tex_mask : filter_linear_mipmap, repeat_enable;   // shockwave_impact_02 (our bake)
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
PCURVE_U(c_remap);   // PoE: Texture Remap [0:0 1:1]
PCURVE_U(c_c2c);     // PoE: Adjustment Curve [0:0S .6704:.3825S 1:1]
PCURVE_U(c_amul);    // PoE: Albedo Multiplier Curve [0:0 .1295:1S 1:0S]
PCURVE_U(c_alife);   // PoE: Alpha Mask Curve [0:1 1:0S]
uniform vec3 vib_hue = vec3(1.0, 0.6010770797729492, 0.2499999850988388);  // PoE
uniform float vib_intensity = 5.0;                                          // PoE
uniform float soft_cm = 10.0;                                               // PoE: Distance
uniform float zbias = 0.3;                                                  // PoE: DepthChange (x 100 cm)

void vertex() {
	HOLY_SPRITE_BEGIN
	HOLY_SPRITE_END
}

void fragment() {
	float phase = v_cus.y;
	float seed = v_cus.z;
	float T = POE_T;
	// PoE ZBias (@UVSetup): pos += DepthChange * 100 cm * normalize(cam - pos); custom depth.
	// View space (camera at 0). Step capped short of the camera (NOT IN SOURCE, siren precedent).
	float vlen = length(VERTEX);
	vec3 zp = VERTEX - VERTEX / max(vlen, 1e-6) * min(zbias, max(vlen - 0.01, 0.0));
	vec4 zc = PROJECTION_MATRIX * vec4(zp, 1.0);
	DEPTH = clamp(zc.z / zc.w, 0.0, 1.0);

	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	// PoE MASK_TextureStatic: Channel to Affect 1 (alpha), Texture Channel 1, tiling 1, no scroll.
	vec3 h = poe_hs(vec3(poe_nid(3.0) + synced_seed, seed, poe_nid(100.0)));
	vec2 muv = poe_mask_uv(UV - 0.5, h, vec4(1.0), vec2(1.0), vec4(0.0), vec4(0.0), vec2(0.0), T);
	float m = textureLod(tex_mask, muv, 0.0).r;
	albedo.w = poe_sat(max(PCURVE(c_remap, m), 0.0));
	// PoE ChannelToChannel from alpha -> albedo rgb.
	albedo.rgb = max(vec3(PCURVE(c_c2c, albedo.w)), vec3(0.0));
	albedo.w = poe_sat(albedo.w);
	// PoE Color_Lifetime_AlbedoMulti_Texturing, erosion 0.
	float c = max(PCURVE(c_amul, phase), 0.0);
	albedo.rgb = mix(albedo.rgb * c, poe_sat3(albedo.rgb - (1.0 - c)), 0.0);
	// PoE Vibrance_Albedo (@Texturing_Final): Vibrance(lum * Range 1, Hue) * Boost (1,1,1) * Intensity.
	albedo.rgb = poe_vibrance(poe_luma(albedo.rgb) * 1.0, vib_hue) * vec3(1.0) * vib_intensity;
	// PoE SoftAlphaParticle: a *= sat(SS(0, 0)(DepthDistance(ZBias-moved pos) / Distance)).
	float dd = poe_depth_distance_cm(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX, zp);
	albedo.w = poe_sat(poe_ss(0.0, 0.0, dd / soft_cm)) * albedo.w;
	// PoE Alpha_Lifetime_Mask_PreLight, erosion 1.
	float l = max(PCURVE(c_alife, phase), 0.0);
	albedo.w = poe_sat(mix(albedo.w * l, albedo.w - (1.0 - l), 1.0));

	ALBEDO = albedo.rgb;
	ALPHA = albedo.w;
}
