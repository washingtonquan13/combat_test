shader_type spatial;
// Rising wisps for the summoning seal: a soft shape eaten by two scrolling
// caustic layers, faded where it meets the ground and toward its top. One
// premultiplied surface adds `glow_colour` and darkens by `dark`, so the
// same shader is the glowing wisp column (on an open cylinder) and the dark
// shadow cards (on particles, `card` on: upright, turned to the camera).
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D caustic : filter_linear_mipmap, repeat_enable;
uniform vec3 glow_colour = vec3(0.0);
uniform float dark = 0.0;
uniform float energy = 1.0;
uniform vec2 tile = vec2(1.0, 1.0);
// UV.y span of the mesh side (a cylinder's side uses the top half).
uniform float v_span = 1.0;
uniform bool card = false;

varying float seed;

void vertex() {
	seed = fract(MODEL_MATRIX[3].x * 0.37 + MODEL_MATRIX[3].z * 0.61);
	if (card) {
		vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz));
		vec3 front = cross(side, vec3(0.0, 1.0, 0.0));
		float sx = length(MODEL_MATRIX[0].xyz);
		float sy = length(MODEL_MATRIX[1].xyz);
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(side * sx, 0.0), vec4(0.0, sy, 0.0, 0.0), vec4(front, 0.0), MODEL_MATRIX[3]);
	}
}

void fragment() {
	float h = 1.0 - UV.y / v_span;
	vec2 uv = UV * tile + vec2(seed, 0.0);
	float n = sqrt(texture(caustic, uv + vec2(0.0, TIME * 0.22)).r * texture(caustic, uv * 1.7 + vec2(0.3, TIME * 0.37)).r);
	float cut = 0.25 + 0.45 * h;
	float a = smoothstep(cut, cut + 0.25, n);
	float mask = smoothstep(0.0, 0.12, h) * (1.0 - smoothstep(0.35, 1.0, h));
	if (card) {
		mask *= 1.0 - smoothstep(0.2, 1.0, abs(UV.x - 0.5) * 2.0);
	}
	float k = a * mask * COLOR.a * energy;
	ALBEDO = glow_colour * k;
	ALPHA = clamp(dark * k, 0.0, 0.9);
}
