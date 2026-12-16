// Alpha-tested refractive water (PoE ForceAlphaTest + AlphaTestNoScaling):
// the orb surface, bu_droplets, zero-G droplets, the drop shells.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, specular_schlick_ggx;
#define SIREN_SCISSOR
#include "res://tools/water_lab/siren_orb/siren_water.gdshaderinc"
