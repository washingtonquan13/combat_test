// Siren orb post pass (siren_post.gd), after PoE PP:326-343:
//   uv' = uv + shim x 0.05
//   colour = sum tex(uv' + d x r_i)(1 - r_i) / sum(1 - r_i), r_i = (i + 0.5) / n,
//   n = min(15, 1 + |d| / 0.05 x 20), d = blur screen delta; LinearClamp LOD 0.
// PoE runs this on the linear HDR frame; ours reads the sRGB frame and
// averages in linear.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D shim_tex : filter_nearest, repeat_disable;
uniform sampler2D blur_tex : filter_nearest, repeat_disable;

vec3 to_lin(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
vec3 to_srgb(vec3 c) {
	c = max(c, vec3(0.0));
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 s = texture(shim_tex, uv).rg;
	vec2 d = texture(blur_tex, uv).rg;
	if (dot(s, s) + dot(d, d) == 0.0) {
		COLOR = vec4(textureLod(screen_tex, uv, 0.0).rgb, 1.0);
	} else {
		vec2 u = uv + s * 0.05;
		int n = int(min(15.0, 1.0 + length(d) / 0.05 * 20.0));
		vec3 acc = vec3(0.0);
		float wsum = 0.0;
		for (int i = 0; i < 15; i++) {
			if (i >= n) break;
			float r = (float(i) + 0.5) / float(n);
			float w = 1.0 - r;
			acc += to_lin(textureLod(screen_tex, clamp(u + d * r, vec2(0.0), vec2(1.0)), 0.0).rgb) * w;
			wsum += w;
		}
		COLOR = vec4(to_srgb(acc / wsum), 1.0);
	}
}
