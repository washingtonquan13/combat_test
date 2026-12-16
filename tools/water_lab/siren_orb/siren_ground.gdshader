// Alpha-blended ground layers of the Siren orb (no Z writes).
// Written from the .mat/.fxgraph decodes in notes/water_orb_siren.md; no PoE code.
// fx_mode 0: wave_grd_linger on disc200 / octagon1 (start, end_02, AoE L2)
//   BasicColour ring_3_10; LuminanceAlpha a = sat(SS(0, steep)(a x lum));
//   RGBMult_Albedo_HDR; MuddleTex_ByLifetime x2 with Reverse 1 (the muddle grows
//   as phase ^ FadeIn): zoom_radial int 0.292 (FadeIn 2), caustics freq 1.242
//   scroll (0.1, 0) int 1 (FadeIn 1.2); AddGrittyness_Albedo on RGB only
//   (perlin03 tile 3, SS(0.0745, 0.1118), power 0.35 - "Grittyness by Alpha" is
//   off by default, so the (2, 0) range has no effect); FadeAlphaFromVertAlpha:
//   a x sat(SS(Noise31(world cm), 0.5)(vertex alpha)).
// fx_mode 1: water_grd wet decal on mediumDecalLQ (AoE G3)
//   AddVertexColourAlpha; MuddleTex muddle_double int 0.6584; grd (black) albedo +
//   blood normal; MultiplyTexAlpha cloud_mask; AlbedoAdd_Tex (0.594, 0.7368,
//   0.7707) x 2, int 0.3602, SS(0.3789, 0.5528) on noise_caustic_02 luma;
//   Collapse_UVs (-2.5, 5); projected flat (ContactRenderProjectiveDecal).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"

uniform int fx_mode = 0;
uniform bool is_particle = true;
uniform float clock = 0.0;
uniform float mesh_alpha = 1.0;
uniform sampler2D tex_ring : filter_linear_mipmap, repeat_disable;   // ring_3_10 / grd albedo
uniform sampler2D tex_zoom : filter_linear_mipmap, repeat_enable;    // zoom_radial / muddle_double
uniform sampler2D tex_caus : filter_linear_mipmap, repeat_enable;    // caustics / noise_caustic_02
uniform sampler2D tex_grit : filter_linear_mipmap, repeat_enable;    // perlin03 / cloud_mask
uniform sampler2D tex_nrm : filter_linear_mipmap, repeat_enable;     // blood_normal (decal)
uniform vec3 albedo_col = vec3(0.8645, 0.8988, 0.9823);
uniform float albedo_gain = 1.5;
uniform float lum_steep = 0.9;
uniform float zoom_muddle = 0.292;
uniform float caus_muddle = 1.0;
uniform float caus_scale = 1.242;
uniform vec4 add_col = vec4(0.594, 0.7368, 0.7707, 2.0);
uniform float add_gain = 0.3602;
uniform vec2 add_ss = vec2(0.3789, 0.5528);

varying float v_t;
varying float v_alpha;
varying float v_seed;
varying vec3 v_world;
// fragment -> light()
varying float v_lf0;

