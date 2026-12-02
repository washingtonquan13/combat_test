shader_type spatial;
// One layer of a summoning seal: a white-on-transparent ring texture lit
// as additive light on the ground. See summon_circle.gd.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D seal : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(0.75, 0.35, 1.0, 1.0);
uniform float energy = 2.0;
// 0..1: how much of the circle has been drawn, sweeping clockwise from the top.
uniform float reveal = 1.0;
// Sectors light one after another around the ring: count, phase in turns, width in sectors.
uniform float sectors = 0.0;
uniform float sweep = 0.0;
uniform float sector_boost = 1.5;
uniform float fade = 1.0;

void fragment() {
	vec2 p = UV - 0.5;
	float a = fract(atan(p.x, -p.y) / TAU + 1.0); // 0 at top, clockwise
	float drawn = smoothstep(reveal, reveal - 0.02, a);
	if (reveal >= 1.0) drawn = 1.0;
	float lit = 1.0;
	if (sectors > 0.0) {
		float s = fract(a - sweep) * sectors;
		float k = floor(s);

		lit = 1.0 + sector_boost * pow(1.0 - k / sectors, 6.0);
	}
	float m = texture(seal, UV).a;
	float hot = clamp((energy * lit - 2.0) / 8.0, 0.0, 0.75);
	ALBEDO = mix(tint.rgb, vec3(1.0), hot) * energy * lit;
	ALPHA = m * drawn * fade;
}
