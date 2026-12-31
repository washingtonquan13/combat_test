// All a material needs for Emberlight: bounced light and reflections. Set ember_light to core.output, ember_mirror to core.reflections.output,
// ember_on to 1 and, with reflections, ember_mirror_on to 1. In fragment(), after ALBEDO, METALLIC, ROUGHNESS, SPECULAR and NORMAL are set:
//     ember_light_and_mirror(SCREEN_UV, PROJECTION_MATRIX, VIEWPORT_SIZE, IRRADIANCE, RADIANCE);
// Not with SDFGI, VoxelGI or reflection probes: Godot lets them write over both. StandardMaterial3D cannot take part.
uniform sampler2D ember_light : hint_default_black, filter_nearest, repeat_disable;
uniform sampler2D ember_mirror : hint_default_black, filter_nearest, repeat_disable;
uniform float ember_on = 0.0;
uniform float ember_mirror_on = 0.0;
uniform float ember_mirror_all = 0.0; // 0: there is no ember_mirror, see ember_rough_only
uniform vec3 ember_floor = vec3(0.0); // flat light, linear, that is left where hardly any light arrives, so that a dark room can still be read; gives way to real light
void ember_light_and_mirror(vec2 uv, mat4 proj, vec2 viewport, out vec4 irradiance, out vec4 radiance) {
	// Off in shadow passes and in any other view (portraits, mirrors) unless it happens to be exactly the same size.
	float ember_own = ember_on * float(proj[3][3] == 0.0 && ivec2(viewport + 0.5) == textureSize(ember_light, 0));
	vec4 l = texture(ember_light, uv), m = texture(ember_mirror, uv);
	float dark = dot(l.rgb, vec3(1.0)) / max(dot(ember_floor, vec3(1.0)), 1e-6);
	irradiance = vec4(l.rgb + ember_floor / (1.0 + dark * dark), ember_own);
	// Too rough for rays: a rough surface mirrors a wide part of the room, which is what the bounced light already is. m.a hands over softly.
	radiance = vec4(mix(l.rgb, m.rgb, m.a), ember_own * ember_mirror_on);
}
// Bounced light without reflections: RADIANCE.a *= ember_rough_only(ROUGHNESS) after the call, with ember_mirror_on at 1. Rough surfaces mirror the
// bounced light instead of an open sky that they may not see; smooth ones keep Godot's sky.
float ember_rough_only(float ember_rough) { return mix(smoothstep(0.3, 0.6, ember_rough), 1.0, ember_mirror_all); }
// For water and glass, which are not in the picture the light is worked out from: ember_light holds the light on what lies behind them. That tells how
// much of the sky this place sees; the rest of what a smooth surface mirrors is the light around it. ember_open: r + g + b of the light under an open sky.
// Rough see-through things (hair) keep Godot's light. Instead of ember_light_and_mirror, at the same place.
uniform float ember_open = 0.0;
void ember_clear(vec2 ember_uv, mat4 ember_proj, vec2 ember_viewport, float ember_rough, out vec4 ember_i, out vec4 ember_r) {
	float ember_own = ember_on * float(ember_proj[3][3] == 0.0 && ivec2(ember_viewport + 0.5) == textureSize(ember_light, 0)) * (1.0 - smoothstep(0.3, 0.6, ember_rough));
	vec3 ember_l = texture(ember_light, ember_uv).rgb;
	float ember_sees = clamp(dot(ember_l, vec3(1.0)) / max(ember_open, 1e-6), 0.0, 1.0);
	ember_i = vec4(ember_l + ember_floor * (1.0 - ember_sees), ember_own);
	ember_r = vec4(ember_l, ember_own * (1.0 - pow(ember_sees, 6.0)));
}
