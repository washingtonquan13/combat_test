// PoE2 water renderer port (renderer/water.ffx). LAB/REFERENCE ONLY: PoE-derived shader code never ships.
// One function per meaningful PoE function, prefixed poe_water_, each in its own #ifndef guard.
// Sections follow the 13 DECLARATIONS blocks of the source, in source order.
//
// Conventions:
//  * PoE world space is centimetres with Z pointing DOWN (heights are -Z). poe_g2p / poe_p2g (poe_nodes)
//    convert to/from Godot metres Y-up. Every "world" position/direction here is in PoE world space.
//  * PoE Field {value, gradient} is a vec3: x = value, yz = gradient (same as poe_fieldmul).
//  * HLSL float2x2(a,b,c,d) has ROWS (a,b),(c,d); built here with poe_water_h2(a,b,c,d).
//    HLSL mul(M, v) -> M * v ; mul(v, M) -> v * M ; mul(A, B) -> A * B.
//  * View space: PoE view space is +Z forward. This port uses GODOT view space (-Z forward, from
//    VIEW_MATRIX / INV_PROJECTION_MATRIX) scaled to centimetres. Ray marches that are written in terms of
//    view-space length / dot products are frame independent; the two places that hard-code the PoE forward
//    axis (CastScreenRay thickness, GetViewDir near plane) are adapted and commented.
//  * Godot 4 Vulkan uses reversed Z (raw depth 1 = near, 0 = far). Depth comparisons are flipped where noted.
//  * Engine-global data PoE reads implicitly (camera, matrices, pass uniforms, lighting) comes in as
//    params: PoeWaterGlobals (pass uniforms), PoeWaterProps (material), PoeWaterScreen (matrices + size).
//  * Textures are always passed as sampler2D params (they cannot live in structs).
//  * DETAIL_LEVEL = 0 everywhere: 3 ray-march iterations, 3 Foam3 layers, 1 surface solver iteration.
//  * Frame-to-dynamic resolution scale = 1; subscene transform = identity (unverified-partial).
#ifndef POE_WATER_INC
#define POE_WATER_INC

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ---------------------------------------------------------------- shared structs

#ifndef POE_WATER_STRUCT_GLOBALS
#define POE_WATER_STRUCT_GLOBALS
// unverified-partial: PoE pass uniforms (set per scene by the engine; no defaults in the source).
struct PoeWaterGlobals {
	vec4 water_color_terrain;     // water_color_terrain (sRGB colour, a = density)
	vec2 wind_direction;          // water_wind_direction
	float wind_speed;             // water_wind_speed
	float directionness;          // water_directionness
	float swell_intensity;        // water_swell_intensity
	float swell_height;           // water_swell_height
	float swell_angle;            // water_swell_angle
	float swell_period;           // water_swell_period
	float flow_intensity;         // water_flow_intensity
	float flow_foam;              // water_flow_foam
	float sum_longitude;          // shoreline_sum_longitude
	vec4 shoreline_aabb;          // shoreline_coords_minmax (PoE world xy min, xy max)
	vec4 flowmap_aabb;            // flowmap_minmax (PoE world xy min, xy max)
	float subsurface_scattering;  // water_subsurface_scattering
	bool debug;                   // water debug view
};
#endif

#ifndef POE_WATER_STRUCT_PROPS
#define POE_WATER_STRUCT_PROPS
// WaterProps (procedural_waves): material-level water parameters.
struct PoeWaterProps {
	vec4 color_open;        // sRGB colour, a = medium density
	float wind_intensity;
	float caustics_mult;
	float refraction_index;
	float dispersion;
	float reflectiveness;
	float clarity;
};
#endif

#ifndef POE_WATER_STRUCT_SCREEN
#define POE_WATER_STRUCT_SCREEN
// Engine view data PoE reads from globals. proj/inv_proj = PROJECTION_MATRIX/INV_PROJECTION_MATRIX,
// view/inv_view = VIEW_MATRIX/INV_VIEW_MATRIX, screen_size = VIEWPORT_SIZE.
struct PoeWaterScreen {
	mat4 proj;
	mat4 inv_proj;
	mat4 view;
	mat4 inv_view;
	vec2 screen_size;
};
#endif

#ifndef POE_WATER_STRUCT_PLANAR_STATE
#define POE_WATER_STRUCT_PLANAR_STATE
struct PoeWaterPlanarState {
	vec3 height_field;            // Field
	vec4 foam_color;
	vec2 turbulence_offset;
	float ground_water_ratio;
	float water_to_terrain_ratio;
	float foam_ripple_dampening;
	float bubble_ratio;
};
#endif

#ifndef POE_WATER_STRUCT_VOLUME_STATE
#define POE_WATER_STRUCT_VOLUME_STATE
struct PoeWaterVolumeState {
	PoeWaterPlanarState wave_state;
	vec3 normal;     // PoE world (Z down, so "up" is -Z)
	float curvature;
	vec3 world_pos;
};
#endif

#ifndef POE_WATER_STRUCT_SHORE_PHASE
#define POE_WATER_STRUCT_SHORE_PHASE
struct PoeWaterShorePhase {
	float ocean_dist;
	float shore_dist;
	float longitude;
	float intensity;
};
#endif

#ifndef POE_WATER_STRUCT_SHORE_PHASE_FIELDS
#define POE_WATER_STRUCT_SHORE_PHASE_FIELDS
struct PoeWaterShorePhaseFields {
	vec3 ocean_dist;
	vec3 shore_dist;
	vec3 longitude;
	vec3 intensity;
};
#endif

#ifndef POE_WATER_STRUCT_FLOW_FIELD
#define POE_WATER_STRUCT_FLOW_FIELD
struct PoeWaterFlowField {
	vec2 offset;
	vec3 surface;   // Field
	float foam_intensity;
};
#endif

#ifndef POE_WATER_STRUCT_RAYTRACE_RESULT
#define POE_WATER_STRUCT_RAYTRACE_RESULT
struct PoeWaterRaytraceResult {
	bool is_found;
	vec3 view_point;
};
#endif

#ifndef POE_WATER_STRUCT_RAY_STEP
#define POE_WATER_STRUCT_RAY_STEP
struct PoeWaterRayStep {
	vec3 ray_point;
	vec3 surface_point;
	float depth_error;
};
#endif

#ifndef POE_WATER_STRUCT_RAY_CTX
#define POE_WATER_STRUCT_RAY_CTX
// Perspective-correct screen-space raymarch context.
struct PoeWaterRayCtx {
	vec3 screen_origin;
	vec3 screen_delta;
	vec3 vdz_origin;
	vec3 vdz_delta;
};
#endif

#ifndef POE_WATER_STRUCT_MEDIUM_COLOR
#define POE_WATER_STRUCT_MEDIUM_COLOR
struct PoeWaterMediumColor {
	vec4 diffuse;
	vec3 subsurface;
	vec3 mult;
};
#endif

#ifndef POE_WATER_STRUCT_REFRACTED_SURFACE
#define POE_WATER_STRUCT_REFRACTED_SURFACE
struct PoeWaterRefractedSurface {
	vec3 light;
	vec3 world_pos;
};
#endif

#ifndef POE_WATER_STRUCT_INTERP_NODES2
#define POE_WATER_STRUCT_INTERP_NODES2
struct PoeWaterInterpNodes2 {
	vec2 phases;
	vec2 seeds;
	vec2 weights;
};
#endif

#ifndef POE_WATER_STRUCT_SURFACE_DATA
#define POE_WATER_STRUCT_SURFACE_DATA
struct PoeWaterSurfaceData {
	float specular;
	vec3 albedo;
	vec3 subsurface;
	float translucency;
	float front_scattering;
	float glossiness;
	float phong_exponent;
};
#endif

#ifndef POE_WATER_STRUCT_LIGHTING
#define POE_WATER_STRUCT_LIGHTING
// Lighting terms BuildWaterRefraction consumes (PoE engine lighting outputs).
struct PoeWaterLighting {
	vec3 specular;
	vec3 diffuse;
	vec3 indirect;
	vec3 ambient;
	vec3 subsurface;
};
#endif

// ---------------------------------------------------------------- small shared helpers

// HLSL float2x2(a, b, c, d): rows (a, b), (c, d).
#ifndef POE_WATER_H2
#define POE_WATER_H2
mat2 poe_water_h2(float a, float b, float c, float d) { return mat2(vec2(a, c), vec2(b, d)); }
#endif

// HLSL fmod (sign of x).
#ifndef POE_WATER_FMOD
#define POE_WATER_FMOD
float poe_water_fmod(float x, float y) { return x - y * trunc(x / y); }
#endif

// Spline (external include): 3v^2 - 2v^3.
#ifndef POE_WATER_SPLINE
#define POE_WATER_SPLINE
float poe_water_spline(float v) { return 3.0 * v * v - 2.0 * v * v * v; }
#endif

// GetLinearInterpNodes (external include).
#ifndef POE_WATER_LINEAR_INTERP_NODES
#define POE_WATER_LINEAR_INTERP_NODES
PoeWaterInterpNodes2 poe_water_linear_interp_nodes(float phase) {
	vec2 gp = vec2(0.5, 0.0) + vec2(phase * 0.5);
	PoeWaterInterpNodes2 r;
	r.phases = fract(gp);
	r.seeds = floor(gp) * 2.0 + vec2(0.0, 1.0);
	r.weights = min(r.phases, vec2(1.0) - r.phases) * 2.0;
	return r;
}
#endif

// ================================================================ DECLARATIONS ocean_colour

#ifndef POE_WATER_OCEAN_BASE_COLOUR
#define POE_WATER_OCEAN_BASE_COLOUR
vec4 poe_water_ocean_base_colour() { return vec4(0.01, 0.04, 0.03, 0.5); }
#endif

// ================================================================ DECLARATIONS depth_projection

// ReadNonlinearDepth: linear-filtered raw depth (filter comes from the caller's depth uniform hint).
#ifndef POE_WATER_READ_NONLINEAR_DEPTH
#define POE_WATER_READ_NONLINEAR_DEPTH
float poe_water_read_nonlinear_depth(sampler2D depth_tex, vec2 sp) { return textureLod(depth_tex, sp, 0.0).r; }
#endif

// ReadNearestNonlinearDepth: point-sampled raw depth.
#ifndef POE_WATER_READ_NEAREST_NONLINEAR_DEPTH
#define POE_WATER_READ_NEAREST_NONLINEAR_DEPTH
float poe_water_read_nearest_nonlinear_depth(sampler2D depth_tex, vec2 sp) {
	ivec2 sz = textureSize(depth_tex, 0);
	ivec2 pc = clamp(ivec2(sp * vec2(sz)), ivec2(0), sz - ivec2(1));
	return texelFetch(depth_tex, pc, 0).r;
}
#endif

// CompareNonlinearDepth: PoE uses a hardware comparison sampler.
// unverified-partial: comparison-sampler state unknown; Godot reversed-Z -> "scene is in front" is depth >= ref.
#ifndef POE_WATER_COMPARE_NONLINEAR_DEPTH
#define POE_WATER_COMPARE_NONLINEAR_DEPTH
float poe_water_compare_nonlinear_depth(sampler2D depth_tex, vec2 sp, float ref_depth) {
	return step(ref_depth, poe_water_read_nonlinear_depth(depth_tex, sp));
}
#endif

// Unproject(screen_point, depth, inv_matrix): NDC (Vulkan z 0..1, no y flip in Godot) -> space of inv_matrix.
#ifndef POE_WATER_UNPROJECT
#define POE_WATER_UNPROJECT
vec3 poe_water_unproject(vec2 sp, float depth, mat4 inv_m) {
	vec4 c = inv_m * vec4(sp * 2.0 - 1.0, depth, 1.0);
	return c.xyz / c.w;
}
#endif

// Project(point, matrix) -> (screen uv, ndc z). Point is in the matrix's input space (Godot metres).
#ifndef POE_WATER_PROJECT
#define POE_WATER_PROJECT
vec3 poe_water_project(mat4 m, vec3 p) {
	vec4 c = m * vec4(p, 1.0);
	return vec3(c.xy / c.w * 0.5 + 0.5, c.z / c.w);
}
#endif

// GetWorldPoint(screen_point, depth): inverse view-projection; returned in PoE world cm.
#ifndef POE_WATER_GET_WORLD_POINT
#define POE_WATER_GET_WORLD_POINT
vec3 poe_water_get_world_point(vec2 sp, float depth, PoeWaterScreen sc) {
	vec3 vp = poe_water_unproject(sp, depth, sc.inv_proj);
	return poe_g2p((sc.inv_view * vec4(vp, 1.0)).xyz);
}
#endif

// GetScreenPointFromWorld -> (uv, ndc z).
#ifndef POE_WATER_GET_SCREEN_POINT_FROM_WORLD
#define POE_WATER_GET_SCREEN_POINT_FROM_WORLD
vec3 poe_water_get_screen_point_from_world(vec3 world_pos, PoeWaterScreen sc) {
	vec3 vp = (sc.view * vec4(poe_p2g(world_pos), 1.0)).xyz;
	return poe_water_project(sc.proj, vp);
}
#endif

// GetWorldPosFromScreenPoint = GetWorldPoint(sp, nearest depth).
#ifndef POE_WATER_GET_WORLD_POS_FROM_SCREEN_POINT
#define POE_WATER_GET_WORLD_POS_FROM_SCREEN_POINT
vec3 poe_water_get_world_pos_from_screen_point(sampler2D depth_tex, vec2 sp, PoeWaterScreen sc) {
	return poe_water_get_world_point(sp, poe_water_read_nearest_nonlinear_depth(depth_tex, sp), sc);
}
#endif

