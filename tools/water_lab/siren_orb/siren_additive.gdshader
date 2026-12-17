// ForceAdditive layers of the Siren orb (lit unless PoE says NoLighting).
// Written from the .mat/.fxgraph decodes in notes/water_orb_siren.md,
// notes/siren_exact_shaders.md R2.10 and notes/siren_parity_additive.md; no PoE code.
// fx_mode:
//   0 water_ripple on fx_thickwave01 (idle)                 legacy CPU emitter
//   1 grd_caustics on disc200 (idle, AoE G2) - unlit, projective UVs
//   2 foam_spray quad (end, AoE G6) - FieldSplash           GPU emitter
//   3 tailsplash_02 on splash_01 (end, AoE G5) - FieldSplash + RampScale  GPU emitter
//   4 whitefoama_scroll sphere (AoE L3)                     legacy CPU emitter
//   6 water_droplets streak (AoE G8)                        GPU emitter
// Lighting: a custom light() runs PoE's ComputeLight (lighting.ffx). GPU-emitter mats
// take the accurate branch: ComputeDiffuse (wrap subsurface lerp(sat(1 - N.L), 1, front)
// x sat((N.L + T) / (1 + T))) + GGXSpecular. Legacy CPU emitters take the
// PARTICLE / omni branch (CpuParticles::LegacyLighting defines PARTICLE):
// diffuse += I x albedo, no N.L, no direct specular, no subsurface.
// I = LIGHT_COLOR / PI.
// Additive blend: ForceAdditive = blend Additive, no premultiply in the output
// stage, so SrcAlpha/One = Godot blend_add (src x src.a + dst).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, specular_schlick_ggx;

#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"
#include "res://tools/water_lab/siren_orb/siren_billboard.gdshaderinc"

uniform int fx_mode = 0;
uniform bool is_particle = true;
uniform float clock = 0.0;
uniform float mesh_alpha = 1.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D tex_a : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_b : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_c : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_d : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_flow : filter_linear_mipmap, repeat_enable;
uniform vec3 albedo_col = vec3(1.0);
uniform float albedo_gain = 1.0;
uniform vec3 emis_col = vec3(0.0);
uniform float emis_gain = 0.0;
uniform float gloss_mult = 1.0;
uniform vec2 uv_tile = vec2(1.0);
uniform vec2 uv_move = vec2(0.0);
uniform vec2 alpha_ss = vec2(0.1, 0.7);
uniform float soft_dist = 0.0;
// grd_caustics MuddleTex intensity (idle mat 0.15, AoE mat 0.1).
uniform float muddle_int = 0.15;
// FieldSplash (foam, tailsplash).
uniform sampler2D tex_field : filter_linear, repeat_enable;
uniform vec2 field_size = vec2(512.0);
uniform sampler2D tex_addmask : filter_linear, repeat_enable;
uniform vec2 addmask_size = vec2(256.0);
uniform vec2 field_scale = vec2(2.0, 2.0);
uniform vec2 field_move = vec2(0.0, -0.02);
uniform float field_height = 0.8;
uniform float field_density = 1.2;
uniform float field_alpha_multi = 0.653;
// FieldSplash SSS COLOR / front scattering. Both foam and tailsplash mats run
// SSS_ColorOverride after FieldSplash, which overrides these; kept for other users.
uniform vec3 sss_color = vec3(0.01297, 0.02533, 0.03045);
uniform float front_scatter = 0.4;
// RampScale (tailsplash): per-vertex scale from V, inverted, SmoothStep(0.5, 0.5);
// x: lerp(0, 1), height: lerp(0.5, 1), depth: lerp(1, 1).
uniform bool ramp_on = false;
// FX_Cyl_CTRLs (tailsplash: RHS default (0.5, 0), MaskInt default (1, 0), Ind (1, 1)),
// on the raw mesh vertex before RampScale; h = |local up| (mesh 1 m = 100 cm).
uniform bool fxc_on = false;
uniform vec2 fxc_rhs = vec2(0.5, 0.0);
uniform vec2 fxc_mask_int = vec2(1.0, 0.0);
uniform vec2 fxc_mask_move = vec2(0.0);
uniform vec2 fxc_ind = vec2(0.0);
uniform vec2 fxc_bottom = vec2(1.0);
// L3 whitefoama_scroll.
uniform float fresnel_fade = 0.1;
uniform float fresnel_fade_k = 1.3;
// Legacy CPU emitters (ripple, whitefoam) light through the PARTICLE omni branch.
// NOT ON DISK: whether the engine attaches CpuParticles::LegacyLighting to them.
uniform bool legacy_omni = true;

