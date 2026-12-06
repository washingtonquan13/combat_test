shader_type spatial;
// The shimmer an invisible party member wears (InvisibleLook puts it on as
// the body meshes' material_overlay, with GeometryInstance3D.transparency
// making the body itself see-through). A pale rim, brightest where the
// surface turns away from the eye, with slow bands rising through it, so
// the outline of the body reads against whatever shows through it. Added
// light only: it never darkens what is behind.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform vec4 tint : source_color = vec4(0.62, 0.8, 1.0, 1.0);
uniform float strength : hint_range(0.0, 2.0) = 0.7;
// Higher: the rim hugs the silhouette more tightly.
uniform float rim_power : hint_range(0.5, 8.0) = 2.2;
// Bands per metre of height, and how fast they rise (bands per second).
uniform float band_density = 5.0;
uniform float band_speed = 0.6;

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim = pow(1.0 - facing, rim_power);
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float wave = world.y * band_density - TIME * band_speed + 0.35 * sin(world.x * 4.0 + world.z * 3.0 + TIME * 1.7);
	float bands = 0.5 + 0.5 * sin(wave * 6.2831853);
	float shimmer = mix(0.3, 1.0, bands * bands);
	ALBEDO = tint.rgb * strength * (rim * shimmer + 0.06 * bands);
}
