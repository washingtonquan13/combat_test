// LAB ONLY. PoE2 projectile_main.trl material (trail T3, the projectile body).
// Stack (PoE mat order): ForceAlpha, DisableLighting, VTX_TrailPhase_Scale,
// Trail_UVSelect, MASK_TextureStatic, Alpha_TrailPhase_Mask,
// Alpha_TrailWidth_Mask_Spline, ChannelToChannel, PerParticle_AlbedoMulti_Tex,
// Channel_LookUpColor, Alpha_TrailDistance_Mask, VTX_TrailPhase_Displacement,
// MASK_DispersedTextureStatic, Channel_LookUpColor,
// Color_TrailPhase_AlbedoMulti_Tex, Color_TrailPhase_EmissiveMulti.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, world_vertex_coords;

#include "holy_common.gdshaderinc"
#include "holy_trail.gdshaderinc"

uniform sampler2D tex_mask : filter_linear_mipmap, repeat_enable;   // noise_caustic_05
uniform sampler2D tex_disp : filter_linear_mipmap, repeat_enable;   // noise_wave_2_10
HCURVE_U(c_scale);   // PoE: Scale Curve [0:1.323 .08694:13C(0,0) 1:8.976]
HCURVE_U(c_remap);   // PoE: mask Texture Remap [0:0 .245:.11S .935:1S 1:1]
HCURVE_U(c_phase);   // PoE: Alpha Curve [0:1.25S .07002:1.25C 1:0]
HCURVE_U(c_width);   // PoE: width Alpha Curve [0:0S .5:1F 1:0S]
HCURVE_U(c_c2c);     // PoE: Adjustment Curve [0:0C(0,.861) .8251:1S 1:1]
HCURVE_U(c_l0r);     // PoE: LookUp 1 (albedo.x)
HCURVE_U(c_l0g);
HCURVE_U(c_l0b);
HCURVE_U(c_l0a);
HCURVE_U(c_disp);    // PoE: Displacement RANDOMNESS Curve [0:0S 1:.3]
HCURVE_U(c_dremap);  // PoE: dispersed Texture Remap [0:0 .7489:.3663 1:1]
HCURVE_U(c_l1r);     // PoE: LookUp 2 (emissive.x)
HCURVE_U(c_l1g);
HCURVE_U(c_l1b);
HCURVE_U(c_l1a);
HCURVE_U(c_amul);    // PoE: AlbedoMulti Controls [0:1 .748:.6904 1:0]
HCURVE_U(c_emul);    // PoE: EmissiveMulti Controls [0:1 .2265:.3582 1:0]

void vertex() {
	HOLY_TRAIL_BEGIN
	// LocalTransform, mat order: Scale (2), Displacement (11).
	pos = holy_trail_scale(pos, piv, HCURVE(c_scale, t_phase));
	// PoE VTX_TrailPhase_Displacement, frequency 1, scrolling (0, -.1), X/Y/Z offsets [0:0 1:0]:
	//   q = uvsq * (1, 0) + (0, -.1) T + seed
	//   n = (N31((q, 0) + (125, 65, -75)), N31(+ (35, -45, 155)), N31(+ (-100, 50, -25))) - .5
	//   pos += (normalize(n * 2) * curve(phase) + 0) * 100   (PoE frame, cm)
	vec2 q = t_uvsq * vec2(1.0, 0.0) + vec2(0.0, -0.10000000149011612) * HOLY_T + t_seed;
	vec3 n = vec3(holy_vn(vec3(q, 0.0) + vec3(125.0, 65.0, -75.0)),
			holy_vn(vec3(q, 0.0) + vec3(35.0, -45.0, 155.0)),
			holy_vn(vec3(q, 0.0) + vec3(-100.0, 50.0, -25.0))) - 0.5;
	vec3 d = (normalize(n * 2.0) * HCURVE(c_disp, t_phase) + vec3(0.0)) * 100.0;
	pos = holy_p2g(holy_g2p(pos) + d);
	HOLY_TRAIL_END
}

