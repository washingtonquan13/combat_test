// Batch texturing_02: 15 PoE2 texturing graphs ported to one function each.
// Include after poe_nodes.gdshaderinc. All graphs are unverified.
// Matrix convention: every mat3/mat4 handed to these functions behaves like the PoE
// (HLSL row-vector) matrix, i.e. GLSL `v * M` equals HLSL `mul(v, M)`.
#ifndef POEG_TEXTURING_02_INC
#define POEG_TEXTURING_02_INC

// ---- Local nodes (not in poe_nodes) ----
#ifndef POE_NODE_POWER
#define POE_NODE_POWER
float poe_power(float b, float e) { return pow(max(abs(b), 1e-7), e); }
#endif
#ifndef POE_NODE_DIVIDE
#define POE_NODE_DIVIDE
float poe_divide(float a, float b) { return abs(b) > 0.0 ? a / b : 0.0; }
#endif
// SelectChannel: index 0..3 -> x,y,z,w, anything else 0.
#ifndef POE_NODE_SELECTCHANNEL
#define POE_NODE_SELECTCHANNEL
float poe_selectchannel(vec4 v, int i) {
	return i == 0 ? v.x : (i == 1 ? v.y : (i == 2 ? v.z : (i == 3 ? v.w : 0.0)));
}
#endif
// PoE RampNorm(value, center).
#ifndef POE_NODE_RAMPNORM
#define POE_NODE_RAMPNORM
float poe_rampnorm(float v, float center) {
	float eps = 1e-3;
	center = clamp(center, eps, 1.0 - eps);
	bool mirror = center < 0.5;
	float mv = mirror ? v : 1.0 - v;
	float mc = mirror ? center : 1.0 - center;
	float ramp = mv / max(1e-5, (2.0 * mc) * (2.0 * mc) * (1.0 - mv) + mv);
	return mirror ? ramp : 1.0 - ramp;
}
#endif
// PoE norm fields: vec3(height, d/du, d/dv).
#ifndef POE_NODE_FIELDOPS
#define POE_NODE_FIELDOPS
vec3 poe_fieldmul(vec3 a, vec3 b) { return vec3(a.x * b.x, a.x * b.yz + b.x * a.yz); }
vec3 poe_fieldsqrt(vec3 v) {
	float s = sqrt(max(v.x, 0.0));
	return vec3(s, v.yz / (2.0 * s + 1e-5));
}
vec3 poe_fieldinverse(vec3 v) {
	float inv = 1.0 / v.x;
	return vec3(inv, -inv * inv * v.yz);
}
vec3 poe_fieldmax(vec3 a, vec3 b) { return a.x > b.x ? a : b; }
vec3 poe_fieldmin(vec3 a, vec3 b) { return a.x < b.x ? a : b; }
// FieldDissolve(value, alpha) from field_ops.
vec3 poe_fielddissolve(vec3 value, vec3 alpha) {
	float eps = 1e-2;
	vec3 steepness = alpha.x > eps ? poe_fieldinverse(alpha) : vec3(1.0 / eps, 0.0, 0.0);
	vec3 res = poe_fieldmul(poe_fieldmin(vec3(0.0), value - vec3(1.0, 0.0, 0.0)), steepness) + vec3(1.0, 0.0, 0.0);
	res -= poe_fieldmax(vec3(0.0), vec3(eps, 0.0, 0.0) - alpha) / eps * 2.0;
	return res.x < 0.0 ? vec3(-1e-5, 0.0, 0.0) : res;
}
// FieldLinearToSpherical.
vec3 poe_fieldlineartospherical(vec3 lf) {
	lf.yz /= length(lf.yz) + 1e-5;
	vec3 cd = vec3(1.0, 0.0, 0.0) - lf;
	vec3 sq = vec3(1.0, 0.0, 0.0) - poe_fieldmul(cd, cd);
	return poe_fieldsqrt(sq);
}
// GradToNormalYFix.
vec3 poe_gradtonormalyfix(vec2 grad) { return normalize(vec3(-grad, 1.0)) * vec3(1.0, -1.0, 1.0); }
// FieldToTbnNormalYFix: returns tbn_normal, height in `height`.
vec3 poe_fieldtotbnnormalyfix(vec3 value, float height_mult, out float height) {
	height = value.x;
	return poe_gradtonormalyfix(value.yz * height_mult);
}
#endif
// SampleInputTriplanar (weights from the squared, normalised world normal).
#ifndef POE_NODE_SAMPLEINPUTTRIPLANAR
#define POE_NODE_SAMPLEINPUTTRIPLANAR
vec4 poe_sampleinputtriplanar(sampler2D tex, vec3 uv, vec3 world_normal) {
	world_normal /= max(1e-5, length(world_normal));
	vec3 w = world_normal * world_normal;
	w /= max(1e-5, w.x + w.y + w.z);
	return texture(tex, uv.yz) * w.x + texture(tex, uv.xz) * w.y + texture(tex, uv.xy) * w.z;
}
#endif
// Shared tail of the five pxl_mask_* graphs. Current value of the "Channel to Affect"
// (0 Albedo, 1 Alpha, 2 Emissive, 3 Subsurface, 4 Specular; else 0).
#ifndef POE_NODE_PXLMASK
#define POE_NODE_PXLMASK
vec3 poe_pxlmask_cur(int ch, vec4 albedo, vec3 emissive, vec3 subsurface, vec3 specular) {
	vec3 c = vec3(0.0);
	if (ch == 0) c = albedo.rgb;
	if (ch == 1) c = vec3(albedo.a);
	if (ch == 2) c = emissive;
	if (ch == 3) c = subsurface;
	if (ch == 4) c = specular;
	return c;
}
// "Operation on Channel": a = current value, m = mask scalar, s = Operations Scalar.
// 0 Add, 1 Subtract, 2 Multiply, 3 Override, 4 Max, 5 Min, 6 Erosion, 7 Threshold,
// 8 Color Saturation, 9 Color Hue; anything else 0 (the PoE select chain starts at Zero).
vec3 poe_pxlmask_op(int op, vec3 a, float m, float s) {
	vec3 r = vec3(0.0);
	if (op == 0) r = a + m;
	if (op == 1) r = clamp(a - m, vec3(0.0), vec3(1.0));
	if (op == 2) r = a * m;
	if (op == 3) r = vec3(m);
	if (op == 4) r = max(a, vec3(m));
	if (op == 5) r = min(a, vec3(m));
	if (op == 6) r = mix(a * m, clamp(a - (1.0 - m), vec3(0.0), vec3(1.0)), clamp(s, 0.0, 1.0));
	if (op == 7) {
		float st = clamp(s, 0.0, 1.0);
		r = vec3(poe_ss(m, st, a.x), poe_ss(m, st, a.y), poe_ss(m, st, a.z));
	}
	if (op == 8) r = mix(a, poe_remap_hue(a, 0.0, s, 0.5), m);
	if (op == 9) r = mix(a, poe_remap_hue(a, 360.0 * s, 0.5, 0.5), m);
	return r;
}
#endif

// ======================================================================
// @graph general/emissive_mult_bytimelinefloat_tex.fxgraph
// @stage Texturing
// @slot inout emissive EmissiveColor
// @engine timeline_float TimelineFloat
// @param invert_timeline_float bool false "Invert Timeline Float"
// @status unverified
void poeg_emissive_mult_bytimelinefloat_tex(inout vec3 emissive, float timeline_float, bool invert_timeline_float) {
	emissive = emissive * (invert_timeline_float ? 1.0 - timeline_float : timeline_float);
}

