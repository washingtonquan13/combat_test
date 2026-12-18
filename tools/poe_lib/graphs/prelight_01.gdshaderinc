#ifndef POEG_PRELIGHT_01_INC
#define POEG_PRELIGHT_01_INC
// ---- nodes this batch needs that poe_nodes.gdshaderinc lacks ----
#ifndef POE_NODE_POWER
#define POE_NODE_POWER
// PoE Power: pow(max(abs(b), 1e-7), e)
float poe_power(float b, float e) { return pow(max(abs(b), 1e-7), e); }
#endif

#ifndef POE_NODE_NORMAL2
#define POE_NODE_NORMAL2
// PoE normal2 declarations
vec2 poe_normal_to_grad(vec3 n) { return -n.xy / (abs(n.z) > 1e-7 ? n.z : 1e-7); }
vec3 poe_grad_to_normal(vec2 g) { return normalize(vec3(-g, 1.0)); }
vec3 poe_grad_to_normal_yfix(vec2 g) { return poe_grad_to_normal(g) * vec3(1.0, -1.0, 1.0); }
#endif

#ifndef POE_NODE_COMBINEWORLDNORMALS
#define POE_NODE_COMBINEWORLDNORMALS
// PoE CombineWorldNormals. basis = GLSL mat3(row0,row1,row2) of the PoE float3x3 (HLSL mul(v,M) == B*v).
vec3 poe_combineworldnormals(vec3 wn0, vec3 wn1, float w0, float w1, mat3 basis) {
	vec3 t0 = wn0 * basis; // mul(wn, transpose(M))
	vec3 t1 = wn1 * basis;
	vec2 g = poe_normal_to_grad(t0) * w0 + poe_normal_to_grad(t1) * w1;
	return basis * poe_grad_to_normal(g);
}
#endif

#ifndef POE_NODE_GETGROUNDTBN
#define POE_NODE_GETGROUNDTBN
// PoE GetGroundTBN: rows (1,0,0) (0,-1,0) (0,0,-1)
mat3 poe_getgroundtbn() { return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, -1.0, 0.0), vec3(0.0, 0.0, -1.0)); }
#endif

#ifndef POE_NODE_TILEGROUNDUVS
#define POE_NODE_TILEGROUNDUVS
vec2 poe_tilegrounduvs(vec3 world_pos, bool scroll, vec2 tiling, vec4 scalemove) {
	vec2 pos = world_pos.xy;
	if (scroll) pos += scalemove.zw;
	return tiling * pos * scalemove.xy;
}
#endif

#ifndef POE_NODE_MATERIALOVERRIDENORMAL
#define POE_NODE_MATERIALOVERRIDENORMAL
// PoE MaterialOverrideNormal (sampled colour already fetched). returns (normal.xy, ao, gloss)
vec4 poe_materialoverridenormal(vec4 s, int mode) {
	vec2 n = mode == 1 ? s.wy : s.xy;
	float g = mode == 1 ? 0.0 : s.w;
	float ao = mode == 0 ? s.z : 1.0;
	return vec4(n, ao, g);
}
#endif

#ifndef POE_NODE_NORMALTEXTOTBN
#define POE_NODE_NORMALTEXTOTBN
vec3 poe_normaltextotbn(float x, float y, float scale) {
	vec2 xy = (2.0 * vec2(x, y) - 1.0) * scale;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}
#endif

#ifndef POE_NODE_MATERIALOVERRIDEALBEDOSPECULAR
#define POE_NODE_MATERIALOVERRIDEALBEDOSPECULAR
// PoE SampleMaterialOverrideAlbedoSpecular + MaterialOverrideAlbedoSpecular (modes are engine uints).
void poe_sample_matoverride(sampler2D tex_a, sampler2D tex_s, vec2 uv, int opaque_mode, out vec4 sa, out vec4 ss) {
	if (opaque_mode == 3) {
		uv.x = (uv.x + 1.0) - trunc(uv.x + 1.0); // PoE fmod(uv.x + 1, 1)
		vec2 uv1 = uv * vec2(0.5, 1.0);
		vec2 uv2 = uv * vec2(0.5, 1.0) + vec2(0.5, 0.0);
		sa = texture(tex_a, uv1);
		ss = texture(tex_a, uv2);
	} else {
		sa = texture(tex_a, uv);
		ss = texture(tex_s, uv);
	}
}
void poe_matoverride_albedospec(vec4 sa, vec4 ss, int opaque_mode, int metal_mode, out vec4 albedo, out vec3 spec, out float metallic) {
	metallic = 0.0;
	albedo = sa;
	spec = vec3(0.04);
	if (opaque_mode == 1) { albedo.w = 1.0; }
	else if (opaque_mode == 2) { metallic = sa.w; albedo.w = 1.0; }
	else if (opaque_mode == 3) { spec = ss.xyz; metallic = 0.0; }
	if (metal_mode == 1) { spec = ss.xyz; }
	else if (metal_mode == 2) { metallic = ss.x; }
	albedo.xyz *= (1.0 - metallic);
	spec = mix(spec, sa.xyz, metallic);
}
#endif

#ifndef POE_NODE_HSV
#define POE_NODE_HSV
// PoE hsv_color_space: RGBtoHSV / HSVtoRGB (chilliant).
vec3 poe_rgbtohsv(vec3 rgb) {
	float eps = 1e-7;
	vec4 p = (rgb.g < rgb.b) ? vec4(rgb.b, rgb.g, -1.0, 2.0 / 3.0) : vec4(rgb.g, rgb.b, 0.0, -1.0 / 3.0);
	vec4 q = (rgb.r < p.x) ? vec4(p.x, p.y, p.w, rgb.r) : vec4(rgb.r, p.y, p.z, p.x);
	float c = q.x - min(q.w, q.y);
	float h = abs((q.w - q.y) / (6.0 * c + eps) + q.z);
	return vec3(h, c / (q.x + eps), q.x);
}
vec3 poe_hsvtorgb(vec3 hsv) {
	vec3 rgb = clamp(abs(hsv.x * 6.0 - vec3(3.0, 2.0, 4.0)) * vec3(1.0, -1.0, -1.0) + vec3(-1.0, 2.0, 2.0), 0.0, 1.0);
	return ((rgb - 1.0) * hsv.y + 1.0) * hsv.z;
}
// PoE GrayScale: dot((.222, .707, .071), c).
float poe_grayscale(vec3 c) { return dot(vec3(0.222, 0.707, 0.071), c); }
#endif

#ifndef POE_NODE_EVOLVINGNOISE
#define POE_NODE_EVOLVINGNOISE
// PoE hex_grid_interp + linear_interp + GetEvolvingGradNoise21 (value .x only).
// Assumes poe_hash3i(ivec3) is PoE's hash3i3fStable.
vec2 poe_grid_to_skewed(vec2 g) { return vec2(g.x - g.y / sqrt(3.0), g.y * 2.0 / sqrt(3.0)); }
vec2 poe_skewed_to_grid(vec2 s) { return vec2(s.x + 0.5 * s.y, s.y * sqrt(3.0) * 0.5); }
float poe_evolving_noise21(vec2 uv, float time) {
	float hex_size = sqrt(3.0); // PoE: grid_step 1 * sqrt(3)
	vec2 positions[3];
	ivec2 indices[3];
	float weights[3];
	for (int i = 0; i < 3; i++) {
		vec2 grid_pos = uv / hex_size;
		vec2 so = vec2(float(i) / 3.0);
		vec2 sp = poe_grid_to_skewed(grid_pos) + so;
		vec3 cube = vec3(sp, -sp.x - sp.y);
		vec3 tri = floor(cube - cube.zxy);
		vec3 hx = roundEven((tri - tri.yzx) / 3.0);
		vec2 hgp = poe_skewed_to_grid(hx.xy - so);
		positions[i] = hgp * hex_size;
		indices[i] = ivec2(hx.xy) * ivec2(3, 1) + ivec2(i, 0);
		float d = length(cube - hx) / (sqrt(2.0) * 0.5);
		weights[i] = clamp(1.0 - d, 0.0, 1.0);
	}
	for (int i = 0; i < 3; i++) { weights[i] = smoothstep(0.0, 1.0, weights[i]); }
	float wsum = max(1e-5, weights[0] + weights[1] + weights[2]);
	float res = 0.0;
	for (int i = 0; i < 3; i++) {
		float w3 = weights[i] / wsum;
		vec3 node_hash = poe_hash3i(ivec3(indices[i], 0));
		float node_phase = time + node_hash.x;
		vec2 gp = floor(vec2(node_phase * 0.5) + vec2(0.5, 0.0));
		vec2 idx2f = gp * 2.0 + vec2(0.0, 1.0);
		vec2 w2 = 1.0 - abs(vec2(node_phase) - idx2f);
		ivec2 idx2 = ivec2(gp) * 2 + ivec2(0, 1);
		for (int j = 0; j < 2; j++) {
			vec3 g = poe_hash3i(ivec3(indices[i], idx2[j])) - 0.5;
			g /= length(g) + 1e-5;
			vec3 delta = vec3(uv, node_phase) - vec3(positions[i], idx2f[j]);
			res += dot(g, delta) * w3 * w2[j];
		}
	}
	float range = sqrt(1.0 / 3.0 + 1.0 / 4.0);
	return res / range * 0.5 + 0.5;
}
#endif

#ifndef POE_NODE_LIFETIME
#define POE_NODE_LIFETIME
// PoE particle lifetime selector group (Lifetime Type dropdown; 0 Particle Duration, 1 Emitter Duration,
// 2 At Spawn Time, 3 Particle Age, 4 Custom Data, 5 Emitter Duration (Once)).
float poe_lifetime(int sel, float particle_phase, float emitter_phase, float particle_duration, float custom_data,
		float custom_mul, float emitter_time, float emitter_duration) {
	float age = abs(particle_duration) > 0.0 ? particle_phase * particle_duration / particle_duration : 0.0; // PoE Divide by ReadParticleEmitterData.particle_duration
	float cd = abs(max(custom_mul, 1e-4)) > 0.0 ? custom_data / max(custom_mul, 1e-4) : 0.0;
	float once = clamp(abs(emitter_duration) > 0.0 ? emitter_time / emitter_duration : 0.0, 0.0, 1.0);
	if (sel == 4) { return cd; }
	if (sel >= 5) { return once; }
	if (sel == 1) { return emitter_phase; }
	if (sel == 2) { return emitter_phase; } // PoE: group in_EmitterPhase and ReadParticleEmitterData.emitter_phase are the same engine value here
	if (sel == 3) { return age; }
	return particle_phase;
}
#endif

#ifndef POE_PARTICLES
#ifndef POE_NODE_FIELDGROUP
#define POE_NODE_FIELDGROUP
// PoE FieldGroup prologue: world metres per uv unit = (|T|, |B|) of the screenspace tangent frame.
// Needs derivatives (spatial shaders only).
vec2 poe_fieldgroup_frame(vec3 world_pos, vec2 uv) {
	vec3 dpx = dFdx(world_pos);
	vec3 dpy = dFdy(world_pos);
	vec2 dux = dFdx(uv);
	vec2 duy = dFdy(uv);
	float det = dux.x * duy.y - dux.y * duy.x;
	float inv_det = 1.0 / (abs(det) > 0.0 ? det : 1e-7);
	vec3 t = (duy.y * dpx - dux.y * dpy) * inv_det;
	vec3 b = (-duy.x * dpx + dux.x * dpy) * inv_det;
	return vec2(length(t), length(b));
}
#endif
#endif

