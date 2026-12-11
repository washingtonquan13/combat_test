shader_type spatial;
render_mode blend_mix,depth_draw_opaque,cull_back,diffuse_burley,specular_schlick_ggx,skip_vertex_transform;

// The goblin quarry's ground on Terrain3D (1.0.2): Terrain3D's generated
// shader (shader override), with the old baked ground's colour treatment
// (world/goblin_quarry/quarry_ground.gdshaderinc) on top. Written by hand,
// wired up by tools/quarry/build_terrain3d.gd --build.
//
// What stays Terrain3D's: vertex(), the region/height lookups and normals, the
// control map's base/overlay/blend, the texture arrays, projection and the
// height blend between the two layers of each of the four corners. The blend
// is summed per layer, so each layer is read once per pixel, not once per
// corner (see fragment()): Terrain3D's detiling, which turns each corner's
// read by its own cell, is not used, the old ground's untiling is.
//
// What is added:
//  - Each layer's colour is treated as the old ground treats it before the
//    blend (layer_colour): rock desaturated, soil and dirt tinted (dirt pale
//    and grey), grass replaced by the grass floor from grass_colour.gdshaderinc,
//    the same include and inputs the blades (quarry_blades.gdshader) colour
//    their roots with, so the blades still sink into the ground's colour.
//  - After the blend: the valley's colour drift, the relief and masks maps
//    (light, hollows, crests, runoff, sky), damp and the riverbed stones.
//  - Rock is read triplanar once per pixel (Terrain3D's own projection
//    snaps to eight directions and still stretches on curved faces).
//  - Soil, grass and dirt untiled as the old ground untiles soil and dirt
//    (untiled(): offsets walked by the variation map's slow noise).
//  - Past the old ground: grass untiled too, edges between grass and bare
//    ground wander and break up
//    into clumps (noise on the grass layer's blend height), and the path is
//    trodden: packed and pale in its middle, darker and littered at its edges,
//    with patches of tone.
//
// The texture arrays are packed by the build: albedo RGB + height, normal
// RG + ambient occlusion in B + roughness. The normal's Z is rebuilt.
//
// The colour map is not a colour here: the build writes R the grass paint
// (the bake's raw paint, which the blades grow from), G and B the old ground's
// UV (wet.x riverbed, wet.y damp bank) and A the dirt paint blurred over a
// metre or so (how deep inside a path a spot is). So it is read raw.
//
// Texture ids, the bake's paint order: 0 rock, 1 soil, 2 grass, 3 dirt, and 4
// the riverbed stones (never painted; shown by wet.x).

#include "res://world/goblin_quarry/grass_colour.gdshaderinc"

// Defined Constants
#define SKIP_PASS 0
#define VERTEX_PASS 1
#define FRAGMENT_PASS 2
#define COLOR_MAP_DEF vec4(0.0)
#define DIV_255 0.003921568627450 // 1. / 255.
#define DIV_1024 0.0009765625 // 1. / 1024.
#define TAU_16TH -0.392699081698724 // -TAU / 16.

// Inline Functions
#define DECODE_BLEND(control) float(control >> 14u & 0xFFu) * DIV_255
#define DECODE_AUTO(control) bool(control & 0x1u)
#define DECODE_BASE(control) int(control >> 27u & 0x1Fu)
#define DECODE_OVER(control) int(control >> 22u & 0x1Fu)
#define DECODE_ANGLE(control) float(control >>10u & 0xFu) * TAU_16TH
// This math recreates the scale value directly rather than using an 8 float const array.
#define DECODE_SCALE(control) (0.9 - float(((control >>7u & 0x7u) + 3u) % 8u + 1u) * 0.1)
#define DECODE_HOLE(control) bool(control >>2u & 0x1u)

#define ROCK 0
#define SOIL 1
#define GRASS 2
#define DIRT 3
#define BED 4

// Private uniforms (set by Terrain3D)
uniform vec3 _camera_pos = vec3(0.f);
uniform float _mesh_size = 48.f;
uniform uint _background_mode = 1u; // NONE = 0, FLAT = 1, NOISE = 2
uniform uint _mouse_layer = 0x80000000u; // Layer 32
uniform float _vertex_spacing = 1.0;
uniform float _vertex_density = 1.0; // = 1./_vertex_spacing
uniform float _region_size = 1024.0;
uniform float _region_texel_size = 0.0009765625; // = 1./region_size
uniform int _region_map_size = 32;
uniform int _region_map[1024];
uniform vec2 _region_locations[1024];
uniform float _texture_normal_depth_array[32];
uniform float _texture_ao_strength_array[32];
uniform float _texture_roughness_mod_array[32];
uniform float _texture_uv_scale_array[32];
uniform vec2 _texture_detile_array[32];
uniform vec4 _texture_color_array[32];
uniform highp sampler2DArray _height_maps : repeat_disable;
uniform highp sampler2DArray _control_maps : repeat_disable;
#define FILTER_LINEAR
// Raw data, not colour (see the header).
uniform highp sampler2DArray _color_maps : filter_linear_mipmap, repeat_disable;
uniform highp sampler2DArray _texture_array_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform highp sampler2DArray _texture_array_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