// @graph general/emissive_smoothstep.fxgraph
// @stage Texturing
// @slot inout emissive EmissiveColor
// @param emissive_curve vec2 0,0 "Emissive Curve (Center & Steepness)"
// @status unverified
void poeg_emissive_smoothstep(inout vec3 emissive, vec2 emissive_curve) {
	emissive = vec3(poe_ss(emissive_curve.x, emissive_curve.y, emissive.x),
			poe_ss(emissive_curve.x, emissive_curve.y, emissive.y),
			poe_ss(emissive_curve.x, emissive_curve.y, emissive.z));
}

// @graph general/fadealpha_noisetex_texfinal.fxgraph
// @stage Texturing_Final
// @slot in uv UV
// @slot inout albedo AlbedoColor
// @engine time Time
// @engine vtx_color VertexColor
// @texture fadealpha_noise_tex filter_linear_mipmap,repeat_enable "FadeAlpha_Noise_Tex"
// @param scaleuv_noisetex vec2 1,1 "ScaleUV_NoiseTex"
// @param moveuv_noisetex vec2 0,0 "MoveUV_NoiseTex"
// @status unverified
void poeg_fadealpha_noisetex_texfinal(vec2 uv, inout vec4 albedo, float time, vec4 vtx_color,
		sampler2D fadealpha_noise_tex, vec2 scaleuv_noisetex, vec2 moveuv_noisetex) {
	vec2 nuv = uv * scaleuv_noisetex + time * moveuv_noisetex;
	float n = texture(fadealpha_noise_tex, nuv).x;
	albedo.a = clamp(albedo.a * ((n + 1.0) * vtx_color.w), 0.0, 1.0);
}

// @graph general/fadealphafromvertalpha_texfinal.fxgraph
// @stage VertexInit Texturing_Final
// @slot in world_pos WorldPosition
// @slot inout albedo AlbedoColor
// @engine vtx_color VertexColor
// @param noise_tiling float 1.0 "1.Noise_Tiling"
// @param steepness float 0.5 "2.Steepness"
// @status unverified
void poeg_fadealphafromvertalpha_texfinal(vec3 world_pos, inout vec4 albedo, vec4 vtx_color, float noise_tiling, float steepness) {
	// PoE: SmoothStep(center = Noise31(world_pos * tiling), steepness, in_value = vertex alpha)
	float f = poe_ss(poe_vn(world_pos * noise_tiling), steepness, vtx_color.w);
	albedo.a = albedo.a * clamp(f, 0.0, 1.0);
}

// @graph general/fadebytimelinefloat_tex.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @engine timeline_float TimelineFloat
// @param invert bool false "Invert"
// @status unverified
void poeg_fadebytimelinefloat_tex(inout vec4 albedo, float timeline_float, bool invert) {
	float t = clamp(invert ? 1.0 - timeline_float : timeline_float, 0.0, 1.0);
	albedo.a = clamp(t * albedo.a, 0.0, 1.0);
}

// ======================================================================
// Liquid fields. One FieldGroup = 3 evaluations of the inner graph at uv, uv+eps*(1,0), uv+eps*(0,1);
// out_field = (h0, (h1-h0)/eps, (h2-h0)/eps). The group's screenspace TBN / world_to_uv_height /
// sample_world_pos parts only feed world_height, which is unconnected here, so they are inert.
float poeg_field_liquid_init_h(vec2 sample_uv, vec3 hash01, vec3 hash02, float time_scrolling, sampler2D tex,
		vec2 base_density, float field_ramp, vec2 uv_tile_randomness, vec2 liquid_texture_uv, vec2 liquid_texture_uv_scroll) {
	float tile = mix(uv_tile_randomness.x, uv_tile_randomness.y, hash01.z);
	vec2 m0 = sample_uv * tile * liquid_texture_uv;
	vec2 a1 = m0 + liquid_texture_uv_scroll * time_scrolling;
	vec2 rnd = (hash02.xz - 0.5) * 2.0;
	vec2 tuv = a1 + rnd;
	float dens = poe_power(mix(base_density.x, base_density.y, hash01.x), 0.2); // PoE: Power exp 0.2
	float lerped = mix(1.0, 0.5, dens);
	float value = texture(tex, tuv).x - lerped;
	return poe_rampnorm(value, field_ramp);
}
// @graph general/fields/liquid/field_liquid_init.fxgraph
// @stage VertexInit UVSetup Texturing Texturing_Init
// @slot in vtx_color VertexColor
// @slot in world_pos WorldPosition
// @slot in uv UV
// @slot in tbn_basis TbnBasis
// @slot inout albedo AlbedoColor
// @slot out glossiness Glossiness
// @slot out specular_color SpecularColor
// @slot out subsurface SubsurfaceColor
// @slot out translucency SubsurfaceTranslucency3
// @slot out front_scattering SubsurfaceFrontScattering
// @slot inout pixel_tmp_norm_field1 PixelTmpNormField1
// @slot out tbn_normal TbnNormal
// @slot inout pixel_tmp1 PixelTmp1
// @engine time Time
// @engine random_seed RandomSeed
// @engine graph_id_hash GraphIDHash
// @engine synced_random_seed SyncedRandomSeed
// @param field_epsilon float 9.999999747378752e-05 "Field Epsilon"
// @param uv_scrolling_time_function int{Time,Vertex Color W,Vertex Color X,Vertex Color Y,Vertex Color Z} Time "UV Scrolling Time Function"
// @param alpha_adjustment curve 0,0,1,1;1,1,1,1 "Alpha Adjustment"
// @param output_field_height float 1.0 "Output Field Height"
// @param base_density vec2 1.5,1.5 "Base Density"
// @texture liquid_fields_texture filter_linear_mipmap,repeat_enable "Liquid Fields Texture"
// @param field_ramp float 0.5 "Field Ramp"
// @param uv_tile_randomness vec2 2,2 "UV Tile Randomness"
// @param liquid_texture_uv vec2 1,1 "Liquid Texture UV"
// @param liquid_texture_uv_scroll vec2 0,0 "Liquid Texture UV Scroll"
// @status unverified
void poeg_field_liquid_init(vec4 vtx_color, vec3 world_pos, vec2 uv, mat3 tbn_basis, inout vec4 albedo,
		out float glossiness, out vec3 specular_color, out vec3 subsurface, out vec3 translucency, out float front_scattering,
		inout vec3 pixel_tmp_norm_field1, out vec3 tbn_normal, inout vec4 pixel_tmp1,
		float time, float random_seed, float graph_id_hash, float synced_random_seed,
		float field_epsilon, int uv_scrolling_time_function, sampler2D alpha_adjustment, float output_field_height,
		vec2 base_density, sampler2D liquid_fields_texture, float field_ramp, vec2 uv_tile_randomness,
		vec2 liquid_texture_uv, vec2 liquid_texture_uv_scroll) {
	// ---- Texturing_Init
	albedo = vec4(0.0, 0.0, 0.0, albedo.a);
	glossiness = 0.0;
	specular_color = vec3(0.04); // PoE: ConstantFloat 0.04
	subsurface = vec3(0.0);
	translucency = vec3(0.0);
	front_scattering = 0.0;
	vec3 hash01 = poe_hs(vec3(random_seed, graph_id_hash, synced_random_seed));
	vec3 hash02 = poe_hs(vec3(graph_id_hash, synced_random_seed, random_seed));
	vec3 hash03 = poe_hs(vec3(synced_random_seed, random_seed, graph_id_hash)); // PoE: in_Hash03, unused inside the group
	float tscroll = time;
	if (uv_scrolling_time_function == 1) tscroll = vtx_color.w;
	if (uv_scrolling_time_function == 2) tscroll = vtx_color.x;
	if (uv_scrolling_time_function == 3) tscroll = vtx_color.y;
	if (uv_scrolling_time_function == 4) tscroll = vtx_color.z;
	float inv_eps = 1.0 / max(1e-7, field_epsilon);
	float h0 = poeg_field_liquid_init_h(uv, hash01, hash02, tscroll, liquid_fields_texture, base_density, field_ramp, uv_tile_randomness, liquid_texture_uv, liquid_texture_uv_scroll);
	float h1 = poeg_field_liquid_init_h(uv + vec2(1.0, 0.0) * field_epsilon, hash01, hash02, tscroll, liquid_fields_texture, base_density, field_ramp, uv_tile_randomness, liquid_texture_uv, liquid_texture_uv_scroll);
	float h2 = poeg_field_liquid_init_h(uv + vec2(0.0, 1.0) * field_epsilon, hash01, hash02, tscroll, liquid_fields_texture, base_density, field_ramp, uv_tile_randomness, liquid_texture_uv, liquid_texture_uv_scroll);
	pixel_tmp_norm_field1 = vec3(h0, vec2(h1 - h0, h2 - h0) * inv_eps);
	// ---- Texturing
	vec3 sphere = poe_fieldlineartospherical(pixel_tmp_norm_field1);
	float height;
	tbn_normal = poe_fieldtotbnnormalyfix(sphere, output_field_height, height);
	albedo.a = albedo.a * poe_curvetex(alpha_adjustment, height);
	pixel_tmp1 = vec4(height, pixel_tmp1.yzw);
}