// @graph   general/addgrittyness_albedo.fxgraph
// @stage   VertexInit UVSetup PreLighting
// @slot    in uv UV
// @slot    in vtx_uv VertexUV
// @slot    in world_pos WorldPosition
// @slot    inout albedo AlbedoColor
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  vtx_alpha VertexAlpha
// @param   map_smoothstep vec2 0.0,0.0 "05. Map SmoothStep"
// @param   use_vertex_uv bool false "- Use Vertex UV"
// @param   map_in_world_space bool false "02. Map in World Space"
// @param   map_tile vec2 1.0,1.0 "03. Map Tile"
// @param   map_scroll vec2 0.0,0.0 "04. Map Scroll"
// @param   particle_random_seed_intensity float 0.0 "- Particle Random Seed Intensity"
// @texture gritty_luma_map filter_linear_mipmap,repeat_enable "01. Gritty Luma Map"
// @param   invert_texture bool false "- Invert Texture"
// @param   affect_alpha_power float 0.35 "09. Affect Alpha Power"
// @param   alpha_value_range vec2 1.0,0.0 "11. Alpha Value Range"
// @param   max_min_grittyness_over_alpha vec2 1.0,0.0 "12. Max & Min Grittyness Over Alpha"
// @param   grittyness_by_alpha bool false "10. Grittyness by Alpha"
// @param   affect_albedo_alpha bool false "08. Affect Albedo Alpha"
// @param   affect_albedo_power float 0.35 "07. Affect Albedo Power"
// @param   affect_albedo_rgb bool true "06. Affect Albedo RGB"
// @param   final_multiplier float 1.0 "- Final Multiplier"
// @status  unverified
// PoE: gritty_luma_map default noise_perlin03_DXT5.dds, srgb true (decoded here).
void poeg_addgrittyness_albedo(vec2 uv, vec2 vtx_uv, vec3 world_pos, inout vec4 albedo,
		float time, float random_seed, float vtx_alpha,
		vec2 map_smoothstep, bool use_vertex_uv, bool map_in_world_space, vec2 map_tile, vec2 map_scroll,
		float particle_random_seed_intensity, sampler2D gritty_luma_map, bool invert_texture,
		float affect_alpha_power, vec2 alpha_value_range, vec2 max_min_grittyness_over_alpha,
		bool grittyness_by_alpha, bool affect_albedo_alpha, float affect_albedo_power,
		bool affect_albedo_rgb, float final_multiplier) {
	vec2 base_uv = use_vertex_uv ? vtx_uv : uv;
	vec2 map_uv = map_in_world_space ? world_pos.xy * 0.001 : base_uv; // PoE: 0.001
	vec2 suv = map_uv * map_tile + time * map_scroll
			+ vec2((random_seed - 0.5) * 2.0 * particle_random_seed_intensity); // PoE: -0.5, 2.0
	float lum = poe_luma(poe_srgb(texture(gritty_luma_map, suv).rgb));
	float inv_lum = 1.0 - lum;
	float ss = poe_ss(map_smoothstep.x, map_smoothstep.y, invert_texture ? inv_lum : lum);
	float vfit = poe_fit(vtx_alpha, alpha_value_range.y, alpha_value_range.x, 0.0, 1.0); // PoE: out 0..1
	float gfit = poe_fit(vfit, 0.0, 1.0, max_min_grittyness_over_alpha.y, max_min_grittyness_over_alpha.x); // PoE: in 0..1
	float a_pow = poe_power(ss, grittyness_by_alpha ? gfit : affect_alpha_power);
	float a_new = albedo.a * clamp(a_pow, 0.0, 1.0);
	float rgb_pow = poe_power(ss, grittyness_by_alpha ? gfit : affect_albedo_power);
	vec3 rgb_new = albedo.rgb * clamp(rgb_pow, 0.0, 1.0);
	albedo.a = affect_albedo_alpha ? a_new : albedo.a;
	albedo.rgb = (affect_albedo_rgb ? rgb_new : albedo.rgb) * final_multiplier;
}

// @graph   general/addgrittyness_emissive.fxgraph
// @stage   VertexInit UVSetup PreLighting
// @slot    in uv UV
// @slot    in vtx_uv VertexUV
// @slot    in world_pos WorldPosition
// @slot    inout emissive EmissiveColor
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  vtx_alpha VertexAlpha
// @param   map_smoothstep vec2 0.0,0.0 "05. Map SmoothStep"
// @texture muddle filter_linear_mipmap,repeat_enable "10. Muddle"
// @param   muddle_freq float 1.0 "10. Muddle (Freq)"
// @param   muddle_scroll vec2 0.0,0.0 "10. Muddle (ScrollX ScrollY)"
// @param   muddle_intensity float 0.0 "10. Muddle (Intensity)"
// @param   map_in_world_space bool false "02. Map in World Space"
// @param   use_vertex_uv bool false "- Use Vertex UV"
// @param   map_tile vec2 1.0,1.0 "03. Map Tile"
// @param   map_scroll vec2 0.0,0.0 "04. Map Scroll"
// @param   particle_random_seed_intensity float 0.0 "- Particle Random Seed Intensity"
// @texture gritty_luma_map filter_linear_mipmap,repeat_enable "01. Gritty Luma Map"
// @param   invert_texture bool false "- Invert Texture"
// @param   affect_emissive_power float 0.5 "06. Affect Emissive Power"
// @param   alpha_value_range vec2 1.0,0.0 "08. Alpha Value Range"
// @param   max_min_grittyness_over_alpha vec2 1.0,0.0 "09. Max & Min Grittyness Over Alpha"
// @param   grittyness_by_alpha bool false "07. Grittyness By Alpha"
// @status  unverified
// PoE: muddle default muddle_BC7.dds (srgb false); gritty_luma_map default noise_perlin03_DXT5.dds (srgb true, decoded here).
void poeg_addgrittyness_emissive(vec2 uv, vec2 vtx_uv, vec3 world_pos, inout vec3 emissive,
		float time, float random_seed, float vtx_alpha,
		vec2 map_smoothstep, sampler2D muddle, float muddle_freq, vec2 muddle_scroll, float muddle_intensity,
		bool map_in_world_space, bool use_vertex_uv, vec2 map_tile, vec2 map_scroll,
		float particle_random_seed_intensity, sampler2D gritty_luma_map, bool invert_texture,
		float affect_emissive_power, vec2 alpha_value_range, vec2 max_min_grittyness_over_alpha,
		bool grittyness_by_alpha) {
	vec2 muddled = poe_muddletex(muddle, false, uv, muddle_freq, muddle_scroll, muddle_intensity, 0.0, time); // PoE: variance unlinked = 0
	vec2 map_uv = map_in_world_space ? world_pos.xy * 0.001 : muddled; // PoE: 0.001
	vec2 base_uv = use_vertex_uv ? vtx_uv : map_uv;
	vec2 suv = base_uv * map_tile + time * map_scroll
			+ vec2((random_seed - 0.5) * 2.0 * particle_random_seed_intensity); // PoE: -0.5, 2.0
	float lum = poe_luma(poe_srgb(texture(gritty_luma_map, suv).rgb));
	float ss = poe_ss(map_smoothstep.x, map_smoothstep.y, invert_texture ? 1.0 - lum : lum);
	float vfit = poe_fit(vtx_alpha, alpha_value_range.y, alpha_value_range.x, 0.0, 1.0);
	float gfit = poe_fit(vfit, 0.0, 1.0, max_min_grittyness_over_alpha.y, max_min_grittyness_over_alpha.x);
	emissive = emissive * poe_power(ss, grittyness_by_alpha ? gfit : affect_emissive_power);
}

// @graph   general/addgrittyness_specular.fxgraph
// @stage   PreLighting
// @slot    in uv UV
// @slot    in world_pos WorldPosition
// @slot    inout specular_color SpecularColor
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  vtx_alpha VertexAlpha
// @param   map_smoothstep vec2 0.0,0.0 "05. Map SmoothStep"
// @param   map_scroll vec2 0.0,0.0 "04. Map Scroll"
// @param   map_in_world_space bool false "02. Map in World Space"
// @param   map_tile vec2 1.0,1.0 "03. Map Tile"
// @param   particle_random_seed_intensity float 0.0 "- Particle Random Seed Intensity"
// @texture gritty_luma_map filter_linear_mipmap,repeat_enable "01. Gritty Luma Map"
// @param   grittyness_by_alpha bool false "10. Grittyness by Alpha"
// @param   max_min_grittyness_over_alpha vec2 1.0,0.0 "12. Max & Min Grittyness Over Alpha"
// @param   alpha_value_range vec2 1.0,0.0 "11. Alpha Value Range"
// @param   affect_albedo_power float 0.35 "07. Affect Albedo Power"
// @param   final_multiplier float 1.0 "- Final Multiplier"
// @status  unverified
// PoE: gritty_luma_map default noise_perlin03_DXT5.dds (srgb true, decoded here).
void poeg_addgrittyness_specular(vec2 uv, vec3 world_pos, inout vec3 specular_color,
		float time, float random_seed, float vtx_alpha,
		vec2 map_smoothstep, vec2 map_scroll, bool map_in_world_space, vec2 map_tile,
		float particle_random_seed_intensity, sampler2D gritty_luma_map,
		bool grittyness_by_alpha, vec2 max_min_grittyness_over_alpha, vec2 alpha_value_range,
		float affect_albedo_power, float final_multiplier) {
	float w = map_in_world_space ? 1.0 : 0.0;
	vec2 tile = mix(map_tile, map_tile * 0.001, w); // PoE: 0.001
	vec2 pos = mix(uv, world_pos.xy, w);
	float rs = poe_fit(random_seed, 0.0, 1.0, -1.0, 1.0); // PoE: FitRange 0..1 -> -1..1
	vec2 suv = pos * tile + time * map_scroll + vec2(rs * particle_random_seed_intensity);
	float lum = poe_luma(poe_srgb(texture(gritty_luma_map, suv).rgb));
	float ss = poe_ss(map_smoothstep.x, map_smoothstep.y, lum);
	float vfit = poe_fit(vtx_alpha, alpha_value_range.y, alpha_value_range.x, 0.0, 1.0);
	float gfit = poe_fit(vfit, 0.0, 1.0, max_min_grittyness_over_alpha.y, max_min_grittyness_over_alpha.x);
	float p = poe_power(ss, mix(affect_albedo_power, gfit, grittyness_by_alpha ? 1.0 : 0.0));
	specular_color = specular_color * clamp(p, 0.0, 1.0) * final_multiplier;
}

// @graph   general/albedo_radialmulti.fxgraph
// @stage   VertexInit PreLighting
// @slot    in vtx_pos VertexPosition
// @slot    in world_pos WorldPosition
// @slot    inout albedo AlbedoColor
// @engine  model_origin ModelOrigin
// @engine  model_scale ModelScale
// @param   radial_mask_center_steepness vec2 0.45,0.7 "Radial Mask Center & Steepness"
// @param   radial_frequency float 1.0 "Radial Frequency"
// @param   use_world_position bool false "Use World Position"
// @param   reverse_mask bool false "Reverse Mask"
// @param   final_intensity float 0.0 "Final Intensity"
// @status  unverified
void poeg_albedo_radialmulti(vec3 vtx_pos, vec3 world_pos, inout vec4 albedo,
		vec3 model_origin, float model_scale,
		vec2 radial_mask_center_steepness, float radial_frequency, bool use_world_position,
		bool reverse_mask, float final_intensity) {
	float w = use_world_position ? 1.0 : 0.0;
	float f_world = radial_frequency * 0.001; // PoE: 0.001
	float f_world_div = abs(model_scale) > 0.0 ? f_world / model_scale : 0.0; // PoE Divide
	float freq = mix(radial_frequency, f_world_div, w);
	float len_local = length(vtx_pos);
	float len_world = length(world_pos.xy - model_origin.xy); // PoE: Length3 fed .xy only
	float s = sin(freq * mix(len_local, len_world, w));
	float ss = poe_ss(radial_mask_center_steepness.x, radial_mask_center_steepness.y, s);
	float mask = mix(ss, 1.0 - ss, reverse_mask ? 1.0 : 0.0);
	albedo.rgb = mix(albedo.rgb * mask, albedo.rgb, clamp(final_intensity, 0.0, 1.0));
}

// @graph   general/alpha_smoothstep_prelight.fxgraph
// @stage   PreLighting
// @slot    inout albedo AlbedoColor
// @param   steepness_value float 0.0 "Steepness_value"
// @param   center_value float 0.5 "Center_value"
// @status  unverified
void poeg_alpha_smoothstep_prelight(inout vec4 albedo, float steepness_value, float center_value) {
	albedo.a = clamp(poe_ss(center_value, steepness_value, albedo.a), 0.0, 1.0);
}

// @graph   general/alphaoperations/alphafade_bias.fxgraph
// @stage   VertexInit PreLighting_Final
// @slot    inout albedo AlbedoColor
// @engine  vtx_alpha VertexAlpha
// @param   alpha_range vec2 0.0,1.0 "00. Alpha Range"
// @param   values_over_range vec2 1.0,0.0 "01. Values Over Range"
// @param   threshold float 0.75 "- Threshold"
// @status  unverified
void poeg_alphafade_bias(inout vec4 albedo, float vtx_alpha, vec2 alpha_range,
		vec2 values_over_range, float threshold) {
	float center = clamp(poe_fit(vtx_alpha, alpha_range.x, alpha_range.y, values_over_range.x, values_over_range.y), 0.0, 1.0);
	albedo.a = poe_ss(center, threshold, albedo.a);
}

