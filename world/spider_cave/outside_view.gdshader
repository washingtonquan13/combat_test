shader_type spatial;
render_mode unshaded, shadows_disabled;
// What lies outside a cave's way out, drawn on a sheet across the gap.
//
// The pictures were taken from EYE, 1.6 m over the ground in the middle of
// the gap. Each pixel follows the camera's own ray on out through the sheet to
// the ground there, or to a dome round the eye, and shows what the eye saw in
// that spot. So the view shifts behind the gap as the camera moves, and the
// ground runs on from the tunnel's floor.

uniform sampler2DArray pictures : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Two of the pictures and how far from the first to the second it is now.
uniform float first = 0.0;
uniform float second = 0.0;
uniform float share : hint_range(0.0, 1.0) = 0.0;
uniform vec3 eye = vec3(0.0, 1.6, 29.6);
uniform float ground = 0.0;
uniform float dome = 8.0;
uniform float brightness = 1.4;

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 ray = normalize(at - CAMERA_POSITION_WORLD);
	vec3 from = at - eye;
	float b = dot(from, ray);
	float far = -b + sqrt(max(b * b - dot(from, from) + dome * dome, 0.0));
	if (ray.y < 0.0) {
		far = min(far, max((ground - at.y) / ray.y, 0.0));
	}
	vec3 seen = normalize(from + ray * far);
	// tools/cave/outside_pictures.py: 180 degrees across, from 40 up to straight down.
	float turn = degrees(atan(seen.x, max(seen.z, 0.0001)));
	float tip = degrees(asin(clamp(seen.y, -1.0, 1.0)));
	vec2 uv = vec2((90.0 - turn) / 180.0, (40.0 - tip) / 130.0);
	vec3 now = mix(texture(pictures, vec3(uv, first)).rgb, texture(pictures, vec3(uv, second)).rgb, share);
	ALBEDO = now * brightness;
}
