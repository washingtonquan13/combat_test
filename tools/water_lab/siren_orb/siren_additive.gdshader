// ForceAdditive layers of the Siren orb (lit unless PoE says NoLighting).
// Written from the .mat/.fxgraph decodes in notes/water_orb_siren.md and
// notes/siren_exact_shaders.md R2.10; no PoE code.
// fx_mode:
//   0 water_ripple on fx_thickwave01 (idle)
//   1 grd_caustics on disc200 (idle, AoE G2) - unlit, projective UVs
//   2 foam_spray quad (end, AoE G6) - FieldSplash
//   3 tailsplash_02 on splash_01 (end, AoE G5) - FieldSplash + RampScale
//   4 whitefoama_scroll sphere (AoE L3)
//   6 water_droplets streak (AoE G8)
// Lighting: a custom light() runs PoE's ComputeDiffuse (wrap subsurface
// lerp(sat(1 - N.L), 1, front) x sat((N.L + T) / (1 + T))) and GGXSpecular, as in
// siren_water.gdshaderinc. I = LIGHT_COLOR / PI.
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

varying float v_t;
varying float v_alpha;
varying float v_seed;
varying vec3 v_world;
// fragment -> light()
varying vec3 v_lalb;
varying vec3 v_lsub;
varying vec4 v_lpar;    // front scattering, translucency T, specular F0, -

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

// VTX_V_Mask (legacy): SS(c, s)(3.3 v (1 - v)); peak 0.825.
float siren_v_mask(float v) { return 3.3 * v * (1.0 - v); }

