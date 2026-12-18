shader_type spatial;
// Hydrosphere construct: camera-facing sprite for particles and the flash.
//   kind 0 PUFF     soft, billowy, lit cold mist puff, depth-softened
//   kind 1 GLITTER  tiny bright frost glint (twinkles)
//   kind 2 FLASH    bright soft glow disc with a few rays
// COLOR.a is the particle fade; per-instance variety from INSTANCE_ID.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert, specular_disabled, shadows_disabled;

#include "res://tools/water_lab/hydrosphere/construct/hc_common.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform int kind = 0;
uniform vec3 col : source_color = vec3(0.86, 0.93, 1.0);
uniform vec3 glow : source_color = vec3(0.5, 0.75, 1.0);
uniform float glow_strength = 0.3;
uniform float density = 0.5;
uniform float soft_dist = 0.4;
uniform float intensity = 1.0;

varying float seed_v;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
			vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	seed_v = float(INSTANCE_ID) * 1.37;
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	float scene = wb_scene_depth(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX);
	float soft = clamp((scene + VERTEX.z) / soft_dist, 0.0, 1.0);
	if (kind == 0) {
		float n = wb_fbm(vec3(c * 1.6 + seed_v, seed_v + TIME * 0.4));
		float n2 = wb_noise(vec3(c * 4.5, seed_v * 2.0 + TIME * 0.7));
		// wispy: strongly eroded, fading well before the quad's edge
		float disc = smoothstep(0.95, 0.0, r + (n - 0.5) * 0.9);
		float m = disc * disc * smoothstep(0.35, 0.85, n * 0.7 + n2 * 0.45);
		ALBEDO = col;
		EMISSION = glow * glow_strength * m;
		ALPHA = clamp(m * density * COLOR.a * soft, 0.0, 1.0);
	} else if (kind == 1) {
		float tw = 0.5 + 0.5 * sin(TIME * 25.0 + seed_v * 7.0);
		float star = max(exp(-abs(c.x) * 18.0) * exp(-abs(c.y) * 3.0), exp(-abs(c.y) * 18.0) * exp(-abs(c.x) * 3.0));
		float core = exp(-r * r * 30.0);
		float m = (core + star * 0.6) * (0.3 + 0.7 * tw);
		ALBEDO = col;
		EMISSION = col * 4.0 * m * intensity;
		ALPHA = clamp(m * COLOR.a, 0.0, 1.0);
	} else {
		float a = atan(c.y, c.x);
		float rays = pow(abs(sin(a * 3.0 + seed_v)), 12.0) * exp(-r * 2.5) * 0.5;
		float core = exp(-r * r * 6.0) + exp(-r * 2.8) * 0.5;
		float m = (core + rays) * smoothstep(1.0, 0.7, r);
		ALBEDO = col;
		EMISSION = glow * m * 6.0 * intensity;
		ALPHA = clamp(m * intensity, 0.0, 1.0) * soft;
	}
}
