shader_type spatial;
render_mode cull_back;

// The overworld map's one surface (docs/systems/overworld_kit.md): flat
// vertex colour, no textures. Walls carry UVs in metres (u along the wall,
// v up from the building's foot, flipped by glTF); every other face has
// UV.x < -5 and gets no windows.

uniform float windows = 0.0;
// Share of windows that are lit, 0..1.
uniform float lit = 0.0;
uniform vec3 lit_color : source_color = vec3(1.0, 0.72, 0.38);
uniform float lit_energy = 2.0;
// Glow of the surface's own colour.
uniform float emission = 0.0;
uniform float roughness = 0.95;
// Darkens walls toward their foot, so buildings sit in the ground.
uniform float foot_shade = 0.0;

float hash2(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

void fragment() {
	vec3 col = COLOR.rgb;
	vec3 glow = col * emission;
	if (windows > 0.5 && UV.x > -5.0) {
		float h = 1.0 - UV.y;
		vec2 cell = vec2(UV.x / 3.2, h / 3.5);
		vec2 f = fract(cell);
		float win = step(0.22, f.x) * step(f.x, 0.78) * step(0.28, f.y) * step(f.y, 0.80) * step(0.0, h);
		// Far away the grid would shimmer: fade it to its average.
		float fade = clamp(1.0 - max(fwidth(cell.x), fwidth(cell.y)) * 1.6, 0.0, 1.0);
		float id = hash2(floor(cell));
		float on = step(id, lit);
		col = mix(col, col * mix(0.42, 0.30, id), win * fade);
		col = mix(col, col * 0.86, (1.0 - fade) * 0.6);
		glow += lit_color * lit_energy * win * on * mix(0.35, 1.0, fade);
		col *= mix(1.0 - foot_shade, 1.0, smoothstep(0.0, 9.0, h));
	}
	ALBEDO = col;
	ROUGHNESS = roughness;
	EMISSION = glow;
}
