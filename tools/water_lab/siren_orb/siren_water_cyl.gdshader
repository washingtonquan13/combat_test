// Alpha-tested refractive water drawn on both faces: the open fx_cyl01
// water_impact column (ForceAlphaTest; the mat names no culling, assumed two-sided).
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, specular_schlick_ggx;
#define SIREN_SCISSOR
#include "res://tools/water_lab/siren_orb/siren_water.gdshaderinc"
