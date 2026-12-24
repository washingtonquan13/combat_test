shader_type spatial;
render_mode cull_disabled;
// The solid part; hair_ropes_edge.gdshader goes over it as the next pass.
#include "res://tools/body_lab/godot/hair_ropes.gdshaderinc"
