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

#include "holy_common.gdshaderinc"
#include "holy_sprite.gdshaderinc"

uniform sampler2D tex_atlas : filter_linear_mipmap, repeat_enable;   // powder_sparkFB_01 5x5 (our bake)
uniform sampler2D tex_noise : filter_linear_mipmap, repeat_enable;   // Noise_009 (our bake)
uniform vec2 atlas_frames = vec2(5.0, 5.0);   // PoE: Number of Frames
HCURVE_U(c_aremap);  // PoE: atlas Texture Remap [0:0S 1:1]
HCURVE_U(c_alife);   // PoE: Alpha Mask Curve
HCURVE_U(c_c2c);     // PoE: Adjustment Curve
HCURVE_U(c_nremap);  // PoE: Noise_009 remap [0:.35S .325:.35F .55:1.1F 1:1.1S]
HCURVE_U(c_amul);    // PoE: Albedo Multiplier Curve
uniform float amul_er = 0.75;                // PoE: Erosion Intensity
HCURVE_U(c_lr);
HCURVE_U(c_lg);
HCURVE_U(c_lb);
HCURVE_U(c_la);
uniform float lut_mult = 20.0;
uniform float lut_limit = 100.0;

void vertex() {
	HOLY_SPRITE_BEGIN
	HOLY_SPRITE_END
}

void fragment() {
	float phase = v_cus.y;
	float seed = v_cus.z;
	float T = HOLY_T;
	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial

	// PoE MASK_TextureStatic_Atlas (Channel to Affect 1, Texture Channel 1, defaults):
	//   h1 = HS(NodeIDHash1, seed, NodeIDHash0); tile x h1.x / y h1.z, scroll x h1.y / y h1.x.
	vec3 h1 = holy_hs(vec3(holy_nid(61.0), seed, holy_nid(60.0)));
	vec2 tile = vec2(mix(1.0, 1.0, h1.x), mix(1.0, 1.0, h1.z));
	vec2 scr = vec2(mix(0.0, 0.0, h1.y), mix(0.0, 0.0, h1.x)) * T;
	vec2 uv18 = holy_rot2(0.0, (UV - 0.5) * tile + scr) + 0.5;
	vec3 h19 = holy_hs(vec3(seed, holy_nid(63.0), holy_nid(62.0)));
	vec2 nf = max(round(atlas_frames), vec2(1.0));
	float fr = mod(nf.x * nf.y * h19.x, nf.x * nf.y);
	vec2 auv = (uv18 + vec2(0.0)) * (1.0 / nf) + vec2(floor(mod(fr, nf.x)) / nf.x, floor(fr / nf.y) / nf.y);
	albedo.w = holy_sat(max(HCURVE(c_aremap, textureLod(tex_atlas, auv, 0.0).r), 0.0));
	// PoE Alpha_Lifetime_Mask_Texturing, erosion 0.
	float l = max(HCURVE(c_alife, phase), 0.0);
	albedo.w = holy_sat(mix(albedo.w * l, albedo.w - (1.0 - l), 0.0));
	// PoE ChannelToChannel alpha -> albedo rgb.
	albedo.rgb = max(vec3(HCURVE(c_c2c, albedo.w)), vec3(0.0));
	albedo.w = holy_sat(albedo.w);
	// PoE MASK_TextureStatic Noise_009, UV Type 2 (WorldPos_cm.xy * 0.0024), Operation 2:
	//   rgb *= max(remap(tex), 0).
	vec3 h = holy_hs(vec3(holy_nid(9.0) + synced_seed, seed, holy_nid(100.0)));
	vec2 nuv = holy_mask_uv(holy_g2p(v_wp).xy * 0.0024, h, vec4(0.25, 0.5, 0.25, 0.5), vec2(1.0),
			vec4(-0.01, 0.01, -0.01, 0.01), vec4(0.0), vec2(0.0), T);
	albedo.rgb *= max(HCURVE(c_nremap, textureLod(tex_noise, nuv, 0.0).r), 0.0);
	albedo.w = holy_sat(albedo.w);
	// PoE Color_Lifetime_AlbedoMulti_Texturing.
	float c = max(HCURVE(c_amul, phase), 0.0);
	albedo.rgb = mix(albedo.rgb * c, holy_sat3(albedo.rgb - (1.0 - c)), amul_er);
	// PoE Channel_LookUpColor, selection None (albedo.x) -> albedo rgb.
	albedo.rgb = HLOOKUP(c_lr, c_lg, c_lb, c_la, albedo.x, lut_mult, lut_limit);
	albedo.w = holy_sat(albedo.w);

	ALBEDO = albedo.rgb;
	ALPHA = albedo.w;
}
