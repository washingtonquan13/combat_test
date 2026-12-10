// Worn leather for the book cover (2026-12-09): pebbled grain from noise,
// darker in the creases, rubbed lighter and shinier where hands hold it
// (the outer edges and the spine).
shader_type spatial;

uniform vec3 base_color : source_color = vec3(0.24, 0.09, 0.04);
uniform vec3 worn_color : source_color = vec3(0.42, 0.22, 0.12);
uniform sampler2D grain : hint_normal;      // NoiseTexture2D as normal map
uniform sampler2D mottle;                    // low-frequency NoiseTexture2D
uniform float grain_scale = 22.0;
uniform float half_width = 0.212;

varying vec3 v_pos;

void vertex() { v_pos = VERTEX; }

void fragment() {
	vec2 p = v_pos.xz * grain_scale;
	float m = texture(mottle, v_pos.xz * 2.0).r;
	float edge = smoothstep(half_width - 0.02, half_width, abs(v_pos.x))
		+ (1.0 - smoothstep(0.0, 0.02, abs(v_pos.x)));
	float wear = clamp(edge * 0.8 + (m - 0.5) * 0.6, 0.0, 1.0);
	ALBEDO = mix(base_color, worn_color, wear) * (0.85 + 0.3 * m);
	NORMAL_MAP = texture(grain, p).rgb;
	NORMAL_MAP_DEPTH = 0.6;
	ROUGHNESS = mix(0.75, 0.45, wear);
}
