// Makeup and tattoos for human skin, added to HumanShaders' skin shader by skin_layers.gd (that file itself stays untouched).
// The split into an ink layer that only changes colour and a makeup layer that also changes gloss and scattering follows
// RoboPoets' digital_human (https://github.com/RoboPoets/digital_human); the code here is our own.
// Uses texture_albedo from the skin shader, so it must be included after that shader's settings.

group_uniforms tattoo;
uniform bool use_tattoo = false;
uniform sampler2D tattoo_sheet : source_color, hint_default_transparent, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float tattoo_opacity : hint_range(0.0, 1.0) = 0.88;
/// 0 = fresh, sharp ink; 1 = decades old, spread and faded.
uniform float tattoo_age : hint_range(0.0, 1.0) = 0.25;
/// What the ink drifts towards with age; old black ink looks blue-green under skin.
uniform vec3 tattoo_tint : source_color = vec3(0.17, 0.23, 0.27);

group_uniforms makeup;
uniform bool use_makeup = false;
/// Red = lipstick, green = eyeshadow, blue = liner, alpha = blush.
uniform sampler2D makeup_mask : hint_default_transparent, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 lipstick_colour : source_color = vec3(0.6, 0.2, 0.2);
uniform vec3 lipstick = vec3(0.0, 0.4, 0.0); // strength, roughness, metallic
uniform vec3 eyeshadow_colour : source_color = vec3(0.45, 0.3, 0.25);
uniform vec3 eyeshadow = vec3(0.0, 0.6, 0.0);
uniform vec3 liner_colour : source_color = vec3(0.03, 0.025, 0.025);
uniform vec3 liner = vec3(0.0, 0.45, 0.0);
uniform vec3 blush_colour : source_color = vec3(0.75, 0.35, 0.32);
uniform vec3 blush = vec3(0.0, 0.55, 0.0);
/// How far the tiny flakes in metallic makeup tilt. They blend away before they get smaller than a screen pixel.
uniform float makeup_flakes : hint_range(0.0, 1.0) = 0.5;
uniform float makeup_flake_count = 2600.0; // across the whole sheet

float layer_light(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

vec2 layer_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.xx + q.yz) * q.zy);
}

// One product laid over what is there. Its own colour covers the skin, so pale shades work; the skin's fine light and dark show through.
void layer_product(float mask, vec3 colour, vec3 set, float relief, inout vec3 skin, inout float rough, inout float metal, inout float bare) {
	float cover = mask * set.x;
	skin = mix(skin, colour * relief, cover);
	rough = mix(rough, set.y, cover);
	metal = mix(metal, set.z, cover);
	bare *= 1.0 - cover;
}

void skin_layers(vec2 uv, inout vec3 skin, inout float rough, inout float metal, inout float scatter, inout vec3 bump) {
	float relief = 1.0;
	if (use_tattoo || use_makeup) {
		// this spot against the skin around it: pores, freckles and lip lines
		relief = clamp(layer_light(skin) / max(layer_light(albedo.rgb * textureLod(texture_albedo, uv, 4.0).rgb), 0.001), 0.55, 1.5);
	}
	if (use_tattoo) {
		// ink lies below the surface: only the colour changes, the gloss on top stays the skin's
		vec4 sharp = texture(tattoo_sheet, uv);
		vec4 spread = textureLod(tattoo_sheet, uv, max(textureQueryLod(tattoo_sheet, uv).y, 2.3)); // about 1 mm on the skin, however far away
		vec4 ink = mix(sharp, spread, tattoo_age * 0.8);
		vec3 colour = mix(ink.rgb, tattoo_tint, tattoo_age * 0.35);
		colour = mix(colour, skin, 0.06) * relief; // a little skin always lies over it
		skin = mix(skin, colour, ink.a * tattoo_opacity * (1.0 - 0.3 * tattoo_age));
		scatter *= 1.0 - 0.75 * ink.a * tattoo_opacity; // ink swallows the light that would have come back out of the skin
	}
	if (use_makeup) {
		vec4 mask = texture(makeup_mask, uv);
		float bare = 1.0;
		layer_product(mask.a, blush_colour, blush, relief, skin, rough, metal, bare);
		layer_product(mask.g, eyeshadow_colour, eyeshadow, relief, skin, rough, metal, bare);
		layer_product(mask.b, liner_colour, liner, relief, skin, rough, metal, bare);
		layer_product(mask.r, lipstick_colour, lipstick, relief, skin, rough, metal, bare);
		scatter *= mix(0.2, 1.0, bare);
		vec2 flake = uv * makeup_flake_count;
		float seen = 1.0 - smoothstep(0.35, 1.0, max(length(dFdx(flake)), length(dFdy(flake))));
		bump.xy += (layer_hash(floor(flake)) - 0.5) * makeup_flakes * metal * seen;
		rough = mix(rough, min(rough + 0.12, 1.0), metal * makeup_flakes * (1.0 - seen)); // far off, the flakes' spread becomes roughness
	}
}