// Terrain3D's public uniforms
uniform float blend_sharpness : hint_range(0, 1) = 0.5;
uniform bool flat_terrain_normals = false;
uniform bool enable_projection = true;
uniform float projection_threshold : hint_range(0.0, 0.99, 0.01) = 0.8;
uniform float mipmap_bias : hint_range(0.5, 1.5, 0.01) = 1.0;
uniform float depth_blur : hint_range(0.0, 35.0, 0.1) = 0.0;
uniform float bias_distance : hint_range(0.0, 16384.0, 0.1) = 512.0;

// The old ground's inputs, as the bake sets them on it and on the blades.
uniform sampler2D ground_soil : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D ground_grass : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D terrain_relief : filter_linear_mipmap, repeat_disable;
uniform sampler2D terrain_masks : filter_linear_mipmap, repeat_disable;
uniform vec4 relief_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float relief_amount = 0.0;
uniform float occlusion_amount = 0.0;
uniform float shape_paint = 0.0;
uniform float rock_tile = 0.22;
uniform float bed_tile = 0.45;
uniform float grass_tile = 0.33;
uniform float dirt_tile = 0.36;
uniform float grass_far_start = 28.0;
uniform float grass_far_end = 44.0;
uniform float field_cover = 0.48;
uniform float field_shade = 0.5;
// The old ground's slow noise (its untiling walks by R).
uniform sampler2D variation : filter_linear_mipmap, repeat_enable;

// Edges: how far (in blend height) the grass's edge wanders over a couple of
// metres, and how much it breaks into clumps a few hand-widths across.
uniform float edge_wander = 0.12;
uniform float edge_tufts = 0.14;
uniform float tuft_scale = 2.4;
// The path: how much its tone varies, and how much its middle is packed
// (paler, smoother) against its edges (darker, littered).
uniform float path_tone = 1.0;
uniform float path_wear = 1.0;

struct material {
	vec4 albedo_height;
	vec4 normal_rough;
	float normal_map_depth;
	float ao;
	vec4 layer_w; // rock, soil, grass, dirt
	float total_weight;
};

// What the layer treatment needs, worked out once per pixel.
struct quarry_ctx {
	vec3 g_avg;     // the grass texture's average, as the blades read it
	vec3 g_top;     // grass_top() here
	float cover;    // how much grass the blades make here
	float field;    // how far the grass layer has turned to the field's colour
	float tuft;     // added to the grass layer's blend height
	vec4 rock_alb;  // the rock, triplanar: albedo + height
	vec4 rock_nrm;  // normal in Terrain3D's frame (x tangent, y up, z binormal) + roughness
	float rock_ao;
	vec2 o1, o2;    // untiling: the two offsets and the blend between them
	float ob;
};

varying float v_vertex_xz_dist;
varying vec3 v_vertex;

////////////////////////
// Vertex (Terrain3D's, unchanged)
////////////////////////

ivec3 get_index_coord(const vec2 uv, const int search) {
	vec2 r_uv = round(uv);
	vec2 o_uv = mod(r_uv,_region_size);
	ivec2 pos;
	int bounds, layer_index = -1;
	for (int i = -1; i < clamp(search, SKIP_PASS, FRAGMENT_PASS); i++) {
		if ((layer_index == -1 && _background_mode == 0u ) || i < 0) {
			r_uv -= i == -1 ? vec2(0.0) : vec2(float(o_uv.x <= o_uv.y), float(o_uv.y <= o_uv.x));
			pos = ivec2(floor((r_uv) * _region_texel_size)) + (_region_map_size / 2);
			bounds = int(uint(pos.x | pos.y) < uint(_region_map_size));
			layer_index = (_region_map[ pos.y * _region_map_size + pos.x ] * bounds - 1);
		}
	}
	return ivec3(ivec2(mod(r_uv,_region_size)), layer_index);
}

vec3 get_index_uv(const vec2 uv2) {
	ivec2 pos = ivec2(floor(uv2)) + (_region_map_size / 2);
	int bounds = int(uint(pos.x | pos.y) < uint(_region_map_size));
	int layer_index = _region_map[ pos.y * _region_map_size + pos.x ] * bounds - 1;
	return vec3(uv2 - _region_locations[layer_index], float(layer_index));
}

