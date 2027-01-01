shader_type spatial;
render_mode cull_disabled, sss_mode_skin;
// Teeth, gums and tongue: CharMorph Vitruvian's Blender material "MouthMat" (CC0) translated to Godot.
// Vertex colour: red marks the teeth, alpha is how much light reaches that depth of the mouth.

uniform sampler2D color_picture : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D roughness_picture : hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D height_picture : hint_default_black, filter_linear_mipmap_anisotropic;
uniform float teeth_yellowness : hint_range(0.0, 1.0) = 0.12;
uniform float teeth_brownness : hint_range(0.0, 1.0) = 0.0;
/// The Blender file leaves this at 0, a perfect mirror.
uniform float roughness_multiplier : hint_range(0.0, 4.0) = 1.0;
/// Blender uses 0.5 for everything; the tongue needs more here to show its surface.
uniform float bump_strength : hint_range(0.0, 4.0) = 2.0;
uniform float teeth_bump_strength : hint_range(0.0, 4.0) = 0.5;
/// Metres the height picture moves the surface for a value of 1.
uniform float bump_scale = 0.001;
uniform float specular : hint_range(0.0, 1.0) = 0.5;
uniform float scattering : hint_range(0.0, 1.0) = 0.3;
/// Kept low, so the tooth edges stay crisp.
uniform float teeth_scattering : hint_range(0.0, 1.0) = 0.03;
/// Not in the Blender material: light passing through the thin teeth, without which they look like grey stone.
uniform vec3 teeth_glow : source_color = vec3(0.62, 0.52, 0.42);
/// Repaints gums and tongue, for demons.
uniform vec3 teeth_tint = vec3(1.0); // stands in for red light bounced off lips and gums; 1 = the shared mouth material
uniform vec3 flesh_tint : source_color = vec3(1.0);

/// Colour of the lips and gums round the teeth. The sky's light reaches the teeth partly by way of them, which warms it. Black = off.
uniform vec3 mouth_walls : source_color = vec3(0.88, 0.62, 0.55);
/// How much of the view out of the mouth is open at the front teeth.
uniform float mouth_open : hint_range(0.0, 1.0) = 0.4;
/// How much rougher the shine gets where the surface turns faster than the screen can show, so it does not sparkle.
uniform float calm_shine : hint_range(0.0, 4.0) = 0.0;

varying vec3 bounce;

vec3 soft_light(vec3 a, vec3 b, float amount) {
	vec3 screen = 1.0 - (1.0 - b) * (1.0 - a);
	return mix(a, (1.0 - a) * b * a + a * screen, amount);
}

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	float tooth = COLOR.r;
	float light = COLOR.a;
	vec3 paint = texture(color_picture, UV).rgb;
	paint = soft_light(paint, vec3(0.398, 0.239, 0.05), tooth * teeth_yellowness);
	paint = soft_light(paint, vec3(0.068, 0.05, 0.016), tooth * teeth_brownness);
	paint = mix(paint, paint * light, 0.4);
	paint = mix(paint, vec3(1.0, 0.086, 0.014), 0.01);
	ALBEDO = paint * mix(flesh_tint, teeth_tint, tooth);
	// Only the light from all around is changed: light() takes the bounce out again for lamps and the sun.
	bounce = mix(vec3(1.0), 1.0 / (1.0 - (1.0 - mouth_open * light) * mouth_walls), tooth);
	ALBEDO *= bounce;
	ROUGHNESS = clamp(texture(roughness_picture, UV).r * roughness_multiplier, 0.03, 1.0);
	SPECULAR = specular * light;
	AO = light;
	AO_LIGHT_AFFECT = 1.0;
	BACKLIGHT = teeth_glow * tooth * light;
	SSS_STRENGTH = mix(scattering, teeth_scattering, tooth);

	// Blender displaces the surface; the same height bends the normal here, measured in metres on screen.
	vec2 step_x = dFdx(UV);
	vec2 step_y = dFdy(UV);
	float here = texture(height_picture, UV).r;
	vec2 rise = vec2(texture(height_picture, UV + step_x).r, texture(height_picture, UV + step_y).r) - here;
	rise *= mix(bump_strength, teeth_bump_strength, tooth) * bump_scale * (1.0 - smoothstep(0.1, 0.3, max(abs(rise.x), abs(rise.y))));
	vec3 across = dFdx(VERTEX);
	vec3 up = dFdy(VERTEX);
	vec3 r1 = cross(up, NORMAL);
	vec3 r2 = cross(NORMAL, across);
	float area = dot(across, r1);
	vec3 smooth_normal = NORMAL;
	NORMAL = normalize(abs(area) * NORMAL - sign(area) * (rise.x * r1 + rise.y * r2));
	vec3 turn_x = dFdx(smooth_normal);
	vec3 turn_y = dFdy(smooth_normal);
	vec3 bent = NORMAL - smooth_normal;
	float spread = min(calm_shine * (dot(turn_x, turn_x) + dot(turn_y, turn_y) + dot(bent, bent)), 0.35);
	ROUGHNESS = sqrt(sqrt(clamp(pow(ROUGHNESS, 4.0) + spread, 0.0, 1.0)));
}

// The engine's own light model (Lambert, GGX, backlight), with the bounce divided out of the diffuse part.
void light() {
	float n_l = min(dot(NORMAL, LIGHT), 1.0);
	float lit = max(n_l, 0.0) / PI;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (lit + (1.0 / PI - lit) * BACKLIGHT) / bounce;
	vec3 h = normalize(VIEW + LIGHT);
	float n_v = max(dot(NORMAL, VIEW), 1e-4);
	float n_h = clamp(dot(NORMAL, h), 0.0, 1.0);
	float l_h = clamp(dot(LIGHT, h), 0.0, 1.0);
	float a = ROUGHNESS * ROUGHNESS;
	float f = n_h * n_h * (a * a - 1.0) + 1.0;
	float d = a * a / (PI * f * f);
	float g = 0.5 / max(mix(2.0 * max(n_l, 0.0) * n_v, max(n_l, 0.0) + n_v, a), 1e-4);
	float f0 = 0.04;
	float m = 1.0 - l_h;
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * SPECULAR_AMOUNT * max(n_l, 0.0) * d * g * (f0 + (1.0 - f0) * m * m * m * m * m);
}