// GetWorldDir: PoE unprojects at depth 0 (near). Godot reversed-Z near plane is depth 1.
#ifndef POE_WATER_GET_WORLD_DIR
#define POE_WATER_GET_WORLD_DIR
vec3 poe_water_get_world_dir(vec2 sp, vec3 camera_pos, PoeWaterScreen sc) {
	return normalize(poe_water_get_world_point(sp, 1.0, sc) - camera_pos);
}
#endif

#ifndef POE_WATER_GET_PIXEL_TEX_SIZE
#define POE_WATER_GET_PIXEL_TEX_SIZE
vec2 poe_water_get_pixel_tex_size(float mip, vec2 viewport_size) { return vec2(1.0) / (viewport_size / exp2(mip)); }
#endif

// unverified-partial: frame-to-dynamic resolution scale is engine data (1 in the lab).
#ifndef POE_WATER_GET_PIXEL_SCREEN_SIZE
#define POE_WATER_GET_PIXEL_SCREEN_SIZE
vec2 poe_water_get_pixel_screen_size(float mip, vec2 viewport_size, vec2 dynamic_scale) {
	return poe_water_get_pixel_tex_size(mip, viewport_size) / dynamic_scale;
}
#endif

#ifndef POE_WATER_SCREEN_TO_PIXEL_COORD
#define POE_WATER_SCREEN_TO_PIXEL_COORD
ivec2 poe_water_screen_to_pixel_coord(vec2 sc, vec2 pixel_screen_size) { return ivec2(sc / pixel_screen_size); }
#endif

#ifndef POE_WATER_TEX_TO_PIXEL_COORD
#define POE_WATER_TEX_TO_PIXEL_COORD
ivec2 poe_water_tex_to_pixel_coord(vec2 tc, vec2 pixel_tex_size) { return ivec2(tc / pixel_tex_size); }
#endif

#ifndef POE_WATER_PIXEL_TO_TEX_COORD
#define POE_WATER_PIXEL_TO_TEX_COORD
vec2 poe_water_pixel_to_tex_coord(ivec2 p, vec2 pixel_tex_size) { return (vec2(p) + 0.5) * pixel_tex_size; }
#endif

#ifndef POE_WATER_PIXEL_TO_SCREEN_COORD
#define POE_WATER_PIXEL_TO_SCREEN_COORD
vec2 poe_water_pixel_to_screen_coord(ivec2 p, vec2 pixel_screen_size) { return (vec2(p) + 0.5) * pixel_screen_size; }
#endif

#ifndef POE_WATER_TEX_TO_SCREEN_COORD
#define POE_WATER_TEX_TO_SCREEN_COORD
vec2 poe_water_tex_to_screen_coord(vec2 tc, vec2 pixel_tex_size, vec2 pixel_screen_size) { return tc / pixel_tex_size * pixel_screen_size; }
#endif

#ifndef POE_WATER_SCREEN_TO_TEX_COORD
#define POE_WATER_SCREEN_TO_TEX_COORD
vec2 poe_water_screen_to_tex_coord(vec2 sc, vec2 pixel_tex_size, vec2 pixel_screen_size) { return sc / pixel_screen_size * pixel_tex_size; }
#endif

// GetScreenDepthNorm: world-space normal of the depth buffer from 4 neighbour pixels.
#ifndef POE_WATER_GET_SCREEN_DEPTH_NORM
#define POE_WATER_GET_SCREEN_DEPTH_NORM
vec3 poe_water_get_screen_depth_norm(sampler2D depth_tex, vec2 sp, float max_dist, PoeWaterScreen sc) {
	vec2 px = poe_water_get_pixel_screen_size(0.0, sc.screen_size, vec2(1.0));
	vec3 s4 = poe_water_get_world_pos_from_screen_point(depth_tex, sp, sc);
	vec3 s0 = poe_water_get_world_pos_from_screen_point(depth_tex, sp + vec2(px.x, 0.0), sc);
	vec3 s1 = poe_water_get_world_pos_from_screen_point(depth_tex, sp - vec2(px.x, 0.0), sc);
	vec3 s2 = poe_water_get_world_pos_from_screen_point(depth_tex, sp + vec2(0.0, px.y), sc);
	vec3 s3 = poe_water_get_world_pos_from_screen_point(depth_tex, sp - vec2(0.0, px.y), sc);
	float md2 = max_dist * max_dist;
	if (dot(s0 - s4, s0 - s4) > md2) s0 = s4;
	if (dot(s1 - s4, s1 - s4) > md2) s1 = s4;
	if (dot(s2 - s4, s2 - s4) > md2) s2 = s4;
	if (dot(s3 - s4, s3 - s4) > md2) s3 = s4;
	vec3 n0 = cross(s3 - s1, s0 - s1);
	vec3 n1 = cross(s1 - s2, s3 - s2);
	vec3 n2 = cross(s2 - s0, s1 - s0);
	vec3 n3 = cross(s0 - s3, s2 - s3);
	n0 /= max(1e-3, length(n0));
	n1 /= max(1e-3, length(n1));
	n2 /= max(1e-3, length(n2));
	n3 /= max(1e-3, length(n3));
	vec3 n = n0 + n1 + n2 + n3;
	n /= max(1e-3, length(n));
	if (sp.x < px.x || sp.x + px.x > 1.0 || sp.y < px.y || sp.y + px.y > 1.0) n = vec3(0.0);
	return n;
}
#endif

// ================================================================ DECLARATIONS texture_fields

// GetTextureField: r = value, (g - r, b - r) / eps(1e-2) = gradient.
#ifndef POE_WATER_TEXTURE_FIELD
#define POE_WATER_TEXTURE_FIELD
vec3 poe_water_texture_field(sampler2D tex, vec2 uv) {
	vec3 s = textureLod(tex, uv, 0.0).rgb;
	return vec3(s.r, vec2(s.g - s.r, s.b - s.r) * 100.0);
}
#endif

// ================================================================ DECLARATIONS rain_surface

#ifndef POE_WATER_RAIN_FIELD
#define POE_WATER_RAIN_FIELD
vec3 poe_water_rain_field(sampler2D rain_heightmap, vec2 uv, vec2 flow_strength, float t, float period) {
	vec2 gp = vec2(t / period, t / period + 0.5);
	vec2 ph = fract(gp);
	vec2 idx = gp - ph;
	vec2 op = vec2(1.0) - ph;
	vec2 off0 = fract(vec2(0.42, 0.3) * idx.x);
	vec3 hf0 = poe_water_texture_field(rain_heightmap, uv + flow_strength * ph.x + off0);
	vec2 off1 = fract(vec2(0.16, 0.7) * idx.y);
	vec3 hf1 = poe_water_texture_field(rain_heightmap, uv + flow_strength * ph.y + off1);
	const float ring_width = 0.5;
	vec2 rp = poe_sat2(vec2((hf0.x - 1.0 + ph.x) / ring_width, (hf1.x - 1.0 + ph.y) / ring_width));
	const float rpm = 13.0;
	vec3 res = vec3(0.0);
	res.x += cos(rp.x * rpm) * rp.x * (1.0 - rp.x) * op.x;
	res.yz += -rpm * hf0.yz / ring_width * sin(rp.x * rpm) * rp.x * (1.0 - rp.x) * op.x;
	res.x += cos(rp.y * rpm) * rp.y * (1.0 - rp.y) * op.y;
	res.yz += -rpm * hf1.yz / ring_width * sin(rp.y * rpm) * rp.y * (1.0 - rp.y) * op.y;
	return res;
}
#endif

// ================================================================ DECLARATIONS flowing_surface

#ifndef POE_WATER_SAMPLE_FLOWING_TEXTURE
#define POE_WATER_SAMPLE_FLOWING_TEXTURE
vec4 poe_water_sample_flowing_texture(sampler2D tex, vec2 uv, vec2 flow_strength, float phase_offset, float t, float period, float seed) {
	PoeWaterInterpNodes2 nodes = poe_water_linear_interp_nodes(t / period);
	vec4 res = vec4(0.0);
	for (int i = 0; i < 2; i++) {
		vec3 h = poe_hash33(vec3(nodes.seeds[i], seed, 0.0));
		vec2 node_uv = uv + h.xy - flow_strength * period * (nodes.phases[i] * 2.0 - 1.0 + phase_offset);
		res += texture(tex, node_uv) * nodes.weights[i];
	}
	return res;
}
#endif

#ifndef POE_WATER_RAND
#define POE_WATER_RAND
float poe_water_rand(vec2 v) { return fract(sin(dot(v, vec2(12.9898, 78.233))) * 43758.5453); }
#endif

#ifndef POE_WATER_FLOWING_PATCH
#define POE_WATER_FLOWING_PATCH
vec3 poe_water_flowing_patch(sampler2D wave_heightmap, vec2 planar_pos, vec2 node_pos, vec2 flow_vec, float t) {
	vec2 flow_dir = normalize(flow_vec);
	float flow_speed = length(flow_vec);
	float speed_factor = poe_sat(1.0 - 1.0 / (1.0 + 0.05 * flow_speed));
	float freq = 1.0 / 300.0;
	float stretch = mix(2.0, 15.0, pow(speed_factor, 2.0));
	float height_mult = mix(0.0, 1.5, speed_factor) * 10.0;
	mat2 rot = poe_water_h2(flow_dir.x, flow_dir.y, -flow_dir.y, flow_dir.x);
	mat2 scale_m = poe_water_h2(stretch, 0.0, 0.0, 1.0) * freq;
	const float period = 3.0;
	vec2 gp = vec2(t / period, t / period + 0.5);
	vec2 ph = fract(gp);
	vec2 idx = gp - ph;
	mat2 res_m = scale_m * rot;
	vec2 suv = res_m * (planar_pos - node_pos);
	vec2 scroll = ph * flow_speed * period;
	vec2 scroll_dir = scale_m * vec2(1.0, 0.0);
	vec3 f0 = poe_water_texture_field(wave_heightmap, suv + poe_hash33(vec3(node_pos, idx.x)).xy - scroll_dir * scroll.x) * height_mult;
	f0.yz = transpose(res_m) * f0.yz;
	vec3 f1 = poe_water_texture_field(wave_heightmap, suv + poe_hash33(vec3(node_pos, idx.y)).yz - scroll_dir * scroll.y) * height_mult;
	f1.yz = transpose(res_m) * f1.yz;
	vec2 op = ph * (vec2(1.0) - ph);
	return f0 * op.x + f1 * op.y;
}
#endif

#ifndef POE_WATER_QUAD_INTERP_NODE
#define POE_WATER_QUAD_INTERP_NODE
void poe_water_quad_interp_node(vec2 planar_pos, float grid_step, int node_index, out vec2 node_pos, out float node_weight) {
	vec2 offs[4] = { vec2(0.0, 0.0), vec2(0.5, 0.0), vec2(0.5, 0.5), vec2(0.0, 0.5) };
	vec2 o = offs[node_index];
	node_pos = (floor(planar_pos / grid_step + o) + 0.5 - o) * grid_step;
	vec2 ratio = vec2(1.0) - abs(node_pos - planar_pos) / grid_step * 2.0;
	node_weight = ratio.x * ratio.y;
}
#endif

// GetSurfaceRippleField. flowmap_minmax is a parameter of the PoE function but unused by its body.
#ifndef POE_WATER_SURFACE_RIPPLE_FIELD
#define POE_WATER_SURFACE_RIPPLE_FIELD
vec3 poe_water_surface_ripple_field(sampler2D wave_heightmap, sampler2D flowmap, vec3 world_pos, float flow_strength, float t) {
	const float grid_step = 50.0;
	vec3 res = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		vec2 node_point;
		float node_weight;
		poe_water_quad_interp_node(world_pos.xy, grid_step, i, node_point, node_weight);
		vec2 flow_vec = (texture(flowmap, node_point * 0.0003 + t * 0.01).xy - 0.5) * flow_strength;
		res += poe_water_flowing_patch(wave_heightmap, world_pos.xy, node_point, flow_vec, t) * node_weight;
	}
	return res;
}
#endif

// ================================================================ DECLARATIONS ocean_data

#ifndef POE_WATER_COLOR_TO_LINEAR
#define POE_WATER_COLOR_TO_LINEAR
vec3 poe_water_color_to_linear(vec3 c) { return pow(poe_sat3(c), vec3(2.2)); }
#endif

#ifndef POE_WATER_LINEAR_TO_COLOR
#define POE_WATER_LINEAR_TO_COLOR
vec3 poe_water_linear_to_color(vec3 c) { return pow(poe_sat3(c), vec3(1.0 / 2.2)); }
#endif

// GetViewPoint(screen_point, raw_depth): Godot view space in cm (-Z forward; PoE is +Z forward).
#ifndef POE_WATER_GET_VIEW_POINT
#define POE_WATER_GET_VIEW_POINT
vec3 poe_water_get_view_point(vec2 sp, float depth, PoeWaterScreen sc) {
	return poe_water_unproject(sp, depth, sc.inv_proj) * 100.0;
}
#endif

#ifndef POE_WATER_GET_SCREEN_POINT_FROM_VIEW
#define POE_WATER_GET_SCREEN_POINT_FROM_VIEW
vec2 poe_water_get_screen_point_from_view(vec3 view_point, PoeWaterScreen sc) {
	return poe_project(sc.proj, view_point * 0.01);
}
#endif

// GetViewDir: PoE unprojects at depth 0 = near; Godot reversed-Z near = 1.
#ifndef POE_WATER_GET_VIEW_DIR
#define POE_WATER_GET_VIEW_DIR
vec3 poe_water_get_view_dir(vec2 sp, PoeWaterScreen sc) {
	return normalize(poe_water_get_view_point(sp, 1.0, sc));
}
#endif

// World <-> view helpers (PoE world cm <-> Godot view cm). Not PoE functions by name; PoE does these
// with its view matrices inline (mul(float4(p,1), view)).
#ifndef POE_WATER_WORLD_TO_VIEW
#define POE_WATER_WORLD_TO_VIEW
vec3 poe_water_world_to_view(vec3 world_pos, PoeWaterScreen sc) { return (sc.view * vec4(poe_p2g(world_pos), 1.0)).xyz * 100.0; }
#endif

