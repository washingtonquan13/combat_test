shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never;
// Soft edges the solid pass throws away, and the single hairs.
#define SOFT_EDGE
#include "hair_sheets_v2.gdshaderinc"