void fragment() {
	float T = HOLY_T;
	// PoE Trail_UVSelect: tile 1, rot 0, scroll 0; random offset unset (condition 0).
	vec2 uv = holy_trail_uvselect(t_uvn, 0.0, vec2(1.0), vec2(0.0), 0.0, T);
	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	vec3 emissive = vec3(0.0);
	// @Texturing, mat order.
	// PoE MASK_TextureStatic: affect 1 (alpha), op unset (replace), tex channel 1,
	// tiling (.3, .3, .6, .7), scroll (1, 1, 0, 0), offset (-4, 4, -4, 4).
	vec3 h = holy_hs(vec3(holy_nid(4.0) + synced_seed, t_seed, holy_nid(100.0)));
	vec2 muv = holy_mask_uv(uv - 0.5, h, vec4(0.30000001192092896, 0.30000001192092896, 0.6000000238418579, 0.699999988079071),
			vec2(1.0), vec4(1.0, 1.0, 0.0, 0.0), vec4(-4.0, 4.0, -4.0, 4.0), vec2(0.0), T);
	albedo.w = holy_sat(max(HCURVE(c_remap, textureLod(tex_mask, muv, 0.0).r), 0.0));
	albedo.w = holy_trail_phase_mask(albedo.w, HCURVE(c_phase, t_phase), 0.44999998807907104);
	// PoE Alpha_TrailWidth_Mask_Spline: s = sat(curve(uvn.y)); a = sat(lerp(a s, a - (1 - s), 0)).
	float s = holy_sat(HCURVE(c_width, t_uvn.y));
	albedo.w = holy_sat(holy_erode(albedo.w, s, 0.0));
	// PoE ChannelToChannel (alpha -> albedo rgb).
	albedo.rgb = max(vec3(HCURVE(c_c2c, albedo.w)), vec3(0.0));
	albedo.w = holy_sat(albedo.w);
	// PoE PerParticle_AlbedoMulti_Tex: rgb *= FitRange(SS(0, 0)(seed); 0..1 -> .5..1).
	albedo.rgb *= mix(0.5, 1.0, holy_ss(0.0, 0.0, t_seed));
	// PoE Channel_LookUpColor, selection 0 (albedo.x) -> albedo, x1.5, limiter 10.
	albedo.rgb = HLOOKUP(c_l0r, c_l0g, c_l0b, c_l0a, albedo.x, 1.5, 10.0);
	albedo.w = holy_sat(albedo.w);
	albedo.w = holy_trail_dist_mask(albedo.w, t_dist, 150.0, 0.3709999918937683);
	// PoE MASK_DispersedTextureStatic: affect 2 (emissive), tiling 1, scroll (T, 0),
	// dispersion (.05, .05), mip 0. h1 = HS(nid1, seed, nid0).
	// INFERRED: SampleDispersedTexture = (tex(uv).r, tex(uv + disp * .5).g, tex(uv + disp).b).
	vec3 h1 = holy_hs(vec3(holy_nid(12.1), t_seed, holy_nid(12.0)));
	vec2 duv = holy_mask_uv(uv - 0.5, h1.yxz, vec4(1.0), vec2(1.0), vec4(1.0, 1.0, 0.0, 0.0), vec4(0.0), vec2(0.0), T);
	vec2 dsp = vec2(0.05000000074505806);
	vec3 dc = vec3(textureLod(tex_disp, duv, 0.0).r, textureLod(tex_disp, duv + dsp * 0.5, 0.0).g,
			textureLod(tex_disp, duv + dsp, 0.0).b);
	vec3 dr = vec3(HCURVE(c_dremap, dc.r), HCURVE(c_dremap, dc.g), HCURVE(c_dremap, dc.b));
	emissive += max(dr, vec3(0.0));
	albedo.w = holy_sat(albedo.w);   // sat(Luminance(scalar)) = sat(a)
	// PoE Channel_LookUpColor, selection 2 (emissive.x) -> emissive, x1, limiter 10.
	emissive = HLOOKUP(c_l1r, c_l1g, c_l1b, c_l1a, emissive.x, 1.0, 10.0);
	albedo.w = holy_sat(albedo.w);
	albedo.rgb *= max(HCURVE(c_amul, t_phase), 0.0);
	// @Texturing_Calc: Color_TrailPhase_EmissiveMulti.
	emissive *= max(HCURVE(c_emul, t_phase), 0.0);

	ALBEDO = albedo.rgb + emissive;
	ALPHA = albedo.w;
}