#ifndef POE_WATER_WORLD_TO_VIEW_DIR
#define POE_WATER_WORLD_TO_VIEW_DIR
vec3 poe_water_world_to_view_dir(vec3 world_dir, PoeWaterScreen sc) { return (sc.view * vec4(poe_p2g_dir(world_dir), 0.0)).xyz; }
#endif

#ifndef POE_WATER_VIEW_TO_WORLD
#define POE_WATER_VIEW_TO_WORLD
vec3 poe_water_view_to_world(vec3 view_pos, PoeWaterScreen sc) { return poe_g2p((sc.inv_view * vec4(view_pos * 0.01, 1.0)).xyz); }
#endif

#ifndef POE_WATER_VIEW_TO_WORLD_DIR
#define POE_WATER_VIEW_TO_WORLD_DIR
vec3 poe_water_view_to_world_dir(vec3 view_dir, PoeWaterScreen sc) { return poe_g2p_dir((sc.inv_view * vec4(view_dir, 0.0)).xyz); }
#endif

// ReadOpaqueColor: point sample, lod 0, of the opaque scene colour.
#ifndef POE_WATER_READ_OPAQUE_COLOR
#define POE_WATER_READ_OPAQUE_COLOR
vec3 poe_water_read_opaque_color(sampler2D screen_tex, vec2 sp) {
	ivec2 sz = textureSize(screen_tex, 0);
	ivec2 pc = clamp(ivec2(sp * vec2(sz)), ivec2(0), sz - ivec2(1));
	return texelFetch(screen_tex, pc, 0).rgb;
}
#endif

#ifndef POE_WATER_DISPERSED_COLOR
#define POE_WATER_DISPERSED_COLOR
vec3 poe_water_dispersed_color(sampler2D screen_tex, sampler2D depth_tex, vec3 start_point, vec3 end_point, vec3 ray_dir, float dispersion, PoeWaterScreen sc) {
	vec2 start_sp = poe_water_get_screen_point_from_view(start_point, sc);
	vec2 end_sp = poe_water_get_screen_point_from_view(end_point, sc);
	vec2 shift = (start_sp - end_sp) * dispersion;
	float l = length(shift);
	shift *= min(l, 0.003) / (l + 1e-7);
	vec3 unshifted = poe_water_read_opaque_color(screen_tex, end_sp);
	vec2 red_sp = end_sp + shift * 2.0;
	vec3 red_vp = poe_water_get_view_point(red_sp, poe_water_read_nonlinear_depth(depth_tex, red_sp), sc);
	vec3 red = dot(red_vp - start_point, ray_dir) > 0.0 ? poe_water_read_opaque_color(screen_tex, red_sp) : unshifted;
	vec2 green_sp = end_sp + shift;
	vec3 green_vp = poe_water_get_view_point(green_sp, poe_water_read_nonlinear_depth(depth_tex, green_sp), sc);
	vec3 green = dot(green_vp - start_point, ray_dir) > 0.0 ? poe_water_read_opaque_color(screen_tex, green_sp) : unshifted;
	return vec3(red.r, green.g, unshifted.b);
}
#endif

// GetFlowSample: flowmap texel over the flowmap AABB (PoE world xy).
// unverified-partial: PoE flowmap is an engine-baked float texture (xy = flow, a = distance-like value).
#ifndef POE_WATER_FLOW_SAMPLE
#define POE_WATER_FLOW_SAMPLE
vec4 poe_water_flow_sample(sampler2D flowmap_tex, vec2 planar_pos, vec4 flowmap_aabb) {
	vec2 uv = (planar_pos - flowmap_aabb.xy) / (flowmap_aabb.zw - flowmap_aabb.xy);
	return textureLod(flowmap_tex, uv, 0.0);
}
#endif

#ifndef POE_WATER_FLOW_INTENSITY
#define POE_WATER_FLOW_INTENSITY
vec2 poe_water_flow_intensity(sampler2D flowmap_tex, vec3 world_pos, vec4 flowmap_aabb) {
	return poe_water_flow_sample(flowmap_tex, world_pos.xy, flowmap_aabb).xy;
}
#endif

// ================================================================ DECLARATIONS refraction_formulas

// Fresnel (external include, UE4 spherical-gaussian Schlick).
#ifndef POE_WATER_FRESNEL_SG
#define POE_WATER_FRESNEL_SG
float poe_water_fresnel_sg(float v_dot_h) { return exp2((-5.55473 * v_dot_h - 6.98316) * v_dot_h); }
#endif

#ifndef POE_WATER_FRESNEL_COEF2
#define POE_WATER_FRESNEL_COEF2
float poe_water_fresnel_coef2(vec3 n_view, vec3 n_norm, float r0) {
	return r0 + (1.0 - r0) * pow(1.0 - max(0.0, dot(n_view, n_norm)), 5.0);
}
#endif

#ifndef POE_WATER_FRESNEL_COEF3
#define POE_WATER_FRESNEL_COEF3
float poe_water_fresnel_coef3(vec3 n_view, vec3 n_norm, float r0) {
	return r0 + (1.0 - r0) * poe_water_fresnel_sg(max(0.0, dot(n_view, n_norm)));
}
#endif

// GetFresnelCoef: only the first return is live in the source (the rest is dead code after it).
#ifndef POE_WATER_FRESNEL_COEF
#define POE_WATER_FRESNEL_COEF
float poe_water_fresnel_coef(vec3 n_incident, vec3 n_norm, float f0) {
	return poe_sat(f0 + pow(1.0 + clamp(dot(n_incident, n_norm), -1.0, 0.0), 3.0));
}
#endif

#ifndef POE_WATER_REFRACTED_DIR
#define POE_WATER_REFRACTED_DIR
vec3 poe_water_refracted_dir(vec3 d, vec3 n, float n1, float n2) {
	float r = n1 / max(1.0, n2);
	float c = -dot(d, n);
	float tmp = 1.0 - r * r * (1.0 - c * c);
	if (tmp > 0.0) return r * d + (r * c - sqrt(tmp)) * n;
	return d;
}
#endif

// ================================================================ DECLARATIONS screenspace_raytracing

// Distance (cm) from the camera to the scene surface under a screen point (linear depth read).
#ifndef POE_WATER_SCENE_DIST
#define POE_WATER_SCENE_DIST
float poe_water_scene_dist(sampler2D depth_tex, vec2 sp, PoeWaterScreen sc) {
	return length(poe_water_get_view_point(sp, poe_water_read_nonlinear_depth(depth_tex, sp), sc));
}
#endif

#ifndef POE_WATER_VIEW_STEPPING
#define POE_WATER_VIEW_STEPPING
PoeWaterRaytraceResult poe_water_view_stepping(sampler2D depth_tex, vec3 origin, vec3 dir, PoeWaterScreen sc) {
	float st = 10.0;
	float start_gd = poe_water_scene_dist(depth_tex, poe_water_get_screen_point_from_view(origin, sc), sc);
	PoeWaterRaytraceResult res;
	res.is_found = true;
	res.view_point = normalize(origin) * start_gd;
	vec3 cur = origin;
	for (int i = 0; i < 3; i++) {
		vec3 nvp = cur + dir * st;
		float gd = poe_water_scene_dist(depth_tex, poe_water_get_screen_point_from_view(nvp, sc), sc);
		if (length(nvp) > gd) {
			st *= 0.5;
		} else {
			cur = nvp;
			res.view_point = normalize(nvp) * gd;
		}
	}
	return res;
}
#endif

#ifndef POE_WATER_RAY_PLANE_INTERSECT
#define POE_WATER_RAY_PLANE_INTERSECT
vec3 poe_water_ray_plane_intersect(vec3 plane_point, vec3 plane_norm, vec3 ray_origin, vec3 ray_dir) {
	return ray_origin + ray_dir * (dot(plane_norm, plane_point) - dot(ray_origin, plane_norm)) / dot(ray_dir, plane_norm);
}
#endif

#ifndef POE_WATER_SCREEN_STEPPING
#define POE_WATER_SCREEN_STEPPING
PoeWaterRaytraceResult poe_water_screen_stepping(sampler2D depth_tex, vec3 origin, vec3 dir, PoeWaterScreen sc) {
	vec2 csp = poe_water_get_screen_point_from_view(origin, sc);
	vec2 esp = poe_water_get_screen_point_from_view(origin + dir * 10.0, sc);
	vec2 sdir = esp - csp;
	PoeWaterRaytraceResult res;
	res.is_found = true;
	res.view_point = normalize(origin) * poe_water_scene_dist(depth_tex, csp, sc);
	if (dot(sdir, sdir) < 1e-8) return res;
	sdir = normalize(sdir);
	vec3 pn = normalize(cross(dir, cross(dir, normalize(origin))));
	float st = 30.0 / sc.screen_size.x;
	for (int i = 0; i < 3; i++) {
		vec2 nsp = csp + sdir * st;
		vec2 tsp = nsp + sdir * 2.0 / sc.screen_size.x;
		vec3 nvp = poe_water_ray_plane_intersect(origin, pn, vec3(0.0), poe_water_get_view_dir(nsp, sc));
		vec3 tvp = poe_water_ray_plane_intersect(origin, pn, vec3(0.0), poe_water_get_view_dir(tsp, sc));
		float tgd = poe_water_scene_dist(depth_tex, tsp, sc);
		if (length(tvp) < tgd) {
			csp = nsp;
			res.view_point = normalize(nvp) * tgd;
		} else {
			st *= 0.5;
		}
	}
	return res;
}
#endif

// GetBayerNoise16 (external include).
#ifndef POE_WATER_BAYER_NOISE16
#define POE_WATER_BAYER_NOISE16
float poe_water_bayer_noise16(vec2 pixel) {
	float m[16] = { 0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0 };
	int idx = int(fract(pixel.x / 4.0) * 4.0 - 0.5 + (fract(pixel.y / 4.0) * 4.0 - 0.5) * 4.0 + 0.5);
	return (m[clamp(idx, 0, 15)] + 0.5) / 16.0;
}
#endif

// Screen raymarch context (external include). res_scale = the resolution the step length is measured in
// (CastScreenRay passes (1,1): a step of 2% of the screen).
#ifndef POE_WATER_RAY_CTX_INIT
#define POE_WATER_RAY_CTX_INIT
PoeWaterRayCtx poe_water_ray_ctx_init(vec3 origin, vec3 dir, float step_len, vec2 res_scale, PoeWaterScreen sc) {
	PoeWaterRayCtx c;
	vec3 end_p = origin + dir;
	c.screen_origin = poe_water_project(sc.proj, origin * 0.01);
	c.screen_delta = poe_water_project(sc.proj, end_p * 0.01) - c.screen_origin;
	c.vdz_origin = vec3(origin.xy, 1.0) / origin.z;
	c.vdz_delta = vec3(end_p.xy, 1.0) / end_p.z - c.vdz_origin;
	float step_mult = step_len / max(length(c.screen_delta.xy * res_scale), 1e-7);
	c.screen_delta *= step_mult;
	c.vdz_delta *= step_mult;
	return c;
}
#endif

#ifndef POE_WATER_RAY_CTX_SCREEN
#define POE_WATER_RAY_CTX_SCREEN
vec3 poe_water_ray_ctx_screen(PoeWaterRayCtx c, float s) { return c.screen_origin + c.screen_delta * s; }
#endif

#ifndef POE_WATER_RAY_CTX_VIEW
#define POE_WATER_RAY_CTX_VIEW
vec3 poe_water_ray_ctx_view(PoeWaterRayCtx c, float s) {
	vec3 vdz = c.vdz_origin + c.vdz_delta * s;
	return vec3(vdz.xy, 1.0) / vdz.z;
}
#endif

// CastScreenRay -> (view hit point, confidence). Returns (origin, 0) on miss.
// PoE: thickness = Project(o + (0,0,1)*50).z - Project(o).z; hit when d < z && d > z - thickness.
// Godot: forward is -Z and depth is reversed, so thickness = Project(o).z - Project(o + (0,0,-50)).z
// and hit when d > z && d < z + thickness (scene in front of the ray, within the thickness).
#ifndef POE_WATER_CAST_SCREEN_RAY
#define POE_WATER_CAST_SCREEN_RAY
vec4 poe_water_cast_screen_ray(sampler2D depth_tex, vec3 origin, vec3 dir, PoeWaterScreen sc) {
	PoeWaterRayCtx c = poe_water_ray_ctx_init(origin, dir, 0.02, vec2(1.0), sc);
	float thick = poe_water_project(sc.proj, origin * 0.01).z - poe_water_project(sc.proj, (origin + vec3(0.0, 0.0, -50.0)) * 0.01).z;
	float bayer = poe_water_bayer_noise16(c.screen_origin.xy * sc.screen_size);
	for (int i = 0; i < 20; i++) {
		float s = float(i) + bayer;
		vec3 ray = poe_water_ray_ctx_screen(c, s);
		if (ray.x < 0.0 || ray.x > 1.0 || ray.y < 0.0 || ray.y > 1.0) break;
		float d = poe_water_read_nearest_nonlinear_depth(depth_tex, ray.xy);
		if (d > ray.z && d < ray.z + thick) {
			return vec4(poe_water_ray_ctx_view(c, s), 1.0 - (float(i) + 0.5) / 20.0);
		}
	}
	return vec4(origin, 0.0);
}
#endif

