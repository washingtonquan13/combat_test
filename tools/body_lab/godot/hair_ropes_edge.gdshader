shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never;
// Only the soft edges the solid pass throws away.
#define SOFT_EDGE
#include "res://tools/body_lab/godot/hair_ropes.gdshaderinc"