// @graph   general/colorcorrection/albedoadd_tex.fxgraph
// @stage   VertexInit UVSetup PreLighting
// @slot    in uv UV
// @slot    in vtx_uv VertexUV
// @slot    in world_pos WorldPosition
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  vtx_alpha VertexAlpha
// @param   color_multi vec4 1.0,0.0,0.0,1.0 "03. Color Multi"
// @param   texture_smoothstep vec2 0.0,0.0 "05. Texture Smoothstep"
// @texture luma_tex filter_linear_mipmap,repeat_enable "00. Luma Tex"
// @param   use_vertex_uv bool false "- Use Vertex UV"
// @param   use_world_uv bool false "- Use World UV"
// @param   tile_scroll vec4 1.0,1.0,0.0,0.0 "02. Tile & Scroll"
// @param   muddle_frequency_intensity_scroll vec4 0.0,0.0,0.5,0.5 "07. Muddle Frequency Intensity & Scroll"
// @param   muddle_scroll_from_texture_scroll bool false "08. Muddle Scroll from Texture Scroll"
// @texture muddle_texture filter_linear_mipmap,repeat_enable "06. Muddle Texture"
// @param   texture_random_offset bool false "- Texture Random Offset"
// @param   mip_level float 0.0 "01. Mip Level"
// @param   texture_intensity float 1.0 "04. Texture Intensity"
// @param   alpha_mask_smoothstep vec2 0.0,0.0 "10. Alpha Mask Smoothstep"
// @param   alpha_mask bool false "09. Alpha Mask"
// @param   alpha_power float 1.0 "12. Alpha Power"
// @param   alpha_range vec2 0.0,1.0 "13. Alpha Range"
// @param   alpha_values_over_range vec2 0.0,1.0 "14. Alpha Values Over Range"
// @param   add_tex_by_alpha bool false "11. Add Tex By Alpha"
// @param   add_to_emissive bool false "- Add to Emissive"
// @status  unverified
// PoE: luma_tex default noise_caustic_02_BC1.dds, muddle_texture default muddle_BC7.dds (both srgb false).
void poeg_albedoadd_tex(vec2 uv, vec2 vtx_uv, vec3 world_pos, inout vec4 albedo, inout vec3 emissive,
		float time, float random_seed, float vtx_alpha,
		vec4 color_multi, vec2 texture_smoothstep, sampler2D luma_tex, bool use_vertex_uv, bool use_world_uv,
		vec4 tile_scroll, vec4 muddle_frequency_intensity_scroll, bool muddle_scroll_from_texture_scroll,
		sampler2D muddle_texture, bool texture_random_offset, float mip_level, float texture_intensity,
		vec2 alpha_mask_smoothstep, bool alpha_mask, float alpha_power, vec2 alpha_range,
		vec2 alpha_values_over_range, bool add_tex_by_alpha, bool add_to_emissive) {
	vec3 tinted = (albedo.rgb + color_multi.xyz) * color_multi.w;
	vec2 base_uv = use_vertex_uv ? vtx_uv : uv;
	base_uv = use_world_uv ? world_pos.xy * 0.01 : base_uv; // PoE: 0.01
	vec2 tuv = base_uv * tile_scroll.xy + tile_scroll.zw * time;
	vec2 mscroll = muddle_scroll_from_texture_scroll ? -tile_scroll.zw : muddle_frequency_intensity_scroll.zw;
	// PoE MuddleTexFromInput (variance unlinked = 0)
	vec2 muddled = poe_muddletex(muddle_texture, false, tuv, muddle_frequency_intensity_scroll.x, mscroll, muddle_frequency_intensity_scroll.y, 0.0, time);
	float roff = (random_seed - 0.5) * 2.0 * 10.0 * (texture_random_offset ? 1.0 : 0.0); // PoE: -0.5, 2.0, 10.0
	float tex = textureLod(luma_tex, muddled + vec2(roff), mip_level * 10.0).x * texture_intensity; // PoE: lod = mip * 10
	float masked = mix(0.0, tex, poe_ss(alpha_mask_smoothstep.x, alpha_mask_smoothstep.y, 1.0 - albedo.a));
	float ss = poe_ss(texture_smoothstep.x, texture_smoothstep.y, alpha_mask ? masked : tex);
	float vfit = clamp(poe_fit(clamp(poe_power(vtx_alpha, alpha_power), 0.0, 1.0), alpha_range.x, alpha_range.y, alpha_values_over_range.x, alpha_values_over_range.y), 0.0, 1.0);
	float amt = add_tex_by_alpha ? ss * vfit : ss;
	vec3 new_rgb = mix(albedo.rgb, tinted, amt);
	emissive = add_to_emissive ? mix(vec3(0.0), emissive + new_rgb, amt) : emissive;
	albedo.rgb = new_rgb;
}

// @graph   general/colorcorrection/albedomulti_fromalpha_prelight.fxgraph
// @stage   PreLighting
// @slot    inout albedo AlbedoColor
// @param   intensity float 0.0 "00. Intensity"
// @param   alpha_mask_smoothstep vec2 0.0,0.0 "01. Alpha Mask Smoothstep"
// @param   alpha_power float 1.0 "02. Alpha Power"
// @param   invert_alpha bool false "- Invert Alpha"
// @status  unverified
void poeg_albedomulti_fromalpha_prelight(inout vec4 albedo, float intensity, vec2 alpha_mask_smoothstep,
		float alpha_power, bool invert_alpha) {
	float a = poe_power(albedo.a, alpha_power);
	float m = poe_ss(alpha_mask_smoothstep.x, alpha_mask_smoothstep.y, invert_alpha ? 1.0 - a : a);
	albedo.rgb = mix(albedo.rgb, albedo.rgb * intensity, m);
}

// @graph   general/colorcorrection/emissiveadd_tex.fxgraph
// @stage   VertexInit UVSetup PreLighting
// @slot    in uv UV
// @slot    in vtx_uv VertexUV
// @slot    in world_pos WorldPosition
// @slot    inout emissive EmissiveColor
// @slot    in albedo AlbedoColor
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  vtx_alpha VertexAlpha
// @param   color_multi vec4 1.0,0.0,0.0,1.0 "03. Color Multi"
// @param   texture_smoothstep vec2 0.0,0.0 "05. Texture Smoothstep"
// @texture luma_tex filter_linear_mipmap,repeat_enable "00. Luma Tex"
// @param   use_vertex_uv bool false "- Use Vertex UV"
// @param   use_world_uv bool false "- Use World UV"
// @param   tile_scroll vec4 1.0,1.0,0.0,0.0 "02. Tile & Scroll"
// @param   muddle_frequency_intensity_scroll vec4 0.0,0.0,0.5,0.5 "07. Muddle Frequency Intensity & Scroll"
// @param   muddle_scroll_from_texture_scroll bool false "08. Muddle Scroll from Texture Scroll"
// @texture muddle_texture filter_linear_mipmap,repeat_enable "06. Muddle Texture"
// @param   texture_random_offset bool false "- Texture Random Offset"
// @param   mip_level float 0.0 "01. Mip Level"
// @param   texture_intensity float 1.0 "04. Texture Intensity"
// @param   alpha_mask_smoothstep vec2 0.0,0.0 "10. Alpha Mask Smoothstep"
// @param   alpha_mask bool false "09. Alpha Mask"
// @param   alpha_power float 1.0 "12. Alpha Power"
// @param   alpha_range vec2 0.0,1.0 "13. Alpha Range"
// @param   alpha_values_over_range vec2 0.0,1.0 "14. Alpha Values Over Range"
// @param   add_tex_by_alpha bool false "11. Add Tex By Alpha"
// @status  unverified
void poeg_emissiveadd_tex(vec2 uv, vec2 vtx_uv, vec3 world_pos, vec4 albedo, inout vec3 emissive,
		float time, float random_seed, float vtx_alpha,
		vec4 color_multi, vec2 texture_smoothstep, sampler2D luma_tex, bool use_vertex_uv, bool use_world_uv,
		vec4 tile_scroll, vec4 muddle_frequency_intensity_scroll, bool muddle_scroll_from_texture_scroll,
		sampler2D muddle_texture, bool texture_random_offset, float mip_level, float texture_intensity,
		vec2 alpha_mask_smoothstep, bool alpha_mask, float alpha_power, vec2 alpha_range,
		vec2 alpha_values_over_range, bool add_tex_by_alpha) {
	vec3 tinted = (emissive + color_multi.xyz) * color_multi.w;
	vec2 base_uv = use_vertex_uv ? vtx_uv : uv;
	base_uv = use_world_uv ? world_pos.xy * 0.01 : base_uv; // PoE: 0.01
	vec2 tuv = base_uv * tile_scroll.xy + tile_scroll.zw * time;
	vec2 mscroll = muddle_scroll_from_texture_scroll ? -tile_scroll.zw : muddle_frequency_intensity_scroll.zw;
	vec2 muddled = poe_muddletex(muddle_texture, false, tuv, muddle_frequency_intensity_scroll.x, mscroll, muddle_frequency_intensity_scroll.y, 0.0, time);
	float roff = (random_seed - 0.5) * 2.0 * 10.0 * (texture_random_offset ? 1.0 : 0.0); // PoE: -0.5, 2.0, 10.0
	float tex = textureLod(luma_tex, muddled + vec2(roff), mip_level * 10.0).x * texture_intensity; // PoE: lod = mip * 10
	float masked = mix(0.0, tex, poe_ss(alpha_mask_smoothstep.x, alpha_mask_smoothstep.y, 1.0 - albedo.a));
	float ss = poe_ss(texture_smoothstep.x, texture_smoothstep.y, alpha_mask ? masked : tex);
	float vfit = clamp(poe_fit(clamp(poe_power(vtx_alpha, alpha_power), 0.0, 1.0), alpha_range.x, alpha_range.y, alpha_values_over_range.x, alpha_values_over_range.y), 0.0, 1.0);
	float amt = add_tex_by_alpha ? ss * vfit : ss;
	emissive = mix(emissive, tinted, amt);
}

// @graph   general/colorcorrection/emissivemulti_byalpha_prelight.fxgraph
// @stage   VertexInit PreLighting_Final
// @slot    in albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @engine  vtx_alpha VertexAlpha
// @param   alpha_power float 1.0 "05. Alpha Power"
// @param   range_start_end vec2 0.0,1.0 "00. Range Start & End"
// @param   values_over_range vec2 0.0,1.0 "01. Values Over Range"
// @param   final_value_boost float 1.0 "02. Final Value Boost"
// @param   alpha_channel_influence float 1.0 "04. Alpha Channel Influence"
// @param   multiply_with_alpha_channel bool false "03. Multiply with Alpha Channel"
// @status  unverified
void poeg_emissivemulti_byalpha_prelight(vec4 albedo, inout vec3 emissive, float vtx_alpha, float alpha_power,
		vec2 range_start_end, vec2 values_over_range, float final_value_boost, float alpha_channel_influence,
		bool multiply_with_alpha_channel) {
	float a = poe_power(clamp(vtx_alpha, 0.0, 1.0), alpha_power);
	float f1 = clamp(poe_fit(a, range_start_end.x, range_start_end.y, 0.0, 1.0), 0.0, 1.0); // PoE: out 0..1
	float f2 = clamp(poe_fit(f1, 0.0, 1.0, values_over_range.x, values_over_range.y), 0.0, 1.0); // PoE: in 0..1
	float v = f2 * final_value_boost;
	float withalpha = poe_power(albedo.a * v, alpha_channel_influence);
	emissive *= multiply_with_alpha_channel ? withalpha : v;
}

// @graph   general/colorcorrection/vibrance_albedo_prelight.fxgraph
// @stage   PreLighting
// @slot    inout albedo AlbedoColor
// @param   range float 1.0 "- Range"
// @param   hue vec3 1.0,0.35,0.1 "- Hue"
// @param   rgb_channel_boost vec3 1.0,1.0,1.0 "- RGB Channel Boost"
// @param   intensity float 1.0 "- Intensity"
// @status  unverified
void poeg_vibrance_albedo_prelight(inout vec4 albedo, float range, vec3 hue, vec3 rgb_channel_boost, float intensity) {
	vec3 v = poe_vibrance(poe_luma(albedo.rgb) * range, hue) * rgb_channel_boost * intensity;
	albedo.rgb = v;
}