// AdaptiveStepping. force_step = FORCE_TRACING_STEP define.
#ifndef POE_WATER_ADAPTIVE_STEPPING
#define POE_WATER_ADAPTIVE_STEPPING
vec3 poe_water_adaptive_stepping(sampler2D depth_tex, vec3 origin, vec3 dir, bool force_step, PoeWaterScreen sc) {
	vec3 cur = origin;
	vec3 nw = origin;
	vec3 ivp = origin;
	for (int i = 0; i < 3; i++) {
		vec2 nsp = poe_water_get_screen_point_from_view(nw, sc);
		vec3 nvp = poe_water_get_view_point(nsp, poe_water_read_nearest_nonlinear_depth(depth_tex, nsp), sc);
		if (!force_step && dot(nvp - origin, dir) < 0.0) {
			nw = (cur + nw) * 0.5;
		} else {
			ivp = nvp;
			cur = nw;
			nw = origin + length(ivp - origin) * dir;
		}
	}
	return ivp;
}
#endif

#ifndef POE_WATER_RAY_STEP
#define POE_WATER_RAY_STEP
PoeWaterRayStep poe_water_ray_step(sampler2D depth_tex, vec3 ray_point, PoeWaterScreen sc) {
	PoeWaterRayStep r;
	r.ray_point = ray_point;
	vec2 sp = poe_water_get_screen_point_from_view(ray_point, sc);
	r.surface_point = poe_water_get_view_point(sp, poe_water_read_nonlinear_depth(depth_tex, sp), sc);
	r.depth_error = length(r.surface_point) - length(ray_point);
	return r;
}
#endif

#ifndef POE_WATER_ADAPTIVE_STEPPING2
#define POE_WATER_ADAPTIVE_STEPPING2
vec3 poe_water_adaptive_stepping2(sampler2D depth_tex, vec3 origin, vec3 dir, PoeWaterScreen sc) {
	PoeWaterRayStep cur = poe_water_ray_step(depth_tex, origin, sc);
	for (int i = 0; i < 3; i++) {
		PoeWaterRayStep pred = poe_water_ray_step(depth_tex, cur.ray_point + dir * 10.0, sc);
		if (cur.depth_error > 0.0) cur = pred;
	}
	return cur.ray_point + dir * 5.0;
}
#endif

// AdaptiveStepping3: secant refinement. The source adds cur.ray_point to the plane-intersection result;
// ported literally.
#ifndef POE_WATER_ADAPTIVE_STEPPING3
#define POE_WATER_ADAPTIVE_STEPPING3
vec3 poe_water_adaptive_stepping3(sampler2D depth_tex, vec3 origin, vec3 dir, PoeWaterScreen sc) {
	PoeWaterRayStep cur = poe_water_ray_step(depth_tex, origin, sc);
	for (int i = 0; i < 3; i++) {
		PoeWaterRayStep pred = poe_water_ray_step(depth_tex, cur.ray_point + poe_water_ray_plane_intersect(cur.surface_point, normalize(cur.surface_point), origin, dir), sc);
		vec3 nw = mix(pred.ray_point, cur.ray_point, clamp(cur.depth_error / (cur.depth_error - pred.depth_error), -1.0, 2.0));
		cur = poe_water_ray_step(depth_tex, nw, sc);
	}
	return cur.surface_point;
}
#endif

// ================================================================ DECLARATIONS procedural_waves

#ifndef POE_WATER_INIT_PROPS
#define POE_WATER_INIT_PROPS
PoeWaterProps poe_water_init_props(vec4 color_open, float wind_intensity, float caustics_mult, float refraction_index, float dispersion, float reflectiveness, float clarity) {
	PoeWaterProps p;
	p.color_open = color_open;
	p.wind_intensity = wind_intensity;
	p.caustics_mult = caustics_mult;
	p.refraction_index = refraction_index;
	p.dispersion = dispersion;
	p.reflectiveness = reflectiveness;
	p.clarity = clarity;
	return p;
}
#endif

#ifndef POE_WATER_SUN_DIR
#define POE_WATER_SUN_DIR
vec3 poe_water_sun_dir() { return normalize(vec3(1.0, 0.25, -0.7)); }
#endif

#ifndef POE_WATER_SKY_COLOR2
#define POE_WATER_SKY_COLOR2
vec3 poe_water_sky_color2(vec3 e) {
	float z = max(-e.z, 0.0);
	return vec3(pow(1.0 - z, 2.0), 1.0 - z, 0.6 + (1.0 - z) * 0.4);
}
#endif

#ifndef POE_WATER_SKY_COLOR
#define POE_WATER_SKY_COLOR
vec3 poe_water_sky_color(vec3 ray_dir) {
	vec3 sun_color = vec3(1.0, 0.7, 0.5) * 16.5;
	vec3 sky = vec3(0.1, 0.5, 1.0);
	vec3 res = mix(sky * 1.2, sky, clamp(-ray_dir.z, 0.0, 1.0));
	float dir_dot = clamp(1.0 - dot(poe_water_sun_dir(), ray_dir), 0.0, 1.0);
	res += sun_color * exp2(dir_dot * -505.5) * 0.5;
	return pow(res, vec3(2.2));
}
#endif

// Field ops: FieldMul = poe_fieldmul (poe_nodes_shared); Add/Sub/MulScalar/Const are plain vec3 maths.
#ifndef POE_WATER_FIELD_POW
#define POE_WATER_FIELD_POW
vec3 poe_water_field_pow(vec3 f, float p) {
	return vec3(pow(poe_sat(f.x), p), f.yz * pow(poe_sat(f.x), p - 1.0) * p);
}
#endif

#ifndef POE_WATER_HASH22
#define POE_WATER_HASH22
vec2 poe_water_hash22(vec2 p) {
	float r = 523.0 * sin(dot(p, vec2(53.3158, 43.6143)));
	return vec2(fract(15.32354 * r), fract(17.25865 * r));
}
#endif

#ifndef POE_WATER_VORONOI_NOISE
#define POE_WATER_VORONOI_NOISE
float poe_water_voronoi_noise(vec2 p) {
	float d0 = 100.0;
	float d1 = 100.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			vec2 g = floor(p) + vec2(float(x), float(y));
			vec2 o = p - g - vec2(1.0) + poe_water_hash22(g);
			float d = dot(o, o);
			if (d0 > d) {
				d1 = d0;
				d0 = d;
			} else if (d1 > d) {
				d1 = d;
			}
		}
	}
	return abs(sqrt(d0) - sqrt(d1));
}
#endif

// Hash(float) with MOD2. (Hash33 at this point of the source is identical to poe_hash33.)
#ifndef POE_WATER_HASH11
#define POE_WATER_HASH11
float poe_water_hash11(float p) {
	vec2 p2 = fract(vec2(p) * vec2(4.438975, 3.972973));
	p2 += dot(p2.yx, p2.xy + 19.19);
	return fract(p2.x * p2.y);
}
#endif

#ifndef POE_WATER_SMOOTH_NOISE
#define POE_WATER_SMOOTH_NOISE
vec3 poe_water_smooth_noise(vec2 p) {
	vec2 ip = floor(p);
	vec2 f = fract(p);
	float s = ip.x + ip.y * 57.0;
	float v00 = poe_water_hash11(s);
	float v01 = poe_water_hash11(s + 1.0);
	float v10 = poe_water_hash11(s + 57.0);
	float v11 = poe_water_hash11(s + 58.0);
	vec2 poly = 3.0 * f * f - 2.0 * f * f * f;
	vec2 der = 6.0 * f - 6.0 * f * f;
	float u = poly.x;
	float v = poly.y;
	float k = v00 - v01 + v11 - v10;
	return vec3((v00 + (v01 - v00) * u + (v10 - v00) * v + k * u * v) * 2.0 - 1.0,
			((v01 - v00) * der.x + k * der.x * v) * 2.0,
			((v10 - v00) * der.y + k * u * der.y) * 2.0);
}
#endif

#ifndef POE_WATER_RIPPLE_FIELD
#define POE_WATER_RIPPLE_FIELD
float poe_water_ripple_field(float center_dist, float ratio) {
	float r = ratio;
	return exp(-pow(abs(r - 0.3 - center_dist), 2.0) * 40.0) * sin((-center_dist + r * 1.2) * 40.0) / (90.0 * r + 0.1) * (1.0 - pow(center_dist, 2.0));
}
#endif

#ifndef POE_WATER_RAIN_SURFACE_FIELD
#define POE_WATER_RAIN_SURFACE_FIELD
vec3 poe_water_rain_surface_field(vec2 planar_pos, float frequency, vec2 flow_intensity, float time_phase, float seed) {
	vec2 ccp = planar_pos * frequency;
	ivec2 cci = ivec2(floor(ccp));
	vec3 res = vec3(0.0);
	for (int ox = -1; ox <= 1; ox++) {
		for (int oy = -1; oy <= 1; oy++) {
			vec2 cell = vec2(cci + ivec2(ox, oy));
			vec3 n = poe_hash33(vec3(cell, seed));
			float speed = 1.0 + n.y * 0.2;
			float ph = time_phase * speed + n.x;
			float pi_ = floor(ph);
			float ratio = clamp(ph - pi_, 0.0, 1.0);
			float op = (1.0 - pow(1.0 - ratio, 25.0)) * (1.0 - pow(ratio, 5.0)) * 4.0;
			vec3 pn = poe_hash33(vec3(cell, seed + pi_));
			vec2 ocp = cell + pn.xy + flow_intensity * (ratio / speed) * frequency;
			float dist = clamp(length(ccp - ocp), 0.0, 1.0);
			float mult = op * 0.2 * (pn.z * 0.5 + 0.5);
			float value = poe_water_ripple_field(dist, ratio);
			float der = (poe_water_ripple_field(dist + 1e-2, ratio) - value) / 1e-2;
			res.x += value * mult;
			res.yz += normalize(ccp - ocp) * frequency * der * mult;
		}
	}
	return res;
}
#endif

#ifndef POE_WATER_SAFE_POW
#define POE_WATER_SAFE_POW
float poe_water_safe_pow(float v, float p) { return pow(clamp(v, 0.0, 1.0), p); }
#endif

// GetOctave (spikiness param unused by the source body). textureLod 0 so it is vertex-stage safe.
#ifndef POE_WATER_OCTAVE
#define POE_WATER_OCTAVE
vec3 poe_water_octave(sampler2D surface_tex, vec2 pos) {
	vec4 s = textureLod(surface_tex, pos / 128.0 * 4.0, 0.0);
	return vec3((s.r - 0.4) * 3.0, s.gb * 12.0);
}
#endif

#ifndef POE_WATER_NOISE_OCTAVE
#define POE_WATER_NOISE_OCTAVE
vec3 poe_water_noise_octave(sampler2D surface_tex, vec2 pos, float freq_mult) {
	vec4 s = textureLod(surface_tex, pos, 0.0);
	return vec3(s.r, s.gb * freq_mult);
}
#endif

#ifndef POE_WATER_UBERBLEND
#define POE_WATER_UBERBLEND
vec4 poe_water_uberblend(vec4 c0, vec4 c1) {
	vec3 a = mix((c0.rgb * c0.a + c1.rgb * c1.a) / (c0.a + c1.a + 1e-2), c1.rgb, c1.a);
	vec3 b = mix(c0.rgb * (1.0 - c1.a) + c1.rgb * c1.a, c1.rgb, c1.a);
	return vec4(mix(a, b, c0.a), min(1.0, 1.0 - (1.0 - c0.a) * (1.0 - c1.a)));
}
#endif

// GetShorePhase: shoreline texture over the shoreline AABB.
// unverified-partial: the shoreline map (r = shore distance, g = longitude, b = ocean distance,
// a = intensity) is baked by the PoE engine from terrain; fed as a texture.
#ifndef POE_WATER_SHORE_PHASE
#define POE_WATER_SHORE_PHASE
PoeWaterShorePhase poe_water_shore_phase(sampler2D shoreline_tex, vec2 p, PoeWaterGlobals g) {
	vec2 uv = (p - g.shoreline_aabb.xy) / (g.shoreline_aabb.zw - g.shoreline_aabb.xy);
	vec4 s = textureLod(shoreline_tex, uv, 0.0);
	PoeWaterShorePhase r;
	r.longitude = s.g * g.sum_longitude;
	r.shore_dist = 1.0 - s.r;
	r.ocean_dist = s.b;
	r.intensity = s.a;
	return r;
}
#endif

#ifndef POE_WATER_SHORE_PHASE_FIELDS
#define POE_WATER_SHORE_PHASE_FIELDS
PoeWaterShorePhaseFields poe_water_shore_phase_fields(sampler2D shoreline_tex, vec2 p, PoeWaterGlobals g) {
	const float eps = 30.0;
	PoeWaterShorePhase c = poe_water_shore_phase(shoreline_tex, p, g);
	PoeWaterShorePhase x = poe_water_shore_phase(shoreline_tex, p + vec2(eps, 0.0), g);
	PoeWaterShorePhase y = poe_water_shore_phase(shoreline_tex, p + vec2(0.0, eps), g);
	PoeWaterShorePhaseFields f;
	f.ocean_dist = vec3(c.ocean_dist, -vec2(x.ocean_dist - c.ocean_dist, y.ocean_dist - c.ocean_dist) / eps);
	f.shore_dist = vec3(c.shore_dist, -vec2(x.shore_dist - c.shore_dist, y.shore_dist - c.shore_dist) / eps);
	f.longitude = vec3(c.longitude, -vec2(x.longitude - c.longitude, y.longitude - c.longitude) / eps);
	f.intensity = vec3(c.intensity, -vec2(x.intensity - c.intensity, y.intensity - c.intensity) / eps);
	return f;
}
#endif

