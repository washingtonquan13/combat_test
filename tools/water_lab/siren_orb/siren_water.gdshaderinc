// Lit refractive water for the Siren orb and its water particles. Written
// from the decoded PoE2 maths in notes/siren_exact_shaders.md; no PoE code.
// The wrappers set the blend/depth render modes:
//   siren_water.gdshader      - ForceAlphaTest materials (writes depth)
//   siren_water_soft.gdshader - ForceAlpha + DisableZWrites (funnel)
//   siren_water_cyl.gdshader  - ForceAlphaTest, both faces (open fx_cyl01 column)
//
// material_mode:
//   0 SURFACE_Init + DiffusiveRefraction (orb surface, start bu_droplets)
//   1 FXLit_Init / DielectricSpecGloss + FieldSplash + SubsurfaceRefraction (drop shells)
//   2 DielectricSpecGlossBN + SubsurfaceRefraction (water_sucked_up funnel)
//   3 UvWater droplets (zeroG_waterDroplets)
//   4 water_impact column (Mask_LumaTex + RefractionAlpha)
//
// Mesh UVs follow the PoE convention (the meshes were rebuilt with V as PoE
// has it), so UV is used as PoE's vertex uv everywhere, with no flip.
//
// Lighting: a custom light() runs PoE's ComputeDiffuse (wrap subsurface) and
// GGXSpecular (section 6). PoE intensity I = LIGHT_COLOR / PI (Godot passes
// colour x energy x PI). Godot multiplies DIFFUSE_LIGHT by ALBEDO after the
// light loop, so ALBEDO = albedo + subsurface colour (PoE's env diffuse factor
// too) and light() divides that factor back out.

#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"

uniform int material_mode = 0;
uniform bool is_particle = false;
uniform float clock = 0.0;
uniform float wo_core = 1.0;          // timeline WO_CoreBrightness
uniform float mesh_alpha = 1.0;       // non-particle alpha

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

uniform sampler2D tex_web : filter_linear_mipmap, repeat_enable;     // caustic colour (web)
uniform sampler2D tex_nag : filter_linear_mipmap, repeat_enable;     // normal/ao/gloss
uniform sampler2D tex_thick : filter_linear_mipmap, repeat_enable;   // thickness / field map
uniform sampler2D tex_mask : filter_linear_mipmap, repeat_enable;    // mask / fade noise
uniform sampler2D tex_flow : filter_linear_mipmap, repeat_enable;    // muddle

// --- vertex displacement (PoE cm values; converted in siren_displace)
uniform vec4 dl = vec4(0.0, 5.0, 0.0, 0.0);      // Displacement_Local: amp cm, freq, -, -
uniform vec3 dl_scroll = vec3(0.06178, 0.08494, 0.1235);
uniform vec2 dl_life = vec2(1.0, 1.0);           // OverLife amp curve (start, end); (1,1) = plain Local
uniform vec4 dw = vec4(0.0, 2.0, 0.0, 0.0);      // Displacement_World: amp cm, freq
uniform vec3 dw_scroll = vec3(0.1197, 0.1313, 0.1506);
uniform vec4 dw_curve_t = vec4(0.0, 0.33, 0.66, 1.0); // over V
uniform vec4 dw_curve_v = vec4(0.0, 0.33, 0.66, 1.0);
uniform float tlf_amp = 0.0;          // Displacement_Local_TLF amp cm
uniform float tlf_value = 0.0;        // timeline Siren_DisplaceLocal_TLF
uniform float curl_amp = 0.0;         // VTX_CurlNoise_Anim amp (m, local)
uniform float curl_on = 0.0;          // 1 while waterorb_buildup is appended
uniform vec3 pos_offset = vec3(0.0);  // VTX_PosRotOffset (local m)
uniform float rand_rot = 0.0;         // Rotate_Local random xyz (shells)

// --- surface
uniform vec2 uv_tile = vec2(1.0);
uniform vec2 uv_move = vec2(0.0);
uniform bool uv_rand = false;         // PerParticle_UMove / VMove
uniform vec2 flow_move = vec2(-0.1, 0.15);
uniform float flow_amt = 0.1;
uniform vec2 surface_ss = vec2(1.0, 0.8);
uniform vec3 albedo_mult = vec3(1.0);
uniform float albedo_gain = 1.0;
uniform float gloss_mult = 1.0;
uniform float fresnel_end = 1.0;      // MASK_FresnelStatic knot (1 -> 0 at this |N.V|)
uniform bool fresnel_rim = false;     // kept for the call sites; the spline sets the shape
uniform bool fresnel_on = false;
// MASK_FresnelStatic "Normals Erosion" (0.5, 0.5) on the orb surface.
uniform float rim_erosion = 0.5;
// NOT ON DISK: third component of the erosion Luminance input (graph wires only .xy).
uniform float rim_lum_z = 0.0;