// @graph   general/colorcorrection/vibrance_albedo_prelightfinal.fxgraph
// @stage   PreLighting_Final
// @slot    inout albedo AlbedoColor
// @param   range float 1.0 "- Range"
// @param   hue vec3 1.0,0.35,0.1 "- Hue"
// @param   rgb_channel_boost vec3 1.0,1.0,1.0 "- RGB Channel Boost"
// @param   intensity float 1.0 "- Intensity"
// @status  unverified
void poeg_vibrance_albedo_prelightfinal(inout vec4 albedo, float range, vec3 hue, vec3 rgb_channel_boost, float intensity) {
	vec3 v = poe_vibrance(poe_luma(albedo.rgb) * range, hue) * rgb_channel_boost * intensity;
	albedo.rgb = v;
}

// @graph   general/colorcorrection/vibrance_emissive_prelight.fxgraph
// @stage   PreLighting_Final
// @slot    inout emissive EmissiveColor
// @param   range float 1.0 "- Range"
// @param   hue vec3 1.0,0.35,0.1 "- Hue"
// @param   rgb_channel_boost vec3 1.0,1.0,1.0 "- RGB Channel Boost"
// @param   intensity float 1.0 "- Intensity"
// @status  unverified
void poeg_vibrance_emissive_prelight(inout vec3 emissive, float range, vec3 hue, vec3 rgb_channel_boost, float intensity) {
	vec3 v = poe_vibrance(poe_luma(emissive) * range, hue) * rgb_channel_boost * intensity;
	emissive = v;
}

// @graph   general/colorcorrection/darkentex_byalphaprelight.fxgraph
// @stage   PreLighting
// @slot    inout albedo AlbedoColor
// @engine  vtx_alpha VertexAlpha
// @param   clamp_min float 0.0 "ClampMin"
// @param   clamp_max float 1.0 "ClampMax"
// @param   intensity float 1.0 "Intensity"
// @param   use_input_alpha bool false "Use Input Alpha?"
// @param   invert_alpha_value bool false "Invert Alpha Value"
// @param   fade_curve float 1.0 "FadeCurve"
// @status  unverified
void poeg_darkentex_byalphaprelight(inout vec4 albedo, float vtx_alpha, float clamp_min, float clamp_max,
		float intensity, bool use_input_alpha, bool invert_alpha_value, float fade_curve) {
	float va = mix(vtx_alpha, 1.0 - vtx_alpha, invert_alpha_value ? 1.0 : 0.0);
	float a = mix(va, albedo.a, use_input_alpha ? 1.0 : 0.0);
	float d = clamp(poe_power(intensity * a, fade_curve), clamp_min, clamp_max);
	albedo.rgb = d * albedo.rgb;
}

// @graph   general/colorcorrection/darkentex_prelight.fxgraph
// @stage   PreLighting_Final
// @slot    inout albedo AlbedoColor
// @param   scale float 0.0 "scale"
// @status  unverified
void poeg_darkentex_prelight(inout vec4 albedo, float scale) {
	albedo.rgb = scale * albedo.rgb;
}

// @graph   general/decals/data_groundnormals.fxgraph
// @stage   UVSetup Texturing PreLighting
// @slot    in world_pos WorldPosition
// @slot    inout indirect IndirectColor
// @slot    inout world_normal WorldNormal
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @engine  tile_ground_normal_mode TileGroundNormalSwizzle
// @param   include_ambient_occlusion bool false "Include Ambient Occlusion"
// @param   original_ground_normals_intensity vec2 1.0,0.0 "Original & Ground Normals Intensity"
// @texture tile_ground_normal_texture filter_linear_mipmap,repeat_enable "TileGroundNormalTexture"
// @status  unverified
// TODO(port): tile_ground_* are engine uniforms (object-level). Generator must supply TileGroundTiling (vec2), GroundScaleMoveUV (vec4), TileGroundNormalSwizzle (int) and the texture.
void poeg_data_groundnormals(vec3 world_pos, inout vec4 indirect, inout vec3 world_normal,
		vec2 tile_ground_tiling, vec4 ground_scalemove_uv, int tile_ground_normal_mode,
		bool include_ambient_occlusion, vec2 original_ground_normals_intensity,
		sampler2D tile_ground_normal_texture) {
	vec2 guv = poe_tilegrounduvs(world_pos, false, tile_ground_tiling, ground_scalemove_uv);
	vec4 s = poe_materialoverridenormal(texture(tile_ground_normal_texture, guv), tile_ground_normal_mode);
	if (include_ambient_occlusion) indirect.w = min(indirect.w, s.z);
	mat3 basis = poe_getgroundtbn();
	vec3 tbn = poe_normaltextotbn(s.x, s.y, 1.0); // PoE: scale 1
	vec3 ground_wn = basis * tbn; // PoE Transform: mul(v, M)
	world_normal = poe_combineworldnormals(world_normal, ground_wn,
		original_ground_normals_intensity.x, original_ground_normals_intensity.y, basis);
}

// @graph   general/effectspacks/local/vtx_mask_texture.fxgraph
// @stage   VertexInit PreLighting_Final
// @slot    in vtx_uv VertexUV
// @slot    in vtx_uv2 VertexUV2
// @slot    in vtx_pos VertexPosition
// @slot    inout vtx_tmp5 VertexTmp5
// @slot    inout vtx_tmp6 VertexTmp6
// @slot    inout albedo AlbedoColor
// @slot    inout specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @engine  time Time
// @engine  start_time StartTime
// @engine  node_id_hash NodeIDHash
// @engine  synced_random_seed SyncedRandomSeed
// @engine  model Model
// @engine  is_tool IsTool
// @param   texture_remap curve 0,0,0,0;1,1,0,0 "Texture Remap"
// @texture grayscale_texture filter_linear_mipmap,repeat_enable "Grayscale Texture"
// @param   uv_rotation vec2 0.0,0.0 "UV Rotation"
// @param   randomness_type bool false "Randomness Type"
// @param   uv_type int{Vertex UVs,World UVs,World UVs Locked to Object,Secondary UVs} Vertex UVs "UV Type"
// @param   uv_tiling vec4 1.0,1.0,1.0,1.0 "UV Tiling"
// @param   uv_scrolling vec4 0.0,0.0,0.0,0.0 "UV Scrolling"
// @param   uv_scrolling_time_function int{Time Looping,Time Once,Animation Graph} Time Looping "UV Scrolling Time Function"
// @param   animation_time_control_curve curve 0,0,0,0;1,1,0,0 "Animation Time Control Curve"
// @param   uv_offset vec4 0.0,0.0,0.0,0.0 "UV Offset"
// @param   texture_channel int 1 "Texture Channel"
// @param   animation_method bool false "Animation Method"
// @param   read_animation bool false "Read Animation"
// @param   steepness_for_animation float 0.55 "Steepness for Animation"
// @param   mask_channel int{Temp6 - X,Temp6 - Y,Temp6 - Z,Temp6 - W} Temp6 - X "Mask Channel"
// @param   debug_mask bool false "DEBUG MASK"
// @status  unverified-partial
// TODO(port): PoE SplineGrayscale is a LUT track; it is ported as a PCURVE curve param (curve keys are placeholders, set per PoE data).
// TODO(port): vtx_pos.w is not in the vtx_pos slot (vec3); w=1.0 is used for the "locked to object" transform.
// TODO(port): the PreLighting_Final debug override reads the mask computed here; the generator must call this in the stage that has both vertex inputs and final colours (or pass vtx_tmp6 through a varying).
void poeg_vtx_mask_texture(vec2 vtx_uv, vec2 vtx_uv2, vec3 vtx_pos, inout vec4 vtx_tmp5, inout vec4 vtx_tmp6,
		inout vec4 albedo, inout vec3 specular_color, inout vec3 emissive, inout vec3 subsurface,
		float time, float start_time, float node_id_hash, float synced_random_seed, mat4 model, bool is_tool,
		sampler2D texture_remap, sampler2D grayscale_texture, vec2 uv_rotation, bool randomness_type, int uv_type,
		vec4 uv_tiling, vec4 uv_scrolling, int uv_scrolling_time_function, sampler2D animation_time_control_curve,
		vec4 uv_offset, int texture_channel, bool animation_method, bool read_animation,
		float steepness_for_animation, int mask_channel, bool debug_mask) {
	float sel = randomness_type ? 1.0 : node_id_hash; // PoE: One
	vec3 h0 = poe_hs(vec3(2.0, synced_random_seed, sel)); // PoE: Two
	float rot = mix(uv_rotation.x, uv_rotation.y, h0.z);
	vec3 wp = (model * vec4(vtx_pos, uv_type == 2 ? 1.0 : 0.0)).xyz; // PoE: w = vtx_pos.w for type 2, else 0
	vec2 base = (uv_type == 1 || uv_type == 2) ? wp.xy * 0.01 : vtx_uv - 0.5; // PoE: 0.01, -0.5
	base = uv_type == 3 ? vtx_uv2 : base;
	vec2 tiling = vec2(mix(uv_tiling.x, uv_tiling.y, h0.x), mix(uv_tiling.z, uv_tiling.w, h0.z));
	vec2 scroll = vec2(mix(uv_scrolling.x, uv_scrolling.y, h0.y), mix(uv_scrolling.z, uv_scrolling.w, h0.x));
	float t = uv_scrolling_time_function == 1 ? clamp(time - start_time, 0.0, 1.0) : time;
	t = uv_scrolling_time_function == 2 ? poe_curvetex(animation_time_control_curve, vtx_tmp5.w) : t;
	vec2 uv = poe_rot2(rot, base * tiling + scroll * t) + 0.5;
	vec3 h1 = poe_hs(vec3(sel, 0.0, synced_random_seed)); // PoE: OneMinus(One) = 0
	uv += vec2(mix(uv_offset.x, uv_offset.y, h1.y), mix(uv_offset.z, uv_offset.w, h1.z));
	vec4 smp = textureLod(grayscale_texture, uv, 0.0);
	int ci = texture_channel - 1;
	float ch = ci == 0 ? smp.x : (ci == 1 ? smp.y : (ci == 2 ? smp.z : (ci == 3 ? smp.w : 0.0)));
	float a5 = poe_curvetex(animation_time_control_curve, vtx_tmp5.w);
	float moved = poe_fit(a5, 0.0, 1.0, -1.0, 1.0) + ch;
	float tm = read_animation ? (animation_method ? moved : ch) : ch;
	float s8 = poe_curvetex(texture_remap, tm);
	float ss = poe_ss(1.0 - s8, steepness_for_animation, a5);
	float m18 = animation_method ? s8 : ss;
	float m = clamp(read_animation ? m18 : s8, 0.0, 1.0);
	if (mask_channel == 0) vtx_tmp6.x = m;
	else if (mask_channel == 1) vtx_tmp6.y = m;
	else if (mask_channel == 2) vtx_tmp6.z = m;
	else if (mask_channel == 3) vtx_tmp6.w = m;
	bool dbg = debug_mask && is_tool;
	albedo.a = dbg ? 1.0 : albedo.a;
	albedo.rgb = dbg ? vec3(0.0) : albedo.rgb;
	specular_color = dbg ? vec3(0.0) : specular_color;
	emissive = dbg ? vec3(m) : emissive;
	subsurface = dbg ? vec3(0.0) : subsurface;
}