// GetFoamColor2. travel_dir and time are parameters the source body does not use.
#ifndef POE_WATER_FOAM_COLOR2
#define POE_WATER_FOAM_COLOR2
vec4 poe_water_foam_color2(vec2 pos, vec2 offset, vec2 travel_dir, float trail_intensity, float front_phase, float thr_mult, float const_thr, float shallow_ratio, float t) {
	vec2 op = pos + offset;
	float sum = 0.0;
	float sum_mult = 0.0;
	float amp = 1.0;
	for (int i = 0; i < 3; i++) {
		sum += poe_water_voronoi_noise(op * 0.25) * amp;
		sum_mult += amp;
		op *= 2.0;
		amp *= mix(0.5, 1.3, trail_intensity);
	}
	float ci = max(0.0, trail_intensity);
	float thr = ci * thr_mult + const_thr;
	float tf = min(0.7, 1.0 - 0.5 * poe_sat(1.0 - ci));
	vec4 leading = vec4(1.0, 1.0, 1.0, 0.0);
	float cn = clamp(sum / sum_mult, 0.0, 1.0);
	float add = mix(0.0, 1.0 - leading.a * 2.0, front_phase) + poe_water_safe_pow(shallow_ratio, 15.0);
	cn = clamp(cn + add, 0.0, 1.0);
	float res_i = tf * poe_sat(pow(clamp(1.0 - cn / max(thr, 1e-5), 0.0, 1.0), mix(1.0, 0.2, ci)));
	vec4 large = vec4(mix(vec3(1.0), leading.rgb, 1.0 - pow(poe_sat(1.0 - front_phase), 3.0)), res_i);
	vec4 small = vec4(vec3(mix(0.1, 0.4, ci)), poe_water_safe_pow(ci * (1.0 - pow(poe_sat(front_phase), 3.0)), 1.3) * 0.4 * (1.0 - shallow_ratio));
	return mix(small, large, clamp(large.a + 1.0 - small.a, 0.0, 1.0));
}
#endif

// GetFoamColor3: Foam2 plus 3 scrolling leading-edge layers (DETAIL_LEVEL 0).
// unverified-partial: distortion_tex / water_tex (foam) are PoE engine textures; any tiling noise works in the lab.
#ifndef POE_WATER_FOAM_COLOR3
#define POE_WATER_FOAM_COLOR3
vec4 poe_water_foam_color3(sampler2D distortion_tex, sampler2D water_tex, vec2 world_pos, vec2 world_offset, vec2 travel_dir, float trail_intensity, float front_phase, float thr_mult, float const_thr, float opacity_mult, float shallow_ratio, float shallow_foam_ratio, float t) {
	vec2 pos = world_pos * 0.05;
	vec2 off = world_offset * 0.05;
	float sfp = pow(poe_sat(shallow_foam_ratio), 5.0);
	vec2 op = pos + off;
	float sum = 0.0;
	float sum_mult = 0.0;
	float amp = 1.0;
	for (int i = 0; i < 3; i++) {
		sum += poe_water_voronoi_noise(op * 0.25) * amp;
		sum_mult += amp;
		op *= 2.0;
		amp *= mix(0.5, 1.3, trail_intensity);
	}
	float ci = max(0.0, poe_sat(trail_intensity - 0.03));
	float thr = ci * thr_mult + const_thr;
	mat2 oct_m = poe_water_h2(cos(0.5), sin(0.5), -sin(0.5), cos(0.5)) * 1.2;
	mat2 res_m = mat2(1.0);
	vec4 leading = vec4(1.0, 1.0, 1.0, 0.0);
	if (front_phase >= 0.01 && front_phase <= 0.99) {
		for (int j = 0; j < 3; j++) {
			float fj = float(j);
			float lr = fj / 2.0;
			res_m = res_m * oct_m;
			float lss = j == 0 ? 0.0 : mix(0.35, 0.15, lr);
			float ls = j == 0 ? 1.0 : 1.5;
			float sp = fract(t + sin(42.0 * fj));
			float w0 = min(2.0 * sp, 2.0 - 2.0 * sp);
			vec2 w = vec2(w0, 1.0 - w0);
			vec2 lp = vec2(sp, fract(sp + 0.5));
			vec4 layer = vec4(0.0);
			for (int i = 0; i < 2; i++) {
				vec4 ds = texture(distortion_tex, res_m * (pos * 0.05 * ls + travel_dir * (lp[i] - 0.5) * lss / ls)) * 2.0 - 1.0;
				float sc = 2.0 * ls;
				vec2 wtp = res_m * (pos * 0.03 * sc + travel_dir * (lp[i] - 0.5) * lss * sc);
				vec2 lo = ds.rg * (0.05 + poe_sat(1.0 - front_phase) * 0.1);
				vec2 doff = mix(off * 0.1, lo, 1.0 - poe_water_safe_pow(1.0 - front_phase, 5.0)) * (j == 0 ? 0.0 : 0.5);
				layer += texture(water_tex, wtp + doff) * w[i];
			}
			float chunk = j == 0 ? 2.0 : mix(3.5, 1.5, lr);
			layer.a = clamp(layer.a / pow(clamp(front_phase, 0.0, 1.0), chunk), 0.0, 1.0);
			float len_pow = j == 0 ? 1.0 : mix(1.5, 2.5, lr);
			float asub = clamp(1.0 - poe_water_safe_pow(1.0 - front_phase, len_pow), 0.0, 1.0);
			layer.a = clamp((layer.a - asub) / (1.0 - asub + 1e-3), 0.0, 1.0);
			layer.rgb *= mix(0.3, 1.0, lr);
			leading = poe_water_uberblend(leading, layer);
		}
	}
	float cn = clamp(sum / sum_mult, 0.0, 1.0);
	float add = mix(0.0, 1.0 - leading.a * 2.0, poe_sat(front_phase)) + sfp;
	cn = clamp(cn + add, 0.0, 1.0);
	cn = shallow_foam_ratio < 0.99 ? poe_sat(cn - (1.0 - poe_sat(front_phase)) * poe_sat(sfp)) : 1.0;
	float tf = 1.0 - pow(1.0 - ci, 20.0);
	float res_i = tf * pow(clamp(1.0 - cn / thr, 0.0, 1.0), mix(0.2, 1.0, 1.0 - ci));
	vec4 large = vec4(mix(vec3(1.0), leading.rgb, 1.0 - pow(poe_sat(1.0 - front_phase), 3.0)), opacity_mult * res_i);
	vec4 small = vec4(vec3(mix(0.1, 0.4, ci)), poe_water_safe_pow(ci * (1.0 - pow(poe_sat(front_phase), 3.0)), 1.3) * 0.4 * (1.0 - shallow_ratio));
	return mix(small, large, clamp(large.a + 1.0 - small.a, 0.0, 1.0));
}
#endif

// GetMediumColor. eye/normal params are unused by the PBR branch body.
#ifndef POE_WATER_MEDIUM_COLOR
#define POE_WATER_MEDIUM_COLOR
PoeWaterMediumColor poe_water_medium_color(float scattering, float ground_water_ratio, PoeWaterProps props, PoeWaterGlobals g) {
	vec4 open_c = vec4(pow(poe_sat3(props.color_open.rgb), vec3(2.2)), props.color_open.a);
	vec4 terr_c = vec4(pow(poe_sat3(g.water_color_terrain.rgb), vec3(2.2)), g.water_color_terrain.a);
	vec4 rd = mix(open_c, terr_c, ground_water_ratio);
	PoeWaterMediumColor m;
	m.diffuse = vec4(0.0, 0.0, 0.0, rd.a);
	float ssp = 250.0 * scattering;
	vec3 k = vec3(0.3, 0.9, 0.5);
	m.subsurface = pow(rd.rgb / k, vec3(1.0 / (1.0 + max(-0.9, ssp * g.subsurface_scattering)))) * k;
	m.mult = vec3(0.25, 0.35, 0.55);
	return m;
}
#endif

// GetWind3: 3-octave directional wind waves.
// unverified-partial: surface_tex is PoE's wave height/gradient texture (r = height, gb = gradient).
#ifndef POE_WATER_WIND3
#define POE_WATER_WIND3
vec3 poe_water_wind3(sampler2D surface_tex, vec2 pos, float ground_water_ratio, float t, PoeWaterProps props, PoeWaterGlobals g) {
	float gp = ground_water_ratio > 0.5 ? 1.0 : 0.0;
	float freq = 0.16 * mix(1.0, 2.0, gp);
	float dirn = mix(g.directionness, 0.0, gp);
	float amp = props.wind_intensity * mix(0.2, 1.0, dirn) * mix(1.0, 0.15, gp);
	float tp = 1.0 + 2.5 * t;
	float fm = mix(1.5, 3.04, dirn);
	float ang = mix(2.0, 0.2, dirn);
	mat2 oct_m = poe_water_h2(cos(ang), sin(ang), -sin(ang), cos(ang));
	vec2 wd = g.wind_direction;
	mat2 wdm = poe_water_h2(wd.x, wd.y, -wd.y, wd.x);
	mat2 phase_m = (mat2(1.0) * 0.12) * wdm;
	float scroll = mix(2.5, 1.25, dirn) * g.wind_speed * mix(1.0, 0.5, gp);
	float stretch = mix(0.7, 0.225, dirn);
	float falloff = mix(0.9, 0.22, dirn);
	vec3 res = vec3(0.0);
	for (int i = 0; i < 3; i++) {
		mat2 os = poe_water_h2(stretch, 0.0, 0.0, 1.0) * freq;
		mat2 rom = phase_m * os;
		vec3 f = poe_water_octave(surface_tex, pos * rom - vec2(tp * 0.5, tp * 1.5) * scroll * freq);
		res.x += f.x * amp;
		res.yz += (f.yz * transpose(rom)) * amp;
		phase_m = phase_m * oct_m;
		freq *= fm;
		scroll /= sqrt(fm);
		amp *= falloff;
	}
	return res / 0.4;
}
#endif

#ifndef POE_WATER_FLOW_SURFACE_FIELD
#define POE_WATER_FLOW_SURFACE_FIELD
vec3 poe_water_flow_surface_field(sampler2D surface_tex, vec2 pos, vec2 flow, float t) {
	mat2 d_r = poe_water_h2(cos(0.5), sin(0.5), -sin(0.5), cos(0.5));
	float amp = 0.3 * (length(flow) + 3.0);
	float speed = 1.0;
	mat2 oct_m = mat2(1.0) * 0.01;
	float drop = mix(0.2, 0.9, poe_sat(length(flow) / 300.0));
	vec3 res = vec3(0.0);
	for (int i = 0; i < 8; i++) {
		float rp = 3.0 / speed;
		float tp = t / rp;
		float orat = float(i / 2) / (3.0 + 1e-3);
		float oph = fract(tp + orat + float(i % 2) * 0.5);
		float op = oph * (1.0 - oph) * 4.0;
		float oa = mix(-0.3, 0.3, orat);
		vec2 so = ((-flow) * poe_water_h2(cos(oa), sin(oa), -sin(oa), cos(oa))) * oph * speed * rp;
		vec3 f = poe_water_octave(surface_tex, (pos + so) * oct_m);
		res.x += f.x * amp * op;
		res.yz += (f.yz * transpose(oct_m)) * amp * op;
		float hc = float(i % 2);
		oct_m = (oct_m * d_r) * mix(1.0, 2.0, hc);
		amp *= mix(1.0, drop, hc);
		speed *= mix(1.0, 1.3, hc);
	}
	return res;
}
#endif

#ifndef POE_WATER_BUMPY_FRONT
#define POE_WATER_BUMPY_FRONT
float poe_water_bumpy_front(float x, float bump_start) {
	float bp = poe_sat((x - bump_start) / (1.0 - bump_start));
	return (1.0 - pow(poe_sat(x), 10.0)) * 0.5 + pow(poe_sat(poe_water_spline(x)), 8.0) * poe_water_spline(1.0 - bp) * 1.25;
}
#endif

// GetVectorNoise: distortion texture remapped to -1..1.
#ifndef POE_WATER_VECTOR_NOISE
#define POE_WATER_VECTOR_NOISE
vec4 poe_water_vector_noise(sampler2D distortion_tex, vec2 p) { return textureLod(distortion_tex, p, 0.0) * 2.0 - 1.0; }
#endif

#ifndef POE_WATER_NOISE_DIVERGENCE
#define POE_WATER_NOISE_DIVERGENCE
float poe_water_noise_divergence(sampler2D distortion_tex, vec2 p) {
	const float eps = 0.1;
	float dx = (poe_water_vector_noise(distortion_tex, p + vec2(eps, 0.0)).x - poe_water_vector_noise(distortion_tex, p - vec2(eps, 0.0)).x) / (2.0 * eps);
	float dy = (poe_water_vector_noise(distortion_tex, p + vec2(0.0, eps)).y - poe_water_vector_noise(distortion_tex, p - vec2(0.0, eps)).y) / (2.0 * eps);
	return dx + dy;
}
#endif

#ifndef POE_WATER_NOISE_DIVERGENCE2
#define POE_WATER_NOISE_DIVERGENCE2
vec2 poe_water_noise_divergence2(sampler2D distortion_tex, vec2 p) {
	const float eps = 0.1;
	vec4 px = poe_water_vector_noise(distortion_tex, p + vec2(eps, 0.0));
	vec4 nx = poe_water_vector_noise(distortion_tex, p - vec2(eps, 0.0));
	vec4 py = poe_water_vector_noise(distortion_tex, p + vec2(0.0, eps));
	vec4 ny = poe_water_vector_noise(distortion_tex, p - vec2(0.0, eps));
	return vec2((px.x - nx.x + py.y - ny.y) / (2.0 * eps), (px.z - nx.z + py.w - ny.w) / (2.0 * eps));
}
#endif

#ifndef POE_WATER_DIVERGENCE_FIELD
#define POE_WATER_DIVERGENCE_FIELD
vec3 poe_water_divergence_field(sampler2D distortion_tex, vec2 p) {
	const float eps = 0.1;
	float v = poe_water_noise_divergence(distortion_tex, p);
	float gx = (poe_water_noise_divergence(distortion_tex, p + vec2(eps, 0.0)) - poe_water_noise_divergence(distortion_tex, p - vec2(eps, 0.0))) / (2.0 * eps);
	float gy = (poe_water_noise_divergence(distortion_tex, p + vec2(0.0, eps)) - poe_water_noise_divergence(distortion_tex, p - vec2(0.0, eps))) / (2.0 * eps);
	return vec3(v, gx, gy);
}
#endif