void fragment() {
	float a = v_alpha;
	vec3 alb = vec3(0.0);
	vec3 emis = vec3(0.0);
	vec3 sub = vec3(0.0);
	float gloss = 0.0;
	float front = front_scatter;
	float trans = 1.0;   // INFERRED where the stack sets no translucency
	float f0 = 0.04;
	vec3 nts = vec3(0.0, 0.0, 1.0);   // tangent-space normal
	float ndv = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	vec2 rnd = vec2(fract(v_seed * 17.31), fract(v_seed * 29.17));
	bool unlit_add = false;
	if (fx_mode == 0) {
		// water_ripple: UV (0.5, 0.1); smoke_23 albedo x RGBMult 0.01; Sewage01 normal at
		// 0.29; gloss = NAG.w x 1.465 (R2.10); VTX_V_Mask 3.3 v (1 - v); cell_10_1 mask (3, 1);
		// Alpha SS (0.1, 0.7).
		vec2 uv = UV * vec2(0.5, 0.1);
		alb = texture(tex_a, uv).rgb * albedo_gain;
		vec4 nag = texture(tex_c, uv);
		vec2 nt = (nag.xy * 2.0 - 1.0) * 0.29;
		nts = vec3(nt, sqrt(max(1.0 - dot(nt, nt), 0.0)));
		gloss = clamp(nag.a * gloss_mult, 0.0, 1.0);
		float m = texture(tex_b, UV * vec2(3.0, 1.0)).r;
		a = siren_smoothstep(alpha_ss.x, alpha_ss.y, a * m * siren_v_mask(UV.y));
	} else if (fx_mode == 1) {
		// grd_caustics (R2.10): ProjectiveUVs 0.004 / cm; MuddleTex turbulent_flow freq 1,
		// scroll (-0.15, 0.15), uv + (tex - 0.5) x 0.15; albedo = tex x albedo colour;
		// emissive = dispersed tex (R at uv, G at uv + 0.01, B at uv + 0.02) x emissive colour
		// x 0.15; AddMask radial SS(1, 0.2); Alpha SS(0.1, 0.3354); NoLighting:
		// result = albedo + emissive.
		vec2 puv = v_world.xz * 0.4;
		vec2 fl = texture(tex_flow, puv + vec2(-0.15, 0.15) * clock).rg - 0.5;
		puv += fl * 0.15;
		// BasicColourWithChromaAbb: base_color slot srgb true.
		vec4 c0 = texture(tex_a, puv);
		c0.rgb = siren_srgb_to_lin(c0.rgb);
		vec3 disp = siren_srgb_to_lin(vec3(c0.r, texture(tex_a, puv + vec2(0.01)).g, texture(tex_a, puv + vec2(0.02)).b));
		float rm = siren_smoothstep(1.0, 0.2, texture(tex_b, UV).r);
		a = siren_smoothstep(alpha_ss.x, alpha_ss.y, clamp(c0.a * a * rm, 0.0, 1.0));
		emis = c0.rgb * albedo_col + disp * emis_col * emis_gain;
		unlit_add = true;
	} else if (fx_mode == 2 || fx_mode == 3) {
		vec2 uv = UV * uv_tile;
		vec3 sph = siren_field_splash(tex_field, field_size, tex_addmask, addmask_size, uv,
			field_scale, field_move, clock, field_alpha_multi);
		nts = siren_grad_to_normal(sph.yz * field_height);
		// FieldSplash replaces albedo.a with saturate(height x density); the atlas
		// mask and the vertex (life) alpha are kept as multipliers (unknown).
		a *= clamp(sph.x * field_density, 0.0, 1.0);
		sub = sss_color;
		trans = (1.0 - sph.x) * 100.0;
		alb = texture(tex_a, uv).rgb;
		if (fx_mode == 2) {
			// foam_spray: FlipbookRandomPick caustic03 col/nag, splash_goo 2x2 atlas in A.
			vec2 cell = floor(rnd * 2.0);
			a *= texture(tex_b, (UV + cell) * 0.5).a;
		}
		// Gloss = NAG.w x TWEAK (foam caustic_03 NAG; tailsplash Sewage01 NAG x 1.2).
		gloss = clamp(texture(tex_c, uv).a * gloss_mult, 0.0, 1.0);
	} else if (fx_mode == 4) {
		// whitefoama_scroll: UV tile (2, 2) move (0.027, 0.0811); MuddleTex_ByAlpha
		// muddle_double freq 2 scroll (0, 0.05) int 0.5; marble luminance alpha;
		// VTX_V_Mask SS(2, 0.25) of 3.3 v (1 - v); grit dots_3 tile 20 scroll (0, 2)
		// SS(0.2702, 0.5) ^ 0.35; RGBMult sRGB (0.7796, 0.9387, 1) x 0.708;
		// FresnelFade 0.1 / 1.3 (R2.9 law); SoftAlpha 10 cm; Alpha SS (0, 0.4392).
		vec2 uv = UV * uv_tile + uv_move * clock;
		vec2 md = (texture(tex_b, uv * 2.0 + vec2(0.0, 0.05) * clock).rg - 0.5) * mix(0.5, 0.0, v_alpha);
		vec3 m = texture(tex_a, uv + md).rgb;
		a *= lum3(m);
		a *= siren_smoothstep(2.0, 0.25, siren_v_mask(UV.y));
		a = siren_fresnel_fade(a, ndv, fresnel_fade, fresnel_fade_k);
		float g = lum3(texture(tex_c, UV * 20.0 + vec2(0.0, 2.0) * clock).rgb);
		float grit = clamp(pow(siren_smoothstep(0.2702, 0.5, g), 0.35), 0.0, 1.0);
		alb = m * pow(albedo_col, vec3(2.2)) * albedo_gain * grit;
		gloss = 0.5;   // NOT ON DISK: whitefoam gloss source not traced
	} else {
		// water_droplets: noise_028 (tile 4) through A[0:0 0.887:1], SSS colour,
		// gloss x 1.856. No round mask: the noise alone shapes the quad.
		float n = texture(tex_a, UV * 4.0).r;
		a *= clamp(n / 0.8867, 0.0, 1.0);
		alb = vec3(0.0);
		sub = albedo_col;
		gloss = clamp(0.8 * gloss_mult, 0.0, 1.0);   // NOT ON DISK: base gloss 0.8 kept from the old port
	}
	if (soft_dist > 0.0) {
		float scene_z = siren_scene_depth(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX);
		a *= clamp((scene_z + VERTEX.z) / soft_dist, 0.0, 1.0);
	}
	if (fx_mode == 4) {
		a = siren_smoothstep(alpha_ss.x, alpha_ss.y, clamp(a, 0.0, 1.0));
	}
	// Additive: Godot's blend_add is src x src.a + dst, so alpha scales the lit colour.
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
		// [INFERRED sign, as in siren_water].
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
		v_lpar = vec4(front, trans, f0, 0.0);
		ALBEDO = alb + sub;
		EMISSION = emis;
		NORMAL = nm;
		ROUGHNESS = 1.0 - clamp(gloss, 0.0, 1.0);
		SPECULAR = sqrt(f0 / 0.16);
	}
	METALLIC = 0.0;
	ALPHA = a;
}

void light() {
	vec3 li = LIGHT_COLOR * ATTENUATION / PI;
	float nl = dot(NORMAL, LIGHT);
	float nlc = clamp(nl, 0.0, 1.0);
	vec3 tot = v_lalb + v_lsub;
	vec3 dif = v_lalb * nlc + v_lsub * mix(clamp(1.0 - nl, 0.0, 1.0), 1.0, v_lpar.x)
			* clamp((nl + v_lpar.y) / (1.0 + v_lpar.y), 0.0, 1.0);
	DIFFUSE_LIGHT += li * dif / max(tot, vec3(1e-5));
	float f0 = v_lpar.z;
	if (f0 > 0.0 && nlc > 0.0) {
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
