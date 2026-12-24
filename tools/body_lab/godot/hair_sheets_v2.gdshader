shader_type spatial;
render_mode cull_disabled;
// The solid part of loose hair; hair_sheets_v2_edge.gdshader goes over it as the next pass.
#include "hair_sheets_v2.gdshaderinc"
