shader_type canvas_item;
render_mode unshaded, blend_disabled;

// Standing water for decal_surface.gd (Water, Electrified Water) - the one
// wet-ground look: the water spells (Water Orb, the Hydrosphere's pulse
// and puddle) leave real Water and draw no wet ground of their own, so
// this is what their ground looks like too. It is the Hydrosphere's old
// left-behind puddle (hc_puddle.gdshader at pool 1, the standing water
// after the globe's collapse) moved onto the decal:
//   shape:  the cells' outline as a Euclidean distance in meters
//           (decal_surface.gd's distance_field), pushed in and out by
//           blotchy noise scaled to the patch, as the old puddle's
//           d / radius + (blot - 0.5) * 0.7, with its soft edge over the
//           outer quarter of the radius - round and organic at any size,
//           no cell squares and no straight runs. Splatter dots past it.
//   albedo: the old pool's dark blue-black at 0.8 over the floor (the
//           decal's albedo_mix 1), so the stone shows through, darkened
//           and cooled. Its alpha masks the normal and ORM.
//   orm:    roughness 0.3 like the old pool, so the floor's own
//           specular blurs the sky over it; the sheen reads coverage back
//           from it (wet_roughness = dry, water_roughness = water).
//   normal: near flat, a slow faint swell and the old pool's drip rings
//           (7-ring profile, 0.45 m wide), looped; the sheen shows them.
//   emission: optional glow (Electrified Water).
// Spread and recede come from the cell mask (film_common).

#include "res://systems/surface_system/film_common.gdshaderinc"

// Meters from the cells' outline (+ inside), and the most meters in.
uniform sampler2D edge_sdf : filter_linear, repeat_disable;
uniform float patch_radius_m = 1.0;
// The pool's colour and how much of the floor it replaces.
uniform vec3 water_color : source_color = vec3(0.015, 0.03, 0.04);
uniform float water_alpha : hint_range(0.0, 1.0) = 0.62;
// Cloudy mottling across the pool's body, as the old puddle's blotchy
// film: its opacity swings this much either way with broad noise.
uniform float mottle : hint_range(0.0, 0.5) = 0.15;
// The outline's lumps: (blot - 0.5) * lump of the radius, as the old
// puddle's 0.7; out past the cells no further than lump_out_m (the mask's
// pad is 0.5 m).
uniform float lump = 0.45;
uniform float lump_out_m = 0.45;
// Blotches per meter on a small pool; a big one mixes in broader ones.
uniform float blot_scale = 1.3;
uniform float broad_scale = 0.45;
// The soft edge, as a share of the radius (the old puddle's 0.25), and
// its least and most width in meters.
uniform float feather = 0.25;
uniform float feather_min_m = 0.12;
uniform float feather_max_m = 0.8;
// Splatter dots: per-meter grid, share of its cells holding one, radius
// range in meters, and how far out they land (share of the radius,
// capped in meters) - the old puddle's 7, 0.18, 0.018..0.03, 0.4.
uniform float splatter_per_m = 7.0;
uniform float splatter : hint_range(0.0, 1.0) = 0.18;
uniform float splatter_r_min = 0.018;
uniform float splatter_r_max = 0.03;
uniform float splatter_reach = 0.4;
uniform float splatter_reach_max_m = 0.45;
uniform float water_roughness : hint_range(0.0, 1.0) = 0.3;
// The ORM's roughness where there is no water: never seen on the floor
// (the albedo's alpha masks it), only how the sheen tells dry from wet.
uniform float wet_roughness : hint_range(0.0, 1.0) = 0.7;
uniform float water_metallic : hint_range(0.0, 1.0) = 0.0;
// Drip rings: share of the drip_cell_m squares holding a drip, which
// lands twice round the loop, its ring growing to drip_radius_m as it
// fades (the old puddle's 0.45 m, 5 cm wide).
// 0 by default: rings with nothing dripping read as phantom splashes (12-20).
uniform float drips : hint_range(0.0, 1.0) = 0.0;
uniform float drip_cell_m = 1.1;
uniform float drip_radius_m = 0.45;
uniform float drip_strength = 1.0;
uniform vec3 glow_color : source_color = vec3(0.0);

// The cells' coverage (r) and recede (a), each the most within two cells:
// the outline wanders past the cells into the pad, where the mask is
// empty, so the spread and recede are read from the nearest cells.
vec2 near_cells(vec2 uv) {
	vec2 c = 1.0 / mask_cells;
	vec2 best = vec2(0.0);
	for (int y = -2; y <= 2; y++) {
		for (int x = -2; x <= 2; x++) {
			if (x * x + y * y > 5) {
				continue;
			}
			vec4 t = texture(cell_mask, uv + vec2(float(x), float(y)) * c);
			best = max(best, vec2(t.r, t.a));
		}
	}
	return best;
}

float radius_m() {
	return max(patch_radius_m, 0.3);
}

