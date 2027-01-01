shader_type spatial;
// Eyebrow and eyelash strands. Each ribbon turns to face the camera. A strand thinner than a pixel is drawn one pixel wide and faded instead, so it never flickers.
render_mode blend_mix, cull_disabled, depth_draw_never;

uniform vec3 colour : source_color = vec3(0.10, 0.06, 0.04);
uniform vec3 light_colour : source_color = vec3(0.22, 0.14, 0.09);   // the palest strands
uniform float strength : hint_range(0.0, 1.5) = 1.0;                  // thickness of every strand
uniform float fade : hint_range(0.0, 1.0) = 0.0;                      // how far roots and tips melt into the skin
uniform float cover : hint_range(0.0, 1.0) = 1.0;                     // how solid a hair is at most

varying float pixels;   // true thickness in pixels
varying float shade;

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	vec3 middle = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 along = normalize(MODELVIEW_NORMAL_MATRIX * TANGENT);
	float pixel = -2.0 * middle.z / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	pixels = UV2.x * 0.001 * strength / pixel;
	shade = UV2.y;
	vec3 side = cross(along, normalize(-middle));
	side = length(side) > 0.001 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	POSITION = portrait_clip(middle + side * (UV.x - 0.5) * (pixels + 1.0) * pixel, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	float out_from_middle = abs(UV.x - 0.5) * (max(pixels, 0.0) + 1.0);
	ALPHA *= clamp(pixels * 0.5 + 0.5 - out_from_middle, 0.0, 1.0);
	ALPHA *= cover * mix(1.0, smoothstep(-0.05, 0.25, UV.y) * (1.0 - smoothstep(0.4, 1.0, UV.y)), fade);
	ALBEDO = mix(colour, light_colour, shade * shade * 0.8);
	ROUGHNESS = 0.7;
	SPECULAR = 0.08;
}
