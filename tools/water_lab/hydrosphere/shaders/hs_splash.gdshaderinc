// water_splash_02.mat: lit splash sheet.
// Chain: BasicColour splash -> AddVertexColourAlpha -> DielectricSpecGloss (splash normal) ->
// Mask_AlbedoLuminance (centre = 1 - alpha, steep 0.6, power 0.6) -> Col_Remap -> SoftAlphaParticle ->
// Muddle (13) -> Gloss x1.22, Spec x0.7 -> SSS_FromAlbedo -> MuddleTex_ByAlpha (freq 2, 0.5 -> 0).
#define PET_SOFT_FADE
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D splash_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D splash_nrm : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D flow_tex : filter_linear_mipmap, repeat_enable;   // turbulent_flow (MuddleTex default)
uniform vec3 shadow_col = vec3(0.0, 0.0373, 0.0497);
uniform vec3 mid_col = vec3(0.4348, 0.559, 0.6584);
uniform vec3 high_col = vec3(1.0);
uniform vec3 sss_col = vec3(0.7133, 0.7273, 0.7972);

varying float v_alpha;
varying float v_seed;

void vertex() {
	v_alpha = COLOR.a;
	v_seed = INSTANCE_CUSTOM.x;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	float a = v_alpha;
	vec2 uv = UV;
	// MuddleTex_ByAlpha: muddle grows as the particle fades (0.5 at alpha 0, 0 at alpha 1).
	float by_a = fit_range(clamp(a, 0.0, 1.0), 0.0, 1.0, 0.5, 0.0);
	uv += (texture(flow_tex, uv * 2.0 + v_seed).rg - 0.5) * by_a;
	// Muddle node: uv_scale (13, 13), frequency 60, intensity 0.3.
	uv += vec2(sin(uv.x * 60.0 + 13.0 * TIME), cos(uv.y * 60.0 + 13.0 * TIME)) * (0.3 / 60.0);
	vec3 base = texture(splash_tex, uv).rgb;
	float lum = luma(base);
	// Mask_AlbedoLuminance, centre driven by alpha.
	float centre = fit_range(a, 0.0, 1.0, 1.0, 0.0);
	float mask = clamp(pow(clamp(poe_ss(centre, 0.6, lum), 0.0, 1.0), 0.6), 0.0, 1.0);
	// Col_Remap.
	float sh = poe_ss(0.45, 0.25, clamp(fit_range(lum, 0.1, 0.6, 1.0, 0.0), 0.0, 1.0));
	vec3 col = mix(mid_col, shadow_col, sh);
	col = mix(col, high_col, poe_ss(1.06, 0.17, clamp(fit_range(lum, 0.5, 1.0, 0.0, 1.0), 0.0, 1.0)));
	vec4 n = texture(splash_nrm, uv);
	ALBEDO = col;
	NORMAL_MAP = n.rgb;
	ROUGHNESS = clamp(1.0 - 0.5 * 1.22, 0.0, 1.0);
	SPECULAR = 0.5 * 0.7;
	BACKLIGHT = col * sss_col * 0.5;
	// SoftAlphaParticle: camera-facing sprites only. Flat (XYLock) sprites lie on the ground plane itself,
	// where a depth fade would erase them; PoE's soft distance is not in the data (approximation).
	float soft = face == 0 ? soft_fade(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX, 0.25) : 1.0;
	ALPHA = clamp(mask * a * soft, 0.0, 1.0);
}
