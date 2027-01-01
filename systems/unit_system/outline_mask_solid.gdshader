shader_type spatial;
// The outline mask pass for a mesh covered whole (UnitOutline.mark with
// solid: a prop, an item on the ground, PropDrag's see-through ghost).
// Same output as outline_mask.gdshader (R = metres from the camera,
// G = palette slot, B = COVERED) and, like it, nothing for any camera but
// ScreenOutlines' mask camera.
//
// It differs in how the nearest surface is found. The body pass compares
// its depth with what the mesh's own material laid down, which needs the
// two to agree to the centimetre; on a static prop they don't (Godot draws
// an opaque material's depth from the shadow mesh, with its own LODs), and
// the mask came out in patches, each patch edged with outline. This pass
// is opaque and writes depth itself, NEARER metres in front of the surface
// along the view ray, so the depth buffer alone picks the nearest fragment
// and the mesh's own material, drawn behind it, never shows through.
//
// outline_color holds instance-uniform slot 0, as in outline_mask.gdshader.
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled, fog_disabled, ambient_light_disabled;

const uint MASK_BIT = 1048576u;
const float COVERED = 7.0;
// Metres (plus a share of the distance) the pass is drawn in front of
// the surface.
const float NEARER = 0.05;
const float NEARER_PER_METRE = 0.005;

instance uniform vec4 outline_color : source_color = vec4(0.0);
uniform vec4 palette[8] : source_color;

varying float metres;

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	if (outline_color.a <= 0.0 || CAMERA_VISIBLE_LAYERS != MASK_BIT) {
		// Every vertex on one point: nothing rasterised.
		POSITION = vec4(0.0, 0.0, 0.0, 1.0);
		metres = 0.0;
	} else {
		vec3 view = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		metres = -view.z;
		float away = length(view);
		// Along the ray to the camera, so it stays on the same pixel.
		view *= max(0.0, away - NEARER - NEARER_PER_METRE * away) / max(away, 0.0001);
		POSITION = portrait_clip(view, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
	}
}

void fragment() {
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
	ALBEDO = vec3(metres, float(slot), COVERED);
}
