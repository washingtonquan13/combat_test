// Siren orb post pass (siren_post.gd), after PoE PP:326-343:
//   uv' = uv + shim x 0.05
//   colour = sum tex(uv' + d x r_i)(1 - r_i) / sum(1 - r_i), r_i = (i + 0.5) / n,
//   n = min(15, 1 + |d| / 0.05 x 20), d = blur screen delta; LinearClamp LOD 0.
// PoE runs this on the linear HDR frame; ours reads the sRGB frame and
// averages in linear.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D shim_tex : filter_linear, repeat_disable;   // LinearClamp (same size as the frame)
uniform sampler2D blur_tex : filter_linear, repeat_disable;   // the same texture as shim in PoE (zw)

vec3 to_lin(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
vec3 to_srgb(vec3 c) {
	c = max(c, vec3(0.0));
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

void fragment() {
	// postprocessuber mainPS, first step (before gameplay/composition/tonemap):
	//   shimmer = ShimmerTex(screen_pos); blur_offset = shimmer.zw x 0.05;
	//   n = int(min(15, 1 + length(shimmer.zw) x 20)); screen_pos += shimmer.xy x 0.05;
	//   ApplyStochasticBlur when length(blur_offset) > 1e-5, else one sample.
	// Our blur buffer stores blur_offset itself (zw x 0.05), hence |d| / 0.05.
	vec2 uv = SCREEN_UV;
	vec2 s = texture(shim_tex, uv).rg;
	vec2 d = texture(blur_tex, uv).rg;
	vec2 u = uv + s * 0.05;
	if (length(d) <= 1e-5) {
		COLOR = vec4(textureLod(screen_tex, u, 0.0).rgb, 1.0);
	} else {
		// ApplyStochasticBlur: sum src(u + d r_i)(1 - r_i) / max(1e-5, sum(1 - r_i)),
		// r_i = (i + 0.5) / n, LinearClamp, LOD 0.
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
		COLOR = vec4(to_srgb(acc / max(wsum, 1e-5)), 1.0);
	}
}
