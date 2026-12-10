// The page block's cut edges (2026-12-09): fine lines for the leaves,
// yellowed and grimy toward the outside; the top is plain paper.
shader_type spatial;

uniform vec3 paper : source_color = vec3(0.86, 0.8, 0.66);
uniform vec3 grime : source_color = vec3(0.55, 0.45, 0.3);
uniform float leaves_per_m = 2600.0;

varying vec3 v_pos;
varying vec3 v_nrm;

void vertex() { v_pos = VERTEX; v_nrm = NORMAL; }

void fragment() {
	float side = 1.0 - abs(v_nrm.y);  // 1 on the cut edges
	float lines = 0.85 + 0.15 * sin(v_pos.y * leaves_per_m * TAU);
	vec3 c = paper * mix(1.0, lines, side);
	c = mix(c, grime, side * 0.35);
	ALBEDO = c;
	ROUGHNESS = 0.95;
}