// @graph   general/effectspacks/world/vtx_mask_sphere.fxgraph
// @stage   WorldTransform PreLighting_Final
// @slot    in vtx_pos VertexPosition
// @slot    in vtx_tmp1 VertexTmp1
// @slot    in vtx_tmp2 VertexTmp2
// @slot    in vtx_tmp3 VertexTmp3
// @slot    in vtx_tmp4 VertexTmp4
// @slot    inout vtx_tmp5 VertexTmp5
// @slot    inout vtx_tmp6 VertexTmp6
// @slot    inout albedo AlbedoColor
// @slot    inout specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @engine  object_transform ObjectTransform
// @engine  actor_visual_size ActorVisualSizeInformation
// @engine  is_tool IsTool
// @param   sphere_mask_shape curve 0,1,0,0;1,0,0,0 "Sphere Mask Shape"
// @param   gameplay_override int{Temporary 01,Temporary 02,Temporary 03,Temporary 04,None} None "Gameplay Override"
// @param   mask_position_offset vec3 0.0,0.0,0.0 "Mask Position Offset"
// @param   actorheight_offsets_mask_position bool false "ActorHeight offsets Mask Position"
// @param   effectssize_affects_mask_radius bool false "EffectsSize affects Mask Radius"
// @param   sphere_mask_radius float 100.0 "Sphere Mask Radius"
// @param   sphere_mask_ramp float 1.0 "Sphere Mask Ramp"
// @param   animation_time_control_curve curve 0,0,0,0;1,1,0,0 "Animation Time Control Curve"
// @param   animation_method bool false "Animation Method"
// @param   read_animation bool false "Read Animation"
// @param   steepness_for_animation float 0.55 "Steepness for Animation"
// @param   mask_boundaries bool true "Mask Boundaries"
// @param   mask_channel int{Temp6 - X,Temp6 - Y,Temp6 - Z,Temp6 - W} Temp6 - X "Mask Channel"
// @param   debug_mask bool false "DEBUG MASK"
// @status  unverified-partial
// TODO(port): PoE SplineGrayscale is a LUT track; ported as PCURVE curve params (keys are placeholders, set per PoE data).
// TODO(port): ObjectTransform (mat4, applied as object_transform * v) and ActorVisualSizeInformation (x = actor height, y = effects size) are engine data the generator must supply.
// TODO(port): the PreLighting_Final debug override reads the mask computed here; see vtx_mask_texture.
void poeg_vtx_mask_sphere(vec3 vtx_pos, vec4 vtx_tmp1, vec4 vtx_tmp2, vec4 vtx_tmp3, vec4 vtx_tmp4,
		inout vec4 vtx_tmp5, inout vec4 vtx_tmp6, inout vec4 albedo, inout vec3 specular_color,
		inout vec3 emissive, inout vec3 subsurface,
		mat4 object_transform, vec4 actor_visual_size, bool is_tool,
		sampler2D sphere_mask_shape, int gameplay_override, vec3 mask_position_offset,
		bool actorheight_offsets_mask_position, bool effectssize_affects_mask_radius, float sphere_mask_radius,
		float sphere_mask_ramp, sampler2D animation_time_control_curve, bool animation_method, bool read_animation,
		float steepness_for_animation, bool mask_boundaries, int mask_channel, bool debug_mask) {
	vec3 sel = gameplay_override == 0 ? vtx_tmp1.xyz : (gameplay_override == 1 ? vtx_tmp2.xyz : (gameplay_override == 2 ? vtx_tmp3.xyz : (gameplay_override == 3 ? vtx_tmp4.xyz : vec3(0.0))));
	float w = gameplay_override == 4 ? 1.0 : 0.0;
	vec3 off = mask_position_offset;
	off.z += actorheight_offsets_mask_position ? -actor_visual_size.x : 0.0;
	vec3 center = sel + (object_transform * vec4(off, w)).xyz;
	vec3 d = vtx_pos - center;
	vec3 dd = actor_visual_size.y != 0.0 ? d / actor_visual_size.y : vec3(0.0); // PoE Divide3
	d = actor_visual_size.y > 0.0 ? (effectssize_affects_mask_radius ? dd : d) : d;
	float r = max(sphere_mask_radius, 1e-4); // PoE Epsilon: 1e-4
	float x = clamp(length(d) / r, 0.0, 1.0);
	float p = poe_power(x, sphere_mask_ramp);
	float a5 = poe_curvetex(animation_time_control_curve, vtx_tmp5.w);
	float moved = poe_fit(a5, 0.0, 1.0, 1.0, -1.0) + p;
	float tm = read_animation ? (animation_method ? moved : p) : p;
	float s8 = poe_curvetex(sphere_mask_shape, tm);
	float ss = poe_ss(1.0 - s8, steepness_for_animation, a5);
	float m10 = mask_boundaries ? ss : ss * s8;
	float m16 = animation_method ? s8 : m10;
	float m = clamp(read_animation ? m16 : s8, 0.0, 1.0);
	if (mask_channel == 0) vtx_tmp6.x = m;
	else if (mask_channel == 1) vtx_tmp6.y = m;
	else if (mask_channel == 2) vtx_tmp6.z = m;
	else if (mask_channel == 3) vtx_tmp6.w = m;
	bool dbg = debug_mask && is_tool;
	albedo.a = dbg ? 1.0 : albedo.a;
	albedo.rgb = dbg ? vec3(0.0) : albedo.rgb;
	specular_color = dbg ? vec3(0.0) : specular_color;
	emissive = dbg ? vec3(m) : emissive;
	subsurface = dbg ? vec3(0.0) : subsurface;
}

// @graph   general/emissive_mult_bytime_tex.fxgraph
// @stage   PreLighting
// @slot    inout emissive EmissiveColor
// @engine  time Time
// @engine  start_time StartTime
// @param   fadeout_fadeinbydefault float 0.0 "FadeOut (FadeInByDefault)"
// @param   max_min_values vec2 1.0,0.0 "Max & Min Values"
// @param   timescale float 1.0 "TimeScale"
// @param   time_power float 1.0 "Time Power"
// @status  unverified
void poeg_emissive_mult_bytime_tex(inout vec3 emissive, float time, float start_time, float fadeout_fadeinbydefault,
		vec2 max_min_values, float timescale, float time_power) {
	float dt = time - start_time;
	float q = abs(timescale) > 0.0 ? dt / timescale : 0.0; // PoE Divide
	float c = clamp(poe_power(q, time_power), max_min_values.y, max_min_values.x);
	emissive *= mix(c, 1.0 - c, fadeout_fadeinbydefault);
}

// @graph   general/emissive_pulse_notex.fxgraph
// @stage   PreLighting
// @slot    inout emissive EmissiveColor
// @engine  time Time
// @engine  random_seed RandomSeed
// @param   pulse_timing_offset vec2 0.0,0.0 "Pulse timing offset"
// @param   pulse_frequency float 35.0 "Pulse_Frequency"
// @param   add float 2.5 "Add"
// @status  unverified
void poeg_emissive_pulse_notex(inout vec3 emissive, float time, float random_seed, vec2 pulse_timing_offset,
		float pulse_frequency, float add) {
	float ph = (time * 3.14 + mix(pulse_timing_offset.x, pulse_timing_offset.y, random_seed)) * pulse_frequency; // PoE: 3.14
	emissive *= cos(ph / 1.25) + add; // PoE: 1.25
}

// @graph   general/emissive_radialmulti.fxgraph
// @stage   PreLighting
// @slot    in world_pos WorldPosition
// @slot    inout emissive EmissiveColor
// @engine  model_origin ModelOrigin
// @engine  model_scale ModelScale
// @engine  local_pos LocalPosition
// @param   reverse_mask bool false "Reverse Mask"
// @param   radial_mask_center_steepness vec2 0.45,0.7 "Radial Mask Center & Steepness"
// @param   use_world_position bool false "Use World Position"
// @param   mask_offset vec3 0.0,0.0,0.0 "Mask Offset ( X Y Z )"
// @param   radial_frequency float 1.0 "Radial Frequency"
// @status  unverified
void poeg_emissive_radialmulti(vec3 world_pos, inout vec3 emissive, vec3 model_origin, float model_scale,
		vec3 local_pos, bool reverse_mask, vec2 radial_mask_center_steepness, bool use_world_position,
		vec3 mask_offset, float radial_frequency) {
	float w = use_world_position ? 1.0 : 0.0;
	float len_world = length((world_pos - model_origin).xy);
	float len_local = length(local_pos + mask_offset * 100.0); // PoE: 100
	float f_w = abs(model_scale) > 0.0 ? radial_frequency * 0.001 / model_scale : 0.0; // PoE: 0.001, Divide
	float s = sin(mix(radial_frequency, f_w, w) * mix(len_local, len_world, w));
	float ss = poe_ss(radial_mask_center_steepness.x, radial_mask_center_steepness.y, s);
	emissive *= mix(ss, 1.0 - ss, reverse_mask ? 1.0 : 0.0);
}

// @graph   general/fadebytime_nooverride.fxgraph
// @stage   PreLighting
// @slot    inout albedo AlbedoColor
// @engine  time Time
// @engine  start_time StartTime
// @engine  local_uv LocalUV
// @param   time_speed float 2.0 "Time Speed"
// @param   fadeout_fade_in_by_default float 0.0 "FadeOut_(FadeIn_by_Default)"
// @texture noise_tex filter_linear_mipmap,repeat_enable "Noise_tex"
// @param   invert_noise_tex bool false "Invert_Noise_tex"
// @status  unverified
void poeg_fadebytime_nooverride(inout vec4 albedo, float time, float start_time, vec2 local_uv, float time_speed,
		float fadeout_fade_in_by_default, sampler2D noise_tex, bool invert_noise_tex) {
	float t = (time - start_time) * time_speed;
	float f = clamp(mix(t, 1.0 - t, fadeout_fade_in_by_default), 0.0, 1.0);
	float n = poe_srgb(texture(noise_tex, local_uv).rgb).x; // PoE: srgb true
	float m = invert_noise_tex ? 1.0 - n : albedo.a * n;
	albedo.a = clamp(albedo.a * (f * 2.0 + (m - 1.0)), 0.0, 1.0); // PoE: 2.0
}

// @graph   general/fadecenter_byalpha.fxgraph
// @stage   PreLighting
// @slot    in world_pos WorldPosition
// @slot    in world_normal WorldNormal
// @slot    inout albedo AlbedoColor
// @engine  vtx_alpha VertexAlpha
// @engine  camera_pos CameraPosition
// @param   steepness float 0.0 "Steepness"
// @param   center float 0.0 "Center"
// @param   fadein_curve float 4.0 "FadeIn_Curve"
// @param   scale float 1.5 "Scale"
// @status  unverified
void poeg_fadecenter_byalpha(vec3 world_pos, vec3 world_normal, inout vec4 albedo, float vtx_alpha,
		vec3 camera_pos, float steepness, float center, float fadein_curve, float scale) {
	float k = (1.0 - poe_power(vtx_alpha, fadein_curve)) * scale;
	float d = dot(normalize(camera_pos - world_pos), world_normal);
	float v = clamp(mix(1.0, 1.0 - d, k), 0.0, 1.0);
	albedo.a = poe_ss(center, steepness, v * albedo.a);
}

// @graph   general/fadeedges.fxgraph
// @stage   PreLighting
// @slot    in world_pos WorldPosition
// @slot    in world_normal WorldNormal
// @slot    inout albedo AlbedoColor
// @engine  camera_pos CameraPosition
// @param   center float 0.0 "Center"
// @param   steepness float 0.0 "Steepness"
// @param   scale float 0.5 "scale"
// @param   power float 1.0 "Power"
// @status  unverified
void poeg_fadeedges(vec3 world_pos, vec3 world_normal, inout vec4 albedo, vec3 camera_pos, float center,
		float steepness, float scale, float power) {
	float d = dot(normalize(camera_pos - world_pos), world_normal);
	float v = clamp(mix(1.0, d, scale), 0.0, 1.0);
	albedo.a = poe_ss(center, steepness, poe_power(v * albedo.a, power));
}

