// The one large field that lays out a burning ground (fire_ground.gd):
// where it burns hot, where it is only char, where it has burnt out to
// ash. The film's char, ash and glow, the low flame layer and where the
// flame ribbons stand all read it, so they agree; fire_ground.gd has the
// same function (_field) to cluster the ribbons. In world metres, so
// cells and merged patches join without seams. The hash is integer
// arithmetic that GDScript reproduces exactly.

float fg_hash(ivec2 c) {
	uint h = uint(c.x) * 374761393u + uint(c.y) * 668265263u;
	h = (h ^ (h >> 13u)) * 1274126177u;
	h = h ^ (h >> 16u);
	return float(h & 0xFFFFFFu) / 16777216.0;
}

float fg_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	ivec2 c = ivec2(i);
	return mix(mix(fg_hash(c), fg_hash(c + ivec2(1, 0)), f.x),
			mix(fg_hash(c + ivec2(0, 1)), fg_hash(c + ivec2(1, 1)), f.x), f.y);
}

// 0..1, about 0.5 on average: high burns hot, low has burnt out.
float burn_field(vec2 m) {
	return fg_noise(m / 2.6) * 0.65 + fg_noise(m / 1.1 + vec2(31.7, 12.9)) * 0.35;
}

// The field's three zones, as fire_ground.gd's HOT and BURNT_OUT have them.
float burn_hot(float f) {
	return smoothstep(0.52, 0.68, f);
}

float burnt_out(float f) {
	return 1.0 - smoothstep(0.28, 0.4, f);
}

// How far the burn's outline sits off the cells' true edge here, in
// metres, out (+) or in (-), up to `reach` either way and zero on
// average, so the burn looks as big as the cells are. The film and the
// low fire both cut their edge on it, so their outlines agree.
float fg_outline(vec2 m, float reach) {
	float n = (fg_noise(m * 1.7) - 0.5) * 0.65 + (fg_noise(m * 4.3 + vec2(7.1, 2.9)) - 0.5) * 0.35;
	return n * 2.0 * reach;
}