// GitDivergentFlowField. foam_intensity is never written by the source (uninitialised): set to 0.
#ifndef POE_WATER_DIVERGENT_FLOW_FIELD
#define POE_WATER_DIVERGENT_FLOW_FIELD
PoeWaterFlowField poe_water_divergent_flow_field(sampler2D distortion_tex, vec2 p, float t) {
	vec4 tn = poe_water_vector_noise(distortion_tex, p * 0.001);
	float ph = sin(tn.w * 3.0 + 3.0 * t);
	PoeWaterFlowField r;
	r.surface = poe_water_divergence_field(distortion_tex, p * 0.001) * (5.9 * ph);
	r.surface.yz *= 0.001;
	r.offset = tn.xy * -30.0 * ph;
	r.foam_intensity = 0.0;
	return r;
}
#endif

// GetGradientFlowField. unverified-partial: the source reads an implicit global `time`; passed as t.
#ifndef POE_WATER_GRADIENT_FLOW_FIELD
#define POE_WATER_GRADIENT_FLOW_FIELD
PoeWaterFlowField poe_water_gradient_flow_field(sampler2D surface_tex, vec2 p, float t) {
	PoeWaterFlowField r;
	r.surface = vec3(0.0);
	r.offset = vec2(0.0);
	r.foam_intensity = 0.7;
	for (int i = 0; i < 2; i++) {
		float fi = float(i);
		float f = 0.0003 / (3.0 * fi + 1.0);
		float a = 10.0 * (3.0 * fi + 1.0);
		vec4 s = textureLod(surface_tex, p * f, 0.0);
		float ang = s.b * 10.0 + 3.0 * t / (1.5 * fi + 1.0);
		float ph = sin(ang);
		vec3 layer = vec3((s.r - 0.4) * a, s.gb * f * a * 128.0);
		r.surface += layer * ph;
		r.offset += s.gb * 20.0 * ph * (8.0 * fi + 1.0);
		r.foam_intensity += max(s.r - 0.4, 0.0) * pow(poe_sat(sin(10.0 * s.r + t)), 3.0);
	}
	return r;
}
#endif

#ifndef POE_WATER_CHECKERBOARD_COLOR
#define POE_WATER_CHECKERBOARD_COLOR
vec4 poe_water_checkerboard_color(vec2 pos) {
	return vec4((fract(pos.x) - 0.5) * (fract(pos.y) - 0.5) > 0.0 ? 0.0 : 1.0);
}
#endif

#ifndef POE_WATER_LINEAR_DISPLACEMENT
#define POE_WATER_LINEAR_DISPLACEMENT
float poe_water_linear_displacement(float x) { return 1.0 - exp(-max(0.0, x) * 1.5); }
#endif

#ifndef POE_WATER_LINEAR_DISPLACEMENT_DERIVATIVE
#define POE_WATER_LINEAR_DISPLACEMENT_DERIVATIVE
float poe_water_linear_displacement_derivative(float x) {
	return (poe_water_linear_displacement(x) - poe_water_linear_displacement(x - 0.01)) / 0.01;
}
#endif

// GetClashingWaterPlanarStateExp (experimental clash variant; not selected by GetOceanWaterPlanarState).
// height_only is a parameter the source body does not branch on.
#ifndef POE_WATER_CLASHING_STATE_EXP
#define POE_WATER_CLASHING_STATE_EXP
PoeWaterPlanarState poe_water_clashing_state_exp(sampler2D distortion_tex, sampler2D shoreline_tex, vec2 planar_pos, PoeWaterShorePhaseFields spf, float gbuffer_depth, float t, bool height_only, PoeWaterGlobals g) {
	vec4 foam = vec4(1.0, 0.0, 0.0, 0.0);
	float ccr = pow(poe_sat(1.0 - gbuffer_depth / 80.0), 3.0) * (spf.longitude.x < 0.0 ? 0.0 : 1.0);
	vec2 p = planar_pos;
	vec4 pn = poe_water_vector_noise(distortion_tex, p * 0.003);
	p += (pn.rg * sin(t * 2.0) * 0.5 + pn.ba * sin(t * 2.0 + 3.1415 / 2.0)) * 20.0;
	PoeWaterShorePhase sp = poe_water_shore_phase(shoreline_tex, p, g);
	vec2 dpos = p * 0.001;
	vec4 ds = poe_water_vector_noise(distortion_tex, dpos);
	vec2 div2 = poe_water_noise_divergence2(distortion_tex, dpos);
	vec2 phases = vec2(fract(t / 4.0), 0.0);
	phases.y = fract(phases.x + 0.5);
	vec2 dirs[2] = { ds.xy, ds.zw };
	float cfi = 3.5 * (g.swell_intensity * 0.2 + 0.8);
	for (int i = 0; i < 2; i++) {
		float off = (div2[i] + 5.0) * 0.3 + (sp.shore_dist - 0.07) * 50.0;
		const float mult = 0.5;
		float mp = phases[i] * 5.0 - 0.75 * (exp(max(off, 0.0) * mult) - 1.0) / mult;
		vec2 po = dirs[i] * (20.0 + poe_water_linear_displacement(mp) * 80.0);
		vec2 rv = dirs[i] * clamp(poe_water_linear_displacement_derivative(mp), 0.0, 100.0) * 50.0;
		float fi = poe_sat(mix(length(rv), cfi, ccr) * phases[i] * (1.0 - phases[i]));
		const float scale_mult = 0.75e-1 * 2.0;
		vec4 lf = poe_water_foam_color2((p + po) * scale_mult, vec2(0.0), vec2(1.0, 0.0), fi, 0.05, 0.95, 1e-5, 0.0, t);
		foam = max(foam, lf);
	}
	PoeWaterPlanarState r;
	r.height_field = vec3(0.0);
	r.foam_color = foam;
	r.water_to_terrain_ratio = 0.0;
	r.foam_ripple_dampening = 0.0;
	r.bubble_ratio = 0.0;
	r.ground_water_ratio = 1.0 - poe_sat(1.0 + (spf.shore_dist.x + 0.05) * 10.0);
	r.foam_color.a *= 1.0 - r.ground_water_ratio;
	r.turbulence_offset = vec2(0.0);
	return r;
}
#endif

// GetClashingWaterPlanarState: clashing (non-tidal) shore water.
#ifndef POE_WATER_CLASHING_STATE
#define POE_WATER_CLASHING_STATE
PoeWaterPlanarState poe_water_clashing_state(sampler2D surface_tex, sampler2D distortion_tex, sampler2D shoreline_tex, vec2 p, PoeWaterShorePhaseFields spf, float gbuffer_depth, float t, bool height_only, PoeWaterGlobals g) {
	float sd = spf.shore_dist.x;
	vec2 travel = length(spf.shore_dist.yz) > 1e-5 ? normalize(spf.shore_dist.yz) : vec2(1.0, 0.0);
	// Dead in the source (computed, never read): tide0/tide1 phases, phaseNoise, effectiveShoreDist.
	vec4 foam = vec4(1.0, 0.0, 0.0, 0.0);
	PoeWaterFlowField ff = poe_water_gradient_flow_field(surface_tex, p, t);
	float fi = poe_sat(1.0 - sd / 0.1) * sd / 0.1 * 4.0;
	vec3 height = ff.surface * (g.swell_intensity * 0.5 + 0.5) * fi;
	vec2 wo = ff.offset * fi;
	vec2 turb = wo;
	if (!height_only) {
		float fw = 1.0 / 3.0 * ((1.0 - 0.0) * 0.3 + 0.7) * abs(spf.intensity.x) * 0.5;
		float ccr = pow(poe_sat(1.0 - gbuffer_depth / 30.0), 5.0) * (spf.longitude.x < 0.0 ? 0.0 : 1.0);
		vec4 ds = textureLod(distortion_tex, (p + wo) * 0.001, 0.0) * 2.0 - 1.0;
		PoeWaterShorePhase osp = poe_water_shore_phase(shoreline_tex, p + wo, g);
		float fdr = poe_sat(osp.shore_dist / (fw + 1e-4) + (ds.b - 0.5) * 0.3);
		float foam_i = min(ff.foam_intensity * (fdr + 0.2) * pow(poe_sat(1.0 - fdr), 8.0) * 5.8 * 0.5 * (g.swell_intensity * 0.4 + 0.6), 0.4);
		foam_i *= poe_sat(abs(osp.intensity) * 5.0);
		vec4 ds2 = textureLod(distortion_tex, (p + wo) * 0.002, 0.0) * 2.0 - 1.0;
		vec2 po = ds2.rg * (2.0 + 0.9 * 5.0) * 2.0;
		float cfi = 0.5 * (g.swell_intensity * 0.2 + 0.8) * poe_sat(10.0 * fi);
		foam = poe_water_foam_color2(p * 0.075, po + wo * 0.075, vec2(1.0, 0.0), poe_sat(mix(foam_i, cfi, ccr)), 0.05, 0.95, 1e-5, 0.0, t);
	}
	PoeWaterPlanarState r;
	r.height_field = height;
	r.foam_color = foam;
	r.water_to_terrain_ratio = 0.0;
	r.foam_ripple_dampening = 0.0;
	r.bubble_ratio = 0.0;
	r.ground_water_ratio = 1.0 - poe_sat(1.0 + (sd + 0.05) * 10.0);
	r.foam_color.a *= 1.0 - r.ground_water_ratio;
	r.turbulence_offset = turb;
	return r;
}
#endif

// GetTidalWaterPlanarState: swell waves rolling onto the shore, driven by the wave LUTs.
// unverified-partial: wave_data_tex (r = height, g = foam, b = offset, a = front phase over u = tide phase,
// v = shore distance) and wave_gradient_tex are PoE engine LUTs; fed as textures.
#ifndef POE_WATER_TIDAL_STATE
#define POE_WATER_TIDAL_STATE
PoeWaterPlanarState poe_water_tidal_state(sampler2D distortion_tex, sampler2D water_tex, sampler2D shoreline_tex, sampler2D wave_data_tex, sampler2D wave_gradient_tex, vec2 p, PoeWaterShorePhaseFields spf, float gbuffer_depth, float t, bool height_only, PoeWaterGlobals g) {
	const float pi_ = 3.1415;
	float sd = spf.shore_dist.x;
	float od = spf.ocean_dist.x;
	float lon = spf.longitude.x;
	float inten = spf.intensity.x;
	vec3 height = vec3(0.0);
	vec4 foam = vec4(0.0);
	float gwr = 1.0 - poe_sat(1.0 + (sd + 0.05) * 10.0);
	vec2 travel = length(spf.ocean_dist.yz) > 1e-5 ? normalize(spf.ocean_dist.yz) : vec2(1.0, 0.0);
	float hm = g.swell_height;
	float pc = 1.0 / g.swell_period;
	float tide = 1.0 - fract(((1.0 - od) * pc + t * 1.1 / (g.swell_period * 25.0)) / (2.0 * pi_) + lon * g.swell_angle);
	vec3 snf = poe_water_smooth_noise(vec2(lon * 3e-3 + 0.1 * t, 0.15 * t));
	snf.x = snf.x * 0.5 + 0.5;
	snf.yz *= 0.5;
	float sn = snf.x;
	float pn = 0.2 * sn;
	float wr = poe_sat(sn);
	float shallow = clamp(1.0 - (sd - 0.1) * 5.0, 0.0, 1.0);
	float slow = 1.0 - 4.0 * sd;
	float accel = 1.0 - 5.5 * sd;
	float offr = pow(poe_sat(slow), 1.1) * 0.5 - pow(poe_sat(accel), 1.1) * 0.75;
	tide = poe_water_fmod(pn + tide + offr * 0.8 + 10.0, 1.0);
	float esd = poe_sat(1.0 - sd) * abs(inten);
	esd = pow(poe_sat(esd), 1.0 / (poe_sat(1.0 - wr * 0.4) * g.swell_intensity * 0.8 + 0.2));
	vec2 lut_uv = vec2(fract(tide), clamp(esd, 0.0, 1.0)); // u wraps, v clamps
	vec4 pre = textureLod(wave_data_tex, lut_uv, 0.0);
	height.x += (pre.r - 0.5) * hm;
	float tfi = poe_sat(pre.g) * poe_sat(gbuffer_depth / 25.0);
	float ffp = pre.a;
	bool is_lead = (tide < 0.45 && pre.a < 1.0) || (tide > 0.55 && pre.a > 0.0);
	float frd = pow(tfi, 3.0);
	if (is_lead) frd *= pow(poe_sat((0.8 - ffp) / 0.8 * 2.0), 2.0);
	frd = mix(frd, 0.0, gwr);
	vec2 wo = -travel * 20.1 / 0.05 * (pre.b * 2.0 - 1.0) * 0.75 * mix(1.0, 2.0, shallow);
	vec4 ds = textureLod(distortion_tex, p * 0.001, 0.0) * 2.0 - 1.0;
	vec2 to = ds.rg * (2.0 + tfi * 5.0);
	wo += to * 2.0 * sin(ds.a * 3.0 + 3.0 * t) * poe_sat(5.0 * sd);
	vec2 turb = wo;
	float wtr = 0.0;
	if (!height_only) {
		float dphase = (1.0 - tide) * (1.0 - shallow);
		if (is_lead && tide < 0.45) dphase = 0.0;
		float pcl = 2.0 * pi_ / pc;
		vec2 pg = -spf.ocean_dist.yz * (1.0 / pcl) + spf.longitude.yz * g.swell_angle;
		pg += (-spf.longitude.yz * snf.y * 3e-3) * 0.2;
		vec4 ds2 = textureLod(distortion_tex, (p + wo) * 0.002, 0.0) * 2.0 - 1.0;
		vec2 po = ds2.rg * (2.0 + dphase * 5.0) * 2.0;
		vec2 rpo = (po + wo * 0.05) / 0.05;
		PoeWaterShorePhase osp = poe_water_shore_phase(shoreline_tex, p + rpo, g);
		float sfr = -(osp.shore_dist - 0.18) * 10.0;
		ffp = is_lead ? ffp : 0.0;
		float owt = sfr > 1.0 ? 1.0 : 0.0;
		wtr = mix(owt, wtr, gwr);
		wtr = mix(max(wtr, 1.0 - pow(poe_sat((1.0 - sfr) * 2.0), 2.0)), wtr, gwr);
		wtr = mix(0.0, wtr, poe_sat(inten / 0.2));
		shallow = poe_sat(max(shallow, sfr));
		ffp = sfr < 1.0 ? ffp / (0.1 + (1.0 - poe_sat(sfr))) : 1.0;
		ffp = poe_sat(ffp);
		foam = poe_water_foam_color3(distortion_tex, water_tex, p, rpo, travel, tfi, ffp, 0.4, 0.05, 0.6, shallow, sfr, t);
		// source also adds gradientSample.g * shoreDistGradient, where shoreDistGradient is hard-coded 0 ("approximation")
		height.yz += textureLod(wave_gradient_tex, lut_uv, 0.0).r * pg * hm;
	}
	PoeWaterPlanarState r;
	r.height_field = height;
	r.foam_color = foam;
	r.ground_water_ratio = gwr;
	r.water_to_terrain_ratio = wtr;
	r.foam_ripple_dampening = frd;
	r.bubble_ratio = 0.0;
	r.turbulence_offset = turb;
	return r;
}
#endif

