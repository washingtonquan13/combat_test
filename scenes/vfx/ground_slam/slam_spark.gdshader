shader_type spatial;
// Sparks and the short spikes of pressure at the blow: streaks laid along
// their own flight, worked out from `age`.
// INSTANCE_CUSTOM: angle (turns), and three random numbers.
render_mode skip_vertex_transform, unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 colour = vec3(1.0, 0.6, 0.35);
uniform float energy = 4.0;
uniform float age = 0.0;
uniform vec2 life = vec2(0.1, 0.3);
uniform vec2 speed = vec2(4.0, 10.0);
uniform vec2 out_from = vec2(0.1, 0.5);
// Lean from flat (0) to straight up (1).
uniform vec2 lean = vec2(0.1, 0.8);
// Width, length in metres.
uniform vec2 size = vec2(0.02, 0.4);
uniform float gravity = 6.0;

varying float t;

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	float when = c.z * 0.06;
	float lasts = mix(life.x, life.y, c.y);
	float mine = age - when;
	t = clamp(mine / lasts, 0.0, 1.0);
	float a = c.x * TAU;
	float l = mix(lean.x, lean.y, c.w) * PI * 0.5;
	vec3 along = vec3(cos(a) * cos(l), sin(l), sin(a) * cos(l));
	vec3 velocity = along * mix(speed.x, speed.y, c.w) + vec3(0.0, -gravity * mine, 0.0);
	vec3 at = vec3(cos(a), 0.0, sin(a)) * mix(out_from.x, out_from.y, c.z) + along * mix(speed.x, speed.y, c.w) * mine;
	at.y += 0.05 - 0.5 * gravity * mine * mine;
	vec3 centre = (VIEW_MATRIX * MODEL_MATRIX * vec4(at, 1.0)).xyz;
	vec3 dir = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(velocity, 0.0)).xyz);
	vec3 wide = normalize(cross(dir, centre));
	float grown = smoothstep(0.0, 0.25, t) * mix(0.6, 1.3, c.y);
	VERTEX = centre + wide * VERTEX.x * size.x + dir * VERTEX.y * size.y * grown;
	if (mine < 0.0 || t >= 1.0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float shape = pow(max(1.0 - abs(p.x), 0.0), 1.5) * pow(max(1.0 - abs(p.y), 0.0), 1.2);
	ALBEDO = colour * energy * shape * (1.0 - t);
}