// @graph   general/fields/cracks/material/innermaterial_local.fxgraph
// @stage   UVSetup PixelInit Texturing PreLighting_Calc
// @slot    in uv UV
// @slot    in pixel_tmp1 PixelTmp1
// @slot    in pixel_tmp5 PixelTmp5
// @slot    in tbn_basis TbnBasis
// @slot    inout albedo AlbedoColor
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @slot    inout indirect IndirectColor
// @slot    inout world_normal WorldNormal
// @engine  time Time
// @param   muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @texture albedo_texture filter_linear_mipmap,repeat_enable "Albedo Texture"
// @param   uv_rotation vec2 0.0,0.0 "UV Rotation"
// @param   uv_collapse vec2 0.0,0.0 "UV Collapse"
// @param   uv_axis bool false "UV Axis"
// @param   uv_tiling vec2 1.0,1.0 "UV TIling"
// @param   uv_tiling_multiplier vec2 1.0,1.0 "UV Tiling Multiplier"
// @param   uv_scrolling vec4 0.0,0.0,0.0,0.0 "UV Scrolling"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   material_type bool false "Material Type"
// @texture normal_texture filter_linear_mipmap,repeat_enable "Normal Texture"
// @param   glossiness_multiplier float 1.0 "Glossiness Multiplier"
// @param   metallic_specular_color color3 0.9565,0.9736,1.0 "Metallic Specular Color"
// @param   albedo_texture_as_specular bool false "Albedo Texture as Specular"
// @param   ambient_occlusion_power float 1.0 "Ambient Occlusion Power"
// @param   normal_intensity float 1.0 "Normal Intensity"
// @status  unverified
// PoE: albedo_texture default bloodFlow_AlbedoAlpha_BC7Premult.dds (srgb true); normal_texture default bloodFlow_NormalAoGloss_BC7.dds.
// PoE: every variance pair is lerped with an unlinked alpha (0), so only the first component is used.
// PoE: tbn_basis is GLSL mat3(row0,row1,row2) of the PoE float3x3.
void poeg_innermaterial_local_material(vec2 uv, vec4 pixel_tmp1, vec4 pixel_tmp5, mat3 tbn_basis,
		inout vec4 albedo, inout float glossiness, inout vec3 specular_color, inout vec4 indirect,
		inout vec3 world_normal, float time, int muddle_data, sampler2D albedo_texture, vec2 uv_rotation,
		vec2 uv_collapse, bool uv_axis, vec2 uv_tiling, vec2 uv_tiling_multiplier, vec4 uv_scrolling,
		vec2 muddle_intensity, bool material_type, sampler2D normal_texture, float glossiness_multiplier,
		vec3 metallic_specular_color, bool albedo_texture_as_specular, float ambient_occlusion_power,
		float normal_intensity) {
	vec2 p = uv - 0.5; // PoE: -0.5
	vec2 collapsed = p * poe_power(length(p), uv_collapse.x);
	vec2 sel0 = uv_axis ? poe_polar(collapsed) : collapsed;
	vec2 m1 = sel0 * (uv_tiling * uv_tiling_multiplier.x);
	vec2 scroll = vec2(uv_scrolling.x, uv_scrolling.z) * time;
	vec2 rotated = poe_rot2(uv_rotation.x, m1 + scroll) + 0.5; // PoE: +0.5
	vec2 muddle = muddle_data == 1 ? pixel_tmp5.xy : vec2(0.0);
	vec2 uvf = rotated + (muddle - 0.5) * 2.0 * muddle_intensity.x; // PoE: Half, Two
	vec4 at = texture(albedo_texture, uvf);
	vec3 argb = poe_srgb(at.rgb); // PoE: srgb true
	vec4 nt = texture(normal_texture, uvf);
	float w = pixel_tmp1.x;
	albedo.rgb = mix(albedo.rgb, material_type ? vec3(0.0) : argb, w);
	glossiness = mix(glossiness, nt.w * glossiness_multiplier, w);
	vec3 spec_src = albedo_texture_as_specular ? argb : metallic_specular_color;
	specular_color = mix(specular_color, material_type ? spec_src : vec3(0.04), w); // PoE: 0.04
	indirect.w = mix(indirect.w, poe_power(nt.z, ambient_occlusion_power), w);
	vec3 tbn = poe_normaltextotbn(nt.x, nt.y, w * normal_intensity);
	world_normal = poe_combineworldnormals(world_normal, tbn_basis * tbn, 1.0 - w, 1.0, tbn_basis);
}

// @graph   general/fields/cracks/material/innermaterial_tileground.fxgraph
// @stage   UVSetup Texturing PreLighting_Calc
// @slot    in world_pos WorldPosition
// @slot    in pixel_tmp1 PixelTmp1
// @slot    inout albedo AlbedoColor
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @slot    inout indirect IndirectColor
// @slot    inout world_normal WorldNormal
// @engine  dust_color DustColor
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @engine  tile_ground_albedo_opaque TileGroundAlbedoOpaque
// @engine  tile_ground_specular_metal TileGroundSpecularMetal
// @engine  tile_ground_normal_mode TileGroundNormalSwizzle
// @param   dust_color_influence float 0.0 "Dust Color Influence"
// @param   normal_intensity float 1.0 "Normal Intensity"
// @texture tile_ground_texture filter_linear_mipmap,repeat_enable "TileGroundTexture"
// @texture tile_ground_specular_tex filter_linear_mipmap,repeat_enable "TileGroundSpecularTex"
// @texture tile_ground_normal_texture filter_linear_mipmap,repeat_enable "TileGroundNormalTexture"
// @status  unverified
// TODO(port): tile_ground_* and dust_color are engine uniforms and engine textures; the generator must supply them.
void poeg_innermaterial_tileground(vec3 world_pos, vec4 pixel_tmp1, inout vec4 albedo, inout float glossiness,
		inout vec3 specular_color, inout vec4 indirect, inout vec3 world_normal,
		vec4 dust_color, vec2 tile_ground_tiling, vec4 ground_scalemove_uv, int tile_ground_albedo_opaque,
		int tile_ground_specular_metal, int tile_ground_normal_mode, float dust_color_influence,
		float normal_intensity, sampler2D tile_ground_texture, sampler2D tile_ground_specular_tex,
		sampler2D tile_ground_normal_texture) {
	vec2 guv = poe_tilegrounduvs(world_pos, false, tile_ground_tiling, ground_scalemove_uv);
	vec4 sa; vec4 ss;
	poe_sample_matoverride(tile_ground_texture, tile_ground_specular_tex, guv, tile_ground_albedo_opaque, sa, ss);
	vec4 g_albedo; vec3 g_spec; float metallic;
	poe_matoverride_albedospec(sa, ss, tile_ground_albedo_opaque, tile_ground_specular_metal, g_albedo, g_spec, metallic);
	vec4 ns = poe_materialoverridenormal(texture(tile_ground_normal_texture, guv), tile_ground_normal_mode);
	float w = pixel_tmp1.x;
	vec3 l3 = mix(g_albedo.rgb, vec3(0.0), metallic);
	vec3 l4 = mix(l3, l3 * dust_color.rgb, dust_color_influence);
	albedo.rgb = mix(albedo.rgb, l4, w);
	glossiness = mix(glossiness, ns.w, w);
	specular_color = mix(specular_color, mix(vec3(0.04), g_spec, metallic), w); // PoE: 0.04
	indirect.w = mix(indirect.w, ns.z, w);
	mat3 basis = poe_getgroundtbn();
	vec3 tbn = poe_normaltextotbn(ns.x, ns.y, w * normal_intensity);
	world_normal = poe_combineworldnormals(world_normal, basis * tbn, 1.0 - w, 1.0, basis);
}

// @graph   general/fresnel_albedo_multi.fxgraph
// @stage   PreLighting
// @slot    in world_pos WorldPosition
// @slot    in world_normal WorldNormal
// @slot    inout albedo AlbedoColor
// @engine  camera_pos CameraPosition
// @engine  time Time
// @engine  start_time StartTime
// @param   final_intensity float 1.0 "07. Final Intensity"
// @param   fresnel_center_steepness vec2 0.55,0.95 "02. Fresnel Center & Steepness"
// @param   inverse_fresnel_factor float 0.0 "03. Inverse Fresnel Factor"
// @param   use_time float 0.0 "04. Use Time (0 or 1)"
// @param   time_range_max_min vec2 0.0,1.0 "06. Time Range Max & Min"
// @param   time_speed float 1.0 "05. Time Speed"
// @param   fresnel_exponent float 0.1 "01. Fresnel Exponent"
// @status  unverified
void poeg_fresnel_albedo_multi(vec3 world_pos, vec3 world_normal, inout vec4 albedo, vec3 camera_pos, float time,
		float start_time, float final_intensity, vec2 fresnel_center_steepness, float inverse_fresnel_factor,
		float use_time, vec2 time_range_max_min, float time_speed, float fresnel_exponent) {
	float ff = poe_fresnel(camera_pos, world_pos, world_normal); // PoE: ZeroFactor 0
	float q = abs(time_speed) > 0.0 ? (time - start_time) / time_speed : 0.0; // PoE Divide
	float tfit = poe_fit(clamp(q, 0.0, 1.0), 0.0, 1.0, time_range_max_min.y, time_range_max_min.x); // PoE: in 0..1
	float p = poe_power(ff, mix(fresnel_exponent, tfit, use_time));
	float f = mix(p, 1.0 - p, inverse_fresnel_factor);
	float s = poe_ss(fresnel_center_steepness.x, fresnel_center_steepness.y, f);
	albedo.rgb = mix(albedo.rgb, albedo.rgb * s, clamp(final_intensity, 0.0, 1.0));
}

// @graph   general/fresnel_emissive_multi.fxgraph
// @stage   PreLighting
// @slot    in world_pos WorldPosition
// @slot    in world_normal WorldNormal
// @slot    inout emissive EmissiveColor
// @engine  camera_pos CameraPosition
// @engine  time Time
// @engine  start_time StartTime
// @param   final_intensity float 1.0 "07. Final Intensity"
// @param   fresnel_center_steepness vec2 0.55,0.95 "02. Fresnel Center & Steepness"
// @param   inverse_fresnel_factor float 0.0 "03. Inverse Fresnel Factor"
// @param   use_time float 0.0 "04. Use Time (0 or 1)"
// @param   time_range_max_min vec2 0.0,1.0 "06. Time Range Max & Min"
// @param   time_speed float 1.0 "05. Time Speed"
// @param   fresnel_exponent float 0.1 "01. Fresnel Exponent"
// @status  unverified
// PoE: final_intensity is not saturated here (the albedo graph saturates it).
void poeg_fresnel_emissive_multi(vec3 world_pos, vec3 world_normal, inout vec3 emissive, vec3 camera_pos, float time,
		float start_time, float final_intensity, vec2 fresnel_center_steepness, float inverse_fresnel_factor,
		float use_time, vec2 time_range_max_min, float time_speed, float fresnel_exponent) {
	float ff = poe_fresnel(camera_pos, world_pos, world_normal);
	float q = abs(time_speed) > 0.0 ? (time - start_time) / time_speed : 0.0;
	float tfit = poe_fit(clamp(q, 0.0, 1.0), 0.0, 1.0, time_range_max_min.y, time_range_max_min.x);
	float p = poe_power(ff, mix(fresnel_exponent, tfit, use_time));
	float f = mix(p, 1.0 - p, inverse_fresnel_factor);
	float s = poe_ss(fresnel_center_steepness.x, fresnel_center_steepness.y, f);
	emissive = mix(emissive, s * emissive, final_intensity);
}

// @graph   general/fresnelfade.fxgraph
// @stage   PreLighting
// @slot    in world_pos WorldPosition
// @slot    in world_normal WorldNormal
// @slot    inout albedo AlbedoColor
// @engine  camera_pos CameraPosition
// @param   invert_mask bool false "InvertMask"
// @param   fresnelfade_intensity float 1.0 "FresnelFade_Intensity"
// @param   fresnel_zero_factor float 0.0 "FresnelFactor"
// @param   fresnel_fade float 1.0 "FresnelFade"
// @status  unverified
void poeg_fresnelfade(vec3 world_pos, vec3 world_normal, inout vec4 albedo, vec3 camera_pos, bool invert_mask,
		float fresnelfade_intensity, float fresnel_zero_factor, float fresnel_fade) {
	float base = poe_sat(1.0 - dot(normalize(camera_pos - world_pos), world_normal));
	float ff = clamp(fresnel_zero_factor + (1.0 - fresnel_zero_factor) * pow(base, 5.0), 1e-5, 1.0 - 1e-5);
	float m = poe_power(ff, fresnel_fade) * fresnelfade_intensity;
	albedo.a = clamp(albedo.a * mix(1.0 - m, m, float(invert_mask)), 0.0, 1.0);
}