// GetOceanWaterPlanarState: tidal or clashing shore state, then wind waves on top.
#ifndef POE_WATER_OCEAN_STATE
#define POE_WATER_OCEAN_STATE
PoeWaterPlanarState poe_water_ocean_state(sampler2D surface_tex, sampler2D distortion_tex, sampler2D water_tex, sampler2D shoreline_tex, sampler2D wave_data_tex, sampler2D wave_gradient_tex, vec2 p, float gbuffer_depth, float t, bool height_only, PoeWaterProps props, PoeWaterGlobals g) {
	PoeWaterShorePhaseFields spf = poe_water_shore_phase_fields(shoreline_tex, p, g);
	PoeWaterPlanarState ws;
	if (spf.intensity.x >= 0.0 || g.sum_longitude < 1.01) {
		ws = poe_water_tidal_state(distortion_tex, water_tex, shoreline_tex, wave_data_tex, wave_gradient_tex, p, spf, gbuffer_depth, t, height_only, g);
	} else {
		ws = poe_water_clashing_state(surface_tex, distortion_tex, shoreline_tex, p, spf, gbuffer_depth, t, height_only, g);
	}
	ws.height_field *= spf.intensity.x;
	ws.height_field *= 1.0 - ws.ground_water_ratio;
	ws.turbulence_offset *= 1.0 - ws.ground_water_ratio;
	float srm = 1.0 - poe_water_safe_pow(1.0 - abs(spf.shore_dist.x), 10.0);
	float frm = 1.0 - ws.foam_ripple_dampening;
	ws.height_field += poe_water_wind3(surface_tex, p + ws.turbulence_offset, ws.ground_water_ratio, t, props, g) * (srm * frm * 2.0);
	return ws;
}
#endif

#ifndef POE_WATER_ROTATION_MATRIX
#define POE_WATER_ROTATION_MATRIX
mat2 poe_water_rotation_matrix(float a) { return poe_water_h2(cos(a), sin(a), -sin(a), cos(a)); }
#endif

#ifndef POE_WATER_FLOWING_FOAM_FIXED_FREQ
#define POE_WATER_FLOWING_FOAM_FIXED_FREQ
vec4 poe_water_flowing_foam_fixed_freq(sampler2D distortion_tex, vec2 p, vec2 flow, float t, float foam_intensity, float phase_freq, float seed) {
	mat2 t_m = poe_water_rotation_matrix(0.5);
	mat2 d_m = poe_water_rotation_matrix(2.0);
	mat2 m_m = poe_water_rotation_matrix(-1.0);
	vec4 foam = vec4(0.0);
	vec4 mask = vec4(0.0);
	float sw = 0.0;
	for (int li = 0; li < 4; li++) {
		float hi = float(li / 2);
		// source samples at lod -0.5 (bias); lod 0 here
		float scr = textureLod(distortion_tex, p * 0.0005 * exp2(hi), 0.0).r * 0.2;
		float sub = float(li % 2);
		float fm = pow(1.8, hi);
		float ph = fract(t * phase_freq + sub * 0.5 + 0.5 * hi / 2.0 + scr);
		float op = min(ph, 1.0 - ph) * 2.0;
		vec2 sp = p - flow * 1.5 * (ph - 0.5) / phase_freq;
		vec2 bp = sp * 0.01 * fm + poe_hash33(vec3(float(li), seed, 0.0)).xy;
		vec4 ts = texture(distortion_tex, t_m * (bp / 7.0));
		bp += (ts.rg - 0.5) * 2.0 * ph / phase_freq * 0.2 * (10.0 * poe_sat(foam_intensity - 0.2));
		vec4 dsm = texture(distortion_tex, d_m * (bp / 10.0));
		bp += (dsm.rg - 0.5) * 100.0;
		vec4 ms = texture(distortion_tex, (m_m * bp) * 0.03);
		float bn = (1.0 - (sin(2.7 * bp.x) * 0.5 + 0.5) * (sin(2.3 * bp.y) * 0.5 + 0.5)) * 0.3;
		foam += vec4(1.0, 1.0, 1.0, poe_sat(1.0 - bn)) * op;
		mask += ms * op;
		sw += op;
	}
	foam /= sw;
	mask /= sw;
	float mt = poe_sat((1.0 - mask.a - 0.4) * 3.0);
	foam.a = poe_sat((foam.a - mt) / (1.3 - mt) * 1.3);
	float th = mix(1.0, 0.3, foam_intensity);
	foam.a = poe_sat((foam.a - th) / (1.4 - th) * 1.4);
	return foam;
}
#endif

#ifndef POE_WATER_FLOWING_FOAM
#define POE_WATER_FLOWING_FOAM
vec4 poe_water_flowing_foam(sampler2D distortion_tex, vec2 p, vec2 flow, float t, float foam_intensity) {
	float freq = 0.02 * length(flow);
	PoeWaterInterpNodes2 nodes = poe_water_linear_interp_nodes(freq * 10.01);
	vec4 res = vec4(0.0);
	for (int i = 0; i < 2; i++) {
		float seed = nodes.seeds[i];
		float nf = 0.2 + seed / 10.01;
		res += poe_water_flowing_foam_fixed_freq(distortion_tex, p, flow, t, foam_intensity, nf, seed) * nodes.weights[i];
	}
	return res;
}
#endif

// GetFlowingWaterPlanarStateWorld: river water following the flowmap. height_only is unused by the body.
#ifndef POE_WATER_FLOWING_STATE
#define POE_WATER_FLOWING_STATE
PoeWaterPlanarState poe_water_flowing_state(sampler2D surface_tex, sampler2D distortion_tex, sampler2D flowmap_tex, vec3 wp, float gbuffer_depth, float t, bool height_only, PoeWaterGlobals g) {
	PoeWaterPlanarState r;
	r.height_field = vec3(0.0);
	r.foam_color = vec4(1.0, 1.0, 1.0, 0.0);
	r.turbulence_offset = vec2(0.0);
	r.ground_water_ratio = 0.0;
	r.water_to_terrain_ratio = 0.0;
	r.foam_ripple_dampening = 0.0;
	r.bubble_ratio = 0.0;
	vec4 fs = poe_water_flow_sample(flowmap_tex, wp.xy, g.flowmap_aabb);
	float sm = 2.0 * g.flow_intensity;
	vec2 fl = fs.xy * sm;
	fl *= min(length(fl), 100.0) / (length(fl) + 1e-3);
	const float eps = 100.1;
	// source: (+eps sample - (-eps) sample) / eps (not 2*eps); kept literal
	vec2 xg = (poe_water_flow_sample(flowmap_tex, wp.xy + vec2(eps, 0.0), g.flowmap_aabb).xy - poe_water_flow_sample(flowmap_tex, wp.xy - vec2(eps, 0.0), g.flowmap_aabb).xy) / eps;
	vec2 yg = (poe_water_flow_sample(flowmap_tex, wp.xy + vec2(0.0, eps), g.flowmap_aabb).xy - poe_water_flow_sample(flowmap_tex, wp.xy - vec2(0.0, eps), g.flowmap_aabb).xy) / eps;
	float curl = xg.y - yg.x;
	float fi = poe_sat(abs(curl) * sm * 0.5) + length(fl) * 0.005 + length(fl) * poe_sat(1.0 / (gbuffer_depth + 5.0) * 25.0) * 0.01;
	r.bubble_ratio = poe_sat(max(0.0, fi * fi) * 0.1);
	vec3 cur = wp;
	for (int i = 0; i < 25; i++) {
		vec4 s = poe_water_flow_sample(flowmap_tex, cur.xy, g.flowmap_aabb);
		vec2 spd = s.xy * sm;
		vec3 delta = -vec3(spd, 0.0) * 0.5;
		float li = (1.0 - (s.a - 100.0) * 0.02) * (length(spd) * 0.1 + 0.05) * exp(-float(i) / 25.0 * 2.0) * 0.1;
		fi = max(fi, li);
		cur += delta;
	}
	fi *= g.flow_foam;
	fi += 0.25;
	fi = poe_sat(fi);
	r.height_field += poe_water_flow_surface_field(surface_tex, wp.xy + r.turbulence_offset, fl, t);
	r.foam_color = poe_water_flowing_foam(distortion_tex, wp.xy, fl, t, fi);
	if (g.debug) {
		r.foam_color.rgb += fs.a < 0.0 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
		r.foam_color.a += fract(fs.a / 100.0);
	}
	return r;
}
#endif

// GetTotalWaveSurfaceUV: UV-space wind waves on an arbitrary mesh (used by general/uvwater.fxgraph).
#ifndef POE_WATER_SURFACE_UV
#define POE_WATER_SURFACE_UV
PoeWaterVolumeState poe_water_surface_uv(sampler2D surface_tex, vec2 uv, vec3 world_pos, vec3 tangent, vec3 binormal, vec3 normal, float t, float freq_mult_in, float time_mult, PoeWaterProps props, PoeWaterGlobals g) {
	PoeWaterVolumeState res;
	res.wave_state.height_field = vec3(0.0);
	res.wave_state.foam_color = vec4(0.0);
	res.wave_state.turbulence_offset = vec2(0.0);
	res.wave_state.ground_water_ratio = 0.0;
	res.wave_state.water_to_terrain_ratio = 0.0;
	res.wave_state.foam_ripple_dampening = 0.0;
	res.wave_state.bubble_ratio = 0.0;
	float fm = 200.1 * freq_mult_in;
	float am = 0.05 * 0.3 * props.wind_intensity;
	vec3 hf = poe_water_wind3(surface_tex, uv * fm, 0.0, t * time_mult, props, g) * (fm * am);
	vec3 bx = binormal;
	vec3 by = tangent;
	vec3 bz = -normal;
	const float eps = 0.1;
	vec3 gn = normalize(-cross(vec3(eps, 0.0, -hf.y * eps), vec3(0.0, eps, -hf.z * eps)));
	res.normal = bx * gn.x + by * gn.y + bz * gn.z;
	res.curvature = hf.x * 5e-5;
	res.world_pos = world_pos;
	return res;
}
#endif

// GetTotalWaveSurfaceNumerical (1 iteration at DETAIL_LEVEL 0, so the full non-height-only state runs).
// gbuffer_depth = camera-to-opaque-bottom distance (cm).
#ifndef POE_WATER_SURFACE_NUMERICAL
#define POE_WATER_SURFACE_NUMERICAL
PoeWaterVolumeState poe_water_surface_numerical(sampler2D surface_tex, sampler2D distortion_tex, sampler2D water_tex, sampler2D shoreline_tex, sampler2D wave_data_tex, sampler2D wave_gradient_tex, vec3 center_world_pos, vec3 camera_pos, float gbuffer_depth, float t, PoeWaterProps props, PoeWaterGlobals g) {
	vec3 ray_dir = normalize(center_world_pos - camera_pos);
	vec3 ip = center_world_pos;
	PoeWaterVolumeState res;
	float gbd = gbuffer_depth - length(ip - camera_pos);
	res.wave_state = poe_water_ocean_state(surface_tex, distortion_tex, water_tex, shoreline_tex, wave_data_tex, wave_gradient_tex, ip.xy, gbd, t, false, props, g);
	vec3 plane_point = center_world_pos + vec3(0.0, 0.0, -res.wave_state.height_field.x);
	vec3 plane_norm = vec3(0.0, 0.0, 1.0);
	const float eps = 0.1;
	res.normal = normalize(-cross(vec3(eps, 0.0, -res.wave_state.height_field.y * eps), vec3(0.0, eps, -res.wave_state.height_field.z * eps)));
	float param = dot(plane_point - camera_pos, plane_norm) / dot(ray_dir, plane_norm);
	res.world_pos = camera_pos + ray_dir * param;
	res.curvature = res.wave_state.height_field.x * 5e-5;
	return res;
}
#endif

