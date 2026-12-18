// Alpha-blended ground layers of the Siren orb (no Z writes).
// Re-expressed from the .mat/.fxgraph decodes (notes/water_orb_siren.md,
// notes/siren_parity_ground_post.md); no PoE code. Each block names the PoE
// node it mirrors. Stage order: UVSetup -> Texturing_Init -> Texturing ->
// Texturing_Calc -> Texturing_Final -> PreLighting; within a stage, mat order.
// fx_mode 0: wave_grd_linger on disc200 / octagon1
//   start + end_02 (GPU, mat/water_dump_01/{start,end_02}/wave_grd_linger_render):
//     BasicColour ring_3_10, LuminanceAlpha, RGBMult_Albedo_HDR,
//     MuddleTex_ByLifetime x2 (Reverse 1), AddGrittyness_Albedo,
//     FadeAlphaFromVertAlpha_TexFinal.
//   AoE L2 (legacy, textures/water_dump_01_aoe/wave_grd_linger.mat): the same,
//     but MuddleTex_ByAlpha x2 (Reverse 0), no FadeAlphaFromVertAlpha, plus
//     HeightTerrainProject 1 and ContactRenderProjectiveDecal (fade 20 cm).
//     Set muddle_by_alpha = true, vert_noise_fade = false, decal_fade_m = 0.2.
// fx_mode 1: water_grd_r wet decal on mediumDecalLQ (AoE G3)
//   MuddleTex muddle_double, Collapse_UVs, ContactRenderProjectiveDecal,
//   DielectricSpecGloss grd + blood normal, AddVertexColourAlpha,
//   MultiplyTexAlpha cloud_mask, AlbedoAdd_Tex noise_caustic_02.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/siren_graphs.gdshaderinc"

uniform int fx_mode = 0;
uniform bool is_particle = true;
uniform float clock = 0.0;
uniform float mesh_alpha = 1.0;
// All slots without source_color: sRGB slots are decoded by hand below.
uniform sampler2D tex_ring : filter_linear_mipmap, repeat_disable;   // ring_3_10 (srgb) / grd (srgb)
uniform sampler2D tex_zoom : filter_linear_mipmap, repeat_enable;    // zoom_radial / muddle_double (linear)
uniform sampler2D tex_caus : filter_linear_mipmap, repeat_enable;    // caustics / noise_caustic_02 (linear)
uniform sampler2D tex_grit : filter_linear_mipmap, repeat_enable;    // perlin03 (srgb) / cloud_mask (A only)
uniform sampler2D tex_nrm : filter_linear_mipmap, repeat_enable;     // blood_normal NAG (linear)
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
// RGBMult_Albedo_HDR "00. Albedo Multiplier" (srgb-flagged colour) and "01. Final Intensity".
uniform vec3 albedo_col = vec3(0.8645, 0.8988, 0.9823);
uniform float albedo_gain = 1.5;
// LuminanceAlpha "Curve Steepness".
uniform float lum_steep = 0.9;
// MuddleTex_ByLifetime / _ByAlpha #1 (zoom_radial) and #2 (caustics):
// intensity, FadeIn_Curve; #2 also freq and scroll.
uniform float zoom_muddle = 0.292;
uniform float zoom_fade_in = 2.0;
uniform float caus_muddle = 1.0;
uniform float caus_fade_in = 1.2;
uniform float caus_scale = 1.242;
uniform vec2 caus_scroll = vec2(0.1, 0.0);
// false: MuddleTex_ByLifetime, Reverse 1 (start, end_02).
// true:  MuddleTex_ByAlpha, Reverse 0 (AoE L2 wave_grd_linger.mat).
uniform bool muddle_by_alpha = false;
// FadeAlphaFromVertAlpha_TexFinal present (start, end_02); absent on AoE L2.
uniform bool vert_noise_fade = true;
// ContactRenderProjectiveDecal "Fade dist" in metres (PoE 20 cm -> 0.2);
// 0 = node absent (start, end_02).
uniform float decal_fade_m = 0.0;
// water_grd_r: AlbedoAdd_Tex "03. Color Multi" (srgb-flagged), "04", "05".
uniform vec4 add_col = vec4(0.5940425, 0.736825, 0.7707415, 2.0);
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

