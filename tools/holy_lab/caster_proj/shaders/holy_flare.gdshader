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
#include "res://tools/poe_lib/lab_graphs/caster_proj_graphs.gdshaderinc"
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
	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	vec3 emissive = vec3(0.0);
	// @UVSetup: ZBias; zp = the moved view-space position (read again by SoftAlphaParticle).
	vec3 zp = VERTEX;
	float zdepth;
	poeg_zbias(zp, zdepth, PROJECTION_MATRIX, zbias);
	DEPTH = zdepth;
	// @Texturing, mat order.
	// MASK_TextureStatic: affect 1 (alpha), op unset (replace), tiling 1, no scroll.
	poeg_mask_texturestatic(albedo, emissive, UV, v_wp, seed, 3.0, T, 1, tex_mask, vec2(0.0), 0,
			vec4(1.0), vec2(1.0), vec4(0.0), vec4(0.0), 0.0, c_remap, 3);
	poeg_channeltochannel(albedo, emissive, 0, c_c2c, 1, 3);   // alpha -> albedo rgb
	poeg_color_lifetime_albedomulti_texturing(albedo, phase, c_amul, 0.0);
	poeg_softalphaparticle(albedo, zp, SCREEN_UV, INV_PROJECTION_MATRIX, depth_tex, vec2(0.0), soft_cm);
	// @Texturing_Final: Vibrance_Albedo, Range 1, Boost (1, 1, 1).
	poeg_vibrance_albedo(albedo, 1.0, vib_hue, vec3(1.0), vib_intensity);
	// @PreLighting.
	poeg_alpha_lifetime_mask_prelight(albedo, phase, c_alife, 1.0);

	ALBEDO = albedo.rgb;
	ALPHA = albedo.w;
}
