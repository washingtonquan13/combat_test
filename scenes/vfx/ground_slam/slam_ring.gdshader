shader_type spatial;
// The shockwave: a ring that bends the ground behind it, darker on its inner
// side, laid on the ground by the depth buffer like the crack.
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_front, shadows_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
// Where the ring is and how wide, metres; how hard it bends; how dark.
uniform float at = 0.0;
uniform float width = 0.5;
uniform float strength = 0.0;
uniform float reach = 1.2;

varying flat mat4 to_local;

void vertex() {
	to_local = inverse(MODEL_MATRIX);
}

void fragment() {
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_tex, SCREEN_UV).r, 1.0);
	vec3 local = (to_local * INV_VIEW_MATRIX * vec4(view.xyz / view.w, 1.0)).xyz;
	float r = length(local.xz);
	float x = (r - at) / width;
	float ring = exp(-x * x) * step(abs(local.y), reach);
	vec3 away = vec3(local.xz / max(r, 0.01), 0.0).xzy;
	vec2 bend = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(away, 0.0)).xy + 1e-5) * vec2(1.0, -1.0);
	float k = strength * ring / max(-view.z / view.w, 1.0);
	vec3 seen = textureLod(screen_tex, SCREEN_UV - bend * k * 1.4 * sign(x + 0.001) * min(abs(x) * 2.0, 1.0), 0.0).rgb;
	ALBEDO = seen * (1.0 - 0.35 * ring * clamp(strength, 0.0, 1.0) * smoothstep(0.6, -0.6, x)) * (1.0 + 0.25 * ring * clamp(strength, 0.0, 1.0) * smoothstep(0.0, 1.0, x));
	ALPHA = smoothstep(0.02, 0.2, ring) * step(0.001, strength);
}
