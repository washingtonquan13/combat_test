// LAB ONLY. PoE2 light_imp_core_01_r.mat (light_proj_impact.pet, emitter E0),
// mp_sphere mesh, face lock Camera.
// Stack (PoE mat order): ForceAdditive, Animation_ParticleTime, MASK_TextureStatic,
// DarkenTex, PXL_Mask_Texture, MASK_FresnelStatic, ChannelToChannel,
// Channel_LookUpColor, IndirectLight_Multiplier (no-op unlit).
// PoE: no DisableLighting node in this mat, but albedo rgb is darkened to 0 and all
// colour is emissive; MultiplyIndirectLight only scales indirect light.
// INFERRED: rendered unshaded (pixel = albedo + emissive = emissive).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/caster_proj_graphs.gdshaderinc"
#include "holy_sprite.gdshaderinc"

uniform sampler2D tex_mask : filter_linear_mipmap, repeat_enable;   // Noise_001 (our bake)
uniform sampler2D tex_pxl : filter_linear_mipmap, repeat_enable;    // noise_grunge_03, PoE srgb
PCURVE_U(c_ptime);   // PoE: Lifetime Curve CTRL [0:1 1:0]
PCURVE_U(c_remap);   // PoE: Texture Remap [0:0 1:1S]
PCURVE_U(c_premap);  // PoE: PXL Texture Remap [0:.2549 1:1S]
PCURVE_U(c_panim);   // PoE: Animation Time Control Curve [0:0S .4682:.2843S 1:1]
PCURVE_U(c_fres);    // PoE: Mask Shape [0:0 1:1]
PCURVE_U(c_c2c);     // PoE: Adjustment Curve [0:0 .6312:.5041S 1:1S]
PCURVE_U(c_lr);
PCURVE_U(c_lg);
PCURVE_U(c_lb);
PCURVE_U(c_la);
uniform float lut_mult = 5.0;      // PoE: Final Color Multiplier
uniform float lut_limit = 100.0;   // PoE: HDR Limiter

void vertex() {
	HOLY_SPRITE_BEGIN
	HOLY_SPRITE_END
}

void fragment() {
	float phase = v_cus.y;
	float seed = v_cus.z;
	float T = POE_T;
	vec4 tmp5 = vec4(0.0);                    // PoE PixelTmp5
	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	vec3 emissive = vec3(0.0);
	// @PixelInit.
	poeg_animation_particletime(tmp5, phase, c_ptime);
	// @Texturing, mat order.
	// MASK_TextureStatic: affect 2 (emissive), op unset (replace), defaults.
	poeg_mask_texturestatic(albedo, emissive, UV, v_wp, seed, 4.0, T, 2, tex_mask, vec2(0.0), 0,
			vec4(1.0), vec2(1.0), vec4(0.0), vec4(0.0), 0.0, c_remap, 3);
	poeg_darkentex(albedo, 0.0);
	// PXL_Mask_Texture, affect 1 (alpha replaced). INFERRED: its UV block is the
	// MASK_TextureStatic one (tiling .25, scroll (0, 0, -.2, -.2), offset +-10).
	poeg_pxl_mask_texture(albedo, tmp5, UV, T, c_premap, tex_pxl, vec2(0.0), vec4(0.25), vec4(0.0, 0.0, -0.2, -0.2),
			c_panim, vec4(-10.0, 10.0, -10.0, 10.0), 0.55);
	// MASK_FresnelStatic, Operation 2 (multiply), ramp 1. Only back faces pass (cull_disabled).
	poeg_mask_fresnelstatic(albedo, v_wp, v_wn, CAMERA_POSITION_WORLD, c_fres, 1.0);
	poeg_channeltochannel(albedo, emissive, 2, c_c2c, 1, 2);   // alpha -> emissive, multiply
	poeg_channel_lookupcolor(albedo, emissive, c_lr, c_lg, c_lb, c_la, 2, lut_mult, lut_limit);

	ALBEDO = albedo.rgb + emissive;
	ALPHA = albedo.w;
}