// @graph   general/fields/cracks/particles/concavityshape_radial.fxgraph
// @stage   VertexInit PixelInit UVSetup WorldTransform PreLighting_Final
// @slot    in uv UV
// @slot    in world_pos WorldPosition
// @slot    in tbn_basis TbnBasis
// @slot    in vtx_uv VertexUV
// @slot    in vtx_pos VertexPosition
// @slot    inout world_normal WorldNormal
// @engine  particle_phase ParticlePhase
// @engine  emitter_phase EmitterPhase
// @engine  particle_duration ParticleDuration
// @engine  custom_data CustomData
// @engine  emitter_time EmitterTime
// @engine  emitter_duration EmitterDuration
// @param   elevation_shape curve 0,0,2,0;1,1,2,0 "Elevation Shape"
// @param   deformation_amplitude vec2 0.0,0.0 "Deformation Amplitude"
// @param   deformation_frequency vec2 1.0,1.0 "Deformation Frequency"
// @param   elevation_fade_controls curve 0,1,0,0;1,1,0,0 "Elevation Fade Controls"
// @param   lifetime_type int{Particle Duration,Emitter Duration,At Spawn Time,Particle Age,Custom Data,Emitter Duration (Once)} Particle Duration "Lifetime Type"
// @texture noise_tex filter_linear_mipmap,repeat_enable "Noise_031.dds"
// @param   elevation_amplitude vec2 0.0,0.0 "Elevation Amplitude"
// @param   customdata_multiplier float 1.0 "CustomData Multiplier"
// @status  unverified-partial
// TODO(port): SplineGrayscale / Spline5 are PCURVE curve params; curve key encoding here is x,y,type,dt (type 2 = Smooth, 0 = Linear).
// TODO(port): engine particle values (EmitterTime/EmitterDuration/CustomData) are not in the Godot port; the generator must supply them.
// PoE: FieldGroup (3 finite-difference samples, eps 1e-4) is expanded inline; uv_height is unlinked (0).
// PoE: MultiplyConst3 0.03 (muddle), 0.0035 (noise tex), Epsilon 1e-4.
#ifndef POE_PARTICLES
void poeg_concavityshape_radial(vec2 uv, vec3 world_pos, mat3 tbn_basis, vec2 vtx_uv, vec3 vtx_pos,
		inout vec3 world_normal, float particle_phase, float emitter_phase, float particle_duration, float custom_data,
		float emitter_time, float emitter_duration, sampler2D elevation_shape, vec2 deformation_amplitude,
		vec2 deformation_frequency, sampler2D elevation_fade_controls, int lifetime_type, sampler2D noise_tex,
		vec2 elevation_amplitude, float customdata_multiplier) {
	float eps = 1e-4; // PoE Epsilon
	float amp = deformation_amplitude.x;
	float freq = deformation_frequency.x;
	float life = poe_lifetime(lifetime_type, particle_phase, emitter_phase, particle_duration, custom_data, customdata_multiplier, emitter_time, emitter_duration);
	float fade = clamp(poe_curvetex(elevation_fade_controls, life), 0.0, 1.0);
	// height multiplier (vertex-side radius, evolving noise)
	float r = 1.0 - clamp(length(vtx_uv - 0.5) * 2.0, 0.0, 1.0);
	vec3 np = vtx_pos * 0.03 * freq;
	float n = (poe_evolving_noise21(np.xy, np.z) - 0.5) * 2.0 * amp;
	float shape_r = clamp(r, 0.0, 1.0);
	float h_mult = poe_curvetex(elevation_shape, clamp(r + n * poe_curvetex(elevation_shape, shape_r), 0.0, 1.0)) * elevation_amplitude.x;
	// FieldGroup
	vec2 frame = poe_fieldgroup_frame(world_pos, uv);
	vec3 row0 = normalize(tbn_basis[0]) * frame.x;
	vec3 row1 = normalize(-tbn_basis[1]) * frame.y;
	float w2uv = 2.0 / (frame.x + frame.y);
	float inv_eps = 1.0 / max(1e-7, eps);
	float s[3];
	for (int i = 0; i < 3; i++) {
		vec2 off = vec2(i == 1 ? 1.0 : 0.0, i == 2 ? 1.0 : 0.0) * eps;
		vec2 suv = uv + off;
		vec3 swp = world_pos + off.x * row0 + off.y * row1;
		float oneminus = 1.0 - clamp(length(suv - 0.5) * 2.0, 0.0, 1.0);
		float noise = textureLod(noise_tex, (swp * 0.0035 * freq).xy, 0.0).x;
		float m = (noise - 0.5) * 2.0 * amp;
		float hgt = poe_curvetex(elevation_shape, clamp(oneminus + m * poe_curvetex(elevation_shape, clamp(oneminus, 0.0, 1.0)), 0.0, 1.0)) * fade;
		s[i] = hgt * w2uv;
	}
	vec3 field = vec3(s[0], (s[1] - s[0]) * inv_eps, (s[2] - s[0]) * inv_eps);
	vec3 tbn_n = poe_grad_to_normal_yfix(field.yz * h_mult);
	world_normal = poe_combineworldnormals(world_normal, tbn_basis * tbn_n, 1.0, 1.0, tbn_basis);
}
#endif

// @graph   general/fields/cracks/particles/groundbreak_radial.fxgraph
// @stage   PixelInit UVSetup Texturing_Init Texturing PreLighting
// @slot    in uv UV
// @slot    in world_pos WorldPosition
// @slot    in tbn_basis TbnBasis
// @slot    inout albedo AlbedoColor
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @slot    inout indirect IndirectColor
// @slot    inout pixel_tmp1 PixelTmp1
// @slot    inout pixel_normfield1 PixelTmpNormField1
// @slot    inout tbn_normal TbnNormal
// @slot    inout world_normal WorldNormal
// @engine  particle_phase ParticlePhase
// @engine  emitter_phase EmitterPhase
// @engine  particle_duration ParticleDuration
// @engine  custom_data CustomData
// @engine  emitter_time EmitterTime
// @engine  emitter_duration EmitterDuration
// @engine  node_id_hash NodeIDHash
// @engine  graph_id_hash GraphIDHash
// @engine  random_seed RandomSeed
// @engine  group_seed ParticleGroupSeed
// @engine  emitter_seed EmitterSeed
// @engine  synced_random_seed SyncedRandomSeed
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @engine  tile_ground_albedo_opaque TileGroundAlbedoOpaque
// @engine  tile_ground_specular_metal TileGroundSpecularMetal
// @engine  tile_ground_normal_mode TileGroundNormalSwizzle
// @param   smoothness_range float 0.0 "Smoothness Range"
// @texture pebbles_tex filter_linear_mipmap,repeat_enable "16F_JaggedRocks.dds"
// @texture cracks_texture filter_linear_mipmap,repeat_enable "Cracks Texture"
// @param   breaking_mask_shape curve 0,0,0,0;1,1,0,0 "Breaking Mask Shape"
// @param   moving_fade_controls curve 0,1,0,0;1,1,0,0 "Moving Fade Controls"
// @param   moving_fade_lifetime_type int{Particle Duration,Emitter Duration,At Spawn Time,Particle Age,Custom Data,Emitter Duration (Once)} Particle Duration "Moving Fade Lifetime Type"
// @param   moving_fade_max vec2 1.0,1.0 "Moving Fade Max"
// @param   randomness_type float 42.0 "Randomness Type"
// @param   closing_fade_controls curve 0,1,0,0;1,1,0,0 "Closing Fade Controls"
// @param   closing_fade_lifetime_type int{Particle Duration,Emitter Duration,At Spawn Time,Particle Age,Custom Data,Emitter Duration (Once)} Particle Duration "Closing Fade Lifetime Type"
// @param   closing_fade_max vec2 1.0,1.0 "Closing Fade Max"
// @param   mask_steepness float 0.8 "Mask Steepness"
// @texture noise_tex filter_linear_mipmap,repeat_enable "Noise_031.dds"
// @param   inner_material_mask_steepness float 0.8 "Inner Material Mask Steepness"
// @param   height vec2 -10.0,-10.0 "Height"
// @param   uv_type bool false "UV Type"
// @param   mask_deformation vec2 0.0,0.0 "Mask Deformation"
// @param   cracks_tile vec2 0.3,0.3 "Cracks Tile"
// @param   pebbles_frequency vec2 0.125,0.125 "Pebbles Frequency"
// @param   pebbles_amount vec2 3.0,3.0 "Pebbles Amount"
// @param   cracks_amount vec2 1.5,1.5 "Cracks Amount"
// @param   local_cracks_uv_collapse vec2 0.0,0.0 "( Local ) Cracks UV Collapse"
// @param   customdata_multiplier_for_moving_fade float 1.0 "CustomData Multiplier for Moving Fade"
// @param   customdata_multiplier_for_closing_fade float 1.0 "CustomData Multiplier for Closing Fade"
// @param   local_cracks_uv_randomness float 0.0 "( Local ) Cracks UV Randomness"
// @texture tile_ground_texture filter_linear_mipmap,repeat_enable "TileGroundTexture"
// @texture tile_ground_specular_tex filter_linear_mipmap,repeat_enable "TileGroundSpecularTex"
// @texture tile_ground_normal_texture filter_linear_mipmap,repeat_enable "TileGroundNormalTexture"
// @status  unverified-partial
// TODO(port): the PoE graph spans five stages (Texturing_Init, Texturing, PreLighting); it is merged into one function here.
//   Call it once per fragment; pixel_normfield1 is consumed in the same call (the PoE PixelTmpNormField1 hand-off is skipped).
// TODO(port): FieldGroup out_* values are taken from the sample at the uv itself (PoE overwrites them per loop iteration, the last
//   offset is eps = 1e-4 away, a negligible difference).
// TODO(port): engine inputs (emitter/particle phases, seeds, tile ground uniforms) have no Godot source; the generator must supply them.
// TODO(port): Spline5/SplineGrayscale are PCURVE curve params (key encoding x,y,type,dt).
// PoE: Randomness group: digit d = (randomness_type / 4^k) % 4 picks the k-th seed; 42 -> (2,2,2) -> constants (0.312, -126545, 5498).
// PoE: Variance pairs are lerped by the Hash33Stable chain (N3 -> hash01 -> hash02 -> hash03).
#ifndef POE_PARTICLES
void poeg_groundbreak_radial(vec2 uv, vec3 world_pos, mat3 tbn_basis, inout vec4 albedo, inout float glossiness,
		inout vec3 specular_color, inout vec4 indirect, inout vec4 pixel_tmp1, inout vec3 pixel_normfield1,
		inout vec3 tbn_normal, inout vec3 world_normal, float particle_phase, float emitter_phase,
		float particle_duration, float custom_data, float emitter_time, float emitter_duration, float node_id_hash,
		float graph_id_hash, float random_seed, float group_seed, float emitter_seed, float synced_random_seed,
		vec2 tile_ground_tiling, vec4 ground_scalemove_uv, int tile_ground_albedo_opaque,
		int tile_ground_specular_metal, int tile_ground_normal_mode, float smoothness_range, sampler2D pebbles_tex,
		sampler2D cracks_texture, sampler2D breaking_mask_shape, sampler2D moving_fade_controls,
		int moving_fade_lifetime_type, vec2 moving_fade_max, float randomness_type, sampler2D closing_fade_controls,
		int closing_fade_lifetime_type, vec2 closing_fade_max, float mask_steepness, sampler2D noise_tex,
		float inner_material_mask_steepness, vec2 height, bool uv_type, vec2 mask_deformation, vec2 cracks_tile,
		vec2 pebbles_frequency, vec2 pebbles_amount, vec2 cracks_amount, vec2 local_cracks_uv_collapse,
		float customdata_multiplier_for_moving_fade, float customdata_multiplier_for_closing_fade,
		float local_cracks_uv_randomness, sampler2D tile_ground_texture, sampler2D tile_ground_specular_tex,
		sampler2D tile_ground_normal_texture) {
	float eps = 1e-4; // PoE Epsilon
	// Randomness group
	int pre = int(randomness_type);
	int d0 = pre % 4;
	int d1 = (pre / 4) % 4;
	int d2 = (pre / 16) % 4;
	float r0 = d0 == 0 ? node_id_hash : (d0 == 1 ? graph_id_hash : 0.312); // PoE: 0.312
	float r1 = d1 == 0 ? random_seed : (d1 == 1 ? group_seed : -126545.0); // PoE: -126545
	float r2 = d2 == 0 ? emitter_seed : (d2 == 1 ? synced_random_seed : 5498.0); // PoE: 5498
	vec3 n3 = poe_hs(vec3(r0, r1, r2));
	vec3 h01 = poe_hs(n3);
	vec3 h02 = poe_hs(h01);
	vec3 h03 = poe_hs(h02);
	// fades
	float move_life = poe_lifetime(moving_fade_lifetime_type, particle_phase, emitter_phase, particle_duration, custom_data, customdata_multiplier_for_moving_fade, emitter_time, emitter_duration);
	float close_life = poe_lifetime(closing_fade_lifetime_type, particle_phase, emitter_phase, particle_duration, custom_data, customdata_multiplier_for_closing_fade, emitter_time, emitter_duration);
	float move_fade = max(poe_curvetex(moving_fade_controls, move_life), 0.0) * mix(moving_fade_max.x, moving_fade_max.y, n3.x);
	float close_fade = max(poe_curvetex(closing_fade_controls, close_life), 0.0) * mix(closing_fade_max.x, closing_fade_max.y, n3.z);
	// variance values
	float maskdef = mix(mask_deformation.x, mask_deformation.y, h03.y);
	float tile = mix(cracks_tile.x, cracks_tile.y, h01.y);
	float peb_f = mix(pebbles_frequency.x, pebbles_frequency.y, h02.y);
	float peb_a = mix(pebbles_amount.x, pebbles_amount.y, h02.z);
	float crk_a = mix(cracks_amount.x, cracks_amount.y, h03.z);
	float collapse = mix(local_cracks_uv_collapse.x, local_cracks_uv_collapse.y, h02.x);
	float h_mult = mix(height.x, height.y, n3.y);
	vec2 rand_off = h01.xz * local_cracks_uv_randomness;
	// FieldGroup
	vec2 frame = poe_fieldgroup_frame(world_pos, uv);
	vec3 row0 = normalize(tbn_basis[0]) * frame.x;
	vec3 row1 = normalize(-tbn_basis[1]) * frame.y;
	float w2uv = 2.0 / (frame.x + frame.y);
	float inv_eps = 1.0 / max(1e-7, eps);
	float s[3];
	float o_mask = 0.0;
	float o_center = 0.0;
	float o_value = 0.0;
	float o_cracks = 0.0;
	for (int i = 0; i < 3; i++) {
		vec2 off = vec2(i == 1 ? 1.0 : 0.0, i == 2 ? 1.0 : 0.0) * eps;
		vec2 suv = uv + off;
		vec3 swp = world_pos + off.x * row0 + off.y * row1;
		vec2 c = suv - 0.5; // PoE: -0.5
		float len = length(c);
		float two_len = len * 2.0; // PoE: 2.0
		float sat0 = clamp(1.0 - two_len, 0.0, 1.0);
		float noise = textureLod(noise_tex, (swp * 0.0017).xy, 0.0).x; // PoE: 0.0017
		float add1 = clamp(two_len, 0.0, 1.0) * ((noise - 0.5) * 2.0 * maskdef) - maskdef;
		float lerp1 = mix(-1.0 + maskdef, maskdef, move_fade); // PoE: -1
		float add2 = sat0 + add1 + lerp1;
		float shape = poe_curvetex(breaking_mask_shape, clamp(add2, 0.0, 1.0));
		float hv = shape * close_fade; // Multiply#8
		vec2 w25 = (swp * 0.025).xy; // PoE: 0.025
		vec2 crack_uv_world = w25 * tile;
		vec2 crack_uv_local = c * poe_power(len, collapse) * tile + rand_off;
		vec2 crack_uv = uv_type ? crack_uv_local : crack_uv_world;
		float crack_v = textureLod(cracks_texture, crack_uv, 0.0).x * crk_a; // Multiply#11
		float peb_v = textureLod(pebbles_tex, w25 * peb_f, 0.0).x * peb_a; // Multiply#10
		float mx = max(crack_v, hv * peb_v);
		float center = (1.0 - hv) * mx; // Multiply#5
		float wh = poe_ss(center, mask_steepness, hv);
		s[i] = wh * w2uv; // PoE: uv_height unlinked
		if (i == 0) {
			o_mask = wh;
			o_center = center;
			o_value = hv;
			o_cracks = 1.0 - crack_v;
		}
	}
	vec3 field = vec3(s[0], (s[1] - s[0]) * inv_eps, (s[2] - s[0]) * inv_eps);
	// Texturing_Init
	float inner = poe_ss(o_center, inner_material_mask_steepness, o_value);
	pixel_tmp1.xyz = vec3(inner, o_mask, o_cracks);
	pixel_normfield1 = field;
	float cs = smoothstep(0.0, max(smoothness_range, eps), o_mask); // PoE CheapSmoothstep, max(range, Epsilon)
	// tile ground material
	vec2 guv = poe_tilegrounduvs(world_pos, false, tile_ground_tiling, ground_scalemove_uv);
	vec4 sa; vec4 ss;
	poe_sample_matoverride(tile_ground_texture, tile_ground_specular_tex, guv, tile_ground_albedo_opaque, sa, ss);
	vec4 g_albedo; vec3 g_spec; float metallic;
	poe_matoverride_albedospec(sa, ss, tile_ground_albedo_opaque, tile_ground_specular_metal, g_albedo, g_spec, metallic);
	vec4 ns = poe_materialoverridenormal(texture(tile_ground_normal_texture, guv), tile_ground_normal_mode);
	albedo.rgb = mix(g_albedo.rgb, vec3(0.0), metallic);
	albedo.a = clamp(cs, 0.0, 1.0);
	glossiness = ns.w;
	specular_color = mix(vec3(0.04), g_spec, metallic); // PoE: 0.04
	indirect.w = ns.z;
	// Texturing: field normal combined with the incoming tbn normal (scale1 = scale2 = 1)
	vec3 fn = poe_grad_to_normal_yfix(field.yz * h_mult);
	vec2 cxy = tbn_normal.xy + fn.xy;
	tbn_normal = vec3(cxy, sqrt(max(1.0 - dot(cxy, cxy), 0.0)));
	// PreLighting: ground normal
	mat3 basis = poe_getgroundtbn();
	vec3 gtbn = poe_normaltextotbn(ns.x, ns.y, 1.0);
	world_normal = poe_combineworldnormals(world_normal, basis * gtbn, 1.0, 1.0, basis);
}
#endif

