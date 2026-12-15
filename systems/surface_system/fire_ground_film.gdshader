shader_type canvas_item;
render_mode unshaded, blend_disabled;

// The ground of fire_ground.gd: the ground that is there, burnt. A Decal
// can't multiply, but it mixes its albedo over the ground by its alpha,
// so a near-black albedo at alpha a leaves the ground's own colour times
// (1 - a): kept well under opaque, the path's stones and dirt still read
// through, only darker. No normal map, so the terrain keeps its relief
// (fire_ground.gd shows none). The char is patchy at two scales, both in
// world metres, so neighbouring cells join without seams: big patches
// from fbm, small breakup from char_tile.png. Grey ash sits in patches of
// its own. The outline breaks both ways about the cells' true edge, so
// the burn looks as big as it is (fg_outline, shared with the low fire).
// The glow is short ember edges all through the char, brightest in
// clusters: the clusters are the hot ground of the burn field
// (fire_ground_field.gdshaderinc), which also lays ash where it has
// burnt out. heat_variant nudges the clusters, and fire_ground.gd fades
// between three pictures so the heat drifts. There is no single outline:
// tongues, licks, flecks and specks break it either way about the cells'
// edge. Catching, a broken bright front runs out in fingers with char
// behind it. Going out, the embers die in place one by one; the char
// keeps its outline and fades evenly into the ground (fire_ground.gd's
// mask, a), so it reads as scorch, not a drying puddle.

#include "res://systems/surface_system/film_common.gdshaderinc"
#include "res://systems/surface_system/fire_ground_field.gdshaderinc"

// char_tile.png: r small-scale burn, g ash, b ember edges
// (tools/vfx/make_char_texture.py).
uniform sampler2D char_tile : filter_linear_mipmap, repeat_enable;
// Metres one tile covers.
uniform float tile_m = 3.0;
uniform vec3 char_color : source_color = vec3(0.02, 0.016, 0.014);
// The lighter, browner burn toward the edge, and how dark it gets
// against the char.
uniform vec3 singe_color : source_color = vec3(0.07, 0.055, 0.045);
uniform float singe_alpha : hint_range(0.0, 1.0) = 0.75;
uniform vec3 ash_color : source_color = vec3(0.14, 0.13, 0.12);
// Darkest the char gets: how little of the ground still shows, kept
// below 1 so the ground's own detail survives.
uniform float alpha_max : hint_range(0.0, 1.0) = 0.93;
// How much of the char the big patches take back, at their lightest.
uniform float patchiness : hint_range(0.0, 1.0) = 0.15;
// How far the outline wanders either side of the cells' edge, in metres
// (fg_outline, as the low fire's).
uniform float outline_reach = 0.08;
// Tongues licking out and bays biting in across the edge: how far
// either way (m) and how many per metre along it.
uniform float tongue_reach = 0.14;
uniform float tongue_width = 7.0;
// Finer licks on the tongues: how far either way (m).
uniform float lick_reach = 0.05;
// Over how far the soot thins out into flecks, at most (m).
uniform float soot_reach = 0.08;
// Burnt specks scattered just outside the edge: how far out (m), and
// how many (share of the ground right at the edge).
uniform float speck_reach = 0.3;
uniform float speck_share : hint_range(0.0, 1.0) = 0.25;
// How far ahead fingers creep while the cells catch (m).
uniform float finger_reach = 0.18;
// The burning front while it catches: how wide (m) and how bright.
uniform float front_width = 0.04;
uniform float front_heat = 1.6;
// Glow colours, cool to hot; linear, scaled by the decal's emission_energy.
uniform vec3 rim_color : source_color = vec3(0.5, 0.03, 0.0);
uniform vec3 ember_color : source_color = vec3(1.0, 0.2, 0.02);
uniform vec3 hot_color : source_color = vec3(1.0, 0.5, 0.12);
// 0, 1 or 2: which clusters burn in this picture.
uniform float heat_variant = 0.0;
// How fine the drift inside the clusters is (per metre), and how much of
// the char glows (0.4 = the field's hot ground, burn_hot()).
uniform float cluster_scale = 0.9;
uniform float cluster_share : hint_range(0.0, 1.0) = 0.4;
// How strong the heat is on the edge, against a few cells in.
uniform float edge_heat = 0.5;
// How strongly the char between the clusters still glows, against the
// clusters at 1: every live cell glows.
uniform float cool_heat : hint_range(0.0, 1.0) = 0.55;

// fire_ground.gd's mask (its _mask_texel): r how far the cell has
// caught, g how fresh its catching is (1 while it catches, the burning
// front), b how much it still glows, a how far its scorch has faded.
vec4 cell_state(vec2 uv) {
	return texture(cell_mask, uv);
}