float poeg_field_uvsmask_h(vec2 sample_uv, vec3 model_normals, float in_time, sampler2D uvs_mask_shape, vec2 material_normals_influence,
		int mask_type, vec2 offset_adjustment, vec2 scale_adjustment, bool mask_boundaries, float animation_mask_steepness, bool read_animation) {
	float nn = dot(model_normals, model_normals);
	// PoE: Lerp#1 alpha is unconnected -> 0, so this is material_normals_influence.x
	vec2 m2 = vec2(nn) * mix(material_normals_influence.x, material_normals_influence.y, 0.0);
	vec2 a3 = sample_uv + m2;
	float s0 = mask_type == 1 ? a3.y : a3.x;
	vec2 a2 = (sample_uv - 0.5) * 2.0 + m2;
	vec2 a4 = a2 + offset_adjustment;
	vec2 m3 = a4 * scale_adjustment;
	float len = length(vec3(m3, 0.0));
	float s1 = mask_type == 2 ? len : s0;
	float s21 = clamp(s1, 0.0, 1.0);
	float shape = clamp(poe_curvetex(uvs_mask_shape, s21), 0.0, 1.0);
	float ss = poe_ss(shape, animation_mask_steepness, in_time);
	float mul0 = ss * (1.0 - shape);
	float s2 = mask_boundaries ? mul0 : ss;
	return read_animation ? s2 : 1.0 - shape;
}
// @graph general/fields/liquid/field_uvsmask.fxgraph
// @stage VertexInit UVSetup VertexOutput Texturing_Init
// @slot in vtx_uv VertexUV
// @slot in vtx_uv_out VertexUV
// @slot in vtx_uv2 VertexUV2
// @slot in uv UV
// @slot in world_pos WorldPosition
// @slot in tbn_basis TbnBasis
// @slot in pixel_tmp5 PixelTmp5
// @slot in tbn_normal TbnNormal
// @slot inout pixel_tmp_norm_field1 PixelTmpNormField1
// @param uv_selection int{Default,Vertex UVs,Pixel UVs,Vertex UV2} Default "UV Selection"
// @param animation_time_curve_control curve 0,1,0,0;1,1,0,0 "Animation Time Curve Control"
// @param uvs_mask_shape curve 0,0,1,1;1,1,1,1 "UVs Mask Shape"
// @param material_normals_influence vec2 0,0 "Material Normals Influence"
// @param mask_type int{U Coordinate,V Coordinate,Radial} U Coordinate "Mask Type"
// @param offset_adjustment vec2 0,0 "Offset Adjustment"
// @param scale_adjustment vec2 1,1 "Scale Adjustment"
// @param mask_boundaries bool false "Mask Boundaries"
// @param animation_mask_steepness float 0.55 "Animation Mask Steepness"
// @param read_animation bool false "Read Animation"
// @status unverified
void poeg_field_uvsmask(vec2 vtx_uv, vec2 vtx_uv_out, vec2 vtx_uv2, vec2 uv, vec3 world_pos, mat3 tbn_basis, vec4 pixel_tmp5,
		vec3 tbn_normal, inout vec3 pixel_tmp_norm_field1,
		int uv_selection, sampler2D animation_time_curve_control, sampler2D uvs_mask_shape, vec2 material_normals_influence,
		int mask_type, vec2 offset_adjustment, vec2 scale_adjustment, bool mask_boundaries, float animation_mask_steepness, bool read_animation) {
	vec2 uv_sel = vec2(0.0);
	if (uv_selection == 0) uv_sel = vtx_uv_out;
	if (uv_selection == 1) uv_sel = vtx_uv;
	if (uv_selection == 2) uv_sel = uv;
	if (uv_selection == 3) uv_sel = vtx_uv2;
	float eps = 1e-4; // PoE: Epsilon node
	float inv_eps = 1.0 / max(1e-7, eps);
	float in_time = poe_curvetex(animation_time_curve_control, pixel_tmp5.w);
	float h0 = poeg_field_uvsmask_h(uv_sel, tbn_normal, in_time, uvs_mask_shape, material_normals_influence, mask_type, offset_adjustment, scale_adjustment, mask_boundaries, animation_mask_steepness, read_animation);
	float h1 = poeg_field_uvsmask_h(uv_sel + vec2(1.0, 0.0) * eps, tbn_normal, in_time, uvs_mask_shape, material_normals_influence, mask_type, offset_adjustment, scale_adjustment, mask_boundaries, animation_mask_steepness, read_animation);
	float h2 = poeg_field_uvsmask_h(uv_sel + vec2(0.0, 1.0) * eps, tbn_normal, in_time, uvs_mask_shape, material_normals_influence, mask_type, offset_adjustment, scale_adjustment, mask_boundaries, animation_mask_steepness, read_animation);
	vec3 group_field = vec3(h0, vec2(h1 - h0, h2 - h0) * inv_eps);
	pixel_tmp_norm_field1 = poe_fielddissolve(pixel_tmp_norm_field1, group_field);
}

