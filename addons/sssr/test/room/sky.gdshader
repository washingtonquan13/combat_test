shader_type sky;
uniform float scale = 1.0;
void sky() {
	vec3 up = mix(vec3(0.75, 0.82, 0.9), vec3(0.25, 0.42, 0.75), sqrt(max(EYEDIR.y, 0.0)));
	COLOR = (EYEDIR.y > 0.0 ? up : vec3(0.3, 0.28, 0.25)) * scale;
}