// Value noise -1..1, spread out so it mostly reaches its ends: value
// noise alone rarely strays far from its middle. Symmetric, so still
// zero on average.
float stretched(float n) {
	return clamp((n - 0.5) * 4.0, -1.0, 1.0);
}

// Signed metres from the burn's edge here, out (-) or in (+), before the
// flecks: the cells' true edge (field() is 0.5 there and climbs 2 per
// metre), pushed either way by the broad wobble (fg_outline), small
// tongues licking out and bays biting in across the edge, and, while the
// cells still catch, fingers creeping ahead. All zero on average, so the
// burn sits on the cells' edge.
float edge_x(vec2 uv, float fresh) {
	vec2 m = meters(uv);
	float f = field(uv);
	vec2 e = 1.0 / mask_cells;
	vec2 grad = vec2(field(uv + vec2(e.x, 0.0)) - field(uv - vec2(e.x, 0.0)), field(uv + vec2(0.0, e.y)) - field(uv - vec2(0.0, e.y)));
	vec2 out_dir = -grad / max(length(grad), 1e-4);
	vec2 along = vec2(-out_dir.y, out_dir.x);
	// Streaks across the edge: narrow along it, long across it.
	float tongue = stretched(noise(vec2(dot(m, along) * tongue_width, dot(m, out_dir) * 1.4) + 5.3));
	float lick = stretched(noise(vec2(dot(m, along) * tongue_width * 3.1, dot(m, out_dir) * 3.0) + 1.7));
	float fingers = (fbm(m * 4.1 + 2.7) - 0.5) * fresh;
	return (f - 0.5) * 0.5 + fg_outline(m, outline_reach) + tongue * tongue_reach + lick * lick_reach + fingers * finger_reach * 2.0;
}

// 0..1 burnt here: no single outline. The soot thins over a distance
// that itself varies along the edge, and breaks into flecks as it does
// (fleck noise against the density), so it ends in specks just outside
// and pocks just inside, the same either way, on the edge on average.
// Darker or lighter in the big patches and where it burns hot.
float char_amount(vec2 uv, float fresh) {
	vec2 m = meters(uv);
	float x = edge_x(uv, fresh);
	float soft = mix(0.01, soot_reach, smoothstep(0.2, 0.8, noise(m * 1.9 + 8.1)));
	float density = smoothstep(-soft, soft, x);
	float fleck = noise(m * 13.0) * 0.6 + noise(m * 31.0 + 3.3) * 0.4;
	float burnt = smoothstep(fleck - 0.07, fleck + 0.07, density) * mix(0.6, 1.0, density);
	// Isolated specks out past the edge, thinning with distance.
	float near = 1.0 - smoothstep(0.0, speck_reach, -x);
	float speck = smoothstep(1.0 - speck_share * near, 1.0 - speck_share * near + 0.05, noise(m * 24.0 + 6.1));
	burnt = max(burnt, speck * near * 0.8);
	float f = burn_field(m);
	float large = fbm(m * 0.8 + 3.1);
	float small = texture(char_tile, m / tile_m).r;
	float body_amount = 1.0 - patchiness * (1.0 - smoothstep(0.3, 0.7, large));
	// Where it burns hot the char is solid.
	body_amount = max(body_amount, burn_hot(f));
	return burnt * body_amount * mix(0.75, 1.0, small);
}

// How far into the patch, 0 on its edge to 1 a few cells in: the
// cells' cover averaged wide.
float wide_cover(vec2 uv) {
	vec2 e = 2.0 / mask_cells;
	float sum = texture(cell_mask, uv).r;
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.785398;
		sum += texture(cell_mask, uv + vec2(cos(a), sin(a)) * e).r;
	}
	return sum / 9.0;
}

