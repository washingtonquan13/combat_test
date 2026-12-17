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
	// PoE Animation_ParticleTime: PixelTmp5.w = curve(ParticlePhase).
	float tmp5w = PCURVE(c_ptime, phase);

	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	vec3 emissive = vec3(0.0);
	// PoE MASK_TextureStatic: Channel to Affect 2 (emissive), Texture Channel 1, defaults.
	vec3 h = poe_hs(vec3(poe_nid(4.0) + synced_seed, seed, poe_nid(100.0)));
	vec2 muv = poe_mask_uv(UV - 0.5, h, vec4(1.0), vec2(1.0), vec4(0.0), vec4(0.0), vec2(0.0), T);
	emissive = vec3(max(PCURVE(c_remap, textureLod(tex_mask, muv, 0.0).r), 0.0));
	albedo.w = poe_sat(albedo.w);
	// PoE DarkenTex: albedo.rgb * 0.
	albedo.rgb *= 0.0;
	// PoE PXL_Mask_Texture, Channel to Affect 1 (alpha replaced):
	//   c = 1 - remap(tex); a = sat(max(SS(c, .55)(AnimCurve(tmp5.w)) - 0, 0)).
	// INFERRED: its UV block is the MASK_TextureStatic one (tiling .25, scroll (0,0,-.2,-.2),
	// offset +-10) with hash HS(NodeIDHash4, 1 - 1, SyncedRandomSeed).
	vec3 hp = poe_hs(vec3(poe_nid(46.0), 1.0 - 1.0, synced_seed));
	vec2 puv = poe_mask_uv(UV - 0.5, hp, vec4(0.25), vec2(1.0), vec4(0.0, 0.0, -0.2, -0.2), vec4(-10.0, 10.0, -10.0, 10.0), vec2(0.0), T);
	float pc = 1.0 - PCURVE(c_premap, poe_srgb(textureLod(tex_pxl, puv, 0.0).rgb).r);
	albedo.w = poe_sat(max(poe_ss(pc, 0.55, PCURVE(c_panim, tmp5w)) - 0.0, 0.0));
	// PoE MASK_FresnelStatic, Operation 2 (multiply): d = dot(normalize(wp - cam), N);
	// m = sat(Shape(pow(d, 1)) - 0); a = sat(a * m).
	// INFERRED: pow of a negative base is NaN in HLSL and saturates to 0, so only faces
	// whose normal points away from the camera (back faces) pass; cull_disabled.
	float d = dot(normalize(v_wp - CAMERA_POSITION_WORLD), normalize(v_wn));
	float fm = d > 0.0 ? poe_sat(PCURVE(c_fres, pow(d, 1.0)) - 0.0) : 0.0;
	albedo.w = poe_sat(albedo.w * fm);
	// PoE ChannelToChannel from alpha, Operation 2: emissive *= max(curve(a), 0).
	emissive *= max(vec3(PCURVE(c_c2c, albedo.w)), vec3(0.0));
	albedo.w = poe_sat(albedo.w);
	// PoE Channel_LookUpColor, selection 2 (emissive.x).
	emissive = PLOOKUP(c_lr, c_lg, c_lb, c_la, emissive.x, lut_mult, lut_limit);

	ALBEDO = albedo.rgb + emissive;
	ALPHA = albedo.w;
}
