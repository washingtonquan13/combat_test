// LAB ONLY. PoE2 light_imp_embers_01_r.mat (E2, face lock Camera_Velocity) and
// light_imp_sparks_01_r.mat (E3, Old_Camera_Velocity): same graph stack, the
// mats differ only in parameters (set by materials.gd).
// Stack (PoE mat order): DisableAlphaTesting, DisableLighting, ForceAddablend,
// DisableZWrites, Scale_OverLife [process], VelocityScale_XYZ [process],
// MASK_TextureStatic_Atlas, Alpha_Lifetime_Mask_Texturing, ChannelToChannel,
// MASK_TextureStatic (Noise_009), Color_Lifetime_AlbedoMulti_Texturing,
// Channel_LookUpColor; sparks add IndirectLightMult 0.25 (no-op unlit).
// No BasicColour: albedo rgb starts at InitMaterial (0, 1, 0) and ChannelToChannel
// overwrites it.
// INFERRED: ForceAddablend = premultiplied blend (One, OneMinusSrcAlpha):
// rgb is added, alpha occludes.
shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/caster_proj_graphs.gdshaderinc"
#include "holy_sprite.gdshaderinc"

uniform sampler2D tex_atlas : filter_linear_mipmap, repeat_enable;   // powder_sparkFB_01 5x5 (our bake)
uniform sampler2D tex_noise : filter_linear_mipmap, repeat_enable;   // Noise_009 (our bake)
uniform vec2 atlas_frames = vec2(5.0, 5.0);   // PoE: Number of Frames
PCURVE_U(c_aremap);  // PoE: atlas Texture Remap [0:0S 1:1]
PCURVE_U(c_alife);   // PoE: Alpha Mask Curve
PCURVE_U(c_c2c);     // PoE: Adjustment Curve
PCURVE_U(c_nremap);  // PoE: Noise_009 remap [0:.35S .325:.35F .55:1.1F 1:1.1S]
PCURVE_U(c_amul);    // PoE: Albedo Multiplier Curve
uniform float amul_er = 0.75;                // PoE: Erosion Intensity
PCURVE_U(c_lr);
PCURVE_U(c_lg);
PCURVE_U(c_lb);
PCURVE_U(c_la);
uniform float lut_mult = 20.0;
uniform float lut_limit = 100.0;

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
	// @Texturing, mat order.
	// MASK_TextureStatic_Atlas: affect 1 (replace), tiling 1, scroll 0, mip 0.
	poeg_mask_texturestatic_atlas(albedo, UV, seed, T, tex_atlas, vec4(1.0), vec4(0.0), atlas_frames, 0.0, c_aremap);
	poeg_alpha_lifetime_mask_texturing(albedo, phase, c_alife, 0.0);
	poeg_channeltochannel(albedo, emissive, 0, c_c2c, 1, 3);   // alpha -> albedo rgb
	// MASK_TextureStatic Noise_009: UV Type 2 (WorldPos_cm.xy * 0.0024), affect 0, op 2 (multiply).
	poeg_mask_texturestatic(albedo, emissive, UV, v_wp, seed, 9.0, T, 0, tex_noise, vec2(0.0), 2,
			vec4(0.25, 0.5, 0.25, 0.5), vec2(1.0), vec4(-0.01, 0.01, -0.01, 0.01), vec4(0.0), 0.0, c_nremap, 2);
	poeg_color_lifetime_albedomulti_texturing(albedo, phase, c_amul, amul_er);
	poeg_channel_lookupcolor(albedo, emissive, c_lr, c_lg, c_lb, c_la, 0, lut_mult, lut_limit);   // selection None

	ALBEDO = albedo.rgb;
	ALPHA = albedo.w;
}