// MuddleTex nodes: FromVertexVariance (uv2.x only under PARTICLE_VARIANCE_ENABLED,
// an engine define not on disk) is read as 0.
void fragment() {
	float va = v_alpha;
	float t = v_t;
	vec4 albedo = vec4(0.0);
	float rough;
	float ao = 1.0;
	vec3 nmap = vec3(0.5, 0.5, 1.0);
	float f = 0.0;

	// ---- UVSetup ----
	vec2 uv = UV;
	if (fx_mode == 0) {
		// MuddleTex_ByLifetime x2: weight 1 - phase ^ FadeIn (Reverse 1: muddle grows with age).
		// MuddleTex_ByAlpha x2: weight vc.w ^ FadeIn (Reverse 0: strongest as the alpha falls).
		if (muddle_by_alpha) {
			poeg_muddletex_byalpha(uv, clock, tex_zoom, 1.0, vec2(0.0), zoom_muddle, pow(va, zoom_fade_in));
			poeg_muddletex_byalpha(uv, clock, tex_caus, caus_scale, caus_scroll, caus_muddle, pow(va, caus_fade_in));
		} else {
			poeg_muddletex_bylifetime(uv, clock, tex_zoom, 1.0, vec2(0.0), zoom_muddle, 1.0 - pow(t, zoom_fade_in));
			poeg_muddletex_bylifetime(uv, clock, tex_caus, caus_scale, caus_scroll, caus_muddle, 1.0 - pow(t, caus_fade_in));
		}
	} else {
		// MuddleTex (static): muddle_double, freq 1, scroll 0, intensity 0.6584.
		poeg_muddletex(uv, clock, tex_zoom, 1.0, vec2(0.0), 0.6584);
		// Collapse_UVs (-2.5, 5): f from the incoming (muddled) uv.
		poeg_collapse_uvs(uv, f, va, vec2(-2.5, 5.0));
	}
	// ContactRenderProjectiveDecal (UVSetup part), view space. Lab glue: the node is
	// absent at Fade dist 0, and skipped where the depth buffer holds the far plane
	// (reverse-z 0: nothing to project onto).
	float decal_fade = 1.0;
	if (decal_fade_m > 0.0) {
		float dz = texture(depth_tex, SCREEN_UV).r;
		if (dz > 0.0) {
			poeg_contactrenderprojectivedecal(uv, decal_fade, VERTEX, SCREEN_UV, dz, INV_PROJECTION_MATRIX,
					dFdx(VERTEX), dFdy(VERTEX), dFdx(uv), dFdy(uv), decal_fade_m);
		}
	}

	if (fx_mode == 0) {
		// ---- Texturing_Init: BasicColour ring_3_10 (srgb), vc.rgb = 1.
		poeg_basiccolour(albedo, uv, vec4(1.0, 1.0, 1.0, va), tex_ring, true);
		// ---- Texturing: LuminanceAlpha (0, steep); RGBMult_Albedo_HDR (srgb-flagged colour).
		poeg_luminancealpha(albedo, lum_steep, 0.0);
		poeg_rgbmult_albedo_hdr(albedo, 0.0, pow(albedo_col, vec3(2.2)), albedo_gain);
		// ---- Texturing_Final: FadeAlphaFromVertAlpha_TexFinal (steepness 0.5).
		if (vert_noise_fade) {
			poeg_fadealphafromvertalpha_texfinal(albedo, v_world, va, 0.5);
		}
		// ContactRenderProjectiveDecal (Texturing_Final part; 1 when absent).
		poeg_contactrenderprojectivedecal_texfinal(albedo, decal_fade);
		// ---- PreLighting: AddGrittyness_Albedo: perlin03 (srgb) at the final uv x (3, 3),
		//   SS(0.0745, 0.1118), power 0.35. Alpha untouched ("08" off); "12" (2, 0) is
		//   inert while "10. Grittyness by Alpha" is off.
		poeg_addgrittyness_albedo(albedo, uv, vec2(0.0745, 0.1118), vec2(3.0), tex_grit, 0.35);
		rough = 0.5;   // moot: BasicColour sets SpecularColor 0
	} else {
		// ---- Texturing_Init: DielectricSpecGloss (lab glue, not ported as a graph
		//   function): albedo = grd (srgb), TbnNormal = NormalTexToTbn(NAG.x, NAG.y)
		//   (Normal_G_Flip off), Glossiness = NAG.w (UseRoughness off), SpecularColor
		//   0.04, IndirectColor = NAG.z.
		vec4 grd = texture(tex_ring, uv);
		vec4 nt = texture(tex_nrm, uv);
		vec2 nxy = nt.xy * 2.0 - 1.0;
		vec3 tn = vec3(nxy, sqrt(max(1.0 - dot(nxy, nxy), 0.0)));
		nmap = tn * 0.5 + 0.5;   // Godot re-derives z from xy the same way
		rough = 1.0 - nt.a;      // GlossinessToRoughness = sat(1 - gloss)
		ao = nt.b;               // IndirectColor x AO -> Godot AO (indirect only)
		albedo = vec4(poe_srgb(grd.rgb), grd.a);
		// Collapse_UVs (Texturing_Init, after DielectricSpecGloss in mat order).
		poeg_collapse_uvs_texinit(albedo, f);
		// ---- Texturing: AddVertexColourAlpha a *= vc.w (lab glue); MultiplyTexAlpha
		//   cloud_mask at the raw VertexUV.
		albedo.a *= va;
		poeg_multiplytexalpha(albedo, UV, tex_grit);
		// ---- Texturing_Final: ContactRenderProjectiveDecal (Texturing_Final part).
		poeg_contactrenderprojectivedecal_texfinal(albedo, decal_fade);
		// ---- PreLighting: AlbedoAdd_Tex noise_caustic_02 at the final uv, LOD 0; its
		//   muddle is inert (07 default freq 0, intensity 0); "11. Add Tex By Alpha" off.
		poeg_albedoadd_tex(albedo, uv, va, clock, vec4(pow(add_col.rgb, vec3(2.2)), add_col.w), add_ss, tex_caus,
				vec4(0.0), tex_zoom, false, 0.0, add_gain, false);
	}
	// HeightTerrainProject alpha x walkability spline: SceneColliders is engine
	// data (not on disk); read as fully walkable (x 1).
	// wave_grd_linger: BasicColour SpecularColor 0; water_grd: dielectric F0 0.04.
	float f0 = fx_mode == 0 ? 0.0 : 0.04;
	v_lf0 = f0;
	ALBEDO = albedo.rgb;
	NORMAL_MAP = nmap;
	ROUGHNESS = rough;
	AO = ao;
	SPECULAR = sqrt(f0 / 0.16);
	METALLIC = 0.0;
	ALPHA = clamp(albedo.a, 0.0, 1.0);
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
