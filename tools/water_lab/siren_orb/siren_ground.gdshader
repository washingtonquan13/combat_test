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

// Luminance node: Rec.601 weights.
float lum3(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

// RemapHueHelper as RGBMult_Albedo_HDR drives it: hue 1 degree (angle uses
// PoE's 3.1425), saturation FitRange(0; 0..1 -> 0.5..1) = 0.5 -> x2 = 1,
// brightness 0.5 -> x2 - 1 = 0. So a Rodrigues rotation about the grey axis,
// then lerp(lum, c, 1) = c.
vec3 poe_remap_hue(vec3 c, float hue_deg) {
	float ang = hue_deg / 180.0 * 3.1425;
	vec3 k = vec3(0.57735);
	float ca = cos(ang);
	vec3 h = c * ca + cross(k, c) * sin(ang) + k * dot(k, c) * (1.0 - ca);
	float inten = lum3(h);
	return mix(vec3(inten), h, 1.0);
}

// MuddleTexHelper: uv + (tex(uv * freq + time * scroll + variance).rg - 0.5) * intensity.
// variance = FromVertexVariance (uv2.x only under PARTICLE_VARIANCE_ENABLED,
// an engine define not on disk): read as 0.
vec2 poe_muddle(sampler2D t, vec2 uv, float freq, vec2 scroll, float inten) {
	return uv + (texture(t, uv * freq + clock * scroll).rg - 0.5) * inten;
}

void fragment() {
	float va = v_alpha;
	float t = v_t;
	vec3 alb;
	float a;
	float rough;
	float ao = 1.0;
	vec3 nmap = vec3(0.5, 0.5, 1.0);
	float f = 0.0;

	// ---- UVSetup ----
	vec2 uv = UV;
	if (fx_mode == 0) {
		// MuddleTex_ByLifetime: uv = lerp(Muddle(uv), uv, lerp(p, 1 - p, Reverse)),
		//   p = phase ^ FadeIn, Reverse 1 -> weight 1 - p (muddle grows with age).
		// MuddleTex_ByAlpha: same with p = vc.w ^ FadeIn, Reverse 0 -> weight p
		//   (muddle strongest as the alpha falls).
		float w1 = muddle_by_alpha ? pow(va, zoom_fade_in) : 1.0 - pow(t, zoom_fade_in);
		uv = mix(poe_muddle(tex_zoom, uv, 1.0, vec2(0.0), zoom_muddle), uv, w1);
		float w2 = muddle_by_alpha ? pow(va, caus_fade_in) : 1.0 - pow(t, caus_fade_in);
		uv = mix(poe_muddle(tex_caus, uv, caus_scale, caus_scroll, caus_muddle), uv, w2);
	} else {
		// MuddleTex (static): muddle_double, freq 1, scroll 0, intensity 0.6584.
		uv = poe_muddle(tex_zoom, uv, 1.0, vec2(0.0), 0.6584);
		// Collapse_UVs: f from the incoming (muddled) uv; k = FitRange(vc.w; 0..1 -> -2.5..5);
		// uv = lerp(uv, ScaleUV(uv, k, pivot 0.5), sat(SS(1, 0.725)(f))).
		f = clamp(1.0 - length(uv - 0.5), 0.0, 1.0);
		float k = mix(-2.5, 5.0, va);
		uv = mix(uv, (uv - 0.5) * k + 0.5, clamp(siren_smoothstep(1.0, 0.725, f), 0.0, 1.0));
	}
	// ContactRenderProjectiveDecal (UVSetup part): WorldPos = DepthProjection(pos),
	// uv += (ViewDir x dot(proj - pos, ViewDir)) . (T, B), with T, B, N from
	// GetScreenspaceCotangentFrame(pos, uv). Done in view space (camera at 0).
	float decal_fade = 1.0;
	if (decal_fade_m > 0.0) {
		float dz = texture(depth_tex, SCREEN_UV).r;
		if (dz > 0.0) {   // reverse-z 0 = far plane: nothing to project onto, node skipped
			vec4 sp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, dz, 1.0);
			vec3 proj = sp.xyz / sp.w;
			vec3 dpx = dFdx(VERTEX);
			vec3 dpy = dFdy(VERTEX);
			vec2 dux = dFdx(uv);
			vec2 duy = dFdy(uv);
			vec3 n = cross(dpx, dpy);
			float nn = max(dot(n, n), 1e-20);
			vec3 p2 = cross(dpy, n);
			vec3 p1 = cross(n, dpx);
			vec3 tt = (p2 * dux.x + p1 * duy.x) / nn;
			vec3 bb = (p2 * dux.y + p1 * duy.y) / nn;
			vec3 vd = normalize(VERTEX);   // ViewDir = -normalize(cam - pos)
			vec3 d = vd * dot(proj - VERTEX, vd);
			uv += vec2(dot(d, tt), dot(d, bb));
			// Texturing_Final part: albedo.w *= 1 - sat(|d . N| / Fade dist)
			// (rgb untouched: not premultiplied).
			decal_fade = 1.0 - clamp(abs(dot(d, n * inversesqrt(nn))) / decal_fade_m, 0.0, 1.0);
		}
	}

	if (fx_mode == 0) {
		// ---- Texturing_Init: BasicColour ring_3_10 (srgb): albedo = tex x vc (vc.rgb = 1).
		vec4 ring = texture(tex_ring, uv);
		alb = siren_srgb_to_lin(ring.rgb);
		a = ring.a * va;
		// ---- Texturing: LuminanceAlpha: a = sat(SS(0, steep)(a x lum(rgb))).
		a = clamp(siren_smoothstep(0.0, lum_steep, a * lum3(alb)), 0.0, 1.0);
		// RGBMult_Albedo_HDR: RemapHue(1 deg, rgb x col x intensity), no saturate (HDR).
		alb = poe_remap_hue(alb * pow(albedo_col, vec3(2.2)) * albedo_gain, 1.0);
		// ---- Texturing_Final: FadeAlphaFromVertAlpha_TexFinal:
		//   a *= sat(SS(Noise31(world cm x 1), 0.5)(vc.w)).
		if (vert_noise_fade) {
			a *= clamp(siren_smoothstep(siren_noise3(v_world * 100.0), 0.5, va), 0.0, 1.0);
		}
		// ---- PreLighting: AddGrittyness_Albedo: perlin03 (srgb) at the final uv x (3, 3),
		//   g = SS(0.0745, 0.1118)(lum); rgb *= sat(g ^ 0.35). Alpha untouched
		//   ("08" off); "12" (2, 0) is inert while "10. Grittyness by Alpha" is off.
		float g = siren_smoothstep(0.0745, 0.1118, lum3(siren_srgb_to_lin(texture(tex_grit, uv * 3.0).rgb)));
		alb *= clamp(pow(max(g, 0.0), 0.35), 0.0, 1.0);
		rough = 0.5;   // moot: BasicColour sets SpecularColor 0
	} else {
		// ---- Texturing_Init: DielectricSpecGloss: albedo = grd (srgb), TbnNormal =
		//   NormalTexToTbn(NAG.x, NAG.y) (Normal_G_Flip off), Glossiness = NAG.w
		//   (UseRoughness off), SpecularColor 0.04, IndirectColor = NAG.z.
		vec4 grd = texture(tex_ring, uv);
		vec4 nt = texture(tex_nrm, uv);
		vec2 nxy = nt.xy * 2.0 - 1.0;
		vec3 tn = vec3(nxy, sqrt(max(1.0 - dot(nxy, nxy), 0.0)));
		nmap = tn * 0.5 + 0.5;   // Godot re-derives z from xy the same way
		rough = 1.0 - nt.a;      // GlossinessToRoughness = sat(1 - gloss)
		ao = nt.b;               // IndirectColor x AO -> Godot AO (indirect only)
		// Collapse_UVs (Texturing_Init, after DielectricSpecGloss in mat order):
		//   rgb = lum(rgb) ^ clamp(FitRange(1; 0..1 -> 1.25..1), 1, 1.25) = lum ^ 1,
		//   x sat(SS(0.625, 0.935)(f)).
		alb = vec3(lum3(siren_srgb_to_lin(grd.rgb))) * clamp(siren_smoothstep(0.625, 0.935, f), 0.0, 1.0);
		a = grd.a;
		// ---- Texturing: AddVertexColourAlpha a *= vc.w; MultiplyTexAlpha a *= mask.w
		//   at the raw VertexUV (rgb x scale 1).
		a *= va;
		a *= texture(tex_grit, UV).a;
		// ---- PreLighting: AlbedoAdd_Tex: s = SS(0.3789, 0.5528)(0.3602 x tex.r), tex at
		//   the final uv x tile (1, 1), LOD 0 ("01. Mip Level" 0); its muddle is inert
		//   (07 default freq 0, intensity 0); "11. Add Tex By Alpha" off.
		//   rgb = lerp(rgb, (rgb + c.rgb) x c.w, s).
		float s = clamp(siren_smoothstep(add_ss.x, add_ss.y, textureLod(tex_caus, uv, 0.0).r * add_gain), 0.0, 1.0);
		alb = mix(alb, (alb + pow(add_col.rgb, vec3(2.2))) * add_col.w, s);
	}
	// HeightTerrainProject alpha x walkability spline: SceneColliders is engine
	// data (not on disk); read as fully walkable (x 1).
	a *= decal_fade;
	// wave_grd_linger: BasicColour SpecularColor 0; water_grd: dielectric F0 0.04.
	float f0 = fx_mode == 0 ? 0.0 : 0.04;
	v_lf0 = f0;
	ALBEDO = alb;
	NORMAL_MAP = nmap;
	ROUGHNESS = rough;
	AO = ao;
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
