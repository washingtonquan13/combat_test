// LAB ONLY. PoE2 core_r.mat (light_proj_impact.pet, emitter E5), low_sphere mesh,
// face lock Z (full world basis from the process).
// Stack (PoE mat order): VertexColour [process: COLOR], Scale_OverLife [process],
// DisableLighting, UV_CTRLs, BasicColour, LuminanceAlpha, MuddleTex_ByAlpha,
// DarkenTex_ByAlphaPreLight, ForceAlpha, DisableZWrites, AlbedoSaturation,
// RGBMult_HDR, RenderOrder_01 (no maths), Rotate_Local [process],
// VTX_DisplacementField, Alpha_Lifetime_Mask_Texturing.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "holy_sprite.gdshaderinc"

uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;     // noise_caustic_04, PoE srgb
uniform sampler2D tex_muddle : filter_linear_mipmap, repeat_enable;   // muddle (our bake)
uniform sampler2D tex_field : filter_linear_mipmap, repeat_enable;    // muddle_double, PoE no srgb
PCURVE_U(c_alife);   // PoE: Alpha Mask Curve default [0:1 1:0]
uniform vec4 uv_ctrls = vec4(1.0, 2.0, 0.0, 0.0);   // PoE: Scale & Move UV
uniform float muddle_intensity = 0.25;             // PoE: MuddleTex intensity (freq 1, scroll 0 defaults)
uniform float muddle_fade = 0.5;                   // PoE: FadeIn_Curve
uniform vec3 rgb_mult = vec3(1.0, 0.6515119671821594, 0.14418603479862213);   // PoE
uniform float rgb_intensity = 10.0;                // PoE: Final Intensity
uniform vec3 field_xyz = vec3(0.25);               // PoE: X Y Z Turbulence Intensity
uniform vec2 field_scroll = vec2(-0.1, 0.1);       // PoE: Flowmap Scrolling
uniform float field_freq = 0.5;                    // PoE: Flowmap Frequency (x 1000 cm)
uniform float alife_er = 0.37720999121665955;      // PoE: Erosion Intensity

void vertex() {
	HOLY_SPRITE_BEGIN
	// PoE VTX_DisplacementField (@WorldTransform), PoE world cm:
	//   uv = Rot(T * 0 * 6.28, (-.1, .1) T + pos.xy / (0.5 * 1000)) + (seed - .5) * 2 * 100
	//   pos = lerp(pos, pos + RGBToTbn(tex lod 0) * .25 * 100, lerp(1, alpha, 0) = 1)
	// "03. Turbulence Speed" unset: MultiplyConst default 0 -> no rotation.
	float T = POE_T;
	float seed = INSTANCE_CUSTOM.z;
	vec3 pp = poe_g2p(wp);
	vec2 fuv = poe_rot2(T * 0.0 * 6.28000020980835, field_scroll * T + pp.xy / (field_freq * 1000.0))
			+ (seed - 0.5) * 2.0 * 100.0;
	vec3 ft = textureLod(tex_field, fuv, 0.0).rgb;
	vec3 moved = (ft * 2.0 - 1.0) * field_xyz * 100.0 + pp;
	pp = mix(pp, moved, mix(1.0, 1.0 - pow(COLOR.a, 1.0), 0.0));
	wp = poe_p2g(pp);
	HOLY_SPRITE_END
}

void fragment() {
	float phase = v_cus.y;
	float T = POE_T;
	// PoE UV_CTRLs: ScaleUVMaya(uv, 1 + xy) + zw.
	vec2 uv = poe_scale_uv_maya(UV, 1.0 + uv_ctrls.xy) + uv_ctrls.zw;
	// PoE MuddleTex_ByAlpha (@UVSetup): uv = lerp(Muddle(uv), uv, pow(vc.w, .5)).
	// PoE MuddleTex: uv + (tex(uv * freq + scroll * T).rg - .5) * intensity.
	// INFERRED: FromVertexVariance adds nothing (no variance in this emitter).
	vec2 mud = uv + (texture(tex_muddle, uv * 1.0 + vec2(0.0) * T).rg - 0.5) * muddle_intensity;
	float mf = pow(v_vc.a, muddle_fade);
	uv = mix(mud, uv, mix(mf, 1.0 - mf, 0.0));
	// PoE BasicColour (@Texturing_Init): srgb tex * VertexColor.
	vec4 tx = texture(tex_base, uv);
	vec4 albedo = vec4(poe_srgb(tx.rgb), tx.a) * v_vc;
	// PoE LuminanceAlpha (centre .5, steepness .5).
	albedo.w = poe_sat(poe_ss(0.5, 0.5, albedo.w * poe_luma(albedo.rgb)));
	// PoE AlbedoSaturation, target unset -> FitRange(0; 0..1 -> 0..0.5) = 0:
	//   RemapHue(rgb, hue 0, sat 0, bright .5) = luminance grey.
	albedo.rgb = poe_remap_hue(albedo.rgb, 0.0, 0.0, 0.5);
	// PoE RGBMult_HDR: RemapHue(rgb * mult * 10, hue 1, sat FitRange(0; .5..1) = .5, bright .5).
	albedo.rgb = poe_remap_hue(rgb_mult * albedo.rgb * rgb_intensity, 1.0, 0.5, 0.5);
	// PoE Alpha_Lifetime_Mask_Texturing (@Texturing), erosion .37721.
	float l = max(PCURVE(c_alife, phase), 0.0);
	albedo.w = poe_sat(mix(albedo.w * l, albedo.w - (1.0 - l), alife_er));
	// PoE DarkenTex_ByAlphaPreLight (@PreLighting): rgb *= clamp(pow(1.1 * vc.w, 5), 0, 25).
	albedo.rgb *= clamp(pow(1.100000023841858 * v_vc.a, 5.0), 0.0, 25.0);

	ALBEDO = albedo.rgb;
	ALPHA = albedo.w;
}
