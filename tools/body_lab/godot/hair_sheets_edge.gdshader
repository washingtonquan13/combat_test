shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, shadows_disabled;
// Only the soft edges the solid pass throws away, so thin tips fade out instead of breaking into dots.
#define SOFT_EDGE
#include "res://tools/body_lab/godot/hair_sheets.gdshaderinc"
