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

float sees(vec2 from, vec2 to) {
	vec2 delta = to - from;
	float len = length(delta);
	if (len < 0.5) {
		return 1.0;
	}
	vec2 dir = delta / len;
	float t = 0.0;
	// Out of the wall this texel stands in, if any. Only a wall's
	// thickness: deeper solid (a prop against a wall) stays dark.
	while (t < len && occupied(from + dir * t) > 0.5) {
		t += 0.5;
		if (t > MAX_WALL_CELLS) {
			return 0.0;
		}
	}
	for (; t < len; t += 0.5) {
		if (occupied(from + dir * t) > 0.5) {
			return 0.0;
		}
	}
	return 1.0;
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
		lit = max(lit, falloff * sees(cell, members[i]));
	}
	COLOR = vec4(lit, lit, lit, 1.0);
}
