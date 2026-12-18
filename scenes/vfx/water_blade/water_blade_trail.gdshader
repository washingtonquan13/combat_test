shader_type spatial;
// Water Blade swing trail (water_blade.gd _update_trail): a thin sheet of
// water shed off the outer half of the blade, fading in ~0.2 s.
//   UV.x    fade 0 (at the blade) .. 1 (gone: by age or distance behind)
//   UV.y    0 at the inner end .. 1 at the tip
//   COLOR.a strength (tip speed when it was laid down, times the fade)
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

#include "res://scenes/vfx/hydrosphere/hc_common.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform vec3 tint : source_color = vec3(0.62, 0.86, 1.0);
uniform vec3 lip_col : source_color = vec3(0.86, 0.96, 1.0);

void fragment() {
	float age = UV.x;
	float along = UV.y;
	// the sheet tears into strands as it ages
	float n = wb_noise(vec3(along * 26.0, age * 4.0, TIME * 2.0));
	float n2 = wb_noise(vec3(along * 9.0 + 3.1, age * 9.0, TIME * 3.0));
	float strands = smoothstep(age * 0.8 + 0.15, age * 0.8 + 0.4, n * 0.65 + n2 * 0.35);
	// densest at the tip (fastest), a bright lip on the leading edge
	float body = smoothstep(0.0, 0.45, along) * strands;
	float lip = smoothstep(0.8, 0.97, along) * (1.0 - smoothstep(0.97, 1.0, along)) * (1.0 - age) * mix(0.4, 1.0, n2);
	vec2 off = vec2(n - 0.5, 0.5 - n) * 0.025;
	vec3 refr = textureLod(screen_tex, clamp(SCREEN_UV + off, vec2(0.001), vec2(0.999)), 1.0).rgb;
	ALBEDO = mix(refr * tint, lip_col, lip * 0.6);
	ALPHA = clamp(COLOR.a * (body * 0.45 + lip * 0.5), 0.0, 1.0);
}
