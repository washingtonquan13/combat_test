shader_type spatial;
render_mode cull_disabled, alpha_to_coverage;
// The solid part of loose hair; hair_sheets_edge.gdshader goes over it as the next pass.
#include "res://tools/body_lab/godot/hair_sheets.gdshaderinc"
