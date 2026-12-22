// Loose hair as layered sheets, each a picture of strands. tint is the hair's colour; COLOR.r only makes a sheet lighter or darker
// (0.5 = as it is), because vertex colours hold 8 bits and a colour this dark would come out red or green.
// NORMAL: out of the hair as a whole (not of the sheet). TANGENT: from root to tip. COLOR.a: how deep the sheet lies, 1 = on top.
// UV2, when its x is 1: y runs root to tip. Needed when many sheets share one picture; otherwise UV.y is taken to run that way.
// Two shines, as on real hair: a narrow pale one, and a wide one in the hair's colour a little nearer the tips.

uniform sampler2D colour_picture : repeat_disable, filter_linear_mipmap_anisotropic; // r shade, g strand number, a cover
uniform sampler2D normal_picture : hint_normal, repeat_disable, filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color = vec3(0.082, 0.070, 0.066);
uniform float strand_contrast : hint_range(0.0, 1.0) = 0.8;
uniform float shine : hint_range(0.0, 2.0) = 0.10;
uniform float colour_shine : hint_range(0.0, 4.0) = 1.0;
uniform float shine_width : hint_range(4.0, 400.0) = 160.0;
uniform float colour_shine_width : hint_range(2.0, 200.0) = 22.0;
uniform float tip_dark : hint_range(0.0, 1.0) = 0.0; // darkens the ends and dulls their shine, which otherwise turn grey against a bright rim light
uniform float cut : hint_range(0.0, 1.0) = 0.35;

varying vec3 along;
varying vec3 strand;
varying float strand_number;
varying float open;
varying float lustre;
varying float down; // 0 at the root, 1 at the tip

void vertex() {
	down = mix(UV.y, UV2.y, step(0.5, UV2.x));
	along = (MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz;
}

void fragment() {
	vec4 hair = texture(colour_picture, UV);
	vec3 bent = texture(normal_picture, UV).xyz * 2.0 - 1.0;
	vec3 n = normalize(FRONT_FACING ? NORMAL : -NORMAL); // undoes the engine's flip: always the hair's own way out
	vec3 s = normalize(along - n * dot(along, n));
	vec3 across = cross(n, s);
	open = mix(0.35, 1.0, COLOR.a);
	float shiny = open * mix(0.15, 1.0, smoothstep(0.0, 0.22, down)); // hair packed at the parting shades itself
	float ends = 1.0 - tip_dark * smoothstep(0.35, 1.0, down);
	shiny *= ends;
	strand_number = hair.g;
	strand = normalize(s + across * bent.x * 0.25 + n * (hair.g - 0.5) * 0.34);
	ALBEDO = tint * COLOR.r * 2.0 * mix(1.0, hair.r * 2.0, strand_contrast) * open * ends;
	NORMAL = normalize(n + across * bent.x * 0.6);
	ROUGHNESS = 0.55;
	SPECULAR = 0.18 * shiny;
	lustre = shiny;
	AO = open;
#ifdef SOFT_EDGE
	if (hair.a >= cut) {
		discard;
	}
	ALPHA = hair.a / cut;
#else
	ALPHA = hair.a;
	ALPHA_SCISSOR_THRESHOLD = cut;
	// No smoothing here: the soft edge pass carries on from exactly this line, and a second fade would leave bright specks between them.
#endif
}

float ring(vec3 t, vec3 h, float power) {
	float d = dot(t, h);
	return smoothstep(-1.0, 0.0, d) * pow(sqrt(max(1.0 - d * d, 0.0)), power);
}

void light() {
	float facing = dot(NORMAL, LIGHT);
	float wrap = clamp((facing + 0.35) / 1.35, 0.0, 1.0);
	vec3 h = normalize(LIGHT + VIEW);
	float lit = clamp(facing * 2.0 + 0.4, 0.0, 1.0) * lustre;
	float pale = ring(normalize(strand - NORMAL * 0.10), h, shine_width) * shine;
	float warm = ring(normalize(strand + NORMAL * 0.14), h, colour_shine_width) * colour_shine;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * wrap / PI;
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * lit * (vec3(pale) * (0.25 + 1.5 * strand_number * strand_number) * 0.12 + warm * ALBEDO);
}
