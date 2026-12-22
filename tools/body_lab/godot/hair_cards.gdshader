shader_type spatial;
render_mode cull_disabled, alpha_to_coverage, diffuse_burley, specular_schlick_ggx;
// Hair cards made from a 3D hair model. Each braid is four strips round one centre line, each carrying the model as
// seen from its own side. Only the strip that faces the camera is drawn; neighbours dissolve into each other.
// NORMAL: the way the strip faces. TANGENT: along the braid. UV2.x: 0 or 1, alternating round the braid.

uniform sampler2D colour_picture : source_color, repeat_disable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_picture : hint_normal, repeat_disable, filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color = vec3(1.0);
uniform float roughness_amount : hint_range(0.0, 1.0) = 0.48;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.3;
uniform float dissolve : hint_range(0.01, 0.3) = 0.08;
uniform float shadow_inset = 0.003; // metres; keeps a braid from shading itself through a different strip

varying vec3 facing;
varying vec3 along;

void vertex() {
	if (PROJECTION_MATRIX[3][3] == 1.0) {
		VERTEX -= NORMAL * shadow_inset;
	}
	facing = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	along = (MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz;
}

void fragment() {
	vec3 n = normalize(facing);
	vec3 s = normalize(along - n * dot(along, n));
	vec3 across = cross(n, s);
	vec3 to_eye = PROJECTION_MATRIX[3][3] == 1.0 ? vec3(0.0, 0.0, 1.0) : normalize(-VERTEX);
	float shown = dot(n, to_eye) / max(length(to_eye - s * dot(to_eye, s)), 0.02);
	float weight = smoothstep(0.7071 - dissolve, 0.7071 + dissolve, shown);
	float noise = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
	if (weight <= (UV2.x < 0.5 ? noise : 1.0 - noise)) {
		discard;
	}
	vec4 baked = texture(colour_picture, UV);
	vec3 bent = texture(normal_picture, UV).xyz * 2.0 - 1.0;
	ALBEDO = baked.rgb * tint;
	ALPHA = baked.a;
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(colour_picture, 0));
	NORMAL = normalize(s * bent.x + across * bent.y + n * max(bent.z, 0.05));
	ROUGHNESS = roughness_amount;
	SPECULAR = specular_amount;
}
