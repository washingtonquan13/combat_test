shader_type spatial;
// Heat haze for the summoning seal: bends what is behind it. On a sphere it
// is the dome that swells out at cast; with `ring` on a flat quad it is the
// shimmer ring thrown out when the seal flares. See summon_circle.gd.
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D caustic : filter_linear_mipmap, repeat_enable;
// Screen-UV offset at full strength; 0 hides it.
uniform float strength = 0.0;
uniform bool ring = false;
// Blur column (on an open cylinder): mip level to blur the screen by,
// in patches cut by scrolling caustics. 0 leaves the picture sharp.
uniform float blur = 0.0;
uniform bool column = false;

void fragment() {
	vec2 n = vec2(texture(caustic, UV * 3.0 + TIME * 0.3).r, texture(caustic, UV * 3.0 + 0.41 - TIME * 0.25).r) - 0.5;
	float m = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	if (ring) {
		m = exp(-pow((length(UV - 0.5) * 2.0 - 0.8) / 0.12, 2.0));
	}
	if (column) {
		float hgt = 1.0 - UV.y / 0.5;
		m = smoothstep(0.45, 0.75, texture(caustic, UV * vec2(3.0, 1.0) + vec2(0.0, TIME * 0.6)).r) * smoothstep(0.0, 0.15, hgt) * (1.0 - smoothstep(0.4, 1.0, hgt));
	}
	ALBEDO = textureLod(screen_tex, SCREEN_UV + n * strength * m, blur * m).rgb;
	ALPHA = smoothstep(0.0, 0.25, m) * step(0.0001, strength + blur);
}