// @graph general/fields/liquid/material/material_bloodtypes.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @slot out glossiness Glossiness
// @slot out specular_color SpecularColor
// @slot in pixel_tmp1 PixelTmp1
// @slot out subsurface SubsurfaceColor
// @slot out translucency SubsurfaceTranslucency3
// @slot out front_scattering SubsurfaceFrontScattering
// @engine blood_colour BloodColour
// @param translucency_amount float 5.0 "Translucency"
// @status unverified
void poeg_material_bloodtypes(inout vec4 albedo, out float glossiness, out vec3 specular_color, vec4 pixel_tmp1,
		out vec3 subsurface, out vec3 translucency, out float front_scattering, vec3 blood_colour, float translucency_amount) {
	albedo = vec4(0.0, 0.0, 0.0, albedo.a);
	glossiness = 1.0;
	specular_color = vec3(0.04); // PoE: ConstantFloat 0.04
	vec3 blood = (blood_colour.r > 0.0 || blood_colour.g > 0.0 || blood_colour.b > 0.0)
			? blood_colour : vec3(0.028991185128688812, 0.0, 0.0); // PoE: BloodColour default_rgb
	subsurface = clamp(1.0 - pixel_tmp1.x + 0.2, 0.0, 1.0) * blood;
	translucency = vec3(1.0) * translucency_amount;
	front_scattering = 1.0;
}

// @graph general/fields/liquid/material/material_custommaterial.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @slot in pixel_tmp1 PixelTmp1
// @slot out glossiness Glossiness
// @slot out specular_color SpecularColor
// @slot out subsurface SubsurfaceColor
// @slot out translucency SubsurfaceTranslucency3
// @param albedo_remap curve 0,0,0,0;1,0,0,0 "Albedo Remap"
// @param albedo_color color3 1,1,1 "Albedo Color"
// @param material_type bool false "Material Type"
// @param glossiness_value float 1.0 "Glossiness"
// @param specular_color_value color3 1,1,1 "Specular Color"
// @param subsurface_remap curve 0,0,0,0;1,0,0,0 "Subsurface Remap"
// @param subsurface_color color3 1,1,1 "Subsurface Color"
// @param subsurface_translucency_rgb color3 1,1,1 "Subsurface Translucency RGB"
// @param translucency_intensity float 0.0 "Translucency Intensity"
// @status unverified
void poeg_material_custommaterial(inout vec4 albedo, vec4 pixel_tmp1, out float glossiness, out vec3 specular_color,
		out vec3 subsurface, out vec3 translucency,
		sampler2D albedo_remap, vec3 albedo_color, bool material_type, float glossiness_value, vec3 specular_color_value,
		sampler2D subsurface_remap, vec3 subsurface_color, vec3 subsurface_translucency_rgb, float translucency_intensity) {
	// material_type: false Dielectric, true Metallic
	float h = pixel_tmp1.x;
	albedo = vec4(material_type ? vec3(0.0) : poe_curvetex(albedo_remap, h) * albedo_color, albedo.a);
	glossiness = glossiness_value;
	specular_color = (material_type ? 1.0 : 0.04) * specular_color_value;
	float sub = poe_curvetex(subsurface_remap, h);
	subsurface = material_type ? vec3(0.0) : sub * subsurface_color;
	translucency = material_type ? vec3(0.0) : (subsurface_translucency_rgb * sub) * translucency_intensity;
}

// @graph general/fields/liquid/material/material_glossiness.fxgraph
// @stage Texturing
// @slot out glossiness Glossiness
// @param base_glossiness float 1.0 "Base Glossiness"
// @status unverified
void poeg_material_glossiness(out float glossiness, float base_glossiness) {
	glossiness = base_glossiness;
}

// ======================================================================
// pxl_mask_* family. Engine inputs whose node code is not in the .ffx files (dynamic engine values):
//   AttachedBindTransform (mat4), ObjectTransform (mat4), ActorVisualSizeInformation (x = height offset, y = size scale).
// @graph general/effectspacks/local/pxl_mask_sphere.fxgraph
// @stage VertexInit PixelInit UVSetup Texturing
// @slot in vtx_pos VertexPosition
// @slot in pixel_tmp1 PixelTmp1
// @slot in pixel_tmp2 PixelTmp2
// @slot in pixel_tmp3 PixelTmp3
// @slot in pixel_tmp4 PixelTmp4
// @slot in pixel_tmp5_init PixelTmp5
// @slot inout pixel_tmp5 PixelTmp5
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular_color SpecularColor
// @slot in tbn_normal TbnNormal
// @engine synced_random_seed SyncedRandomSeed
// @engine attached_bind_transform AttachedBindTransform
// @engine actor_visual_size ActorVisualSizeInformation
// @param muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param sphere_mask_shape curve 0,1,-1,-1;1,0,-1,-1 "Sphere Mask Shape"
// @param muddle_edges_preservation vec2 0,0 "Muddle Edges Preservation"
// @param muddle_intensity vec2 0,0 "Muddle Intensity"
// @param object_reference bool false "Object Reference"
// @param gameplay_override int{Temporary 01,Temporary 02,Temporary 03,Temporary 04,None} None "Gameplay Override"
// @param mask_position_offset vec3 0,0,0 "Mask Position Offset"
// @param actorheight_offsets_mask_position bool false "ActorHeight offsets Mask Position"
// @param mask_dimensions vec3 1,1,1 "Mask Dimensions"
// @param effectssize_affects_mask_radius bool false "EffectsSize affects Mask Radius"
// @param sphere_mask_radius float 100.0 "Sphere Mask Radius"
// @param material_normals_influence vec2 0,0 "Material Normals Influence"
// @param sphere_mask_ramp float 1.0 "Sphere Mask Ramp"
// @param animation_time_control_curve curve 0,0,1,1;1,1,1,1 "Animation Time Control Curve"
// @param animation_method bool false "Animation Method"
// @param read_animation bool false "Read Animation"
// @param steepness_for_animation float 0.55 "Steepness for Animation"
// @param mask_boundaries bool true "Mask Boundaries"
// @param mask_values bool false "Mask Values"
// @param operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation on Channel"
// @param operations_scalar float 0.0 "Operations Scalar"
// @status unverified-partial
// TODO(port): AttachedBindTransform / ActorVisualSizeInformation have no node code in the .ffx files (dynamic engine values); the matrix is used as mul(v, M) and size.x = height offset, size.y = size scale as read from the graph wiring.
void poeg_pxl_mask_sphere_local(vec4 vtx_pos, vec4 pixel_tmp1, vec4 pixel_tmp2, vec4 pixel_tmp3, vec4 pixel_tmp4,
		vec4 pixel_tmp5_init, inout vec4 pixel_tmp5, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface,
		inout vec3 specular_color, vec3 tbn_normal, float synced_random_seed, mat4 attached_bind_transform, vec3 actor_visual_size,
		int muddle_data, int channel_to_affect, sampler2D sphere_mask_shape, vec2 muddle_edges_preservation, vec2 muddle_intensity,
		bool object_reference, int gameplay_override, vec3 mask_position_offset, bool actorheight_offsets_mask_position,
		vec3 mask_dimensions, bool effectssize_affects_mask_radius, float sphere_mask_radius, vec2 material_normals_influence,
		float sphere_mask_ramp, sampler2D animation_time_control_curve, bool animation_method, bool read_animation,
		float steepness_for_animation, bool mask_boundaries, bool mask_values, int operation_on_channel, float operations_scalar) {
	// ---- UVSetup: PixelTmp5 (w and z pass through, xy optionally from the PixelInit value)
	float tmp5_w = pixel_tmp5.w;
	vec2 tmp5_xy = muddle_data == 1 ? pixel_tmp5_init.xy : pixel_tmp5.xy;
	pixel_tmp5 = vec4(tmp5_xy, pixel_tmp5.z, pixel_tmp5.w);
	// ---- Texturing
	vec3 cur = poe_pxlmask_cur(channel_to_affect, albedo, emissive, subsurface, specular_color);
	vec2 mdl = muddle_data == 1 ? pixel_tmp5_init.xy : vec2(0.0);
	vec2 l0 = mix((mdl - 0.5) * 2.0, mdl, muddle_edges_preservation.x);
	vec2 l1 = mix(l0, mdl - 1.0, muddle_edges_preservation.y);
	vec3 h0 = poe_hs(vec3(poe_nid(0.0), poe_nid(1.0), synced_random_seed)); // PoE: NodeIDHash#0, #1
	float mud = max(l1.x, l1.y) * mix(muddle_intensity.x, muddle_intensity.y, h0.z);
	vec3 p_parent = (vtx_pos * attached_bind_transform).xyz;
	vec3 p = object_reference ? vtx_pos.xyz : p_parent;
	vec3 gsel = vec3(0.0);
	if (gameplay_override == 0) gsel = pixel_tmp1.xyz;
	if (gameplay_override == 1) gsel = pixel_tmp2.xyz;
	if (gameplay_override == 2) gsel = pixel_tmp3.xyz;
	if (gameplay_override == 3) gsel = pixel_tmp4.xyz;
	vec3 off = mask_position_offset + vec3(0.0, 0.0, actorheight_offsets_mask_position ? -actor_visual_size.x : 0.0);
	vec3 m2 = (p - (gsel + off)) * mask_dimensions;
	vec3 dv = vec3(poe_divide(m2.x, actor_visual_size.y), poe_divide(m2.y, actor_visual_size.y), poe_divide(m2.z, actor_visual_size.y));
	vec3 chosen = actor_visual_size.y > 0.0 ? (effectssize_affects_mask_radius ? dv : m2) : m2;
	float dvd = poe_divide(length(chosen), max(sphere_mask_radius, 1e-4)); // PoE: Epsilon 1e-4
	float lum = poe_luma(tbn_normal);
	float nrm = mix(material_normals_influence.x, material_normals_influence.y, h0.y) * ((lum - 0.5) * 2.0);
	float pw = poe_power(dvd + nrm, sphere_mask_ramp);
	float add4 = mud + pw;
	float tA = poe_curvetex(animation_time_control_curve, tmp5_w);
	float add5 = poe_fit(tA, 0.0, 1.0, 1.0, -1.0) + add4;
	float sel10 = animation_method ? add5 : add4;
	float t11 = read_animation ? sel10 : add4;
	float s3 = poe_curvetex(sphere_mask_shape, t11);
	float ss = poe_ss(1.0 - s3, steepness_for_animation, tA);
	float mul4 = ss * s3;
	float s6 = mask_boundaries ? ss : mul4;
	float s9 = animation_method ? s3 : s6;
	float s8 = read_animation ? s9 : s3;
	float mask = mask_values ? max(s8, 0.0) : clamp(s8, 0.0, 1.0);
	vec3 res = poe_pxlmask_op(operation_on_channel, cur, mask, operations_scalar);
	float a_out = channel_to_affect == 1 ? res.x : albedo.a;
	if (channel_to_affect == 0) albedo.rgb = res;
	albedo.a = clamp(a_out, 0.0, 1.0);
	if (channel_to_affect == 2) emissive = res;
	if (channel_to_affect == 3) subsurface = res;
	if (channel_to_affect == 4) specular_color = res;
}

