shader_type spatial;
// A Wall of Fire ember: a soft hot streak. The particle system stretches the quad
// along its velocity (scale over velocity); here it is drawn as a soft
// capsule that flickers, each ember on its own beat.
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float gain = 10.0;

varying float beat_seed;

void vertex() {
	beat_seed = fract(float(INSTANCE_ID) * 0.6180339);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	// Capsule: round ends, so short ones read as sparks, long ones as streaks.
	float d = length(vec2(p.x, max(abs(p.y) - 0.4, 0.0) / 0.6));
	float glow = pow(clamp(1.0 - d, 0.0, 1.0), 1.6);
	float beat = 0.6 + 0.4 * sin(TIME * (8.0 + 10.0 * beat_seed) + beat_seed * 40.0);
	ALBEDO = COLOR.rgb * COLOR.a * glow * beat * gain;
	ALPHA = 1.0;
}