void vertex() {
	v_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_vertex_xz_dist = length(v_vertex.xz - _camera_pos.xz);
	float scale = MODEL_MATRIX[0][0];
	float vertex_lerp = smoothstep(0.55, 0.95, (v_vertex_xz_dist / scale - _mesh_size - 4.0) / (_mesh_size - 2.0));
	vec2 v_fract = fract(VERTEX.xz * 0.5) * 2.0;
	vec2 shift = (scale < _vertex_spacing + 1e-6) ?
		mix(v_fract, vec2(v_fract.x, -v_fract.y),
			round(fract(round(mod(v_vertex.z * _vertex_density, 4.0)) *
			round(mod(v_vertex.x * _vertex_density, 4.0)) * 0.25))
			) :
		v_fract * round((fract(v_vertex.xz * 0.25 / scale) - 0.5) * 4.0);
	vec2 start_pos = v_vertex.xz * _vertex_density;
	vec2 end_pos = (v_vertex.xz - shift * scale) * _vertex_density;
	v_vertex.xz -= shift * scale * vertex_lerp;
	UV = v_vertex.xz * _vertex_density;
	UV2 = fma(UV, vec2(_region_texel_size), vec2(0.5 * _region_texel_size));
	ivec3 v_region = get_index_coord(start_pos, VERTEX_PASS);
	uint control = floatBitsToUint(texelFetch(_control_maps, v_region, 0)).r;
	bool hole = DECODE_HOLE(control);
	if ( !(CAMERA_VISIBLE_LAYERS == _mouse_layer) &&
			(hole || (_background_mode == 0u && v_region.z == -1))) {
		v_vertex.x = 0. / 0.;
	} else {
		ivec3 coord_a = get_index_coord(start_pos, VERTEX_PASS);
		ivec3 coord_b = get_index_coord(end_pos, VERTEX_PASS);
		float h = mix(texelFetch(_height_maps, coord_a, 0).r,texelFetch(_height_maps, coord_b, 0).r,vertex_lerp);
		v_vertex.y = h;
	}
	VERTEX = (VIEW_MATRIX * vec4(v_vertex, 1.0)).xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	BINORMAL = normalize((MODELVIEW_MATRIX * vec4(BINORMAL, 0.0)).xyz);
	TANGENT = normalize((MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz);
}

////////////////////////
// Fragment
////////////////////////

// The old ground's tile offsets (quarry_ground.gdshaderinc).
vec2 hash2(float n) {
	return fract(sin(vec2(n * 127.1 + 1.7, n * 311.7 + 9.3)) * 43758.5453);
}

vec2 rotate_vec2(const vec2 v, const vec2 cs) {
	return vec2(fma(cs.x, v.x,  cs.y * v.y), fma(cs.x, v.y, -cs.y * v.x));
}

float lum(vec3 c) {
	return grass_colour_lum(c);
}

// A packed normal texel (RG normal, B ambient occlusion) to Terrain3D's frame:
// x tangent, y up (rebuilt), z binormal.
vec3 unpack_normal(vec4 t) {
	vec2 n = t.rg * 2.0 - 1.0;
	return vec3(n.x, sqrt(max(0.0, 1.0 - dot(n, n))), n.y);
}

// A layer's colour before the blend, as quarry_ground.gdshaderinc treats it.
vec3 layer_colour(const int id, vec3 a, const quarry_ctx c) {
	if (id == ROCK) {
		return mix(vec3(lum(a)), a, 0.75);
	}
	if (id == SOIL) {
		return a * vec3(0.72, 0.68, 0.6);
	}
	if (id == GRASS) {
		vec3 g = grass_root(mix(c.g_avg, a, 0.3));
		float streak = clamp(mix(1.0, lum(a) / max(lum(c.g_avg), 0.02), 0.8), 0.6, 1.4);
		g *= mix(vec3(0.62, 0.58, 0.46), vec3(1.0), c.cover);
		if (c.cover > 0.0) {
			g = grass_floor(g, c.g_top, c.cover, streak);
			g = mix(g, c.g_top * field_shade, c.field);
		}
		return g;
	}
	if (id == DIRT) {
		return mix(vec3(lum(a)), a, 0.3) * vec3(0.74, 0.72, 0.66);
	}
	return a;
}

// One layer as read, treated: colour, normal (Terrain3D's
// frame), ambient occlusion, and the height it blends by.
struct layer_read {
	vec4 alb;
	vec4 nrm;
	float ao;
	float lift;
};

// Terrain3D's per-corner frame for the texture reads: where the corner reads
// its layers (projected on steep corners), and its rotation.
struct corner_frame {
	vec2 i_uv;
	vec4 i_dd;
	mat2 p_align;
	vec2 c_cs_angle;
};

// One layer in one frame: Terrain3D's read, untiled as the old ground's
// untiled() (rock: the triplanar read from ctx), then the quarry's treatment.
layer_read read_layer(const int id, const corner_frame f, const quarry_ctx c) {
	vec4 alb;
	vec4 nrm;
	float ao;
	vec2 i_uv = f.i_uv;
	vec4 i_dd = f.i_dd;
	vec2 c_cs_angle = f.c_cs_angle;
	if (id == ROCK) {
		alb = c.rock_alb;
		nrm = c.rock_nrm;
		ao = c.rock_ao;
	} else {
		float id_scale = _texture_uv_scale_array[id];
		vec4 id_dd = i_dd * id_scale;
		id_dd.xy = rotate_vec2(id_dd.xy, c_cs_angle);
		id_dd.zw = rotate_vec2(id_dd.zw, c_cs_angle);
		vec2 id_uv = i_uv * id_scale;
		// Untiled: at two offsets, blended by c.ob, a pixel reading one
		// offset taking the same derivatives as its neighbours reading both.
		vec2 oa = c.ob > 0.99 ? c.o2 : c.o1;
		alb = textureGrad(_texture_array_albedo, vec3(id_uv + oa, float(id)), id_dd.xy, id_dd.zw);
		vec4 raw = textureGrad(_texture_array_normal, vec3(id_uv + oa, float(id)), id_dd.xy, id_dd.zw);
		if (c.ob >= 0.01 && c.ob <= 0.99) {
			alb = mix(alb, textureGrad(_texture_array_albedo, vec3(id_uv + c.o2, float(id)), id_dd.xy, id_dd.zw), c.ob);
			raw = mix(raw, textureGrad(_texture_array_normal, vec3(id_uv + c.o2, float(id)), id_dd.xy, id_dd.zw), c.ob);
		}
		ao = raw.b;
		nrm = vec4(unpack_normal(raw), clamp(raw.a + _texture_roughness_mod_array[id], 0., 1.));
		alb.rgb *= _texture_color_array[id].rgb;
		nrm.xz = rotate_vec2(nrm.xz, c_cs_angle) * f.p_align;
	}
	// The blend height, as the old ground's: half the texture's height.
	float lift = alb.a * 0.5;
	if (id == GRASS) {
		// Flattened, as the old ground: blades stand on it, its own relief
		// would only show as gravel. Its blend height wanders and clumps, so
		// grass straggles into bare ground at the edges.
		alb.a = alb.a * 0.4 + 0.3;
		lift = alb.a * 0.5 + c.tuft;
		nrm.xyz = mix(nrm.xyz, vec3(0.0, 1.0, 0.0), 0.6);
	}
	alb.rgb = layer_colour(id, alb.rgb, c);
	return layer_read(alb, nrm, ao, lift);
}

corner_frame frame_of(const vec3 base_ddx, const vec3 base_ddy, const uint control, const vec3 i_normal) {
	vec2 i_uv = v_vertex.xz;
	vec4 i_dd = vec4(base_ddx.xz, base_ddy.xz);
	mat2 p_align = mat2(1.);
	if (i_normal.y <= projection_threshold && enable_projection) {
		p_align = mat2(vec2(i_normal.z, -i_normal.x), vec2(i_normal.x, i_normal.z));
		vec2 xz = round(normalize(-i_normal.xz) * 1.3065629648763765);
		xz *= abs(xz.x) + abs(xz.y) > 1.5 ? 0.7071067811865475 : 1.0;
		xz = vec2(-xz.y, xz.x);
		i_uv = vec2(dot(v_vertex.xz, xz), -v_vertex.y);
		i_dd.xy = vec2(dot(base_ddx.xz, xz), -base_ddx.y);
		i_dd.zw = vec2(dot(base_ddy.xz, xz), -base_ddy.y);
	}
	float control_scale = DECODE_SCALE(control);
	i_dd *= control_scale;
	i_uv *= control_scale;
	float c_angle = DECODE_ANGLE(control);
	vec2 c_cs_angle = vec2(cos(c_angle), sin(c_angle));
	i_uv = rotate_vec2(i_uv, c_cs_angle);
	return corner_frame(i_uv, i_dd, p_align, c_cs_angle);
}

// Rock on three planes, as the old ground (world position with y flipped,
// planes weighted by the normal to the 6th). Returns the colour + height; the
// normal comes back in world space.
void rock_triplanar(vec3 n, vec3 n_final, vec3 base_ddx, vec3 base_ddy, out vec4 alb, out vec4 nrm_world, out float ao) {
	vec3 an = abs(n);
	vec3 tw = pow(an, vec3(6.0));
	tw /= dot(tw, vec3(1.0));
	vec3 pos = v_vertex * vec3(1.0, -1.0, 1.0) * rock_tile;
	vec3 dx = base_ddx * vec3(1.0, -1.0, 1.0) * rock_tile;
	vec3 dy = base_ddy * vec3(1.0, -1.0, 1.0) * rock_tile;
	vec4 a = vec4(0.0);
	vec4 r = vec4(0.0);
	if (tw.z > 0.002) {
		a += textureGrad(_texture_array_albedo, vec3(pos.xy, 0.0), dx.xy, dy.xy) * tw.z;
		r += textureGrad(_texture_array_normal, vec3(pos.xy, 0.0), dx.xy, dy.xy) * tw.z;
	}
	if (tw.y > 0.002) {
		a += textureGrad(_texture_array_albedo, vec3(pos.xz, 0.0), dx.xz, dy.xz) * tw.y;
		r += textureGrad(_texture_array_normal, vec3(pos.xz, 0.0), dx.xz, dy.xz) * tw.y;
	}
	if (tw.x > 0.002) {
		vec2 f = vec2(-1.0, 1.0);
		a += textureGrad(_texture_array_albedo, vec3(pos.zy * f, 0.0), dx.zy * f, dy.zy * f) * tw.x;
		r += textureGrad(_texture_array_normal, vec3(pos.zy * f, 0.0), dx.zy * f, dy.zy * f) * tw.x;
	}
	alb = a;
	ao = r.b;
	// The old ground's tangent frame, blended by the normal's axes.
	vec3 t = normalize(vec3(0.0, 0.0, -1.0) * an.x + vec3(1.0, 0.0, 0.0) * an.y + vec3(1.0, 0.0, 0.0) * an.z);
	vec3 b = normalize(vec3(0.0, 1.0, 0.0) * an.x + vec3(0.0, 0.0, -1.0) * an.y + vec3(0.0, 1.0, 0.0) * an.z);
	vec2 m = r.rg * 2.0 - 1.0;
	nrm_world = vec4(normalize(t * m.x + b * m.y + n_final * sqrt(max(0.0, 1.0 - dot(m, m)))), r.a);
}

void fragment() {
	vec2 uv = UV;
	vec2 uv2 = UV2;
	vec3 region_uv = get_index_uv(uv2);
	const vec3 offsets = vec3(0, 1, 2);
	vec2 index_id = floor(uv);
	vec2 weight = fract(uv);
	vec2 invert = 1.0 - weight;
	vec4 weights = vec4(
		invert.x * weight.y, // 0
		weight.x * weight.y, // 1
		weight.x * invert.y, // 2
		invert.x * invert.y  // 3
	);
	ivec3 index[4];
	index[0] = get_index_coord(index_id + offsets.xy, FRAGMENT_PASS);
	index[1] = get_index_coord(index_id + offsets.yy, FRAGMENT_PASS);
	index[2] = get_index_coord(index_id + offsets.yx, FRAGMENT_PASS);
	index[3] = get_index_coord(index_id + offsets.xx, FRAGMENT_PASS);

	vec3 base_ddx = dFdxCoarse(v_vertex);
	vec3 base_ddy = dFdyCoarse(v_vertex);
	float region_mip = log2(max(length(base_ddx.xz), length(base_ddy.xz)) * _vertex_density);
	bool bilerp = region_mip < 0.0 && region_uv.z > -1.;

	vec3 index_normal[4];
	float h[4];
	float u = 0.0;
	float v = 0.0;
	h[3] = texelFetch(_height_maps, index[3], 0).r; // 0 (0,0)
	h[2] = texelFetch(_height_maps, index[2], 0).r; // 1 (1,0)
	h[0] = texelFetch(_height_maps, index[0], 0).r; // 2 (0,1)
	index_normal[3] = normalize(vec3(h[3] - h[2] + u, _vertex_spacing, h[3] - h[0] + v));
	vec3 w_normal = index_normal[3];

	float bias = mix(mipmap_bias,
		depth_blur + 1.,
		smoothstep(0.0, 1.0, (v_vertex_xz_dist - bias_distance) * DIV_1024));
	base_ddx *= bias;
	base_ddy *= bias;

	vec4 color_map = region_uv.z > -1.0 ? textureLod(_color_maps, region_uv, region_mip) : COLOR_MAP_DEF;
	if (bilerp) {
		vec4 col_map[4];
		col_map[3] = index[3].z > -1 ? texelFetch(_color_maps, index[3], 0) : COLOR_MAP_DEF;
		col_map[0] = index[0].z > -1 ? texelFetch(_color_maps, index[0], 0) : COLOR_MAP_DEF;
		col_map[1] = index[1].z > -1 ? texelFetch(_color_maps, index[1], 0) : COLOR_MAP_DEF;
		col_map[2] = index[2].z > -1 ? texelFetch(_color_maps, index[2], 0) : COLOR_MAP_DEF;
		color_map =
			col_map[0] * weights[0] +
			col_map[1] * weights[1] +
			col_map[2] * weights[2] +
			col_map[3] * weights[3] ;
		h[1] = texelFetch(_height_maps, index[1], 0).r; // 3 (1,1)
		float h_4 = texelFetch(_height_maps, get_index_coord(index_id + offsets.yz, FRAGMENT_PASS), 0).r; // 4 (1,2)
		float h_5 = texelFetch(_height_maps, get_index_coord(index_id + offsets.zy, FRAGMENT_PASS), 0).r; // 5 (2,1)
		float h_6 = texelFetch(_height_maps, get_index_coord(index_id + offsets.zx, FRAGMENT_PASS), 0).r; // 6 (2,0)
		float h_7 = texelFetch(_height_maps, get_index_coord(index_id + offsets.xz, FRAGMENT_PASS), 0).r; // 7 (0,2)
		index_normal[0] = normalize(vec3(h[0] - h[1] + u, _vertex_spacing, h[0] - h_7 + v));
		index_normal[1] = normalize(vec3(h[1] - h_5 + u, _vertex_spacing, h[1] - h_4 + v));
		index_normal[2] = normalize(vec3(h[2] - h_6 + u, _vertex_spacing, h[2] - h[1] + v));
		w_normal =
			index_normal[0] * weights[0] +
			index_normal[1] * weights[1] +
			index_normal[2] * weights[2] +
			index_normal[3] * weights[3] ;
	}
	w_normal = normalize(w_normal);

	// The quarry's maps: the fine ground's slope and sky, and its shape.
	vec2 xz = v_vertex.xz;
	vec2 relief_uv = (xz - relief_rect.xy) * relief_rect.zw;
	vec3 relief = texture(terrain_relief, relief_uv).rgb;
	vec3 shape = texture(terrain_masks, relief_uv).rgb;
	float hollow = (shape.g - 0.5) * 2.0;
	float fill = max(hollow, 0.0) * shape_paint;
	float g_paint = color_map.r;
	vec2 wet = color_map.gb;
	float path_core = color_map.a;

	// The fine ground's slope added to the terrain's own, as heights add; the
	// tangent frame from it, as Terrain3D builds its own.
	vec2 fine = (relief.rg - 0.5) * 2.0 * relief_amount;
	vec3 n_final = normalize(w_normal / max(w_normal.y, 0.2) - vec3(fine.x, 0.0, fine.y));
	vec3 w_tangent = cross(n_final, vec3(0.0, 0.0, 1.0));
	w_tangent = dot(w_tangent, w_tangent) > 1e-6 ? normalize(w_tangent) : vec3(1.0, 0.0, 0.0);
	vec3 w_binormal = normalize(cross(n_final, w_tangent));
	if (flat_terrain_normals) {
		NORMAL = normalize(cross(dFdyCoarse(VERTEX),dFdxCoarse(VERTEX)));
		TANGENT = normalize(cross(NORMAL, VIEW_MATRIX[2].xyz));
		BINORMAL = normalize(cross(NORMAL, TANGENT));
	} else {
		NORMAL = mat3(VIEW_MATRIX) * n_final;
		TANGENT = mat3(VIEW_MATRIX) * w_tangent;
		BINORMAL = mat3(VIEW_MATRIX) * w_binormal;
	}

	uvec4 control = uvec4(floatBitsToUint(texelFetch(_control_maps, index[3], 0).r));
	if (bilerp) {
		control = uvec4(
		floatBitsToUint(texelFetch(_control_maps, index[0], 0).r),
		floatBitsToUint(texelFetch(_control_maps, index[1], 0).r),
		floatBitsToUint(texelFetch(_control_maps, index[2], 0).r),
		control[3]);
	}
	ivec4 t_id[2] = {ivec4(control >> uvec4(27u) & uvec4(0x1Fu)),
		ivec4(control >> uvec4(22u) & uvec4(0x1Fu))};
	ivec2 texture_ids[4] = ivec2[4](
		ivec2(t_id[0].x, t_id[1].x),
		ivec2(t_id[0].y, t_id[1].y),
		ivec2(t_id[0].z, t_id[1].z),
		ivec2(t_id[0].w, t_id[1].w));
	vec4 weights_id_1 = vec4(control >> uvec4(14u) & uvec4(0xFFu)) * DIV_255;
	vec4 weights_id_0 = 1.0 - weights_id_1;
	vec2 t_weights[4] = vec2[4](
				vec2(weights_id_0[0], weights_id_1[0]),
				vec2(weights_id_0[1], weights_id_1[1]),
				vec2(weights_id_0[2], weights_id_1[2]),
				vec2(weights_id_0[3], weights_id_1[3]));
	#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
	if (bilerp) {
		t_weights = {vec2(0), vec2(0), vec2(0), vec2(0)};
		weights_id_0 *= weights;
		weights_id_1 *= weights;
		for (int i = 0; i < 4; i++) {
			vec2 w_0 = vec2(weights_id_0[i]);
			vec2 w_1 = vec2(weights_id_1[i]);
			ivec2 id_0 = texture_ids[i].xx;
			ivec2 id_1 = texture_ids[i].yy;
			t_weights[0] += fma(w_0, vec2(equal(texture_ids[0], id_0)), w_1 * vec2(equal(texture_ids[0], id_1)));
			t_weights[1] += fma(w_0, vec2(equal(texture_ids[1], id_0)), w_1 * vec2(equal(texture_ids[1], id_1)));
			t_weights[2] += fma(w_0, vec2(equal(texture_ids[2], id_0)), w_1 * vec2(equal(texture_ids[2], id_1)));
			t_weights[3] += fma(w_0, vec2(equal(texture_ids[3], id_0)), w_1 * vec2(equal(texture_ids[3], id_1)));
		}
	}
	#endif

	// Which layers this pixel may read, so the per-pixel work below is only
	// done where it shows.
	bvec4 has_rock = bvec4(equal(t_id[0], ivec4(ROCK))) ;
	bool any_rock = any(equal(t_id[0], ivec4(ROCK))) || any(equal(t_id[1], ivec4(ROCK)));
	bool any_grass = any(equal(t_id[0], ivec4(GRASS))) || any(equal(t_id[1], ivec4(GRASS)));

	float d_field = drift_field(xz);

	quarry_ctx c;
	c.g_avg = vec3(0.0);
	c.g_top = vec3(0.0);
	c.cover = 0.0;
	c.field = 0.0;
	c.tuft = 0.0;
	c.rock_alb = vec4(0.0);
	c.rock_nrm = vec4(0.0, 1.0, 0.0, 1.0);
	c.rock_ao = 1.0;
	// The old ground's untiling: eight placements, the slow noise walking
	// between them.
	float u_k = texture(variation, xz * 0.05).r * 8.0;
	float u_i = floor(u_k);
	c.o1 = hash2(u_i);
	c.o2 = hash2(u_i + 1.0);
	c.ob = smoothstep(0.3, 0.7, fract(u_k));
	if (any_grass) {
		// As quarry_ground.gdshaderinc: the blades grow where the paint has
		// grass (0.08 and up, denser and taller with more) and the ground is
		// flat enough (the bake's rule).
		float g = g_paint;
		c.cover = step(0.08, g) * min(1.0, g * 2.0) * pow(mix(0.55, 1.0, g), 2.0) * smoothstep(0.74, 0.86, w_normal.y);
		c.g_avg = textureLod(ground_grass, xz * grass_tile, 7.0).rgb;
		if (c.cover > 0.0) {
			float dip = (shape.b - 0.5) * 2.0 * shape_paint;
			c.g_top = grass_top_of(grass_masks_in(ground_soil, xz, 5.0, d_field), vec3(1.0), dip);
			c.field = smoothstep(grass_far_start, grass_far_end, length(VERTEX)) * c.cover * field_cover;
		}
		// The edge wanders over a couple of metres and breaks into clumps
		// (only where grass meets another layer).
		bool mixed = any(notEqual(t_id[0], ivec4(GRASS))) || dot(vec4(notEqual(t_id[1], ivec4(GRASS))), step(vec4(1e-6), weights_id_1)) > 0.0;
		if (mixed) {
			float wander = value_noise(xz * 0.55 + vec2(13.0, 7.0)) * 0.65 + value_noise(xz * 1.3 + vec2(2.0, 41.0)) * 0.35;
			float clump = value_noise(xz * tuft_scale + vec2(31.0, 5.0)) * 0.6 + value_noise(xz * tuft_scale * 2.3 + vec2(8.0, 77.0)) * 0.4;
			c.tuft = (wander - 0.5) * 2.0 * edge_wander + (smoothstep(0.35, 0.75, clump) - 0.5) * 2.0 * edge_tufts;
		}
	}
	if (any_rock) {
		vec4 rn;
		rock_triplanar(w_normal, n_final, base_ddx, base_ddy, c.rock_alb, rn, c.rock_ao);
		// Into Terrain3D's frame for this pixel (x tangent, y up, z binormal).
		c.rock_nrm = vec4(dot(rn.xyz, w_tangent), dot(rn.xyz, n_final), dot(rn.xyz, w_binormal), rn.a);
	}

	material mat = material(vec4(0.0), vec4(0.0), 0., 0., vec4(0.0), 0.);
	// Terrain3D's blend, per layer: each corner weighs its two layers by
	// their height, and every corner reads a layer where corner 3 does (the
	// control map's scale and angle are the same everywhere, and the layers
	// aren't detiled), so each layer is read once per pixel, not once per
	// corner, and takes the summed weight of every corner that holds it.
	corner_frame f3 = frame_of(base_ddx, base_ddy, control[3], index_normal[3]);
	vec4 blend4 = vec4(control >> uvec4(14u) & uvec4(0xFFu)) * DIV_255;
	// Which layers the corners hold.
	bvec4 uses_a = lessThan(blend4, vec4(1.0));
	bvec4 uses_b = greaterThan(blend4, vec4(0.0));
	if (!bilerp) {
		uses_a = bvec4(false, false, false, uses_a.w);
		uses_b = bvec4(false, false, false, uses_b.w);
	}
	vec4 present = vec4(0.0);
	for (int k = 0; k < 4; k++) {
		present += vec4(equal(ivec4(texture_ids[k].x), ivec4(0, 1, 2, 3))) * float(uses_a[k]);
		present += vec4(equal(ivec4(texture_ids[k].y), ivec4(0, 1, 2, 3))) * float(uses_b[k]);
	}
	// What the weights need of each layer: its height and its normal.
	vec4 lift = vec4(0.0), nx = vec4(0.0), ny = vec4(1.0), nz = vec4(0.0);
	layer_read reads[4];
	for (int i = 0; i < 4; i++) {
		reads[i] = layer_read(vec4(0.0), vec4(0.0, 1.0, 0.0, 0.0), 1.0, 0.0);
		if (present[i] > 0.0) {
			layer_read l = read_layer(i, f3, c);
			reads[i] = l;
			lift[i] = l.lift;
			nx[i] = l.nrm.x;
			ny[i] = l.nrm.y;
			nz[i] = l.nrm.z;
		}
	}
	float sharpness = fma(56., blend_sharpness, 8.);
	vec3 T = normalize(base_ddx), B = -normalize(base_ddy);
	vec4 layer_wt = vec4(0.0);
	for (int k = 0; k < 4; k++) {
		vec4 is_a = vec4(equal(ivec4(texture_ids[k].x), ivec4(0, 1, 2, 3)));
		vec4 is_b = vec4(equal(ivec4(texture_ids[k].y), ivec4(0, 1, 2, 3)));
		float world_normal = 1.0;
		if (uses_a[k]) {
			vec3 n = vec3(dot(nx, is_a), dot(ny, is_a), dot(nz, is_a));
			world_normal = fma(T, vec3(n.x), fma(B, vec3(n.z), index_normal[k] * vec3(n.y))).y;
			layer_wt += is_a * exp2(sharpness * log2(max(weights[k] + t_weights[k].x + dot(lift, is_a), 1e-6))) * weights[k];
		}
		if (uses_b[k] && texture_ids[k].y != texture_ids[k].x) {
			layer_wt += is_b * exp2(sharpness * log2(max(weights[k] + t_weights[k].y + dot(lift, is_b) * clamp(world_normal, 0., 1.), 1e-6))) * weights[k];
		}
	}
	for (int i = 0; i < 4; i++) {
		if (layer_wt[i] > 0.0) {
			layer_read l = reads[i];
			mat.albedo_height = fma(l.alb, vec4(layer_wt[i]), mat.albedo_height);
			mat.normal_rough = fma(l.nrm, vec4(layer_wt[i]), mat.normal_rough);
			mat.normal_map_depth = fma(_texture_normal_depth_array[i], layer_wt[i], mat.normal_map_depth);
			mat.ao = fma(l.ao, layer_wt[i], mat.ao);
		}
	}
	mat.layer_w = layer_wt;
	mat.total_weight = layer_wt.x + layer_wt.y + layer_wt.z + layer_wt.w;
	float weight_inv = 1.0 / max(mat.total_weight, 1e-20);
	mat.albedo_height *= weight_inv;
	mat.normal_rough *= weight_inv;
	mat.normal_map_depth *= weight_inv;
	mat.ao *= weight_inv;
	vec4 lw = mat.layer_w * weight_inv;
	float height = mat.albedo_height.a;
	vec3 nrm = mat.normal_rough.xyz;

	// Colour drift across the valley; rock keeps most of its own colour.
	vec3 dry = mat.albedo_height.rgb * mix(ground_drift_in(xz, d_field), vec3(1.0), lw.r * 0.75);

	// The path, trodden: patches of tone, packed pale in its middle, darker
	// and littered with soil toward its edges, smoother where packed.
	if (lw.a > 0.0) {
		float n1 = value_noise(xz * 0.42 + vec2(61.0, 17.0));
		float n2 = value_noise(xz * 1.6 + vec2(5.0, 93.0));
		float tone = mix(1.0, mix(0.88, 1.08, n1) * mix(0.95, 1.04, n2), path_tone);
		float packed = smoothstep(0.45, 0.95, path_core + (n2 - 0.5) * 0.2);
		vec3 wear = mix(vec3(0.86, 0.82, 0.75), vec3(1.04, 1.03, 1.01), packed);
		dry *= mix(vec3(1.0), tone * mix(vec3(1.0), wear, path_wear), lw.a);
		nrm = mix(nrm, vec3(0.0, 1.0, 0.0), lw.a * packed * 0.35 * path_wear);
	}

	// The riverbed's stones stand out of the bank first, the gaps last.
	vec3 b_a = vec3(0.0), b_n = vec3(0.0, 1.0, 0.0);
	float b_h = 0.0, b_r = 1.0, b_ao = 1.0;
	float bed = 0.0;
	if (wet.x > 0.142) {
		vec2 uv_b = xz * bed_tile;
		vec2 b_dx = base_ddx.xz * bed_tile, b_dy = base_ddy.xz * bed_tile;
		vec4 ba = textureGrad(_texture_array_albedo, vec3(uv_b, float(BED)), b_dx, b_dy);
		vec4 bn = textureGrad(_texture_array_normal, vec3(uv_b, float(BED)), b_dx, b_dy);
		b_a = ba.rgb;
		b_h = ba.a;
		b_n = unpack_normal(bn);
		b_r = bn.a;
		b_ao = bn.b;
		bed = clamp(wet.x * (0.3 + b_h * 1.8) - 0.2, 0.0, 1.0);
		bed = smoothstep(0.1, 0.7, bed);
	}
	height = mix(height, b_h, bed);
	float damp = wet.y * mix(1.15, 0.7, height);
	ALBEDO = mix(dry, b_a * 0.8, bed) * mix(1.0, 0.62, clamp(damp, 0.0, 1.0));
	// Hollows hold damp and litter, crests dry pale; runoff stains rock.
	ALBEDO *= mix(1.0, 0.8, fill) * mix(1.0, 1.08, max(-hollow, 0.0) * shape_paint);
	ALBEDO *= mix(1.0, 0.8, shape.r * lw.r * shape_paint);
	float sky = mix(1.0, relief.b, occlusion_amount);
	ALBEDO *= mix(0.9, 1.0, sky);

	nrm = mix(nrm, b_n, bed);
	float rough = mix(mat.normal_rough.a, b_r, bed);
	float ao = mix(mat.ao, b_ao, bed);

	// Far away the normal map's mips have flattened its relief; a read of
	// the dirt at a fifth of its scale puts bumps back at the size a pixel
	// still sees.
	float far = smoothstep(14.0, 50.0, length(VERTEX)) * (1.0 - lw.r) * (1.0 - bed);
	if (far > 0.0) {
		float t = dirt_tile * 0.21;
		vec3 far_n = unpack_normal(textureGrad(_texture_array_normal, vec3(xz * t, float(DIRT)), base_ddx.xz * t, base_ddy.xz * t));
		nrm = vec3(nrm.x + far_n.x * far * 0.8, nrm.y, nrm.z + far_n.z * far * 0.8);
	}

	// Crevices: the rock's own height deepens its AO.
	AO = ao * mix(1.0, mix(0.55, 1.0, c.rock_alb.a), lw.r) * sky;
	AO_LIGHT_AFFECT = 0.4;
	ROUGHNESS = mix(clamp(rough, 0.55, 1.0), 0.35, clamp(damp, 0.0, 1.0) * 0.8);
	METALLIC = 0.0;
	NORMAL_MAP = fma(normalize(nrm.xzy), vec3(0.5), vec3(0.5));
	NORMAL_MAP_DEPTH = mix(mat.normal_map_depth, 1.1, bed);
}
