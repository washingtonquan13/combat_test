// LAB ONLY. PoE2 projectile_main.trl material (trail T3, the projectile body).
// Stack (PoE mat order): ForceAlpha, DisableLighting, VTX_TrailPhase_Scale,
// Trail_UVSelect, MASK_TextureStatic, Alpha_TrailPhase_Mask,
// Alpha_TrailWidth_Mask_Spline, ChannelToChannel, PerParticle_AlbedoMulti_Tex,
// Channel_LookUpColor, Alpha_TrailDistance_Mask, VTX_TrailPhase_Displacement,
// MASK_DispersedTextureStatic, Channel_LookUpColor,
// Color_TrailPhase_AlbedoMulti_Tex, Color_TrailPhase_EmissiveMulti.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, world_vertex_coords;

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/caster_proj_graphs.gdshaderinc"
#include "holy_trail.gdshaderinc"

uniform sampler2D tex_mask : filter_linear_mipmap, repeat_enable;   // noise_caustic_05
uniform sampler2D tex_disp : filter_linear_mipmap, repeat_enable;   // noise_wave_2_10
PCURVE_U(c_scale);   // PoE: Scale Curve [0:1.323 .08694:13C(0,0) 1:8.976]
PCURVE_U(c_remap);   // PoE: mask Texture Remap [0:0 .245:.11S .935:1S 1:1]
PCURVE_U(c_phase);   // PoE: Alpha Curve [0:1.25S .07002:1.25C 1:0]
PCURVE_U(c_width);   // PoE: width Alpha Curve [0:0S .5:1F 1:0S]
PCURVE_U(c_c2c);     // PoE: Adjustment Curve [0:0C(0,.861) .8251:1S 1:1]
PCURVE_U(c_l0r);     // PoE: LookUp 1 (albedo.x)
PCURVE_U(c_l0g);
PCURVE_U(c_l0b);
PCURVE_U(c_l0a);
PCURVE_U(c_disp);    // PoE: Displacement RANDOMNESS Curve [0:0S 1:.3]
PCURVE_U(c_dremap);  // PoE: dispersed Texture Remap [0:0 .7489:.3663 1:1]
PCURVE_U(c_l1r);     // PoE: LookUp 2 (emissive.x)
PCURVE_U(c_l1g);
PCURVE_U(c_l1b);
PCURVE_U(c_l1a);
PCURVE_U(c_amul);    // PoE: AlbedoMulti Controls [0:1 .748:.6904 1:0]
PCURVE_U(c_emul);    // PoE: EmissiveMulti Controls [0:1 .2265:.3582 1:0]

void vertex() {
	HOLY_TRAIL_BEGIN
	// LocalTransform, mat order: Scale (2), Displacement (11).
	poeg_vtx_trailphase_scale(pos, piv, t_phase, c_scale);
	// Displacement: frequency 1, scrolling (0, -.1), X/Y/Z offsets [0:0 1:0].
	poeg_vtx_trailphase_displacement(pos, t_uvsq, t_phase, t_seed, POE_T, 1.0, vec2(0.0, -0.10000000149011612), c_disp);
	HOLY_TRAIL_END
}

void fragment() {
	float T = POE_T;
	vec2 uv = UV;
	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	vec3 emissive = vec3(0.0);
	// @PixelInit/UVSetup: Trail_UVSelect, rot 0, scroll 0, tile 1, no random offset.
	poeg_trail_uvselect(uv, t_uvn, t_seed, T, 0.0, vec2(0.0), vec2(1.0), false);
	// @Texturing, mat order.
	// MASK_TextureStatic: affect 1 (alpha), op unset (replace), tiling (.3, .3, .6, .7),
	// scroll (1, 1, 0, 0), offset (-4, 4, -4, 4).
	poeg_mask_texturestatic(albedo, emissive, uv, t_wp, t_seed, 4.0, T, 1, tex_mask, vec2(0.0), 0,
			vec4(0.30000001192092896, 0.30000001192092896, 0.6000000238418579, 0.699999988079071), vec2(1.0),
			vec4(1.0, 1.0, 0.0, 0.0), vec4(-4.0, 4.0, -4.0, 4.0), 0.0, c_remap, 3);
	poeg_alpha_trailphase_mask(albedo, t_phase, c_phase, 0.44999998807907104);
	poeg_alpha_trailwidth_mask_spline(albedo, t_uvn, c_width, 0.0);
	poeg_channeltochannel(albedo, emissive, 0, c_c2c, 1, 3);   // alpha -> albedo rgb
	poeg_perparticle_albedomulti_tex(albedo, t_seed, vec2(0.0), vec2(0.5, 1.0));
	poeg_channel_lookupcolor(albedo, emissive, c_l0r, c_l0g, c_l0b, c_l0a, 0, 1.5, 10.0);
	poeg_alpha_traildistance_mask(albedo, t_dist, vec2(0.0), 150.0, 0.3709999918937683);
	poeg_mask_dispersedtexturestatic(albedo, emissive, uv, t_seed, T, c_dremap, tex_disp, vec4(1.0),
			vec4(1.0, 1.0, 0.0, 0.0), vec2(0.05000000074505806), 0.0);
	poeg_channel_lookupcolor(albedo, emissive, c_l1r, c_l1g, c_l1b, c_l1a, 2, 1.0, 10.0);
	poeg_color_trailphase_albedomulti_tex(albedo, t_phase, c_amul);
	// @Texturing_Calc.
	poeg_color_trailphase_emissivemulti(emissive, t_phase, c_emul);

	ALBEDO = albedo.rgb + emissive;
	ALPHA = albedo.w;
}
