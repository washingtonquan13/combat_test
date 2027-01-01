// Light by way of the lids. Needs eye_past_lids.gdshaderinc.
uniform sampler2D around : hint_default_white, filter_linear, repeat_disable; // eye_around.gdshader
uniform vec3 skin = vec3(0.45, 0.23, 0.16); // the colour of the lids, which throw light back
uniform int tiles = 8;

// The light from all round that gets to a point `open` of the way, with what the skin throws back and forth.
vec3 with_skin(float open) {
	return open / (1.0 - skin * (1.0 - open));
}

// What the skin throws onto a point of a lamp that stands there. A patch of skin in the way faces the point, so it is lit by what
// shines from the point's side.
vec3 off_skin(vec3 point, vec3 lamp) {
	vec3 n = normalize(point);
	vec3 a;
	vec3 b;
	round_frame(n, a, b);
	vec2 uv = round_to_map(n);
	float sum = 0.0;
	for (int i = 0; i < tiles; i++) {
		for (int k = 0; k < 2; k++) {
			vec2 free = free_between(uv, i * 2 + k);
			float turn = (float(i * 2 + k) + 0.5) / 16.0 * TAU;
			vec3 way = a * cos(turn) + b * sin(turn);
			vec2 share = sin(free) * sin(free);
			float middle = 0.5 * (free.y + 0.5 * PI);
			sum += max(-dot(way * cos(0.5 * free.x) + n * sin(0.5 * free.x), lamp), 0.0) * share.x;
			sum += max(-dot(way * cos(middle) + n * sin(middle), lamp), 0.0) * (1.0 - share.y);
		}
	}
	return skin * sum / 16.0 / (1.0 - skin * (1.0 - textureLod(around, uv, 0.0).a));
}
