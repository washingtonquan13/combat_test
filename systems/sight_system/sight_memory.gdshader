shader_type canvas_item;
// What the party has seen, and how lit each cell looks, eased over time.
// Two viewports take turns: each draws this from the other's last frame
// (`previous`) and this frame's sight.
//   r: lit, moving toward sight by `step_amount` a frame (the reveal fade)
//   b: seen ever, 1 once a cell has been at least half lit; never goes back
//   g: seen as drawn, moving toward b by the same step
// `fresh` starts from `seed` instead of `previous`: the first draw, when
// the other viewport holds only its clear colour, and restoring a saved
// memory, which comes back already faded in.
render_mode unshaded, blend_disabled;

uniform sampler2D previous : filter_nearest, repeat_disable;
uniform sampler2D sight : filter_nearest, repeat_disable;
uniform sampler2D seed : filter_nearest, repeat_disable;
uniform bool fresh = true;
// Off until sight has drawn once: before that its viewport holds only the
// clear colour, which would read as half lit.
uniform bool sight_ready = false;
uniform float step_amount = 0.05;

void fragment() {
	vec3 last;
	if (fresh) {
		float saved = step(0.5, texture(seed, UV).r);
		last = vec3(0.0, saved, saved);
	} else {
		last = texture(previous, UV).rgb;
	}
	float now = sight_ready ? texture(sight, UV).r : 0.0;
	float ever = max(last.b, step(0.5, now));
	float lit = last.r + clamp(now - last.r, -step_amount, step_amount);
	float shown = last.g + clamp(ever - last.g, -step_amount, step_amount);
	COLOR = vec4(lit, shown, ever, 1.0);
}