// --- refraction
uniform float ior = 1.3;
uniform vec4 absorb = vec4(0.696, 0.625, 0.608, 1.745);
uniform vec3 intrinsic = vec3(0.006722, 0.006722, 0.009591);
uniform float refract_dist = 30.0;    // cm
uniform vec2 thick_tile = vec2(3.0, 2.0);
uniform vec2 thick_move = vec2(0.0, 0.5);
uniform vec3 scatter_col = vec3(0.1651, 0.1774, 0.1831);
uniform float scatter_op = 0.2;
uniform vec3 clarity_col = vec3(0.3308);
uniform float clarity_op = 2.0;
uniform vec3 glow_col = vec3(0.0);
uniform float depth_var = 2.0;
uniform float chroma = 0.0;
uniform float thick_mip = 2.0;            // SubsurfaceRefraction "04. Thickness Map MIp"
uniform vec2 thick_ss = vec2(0.75, 0.25); // "03. Thickness Map Center & Steepness"
uniform float cloudiness = 0.3287;        // "13. Cloudiness"
uniform sampler2D tex_sub : source_color, filter_linear_mipmap, repeat_enable; // noise_cloudy_02, srgb true
uniform vec3 rim_emis = vec3(0.6720, 0.8484, 1.0); // RGBMult_Emissive_HDR after MASK_FresnelStatic
uniform float rim_gain = 0.1;

// --- alpha
uniform float alpha_scissor = 0.502;  // alphatest 128 / 255
uniform bool fade_by_alpha = false;   // FadeAlpha_NoiseTex driven by the particle alpha
uniform float fade_noise = 0.0;       // 0..1 fade-out progress (orb_fadeout); vc.a = 1 - fade_noise
uniform vec2 fade_tile = vec2(1.0);
uniform float darken = 0.0;           // DarkenTex_ByAlpha intensity
uniform vec2 mask_ss = vec2(0.0, 0.5);    // AddMask SmoothStep
uniform vec2 alpha_ss = vec2(1.0, 0.337); // Alpha_SmoothStep
uniform float fresnel_fade = 0.3;
uniform float fresnel_fade_k = 1.2;
uniform float soft_dist = 1.0;        // SoftAlphaParticle distance (m)
uniform vec2 field_scale = vec2(5.0, 10.0);
uniform vec2 field_move = vec2(0.0, 0.072);
uniform float field_height = 1.0;
uniform float field_alpha = 1.0;
uniform vec2 mask_height = vec2(1.2, 0.8696);  // Mask_Height
uniform float luma_power = 1.2;
uniform bool mask_height_on = false;
uniform vec2 mask_height_ss = vec2(1.565, 0.0621);  // Mask_Height "02. Mask Smoothstep"

// --- decoded nodes
uniform sampler2D tex_lut : filter_linear, repeat_disable;  // scattering table (RG float)
uniform sampler2D tex_field : filter_linear, repeat_enable;
uniform vec2 field_size = vec2(512.0);
uniform sampler2D tex_addmask : filter_linear, repeat_enable;
uniform vec2 addmask_size = vec2(256.0);
uniform float field_density = 1.2;       // "WATER DENSITY"
uniform float field_alpha_multi = 0.75;  // AddMask alpha_multi
// FXLit_Init "Albedo Color Override" 0.128 grey; 0 for DielectricSpecGloss solid black.
uniform float albedo_base = 0.128;
uniform bool use_nag = false;            // gloss from the NAG alpha (DielectricSpecGloss shells)
uniform vec3 sss_color = vec3(0.0);      // FieldSplash / SSS_FromAlbedo subsurface colour
uniform float front_scatter = 0.4;       // FrontScattering
uniform bool sub_from_ssr = true;        // subsurface colour = SubsurfaceRefraction's output
uniform bool lifetime_alpha = false;  // ALPHA_Lifetime after FieldSplash (idle shell)
uniform bool fade_bias_on = false;
uniform float fade_bias_steep = 0.9;
uniform vec2 fade_bias_range = vec2(1.0, 0.15);
uniform bool fxc_on = false;
uniform vec2 fxc_rhs = vec2(0.0);
uniform vec2 fxc_mask_int = vec2(1.0, 0.0);
uniform vec2 fxc_mask_move = vec2(0.0);
uniform vec2 fxc_ind = vec2(0.0);
uniform vec2 fxc_bottom = vec2(1.0);
uniform vec2 offset_local_rand = vec2(0.0); // OffsetLocal Z random range (m, along local up)
uniform bool front_only = false;
uniform vec4 muddle_pos = vec4(0.0);  // MuddlePos: freq, speed, intensity (cm), align
uniform sampler2D tex_luma : filter_linear_mipmap, repeat_enable;    // caustic_04
uniform sampler2D tex_muddle2 : filter_linear_mipmap, repeat_enable; // Mask_LumaTex muddle
uniform sampler2D tex_detail : filter_linear_mipmap, repeat_enable;  // NormalDetail (blacksand)
uniform float col_roughness = 0.02;

varying float v_life;
varying float v_alpha;
varying float v_seed;
varying vec3 v_local;
varying float v_mscale; // ModelScale.x (object / particle scale)
// fragment -> light()
varying vec3 v_lalb;    // diffuse albedo
varying vec3 v_lsub;    // subsurface colour
varying vec4 v_lpar;    // front scattering, translucency T, specular F0, -

