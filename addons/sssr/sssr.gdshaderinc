// How a material takes the reflection. Set sssr_tex to core.output and sssr_on to 1.
uniform sampler2D sssr_tex : hint_default_black, filter_nearest, repeat_disable;
uniform float sssr_on = 0.0;

// Way 1, without SDFGI, VoxelGI or reflection probes:   RADIANCE = sssr_radiance(SCREEN_UV, PROJECTION_MATRIX, VIEWPORT_SIZE);
// Off in SDFGI's flat pictures, and in any other view (portraits, mirrors, probes) unless it happens to be exactly the same size.
vec4 sssr_radiance(vec2 uv, mat4 proj, vec2 viewport) {
	bool own = proj[3][3] == 0.0 && ivec2(viewport + 0.5) == textureSize(sssr_tex, 0);
	vec4 r = texture(sssr_tex, uv); return own ? vec4(r.rgb, r.a * sssr_on) : vec4(0.0);
}

// Way 2, with SDFGI or probes on (they write over RADIANCE): EMISSION += sssr_emission(...), with Godot's own reflection turned down
// by the share s.a = sssr_radiance(...).a: METALLIC = metal * (1 - s.a); SPECULAR = spec * sqrt(1 - s.a);
// ALBEDO = albedo * (1 - metal) / (1 - METALLIC) (plain albedo where s.a is 0). Highlights of lamps then have to come from the material's light().
// This is Godot's own strength formula (scene_forward_clustered.glsl).
vec3 sssr_emission(vec2 uv, mat4 proj, vec2 viewport, vec3 f0, float metallic, float roughness, float ndotv) {
	vec4 s = sssr_radiance(uv, proj, viewport); vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	float a = min(r.x * r.x, exp2(-9.28 * clamp(ndotv, 0.0, 1.0))) * r.x + r.y; vec2 env = vec2(-1.04, 1.04) * a + r.zw;
	return s.rgb * s.a * (env.x * f0 + env.y * clamp(50.0 * f0.g, metallic, 1.0));
}