// @graph   general/inherit_samplealbedoalpha_prelightfinal.fxgraph
// @stage   PreLighting_Final
// @slot    inout albedo AlbedoColor
// @engine  local_uv LocalUV
// @engine  tile_ground_albedo_opaque MaterialOverrideOpaqueMode
// @engine  tile_ground_specular_metal MaterialOverrideMetalMode
// @texture override_albedo_tex filter_linear_mipmap,repeat_enable "SampleAlbedoTexture"
// @texture override_specular_tex filter_linear_mipmap,repeat_enable "SampleAlbedoTexture (specular)"
// @status  unverified-partial
// TODO(port): PoE SampleAlbedoTexture is an engine node reading the object's albedo texture; mapped to the shared material-override sampler pair.
void poeg_inherit_samplealbedoalpha_prelightfinal(inout vec4 albedo, vec2 local_uv, int tile_ground_albedo_opaque,
		int tile_ground_specular_metal, sampler2D override_albedo_tex, sampler2D override_specular_tex) {
	vec4 sa; vec4 ss;
	poe_sample_matoverride(override_albedo_tex, override_specular_tex, local_uv, tile_ground_albedo_opaque, sa, ss);
	vec4 a; vec3 sp; float metallic;
	poe_matoverride_albedospec(sa, ss, tile_ground_albedo_opaque, tile_ground_specular_metal, a, sp, metallic);
	albedo.a = clamp(albedo.a * a.w, 0.0, 1.0);
}

// @graph   general/normalvariancetoroughness.fxgraph
// @stage   UVSetup PreLighting_Final
// @slot    in world_normal WorldNormal
// @slot    inout glossiness Glossiness
// @param   amount float 1.0 "Amount"
// @status  unverified
#ifndef POE_PARTICLES
void poeg_normalvariancetoroughness(vec3 world_normal, inout float glossiness, float amount) {
	vec3 dx = dFdx(world_normal);
	vec3 dy = dFdy(world_normal);
	float d = (dot(dx, dx) + dot(dy, dy)) * amount;
	float a = 1.0 - glossiness;
	a = a * a + d;
	glossiness = clamp(1.0 - sqrt(a), 0.0, 1.0);
}
#endif

// @graph   general/perparticle_emissivemulti_prelight.fxgraph
// @stage   PreLighting
// @slot    inout emissive EmissiveColor
// @engine  random_seed RandomSeed
// @param   variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @param   min_max_variance vec2 0.0,1.0 "00. Min & Max Variance"
// @status  unverified
void poeg_perparticle_emissivemulti_prelight(inout vec3 emissive, float random_seed, vec2 variance_steepness, vec2 min_max_variance) {
	float t = poe_ss(variance_steepness.x, variance_steepness.y, random_seed);
	emissive *= poe_fit(t, 0.0, 1.0, min_max_variance.x, min_max_variance.y); // PoE: FitRange in 0..1
}

// @graph   general/environmentcolor_multi.fxgraph
// @stage   PreLighting_Final
// @slot    inout albedo AlbedoColor
// @engine  dust_color DustColor
// @param   dust_color_saturation_bias float 1.0 "- DUST COLOR Saturation Bias"
// @param   dust_color_brightness_bias float 1.0 "- DUST COLOR Brightness Bias"
// @param   intensity float 1.0 "- Intensity"
// @status  unverified
void poeg_environmentcolor_multi(inout vec4 albedo, vec4 dust_color, float dust_color_saturation_bias, float dust_color_brightness_bias, float intensity) {
	vec3 hsv = poe_rgbtohsv(dust_color.rgb);
	hsv.y *= dust_color_saturation_bias;
	vec3 c = poe_hsvtorgb(hsv) * dust_color_brightness_bias;
	albedo.rgb = mix(albedo.rgb, albedo.rgb * c, intensity);
}

// @graph   general/environmentcolor_override.fxgraph
// @stage   PreLighting_Final
// @slot    inout albedo AlbedoColor
// @engine  dust_color DustColor
// @param   dust_color_saturation_bias float 1.0 "- DUST COLOR Saturation Bias"
// @param   dust_color_brightness_bias float 1.0 "- DUST COLOR Brightness Bias"
// @param   intensity float 1.0 "- Intensity"
// @status  unverified
void poeg_environmentcolor_override(inout vec4 albedo, vec4 dust_color, float dust_color_saturation_bias, float dust_color_brightness_bias, float intensity) {
	vec3 hsv = poe_rgbtohsv(dust_color.rgb);
	hsv.y *= dust_color_saturation_bias;
	vec3 c = poe_hsvtorgb(hsv) * dust_color_brightness_bias;
	albedo.rgb = mix(albedo.rgb, vec3(poe_grayscale(albedo.rgb)) * c, intensity);
}

// @graph   general/environmentcolor_overridesss.fxgraph
// @stage   PreLighting_Final
// @slot    inout albedo AlbedoColor
// @slot    inout subsurface SubsurfaceColor
// @engine  dust_color DustColor
// @param   dust_color_saturation_bias float 1.0 "- DUST COLOR Saturation Bias"
// @param   dust_color_brightness_bias float 1.0 "- DUST COLOR Brightness Bias"
// @param   intensity_albedo float 1.0 "- Intensity Albedo"
// @param   intensity_sss float 0.0 "- Intensity SSS"
// @status  unverified
void poeg_environmentcolor_overridesss(inout vec4 albedo, inout vec3 subsurface, vec4 dust_color,
		float dust_color_saturation_bias, float dust_color_brightness_bias, float intensity_albedo, float intensity_sss) {
	vec3 hsv = poe_rgbtohsv(dust_color.rgb);
	hsv.y *= dust_color_saturation_bias;
	vec3 c = poe_hsvtorgb(hsv) * dust_color_brightness_bias;
	albedo.rgb = mix(albedo.rgb, vec3(poe_grayscale(albedo.rgb)) * c, intensity_albedo);
	subsurface = mix(subsurface, vec3(poe_grayscale(subsurface)) * c, intensity_sss);
}

// @graph   general/globallit_surface.fxgraph
// @stage   PreLighting
// @slot    inout albedo AlbedoColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout translucency SubsurfaceTranslucency
// @slot    inout front_scattering SubsurfaceFrontScattering
// @status  unverified
void poeg_globallit_surface(inout vec4 albedo, inout vec3 subsurface, inout float translucency, inout float front_scattering) {
	subsurface = albedo.rgb * 1.0; // PoE: 1.0
	albedo.rgb = albedo.rgb * 0.0; // PoE: MultiplyConst3 {} = 0
	translucency = 1000.0; // PoE: 1000
	front_scattering = 1.0;
}

#endif // POEG_PRELIGHT_01_INC
