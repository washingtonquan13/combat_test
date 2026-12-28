shader_type spatial;
// The darkness. One full-screen quad, drawn after the level, that rebuilds
// each pixel's world position from depth and darkens it by how lit its
// cell of SightMask's grid is.
//
// The position is first pushed along the surface normal, past the wall's
// cells (a wall's cells can reach up to one cell beyond its face), so the
// face of a wall is judged by the floor in front of it: the far side of a
// wall belongs to the room behind it.
//
// Sight and memory are filtered by hand, only across cells of the point's
// own kind: a wall top (faces up, well above the floor) blends wall cells,
// anything else (floor, wall faces, low props) blends floor cells. The kind
// comes from the surface, not the cell: a wall's cells reach past its face,
// so the floor at its foot stands in a wall cell. A plain linear filter
// would bleed a wall lit from one side onto the dark floor behind it. A high
// surface facing up with no wall near it is no wall top but somebody's
// shoulders or head, and blends floor cells.
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled, ambient_light_disabled;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D normal_texture : hint_normal_roughness_texture, filter_nearest, repeat_disable;
// SightMask's state (sight_memory.gdshader): lit in .r, seen in .g, both
// already eased in.
uniform sampler2D state : filter_nearest, repeat_disable;
uniform sampler2D occluders : filter_nearest, repeat_disable;
uniform vec2 grid_size;
// World XZ of the grid's min corner, and its size in metres.
uniform vec2 grid_origin;
uniform vec2 grid_extent;
// How dark a cell the party has seen before, but cannot see now, stays.
// 1 = as dark as one never seen.
uniform float remembered_dark = 1.0;
// How dark a cell never seen is.
uniform float unseen_dark = 1.0;
uniform float push = 0.3;
// World height of the floor the grid lies on.
uniform float floor_y = 0.0;
// The floor's band: surfaces outside [floor_y - band_below, floor_y +
// band_height) belong to another floor's mask and are left alone.
// band_height 0 = no limit either way: the only floor.
uniform float band_below = 0.5;
uniform float band_height = 0.0;
// Open pits: centre, radius. What shows in one is as dark as its mouth.
uniform vec4 mouths[8];
uniform int mouth_count = 0;
// Above this over the floor, a surface facing up is a wall top.
const float WALL_TOP_HEIGHT = 1.2;

// The same over floor cells alone; unseen where there are none.
vec2 sample_floor(ivec2 base, vec2 f, ivec2 size) {
	vec2 sum = vec2(0.0);
	float weight = 0.0;
	for (int i = 0; i < 4; i++) {
		ivec2 o = ivec2(i & 1, i >> 1);
		ivec2 c = clamp(base + o, ivec2(0), size - 1);
		if (texelFetch(occluders, c, 0).r > 0.5) {
			continue;
		}
		float w = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
		sum += w * texelFetch(state, c, 0).rg;
		weight += w;
	}
	return weight > 0.0 ? sum / weight : vec2(0.0);
}

// A floor point with only wall cells round it: the strip between a wall's
// panel and the front of its pillars, which its collider fills. It is as lit
// as the nearest floor, and that is its own side's: a point nearer the room
// behind would be behind the panel. Unseen when there is none within
// STRIP cells: deep inside solid.
const int STRIP = 2;
vec2 sample_beside(vec2 p, ivec2 base, ivec2 size) {
	float nearest = 1e6;
	vec2 at = p;
	for (int y = -STRIP; y <= STRIP + 1; y++) {
		for (int x = -STRIP; x <= STRIP + 1; x++) {
			ivec2 c = clamp(base + ivec2(x, y), ivec2(0), size - 1);
			if (texelFetch(occluders, c, 0).r > 0.5) {
				continue;
			}
			// The cell's nearest point, so that along a straight wall the
			// light still blends from cell to cell.
			vec2 q = clamp(p, vec2(c) - 0.5, vec2(c) + 0.5);
			float d = distance(p, q);
			if (d < nearest) {
				nearest = d;
				at = q;
			}
		}
	}
	return nearest < 1e6 ? sample_floor(ivec2(floor(at)), at - floor(at), size) : vec2(0.0);
}

// Lit in .x, seen in .y, bilinear over the four nearest cells of
// `own_kind` (1 = wall, 0 = floor).
vec2 sample_same_kind(vec2 uv, float own_kind) {
	ivec2 size = ivec2(grid_size);
	vec2 p = uv * grid_size - 0.5;
	ivec2 base = ivec2(floor(p));
	vec2 f = p - floor(p);
	vec2 sum = vec2(0.0);
	float weight = 0.0;
	for (int i = 0; i < 4; i++) {
		ivec2 o = ivec2(i & 1, i >> 1);
		ivec2 c = clamp(base + o, ivec2(0), size - 1);
		if (abs(texelFetch(occluders, c, 0).r - own_kind) > 0.5) {
			continue;
		}
		float w = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
		sum += w * texelFetch(state, c, 0).rg;
		weight += w;
	}
	if (weight <= 0.0 && own_kind > 0.5) {
		// Faces up, high over the floor, and no wall is near: a person's
		// shoulders or head, or something tall. It stands on the floor there.
		return sample_floor(base, f, size);
	}
	if (weight <= 0.0) {
		return sample_beside(p, base, size);
	}
	return sum / weight;
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	float dark = unseen_dark;
	if (depth > 0.0) {
		vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
		vec3 view_pos = view.xyz / view.w;
		vec3 view_normal = normalize(textureLod(normal_texture, SCREEN_UV, 0.0).xyz * 2.0 - 1.0);
		vec3 surface = (INV_VIEW_MATRIX * vec4(view_pos, 1.0)).xyz;
		vec3 normal = normalize(mat3(INV_VIEW_MATRIX) * view_normal);
		for (int i = 0; i < mouth_count; i++) {
			vec3 eye = CAMERA_POSITION_WORLD;
			if (surface.y < mouths[i].y && eye.y > mouths[i].y) {
				vec3 at = mix(eye, surface, (eye.y - mouths[i].y) / (eye.y - surface.y));
				if (distance(at.xz, mouths[i].xz) < mouths[i].w * 1.1) {
					surface = at;
					normal = vec3(0.0, 1.0, 0.0);
				}
			}
		}
		if (band_height > 0.0 && (surface.y < floor_y - band_below || surface.y >= floor_y + band_height)) {
			discard;
		}
		vec3 world = surface + normal * push;
		float kind = (normal.y > 0.7 && surface.y > floor_y + WALL_TOP_HEIGHT) ? 1.0 : 0.0;
		vec2 uv = (world.xz - grid_origin) / grid_extent;
		if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
			vec2 lit_seen = sample_same_kind(uv, kind);
			float lit = lit_seen.x;
			float seen = lit_seen.y;
			float off = mix(unseen_dark, remembered_dark, seen);
			dark = mix(off, 0.0, lit);
		}
	}
	ALBEDO = vec3(0.0);
	ALPHA = dark;
}
