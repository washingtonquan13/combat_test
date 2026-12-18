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
#include "res://tools/poe_lib/lab_graphs/siren_graphs.gdshaderinc"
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
	// ---- VertexInit / LocalTransform (mat order): FX_Cyl_CTRLs, then RampScale.
	vec3 vtx = VERTEX;
	if (fxc_on) {
		vec3 vnrm = NORMAL;   // the lab keeps NORMAL here: the normal fix-up is discarded
		poeg_fx_cyl_ctrls(vtx, vnrm, fxc_rhs, fxc_ind, fxc_bottom, fxc_mask_int, fxc_mask_move);
	}
	if (ramp_on) {
		poeg_vtx_meshparticlerampscale(vtx, UV);
	}
	VERTEX = vtx;
	SIREN_BILLBOARD
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 albedo = vec4(0.0, 0.0, 0.0, v_alpha);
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
		// water_ripple_render.mat.
		// ---- WorldTransform: ScaleMoveUV (0.5, 0.1).
		vec2 uv = UV;
		poeg_scalemoveuv_static(uv, vec2(0.5, 0.1));
		// ---- UVSetup: PerParticle_UMove / VMove, lerp(1, 2, hash) (Variance Steepness
		//   (0, 0) = linear); the hashes are the lab's own.
		poeg_perparticle_umove(uv, rnd.x, vec2(1.0, 2.0));
		poeg_perparticle_vmove(uv, rnd.y, vec2(1.0, 2.0));
		// ---- Texturing_Init: DielectricSpecGloss (lab glue): smoke_23 rgba (slot srgb
		//   true -> decode); Sewage01 NAG, N = NAG.xy x Normal Intensity 0.29,
		//   gloss = NAG.w, IndirectColor x NAG.z.
		vec4 c = texture(tex_a, uv);
		vec4 nag = texture(tex_c, uv);
		vec2 nt = (nag.xy * 2.0 - 1.0) * 0.29;
		nts = vec3(nt, sqrt(max(1.0 - dot(nt, nt), 0.0)));
		ao = nag.z;
		albedo = vec4(poe_srgb(c.rgb), c.a);
		// ---- Texturing: AddVertexColour (rgb 1: alpha only, lab glue);
		//   RGBMult_Albedo_HDR Final Intensity 0.01 (+1 deg hue); TWEAK_Gloss (lab glue):
		//   sat(FitRange(gloss, 0..1) x 1.465); VTX_V_Mask SS(0, 0) on the raw vertex V.
		albedo.a *= v_alpha;
		poeg_rgbmult_albedo_hdr_rodrigues(albedo, vec3(1.0), albedo_gain);
		gloss = clamp(nag.a * gloss_mult, 0.0, 1.0);
		poeg_vtx_v_mask(albedo, UV.y, vec2(0.0));
		// ---- Texturing_Final: AddMaskScaleMoveUV_TexFinal cell_10_1 at raw UV x (3, 1).
		poeg_addmaskscalemoveuv_texfinal(albedo, UV, vec2(3.0, 1.0), tex_b);
		// ---- PreLighting: Alpha_SmoothStep_PreLight.
		poeg_alpha_smoothstep_prelight(albedo, alpha_ss.y, alpha_ss.x);
		lpath = legacy_omni ? 2.0 : 0.0;
	} else if (fx_mode == 1) {
		// grd_caustics_render.mat (R2.10).
		// ---- WorldTransform: ProjectiveUVs 0.004 / cm.
		vec2 puv;
		poeg_projectiveuvs(puv, v_world, 0.4);
		// ---- UVSetup: MuddleTex turbulent_flow freq 1, scroll (-0.15, 0.15),
		//   intensity muddle_int (idle 0.15, AoE 0.1).
		poeg_muddletex(puv, clock, tex_flow, 1.0, vec2(-0.15, 0.15), muddle_int);
		// ---- Texturing_Init: BasicColourWithChromaAbb (slot srgb true), dispersion
		//   (0.01, 0.02).
		poeg_basiccolourwithchormaabb(albedo, emis, puv, v_alpha, tex_a, vec2(0.01, 0.02));
		// ---- Texturing_Final: AddMask_TexFinal SS(1, 0.2), no saturate on the channel.
		poeg_addmask_texfinal(albedo, UV, vec2(1.0, 0.2), tex_b, false);
		// ---- PreLighting: Alpha_SmoothStep_PreLight on the saturated alpha (lab glue
		//   clamp); RGBMult_Albedo_HDR_PreLight and RGBMult_Emissive_HDR_PreLight.
		albedo.a = clamp(albedo.a, 0.0, 1.0);
		poeg_alpha_smoothstep_prelight(albedo, alpha_ss.y, alpha_ss.x);
		poeg_rgbmult_albedo_hdr_prelight(albedo, albedo_col, albedo_gain);
		poeg_rgbmult_emissive_hdr_prelight(emis, emis_col, emis_gain);
		// NoLighting (lab glue): pixel = albedo + emissive, all through EMISSION.
		emis = albedo.rgb + emis;
		unlit_add = true;
	} else if (fx_mode == 2 || fx_mode == 3) {
		// ---- WorldTransform: ScaleMoveUV (2, 2).
		vec2 uv = UV;
		poeg_scalemoveuv_static(uv, uv_tile);
		vec4 nag;
		// ---- Texturing_Init.
		if (fx_mode == 2) {
			// foam_spray_r.mat: FlipbookRandomPick_DielectricSpecGlossBN, 2x2 flipbook of
			// caustic_03 colour (srgb) and NAG, one frame per particle seed.
			vec2 gx = dFdx(uv * 0.5);
			vec2 gy = dFdy(uv * 0.5);
			poeg_flipbookrandompick_dielectricspecglossbn(albedo, nag, uv, v_seed, gx, gy, tex_c, tex_a);
		} else {
			// tailsplash_02_render.mat: DielectricSpecGloss (lab glue) smoke_21 (srgb) +
			// Sewage01 NAG.
			albedo.rgb = poe_srgb(texture(tex_a, uv).rgb);
			nag = texture(tex_c, uv);
		}
		ao = nag.z;
		// TWEAK_Gloss (lab glue) (0, 1) x 1.2 on NAG.w.
		gloss = clamp(nag.a * gloss_mult, 0.0, 1.0);
		// FieldSplash (after the albedo graph): albedo.a REPLACED, tangent normal from
		// the slope; its translucency is overwritten by SSS_ColorOverride below.
		float fs_trans;
		poeg_fieldsplash(albedo, nts, fs_trans, uv, clock, tex_field, field_size, field_scale, field_move,
				field_alpha_multi, tex_addmask, addmask_size, field_height, field_density);
		// ---- Texturing: AddVertexColour (lab glue): x lifetime alpha.
		albedo.a *= v_alpha;
		if (fx_mode == 2) {
			// MASK_TextureStatic_Atlas: Alpha x splash_goo.A on raw vertex UV, 2x2 atlas,
			// cell from its own per-particle hash.
			poeg_mask_texturestatic_atlas(albedo, UV, rnd.y, tex_b);
		}
		// ChannelToChannel albedo -> subsurface (Override) is fully overwritten by
		// SSS_ColorOverride (later in the mat, same stage): not called. SSS colour =
		// (0.5565, 0.834, 1) x 0.2 (the .gd passes emis_col, emis_gain), translucency 0.6,
		// front scattering 1.
		poeg_sss_coloroverride(sub, trans, front, emis_col, emis_gain, vec2(0.6, 1.0));
		// RGBMult_Albedo_HDR defaults: x1, +1 deg hue.
		poeg_rgbmult_albedo_hdr_rodrigues(albedo, vec3(1.0), 1.0);
	} else if (fx_mode == 4) {
		// whitefoama_scroll.mat.
		// ---- WorldTransform: ScaleMoveUV (2, 2) move (0.027, 0.0811).
		vec2 uv = UV;
		poeg_scalemoveuv(uv, clock, uv_move, uv_tile);
		// ---- UVSetup: MuddleTex_ByAlpha muddle_double freq 2 scroll (0, 0.05) int 0.5,
		//   weight vc.a (FadeIn 1, Reverse 0). NOT ON DISK: FromVertexVariance omitted.
		poeg_muddletex_byalpha(uv, clock, tex_b, 2.0, vec2(0.0, 0.05), 0.5, v_alpha);
		// ---- Texturing_Init: LuminanceAlphaSmoothStep2 (mip 0, srgb false).
		poeg_luminancealphasmoothstep2(albedo, uv, v_alpha, tex_a, 0.0);
		// ---- Texturing: VTX_V_Mask SS(2, 0.25); RGBMult_Albedo_HDR (0.7796, 0.9387, 1)
		//   flagged srgb -> decoded, x 0.708; AddGrittyness_Albedo_Tex dots_3 at the final
		//   uv x 20 + t (0, 2), SS(0.2702, 0.5), power 0.35.
		poeg_vtx_v_mask(albedo, UV.y, vec2(2.0, 0.25));
		poeg_rgbmult_albedo_hdr_rodrigues(albedo, poe_srgb(albedo_col), albedo_gain);
		poeg_addgrittyness_albedo_tex(albedo, uv, clock, vec2(0.2702, 0.5), 20.0, vec2(0.0, 2.0), tex_c, 0.35);
		// ---- PreLighting in mat order: FresnelFade 0.1 / 1.3, Alpha SS on the saturated
		//   alpha (lab glue clamp), then SoftAlpha (below).
		poeg_fresnelfade(albedo, ndv, fresnel_fade_k, fresnel_fade);
		albedo.a = clamp(albedo.a, 0.0, 1.0);
		poeg_alpha_smoothstep_prelight(albedo, alpha_ss.y, alpha_ss.x);
		// No lighting override: Phong; LuminanceAlphaSmoothStep2 sets SpecularColor 0, so no
		// specular and gloss is unused.
		f0 = 0.0;
		lpath = legacy_omni ? 2.0 : 1.0;
	} else {
		// water_droplets_r.mat.
		// ---- Texturing_Init: FXLit_Init: albedo 0.128 grey, Base Glossiness 1, emissive 0,
		//   SSS colour override (0.2221, 0.305, 0.3992) (linear in the mat, passed as
		//   albedo_col), SSS translucency 20, front scattering 1. SpecularColor 0 (lab glue).
		poeg_fxlit_init(albedo, emis, gloss, sub, trans, front, vec3(0.128), 1.0, vec3(0.0), albedo_col, 20.0);
		f0 = 0.0;
		// TWEAK_Gloss (lab glue) x 1.856 -> 1.
		gloss = clamp(gloss * gloss_mult, 0.0, 1.0);
		// ---- Texturing: MASK_TextureStatic Subsurface x Noise_028.R (srgb), World UVs,
		//   tiling 4 -> world.xz (m) x 0.96; ChannelToChannel Subsurface -> Emissive
		//   (Override, end 0.8867); MASK_UVs_Static Radial. ALPHA_Lifetime_Mask is COLOR.a
		//   from the process shader (already in albedo.a).
		poeg_mask_texturestatic(sub, v_world, tex_a, 0.96);
		poeg_channeltochannel(emis, sub, 0.8867);
		poeg_mask_uvs_static(albedo, UV);
	}
	// ---- PreLighting: SoftAlphaParticle_PreLight (absent at distance 0).
	if (soft_dist > 0.0) {
		poeg_softalphaparticle_prelight(albedo, VERTEX, SCREEN_UV, INV_PROJECTION_MATRIX, depth_tex, soft_dist);
	}
	float a = clamp(albedo.a, 0.0, 1.0);
	vec3 alb = albedo.rgb;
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
