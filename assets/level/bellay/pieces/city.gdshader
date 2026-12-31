shader_type spatial;
// One surface for every wall, roof and beam of the city, so a whole piece is one draw.
// COLOR.rgb = tint x baked shade, COLOR.a = which layer of the texture arrays, UV2 = slow stain.
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
uniform sampler2DArray albedo_maps : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_maps : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stain : source_color, filter_linear_mipmap, repeat_enable;
uniform float brightness : hint_range(0.2, 2.0) = 0.86;
uniform float normal_strength : hint_range(0.0, 3.0) = 1.2;
uniform float moss_amount : hint_range(0.0, 1.0) = 0.55;
uniform vec3 moss_tint : source_color = vec3(0.52, 0.52, 0.36);
// how much of the painted streaks lies over the material: 1 the kit's own look, less where real scans carry their own dirt
uniform float stain_amount : hint_range(0.0, 1.0) = 1.0;
uniform float piece_variation : hint_range(0.0, 0.5) = 0.16;
uniform vec3 lamp_colour : source_color = vec3(1.0, 0.58, 0.20);
uniform float lamp_strength : hint_range(0.0, 8.0) = 1.7;
varying vec3 wpos;
varying vec3 wnor;
varying flat float layer;
varying flat vec3 own;
const float ROUGH[14] = float[](0.92, 0.9, 0.88, 0.92, 0.88, 0.66, 0.8, 0.95, 0.8, 0.58, 0.88, 0.7, 0.93, 0.97);

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnor = normalize(mat3(MODEL_MATRIX) * NORMAL);
	layer = floor(COLOR.a * 255.0 + 0.5);
	// every placed piece is a little lighter, darker, warmer or colder than the next one of its kind
	vec3 o = MODEL_MATRIX[3].xyz;
	float a = fract(sin(dot(o.xz, vec2(12.9898, 78.233))) * 43758.5453), b = fract(sin(dot(o.xz, vec2(39.346, 11.135))) * 24634.6345);
	own = vec3(1.0 + (a - 0.5) * 2.0 * piece_variation) * mix(vec3(1.05, 1.0, 0.93), vec3(0.96, 1.0, 1.0), b);
}

void fragment() {
	int k = int(layer + 0.5);
	vec3 c = texture(albedo_maps, vec3(UV, layer)).rgb * mix(vec3(0.87), texture(stain, UV2).rgb, stain_amount) * COLOR.rgb * own * brightness;
	// growth and soot lie on what faces the sky, by place and not by piece
	vec3 st = texture(stain, wpos.xz / 53.0).rgb; float s = st.g; float s2 = texture(stain, wpos.zx / 17.0 + 0.37).g;
	float up = smoothstep(0.55, 0.9, wnor.y); float deck = (k == 12 || k == 8 || k == 2) ? 0.25 : 1.0;
	c *= mix(1.0, mix(0.92, 1.32, smoothstep(0.3, 1.0, s)), up * deck);
	float m = up * deck * moss_amount * smoothstep(0.1, 0.35, 1.0 - s * 0.62 - s2 * 0.38 + 0.02);
	if (k != 9) c = mix(c, texture(albedo_maps, vec3(wpos.xz / 15.0, 13.0)).rgb * moss_tint * COLOR.g, clamp(m, 0.0, 0.85));
	// a carriageway (bridge decks): slabs with open joints, hairline cracks, tar runs, a paler line where people walk. UV is metres / 24 along and across.
	if (k == 12 && wnor.y > 0.8) {
		vec2 p = vec2(UV.x, 1.0 - UV.y) * 24.0; float far = clamp(length(VERTEX) / 190.0, 0.0, 1.0); vec2 fw = fwidth(p) + 1e-4;
		float wob = texture(stain, p / 21.0).g - 0.5; vec2 q = p + vec2(wob, wob * 0.8) * 0.5; vec2 cellp = floor(vec2(q.x / 5.2, q.y / 4.6 + 0.5)); float hs = fract(sin(dot(cellp, vec2(12.99, 78.23))) * 43758.5);
		vec2 e = abs(vec2(fract(q.x / 5.2 + 0.5) - 0.5, fract(q.y / 4.6) - 0.5)) * vec2(5.2, 4.6); vec2 j2 = (1.0 - smoothstep(vec2(0.10), vec2(0.16) + fw, e)) * vec2(0.16) / max(vec2(0.16), fw); float joint = max(j2.x, j2.y * 0.8);
		vec3 slab = texture(albedo_maps, vec3(p / 5.0, 3.0)).rgb; float grey = dot(slab, vec3(0.333));
		float w1 = texture(stain, p / 9.0 + hs).r, cr = 1.0 - smoothstep(0.004, 0.012 + fwidth(w1), abs(w1 - 0.62));
		float walk = 1.0 - smoothstep(0.9, 2.6, abs(p.y + sin(p.x * 0.09) * 0.9 + wob * 2.0));
		vec3 near = c * mix(1.0, clamp(grey * 2.6, 0.55, 1.5), 0.6) * mix(0.84, 1.12, hs) * mix(0.90, 1.22, walk);
		near *= 1.0 - 0.72 * joint; near *= 1.0 - 0.45 * cr * (1.0 - walk * 0.5);
		c = mix(near, c, far * 0.7);
	}
	// a lamp: the glass layer tinted pure red in the mesh
	if (k == 9 && COLOR.r > 0.2 && COLOR.b < 0.02) { c = vec3(0.12, 0.06, 0.02); EMISSION = lamp_colour * lamp_strength; }
	ALBEDO = c;
	ROUGHNESS = ROUGH[clamp(k, 0, 13)];
	SPECULAR = 0.35;
	vec3 n = texture(normal_maps, vec3(UV, layer)).xyz * 2.0 - 1.0; n.xy *= normal_strength; n.z = sqrt(max(0.05, 1.0 - dot(n.xy, n.xy)));
	vec3 dx = dFdx(VERTEX), dy = dFdy(VERTEX); vec2 ux = dFdx(UV), uy = dFdy(UV);
	vec3 t = dx * uy.y - dy * ux.y, bt = dy * ux.x - dx * uy.x; float l = inversesqrt(max(max(dot(t, t), dot(bt, bt)), 1e-12));
	NORMAL = normalize(mat3(t * l, -bt * l, NORMAL) * n);
}
