// All a material needs for Emberlight: bounced light and reflections. Set ember_light to core.output, ember_mirror to core.reflections.output,
// ember_on to 1 and, with reflections, ember_mirror_on to 1. In fragment(), after ALBEDO, METALLIC, ROUGHNESS, SPECULAR and NORMAL are set:
//     ember_light_and_mirror(SCREEN_UV, PROJECTION_MATRIX, VIEWPORT_SIZE, IRRADIANCE, RADIANCE);
// Not with SDFGI, VoxelGI or reflection probes: Godot lets them write over both. StandardMaterial3D cannot take part.
uniform sampler2D ember_light : hint_default_black, filter_nearest, repeat_disable;
uniform sampler2D ember_mirror : hint_default_black, filter_nearest, repeat_disable;
uniform float ember_on = 0.0;
uniform float ember_mirror_on = 0.0;
void ember_light_and_mirror(vec2 uv, mat4 proj, vec2 viewport, out vec4 irradiance, out vec4 radiance) {
	// Off in shadow passes and in any other view (portraits, mirrors) unless it happens to be exactly the same size.
	float own = ember_on * float(proj[3][3] == 0.0 && ivec2(viewport + 0.5) == textureSize(ember_light, 0));
	vec4 l = texture(ember_light, uv), m = texture(ember_mirror, uv);
	irradiance = vec4(l.rgb, own);
	// Too rough for rays: a rough surface mirrors a wide part of the room, which is what the bounced light already is. m.a hands over softly.
	radiance = vec4(mix(l.rgb, m.rgb, m.a), own * ember_mirror_on);
}
