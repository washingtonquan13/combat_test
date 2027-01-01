shader_type spatial;
// The outline mask pass (UnitOutline appends it to the end of each surface
// material's next_pass chain of a mesh it lights). It draws nothing for any
// camera but ScreenOutlines' mask camera, whose cull_mask is exactly
// UnitOutline.MASK_BIT. There it covers the mesh's visible pixels with
// R = metres from the camera, G = the colour's palette slot, B = COVERED,
// and ScreenOutlines' composite turns the edges of that mask into the
// outline on the player's screen. Every other camera gets degenerate
// triangles: all vertices on one point, nothing rasterised.
//
// This is the body pass: drawn only where the mesh's own surface is what
// the mask camera's depth holds, so the clear parts of an alpha-scissored
// hair card, or a fold behind the body, add nothing to the silhouette.
// A mesh covered whole (a prop, a see-through ghost) wears
// outline_mask_solid.gdshader instead, which needs no such match.
//
// outline_color holds instance-uniform slot 0 of every mesh it is appended
// to (unit.md row 40: body shaders' own instance uniforms start at 1).
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, ambient_light_disabled;

const uint MASK_BIT = 1048576u;
const float COVERED = 7.0;

instance uniform vec4 outline_color : source_color = vec4(0.0);
uniform vec4 palette[8] : source_color;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	if (outline_color.a <= 0.0 || CAMERA_VISIBLE_LAYERS != MASK_BIT) {
		VERTEX = vec3(0.0);
	}
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	float here = -VERTEX.z;
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float surface = -view.z / view.w;
	if (abs(surface - here) > 0.02 + 0.002 * here) {
		discard;
	}
	int slot = 0;
	float nearest = 1e9;
	for (int i = 0; i < 8; i++) {
		vec4 difference = palette[i] - outline_color;
		float apart = dot(difference, difference);
		if (apart < nearest) {
			nearest = apart;
			slot = i;
		}
	}
	ALBEDO = vec3(here, float(slot), COVERED);
	ALPHA = 1.0;
}