// Meters in from the lumpy outline (+ inside).
float inside_m(vec2 uv) {
	vec2 m = meters(uv);
	float r = radius_m();
	float blot = fbm(m * blot_scale + 7.0) / 0.9375;
	float broad = fbm(m * broad_scale + 23.0) / 0.9375;
	float n = mix(blot, broad * 0.6 + blot * 0.4, smoothstep(1.8, 4.5, r));
	float push = (0.5 - n) * lump * r;
	// Outward, eased to lump_out_m so the lumps stay inside the pad.
	if (push > 0.0) {
		push = lump_out_m * tanh(push / lump_out_m);
	}
	return texture(edge_sdf, uv).r + push;
}

// The pool, 0..1: its soft edge over the outer quarter of the radius.
float pool(vec2 uv, float e) {
	float f = clamp(feather * radius_m(), feather_min_m, feather_max_m);
	return smoothstep(0.0, f, e);
}

// Splatter dots, 0..1, past the pool's edge.
float splat(vec2 uv, float e) {
	if (splatter <= 0.0) {
		return 0.0;
	}
	float r = radius_m();
	float out_m = min(splatter_reach * r, splatter_reach_max_m);
	float near = smoothstep(-out_m, min(0.1 * r, 0.1), e);
	if (near <= 0.0) {
		return 0.0;
	}
	vec2 m = meters(uv);
	vec2 cell = floor(m * splatter_per_m);
	if (hash(cell + 2.0) < 1.0 - splatter) {
		return 0.0;
	}
	vec2 centre = (cell + 0.5 + (vec2(hash(cell + 5.3), hash(cell + 8.9)) - 0.5) * 0.6) / splatter_per_m;
	float rad = mix(splatter_r_min, splatter_r_max, hash(cell + 3.1));
	return (1.0 - smoothstep(rad * 0.6, rad, distance(m, centre))) * near;
}

// Water coverage with the spread and recede: thin water goes first.
float water(vec2 uv) {
	float e = inside_m(uv);
	float w = max(pool(uv, e), splat(uv, e));
	vec2 near = near_cells(uv);
	float h = w * smoothstep(0.0, 1.0, near.x);
	float cut = near.y * 1.05;
	return h * smoothstep(cut, cut + 0.12, h) * (1.0 - smoothstep(0.9, 1.0, near.y));
}

// The surface's slope at world point m: a faint swell drifting round the
// loop, and the drip rings.
vec2 surface_slope(vec2 m) {
	float turn = loop_phase * 6.2831853;
	vec2 drift = vec2(cos(turn), sin(turn)) * ripple_drift;
	vec2 p = m * ripple_scale;
	float e = 0.02;
	vec2 g = vec2(0.0);
	if (ripple_strength > 0.0) {
		float h0x = fbm(p + vec2(e, 0.0) * ripple_scale + drift) - fbm(p - vec2(e, 0.0) * ripple_scale + drift);
		float h0y = fbm(p + vec2(0.0, e) * ripple_scale + drift) - fbm(p - vec2(0.0, e) * ripple_scale + drift);
		g += vec2(h0x, h0y) / (2.0 * e) * ripple_strength * 0.02;
	}
	if (drips > 0.0) {
		vec2 base = floor(m / drip_cell_m);
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec2 cell = base + vec2(float(x), float(y));
				if (hash(cell + 2.9) > drips) {
					continue;
				}
				// Two drips round the loop, each at its own spot.
				float tc = loop_phase * 2.0 - hash(cell + 4.7);
				float which = mod(floor(tc), 2.0);
				float aa = fract(tc);
				vec2 centre = (cell + 0.2 + 0.6 * vec2(hash(cell + 1.3 + which * 7.1), hash(cell + 8.1 + which * 3.7))) * drip_cell_m;
				vec2 v = m - centre;
				float dd = length(v);
				float x2 = (dd - aa * drip_radius_m) / 0.05;
				float amp = (1.0 - aa) * (1.0 - aa) * exp(-x2 * x2);
				g += normalize(v + vec2(1e-4)) * cos(x2 * 2.4) * amp * 0.35 * drip_strength;
			}
		}
	}
	return g;
}

void fragment() {
	vec2 uv = UV;
	float w = water(uv);
	if (film_pass == 0) {
		float cloud = fbm(meters(uv) * 0.8 + 41.0) / 0.9375;
		COLOR = vec4(water_color, clamp(w * water_alpha * (1.0 + mottle * (cloud * 2.0 - 1.0) * 2.0), 0.0, 1.0));
	} else if (film_pass == 2) {
		COLOR = vec4(glow_color * smoothstep(0.05, 0.5, w) * (0.6 + 0.4 * fbm(meters(uv) * 2.0)), 1.0);
	} else if (film_pass == 3) {
		// Mixed over the floor by the albedo's alpha; the water's
		// roughness is one value so the sheen can read coverage back.
		COLOR = vec4(1.0, mix(wet_roughness, water_roughness, w), water_metallic * w, 1.0);
	} else {
		vec2 g = surface_slope(meters(uv)) * w * bumpiness;
		vec3 n = normalize(vec3(-g.x, g.y, 1.0));
		COLOR = vec4(n * 0.5 + 0.5, 1.0);
	}
}