// Displacement chain on a mesh-space point (m): Local (or OverLife), Local_TLF,
// then World; each node takes the previous node's output.
vec3 siren_deform(vec3 p, float t, float pseed, mat4 model, mat3 minv, float uvy) {
	vec3 q = p;
	if (dl.x > 0.0) {
		// OverLife uses "No Offset"; the plain Local node uses the Random offset.
		bool over_life = dl_life.x != 1.0 || dl_life.y != 1.0;
		q += siren_displace_off(q, dl.y, dl_scroll, clock, dl.x * mix(dl_life.x, dl_life.y, t), pseed, !over_life);
	}
	if (tlf_amp > 0.0 && tlf_value > 0.0) {
		q += siren_displace_off(q, 1.0, vec3(1.0), clock, tlf_amp * tlf_value, pseed, false);
	}
	if (dw.x > 0.0) {
		vec3 wpos = (model * vec4(q, 1.0)).xyz;
		float k = siren_curve4(dw_curve_t, dw_curve_v, uvy);
		q += minv * siren_displace(wpos, dw.y, dw_scroll, clock, dw.x * k, pseed + 0.25);
	}
	return q;
}

void vertex() {
	float t = 0.0;
	float seed = 0.0;
	v_alpha = mesh_alpha;
	if (is_particle) {
		t = clamp(INSTANCE_CUSTOM.x / max(INSTANCE_CUSTOM.y, 1e-4), 0.0, 1.0);
		seed = INSTANCE_CUSTOM.z;
		v_alpha = COLOR.a;
	}
	v_life = t;
	v_seed = seed;
	v_mscale = max(length(MODEL_MATRIX[0].xyz), 1e-3);
	vec3 p = VERTEX + pos_offset;
	vec3 n = NORMAL;
	v_local = VERTEX;   // raw mesh vertex (VertexInit position)
	if (offset_local_rand.x != 0.0 || offset_local_rand.y != 0.0) {
		p.y += mix(offset_local_rand.x, offset_local_rand.y, fract(seed * 41.37 + 0.13));
	}
	if (fxc_on) {
		// FX_Cyl_CTRLs: v = (h, 1 - h) x MaskInt; mask = saturate(sum(v + MaskMove));
		// xy' = lerp(xy, (1 + RHS.x) lerp(ind, ind Bottom, v.y) xy, mask); z' = z (1 + RHS.y).
		float hn = abs(p.y);
		vec2 vv = vec2(hn, 1.0 - hn) * fxc_mask_int;
		vec2 mm = vv + fxc_mask_move;
		float mk = clamp(mm.x + mm.y, 0.0, 1.0);
		vec2 ind = vec2(1.0) + fxc_ind;
		vec2 sc = (1.0 + fxc_rhs.x) * mix(ind, ind * fxc_bottom, vv.y);
		p.xz = mix(p.xz, p.xz * sc, mk);
		p.y *= 1.0 + fxc_rhs.y;
		vec3 ns = vec3(1.0 / max(sc.x, 1e-3), 1.0 / max(1.0 + fxc_rhs.y, 1e-3), 1.0 / max(sc.y, 1e-3));
		n = normalize(mix(n, n * ns, mk));
	}
	if (rand_rot > 0.0) {
		vec3 a = vec3(fract(seed * 13.1), fract(seed * 7.7), fract(seed * 3.3)) * 6.2831853 * rand_rot;
		float cx = cos(a.x), sx = sin(a.x), cy = cos(a.y), sy = sin(a.y);
		mat3 r = mat3(vec3(cy, 0, -sy), vec3(0, 1, 0), vec3(sy, 0, cy)) * mat3(vec3(1, 0, 0), vec3(0, cx, sx), vec3(0, -sx, cx));
		p = r * p;
		n = r * n;
	}
	float pseed = is_particle ? seed : 0.0;
	mat3 m3 = mat3(MODEL_MATRIX);
	mat3 minv = mat3(1.0);
	if (abs(determinant(m3)) > 1e-12) {
		minv = inverse(m3);
	}
	bool deform_on = dl.x > 0.0 || (tlf_amp > 0.0 && tlf_value > 0.0) || dw.x > 0.0;
	if (deform_on) {
		// VertexDeform (R2.1): the chain at p and p + eps x/y/z (eps 0.1 cm), Jacobian
		// columns = d out / d axis, normal by its inverse-transpose. TANGENT/BINORMAL are
		// not written: the lathe meshes carry none and the fragment builds its own frame.
		float e = 0.001;
		vec3 p0 = siren_deform(p, t, pseed, MODEL_MATRIX, minv, UV.y);
		vec3 jx = (siren_deform(p + vec3(e, 0.0, 0.0), t, pseed, MODEL_MATRIX, minv, UV.y) - p0) / e;
		vec3 jy = (siren_deform(p + vec3(0.0, e, 0.0), t, pseed, MODEL_MATRIX, minv, UV.y) - p0) / e;
		vec3 jz = (siren_deform(p + vec3(0.0, 0.0, e), t, pseed, MODEL_MATRIX, minv, UV.y) - p0) / e;
		mat3 jm = mat3(jx, jy, jz);
		if (abs(determinant(jm)) > 1e-9) {
			n = normalize(transpose(inverse(jm)) * n);
		}
		p = p0;
	}
	if (curl_amp > 0.0 && curl_on > 0.0) {
		// VTX_CurlNoise_Anim (R2.4): three value-noise samples, freq 1, scroll 3;
		// pos' = lerp(pos + off, pos, WO). INFERRED: applied after the deform chain and
		// outside the Jacobian; the node-id offsets are our constants.
		vec3 q = p + vec3(3.0) * clock;
		vec3 c = vec3(siren_vnoise3(q + vec3(1.7, 9.2, 3.4)), siren_vnoise3(q + vec3(-5.5, 2.6, 8.8)),
				siren_vnoise3(q + vec3(7.1, -3.9, -1.4))) - 0.5;
		p += c * 2.0 * curl_amp * (1.0 - wo_core) * curl_on;
	}
	if (muddle_pos.z > 0.0) {
		// Muddle3: s = sin(pos_cm x freq + time x speed); offset = lerp(s, (s.x + s.y + s.z) N, align) x intensity.
		// INFERRED: outside the Jacobian.
		vec3 wcm = (MODEL_MATRIX * vec4(p, 1.0)).xyz * 100.0;
		vec3 sn = sin(wcm * muddle_pos.x + clock * muddle_pos.y);
		vec3 wn = normalize(m3 * n);
		vec3 off = mix(sn, (sn.x + sn.y + sn.z) * wn, muddle_pos.w) * muddle_pos.z * 0.01;
		p += minv * off;
	}
	VERTEX = p;
	NORMAL = n;
}