void vertex() {
	v_alpha = is_particle ? COLOR.a : mesh_alpha;
	v_t = is_particle ? clamp(INSTANCE_CUSTOM.x / max(INSTANCE_CUSTOM.y, 1e-4), 0.0, 1.0) : 0.0;
	v_seed = is_particle ? INSTANCE_CUSTOM.z : 0.0;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float lum3(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

void fragment() {
	float va = v_alpha;
	float t = v_t;
	vec2 rnd = vec2(fract(v_seed * 17.31), fract(v_seed * 29.17));
	vec3 alb;
	float a;
	float rough;
	vec3 nmap = vec3(0.5, 0.5, 1.0);
	if (fx_mode == 0) {
		vec2 uv = UV;
		vec2 m1 = uv + (texture(tex_zoom, uv).rg - 0.5) * zoom_muddle;
		uv = mix(m1, uv, 1.0 - pow(t, 2.0));
		vec2 m2 = uv + (texture(tex_caus, uv * caus_scale + vec2(0.1, 0.0) * clock).rg - 0.5) * caus_muddle;
		uv = mix(m2, uv, 1.0 - pow(t, 1.2));
		vec4 ring = texture(tex_ring, uv);
		ring.rgb = siren_srgb_to_lin(ring.rgb);   // BasicColour slot: srgb true
		alb = ring.rgb;
		a = clamp(siren_smoothstep(0.0, lum_steep, ring.a * lum3(ring.rgb)), 0.0, 1.0);
		alb *= pow(albedo_col, vec3(2.2)) * albedo_gain;   // sRGB picker colour
		float g = siren_smoothstep(0.0745, 0.1118, lum3(texture(tex_grit, UV * 3.0).rgb));
		alb *= clamp(pow(max(g, 0.0), 0.35), 0.0, 1.0);
		a *= clamp(siren_smoothstep(siren_noise3(v_world * 100.0), 0.5, va), 0.0, 1.0);
		rough = 0.5;   // moot: BasicColour sets SpecularColor 0 (R2.10)
	} else {
		float k = -2.5 + 7.5 * va;   // Collapse_UVs values over alpha (-2.5, 5)
		float f = clamp(1.0 - length(UV - 0.5), 0.0, 1.0);
		vec2 uv = mix(UV, (UV - 0.5) * k + 0.5, clamp(siren_smoothstep(1.0, 0.725, f), 0.0, 1.0));
		uv += (texture(tex_zoom, uv).rg - 0.5) * 0.6584;
		vec4 grd = texture(tex_ring, uv);
		alb = vec3(lum3(grd.rgb)) * clamp(siren_smoothstep(0.625, 0.935, f), 0.0, 1.0);
		a = grd.a * va;
		vec4 nt = texture(tex_nrm, uv);
		nmap = vec3(nt.xy, 1.0);
		a *= texture(tex_grit, uv).a;
		float s = clamp(siren_smoothstep(add_ss.x, add_ss.y, lum3(texture(tex_caus, uv).rgb) * add_gain), 0.0, 1.0);
		alb = mix(alb, (alb + pow(add_col.rgb, vec3(2.2))) * add_col.w, s);   // sRGB picker colour
		rough = 1.0 - nt.a;   // DielectricSpecGloss: gloss in the normal map's A
	}
	// R2.10: wave_grd_linger BasicColour sets SpecularColor 0; water_grd is dielectric F0 0.04.
	float f0 = fx_mode == 0 ? 0.0 : 0.04;
	v_lf0 = f0;
	ALBEDO = alb;
	NORMAL_MAP = nmap;
	ROUGHNESS = rough;
	SPECULAR = sqrt(f0 / 0.16);
	METALLIC = 0.0;
	ALPHA = clamp(a, 0.0, 1.0);
}

// PoE ComputeDiffuse (no subsurface here) + GGXSpecular (section 6); I = LIGHT_COLOR / PI.
// Godot multiplies DIFFUSE_LIGHT by ALBEDO afterwards.
void light() {
	vec3 li = LIGHT_COLOR * ATTENUATION / PI;
	float nlc = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += li * nlc;
	if (v_lf0 > 0.0 && nlc > 0.0) {
		vec3 h = normalize(VIEW + LIGHT);
		float nh = clamp(dot(NORMAL, h), 0.0, 1.0);
		float nv = clamp(abs(dot(NORMAL, VIEW)), 1e-4, 1.0);
		float vh = clamp(dot(VIEW, h), 0.0, 1.0);
		float al = max(ROUGHNESS * ROUGHNESS, 2e-3);
		float a2 = al * al;
		float dd = (a2 - 1.0) * nh * nh + 1.0;
		float k = al * 0.5;
		float g = 1.0 / ((nv * (1.0 - k) + k) * (nlc * (1.0 - k) + k));
		float f = v_lf0 + (1.0 - v_lf0) * siren_fresnel_factor(vh);
		SPECULAR_LIGHT += li * (a2 / (dd * dd) * f * g * nlc * 0.25) * SPECULAR_AMOUNT;
	}
}
