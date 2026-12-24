shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never;
// A thin layer of single strands over the sheets, moved by the wind one by one (stage/hair_loose.res).
#define SOFT_EDGE
#define LOOSE
#include "hair_sheets_v2.gdshaderinc"
