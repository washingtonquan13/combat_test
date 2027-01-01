shader_type spatial;
render_mode cull_disabled;
// The white's shadow, from behind. What its front half lets in is eye_dome.gdshaderinc's to say.
varying float ahead;
void vertex() {
	ahead = VERTEX.z;
}
void fragment() {
	if (ahead > 0.0) {
		discard;
	}
}