varying float v_t;
varying float v_alpha;
varying float v_seed;
varying vec3 v_world;
// fragment -> light()
varying vec3 v_lalb;
varying vec3 v_lsub;
varying vec4 v_lpar;    // front scattering, translucency T, specular colour F0, light path
                        // (0 accurate + GGX, 1 accurate without specular, 2 omni)

void vertex() {
	v_alpha = is_particle ? COLOR.a : mesh_alpha;
	v_t = is_particle ? clamp(INSTANCE_CUSTOM.x / max(INSTANCE_CUSTOM.y, 1e-4), 0.0, 1.0) : 0.0;
	v_seed = is_particle ? INSTANCE_CUSTOM.z : 0.0;
	if (fxc_on) {
		float hn = abs(VERTEX.y);
		vec2 vv = vec2(hn, 1.0 - hn) * fxc_mask_int;
		vec2 mm = vv + fxc_mask_move;
		float mk = clamp(mm.x + mm.y, 0.0, 1.0);
		vec2 ind = vec2(1.0) + fxc_ind;
		vec2 sc = (1.0 + fxc_rhs.x) * mix(ind, ind * fxc_bottom, vv.y);
		VERTEX.xz = mix(VERTEX.xz, VERTEX.xz * sc, mk);
		VERTEX.y *= 1.0 + fxc_rhs.y;
	}
	if (ramp_on) {
		float r = siren_smoothstep(0.5, 0.5, 1.0 - UV.y);
		VERTEX *= vec3(mix(0.0, 1.0, r), mix(0.5, 1.0, r), 1.0);
	}
	SIREN_BILLBOARD
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float lum3(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

// General/UVs/VTX_V_Mask (the non-legacy graph both mats reference): MultiplyConst 4.0
// of x (1 - x), x = (V + move) x scale; defaults move 0, scale 1. Peak 1.0 at V = 0.5.
float siren_v_mask(float v) { return 4.0 * v * (1.0 - v); }

// RGBMult_*_HDR (+ _PreLight): RemapHueHelper with hue 1 deg, saturation x2 = 1,
// brightness 0: the colour turned 1 deg about the grey axis (Rodrigues), PoE's pi 3.1425.
vec3 siren_rgbmult_hue(vec3 c) {
	float ang = 3.1425 / 180.0;
	vec3 k = vec3(0.57735);
	float ca = cos(ang);
	return c * ca + cross(k, c) * sin(ang) + k * dot(k, c) * (1.0 - ca);
}

// SampleFlipbookOnce2 (effects.ffx flipbook_uvs) for FlipbookRandomPick: frame =
// trunc(seed x size^2) / (size^2 - 1), so a whole frame and no blend; uv = frac(uv) / size
// + cell, gradients of uv / size (no seam), clamp sampler.
// gx, gy = dFdx / dFdy of uv x 0.5, taken in fragment().
vec4 siren_flipbook2(sampler2D tex, vec2 uv, float seed, vec2 gx, vec2 gy) {
	float fi = clamp(floor(seed * 4.0), 0.0, 3.0);
	vec2 off = vec2(fract((fi + 0.5) / 2.0) - 0.25, floor((fi + 0.5) / 2.0) / 2.0);
	return textureGrad(tex, fract(uv) * 0.5 + off, gx, gy);
}

void fragment() {
	float a = v_alpha;
	vec3 alb = vec3(0.0);
	vec3 emis = vec3(0.0);
	vec3 sub = vec3(0.0);
	float gloss = 0.0;
	float front = front_scatter;
	float trans = 1.0;
	float f0 = 0.04;
	float lpath = 0.0;
	float ao = 1.0;
	vec3 nts = vec3(0.0, 0.0, 1.0);   // tangent-space normal
	float ndv = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	vec2 rnd = vec2(fract(v_seed * 17.31), fract(v_seed * 29.17));
	bool unlit_add = false;
	if (fx_mode == 0) {
		// water_ripple_render.mat: ScaleMoveUV (0.5, 0.1); PerParticle_UMove/VMove add
		// lerp(1, 2, hash) per particle to U and V (defaults, Variance Steepness (0, 0) = linear).
		vec2 uv = UV * vec2(0.5, 0.1) + vec2(1.0) + rnd;
		// DielectricSpecGloss: smoke_23 rgba (slot srgb true -> decode); Sewage01 NAG,
		// N = NAG.xy x Normal Intensity 0.29, gloss = NAG.w, IndirectColor x NAG.z.
		vec4 c = texture(tex_a, uv);
		vec4 nag = texture(tex_c, uv);
		vec2 nt = (nag.xy * 2.0 - 1.0) * 0.29;
		nts = vec3(nt, sqrt(max(1.0 - dot(nt, nt), 0.0)));
		ao = nag.z;
		// AddVertexColour (rgb 1) + RGBMult_Albedo_HDR Final Intensity 0.01 (+1 deg hue).
		alb = siren_rgbmult_hue(siren_srgb_to_lin(c.rgb) * albedo_gain);
		// TWEAK_Gloss: sat(FitRange(gloss, 0..1) x 1.465).
		gloss = clamp(nag.a * gloss_mult, 0.0, 1.0);
		// albedo.a = tex.a x vertex alpha; VTX_V_Mask SS(0, 0) = identity on raw vertex V;
		// AddMaskScaleMoveUV_TexFinal: sat(a x cell_10_1.R(raw UV x (3, 1)));
		// Alpha_SmoothStep_PreLight (0.1, 0.7).
		float m = texture(tex_b, UV * vec2(3.0, 1.0)).r;
		a = clamp(c.a * a * siren_v_mask(UV.y) * m, 0.0, 1.0);
		a = siren_smoothstep(alpha_ss.x, alpha_ss.y, a);
		lpath = legacy_omni ? 2.0 : 0.0;
	} else if (fx_mode == 1) {
		// grd_caustics_render.mat (R2.10): ProjectiveUVs 0.004 / cm; MuddleTex turbulent_flow
		// freq 1, scroll (-0.15, 0.15), uv + (tex - 0.5) x muddle_int (idle 0.15, AoE 0.1).
		vec2 puv = v_world.xz * 0.4;
		vec2 fl = texture(tex_flow, puv + vec2(-0.15, 0.15) * clock).rg - 0.5;
		puv += fl * muddle_int;
		// BasicColourWithChromaAbb: albedo = tex x vertex colour (slot srgb true);
		// emissive = SampleDispersedTexture (R at uv, G at uv + 0.01, B at uv + 0.02).
		vec4 c0 = texture(tex_a, puv);
		c0.rgb = siren_srgb_to_lin(c0.rgb);
		vec3 disp = siren_srgb_to_lin(vec3(texture(tex_a, puv).r, texture(tex_a, puv + vec2(0.01)).g, texture(tex_a, puv + vec2(0.02)).b));
		float rm = siren_smoothstep(1.0, 0.2, texture(tex_b, UV).r);
		a = siren_smoothstep(alpha_ss.x, alpha_ss.y, clamp(c0.a * a * rm, 0.0, 1.0));
		// RGBMult_Albedo_HDR_PreLight (colour x Final Intensity, +1 deg hue) and
		// RGBMult_Emissive_HDR_PreLight; NoLighting: pixel = albedo + emissive.
		emis = siren_rgbmult_hue(c0.rgb * albedo_col * albedo_gain)
			+ siren_rgbmult_hue(disp * emis_col * emis_gain);
		unlit_add = true;
	} else if (fx_mode == 2 || fx_mode == 3) {
		// ScaleMoveUV (2, 2).
		vec2 uv = UV * uv_tile;
		vec4 nag;
		if (fx_mode == 2) {
			// foam_spray_r.mat: FlipbookRandomPick_DielectricSpecGlossBN, 2x2 flipbook of
			// caustic_03 colour (srgb) and NAG, one frame per particle seed.
			vec2 gx = dFdx(uv * 0.5);
			vec2 gy = dFdy(uv * 0.5);
			vec4 c = siren_flipbook2(tex_a, uv, v_seed, gx, gy);
			nag = siren_flipbook2(tex_c, uv, v_seed, gx, gy);
			alb = siren_srgb_to_lin(c.rgb);
		} else {
			// tailsplash_02_render.mat: DielectricSpecGloss smoke_21 (srgb) + Sewage01 NAG.
			alb = siren_srgb_to_lin(texture(tex_a, uv).rgb);
			nag = texture(tex_c, uv);
		}
		ao = nag.z;
		// TWEAK_Gloss (0, 1) x 1.2 on NAG.w.
		gloss = clamp(nag.a * gloss_mult, 0.0, 1.0);
		// FieldSplash (Texturing_Init, after the albedo graph): albedo.a REPLACED by
		// sat(height x WATER DENSITY), normal = GradToNormalYFix(slope x FIELD HEIGHT), spec 0.04.
		vec3 sph = siren_field_splash(tex_field, field_size, tex_addmask, addmask_size, uv,
			field_scale, field_move, clock, field_alpha_multi);
		nts = siren_grad_to_normal(sph.yz * field_height);
		// AddVertexColour (Texturing): x lifetime alpha (LifetimeData_to_VertexColor A curve).
		a = clamp(sph.x * field_density, 0.0, 1.0) * v_alpha;
		if (fx_mode == 2) {
			// MASK_TextureStatic_Atlas: Alpha x splash_goo.A on raw vertex UV, 2x2 atlas,
			// cell from its own per-particle hash: n = 4h, cell = (floor(n mod 2), floor(n / 2)) / 2.
			float n = floor(rnd.y * 4.0);
			vec2 cell = vec2(mod(n, 2.0), floor(n / 2.0));
			a *= texture(tex_b, (UV + cell) * 0.5).a;
		}
		// ChannelToChannel albedo -> subsurface (Override), then SSS_ColorOverride (later in
		// the mat, same stage): SSS colour = (0.5565, 0.834, 1) x 0.2 (the .gd passes it as
		// emis_col x emis_gain), translucency 0.6, front scattering 1. FieldSplash's own SSS
		// colour and (1 - h) x TRANSLUCENCY are overwritten.
		sub = emis_col * emis_gain;
		trans = 0.6;
		front = 1.0;
		// RGBMult_Albedo_HDR defaults: x1, +1 deg hue.
		alb = siren_rgbmult_hue(alb);
	} else if (fx_mode == 4) {
		// whitefoama_scroll.mat. ScaleMoveUV (2, 2) move (0.027, 0.0811).
		vec2 uv0 = UV * uv_tile + uv_move * clock;
		// MuddleTex_ByAlpha: muddle_double freq 2 scroll (0, 0.05) int 0.5,
		// uv = lerp(muddled, uv, vc.a). NOT ON DISK: FromVertexVariance offset omitted.
		vec2 md = (texture(tex_b, uv0 * 2.0 + vec2(0.0, 0.05) * clock).rg - 0.5) * 0.5;
		vec2 uv = mix(uv0 + md, uv0, v_alpha);
		// LuminanceAlphaSmoothStep2 (mip 0, srgb false): L = lum(tex);
		// albedo = (tex.rgb x vc.rgb, L) x SS(sat(1 - 0.5 L^2), 0.5)(vc.a).
		vec3 m = textureLod(tex_a, uv, 0.0).rgb;
		float L = lum3(m);
		float s = siren_smoothstep(clamp(1.0 - L * L * 0.5, 0.0, 1.0), 0.5, v_alpha);
		a = L * s;
		alb = m * s;
		// VTX_V_Mask SS(2, 0.25) of 4 v (1 - v).
		a *= siren_smoothstep(2.0, 0.25, siren_v_mask(UV.y));
		// RGBMult_Albedo_HDR: (0.7796, 0.9387, 1) flagged srgb in the mat -> decoded, x 0.708.
		alb = siren_rgbmult_hue(alb * siren_srgb_to_lin(albedo_col) * albedo_gain);
		// AddGrittyness_Albedo_Tex: dots_3 on the final pixel UV x 20 + t (0, 2)
		// (seed intensity default 0); rgb x sat(SS(0.2702, 0.5)(lum) ^ 0.35).
		float g = lum3(texture(tex_c, uv * 20.0 + vec2(0.0, 2.0) * clock).rgb);
		alb *= clamp(pow(siren_smoothstep(0.2702, 0.5, g), 0.35), 0.0, 1.0);
		// PreLighting in mat order: FresnelFade 0.1 / 1.3, Alpha SS (0, 0.4392), then SoftAlpha.
		a = siren_fresnel_fade(a, ndv, fresnel_fade, fresnel_fade_k);
		a = siren_smoothstep(alpha_ss.x, alpha_ss.y, clamp(a, 0.0, 1.0));
		// No lighting override: Phong; LuminanceAlphaSmoothStep2 sets SpecularColor 0, so no
		// specular and gloss is unused.
		f0 = 0.0;
		lpath = legacy_omni ? 2.0 : 1.0;
	} else {
		// water_droplets_r.mat. FXLit_Init: albedo 0.128 grey, Base Glossiness 1,
		// SpecularColor 0, emissive 0, SSS colour override (0.2221, 0.305, 0.3992) (linear in
		// the mat), SSS translucency 20, front scattering 1.
		alb = vec3(0.128);
		gloss = clamp(1.0 * gloss_mult, 0.0, 1.0);   // TWEAK_Gloss x 1.856 -> 1
		f0 = 0.0;
		trans = 20.0;
		front = 1.0;
		// MASK_TextureStatic: Subsurface x Noise_028.R (srgb true), World UVs
		// world.xy x 0.0024 / cm x tiling 4 (+0.5) = world.xz (m) x 0.96.
		float n = siren_srgb_to_lin(texture(tex_a, v_world.xz * 0.96 + 0.5).rgb).r;
		sub = albedo_col * n;
		// ChannelToChannel Subsurface -> Emissive, Override, curve A[0:0 Flat, 0.8867:1 Linear]
		// per component: start-constrained quadratic, u^2.
		vec3 u = clamp(sub / 0.8867, 0.0, 1.0);
		emis = u * u;
		// MASK_UVs_Static Radial: alpha x Shape(length(2 (uv - 0.5))), default shape
		// A[0:1 1:0] linear (matches PoE source). ALPHA_Lifetime_Mask is COLOR.a from the process shader.
		a *= clamp(1.0 - length(2.0 * (UV - 0.5)), 0.0, 1.0);
	}
	if (soft_dist > 0.0) {
		// SoftAlphaParticle_PreLight default SS (0, 0): a x sat(depth gap / Distance).
		float scene_z = siren_scene_depth(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX);
		a *= clamp((scene_z + VERTEX.z) / soft_dist, 0.0, 1.0);
	}
	a = clamp(a, 0.0, 1.0);
	if (unlit_add) {
		v_lalb = vec3(0.0);
		v_lsub = vec3(0.0);
		v_lpar = vec4(0.0);
		ALBEDO = vec3(0.0);
		EMISSION = emis;
		SPECULAR = 0.0;
		ROUGHNESS = 1.0;
	} else {
		// Cotangent frame (meshes carry no tangents): tangent = dP/du, binormal = -dP/dv
		// (matches PoE source, as in siren_water).
		vec3 ng = NORMAL;
		vec3 dp1 = dFdx(VERTEX);
		vec3 dp2 = dFdy(VERTEX);
		vec2 duv1 = dFdx(UV);
		vec2 duv2 = dFdy(UV);
		vec3 dp2p = cross(dp2, ng);
		vec3 dp1p = cross(ng, dp1);
		vec3 tv = dp2p * duv1.x + dp1p * duv2.x;
		vec3 bv = dp2p * duv1.y + dp1p * duv2.y;
		float tb = inversesqrt(max(max(dot(tv, tv), dot(bv, bv)), 1e-20));
		vec3 nm = normalize(tv * tb * nts.x - bv * tb * nts.y + ng * nts.z);
		v_lalb = alb;
		v_lsub = sub;
		v_lpar = vec4(front, trans, f0, lpath);
		ALBEDO = alb + sub;
		EMISSION = emis;
		NORMAL = nm;
		ROUGHNESS = 1.0 - clamp(gloss, 0.0, 1.0);
		SPECULAR = sqrt(f0 / 0.16);
		// IndirectColor x NAG.z (ambient only).
		AO = ao;
	}
	METALLIC = 0.0;
	ALPHA = a;
}

void light() {
	vec3 li = LIGHT_COLOR * ATTENUATION / PI;
	vec3 tot = v_lalb + v_lsub;
	if (v_lpar.w > 1.5) {
		// lighting.ffx ComputeLight, PARTICLE / omni branch: diffuse += I x albedo.
		DIFFUSE_LIGHT += li * v_lalb / max(tot, vec3(1e-5));
	} else {
	float nl = dot(NORMAL, LIGHT);
	float nlc = clamp(nl, 0.0, 1.0);
	vec3 dif = v_lalb * nlc + v_lsub * mix(clamp(1.0 - nl, 0.0, 1.0), 1.0, v_lpar.x)
			* clamp((nl + v_lpar.y) / (1.0 + v_lpar.y), 0.0, 1.0);
	DIFFUSE_LIGHT += li * dif / max(tot, vec3(1e-5));
	// GGXSpecular; FresnelTerm = lerp(Fresnel(VdotH), 1, specular colour), so a zero
	// specular colour (droplets) still gives the bare Fresnel lobe.
	if (v_lpar.w < 0.5 && nlc > 0.0) {
		float f0 = v_lpar.z;
		vec3 h = normalize(VIEW + LIGHT);
		float nh = clamp(dot(NORMAL, h), 0.0, 1.0);
		float nv = clamp(abs(dot(NORMAL, VIEW)), 1e-4, 1.0);
		float vh = clamp(dot(VIEW, h), 0.0, 1.0);
		float al = max(ROUGHNESS * ROUGHNESS, 2e-3);
		float a2 = al * al;
		float dd = (a2 - 1.0) * nh * nh + 1.0;
		float k = al * 0.5;
		float g = 1.0 / ((nv * (1.0 - k) + k) * (nlc * (1.0 - k) + k));
		float f = f0 + (1.0 - f0) * siren_fresnel_factor(vh);
		SPECULAR_LIGHT += li * (a2 / (dd * dd) * f * g * nlc * 0.25) * SPECULAR_AMOUNT;
	}
	}
}
