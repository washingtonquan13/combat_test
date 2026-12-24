shader_type spatial;
render_mode cull_disabled;
// The solid part of fuzz, loose hairs and combed hair that go with braids; hair_fuzz_v2_edge.gdshader goes over it as the next pass.
#define ROPE
#include "hair_sheets_v2.gdshaderinc"