// @graph general/effectspacks/world/pxl_mask_sphere.fxgraph
// @stage PixelInit UVSetup Texturing
// @slot in world_pos WorldPosition
// @slot in pixel_tmp1 PixelTmp1
// @slot in pixel_tmp2 PixelTmp2
// @slot in pixel_tmp3 PixelTmp3
// @slot in pixel_tmp4 PixelTmp4
// @slot in pixel_tmp5_init PixelTmp5
// @slot inout pixel_tmp5 PixelTmp5
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular_color SpecularColor
// @slot in tbn_normal TbnNormal
// @engine synced_random_seed SyncedRandomSeed
// @engine object_transform ObjectTransform
// @engine actor_visual_size ActorVisualSizeInformation
// @param muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param sphere_mask_shape curve 0,1,-1,-1;1,0,-1,-1 "Sphere Mask Shape"
// @param muddle_edges_preservation vec2 0,0 "Muddle Edges Preservation"
// @param muddle_intensity vec2 0,0 "Muddle Intensity"
// @param gameplay_override int{Temporary 01,Temporary 02,Temporary 03,Temporary 04,None} None "Gameplay Override"
// @param mask_position_offset vec3 0,0,0 "Mask Position Offset"
// @param actorheight_offsets_mask_position bool false "ActorHeight offsets Mask Position"
// @param mask_dimensions vec3 1,1,1 "Mask Dimensions"
// @param effectssize_affects_mask_radius bool false "EffectsSize affects Mask Radius"
// @param sphere_mask_radius float 100.0 "Sphere Mask Radius"
// @param material_normals_influence vec2 0,0 "Material Normals Influence"
// @param sphere_mask_ramp float 1.0 "Sphere Mask Ramp"
// @param animation_time_control_curve curve 0,0,1,1;1,1,1,1 "Animation Time Control Curve"
// @param animation_method bool false "Animation Method"
// @param read_animation bool false "Read Animation"
// @param steepness_for_animation float 0.55 "Steepness for Animation"
// @param mask_boundaries bool true "Mask Boundaries"
// @param mask_values bool false "Mask Values"
// @param operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation on Channel"
// @param operations_scalar float 0.0 "Operations Scalar"
// @status unverified-partial
// TODO(port): ObjectTransform / ActorVisualSizeInformation have no node code in the .ffx files (dynamic engine values); the matrix is used as mul(v, M) and size.x = height offset, size.y = size scale as read from the graph wiring.
void poeg_pxl_mask_sphere_world(vec3 world_pos, vec4 pixel_tmp1, vec4 pixel_tmp2, vec4 pixel_tmp3, vec4 pixel_tmp4,
		vec4 pixel_tmp5_init, inout vec4 pixel_tmp5, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface,
		inout vec3 specular_color, vec3 tbn_normal, float synced_random_seed, mat4 object_transform, vec3 actor_visual_size,
		int muddle_data, int channel_to_affect, sampler2D sphere_mask_shape, vec2 muddle_edges_preservation, vec2 muddle_intensity,
		int gameplay_override, vec3 mask_position_offset, bool actorheight_offsets_mask_position,
		vec3 mask_dimensions, bool effectssize_affects_mask_radius, float sphere_mask_radius, vec2 material_normals_influence,
		float sphere_mask_ramp, sampler2D animation_time_control_curve, bool animation_method, bool read_animation,
		float steepness_for_animation, bool mask_boundaries, bool mask_values, int operation_on_channel, float operations_scalar) {
	// ---- UVSetup: PixelTmp5
	float tmp5_w = pixel_tmp5.w;
	vec2 tmp5_xy = muddle_data == 1 ? pixel_tmp5_init.xy : pixel_tmp5.xy;
	pixel_tmp5 = vec4(tmp5_xy, pixel_tmp5.z, pixel_tmp5.w);
	// ---- Texturing
	vec3 cur = poe_pxlmask_cur(channel_to_affect, albedo, emissive, subsurface, specular_color);
	vec2 mdl = muddle_data == 1 ? pixel_tmp5_init.xy : vec2(0.0);
	vec2 l0 = mix((mdl - 0.5) * 2.0, mdl, muddle_edges_preservation.x);
	vec2 l1 = mix(l0, mdl - 1.0, muddle_edges_preservation.y);
	vec3 h0 = poe_hs(vec3(poe_nid(0.0), poe_nid(1.0), synced_random_seed)); // PoE: NodeIDHash#0, #1
	float mud = max(l1.x, l1.y) * mix(muddle_intensity.x, muddle_intensity.y, h0.z);
	vec3 gsel = vec3(0.0);
	if (gameplay_override == 0) gsel = pixel_tmp1.xyz;
	if (gameplay_override == 1) gsel = pixel_tmp2.xyz;
	if (gameplay_override == 2) gsel = pixel_tmp3.xyz;
	if (gameplay_override == 3) gsel = pixel_tmp4.xyz;
	float wsel = gameplay_override == 4 ? 1.0 : 0.0;
	vec3 off = mask_position_offset + vec3(0.0, 0.0, actorheight_offsets_mask_position ? -actor_visual_size.x : 0.0);
	vec4 tr = vec4(off, wsel) * object_transform; // PoE: Transform4(ObjectTransform)
	vec3 m2 = ((gsel + tr.xyz) - world_pos) * mask_dimensions;
	vec3 dv = vec3(poe_divide(m2.x, actor_visual_size.y), poe_divide(m2.y, actor_visual_size.y), poe_divide(m2.z, actor_visual_size.y));
	vec3 chosen = actor_visual_size.y > 0.0 ? (effectssize_affects_mask_radius ? dv : m2) : m2;
	float dvd = poe_divide(length(chosen), max(sphere_mask_radius, 1e-4)); // PoE: Epsilon 1e-4
	float lum = poe_luma(tbn_normal);
	float nrm = mix(material_normals_influence.x, material_normals_influence.y, h0.y) * ((lum - 0.5) * 2.0);
	float pw = poe_power(dvd + nrm, sphere_mask_ramp);
	float add4 = mud + pw;
	float tA = poe_curvetex(animation_time_control_curve, tmp5_w);
	float add5 = poe_fit(tA, 0.0, 1.0, 1.0, -1.0) + add4;
	float sel10 = animation_method ? add5 : add4;
	float t11 = read_animation ? sel10 : add4;
	float s3 = poe_curvetex(sphere_mask_shape, t11);
	float ss = poe_ss(1.0 - s3, steepness_for_animation, tA);
	float mul4 = ss * s3;
	float s6 = mask_boundaries ? ss : mul4;
	float s9 = animation_method ? s3 : s6;
	float s8 = read_animation ? s9 : s3;
	float mask = mask_values ? max(s8, 0.0) : clamp(s8, 0.0, 1.0);
	vec3 res = poe_pxlmask_op(operation_on_channel, cur, mask, operations_scalar);
	float a_out = channel_to_affect == 1 ? res.x : albedo.a;
	if (channel_to_affect == 0) albedo.rgb = res;
	albedo.a = clamp(a_out, 0.0, 1.0);
	if (channel_to_affect == 2) emissive = res;
	if (channel_to_affect == 3) subsurface = res;
	if (channel_to_affect == 4) specular_color = res;
}

