shader_type spatial;
// The blow's blur: the picture smeared outward from where it landed, inside a
// swelling ball of air. Drawn under the slam's own cracks and dust, which are
// not in the screen picture it smears.
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_front, shadows_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
// Smear length at the ball's edge as a part of the way from the middle.
uniform float strength = 0.0;

varying flat vec3 middle;
varying flat float ball;

void vertex() {
	middle = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	ball = length(MODEL_MATRIX[0].xyz);
}

void fragment() {
	vec3 ray = normalize(VERTEX);
	float near = length(cross(ray, middle)) / ball;
	float m = 1.0 - smoothstep(0.45, 1.0, near);
	vec4 clip = PROJECTION_MATRIX * vec4(middle, 1.0);
	vec2 at = clip.xy / clip.w * 0.5 + 0.5;
	vec2 way = (SCREEN_UV - at) * strength * m;
	float grain = fract(sin(dot(FRAGCOORD.xy, vec2(12.99, 78.23))) * 43758.5);
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 8; i++) {
		sum += textureLod(screen_tex, SCREEN_UV - way * ((float(i) + grain) / 8.0), 0.0).rgb;
	}
	ALBEDO = sum / 8.0;
	ALPHA = smoothstep(0.0, 0.12, m) * step(0.0005, strength);
}
