shader_type spatial;
// Dust the slam throws, on cards that turn to the camera. The whole flight is
// worked out here from `age`, so nothing runs per card on the CPU. Lit: each
// puff has the normals of a billow, so sun, lamps and shade fall on it. It
// goes by being eaten from its thin parts, not by fading.
// INSTANCE_CUSTOM: angle (turns), and three random numbers.
render_mode skip_vertex_transform, depth_draw_never, cull_disabled, specular_disabled;

uniform sampler2D puff : filter_linear_mipmap, repeat_disable;
uniform sampler2D rock : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear, repeat_disable;
uniform sampler2D ground : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec3 ground_tint : source_color = vec3(1.0);
uniform vec3 dust_tint = vec3(1.0, 0.93, 0.82);
uniform float age = 0.0;
uniform float radius = 3.9;
uniform vec2 life = vec2(1.4, 2.2);
// Metres across, born and dying.
uniform vec2 size = vec2(0.8, 3.0);
// How far out it is born and ends, in radii.
uniform vec2 out_from = vec2(0.14, 0.9);
// Up speed, and gravity: 0 for smoke that slows and hangs, else thrown dirt.
uniform vec2 rise = vec2(0.2, 0.6);
uniform float gravity = 0.0;
uniform float opacity = 0.55;
uniform float softness = 0.5;

varying float gone;
varying float seed;
varying float strength;

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	float lasts = mix(life.x, life.y, c.y);
	float t = clamp(age / lasts, 0.0, 1.0);
	float a = c.x * TAU;
	float slow = 1.0 - exp(-t * 5.0);
	float far = radius * mix(out_from.x, out_from.y * mix(0.65, 1.1, c.z), gravity > 0.0 ? t : slow);
	float speed = mix(rise.x, rise.y, c.w);
	float high = gravity > 0.0 ? speed * age - 0.5 * gravity * age * age : speed * age;
	float across = mix(size.x, size.y, gravity > 0.0 ? t : pow(slow, 0.8)) * mix(0.75, 1.25, c.w);
	vec3 centre = (MODEL_MATRIX * vec4(cos(a) * far, high + across * 0.22, sin(a) * far, 1.0)).xyz;
	float turn = c.z * TAU + (c.w - 0.5) * age * 1.2;
	vec2 corner = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * VERTEX.xy * across;
	// A little flatter than round, as it hugs the ground.
	corner.y *= gravity > 0.0 ? 1.0 : 0.8;
	VERTEX = (VIEW_MATRIX * vec4(centre, 1.0)).xyz + vec3(corner, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	TANGENT = vec3(cos(turn), sin(turn), 0.0);
	BINORMAL = vec3(-sin(turn), cos(turn), 0.0);
	UV = (UV + vec2(mod(floor(c.z * 97.0), 2.0), mod(floor(c.w * 97.0), 2.0))) * 0.5;
	gone = t;
	seed = c.y;
	strength = smoothstep(0.0, 0.04, t) * step(0.0001, age) * step(t, 0.999);
}

void fragment() {
	vec4 p = texture(puff, UV);
	float grain = texture(rock, UV * 0.9 + seed * 7.0 + vec2(TIME * 0.02, 0.0)).w;
	float grain2 = texture(rock, UV * 2.3 - seed * 3.0).w;
	float d = p.a * (0.55 + 0.9 * (grain * 0.65 + grain2 * 0.35));
	float eaten = mix(0.02, 0.95, gone);
	d = smoothstep(eaten, eaten + 0.75, d) * (1.0 - smoothstep(0.5, 1.0, gone) * 0.6);
	float behind = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, behind, 1.0);
	float gap = VERTEX.z - v.z / v.w;
	ALBEDO = textureLod(ground, vec2(0.5), 20.0).rgb * ground_tint * dust_tint * (0.75 + 0.5 * p.b);
	ROUGHNESS = 1.0;
	vec2 n = p.xy * 2.0 - 1.0;
	NORMAL = normalize(TANGENT * n.x - BINORMAL * n.y + vec3(0.0, 0.0, 0.7));
	AO = mix(0.5, 1.0, p.b);
	ALPHA = d * opacity * strength * clamp(gap / softness, 0.0, 1.0);
}

void light() {
	// Light wraps round and comes through a cloud.
	float n = clamp(dot(NORMAL, LIGHT) * 0.6 + 0.4, 0.0, 1.0);
	DIFFUSE_LIGHT += n * ATTENUATION * LIGHT_COLOR / PI;
}
