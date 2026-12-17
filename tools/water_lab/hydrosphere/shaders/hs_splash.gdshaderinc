// water_splash_02.mat: lit splash sheet.
// Graph instances in .mat order: BasicColour (water_splash_02_DXT1, srgb), ForceCorrectLighting,
// AddVertexColourAlpha, DielectricSpecGloss (AlbedoTransparency water_splash_02_DXT5 srgb, NormalGlossAO srgb
// false), Mask_AlbedoLuminance (By Alpha, ranges 0..1 -> 1..0, Luminance Smoothstep (0, 0.6), power 0.6),
// Col_Remap (highlight (1, 1, 1), midtone (0.4348, 0.559, 0.6584), shadow (0, 0.0373, 0.0497)),
// SoftAlphaParticle, Muddle ((13, 13), 60, 0.3), TWEAK_Gloss (x1.22), TWEAK_SpecColour (x0.7),
// SSS_FromAlbedo (FrontScatter 1.5, Subsurface 1.3 x (0.7133, 0.7273, 0.7972), Translucency 2),
// MuddleTex_ByAlpha (freq 2, Values Over Range (0.5, 0)).
// Stages: UVSetup (Muddle, MuddleTex_ByAlpha) -> Texturing_Init (BasicColour, DielectricSpecGloss,
// Mask_AlbedoLuminance) -> Texturing (AddVertexColourAlpha, Col_Remap, SoftAlphaParticle, TWEAK_Gloss,
// TWEAK_SpecColour, SSS_FromAlbedo).
#define PET_SOFT_FADE
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

// INFERRED: one bake stands in for both PoE albedo textures (BasicColour's DXT1 and DielectricSpecGloss's
// DXT5); DielectricSpecGloss overwrites BasicColour's albedo, so only this sample reaches the output.
uniform sampler2D splash_tex : source_color, filter_linear_mipmap, repeat_disable;
// PoE NormalGlossAO: x, y normal, z AO (indirect), w gloss; srgb false.
uniform sampler2D splash_nrm : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D flow_tex : filter_linear_mipmap, repeat_enable;   // PoE: FlowMap default turbulent_flow
uniform vec3 shadow_col = vec3(0.0, 0.0373, 0.0497);
uniform vec3 mid_col = vec3(0.4348, 0.559, 0.6584);
uniform vec3 high_col = vec3(1.0);
uniform vec3 sss_col = vec3(0.7133, 0.7273, 0.7972);

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	float a = v_alpha;
	// ---- UVSetup (Muddle is instance 7, MuddleTex_ByAlpha instance 11: Muddle runs first)
	// PoE: Muddle: uv + (sin(u x freq + uv_scale.x x t), cos(v x freq + uv_scale.y x t)) x intensity / max(1e-7, freq).
	vec2 uv = UV;
	uv += vec2(sin(uv.x * 60.0 + 13.0 * TIME), cos(uv.y * 60.0 + 13.0 * TIME)) * (0.3 / max(1e-7, 60.0));
	// PoE: MuddleTex_ByAlpha, Scroll XY & Frequency (0, 0, 2), Values Over Range (0.5, 0).
	uv = pet_muddle_by_alpha(flow_tex, uv, 2.0, vec2(0.0), TIME, a, 0.5, 0.0);

	// ---- Texturing_Init
	// PoE: BasicColour albedo = tex x vc, then DielectricSpecGloss sets albedo = AlbedoTransparency tex (rgba,
	// no vertex colour), TbnNormal from NAG.xy (Normal_G_Flip off), Glossiness = NAG.w (UseRoughness off),
	// SpecularColor 0.04, IndirectColor x NAG.z.
	vec4 albedo = texture(splash_tex, uv);
	vec4 nag = texture(splash_nrm, uv);
	float gloss = nag.w;
	float spec = 0.04;
	// PoE: Mask_AlbedoLuminance: centre = FitRange(vc.a; 0..1 -> 1..0) (By Alpha replaces Smoothstep.x),
	// a *= sat(Power(SS(centre, 0.6)(Luminance(rgb)), 0.6)).
	float centre = poe_fit(a, 0.0, 1.0, 1.0, 0.0);
	albedo.a *= clamp(pet_pow(poe_ss(centre, 0.6, poe_luma(albedo.rgb)), 0.6), 0.0, 1.0);

	// ---- Texturing
	// PoE: AddVertexColourAlpha: a *= vc.a.
	albedo.a *= a;
	// PoE: Col_Remap (luminance input; FitRange is not saturated):
	// lerp(lerp(mid, shadow, SS(0.45, 0.25)(FitRange(L; 0.1..0.6 -> 1..0))), high, SS(1.06, 0.17)(FitRange(L; 0.5..1 -> 0..1))).
	float lum = poe_luma(albedo.rgb);
	vec3 col = mix(mid_col, shadow_col, poe_ss(0.45, 0.25, poe_fit(lum, 0.1, 0.6, 1.0, 0.0)));
	albedo.rgb = mix(col, high_col, poe_ss(1.06, 0.17, poe_fit(lum, 0.5, 1.0, 0.0, 1.0)));
	// PoE: SoftAlphaParticle: a *= sat(SS(0, 0)(DepthDistance / 20 cm)); DepthDistance discards behind the scene.
	float dd = pet_depth_distance(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX);
	if (dd < 0.0) discard;
	albedo.a *= clamp(poe_ss(0.0, 0.0, dd / 0.2), 0.0, 1.0);
	// PoE: TWEAK_Gloss: sat(lerp(FitRange(gloss; 0..1 -> Gloss_MINMAX (0, 1)), gloss, off) x 1.22).
	gloss = clamp(poe_fit(gloss, 0.0, 1.0, 0.0, 1.0) * 1.22, 0.0, 1.0);
	// PoE: TWEAK_SpecColour: sat(spec x 0.7 x (1, 1, 1)).
	spec = clamp(spec * 0.7, 0.0, 1.0);
	// PoE: SSS_FromAlbedo: albedo x1; SubsurfaceColor = (0.7133, 0.7273, 0.7972) x 1.3 x albedo;
	// SubsurfaceTranslucency 2; SubsurfaceFrontScattering 1.5.
	vec3 sss = sss_col * (1.3 * albedo.rgb);

	ALBEDO = albedo.rgb;
	// INFERRED: Godot reconstructs z from the x, y of NORMAL_MAP like PoE's NormalTexToTbn; "Normal Intensity"
	// is left at its default (NORMAL_MAP_DEPTH 1).
	NORMAL_MAP = nag.rgb;
	// PoE (siren notes, include/lighting.hlsl): GlossinessToRoughness = sat(1 - gloss).
	ROUGHNESS = clamp(1.0 - gloss, 0.0, 1.0);
	// INFERRED: Godot F0 = 0.16 x SPECULAR^2 for a dielectric, so SPECULAR = sqrt(F0 / 0.16).
	SPECULAR = sqrt(spec / 0.16);
	// PoE: IndirectColor x NAG.z; Godot AO scales indirect light only (AO_LIGHT_AFFECT 0).
	AO = nag.z;
	// INFERRED stand-in: Godot has no PoE subsurface model; BACKLIGHT takes the SubsurfaceColor. Translucency 2
	// and FrontScattering 1.5 have no Godot input and are not applied.
	BACKLIGHT = sss;
	ALPHA = clamp(albedo.a, 0.0, 1.0);
}
