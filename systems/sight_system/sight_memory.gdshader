shader_type canvas_item;
// Adds this frame's sight onto a viewport that is never cleared, so every
// cell the party has ever seen stays marked. A cell counts as seen once it
// is at least half lit; the add saturates at 1, so seen stays seen.
render_mode unshaded, blend_add;

uniform sampler2D sight : filter_nearest, repeat_disable;
// Off until sight has drawn once: the viewport's first draw (the one that
// clears it) would otherwise add a sight texture that holds nothing yet.
uniform bool armed = false;

void fragment() {
	float seen = armed ? step(0.5, texture(sight, UV).r) : 0.0;
	COLOR = vec4(seen, seen, seen, 1.0);
}