// GetFlowingSurface (1 iteration).
#ifndef POE_WATER_FLOWING_SURFACE
#define POE_WATER_FLOWING_SURFACE
PoeWaterVolumeState poe_water_flowing_surface(sampler2D surface_tex, sampler2D distortion_tex, sampler2D flowmap_tex, vec3 center_world_pos, vec3 camera_pos, float gbuffer_depth, float t, PoeWaterGlobals g) {
	vec3 ray_dir = normalize(center_world_pos - camera_pos);
	PoeWaterVolumeState res;
	res.wave_state = poe_water_flowing_state(surface_tex, distortion_tex, flowmap_tex, center_world_pos, gbuffer_depth, t, false, g);
	vec3 plane_point = center_world_pos + vec3(0.0, 0.0, -res.wave_state.height_field.x);
	vec3 plane_norm = vec3(0.0, 0.0, 1.0);
	const float eps = 0.1;
	res.normal = normalize(-cross(vec3(eps, 0.0, -res.wave_state.height_field.y * eps), vec3(0.0, eps, -res.wave_state.height_field.z * eps)));
	float param = dot(plane_point - camera_pos, plane_norm) / dot(ray_dir, plane_norm);
	res.world_pos = camera_pos + ray_dir * param;
	res.curvature = res.wave_state.height_field.x * 5e-5;
	return res;
}
#endif

#ifndef POE_WATER_CAUSTICS_INTENSITY
#define POE_WATER_CAUSTICS_INTENSITY
float poe_water_caustics_intensity(vec3 origin, vec3 end_point, float ground_water_ratio) {
	float dz = abs(end_point.z - origin.z);
	float deep = poe_sat(dz * 0.02 - 0.3) * 0.7;
	float shallow = poe_water_spline(poe_sat(dz / 10.0)) * 0.7 * poe_sat((ground_water_ratio - 0.5) * 2.0);
	return mix(deep, shallow, poe_sat(2.0 * ground_water_ratio));
}
#endif

// GetCausticsBias. unverified-partial: caustics_tex is a PoE engine texture.
#ifndef POE_WATER_CAUSTICS_BIAS
#define POE_WATER_CAUSTICS_BIAS
vec3 poe_water_caustics_bias(sampler2D distortion_tex, sampler2D caustics_tex, vec3 origin, vec3 end_point, float ground_water_ratio, float t) {
	float fm = mix(1.0, 3.0, poe_sat(2.0 * ground_water_ratio));
	vec2 dp = end_point.xy * 1e-3 * fm + vec2(1.0, 0.3) * t * 0.05;
	vec2 dv = (texture(distortion_tex, dp).rg * 2.0 - 1.0) * 0.4;
	vec3 c = clamp(pow(poe_sat3(texture(caustics_tex, end_point.xy * 2e-3 * fm + dv).rgb), vec3(1.0 / 4.2)), 0.0, 1.0);
	c = vec3(c.g);
	return (c * 2.0 - 1.0) * poe_water_caustics_intensity(origin, end_point, ground_water_ratio);
}
#endif

// GetRefractedOpaqueSurface. Dispersion is hard-coded to 0.2 in the source (props.dispersion unused here).
#ifndef POE_WATER_REFRACTED_OPAQUE_SURFACE
#define POE_WATER_REFRACTED_OPAQUE_SURFACE
PoeWaterRefractedSurface poe_water_refracted_opaque_surface(sampler2D screen_tex, sampler2D depth_tex, sampler2D distortion_tex, sampler2D caustics_tex, vec3 world_pos, vec3 world_normal, vec3 camera_pos, float ground_water_ratio, float caustics_mult, float refraction_index, float t, bool force_step, PoeWaterScreen sc) {
	vec3 wdir = normalize(world_pos - camera_pos);
	vec3 vp = poe_water_world_to_view(world_pos, sc);
	vec3 vd = poe_water_world_to_view_dir(wdir, sc);
	vec3 vn = poe_water_world_to_view_dir(world_normal, sc);
	vec3 refr = poe_water_refracted_dir(vd, vn, 1.0, refraction_index);
	vec3 rr = poe_water_adaptive_stepping(depth_tex, vp, refr, force_step, sc);
	PoeWaterRefractedSurface r;
	r.light = poe_water_dispersed_color(screen_tex, depth_tex, vp, rr, refr, 0.2, sc);
	vec3 end_w = poe_water_view_to_world(rr, sc);
	r.light *= vec3(1.0) + poe_water_caustics_bias(distortion_tex, caustics_tex, world_pos, end_w, ground_water_ratio, t) * caustics_mult;
	r.world_pos = end_w;
	return r;
}
#endif

#ifndef POE_WATER_REFRACTED_WATER_LIGHT
#define POE_WATER_REFRACTED_WATER_LIGHT
vec3 poe_water_refracted_water_light(vec3 origin, vec3 end_point, vec3 opaque_light, vec3 absorb_light, float density) {
	float r = exp(-length(end_point - origin) * density);
	return opaque_light * r + absorb_light * (1.0 - r);
}
#endif

// InitWaterSurfaceData (PBR branch).
#ifndef POE_WATER_SURFACE_DATA
#define POE_WATER_SURFACE_DATA
PoeWaterSurfaceData poe_water_surface_data(PoeWaterMediumColor med, vec4 foam_color, PoeWaterProps props) {
	PoeWaterSurfaceData s;
	s.specular = mix(props.reflectiveness, 0.04, foam_color.a);
	s.albedo = mix(med.diffuse.rgb, foam_color.rgb, foam_color.a);
	s.subsurface = mix(med.subsurface, vec3(0.0), foam_color.a);
	s.translucency = 3.0;
	s.front_scattering = 1.0;
	s.glossiness = mix(0.99, 0.0, foam_color.a);
	s.phong_exponent = mix(2.0, 150.0, pow(poe_sat(1.0 - foam_color.a), 5.0));
	return s;
}
#endif

// ApplyWaterSurfaceLighting. The WATER_SSR part is ported; the engine lighting that follows
// (ComputeDynamicLighting / ComputeEnvironmentLighting / point lights) is
// unverified-partial: replaced by one directional light (light_dir/light_color, PoE world), an ambient
// colour, and GetSkyColor * env_intensity as the environment reflection the SSR falls back to.
#ifndef POE_WATER_APPLY_SURFACE_LIGHTING
#define POE_WATER_APPLY_SURFACE_LIGHTING
PoeWaterLighting poe_water_apply_surface_lighting(sampler2D screen_tex, sampler2D depth_tex, PoeWaterSurfaceData s, vec3 world_pos, vec3 world_normal, vec3 camera_pos, vec3 light_dir, vec3 light_color, vec3 ambient_color, float env_intensity, PoeWaterScreen sc) {
	vec4 reflected = vec4(0.0, 0.0, 0.0, 1.0);
	vec3 eye = normalize(world_pos - camera_pos);
	vec3 vp = poe_water_world_to_view(world_pos, sc);
	vec3 vdir = reflect(poe_water_world_to_view_dir(eye, sc), poe_water_world_to_view_dir(world_normal, sc));
	vec4 hit = poe_water_cast_screen_ray(depth_tex, vp, vdir, sc);
	if (hit.a > 0.0) {
		vec2 hsp = poe_water_project(sc.proj, hit.xyz * 0.01).xy;
		reflected = vec4(poe_water_read_opaque_color(screen_tex, hsp), pow(poe_sat(1.0 - hit.a), 5.0));
	}
	// --- engine lighting stand-in (see header) ---
	vec3 rdir = reflect(eye, world_normal);
	vec3 env = poe_water_sky_color(rdir) * env_intensity;
	float ndl = max(dot(world_normal, light_dir), 0.0);
	float phong = pow(max(dot(rdir, light_dir), 0.0), s.phong_exponent);
	PoeWaterLighting l;
	l.specular = (reflected.rgb + env * reflected.a + light_color * phong * ndl) * s.specular;
	l.diffuse = s.albedo * light_color * ndl;
	l.indirect = ambient_color;
	l.ambient = vec3(0.0);
	l.subsurface = s.subsurface * (light_color * poe_sat(0.5 + 0.5 * dot(world_normal, light_dir)) + ambient_color);
	return l;
}
#endif

// BuildWaterRefraction -> final colour (alpha 1). Callers discard when the returned water_to_terrain
// ratio (out param) is > 0.999999, as PoE does.
#ifndef POE_WATER_BUILD_REFRACTION
#define POE_WATER_BUILD_REFRACTION
vec4 poe_water_build_refraction(sampler2D screen_tex, sampler2D depth_tex, sampler2D distortion_tex, sampler2D caustics_tex, PoeWaterVolumeState vs, float gbuffer_depth, float water_terrain_mult, vec3 camera_pos, float t, bool force_step, vec3 light_dir, vec3 light_color, vec3 ambient_color, float env_intensity, PoeWaterProps props, PoeWaterGlobals g, PoeWaterScreen sc, out float water_to_terrain_ratio) {
	float gwr = vs.wave_state.ground_water_ratio;
	float wtr = poe_sat(1.0 - max(gbuffer_depth, 0.0) * water_terrain_mult * mix(1.0, 30.0, gwr));
	wtr = max(wtr, vs.wave_state.water_to_terrain_ratio);
	water_to_terrain_ratio = wtr;
	float ri = mix(props.refraction_index, 1.0, wtr);
	PoeWaterMediumColor med = poe_water_medium_color(vs.curvature, poe_sat(gwr), props, g);
	med.diffuse = mix(med.diffuse, vec4(1.0), vs.wave_state.bubble_ratio);
	PoeWaterSurfaceData surf = poe_water_surface_data(med, vs.wave_state.foam_color, props);
	vec3 view_dir = normalize(vs.world_pos - camera_pos);
	float refl = mix(poe_water_fresnel_sg(poe_sat(dot(vs.normal, -view_dir))), 1.0, surf.specular) * (1.0 - wtr);
	float rr = 1.0 - refl;
	rr = mix(rr, 1.0, wtr);
	PoeWaterLighting l = poe_water_apply_surface_lighting(screen_tex, depth_tex, surf, vs.world_pos, vs.normal, camera_pos, light_dir, light_color, ambient_color, env_intensity, sc);
	vec3 reflected_light = l.specular * (1.0 - pow(poe_sat(wtr), 3.0));
	vec3 absorb = l.diffuse + l.indirect * surf.albedo + l.ambient + l.subsurface;
	PoeWaterRefractedSurface opq = poe_water_refracted_opaque_surface(screen_tex, depth_tex, distortion_tex, caustics_tex, vs.world_pos, vs.normal, camera_pos, gwr, props.caustics_mult * (1.0 - wtr), ri, t, force_step, sc);
	vec3 refracted = poe_water_refracted_water_light(vs.world_pos, opq.world_pos, opq.light, absorb, med.diffuse.a * (1.0 - wtr)) * rr;
	refracted = mix(refracted, absorb, 1.0 - pow(poe_sat(1.0 - vs.wave_state.foam_color.a), 3.0));
	return vec4(reflected_light + refracted, 1.0);
}
#endif

#ifndef POE_WATER_BUILD_WETNESS
#define POE_WATER_BUILD_WETNESS
float poe_water_build_wetness(PoeWaterVolumeState vs, float gbuffer_depth, float water_terrain_mult) {
	float gwr = vs.wave_state.ground_water_ratio;
	float wtr = poe_sat(1.0 - max(gbuffer_depth, 0.0) * water_terrain_mult * mix(1.0, 30.0, gwr));
	wtr = max(wtr, vs.wave_state.water_to_terrain_ratio);
	return 1.0 - pow(poe_sat(wtr), 3.0);
}
#endif

// GetRefractedColor (older refraction path). unverified-partial: total_light = GetTotalLightIntensity (engine).
#ifndef POE_WATER_REFRACTED_COLOR
#define POE_WATER_REFRACTED_COLOR
vec4 poe_water_refracted_color(sampler2D screen_tex, sampler2D depth_tex, vec3 world_pos, vec3 world_normal, vec3 camera_pos, vec3 total_light, PoeWaterProps props, PoeWaterScreen sc) {
	float md = props.color_open.a;
	vec3 mc = props.color_open.rgb * total_light;
	vec3 vp = poe_water_world_to_view(world_pos, sc);
	vec3 vd = poe_water_world_to_view_dir(normalize(world_pos - camera_pos), sc);
	vec3 vn = poe_water_world_to_view_dir(world_normal, sc);
	vec3 refr = poe_water_refracted_dir(vd, vn, 1.0, props.refraction_index);
	vec3 rr = poe_water_adaptive_stepping2(depth_tex, vp, refr, sc);
	vec3 ray = poe_water_dispersed_color(screen_tex, depth_tex, vp, rr, refr, props.dispersion, sc);
	float ratio = exp(-length(vp - rr) * md);
	vec3 diffuse = mix(mc, props.color_open.rgb * ray * 2.0, props.clarity);
	return vec4(ray * ratio + diffuse * (1.0 - ratio), 1.0);
}
#endif

// ================================================================ DECLARATIONS refraction_data
// Empty in the source (no declarations).
#ifndef POE_WATER_REFRACTION_DATA
#define POE_WATER_REFRACTION_DATA
#endif

// ================================================================ DECLARATIONS minimap
// Source declares only `uniform object float4 minimap_speckle_colour`; passed through.
#ifndef POE_WATER_MINIMAP_SPECKLE_COLOUR
#define POE_WATER_MINIMAP_SPECKLE_COLOUR
vec4 poe_water_minimap_speckle_colour(vec4 minimap_speckle_colour) { return minimap_speckle_colour; }
#endif

// ================================================================ DECLARATIONS surface_water
// Empty in the source (no declarations).
#ifndef POE_WATER_SURFACE_WATER
#define POE_WATER_SURFACE_WATER
#endif

// ================================================================ DECLARATIONS contact_fade
// Empty in the source (no declarations).
#ifndef POE_WATER_CONTACT_FADE
#define POE_WATER_CONTACT_FADE
#endif

#endif // POE_WATER_INC