// @graph general/effectspacks/world/pxl_mask_fresnel.fxgraph
// @stage VertexInit PixelInit UVSetup Texturing
// @slot in vtx_pos VertexPosition
// @slot in world_pos WorldPosition
// @slot in pixel_tmp1 PixelTmp1
// @slot in pixel_tmp2 PixelTmp2
// @slot in pixel_tmp3 PixelTmp3
// @slot in pixel_tmp4 PixelTmp4
// @slot in pixel_tmp5_init PixelTmp5
// @slot inout pixel_tmp5 PixelTmp5
// @slot in tbn_basis TbnBasis
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular_color SpecularColor
// @slot in tbn_normal TbnNormal
// @engine camera_pos CameraPosition
// @engine synced_random_seed SyncedRandomSeed
// @param muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param fresnel_mask_shape curve 0,1,-1,-1;1,0,-1,-1 "Fresnel Mask Shape"
// @param muddle_edges_preservation vec2 0,0 "Muddle Edges Preservation"
// @param muddle_intensity vec2 0,0 "Muddle Intensity"
// @param fresnel_tbn float 0.0 "Fresnel TBN"
// @param fresnel_mask_ramp float 1.0 "Fresnel Mask Ramp"
// @param animation_time_control_curve curve 0,0,1,1;1,1,1,1 "Animation Time Control Curve"
// @param animation_method bool false "Animation Method"
// @param read_animation bool false "Read Animation"
// @param steepness_for_animation float 0.55 "Steepness for Animation"
// @param mask_boundaries bool true "Mask Boundaries"
// @param mask_values bool false "Mask Values"
// @param operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation on Channel"
// @param operations_scalar float 0.0 "Operations Scalar"
// @status unverified
// Note: pixel_tmp1..4 and vtx_pos are pure passthroughs in this graph (no consumer); kept as slots for the registry.
void poeg_pxl_mask_fresnel(vec4 vtx_pos, vec3 world_pos, vec4 pixel_tmp1, vec4 pixel_tmp2, vec4 pixel_tmp3, vec4 pixel_tmp4,
		vec4 pixel_tmp5_init, inout vec4 pixel_tmp5, mat3 tbn_basis, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface,
		inout vec3 specular_color, vec3 tbn_normal, vec3 camera_pos, float synced_random_seed,
		int muddle_data, int channel_to_affect, sampler2D fresnel_mask_shape, vec2 muddle_edges_preservation, vec2 muddle_intensity,
		float fresnel_tbn, float fresnel_mask_ramp, sampler2D animation_time_control_curve, bool animation_method,
		bool read_animation, float steepness_for_animation, bool mask_boundaries, bool mask_values, int operation_on_channel,
		float operations_scalar) {
	float tmp5_w = pixel_tmp5.w;
	vec2 tmp5_xy = muddle_data == 1 ? pixel_tmp5_init.xy : pixel_tmp5.xy;
	pixel_tmp5 = vec4(tmp5_xy, pixel_tmp5.z, pixel_tmp5.w);
	vec3 cur = poe_pxlmask_cur(channel_to_affect, albedo, emissive, subsurface, specular_color);
	vec2 mdl = muddle_data == 1 ? pixel_tmp5_init.xy : vec2(0.0);
	vec2 l0 = mix((mdl - 0.5) * 2.0, mdl, muddle_edges_preservation.x);
	vec2 l1 = mix(l0, mdl - 1.0, muddle_edges_preservation.y);
	vec3 h0 = poe_hs(vec3(poe_nid(0.0), poe_nid(1.0), synced_random_seed)); // PoE: NodeIDHash#0, #1
	float mud = max(l1.x, l1.y) * mix(muddle_intensity.x, muddle_intensity.y, h0.z);
	vec3 view_dir = normalize(world_pos - camera_pos);
	float d0 = dot(view_dir, vec3(0.0, 0.0, 1.0) * tbn_basis);
	float d1 = dot(view_dir, tbn_normal * tbn_basis);
	float fres = mix(d0, d1, fresnel_tbn);
	float pw = poe_power(fres, fresnel_mask_ramp);
	float add4 = mud + pw;
	float tA = poe_curvetex(animation_time_control_curve, tmp5_w);
	float add5 = poe_fit(tA, 0.0, 1.0, 1.0, -1.0) + add4;
	float sel9 = animation_method ? add5 : add4;
	float t11 = read_animation ? sel9 : add4;
	float s3 = poe_curvetex(fresnel_mask_shape, t11);
	float ss = poe_ss(1.0 - s3, steepness_for_animation, tA);
	float mul4 = ss * s3;
	float s6 = mask_boundaries ? ss : mul4;
	float s10 = animation_method ? s3 : s6;
	float s8 = read_animation ? s10 : s3;
	float mask = mask_values ? max(s8, 0.0) : clamp(s8, 0.0, 1.0);
	vec3 res = poe_pxlmask_op(operation_on_channel, cur, mask, operations_scalar);
	float a_out = channel_to_affect == 1 ? res.x : albedo.a;
	if (channel_to_affect == 0) albedo.rgb = res;
	albedo.a = clamp(a_out, 0.0, 1.0);
	if (channel_to_affect == 2) emissive = res;
	if (channel_to_affect == 3) subsurface = res;
	if (channel_to_affect == 4) specular_color = res;
}