vec4 film_albedo(vec2 uv, float h) {
	vec2 m = meters(uv);
	// Black char, unevenly thinner toward the edge, with grainy contrast
	// at small scale and ash in flecks: a smooth, even darkening of the
	// ground is what reads as a wet stain, so none of it is smooth.
	float wide = wide_cover(uv) + (fbm(m * 2.3 + 1.1) - 0.5) * 0.7;
	float core = smoothstep(0.2, 0.6, wide) * mix(0.75, 1.0, smoothstep(0.3, 0.7, fbm(m * 1.1 + 6.4)));
	float grain = texture(char_tile, m / (tile_m * 0.31) + vec2(0.5, 0.2)).r;
	// Ash: its own blobs broken into flecks, and most where the field has
	// burnt out.
	float blobs = texture(char_tile, m / tile_m + vec2(0.37, 0.61)).g * smoothstep(0.35, 0.65, noise(m * 19.0 + 4.4));
	float ash = max(blobs, burnt_out(burn_field(m)) * smoothstep(0.3, 0.7, texture(char_tile, m / tile_m + vec2(0.11, 0.53)).r)) * smoothstep(0.35, 0.7, h) * 0.6;
	vec3 color = mix(mix(singe_color, char_color, core), ash_color, ash);
	float alpha = smoothstep(0.05, 0.7, h) * alpha_max * mix(singe_alpha, 1.0, core) * mix(0.82, 1.0, grain);
	alpha = max(alpha, ash * smoothstep(0.35, 0.7, h));
	return vec4(color, alpha);
}

vec3 film_emission(vec2 uv, float h, vec4 state) {
	vec2 m = meters(uv);
	float on = smoothstep(0.3, 0.6, h);
	float depth = wide_cover(uv) + (fbm(m * 1.3 + 4.0) - 0.5) * 0.25;
	float inside = mix(edge_heat, 1.0, smoothstep(0.45, 0.95, depth));
	// The clusters are the field's hot ground; each picture nudges them a
	// little, so the heat drifts about inside them between pictures.
	vec2 shift = vec2(13.7, 5.3) * heat_variant;
	float lump = burn_field(m) + (noise(m * cluster_scale * 3.0 + shift) - 0.5) * 0.16;
	float cut = 1.0 - cluster_share;
	float cluster = burn_hot(lump + cut - 0.6);
	vec3 tile = texture(char_tile, m / tile_m).rgb;
	float edges = tile.b;
	// Finer bits of edge between the plates' edges, for the clusters' middles.
	float specks = texture(char_tile, m / (tile_m * 0.37) + vec2(0.21, 0.73)).b;
	float heat = mix(cool_heat, 1.0, cluster) * inside;
	float glow = (edges + specks * 0.5) * heat + heat * 0.03;
	vec3 color = mix(rim_color, ember_color, smoothstep(0.1, 0.5, heat));
	color = mix(color, hot_color, smoothstep(0.5, 1.0, edges * heat));
	// Going out, each ember goes out in place at its own moment (die_at),
	// not from the edge in: the char keeps its shape and only the glow
	// in it dies.
	float die_at = noise(m * 6.0 + 1.9) * 0.7 + noise(m * 17.0) * 0.3;
	float left = state.b;
	glow *= smoothstep(1.0 - left - 0.08, 1.0 - left + 0.08, die_at) * smoothstep(0.0, 0.25, left);
	// Catching: a thin bright front just inside where the char ends, while
	// the cells there still catch, and the char behind it hot for a moment.
	float x = edge_x(uv, state.g);
	// Broken into runs, so it is no one glowing contour.
	float runs = smoothstep(0.35, 0.6, noise(m * 3.3 + 7.7));
	float front = state.g * (1.0 - smoothstep(0.0, front_width, x)) * smoothstep(-0.01, 0.0, x) * runs;
	float behind = state.g * on * (1.0 - smoothstep(0.0, 0.3, x)) * smoothstep(0.3, 0.7, noise(m * 7.0 + 2.2));
	vec3 burning = hot_color * front * front_heat + ember_color * behind * 0.5;
	return color * glow * on + burning;
}

// How far the scorch here has faded: the cells' fade averaged over the
// burnt cells round about, so ground that went out at different times
// meets in a blend, not along a cell line.
float scorch_fade(vec2 uv) {
	vec2 e = 1.5 / mask_cells;
	vec4 c = texture(cell_mask, uv);
	vec2 sum = vec2(c.a * c.r, c.r);
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.785398 + 0.3;
		vec4 n = texture(cell_mask, uv + vec2(cos(a), sin(a)) * e);
		sum += vec2(n.a * n.r, n.r);
	}
	return sum.y > 0.001 ? sum.x / sum.y : c.a;
}

void fragment() {
	vec4 state = cell_state(UV);
	float h = char_amount(UV, state.g);
	if (film_pass == 0) {
		COLOR = film_albedo(UV, h);
		// The scorch fades evenly into the ground, its outline unchanged.
		COLOR.a *= 1.0 - scorch_fade(UV);
	} else if (film_pass == 2) {
		COLOR = vec4(film_emission(UV, h, state), 1.0);
	} else {
		// The decal shows no normal map (fire_ground.gd), so the ground's
		// own relief stays; this picture is drawn but never used.
		COLOR = vec4(0.5, 0.5, 1.0, 1.0);
	}
}
