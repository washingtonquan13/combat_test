shader_type spatial;
render_mode blend_mix, depth_draw_never, shadows_disabled, diffuse_lambert, specular_disabled;
// The hair lying flat on the scalp under the cards: a copy of the scalp skin, lifted a hair's breadth, with the model's
// own colour on it. Alpha is how much hair covers the skin, so partings and the hairline fade out by themselves.

uniform sampler2D colour_picture : source_color, filter_linear_mipmap_anisotropic;
uniform float lift = 0.0003; // metres

void vertex() {
	VERTEX += NORMAL * lift;
}

void fragment() {
	vec4 baked = texture(colour_picture, UV);
	ALBEDO = baked.rgb;
	ALPHA = baked.a * COLOR.a;
	ROUGHNESS = 1.0;
}