// @graph general/effectspacks/local/pxl_mask_texture.fxgraph
// @stage VertexInit PixelInit UVSetup Texturing
// @slot in vtx_uv VertexUV
// @slot in vtx_uv2 VertexUV2
// @slot in world_pos WorldPosition
// @slot in uv UV
// @slot in pixel_tmp5_init PixelTmp5
// @slot inout pixel_tmp5 PixelTmp5
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular_color SpecularColor
// @slot in tbn_normal TbnNormal
// @engine time Time
// @engine start_time StartTime
// @engine synced_random_seed SyncedRandomSeed
// @engine model Model
// @param muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param texture_remap curve 0,0,1,1;1,1,1,1 "Texture Remap"
// @texture grayscale_texture filter_linear_mipmap,repeat_enable "Grayscale Texture"
// @param uv_rotation vec2 0,0 "UV Rotation"
// @param randomness_type bool false "Randomness Type"
// @param uv_type int{Pixel UVs,Vertex UVs,World UVs,World UVs Locked to Object,Secondary UVs} Pixel UVs "UV Type"
// @param uv_tiling vec4 1,1,1,1 "UV Tiling"
// @param uv_scrolling vec4 0,0,0,0 "UV Scrolling"
// @param uv_scrolling_time_function int{Time Looping,Time Once,Animation Graph} Time Looping "UV Scrolling Time Function"
// @param animation_time_control_curve curve 0,0,1,1;1,1,1,1 "Animation Time Control Curve"
// @param material_normals_influence vec2 0,0 "Material Normals Influence"
// @param uv_offset vec4 0,0,0,0 "UV Offset"
// @param muddle_intensity vec2 0,0 "Muddle Intensity"
// @param texture_channel int{Red Channel,Green Channel,Blue Channel,Alpha Channel} Red Channel "Texture Channel"
// @param animation_method bool false "Animation Method"
// @param read_animation bool false "Read Animation"
// @param steepness_for_animation float 0.55 "Steepness for Animation"
// @param normals_erosion vec2 0,0 "Normals Erosion"
// @param texture_remap_values bool true "Texture Remap Values"
// @param operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation on Channel"
// @param operations_scalar float 0.0 "Operations Scalar"
// @status unverified
void poeg_pxl_mask_texture(vec2 vtx_uv, vec2 vtx_uv2, vec3 world_pos, vec2 uv, vec4 pixel_tmp5_init, inout vec4 pixel_tmp5,
		inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, vec3 tbn_normal,
		float time, float start_time, float synced_random_seed, mat4 model,
		int muddle_data, int channel_to_affect, sampler2D texture_remap, sampler2D grayscale_texture, vec2 uv_rotation,
		bool randomness_type, int uv_type, vec4 uv_tiling, vec4 uv_scrolling, int uv_scrolling_time_function,
		sampler2D animation_time_control_curve, vec2 material_normals_influence, vec4 uv_offset, vec2 muddle_intensity,
		int texture_channel, bool animation_method, bool read_animation, float steepness_for_animation, vec2 normals_erosion,
		bool texture_remap_values, int operation_on_channel, float operations_scalar) {
	float tmp5_w = pixel_tmp5.w;
	vec2 tmp5_xy = muddle_data == 1 ? pixel_tmp5_init.xy : pixel_tmp5.xy;
	pixel_tmp5 = vec4(tmp5_xy, pixel_tmp5.z, pixel_tmp5.w);
	vec3 cur = poe_pxlmask_cur(channel_to_affect, albedo, emissive, subsurface, specular_color);
	float rsel = randomness_type ? 1.0 : poe_nid(4.0); // PoE: NodeIDHash#4 vs One
	vec3 h0 = poe_hs(vec3(2.0, synced_random_seed, rsel));
	vec3 h1 = poe_hs(vec3(rsel, 1.0 - 1.0, synced_random_seed)); // PoE: OneMinus(One)
	float angle = mix(uv_rotation.x, uv_rotation.y, h0.z);
	vec2 uvs = uv_type == 1 ? vtx_uv - 0.5 : uv - 0.5;
	if (uv_type == 2) uvs = world_pos.xy * 0.0024000001139;
	if (uv_type == 3) uvs = (world_pos - model[3].xyz).xy * 0.0024000001139; // PoE: ModelTransformDecompose.translation
	if (uv_type == 4) uvs = vtx_uv2;
	vec2 tiling = vec2(mix(uv_tiling.x, uv_tiling.y, h0.x), mix(uv_tiling.z, uv_tiling.w, h0.z));
	vec2 scaled = uvs * tiling;
	vec2 scroll = vec2(mix(uv_scrolling.x, uv_scrolling.y, h0.y), mix(uv_scrolling.z, uv_scrolling.w, h0.x));
	float tt = time;
	if (uv_scrolling_time_function == 1) tt = clamp(time - start_time, 0.0, 1.0);
	if (uv_scrolling_time_function == 2) tt = poe_curvetex(animation_time_control_curve, tmp5_w);
	vec2 rotated = poe_rot2(angle, scaled + scroll * tt) + 0.5;
	vec2 a2 = rotated + tbn_normal.xy * mix(material_normals_influence.x, material_normals_influence.y, h0.z);
	vec2 offs = vec2(mix(uv_offset.x, uv_offset.y, h1.y), mix(uv_offset.z, uv_offset.w, h1.z));
	vec2 mdl = muddle_data == 1 ? pixel_tmp5_init.xy : vec2(0.0);
	vec2 a4 = a2 + offs + (mdl - 0.5) * 2.0 * mix(muddle_intensity.x, muddle_intensity.y, h1.x);
	// texture_channel is the dropdown index (PoE value - 1, as SubtractUInt does)
	float chan = poe_selectchannel(texture(grayscale_texture, a4), texture_channel);
	float tA = poe_curvetex(animation_time_control_curve, tmp5_w);
	float add0 = chan + poe_fit(tA, 0.0, 1.0, -1.0, 1.0);
	float sel10 = animation_method ? add0 : chan;
	float t11 = read_animation ? sel10 : chan;
	float s0 = poe_curvetex(texture_remap, t11);
	float ss = poe_ss(1.0 - s0, steepness_for_animation, tA);
	float s9 = animation_method ? s0 : ss;
	float s8 = read_animation ? s9 : s0;
	float lum = 0.299 * tbn_normal.x + 0.587 * tbn_normal.y; // PoE: Luminance(input.xy)
	float ero = clamp(-(((lum - 0.5) * 2.0) * mix(normals_erosion.x, normals_erosion.y, h1.z)), 0.0, 1.0);
	float sub = s8 - ero;
	float mask = texture_remap_values ? max(sub, 0.0) : clamp(sub, 0.0, 1.0);
	vec3 res = poe_pxlmask_op(operation_on_channel, cur, mask, operations_scalar);
	float a_out = channel_to_affect == 1 ? res.x : albedo.a;
	if (channel_to_affect == 0) albedo.rgb = res;
	albedo.a = clamp(a_out, 0.0, 1.0);
	if (channel_to_affect == 2) emissive = res;
	if (channel_to_affect == 3) subsurface = res;
	if (channel_to_affect == 4) specular_color = res;
}

