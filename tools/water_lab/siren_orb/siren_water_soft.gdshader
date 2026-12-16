// Alpha-blended refractive water without depth writes (PoE ForceAlpha +
// DisableZWrites): water_sucked_up funnel, the water_impact column, the
// FX_Cyl shells of end and end_02.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
#include "res://tools/water_lab/siren_orb/siren_water.gdshaderinc"
