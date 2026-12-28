shader_type canvas_item;
// One texel per cell of SightMask's occluder grid. Each texel marches a ray
// to every party member over the grid and writes how lit it is: 1 where a
// member sees it inside the light radius, falling to 0 at the radius' edge.
//
// A texel inside a wall first walks out of the wall toward the member, so
// a wall's top is lit from the side that can see it (up to MAX_WALL_CELLS). A floor texel gets
// no such allowance, so the floor behind a wall stays dark.
render_mode unshaded, blend_disabled;

// The thickest wall a texel may walk out of, in cells.
const float MAX_WALL_CELLS = 3.0;

uniform sampler2D occluders : filter_nearest, repeat_disable;
uniform vec2 grid_size;
uniform vec2 members[8];
uniform int member_count = 0;
// In cells.
uniform float radius = 40.0;
uniform float softness = 0.4;
// 1 for a member down a pit, at its mouth: it lights no more than the mouth.
uniform float in_pit[8];
uniform float mouth = 6.6;

float occupied(vec2 cell) {
	return texelFetch(occluders, ivec2(cell), 0).r;
}

// Walks the grid cell by cell from one point to the other: 1 if no wall
// cell lies between.
float sees(vec2 from, vec2 to) {
	vec2 delta = to - from;
	float len = length(delta);
	if (len < 0.5) {
		return 1.0;
	}
	vec2 dir = delta / len;
	vec2 at = floor(from);
	vec2 goal = floor(to);
	vec2 way = sign(dir);
	vec2 per_cell = 1.0 / max(abs(dir), vec2(1e-6));
	vec2 next = vec2(way.x > 0.0 ? at.x + 1.0 - from.x : from.x - at.x,
			way.y > 0.0 ? at.y + 1.0 - from.y : from.y - at.y) * per_cell;
	// Out of the wall this texel stands in, if any. Only a wall's
	// thickness: deeper solid (a prop against a wall) stays dark.
	bool inside = true;
	float t = 0.0;
	while (t < len && at != goal) {
		if (occupied(at) > 0.5) {
			if (!inside || t > MAX_WALL_CELLS) {
				return 0.0;
			}
		} else {
			inside = false;
		}
		if (next.x < next.y) {
			t = next.x;
			next.x += per_cell.x;
			at.x += way.x;
		} else {
			t = next.y;
			next.y += per_cell.y;
			at.y += way.y;
		}
	}
	return 1.0;
}

// How much of a cell is in sight, not just whether its middle is, so the
// edge of what is seen runs straight across the cells instead of in steps:
// eight points spread over the cell, no two in one row or column.
float seen_share(vec2 cell, vec2 to) {
	vec2 corner = floor(cell);
	float sum = 0.0;
	for (int i = 0; i < 8; i++) {
		sum += sees(corner + (vec2(float(i), float((i * 3 + 1) % 8)) + 0.5) / 8.0, to);
	}
	return sum / 8.0;
}

void fragment() {
	vec2 cell = UV * grid_size;
	float lit = 0.0;
	for (int i = 0; i < member_count; i++) {
		float d = distance(cell, members[i]);
		if (d > (in_pit[i] > 0.5 ? mouth : radius)) {
			continue;
		}
		float falloff = 1.0 - smoothstep(radius * (1.0 - softness), radius, d);
		if (falloff <= lit) {
			continue;
		}
		lit = max(lit, falloff * seen_share(cell, members[i]));
	}
	COLOR = vec4(lit, lit, lit, 1.0);
}