// @graph general/effectspacks/local/pxl_mask_triplanartex.fxgraph
// @stage VertexInit PixelInit UVSetup Texturing
// @slot in vtx_uv VertexUV
// @slot in vtx_uv2 VertexUV2
// @slot in vtx_pos VertexPosition
// @slot in vtx_normal VertexNormal
// @slot in pixel_tmp5_init PixelTmp5
// @slot inout pixel_tmp5 PixelTmp5
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular_color SpecularColor
// @slot in tbn_normal TbnNormal
// @engine time Time
// @engine start_time StartTime
// @engine graph_id_hash GraphIDHash
// @engine synced_random_seed SyncedRandomSeed
// @engine attached_bind_transform AttachedBindTransform
// @param muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param texture_remap curve 0,0,1,1;1,1,1,1 "Texture Remap"
// @texture grayscale_texture filter_linear_mipmap,repeat_enable "Grayscale Texture"
// @param tiling vec3 1,1,1 "Tiling"
// @param scrolling vec3 0,0,0 "Scrolling"
// @param scrolling_time_function int{Time Looping,Time Once,Animation Graph} Time Looping "Scrolling Time Function"
// @param animation_time_control_curve curve 0,0,1,1;1,1,1,1 "Animation Time Control Curve"
// @param material_normals_influence vec2 0,0 "Material Normals Influence"
// @param randomness_type bool false "Randomness Type"
// @param random_offset bool false "Random Offset"
// @param muddle_intensity vec2 0,0 "Muddle Intensity"
// @param texture_channel int{Red Channel,Green Channel,Blue Channel,Alpha Channel} Red Channel "Texture Channel"
// @param animation_method bool false "Animation Method"
// @param read_animation bool false "Read Animation"
// @param steepness_for_animation float 0.55 "Steepness for Animation"
// @param normals_erosion vec2 0,0 "Normals Erosion"
// @param texture_remap_values bool true "Texture Remap Values"
// @param operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation on Channel"
// @param operations_scalar float 0.0 "Operations Scalar"
// @status unverified-partial
// TODO(port): AttachedBindTransform has no node code in the .ffx files (dynamic engine value); used as mul(v, M) as read from the graph wiring. vtx_uv / vtx_uv2 are pure passthroughs here (no consumer).
void poeg_pxl_mask_triplanartex_local(vec2 vtx_uv, vec2 vtx_uv2, vec4 vtx_pos, vec3 vtx_normal, vec4 pixel_tmp5_init,
		inout vec4 pixel_tmp5, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color,
		vec3 tbn_normal, float time, float start_time, float graph_id_hash, float synced_random_seed, mat4 attached_bind_transform,
		int muddle_data, int channel_to_affect, sampler2D texture_remap, sampler2D grayscale_texture, vec3 tiling,
		vec3 scrolling, int scrolling_time_function, sampler2D animation_time_control_curve, vec2 material_normals_influence,
		bool randomness_type, bool random_offset, vec2 muddle_intensity, int texture_channel, bool animation_method,
		bool read_animation, float steepness_for_animation, vec2 normals_erosion, bool texture_remap_values,
		int operation_on_channel, float operations_scalar) {
	float tmp5_w = pixel_tmp5.w;
	vec2 tmp5_xy = muddle_data == 1 ? pixel_tmp5_init.xy : pixel_tmp5.xy;
	pixel_tmp5 = vec4(tmp5_xy, pixel_tmp5.z, pixel_tmp5.w);
	vec3 cur = poe_pxlmask_cur(channel_to_affect, albedo, emissive, subsurface, specular_color);
	float rsel = randomness_type ? 1.0 : poe_nid(4.0); // PoE: NodeIDHash#4 vs One
	vec3 h0 = poe_hs(vec3(graph_id_hash, synced_random_seed, rsel));
	vec3 h1 = poe_hs(vec3(rsel, 1.0 - 1.0, synced_random_seed)); // PoE: OneMinus(One)
	vec3 bp = (vtx_pos * attached_bind_transform).xyz * 0.01 * tiling;
	float tt = time;
	if (scrolling_time_function == 1) tt = clamp(time - start_time, 0.0, 1.0);
	if (scrolling_time_function == 2) tt = poe_curvetex(animation_time_control_curve, tmp5_w);
	vec3 a4 = bp + scrolling * tt;
	vec3 a3 = a4 + vec3(mix(material_normals_influence.x, material_normals_influence.y, h0.z) * tbn_normal.xy, 0.0);
	vec3 a5 = a3 + (random_offset ? 100.0 * h0.x : 0.0);
	vec2 mdl = muddle_data == 1 ? pixel_tmp5_init.xy : vec2(0.0);
	vec3 uv3 = a5 + vec3((mdl - 0.5) * 2.0 * mix(muddle_intensity.x, muddle_intensity.y, h1.x), 0.0);
	// PoE: Float4x4ToRows -> RowsToFloat3x3 -> Inverse3x3 -> TransposeMatrix -> Transform(vertex normal)
	mat3 rows3 = mat3(attached_bind_transform);
	mat3 nm = transpose(inverse(rows3));
	vec3 wn = vtx_normal * nm;
	float chan = poe_selectchannel(poe_sampleinputtriplanar(grayscale_texture, uv3, wn), texture_channel);
	float tA = poe_curvetex(animation_time_control_curve, tmp5_w);
	float add0 = poe_fit(tA, 0.0, 1.0, -1.0, 1.0) + chan;
	float sel12 = animation_method ? add0 : chan;
	float t11 = read_animation ? sel12 : chan;
	float s0 = poe_curvetex(texture_remap, t11);
	float ss = poe_ss(1.0 - s0, steepness_for_animation, tA);
	float s13 = animation_method ? s0 : ss;
	float s10 = read_animation ? s13 : s0;
	float lum = 0.299 * tbn_normal.x + 0.587 * tbn_normal.y; // PoE: Luminance(input.xy)
	float ero = clamp(-(((lum - 0.5) * 2.0) * mix(normals_erosion.x, normals_erosion.y, h1.z)), 0.0, 1.0);
	float sub = s10 - ero;
	float mask = texture_remap_values ? max(sub, 0.0) : clamp(sub, 0.0, 1.0);
	vec3 res = poe_pxlmask_op(operation_on_channel, cur, mask, operations_scalar);
	float a_out = channel_to_affect == 1 ? res.x : albedo.a;
	if (channel_to_affect == 0) albedo.rgb = res;
	albedo.a = clamp(a_out, 0.0, 1.0);
	if (channel_to_affect == 2) emissive = res;
	if (channel_to_affect == 3) subsurface = res;
	if (channel_to_affect == 4) specular_color = res;
}

#endif
