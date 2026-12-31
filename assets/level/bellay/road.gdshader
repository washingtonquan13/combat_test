shader_type spatial;
// The asphalt of every street, square, ramp and deck, after the Blender city's own road surface.
// UV.x = metres past the edge (negative on the road), UV.y = metres across, UV2.x = metres along, UV2.y = 1 on a main road, COLOR.r = 1 in a junction.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform sampler2D asphalt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dust : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear_near : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear_far : filter_linear_mipmap, repeat_enable;
uniform float brightness : hint_range(0.2, 3.0) = 1.0;
uniform bool raised = false;
// real scans: `asphalt` is a plain one, and `cracks` holds a scanned slab's cracks (r) and its grey (g)
uniform bool scans = false;
uniform sampler2D cracks : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// a painted line of half width w round c, kept as faint as it is thin once it is smaller than a pixel
float line(float v, float c, float w) {
	float f = fwidth(v) + 1e-4;
	return (1.0 - smoothstep(max(w - f * 0.5, 0.0), w + f, abs(v - c))) * clamp(2.0 * w / f, 0.0, 1.0);
}

void fragment() {
	vec2 p = wpos.xz;
	float edge_m = UV.x, across = abs(UV.y), along = UV2.x, main_road = step(0.5, UV2.y), junction = COLOR.r;
	vec4 a = texture(wear_near, p / 64.0), b = texture(wear_far, p / 512.0);
	float fine = a.b, mid = a.a, patches = b.r, burnt = b.g, spots = b.b, blown = b.a;
	float edge = edge_m + (fine - 0.42) * 1.5 + smoothstep(0.50, 0.66, texture(wear_far, p.yx / 720.0).r) * 1.5;
	if (!raised && edge >= 0.0) {
		discard;
	}
	vec3 bare = scans ? texture(asphalt, p / 13.0).rgb * 0.62 : texture(asphalt, p / 8.0).rgb;
	vec3 c = bare * mix(vec3(0.80, 0.78, 0.76), vec3(1.10, 1.06, 1.00), smoothstep(0.35, 0.65, texture(wear_far, p / 190.0).b));
	c = mix(c, c * vec3(0.24, 0.225, 0.215), smoothstep(0.44, 0.62, burnt) * (scans ? 0.55 * smoothstep(0.1, 0.9, mid) : smoothstep(0.2, 0.6, mid)));
	float worn = smoothstep(0.40, 0.54, fine) * (1.0 - junction) * (1.0 - smoothstep(0.55, 0.72, burnt));
	float dash = step(fract(along / 11.0), 0.45);
	float yellow = mix(line(across, 0.0, 0.13) * dash, line(across, 0.42, 0.10), main_road);
	float white = max(line(across + edge_m * 0.5, 0.0, 0.12) * dash, line(edge_m, -1.15, 0.09)) * main_road;
	c = mix(c, vec3(0.30, 0.205, 0.055), yellow * worn * 0.8);
	c = mix(c, vec3(0.30, 0.29, 0.26), white * worn * 0.75);
	float crack = max(a.r, a.g * smoothstep(0.47, 0.56, patches));
	if (scans) {      // the scan's own web of cracks where the road is broken, turned so the two sizes never line up
		float broken = smoothstep(0.34, 0.50, patches + (fine - 0.5) * 0.2);
		vec3 web = texture(cracks, p / 34.0).rgb;
		c *= mix(1.0, 0.55 + 1.05 * web.g, 0.45 + 0.55 * broken) * mix(vec3(1.0), vec3(1.05, 1.0, 0.92), broken);
		crack = max(crack * 0.35, smoothstep(0.12, 0.55, web.r) * mix(0.35, 1.0, broken));
	}
	c = mix(c, mix(vec3(0.020, 0.018, 0.015), texture(grass, p / 5.0).rgb * vec3(0.42, 0.50, 0.26), smoothstep(0.46, 0.6, mid)), crack * 0.92);
	float hole = smoothstep(0.605, 0.63, patches + (fine - 0.5) * 0.16);
	c = mix(c, texture(gravel, p / 6.0).rgb * vec3(0.45, 0.41, 0.36), hole * (raised ? 0.5 : 0.9));
	vec3 dirt = texture(dust, p / 9.0).rgb * vec3(0.40, 0.34, 0.27);
	c = mix(c, dirt, smoothstep(0.50, 0.68, blown) * smoothstep(0.3, 0.6, fine) * 0.75);
	if (!raised) {
		float spill = smoothstep(-2.2, 0.4, edge_m + (spots - 0.5) * 14.0) * smoothstep(0.36, 0.52, fine);
		c = mix(c, texture(gravel, p / 4.0).rgb * vec3(0.50, 0.44, 0.38), spill * 0.85);
		c = mix(c, dirt, smoothstep(-1.6, -0.1, edge) * 0.7);
	}
	ALBEDO = c * brightness;
	vec2 n = texture(asphalt_normal, p / (scans ? 13.0 : 8.0)).rg * 2.0 - 1.0;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(n.x, 0.0, n.y, 0.0)).xyz * 0.8 * (1.0 - hole));
	ROUGHNESS = 0.92;
	SPECULAR = 0.3;
}
