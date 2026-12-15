shader_type spatial;
// The low fire of fire_ground.gd: flame and glow lying on the ground over
// the whole burning patch, one continuous sheet with no pieces per cell,
// so it carpets the ground between the ribbons and keeps full cover
// however big the fire grows (only the ribbons thin). Projected as the
// summon seal is: the mesh is a box over the patch, and each pixel reads
// the depth buffer for the ground behind it, so it lies on slopes and
// steps and fades out `reach` above or below the cells' floor. Not on
// steep faces (a leg standing in it, a wall), where it would smear.
// Where it burns follows the cells: each cell's catch and die times
// (cell_state, fire_ground.gd) are blended between neighbours, so it
// spreads and goes out cell by cell, softly. How hot it burns follows the
// burn field (fire_ground_field.gdshaderinc), as the glow and ribbons do,
// but all of it burns: the cool ground at cool_strength;
// the flames themselves are world-space noise scrolling on the shared
// clock. Its edge breaks either way about the cells' true outline
// (fg_outline), as the film's does, and it is a little weaker there.
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_front, shadows_disabled, fog_disabled;

#include "res://systems/surface_system/vfx_layers.gdshaderinc"
#include "res://systems/surface_system/fire_wall_presence.gdshaderinc"
#include "res://systems/surface_system/fire_ground_field.gdshaderinc"

// Per cell, one texel: r lit at, g died at (on the clock), b floor y,
// a metres in from the edge (-1: no cell). cell_origin is texel 0's key.
uniform sampler2D cell_state : filter_nearest, repeat_disable;
uniform ivec2 cell_origin = ivec2(0);
uniform float cell_metres = 0.25;
uniform sampler2D caustic_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D smoke_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float brightness = 0.9;
// Metres in from the edge the low fire takes to reach full strength, and
// the strength it starts at on the edge.
uniform float edge_metres = 0.9;
uniform float edge_strength = 0.55;
uniform float reach = 0.45;
// How strongly the coolest burning ground still burns, against the
// field's hot ground at 1: every live cell shows flame.
uniform float cool_strength = 0.6;
// How far the outline wanders either side of the cells' edge, in metres
// (fg_outline).
uniform float outline_reach = 0.08;
// Fine bites out of and past that outline, either way (m).
uniform float edge_bites = 0.05;

struct Cells {
	float presence;
	float y;
	float depth;
	// Metres inside the cells' outline, -0.125..0.125 (a half cell either
	// side of it); past that it holds.
	float inside;
};

// The four cells round point p (in cells), blended by distance.
Cells cells_at(vec2 p, float catch_jitter) {
	vec2 q = p - 0.5;
	vec2 base = floor(q);
	vec2 f = q - base;
	ivec2 size = textureSize(cell_state, 0);
	Cells c = Cells(0.0, 0.0, 0.0, 0.0);
	float cover = 0.0;
	for (int i = 0; i < 4; i++) {
		ivec2 o = ivec2(i & 1, i >> 1);
		ivec2 t = ivec2(base) + o - cell_origin;
		float w = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
		if (t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y) {
			continue;
		}
		vec4 s = texelFetch(cell_state, t, 0);
		if (s.a < 0.0) {
			continue;
		}
		c.presence += fire_wall_presence(vec2(s.r + catch_jitter, s.g)) * w;
		c.depth += s.a * w;
		c.y += s.b * w;
		cover += w;
	}
	// Averaged over the cells there are, so nothing fades toward the edge;
	// the edge itself is where the cover crosses a half, which is the
	// cells' true outline (cover runs 0.5 to 1 from it to the edge cell's
	// middle, a half cell in).
	float k = 1.0 / max(cover, 1e-4);
	c.presence *= k * step(1e-4, cover);
	c.depth *= k;
	c.y *= k;
	c.inside = (cover - 0.5) * cell_metres;
	return c;
}

void fragment() {
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_tex, SCREEN_UV).r, 1.0);
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz / view.w, 1.0)).xyz;
	vec2 w = world.xz;
	float fine = texture(caustic_noise, w * 0.37 + 0.21).r;
	Cells c = cells_at(w / cell_metres, (fine - 0.5) * 0.3);
	float on = (1.0 - smoothstep(reach * 0.6, reach, abs(world.y - c.y)));
	on *= smoothstep(0.55, 0.75, abs(normalize(cross(dFdx(world), dFdy(world))).y));
	// The edge breaks both ways about the cells' outline, so the fire looks
	// as big as it is.
	// Finer bites on top, so it is no single contour.
	float bites = (fg_noise(w * 11.0 + vec2(3.7, 9.1)) - 0.5) * 2.0 * edge_bites;
	float shown = smoothstep(-0.02, 0.02, c.inside + fg_outline(w, outline_reach) + bites);
	float inner = mix(edge_strength, 1.0, smoothstep(0.0, edge_metres, c.depth));
	// Every live cell burns; the field only sets how strongly.
	float f = burn_field(w);
	float hot = burn_hot(f);
	float strength = mix(cool_strength, 1.0, hot) * inner;
	// Catching and going out it is in pieces: each spot burns once the
	// cells' presence passes its own threshold, so it starts as separate
	// small fires that join, and dies back into separate small fires that
	// go out at different times. Fully alight, all of it burns.
	float split_at = texture(smoke_noise, w * 0.7 + vec2(0.37, 0.71)).r * 0.85;
	float lit = smoothstep(split_at - 0.06, split_at + 0.06, c.presence) * shown * on;
	// Flames lying flat: two cloudy noises scrolling different ways,
	// multiplied, so clumps form and break up with dark gaps between (no
	// cell-edge lines: those read as cracks); a slow one swells them.
	float t = clock;
	float a = texture(smoke_noise, w * 0.43 + vec2(0.05 * t, -0.23 * t)).r;
	float b = texture(smoke_noise, w * 0.91 + vec2(-0.17 * t, -0.11 * t) + 0.5).r;
	float swell = texture(smoke_noise, w * 0.17 + vec2(0.02 * t, 0.04 * t) + 0.25).r;
	float lick = a * b * 2.0 + (swell - 0.5) * 0.4;
	// The threshold drops on cool ground, so its flames are smaller and
	// calmer but as many: cut at the hot ground's threshold, the cool
	// ground's lower strength left it with none.
	float flame = smoothstep(mix(0.38, 0.5, hot), 1.05, lick + hot * 0.15) * strength * lit;
	// A dim bed of heat under it everywhere, so no burning ground is black.
	float bed = (0.05 + 0.05 * swell) * strength * lit;
	// Kept to the ramp's orange and amber: lying flat it is never as hot
	// as the tongues, and summed under them white would blow out.
	ALBEDO = vfx_fire_ramp(flame * 0.7 + bed) * (flame + bed) * brightness;
	ALPHA = 1.0;
}
