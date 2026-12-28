shader_type spatial;
render_mode unshaded, shadows_disabled;
// The rock an underground floor is dug into (buried_edge.gd). UV.x is how
// far out from the wall a point is, in metres: concrete first, then rock,
// dark by `reach`. No lamp reaches it, so it is lit here, faintly, from
// above and to one side: enough to read as rock.

uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 concrete : source_color = vec3(0.4, 0.4, 0.4);
uniform float concrete_width = 0.6;
uniform float reach = 2.8;
uniform float tile = 2.5;
uniform float brightness = 0.4;

varying vec3 place;
varying vec3 up;

void vertex() {
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec2 at = place.xz / tile;
	vec4 rock = texture(rock_albedo, at);
	vec3 bump = texture(rock_normal, at).xzy * 2.0 - 1.0;
	float out_here = UV.x + (rock.a - 0.5) * 0.5;
	float is_rock = smoothstep(concrete_width - 0.04, concrete_width + 0.04, out_here);
	vec3 n = normalize(up + vec3(bump.x, 0.0, bump.z) * mix(0.15, 1.0, is_rock));
	float light = max(dot(n, normalize(vec3(0.5, 0.8, 0.35))), 0.0);
	vec3 grey = vec3(dot(rock.rgb, vec3(0.333)));
	vec3 colour = mix(concrete * mix(1.0, grey.r * 2.0, 0.3), mix(rock.rgb, grey, 0.7), is_rock);
	float dark = 1.0 - smoothstep(0.0, reach, out_here);
	ALBEDO = colour * light * brightness * dark * dark;
}