// ReadOpaqueColor: point-sampled mip 0 of the opaque scene.
vec3 siren_screen_pt(vec2 suv) {
	ivec2 sz = textureSize(screen_tex, 0);
	ivec2 px = clamp(ivec2(suv * vec2(sz)), ivec2(0), sz - ivec2(1));
	return texelFetch(screen_tex, px, 0).rgb;
}

vec2 siren_project(mat4 proj, vec3 p) {
	vec4 c = proj * vec4(p, 1.0);
	return c.xy / c.w * 0.5 + 0.5;
}

// DepthDistance: |scene - cam| - |pixel - cam| (radial, metres) at a screen uv.
float siren_depth_dist(vec2 suv, vec3 vpos, mat4 inv_proj) {
	float d = texture(depth_tex, suv).r;
	vec4 sp = inv_proj * vec4(suv * 2.0 - 1.0, d, 1.0);
	return length(sp.xyz / sp.w) - length(vpos);
}

vec2 siren_scatter_lut(float x, float y) {
	return textureLod(tex_lut, vec2(x, y), 0.0).rg;
}

// NormalTexToTbn: xy = 2v - 1, z = sqrt(max(1 - dot(xy, xy), 0)).
vec3 siren_nag_normal(vec2 v) {
	vec2 xy = v * 2.0 - 1.0;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}

// Tangent-space normal to view space. b is dP/dv (v down the texture); PoE's
// binormal points the other way. INFERRED: binormal = -dP/dv.
vec3 siren_tbn(vec3 ts, vec3 t, vec3 b, vec3 n) {
	return normalize(t * ts.x - b * ts.y + n * ts.z);
}

// SubsurfaceRefraction (5.3): ray into the surface at IOR 1.33 (TIR returns the
// ray), into texture space by the true inverse of the fixed TBN, walk the
// interior noise, scatter colour raised to the average scatter count.
void siren_subsurface(vec2 uv, vec3 n, vec3 view, mat3 w2uv, vec4 scatter, vec4 mult,
		float depth, vec3 glow, float disp, float blurri, float cloud, out vec3 em, out vec3 sub) {
	vec3 rf = siren_refract_tir(-view, n, 1.0 / 1.33);
	vec2 ruv = (w2uv * rf).xy;
	float c = abs(dot(rf, n)) + 1e-5;
	vec2 delta = ruv * depth / c;
	float free_run = 1.0 / (scatter.a + 1e-7);
	vec2 lk = siren_scatter_lut(c, clamp(1.0 / (free_run / max(depth, 1e-4) + 1.0), 0.0, 1.0));
	float avg = lk.x;
	float path = depth * lk.y;
	float lod = avg * blurri;
	vec3 d;
	d.r = textureLod(tex_sub, uv + delta, lod).r;
	d.g = textureLod(tex_sub, uv + delta * (1.0 + disp), lod).g;
	d.b = textureLod(tex_sub, uv + delta * (1.0 + 2.0 * disp), lod).b;
	vec3 m = mix(mult.rgb, vec3(1.0), exp(-path * mult.a));
	vec3 refr = mix(vec3(1.0), d, 1.0 / (1.0 + cloud * avg));
	sub = pow(max(scatter.rgb, vec3(1e-4)), vec3(avg)) * refr * m;
	em = sub * glow;
}

