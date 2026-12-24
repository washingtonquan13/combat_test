shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never;
// The soft edges that hair_fuzz_v2.gdshader leaves out.
#define ROPE
#define SOFT_EDGE
#include "hair_sheets_v2.gdshaderinc"
