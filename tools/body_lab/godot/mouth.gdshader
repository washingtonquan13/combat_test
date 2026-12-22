shader_type spatial;
render_mode cull_disabled;
// Teeth, gums and tongue. Vertex colour is the paint, its alpha is how much light reaches that depth of the mouth,
// so lights without shadows cannot shine through the head onto the back teeth.

uniform float roughness : hint_range(0.0, 1.0) = 0.32;

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = roughness;
	SPECULAR = 0.4 * COLOR.a;
	AO = COLOR.a;
	AO_LIGHT_AFFECT = 1.0;
	SSS_STRENGTH = 0.1;
}