void fragment() {
	if (front_only && !FRONT_FACING) discard;
	float t = v_life;
	float seed = v_seed;
	vec2 uv = UV * uv_tile + uv_move * clock;
	if (uv_rand) uv += vec2(fract(seed * 17.3), fract(seed * 29.1));
	vec3 ngeo = NORMAL;
	float ndv = clamp(dot(ngeo, VIEW), 0.0, 1.0);
	float a = v_alpha;
	vec3 alb = vec3(0.0);
	float gloss = 0.5;          // final gloss (multipliers included)
	vec3 emis = vec3(0.0);
	vec3 nm = ngeo;             // mapped normal
	vec3 sub = vec3(0.0);
	float front = front_scatter;
	float trans = 1.0;          // INFERRED default translucency where the stack sets none
	float f0 = 0.04;
	vec3 refr_col = vec3(0.0);
	bool refr_on = false;
	float refr_fres = 0.0;
	float frag_z = -VERTEX.z;
	vec2 pscale = vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]) * 0.5;
	// Cotangent frame from screen derivatives (lathe meshes carry no tangents):
	// tan_v = dP/du, bin_v = dP/dv.
	vec3 dp1 = dFdx(VERTEX);
	vec3 dp2 = dFdy(VERTEX);
	vec2 duv1 = dFdx(UV);
	vec2 duv2 = dFdy(UV);
	vec3 dp2p = cross(dp2, ngeo);
	vec3 dp1p = cross(ngeo, dp1);
	vec3 tan_v = dp2p * duv1.x + dp1p * duv2.x;
	vec3 bin_v = dp2p * duv1.y + dp1p * duv2.y;
	float tb = inversesqrt(max(max(dot(tan_v, tan_v), dot(bin_v, bin_v)), 1e-20));
	tan_v *= tb;
	bin_v *= tb;
	vec3 tn = tan_v * inversesqrt(max(dot(tan_v, tan_v), 1e-20));
	vec3 bn = bin_v * inversesqrt(max(dot(bin_v, bin_v), 1e-20));
	// FixNormalTBN (binormal negated -> dP/dv) and its true inverse (row 9).
	mat3 tbn_fix = mat3(tn, bn, ngeo);
	mat3 w2uv = mat3(1.0);
	if (abs(determinant(tbn_fix)) > 1e-6) {
		w2uv = inverse(tbn_fix);
	}
	vec2 base = siren_project(PROJECTION_MATRIX, VERTEX);
	float ysg = sign(dFdy(base.y) * dFdy(SCREEN_UV.y) + dFdx(base.y) * dFdx(SCREEN_UV.y));
	ysg = ysg == 0.0 ? 1.0 : ysg;

	if (material_mode == 0) {
		// SURFACE_Init. MuddleTex with Freq 0: one flow read per particle at
		// time x scroll + seed, uv + (tex.rg - 0.5) x 0.1 (row 5).
		vec2 fl = texture(tex_flow, clock * flow_move + vec2(seed)).rg - 0.5;
		vec2 muv = uv + fl * flow_amt;
		vec4 web = texture(tex_web, muv);
		float ss = siren_smoothstep(surface_ss.x, surface_ss.y, web.a);   // albedo.w
		vec4 nag = texture(tex_nag, muv);
		vec3 nts = siren_nag_normal(nag.xy);
		nm = siren_tbn(nts, tan_v, bin_v, ngeo);
		// Gloss = sat(lerp(nag.w, 0, ss)); TWEAK_Gloss; NormalVarianceToRoughness.
		// INFERRED: normal_deriv_sqr = |ddx N|^2 + |ddy N|^2 of the mapped normal.
		vec3 dnx = dFdx(nm);
		vec3 dny = dFdy(nm);
		gloss = clamp(mix(nag.a, 0.0, ss), 0.0, 1.0);
		gloss = clamp(gloss * gloss_mult, 0.0, 1.0);
		gloss = siren_gloss_from_nds(gloss, dot(dnx, dnx) + dot(dny, dny));
		// INFERRED: the 0.65 multiply takes the colour map rgb.
		alb = web.rgb * 0.65 * albedo_mult * albedo_gain;
		front = 1.0;   // SURFACE_Init FrontScattering 1
		// MASK_FresnelStatic (row 6): Override emissive with
		// sat(Spline[0:1 Flat, 1:0 Smooth](|V.N_mapped|) - erosion), then x tint x 0.1.
		if (fresnel_on) {
			float rx = clamp(abs(dot(VIEW, nm)) / max(fresnel_end, 1e-3), 0.0, 1.0);
			// INFERRED: Hermite with slope 0 at 0 and the segment slope (-1) at 1.
			float sp = rx * rx * rx - 2.0 * rx * rx + 1.0;
			// INFERRED: Rec. 709 luminance weights.
			float lum = dot(vec3(nts.xy, rim_lum_z), vec3(0.2126, 0.7152, 0.0722));
			float er = clamp(-((lum - 0.5) * 2.0 * rim_erosion), 0.0, 1.0);
			emis = vec3(clamp(sp - er, 0.0, 1.0)) * rim_emis * rim_gain;
		}
		// DiffusiveRefraction (3.2).
		vec3 rd = siren_refract_tir(-VIEW, nm, 1.0 / ior);
		// SubsurfaceUV(uv, 0.026, FixNormalTBN, refr_dir) on the thickness uv (row 7).
		// INFERRED: the offset is added after ScaleMoveUV.
		vec2 tuv = UV * thick_tile + thick_move * clock;
		tuv += vec2(dot(tn, rd), dot(bn, rd)) * (0.026 / max(1e-7, -dot(ngeo, rd)));
		float thick = texture(tex_thick, tuv).r;
		float depth_f = 1.0 - thick;                      // "Depth from Thickness" [0:1 1:0]
		float rough = 1.0 - gloss;
		float diff_r = rough < 0.4748 ? rough / 0.4748 * 0.4869 : mix(0.4869, 1.0, (rough - 0.4748) / 0.5252);
		float diff_t = thick < 0.7172 ? mix(0.8235, 0.0, thick / 0.7172) : 0.0;
		float wo_fit_a = mix(2.0, 3.0, wo_core);
		float wo_fit_d = mix(0.2, 1.0, wo_core);
		float dd = siren_depth_dist(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX);
		if (dd < 0.0) discard;
		float sat0 = clamp(dd * 100.0 * wo_fit_d * 0.1 / v_mscale, 0.0, 1.0);
		float path = depth_f * sat0;
		vec3 coef = absorb.rgb * wo_fit_a;
		vec3 absorb_mul = exp(-coef * path);
		float blur_r = clamp((diff_r + diff_t) * sat0, 0.0, 1.0);
		// ReadDiffusedGBufferColor: 10 taps at ratio (i + 0.5) / 10, dispersion 0 puts every
		// tap at the end point, jittered by (hash33Stable(pixel, i) - 0.5) x |end - start| x blur,
		// weighted by HUEtoRGB(ratio x 0.8), point-sampled mip 0.
		float seg = depth_f * v_mscale * refract_dist * 0.01;
		vec3 dst = VERTEX + rd * seg;
		vec3 acc = vec3(0.0);
		vec3 wsum = vec3(0.0);
		for (int k = 0; k < 10; k++) {
			float fk = float(k);
			vec3 w = siren_hue((fk + 0.5) / 10.0 * 0.8);
			vec3 j = siren_hash33_stable(vec3(FRAGCOORD.xy, fk)) - 0.5;
			vec3 p = dst + j * seg * blur_r;
			vec2 d = siren_project(PROJECTION_MATRIX, p) - base;
			acc += siren_screen_pt(SCREEN_UV + vec2(d.x, d.y * ysg)) * w;
			wsum += w;
		}
		vec3 refr = acc / max(wsum, vec3(1e-4));
		// subsurface_light += (1 - ss) x refracted x absorb: added after lighting, unscaled,
		// so it goes to EMISSION (row 3).
		emis += (1.0 - ss) * refr * absorb_mul;
		// SubsurfaceColor = (1 - ss) x Intrinsic x (1 - exp(-2 a L)) / 2; translucency L / a.
		sub = (1.0 - ss) * intrinsic * (1.0 - exp(-2.0 * coef * path)) * 0.5;
		// INFERRED: scalar translucency from the mean absorption.
		trans = path / max(dot(coef, vec3(1.0 / 3.0)), 1e-4);
	} else if (material_mode == 1) {
		// FieldSplash (5.2): albedo.a = sat(s.x x density); TbnNormal = GradToNormalYFix(s.yz x H);
		// translucency (1 - s.x) x 100; spec 0.04.
		vec3 sph = siren_field_splash(tex_field, field_size, tex_addmask, addmask_size, uv,
				field_scale, field_move, clock, field_alpha_multi);
		a = clamp(sph.x * field_density, 0.0, 1.0);
		nm = siren_tbn(siren_grad_to_normal(sph.yz * field_height), tan_v, bin_v, ngeo);
		trans = (1.0 - sph.x) * 100.0;
		// Row 1: FXLit_Init base glossiness 0 (x TWEAK = 0); DielectricSpecGloss shells read NAG.w.
		gloss = use_nag ? clamp(texture(tex_nag, uv).a * gloss_mult, 0.0, 1.0) : 0.0;
		if (fresnel_on) {
			// MASK_FresnelStatic alpha, multiply, [0:1 Flat, 0.2857:0 Flat] over |N_mapped.V|.
			float fx = abs(dot(nm, VIEW));
			a *= 1.0 - smoothstep(0.0, max(fresnel_end, 1e-3), fx);
		}
		if (lifetime_alpha) a *= v_alpha;
		if (mask_height_on) {
			float hm = clamp((mask_height.x - v_local.y) / max(mask_height.y, 1e-3), 0.0, 1.0);
			a *= siren_smoothstep(mask_height_ss.x, mask_height_ss.y, hm);
		}
		alb = vec3(albedo_base) * albedo_mult * albedo_gain;
		float thick = textureLod(tex_thick, uv, thick_mip).r;
		float sdepth = depth_var * siren_smoothstep(thick_ss.x, thick_ss.y, thick);
		vec3 sem;
		vec3 ssub;
		siren_subsurface(uv, nm, VIEW, w2uv, vec4(scatter_col, scatter_op / depth_var),
				vec4(clarity_col, clarity_op / depth_var), sdepth, glow_col * step(1e-4, thick),
				chroma, 0.0, cloudiness, sem, ssub);
		emis = sem;
		sub = sub_from_ssr ? ssub : sss_color;
	} else if (material_mode == 2) {
		// Funnel (R2.9): DielectricSpecGlossBN, AddMask, SubsurfaceRefraction, soft edges.
		vec4 web = texture(tex_web, uv);
		vec4 nag = texture(tex_nag, uv);
		nm = siren_tbn(siren_nag_normal(nag.xy), tan_v, bin_v, ngeo);
		gloss = clamp(nag.a * gloss_mult, 0.0, 1.0);
		// AddMask_TexFinal: RotateUV(vertex uv, pi). INFERRED: pivot (0.5, 0.5).
		float m = clamp(texture(tex_mask, vec2(1.0) - UV).r, 0.0, 1.0);
		m = siren_smoothstep(mask_ss.x, mask_ss.y, m);
		a *= web.a * m;
		// AddAlbedoColToEmissive x RGBMult_Emissive_HDR; RGBMult_Albedo intensity {} = 0.
		emis = web.rgb * albedo_mult * albedo_gain;
		alb = vec3(0.0);
		float thick = textureLod(tex_thick, uv, thick_mip).r;
		float sdepth = depth_var * siren_smoothstep(thick_ss.x, thick_ss.y, thick);
		vec3 sem;
		vec3 ssub;
		siren_subsurface(uv, nm, VIEW, w2uv, vec4(scatter_col, scatter_op / depth_var),
				vec4(clarity_col, clarity_op / depth_var), sdepth, glow_col * step(1e-4, thick),
				chroma, 0.0, cloudiness, sem, ssub);
		emis += sem;
		sub = ssub;
		// SoftAlphaParticle: SS(0, 0)(DepthDistance / Distance) = linear; discard behind.
		float dd = siren_depth_dist(SCREEN_UV, VERTEX, INV_PROJECTION_MATRIX);
		if (dd < 0.0) discard;
		a *= clamp(dd / max(soft_dist, 1e-4), 0.0, 1.0);
		a = siren_fresnel_fade(a, ndv, fresnel_fade, fresnel_fade_k);
		a = clamp(siren_smoothstep(alpha_ss.x, alpha_ss.y, clamp(a, 0.0, 1.0)), 0.0, 1.0);
	} else if (material_mode == 3) {
		// UvWater droplet: gloss 0.98 (row 16), no specular colour, refracted background
		// (single point read).
		gloss = 0.98;
		f0 = 0.0;
		alb = vec3(0.1, 0.183, 0.243) * 0.2;
		vec3 rd = siren_refract_tir(-VIEW, ngeo, 1.0 / ior);
		vec2 off = (rd.xy + VIEW.xy) * 0.06 * pscale / max(frag_z, 0.3);
		emis = siren_screen_pt(SCREEN_UV + off) * vec3(0.1, 0.183, 0.243) * 3.0;
	} else {
		// water_impact column (R2.8).
		vec2 mud = (texture(tex_flow, UV * 0.5).rg - 0.5) * mix(0.6, 0.0, v_alpha);
		vec2 cuv = UV + mud;
		vec4 c = texture(tex_web, cuv);                       // cloud_noise07 albedo
		alb = c.rgb;
		a = c.a * v_alpha;                                    // AddVertexColourAlpha
		vec2 lm = (texture(tex_muddle2, UV * 1.4 + vec2(-0.1, -0.5) * clock).rg - 0.5) * 0.5;
		float l = texture(tex_luma, UV * vec2(3.0, 1.0) + vec2(0.1, 0.5) * clock + lm).r;
		a *= pow(max(l, 0.0), luma_power);
		vec4 nd = texture(tex_detail, cuv * vec2(4.0, 0.5));  // NormalDetail blacksand (4, 0.5)
		nm = siren_tbn(siren_nag_normal(nd.xy), tan_v, bin_v, ngeo);
		float hm = clamp((mask_height.x - v_local.y) / max(mask_height.y, 1e-3), 0.0, 1.0);
		a *= siren_smoothstep(mask_height_ss.x, mask_height_ss.y, hm);
		// SSS_FromAlbedo: sub 2 x (0.9023, 1, 0.9986) x albedo, front 0.4, translucency 2.
		sub = sss_color * alb;
		trans = 2.0;
		gloss = 1.0 - col_roughness;
		// RefractionAlpha (IOR 1.1): screen behind the refracted ray, medium over the travel.
		vec3 rd = siren_refract_tir(-VIEW, nm, 1.0 / ior);
		vec2 off = (rd.xy + VIEW.xy) * pscale * 0.3 / max(frag_z, 0.3);
		vec2 suv = clamp(SCREEN_UV + off, vec2(0.0), vec2(1.0));
		float travel_cm = max(siren_scene_depth(depth_tex, suv, INV_PROJECTION_MATRIX) - frag_z, 0.0) * 100.0;
		float mr = exp(-travel_cm * absorb.w);
		vec3 ray = siren_screen_pt(suv);
		refr_col = ray * mr + absorb.rgb * (1.0 - mr);
		refr_on = true;
		refr_fres = clamp(siren_fresnel(ndv, ior) * rim_gain, 0.0, 1.0);
	}
	if (fade_by_alpha) {
		// FadeAlpha_NoiseTex (R2.7): a = sat(a x (noise + 1) x vc.a). INFERRED: in modes 0 / 3
		// the incoming alpha already is vc.a, so it is taken as 1 to avoid squaring it.
		float nz = texture(tex_mask, UV * fade_tile).r;
		float a_pre = (material_mode == 0 || material_mode == 3) ? 1.0 : a;
		a = clamp(a_pre * (nz + 1.0) * v_alpha, 0.0, 1.0);
	}
	if (fade_noise > 0.0) {
		// orb_fadeout. INFERRED: vc.a = 1 - fade_noise.
		float vca = 1.0 - fade_noise;
		// DarkenTex_ByAlpha (R2.6): albedo *= clamp(pow(Intensity x vc.a, 2), 0, 1).
		alb *= clamp(pow(darken * vca, 2.0), 0.0, 1.0);
		// FadeAlpha_NoiseTex (R2.7).
		float nz = texture(tex_mask, UV * fade_tile).r;
		a = clamp(a * (nz + 1.0) * vca, 0.0, 1.0);
	}
	if (fade_bias_on) {
		// AlphaFade_Bias: SmoothStep(saturate(fit(vertex a, 0..1 -> range)), threshold)(a)
		float cbias = clamp(mix(fade_bias_range.x, fade_bias_range.y, v_alpha), 0.0, 1.0);
		a = siren_smoothstep(cbias, fade_bias_steep, clamp(a, 0.0, 1.0));
	}
	if (refr_on) {
		// RefractionAlpha replaces the lit colour: lerp(refracted, specular, fresnel);
		// the refracted part goes to emission and the diffuse is dropped.
		emis += refr_col * (1.0 - refr_fres);
		alb = vec3(0.0);
		sub = vec3(0.0);
	}
	v_lalb = alb;
	v_lsub = sub;
	v_lpar = vec4(front, trans, f0, 0.0);
	ALBEDO = alb + sub;
	NORMAL = nm;
	ROUGHNESS = 1.0 - clamp(gloss, 0.0, 1.0);
	SPECULAR = sqrt(f0 / 0.16);   // Godot F0 = 0.16 x SPECULAR^2 (env specular)
	METALLIC = 0.0;
	EMISSION = emis;
	ALPHA = clamp(a, 0.0, 1.0);
