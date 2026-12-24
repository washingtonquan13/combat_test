shader_type spatial;
render_mode cull_disabled, unshaded;
// Only throws the hair's shadow on her and on the ground; the hair's shade on itself is baked.
#define CASTER
#include "hair_sheets_v2.gdshaderinc"