#ifdef SIREN_SCISSOR
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
#endif
}

// PoE ComputeDiffuse + GGXSpecular (section 6). I = LIGHT_COLOR / PI.
void light() {
	vec3 li = LIGHT_COLOR * ATTENUATION / PI;
	float nl = dot(NORMAL, LIGHT);
	float nlc = clamp(nl, 0.0, 1.0);
	float front = v_lpar.x;
	float tr = v_lpar.y;
	vec3 tot = v_lalb + v_lsub;
	vec3 dif = v_lalb * nlc + v_lsub * mix(clamp(1.0 - nl, 0.0, 1.0), 1.0, front)
			* clamp((nl + tr) / (1.0 + tr), 0.0, 1.0);
	// Godot multiplies DIFFUSE_LIGHT by ALBEDO (= tot) afterwards.
	DIFFUSE_LIGHT += li * dif / max(tot, vec3(1e-5));
	float f0 = v_lpar.z;
	if (f0 > 0.0 && nlc > 0.0) {
		vec3 h = normalize(VIEW + LIGHT);
		float nh = clamp(dot(NORMAL, h), 0.0, 1.0);
		float nv = clamp(dot(NORMAL, VIEW), 1e-4, 1.0);
		float vh = clamp(dot(VIEW, h), 0.0, 1.0);
		float al = max(ROUGHNESS * ROUGHNESS, 2e-3);
		float a2 = al * al;
		float dd = (a2 - 1.0) * nh * nh + 1.0;
		float dterm = a2 / (dd * dd);   // GGX D without 1/PI
		float k = al * 0.5;
		float g = 1.0 / ((nv * (1.0 - k) + k) * (nlc * (1.0 - k) + k));
		float f = f0 + (1.0 - f0) * siren_fresnel_factor(vh);
		SPECULAR_LIGHT += li * (dterm * f * g * nlc * 0.25) * SPECULAR_AMOUNT;
	}
}
